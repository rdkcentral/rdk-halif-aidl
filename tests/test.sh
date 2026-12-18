#!/usr/bin/env bash

#/**
# * Copyright 2026 RDK Management
# *
# * Licensed under the Apache License, Version 2.0 (the "License");
# * you may not use this file except in compliance with the License.
# * You may obtain a copy of the License at
# *
# * http://www.apache.org/licenses/LICENSE-2.0
# *
# * Unless required by applicable law or agreed to in writing, software
# * distributed under the License is distributed on an "AS IS" BASIS,
# * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# * See the License for the specific language governing permissions and
# * limitations under the License.
# *
# * SPDX-License-Identifier: Apache-2.0
# */

set -euo pipefail

# Comprehensive test suite for RDK HAL AIDL Interface Build System
# This script lives in tests/, so anchor to the repo root (its parent) - every
# path below is relative to the repo root.
cd "$(dirname "$0")/.."

# The direct-CMake tests below bypass the wrappers, so apply the native-host
# compiler compatibility here too (no-op for a cross CXX).
source ./dev_env_guard.sh
halif_host_compat_flags

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Test results tracking
TESTS_PASSED=0
TESTS_FAILED=0

# The binder wire protocol the cross-compiled SDK is built for. It follows the
# KERNEL the image runs, not the toolchain, so it is stated rather than
# inherited. The ARM target here is row B of
# docs/standards/build_integration.md: 32-bit userspace on a protocol-8 kernel,
# which is every kernel from 4.18 and every 64-bit kernel. Set 7 for the legacy
# row A.
HALIF_BINDER_PROTOCOL="${HALIF_BINDER_PROTOCOL:-8}"
case "${HALIF_BINDER_PROTOCOL}" in
    7|8) ;;
    *) echo "HALIF_BINDER_PROTOCOL must be 7 or 8 (got '${HALIF_BINDER_PROTOCOL}')" >&2
       exit 1 ;;
esac

usage() {
    echo "Usage: $0 [--from ID] [--to ID] [--only ID[,ID...]] [--list] [--help]"
    echo "  --from ID    Start running at test ID (e.g., 3 or 6)"
    echo "  --to ID      Stop after test ID (inclusive)"
    echo "  --only IDs   Run only specified test IDs (comma-separated)"
    echo "  --list       List available test IDs"
    echo "  --help       Show this help"
}

TEST_IDS=("1" "2" "3" "4" "5" "6" "7" "8" "9" "10" "11" "12" "13" "14" "15" "16" "17" "18" "19")

list_tests() {
    echo "Available tests:"
    echo "  1   Clean build artifacts"
    echo "  2   Scripts exist and are executable"
    echo "  3   Help flags work"
    echo "  4   Clean operations work and exit"
    echo "  5   Stage Binder SDK (./build_interfaces.sh sdk)"
    echo "  6   Production module build (./build_modules.sh all)"
    echo "  7   Development build (./build_interfaces.sh bootreason)"
    echo "  8   Direct CMake build (default flags)"
    echo "  9   Direct CMake build (minimal production flags)"
    echo "  10  CMake multi-module build with version switching"
    echo "  11  Cross-compilation build (sc docker rdk-kirkstone)"
    echo "  12  Generated bindings follow the AIDL files"
    echo "  13  Generated bindings report the frozen version and hash"
    echo "  14  build_modules.sh honours --sdk-dir and the install prefix"
    echo "  15  Multiple versions of a dependency build in one manifest"
    echo "  16  Installed CMake fallback paths exist"
    echo "  17  Every version of one component builds from one manifest"
    echo "      (TEST_COMPONENT=<name>, default videodecoder)"
    echo "  18  Versioned dependencies are compliant; current/ carries no CMake"
    echo "  19  An installed module can be consumed (find_package and pkg-config)"
}

index_of_test_id() {
    local id="$1"
    local i=0
    for test_id in "${TEST_IDS[@]}"; do
        if [ "$test_id" = "$id" ]; then
            echo "$i"
            return 0
        fi
        i=$((i + 1))
    done
    return 1
}

parse_only_ids() {
    local ids="$1"
    IFS=',' read -r -a ONLY_IDS <<< "$ids"
}

should_run_test() {
    local id="$1"
    if [ "${#ONLY_IDS[@]}" -gt 0 ]; then
        for allowed in "${ONLY_IDS[@]}"; do
            if [ "$allowed" = "$id" ]; then
                return 0
            fi
        done
        return 1
    fi
    local idx
    idx=$(index_of_test_id "$id") || return 1
    if [ "$idx" -lt "$START_INDEX" ] || [ "$idx" -gt "$END_INDEX" ]; then
        return 1
    fi
    return 0
}

run_test() {
    local id="$1"
    local name="$2"
    if should_run_test "$id"; then
        echo ""
        echo "========================================"
        echo "🔵 TEST $id: ${name}"
        echo "========================================"
        if "$3"; then
            TESTS_PASSED=$((TESTS_PASSED + 1))
            echo ""
            echo -e "${GREEN}✅ Test $id PASSED${NC}"
        else
            TESTS_FAILED=$((TESTS_FAILED + 1))
            echo ""
            echo -e "${RED}❌ Test $id FAILED${NC}"
        fi
    else
        echo ""
        echo "[$id] ${name} (skipped)"
    fi
}

echo "=== RDK HAL AIDL Build System Validation ==="
echo ""

clean_build_state() {
    # Clean using the actual build scripts
    ./build_interfaces.sh clean >/dev/null 2>&1 || true
    # Also clean CMake artifacts from direct cmake invocations
    rm -rf ./build ./out 2>/dev/null || true
    rm -rf ./CMakeFiles ./CMakeCache.txt ./cmake_install.cmake 2>/dev/null || true
}

ensure_sdk_staged() {
    if [ -f ./out/target/.sdk_ready ]; then
        echo "✅ Binder SDK already staged"
        return 0
    fi
    echo "==> Staging Binder SDK (this may take a minute)..."
    if ./build_interfaces.sh sdk >/tmp/sdk_stage.log 2>&1; then
        warnings=$(grep -ci "warning:" /tmp/sdk_stage.log || echo "0")
        errors=$(grep -ci "error:" /tmp/sdk_stage.log || echo "0")
        echo "✅ SDK staged successfully (warnings: $warnings, errors: $errors)"
        test -f ./out/target/.sdk_ready && echo "✅ SDK marker file created"
    else
        echo "❌ SDK staging failed!"
        tail -20 /tmp/sdk_stage.log
        return 1
    fi
}

# Check one <module>/<version>/interface.yaml against the versioning rules:
# it names its own module, and every import is <module>@<version> where the
# version is a snapshot that exists. A released version imports only released
# versions; current imports only current. Prints one line per fault.
check_interface_yaml() {
    python3 - "$1" "$2" <<'PY'
import pathlib, re, sys
module, version = sys.argv[1], sys.argv[2]
path = pathlib.Path(module) / version / "interface.yaml"
if not path.is_file():
    print(f"{module}/{version}: no interface.yaml"); sys.exit(1)
text = path.read_text()
faults = []
name = re.search(r"^\s+name:\s*(\S+)", text, re.M)
if not name or name.group(1) != module:
    faults.append(f"name is {name.group(1) if name else 'missing'}, expected {module}")
block = re.search(r"^\s+imports:\s*\n((?:\s+-.*\n?)+)", text, re.M)
for line in (block.group(1).splitlines() if block else []):
    m = re.match(r"\s+-\s*([^@\s]+)@(\S+)\s*$", line)
    if not m:
        faults.append(f"import '{line.strip()}' is not <module>@<version>"); continue
    dep, dver = m.groups()
    if version == "current" and dver != "current":
        faults.append(f"current imports released {dep}@{dver}")
    elif version != "current" and dver == "current":
        faults.append(f"released version imports {dep}@current")
    elif not (pathlib.Path(dep) / dver / "interface.yaml").is_file():
        faults.append(f"imports {dep}@{dver}, which does not exist")
for f in faults:
    print(f"{module}/{version}: {f}")
sys.exit(1 if faults else 0)
PY
}

# The <dep> <version> pairs an interface.yaml declares, one per line.
interface_imports() {
    sed -n 's/^[[:space:]]*-[[:space:]]*\([^@[:space:]]*\)@\([^[:space:]]*\)[[:space:]]*$/\1 \2/p' \
        "$1/$2/interface.yaml"
}

verify_module_library() {
    local module="$1"
    local version="${2:-current}"
    local lib_path="./out/target/lib/rdk-halif-aidl/lib${module}-v${version}-cpp.so"
    
    if [ -f "$lib_path" ]; then
        echo "✅ Library exists: $lib_path"
        local size=$(stat -f%z "$lib_path" 2>/dev/null || stat -c%s "$lib_path" 2>/dev/null || echo "unknown")
        echo "   Size: $size bytes"
        return 0
    else
        echo "❌ Library not found: $lib_path"
        return 1
    fi
}

verify_architecture() {
    local lib_path="$1"
    local expected_arch="${2:-}" # Empty means host architecture
    local description="$3"

    echo "==> Verifying architecture for ${description}..."

    # Detect expected host architecture if not specified
    if [ -z "$expected_arch" ]; then
        expected_arch=$(uname -m)
        echo "    Expected architecture: ${expected_arch} (host)"
    else
        echo "    Expected architecture: ${expected_arch}"
    fi

    local files_checked=0
    local matching_files=0
    local mismatched_files=0

    # Check all .so files in the path
    while IFS= read -r -d '' so_file; do
        files_checked=$((files_checked + 1))
        local basename_file=$(basename "$so_file")
        
        # Use file command to check architecture
        local file_output=$(file "$so_file")
        
        echo "    Checking: ${basename_file}"
        
        # Determine if architecture matches expectation
        if [ "$expected_arch" = "ARM" ] || [ "$expected_arch" = "arm" ]; then
            # Expecting ARM architecture
            if echo "$file_output" | grep -Eqi "ARM|armv7|armv8|aarch64"; then
                matching_files=$((matching_files + 1))
                echo "       ✅ ARM architecture confirmed"
            else
                mismatched_files=$((mismatched_files + 1))
                echo "       ❌ Not ARM: $file_output"
            fi
        else
            # Expecting host architecture (x86_64, etc.)
            if echo "$file_output" | grep -Eqi "x86-64|x86_64|ELF 64-bit"; then
                matching_files=$((matching_files + 1))
                echo "       ✅ Host architecture (${expected_arch})"
            elif echo "$file_output" | grep -Eqi "ARM|armv7|armv8|aarch64"; then
                mismatched_files=$((mismatched_files + 1))
                echo "       ❌ ARM detected (expected host ${expected_arch})"
            else
                echo "       ⚠️  Unknown architecture: $file_output"
            fi
        fi
    done < <(find "$lib_path" -name "*.so" -print0 2>/dev/null)

    # Verify results
    echo ""
    echo "    Files checked: ${files_checked}"
    echo "    Matching: ${matching_files}"
    echo "    Mismatched: ${mismatched_files}"

    if [ $files_checked -eq 0 ]; then
        echo "    ❌ No .so files found to verify!"
        return 1
    elif [ $mismatched_files -gt 0 ]; then
        echo "    ❌ Architecture verification FAILED!"
        return 1
    else
        echo "    ✅ All ${matching_files} files verified as ${expected_arch}"
        return 0
    fi
}

print_tree() {
    local path="$1"
    if [ ! -d "$path" ]; then
        echo "❌ Directory not found: $path"
        return 1
    fi
    echo "==> Directory tree: $path"
    if command -v tree >/dev/null 2>&1; then
        tree -L 3 "$path"
    else
        find "$path" -maxdepth 3 -print | sort
    fi
}

START_INDEX=0
END_INDEX=$((${#TEST_IDS[@]} - 1))
ONLY_IDS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --from)
            shift
            start_idx=$(index_of_test_id "${1:-}") || {
                echo "Unknown test ID for --from: ${1:-}"
                list_tests
                exit 1
            }
            START_INDEX="$start_idx"
            ;;
        --to)
            shift
            end_idx=$(index_of_test_id "${1:-}") || {
                echo "Unknown test ID for --to: ${1:-}"
                list_tests
                exit 1
            }
            END_INDEX="$end_idx"
            ;;
        --only)
            shift
            parse_only_ids "${1:-}"
            ;;
        --list)
            list_tests
            exit 0
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            usage
            exit 1
            ;;
    esac
    shift
done

################################################################################
# Test Implementations
################################################################################

test_1() {
    echo "Cleaning all build artifacts..."
    clean_build_state
    echo "✅ Build artifacts cleaned"
    return 0
}

test_2() {
    echo "Checking scripts..."
    test -x ./build_interfaces.sh && echo "✅ build_interfaces.sh exists and is executable"
    test -x ./build_modules.sh && echo "✅ build_modules.sh exists and is executable"
    test -x ./build_binder.sh && echo "✅ build_binder.sh exists and is executable"
    test -x ./freeze_interface.sh && echo "✅ freeze_interface.sh exists and is executable"
    return 0
}

test_3() {
    clean_build_state
    echo "Testing --help flags..."
    ./build_interfaces.sh --help >/dev/null 2>&1 && echo "✅ build_interfaces.sh --help OK"
    ./build_modules.sh --help >/dev/null 2>&1 && echo "✅ build_modules.sh --help OK"
    ./build_binder.sh --help >/dev/null 2>&1 && echo "✅ build_binder.sh --help OK"
    return 0
}

test_4() {
    clean_build_state
    echo "Testing clean operations..."
    ./build_interfaces.sh clean >/dev/null 2>&1 && echo "✅ build_interfaces.sh clean OK"
    test ! -d ./out && echo "✅ out/ directory cleaned"
    ./build_modules.sh clean >/dev/null 2>&1 && echo "✅ build_modules.sh clean OK"
    test ! -d ./out && echo "✅ out/ directory cleaned (modules)"
    return 0
}

test_5() {
    clean_build_state
    echo "Staging Binder SDK (Stage 1 only)..."
    echo "This stages the pre-built SDK from build-tools/linux_binder_idl"
    echo ""
    
    if ! ensure_sdk_staged; then
        return 1
    fi
    
    # Verify SDK contents
    echo ""
    echo "Verifying SDK contents..."
    test -d ./out/target/lib && echo "✅ SDK lib directory exists"
    test -d ./out/target/lib/binder && echo "✅ Binder library directory exists"
    test -f ./out/target/lib/binder/libbinder.so && echo "✅ libbinder.so exists"
    test -f ./out/target/lib/binder/libutils.so && echo "✅ libutils.so exists"
    
    # Verify x86/host architecture
    echo ""
    if ! verify_architecture ./out/target/lib/binder "" "x86 Binder SDK"; then
        return 1
    fi
    
    echo ""
    print_tree ./out/target
    
    return 0
}

test_6() {
    clean_build_state
    echo "Production module build using ./build_modules.sh all..."
    echo "This tests Stage 3 only (compilation of pre-generated code)"
    echo ""
    
    # Ensure SDK is staged first
    if ! ensure_sdk_staged; then
        return 1
    fi
    
    echo ""
    echo "Building all HAL modules..."
    if ./build_modules.sh all >/tmp/build_modules.log 2>&1; then
        warnings=$(grep -ci "warning:" /tmp/build_modules.log || echo "0")
        errors=$(grep -ci "error:" /tmp/build_modules.log || echo "0")
        echo "✅ Module build completed (warnings: $warnings, errors: $errors)"
    else
        echo "❌ Module build failed!"
        tail -30 /tmp/build_modules.log
        return 1
    fi
    
    echo ""
    echo "Verifying output libraries..."
    local modules_found=0
    for lib in ./out/target/lib/rdk-halif-aidl/*.so; do
        if [ -f "$lib" ]; then
            modules_found=$((modules_found + 1))
            echo "✅ $(basename "$lib")"
        fi
    done
    
    if [ $modules_found -eq 0 ]; then
        echo "❌ No module libraries found!"
        echo ""
        echo "Last 50 lines of build log:"
        tail -50 /tmp/build_modules.log
        return 1
    fi
    
    if [ ! -f ./out/target/include/halcompat/current/halcompat.h ] \
        || [ ! -f ./out/build/include/halcompat/current/include/halcompat.h ] \
        || compgen -G './out/target/lib/rdk-halif-aidl/libhalcompat-*.so' >/dev/null; then
        echo "❌ halcompat must install and stage its header without producing a library"
        return 1
    fi
    echo "✅ halcompat header installed and staged without a library"

    echo "✅ Total modules built: $modules_found"
    
    # Verify host architecture
    echo ""
    if ! verify_architecture ./out/target/lib/rdk-halif-aidl "" "build_modules.sh"; then
        return 1
    fi
    
    echo ""
    print_tree ./out/target/lib/rdk-halif-aidl
    
    return 0
}

test_7() {
    clean_build_state
    echo "Development build using ./build_interfaces.sh bootreason..."
    echo "This tests all 3 stages: SDK staging + AIDL generation + compilation"
    echo ""
    
    if ./build_interfaces.sh bootreason >/tmp/build_interfaces.log 2>&1; then
        warnings=$(grep -ci "warning:" /tmp/build_interfaces.log || echo "0")
        errors=$(grep -ci "error:" /tmp/build_interfaces.log || echo "0")
        echo "✅ Development build completed (warnings: $warnings, errors: $errors)"
    else
        echo "❌ Development build failed!"
        tail -30 /tmp/build_interfaces.log
        return 1
    fi
    
    echo ""
    echo "Verifying outputs..."
    test -d ./bootreason/current/include && echo "✅ C++ headers generated (bootreason/current/include)"
    test -d ./bootreason/current/src && echo "✅ C++ sources generated (bootreason/current/src)"
    verify_module_library bootreason || return 1
    
    echo ""
    print_tree ./out/target/lib/rdk-halif-aidl
    
    return 0
}

test_8() {
    clean_build_state
    echo "Direct CMake build with default flags..."
    echo "This tests the CMake build system directly"
    echo ""
    
    # Ensure SDK is staged
    if ! ensure_sdk_staged; then
        return 1
    fi
    
    echo ""
    echo "==> cmake -S . -B build/current -DINTERFACE_TARGET=bootreason"
    if cmake -S . -B build/current \
        -DBUILD_MODULES_MODE=ON \
        -DINTERFACE_TARGET=bootreason \
        >/tmp/cmake_config.log 2>&1; then
        echo "✅ CMake configuration successful"
    else
        echo "❌ CMake configuration failed!"
        tail -20 /tmp/cmake_config.log
        return 1
    fi
    
    echo ""
    echo "==> cmake --build build/current -- -j$(nproc)"
    if cmake --build build/current -- -j"$(nproc)" \
        >/tmp/cmake_build.log 2>&1; then
        warnings=$(grep -ci "warning:" /tmp/cmake_build.log || echo "0")
        errors=$(grep -ci "error:" /tmp/cmake_build.log || echo "0")
        echo "✅ CMake build completed (warnings: $warnings, errors: $errors)"
    else
        echo "❌ CMake build failed!"
        tail -20 /tmp/cmake_build.log
        return 1
    fi
    
    echo ""
    echo "==> cmake --install build/current"
    if cmake --install build/current >/tmp/cmake_install.log 2>&1; then
        echo "✅ CMake install successful"
    else
        echo "❌ CMake install failed!"
        tail -20 /tmp/cmake_install.log
        return 1
    fi
    
    echo ""
    echo "Verifying outputs..."
    verify_module_library bootreason || return 1
    
    return 0
}

test_9() {
    clean_build_state
    echo "Direct CMake build with minimal production flags..."
    echo "Simulates production Yocto build with minimal configuration"
    echo ""
    
    # Ensure SDK is staged
    if ! ensure_sdk_staged; then
        return 1
    fi
    
    echo ""
    echo "==> cmake -S . -B build/production"
    if cmake -S . -B build/production \
        -DBUILD_MODULES_MODE=ON \
        -DCMAKE_BUILD_TYPE=Release \
        >/tmp/cmake_prod_config.log 2>&1; then
        echo "✅ CMake production configuration successful"
    else
        echo "❌ CMake production configuration failed!"
        tail -20 /tmp/cmake_prod_config.log
        return 1
    fi
    
    echo ""
    echo "==> cmake --build build/production -- -j$(nproc)"
    if cmake --build build/production -- -j"$(nproc)" \
        >/tmp/cmake_prod_build.log 2>&1; then
        warnings=$(grep -ci "warning:" /tmp/cmake_prod_build.log || echo "0")
        errors=$(grep -ci "error:" /tmp/cmake_prod_build.log || echo "0")
        echo "✅ CMake production build completed (warnings: $warnings, errors: $errors)"
    else
        echo "❌ CMake production build failed!"
        tail -20 /tmp/cmake_prod_build.log
        return 1
    fi
    
    echo ""
    echo "==> cmake --install build/production"
    if cmake --install build/production >/tmp/cmake_prod_install.log 2>&1; then
        echo "✅ CMake production install successful"
    else
        echo "❌ CMake production install failed!"
        tail -20 /tmp/cmake_prod_install.log
        return 1
    fi
    
    echo ""
    echo "Verifying all module outputs..."
    local modules_found=0
    for lib in ./out/target/lib/rdk-halif-aidl/*.so; do
        if [ -f "$lib" ]; then
            modules_found=$((modules_found + 1))
        fi
    done
    
    if [ $modules_found -eq 0 ]; then
        echo "❌ No module libraries found!"
        echo ""
        echo "Last 50 lines of build log:"
        tail -50 /tmp/cmake_prod_build.log
        return 1
    fi
    
    echo "✅ Total modules built: $modules_found"
    
    # Verify architecture
    echo ""
    if ! verify_architecture ./out/target/lib/rdk-halif-aidl "" "production CMake build"; then
        return 1
    fi
    
    echo ""
    print_tree ./out/target/lib/rdk-halif-aidl
    
    return 0
}

test_10() {
    clean_build_state
    echo "CMake multi-module build with version switching..."
    echo "Tests building different modules and version handling"
    echo ""
    
    # Ensure SDK is staged
    if ! ensure_sdk_staged; then
        return 1
    fi
    
    # Test 1: Build bootreason module
    echo ""
    echo "==> Test 10.1: Build bootreason module (current version)"
    if cmake -S . -B build/test10-bootreason \
        -DBUILD_MODULES_MODE=ON \
        -DINTERFACE_TARGET=bootreason \
        -DINTERFACE_VERSION=current \
        >/tmp/cmake_test10_boot_config.log 2>&1 && \
       cmake --build build/test10-bootreason -- -j"$(nproc)" \
        >/tmp/cmake_test10_boot_build.log 2>&1 && \
       cmake --install build/test10-bootreason \
        >/tmp/cmake_test10_boot_install.log 2>&1; then
        echo "✅ Boot module build successful"
        verify_module_library bootreason || return 1
    else
        echo "❌ Boot module build failed!"
        return 1
    fi
    
    # Test 2: Build hdmicec module (no HAL imports)
    echo ""
    echo "==> Test 10.2: Build hdmicec module (current version)"
    if cmake -S . -B build/test10-hdmicec \
        -DBUILD_MODULES_MODE=ON \
        -DINTERFACE_TARGET=hdmicec \
        -DINTERFACE_VERSION=current \
        >/tmp/cmake_test10_hdmicec_config.log 2>&1 && \
       cmake --build build/test10-hdmicec -- -j"$(nproc)" \
        >/tmp/cmake_test10_hdmicec_build.log 2>&1 && \
       cmake --install build/test10-hdmicec \
        >/tmp/cmake_test10_hdmicec_install.log 2>&1; then
        echo "✅ Common module build successful"
        verify_module_library hdmicec || return 1
    else
        echo "❌ HDMI CEC module build failed!"
        return 1
    fi
    
    # Test 3: Build deviceinfo module
    echo ""
    echo "==> Test 10.3: Build deviceinfo module (current version)"
    if cmake -S . -B build/test10-deviceinfo \
        -DBUILD_MODULES_MODE=ON \
        -DINTERFACE_TARGET=deviceinfo \
        -DINTERFACE_VERSION=current \
        >/tmp/cmake_test10_deviceinfo_config.log 2>&1 && \
       cmake --build build/test10-deviceinfo -- -j"$(nproc)" \
        >/tmp/cmake_test10_deviceinfo_build.log 2>&1 && \
       cmake --install build/test10-deviceinfo \
        >/tmp/cmake_test10_deviceinfo_install.log 2>&1; then
        echo "✅ Deviceinfo module build successful"
        verify_module_library deviceinfo || return 1
    else
        echo "❌ Deviceinfo module build failed!"
        return 1
    fi
    
    # Test 4: Build with CMAKE_BUILD_TYPE variations
    echo ""
    echo "==> Test 10.4: Build with CMAKE_BUILD_TYPE=Debug"
    if cmake -S . -B build/test10-debug \
        -DBUILD_MODULES_MODE=ON \
        -DINTERFACE_TARGET=firmwareupdate \
        -DINTERFACE_VERSION=current \
        -DCMAKE_BUILD_TYPE=Debug \
        >/tmp/cmake_test10_debug_config.log 2>&1 && \
       cmake --build build/test10-debug -- -j"$(nproc)" \
        >/tmp/cmake_test10_debug_build.log 2>&1; then
        echo "✅ Debug build successful"
        test -f ./out/target/lib/rdk-halif-aidl/libfirmwareupdate-vcurrent-cpp.so && echo "✅ Debug library created"
    else
        echo "❌ Debug build failed!"
        return 1
    fi
    
    echo ""
    echo "✅ All multi-module tests passed"
    
    return 0
}

test_11() {
    echo "Cross-compilation build using Docker (RDK Kirkstone ARM toolchain)..."
    echo "This test builds the SDK with ARM compiler, then builds modules with ARM compiler"
    echo "All outputs (SDK + modules) are verified to be ARM architecture"
    echo ""
    
    # Step 1: Check if sc command is available
    echo "==> Step 1: Checking for 'sc' command..."
    if ! command -v sc &> /dev/null; then
        echo "❌ 'sc' command not found - install sc to run the cross-compile test"
        return 1
    fi
    echo "✅ 'sc' command available"
    echo ""
    
    # Step 2: Check if rdk-kirkstone image exists
    echo "==> Step 2: Checking for rdk-kirkstone Docker image..."
    if ! sc docker list 2>/dev/null | grep -q "rdk-kirkstone"; then
        echo "❌ rdk-kirkstone Docker image not found via 'sc docker list'"
        return 1
    fi
    echo "✅ rdk-kirkstone Docker image available"
    echo ""
    
    # Get current directory for docker mount
    local current_dir=$(pwd)
    
    # Step 3: Clean build state
    echo "==> Step 3: Cleaning build state..."
    clean_build_state
    echo "✅ Build state cleaned"
    echo ""
    
    # Step 4: Build ARM Binder SDK using direct CMake (production method)
    echo "==> Step 4: Building ARM Binder SDK with CMake..."
    echo "Note: SDK is rebuilt with ARM toolchain using direct CMake commands"
    echo "      This replicates the production build workflow (like production-build.sh)"
    echo ""
    echo "Build steps:"
    echo "  1. cmake -S build-tools/linux_binder_idl -B build/binder ..."
    echo "  2. cmake --build build/binder"
    echo "  3. cmake --install build/binder (to out/target/lib/binder/)"
    echo ""
    echo "=========================================="
    echo "Starting ARM SDK build..."
    echo "This will take several minutes. Build log: /tmp/arm_sdk_build.log"
    echo "=========================================="
    echo ""
    
    # Build ARM Binder SDK using direct CMake commands (production method)
    # This replicates what production-build.sh does
    # Note: CC/CXX/CFLAGS/CXXFLAGS/LDFLAGS come from RDK environment-setup script
    if sc docker run --local rdk-kirkstone \
        ". /opt/toolchains/rdk-glibc-x86_64-arm-toolchain/environment-setup-armv7vet2hf-neon-oe-linux-gnueabi; \
        unset CMAKE_TOOLCHAIN_FILE OECORE_NATIVE_SYSROOT OECORE_TARGET_SYSROOT; \
        cd ${current_dir}; \
        CC=\"\${CC}\" CXX=\"\${CXX}\" \
        CFLAGS=\"\${CFLAGS}\" CXXFLAGS=\"\${CXXFLAGS}\" LDFLAGS=\"\${LDFLAGS}\" \
        cmake -S build-tools/linux_binder_idl -B build/binder \
          -DCMAKE_INSTALL_PREFIX=${current_dir}/out/target \
          -DCMAKE_INSTALL_LIBDIR=lib/binder \
          -DBUILD_HOST_AIDL=OFF \
          -DBINDER_PROTOCOL=${HALIF_BINDER_PROTOCOL} \
          -DCMAKE_BUILD_TYPE=Release && \
        cmake --build build/binder -- -j\$(nproc) && \
        cmake --install build/binder" \
        >/tmp/arm_sdk_build.log 2>&1; then
        echo "✅ ARM Binder SDK built successfully"
        echo ""

        # The wire protocol is compiled into libbinder, so verify the artifact
        # rather than trusting the switch. Parcel::ipcSetDataReference takes a
        # const binder_size_t*, and the protocol selects that type's width, so
        # the mangled third parameter names the protocol the library speaks:
        # PKy (const unsigned long long*) is 8, PKj (const unsigned int*) is 7.
        local sdk_lib="${current_dir}/out/target/lib/binder/libbinder.so"
        local want_proto="${HALIF_BINDER_PROTOCOL}"
        local sym=""
        [ -f "${sdk_lib}" ] && sym=$(grep -ao 'ipcSetDataReferenceEPKh[jm]PK[yj]' "${sdk_lib}" | head -n 1 || true)
        local got_proto
        case "${sym}" in
            *PKy) got_proto=8 ;;
            *PKj) got_proto=7 ;;
            *)    got_proto="undetermined" ;;
        esac
        if [ "${got_proto}" = "${want_proto}" ]; then
            echo "✅ ARM Binder SDK speaks protocol ${got_proto}, as requested"
            echo ""
        else
            echo "❌ ARM Binder SDK speaks protocol ${got_proto}, expected ${want_proto}"
            echo "   libbinder compares protocol versions for exact equality when it"
            echo "   opens the driver. A mismatch is not caught at build time - every"
            echo "   binder process terminates at startup on the device."
            echo "   Library: ${sdk_lib}"
            return 1
        fi
    else
        echo "❌ ARM SDK build FAILED!"
        echo ""
        echo "Last 40 lines of SDK build:"
        tail -40 /tmp/arm_sdk_build.log
        echo ""
        echo "Full log: /tmp/arm_sdk_build.log"
        return 1
    fi
    
    # Create .sdk_ready marker file for CMake to detect
    touch "${current_dir}/out/target/.sdk_ready"
    echo "✅ Created SDK marker: ${current_dir}/out/target/.sdk_ready"
    echo ""
    
    # Step 5: Cross-compile released component snapshots for ARM (production path)
    echo "==> Step 5: Cross-compiling released component snapshots for ARM..."
    echo "Per-component snapshots (pre-generated C++, no codegen), against the ARM SDK"
    echo ""
    echo "Build steps (per <module>/<version>):"
    echo "  1. cmake -S <module>/<version> -B build/arm-<module> -DBINDER_SDK_DIR=out/target ..."
    echo "  2. cmake --build build/arm-<module>"
    echo "  3. install lib<module>-v<version>-cpp.so -> out/target/lib/rdk-halif-aidl/"
    echo ""
    echo "=========================================="
    echo "Starting ARM component cross-compile..."
    echo "Build log: /tmp/arm_module_build.log"
    echo "=========================================="
    echo ""
    
    # Cross-compile released component SNAPSHOTS for ARM - the PRODUCTION path that
    # an integrator uses. Each <module>/<version> has a self-contained CMakeLists
    # that compiles the committed, pre-generated C++ against the staged Binder SDK:
    # no AIDL codegen and no host AIDL tool are involved. (The top-level codegen
    # build is the developer path and is NOT the cross/production path - see the
    # top-level CMakeLists message and docs/standards/build_integration.md.)
    #
    # Build a dependency chain - common (no deps), then hdmicec (links common) - so
    # this also exercises inter-component staging.
    local ARM_LIBDIR="out/target/lib/rdk-halif-aidl"
    local ARM_INCDIR="out/target/include/rdk-halif-aidl"
    if sc docker run --local rdk-kirkstone \
        ". /opt/toolchains/rdk-glibc-x86_64-arm-toolchain/environment-setup-armv7vet2hf-neon-oe-linux-gnueabi; \
        unset CMAKE_TOOLCHAIN_FILE; \
        cd ${current_dir}; set -e; \
        mkdir -p ${ARM_LIBDIR} ${ARM_INCDIR}; \
        for cv in 'common 0.2.0.0' 'hdmicec 0.1.0.0'; do \
          set -- \$cv; comp=\$1; ver=\$2; \
          echo \"-- cross-compiling \$comp@\$ver for ARM --\"; \
          cmake -S \$comp/\$ver -B build/arm-\$comp \
            -DBINDER_SDK_DIR=${current_dir}/out/target \
            -DBINDER_SDK_INCLUDE_DIR=${current_dir}/out/target \
            -DHALIF_LIB_DIR=${current_dir}/${ARM_LIBDIR} \
            -DHALIF_INCLUDE_DIR=${current_dir}/${ARM_INCDIR}; \
          cmake --build build/arm-\$comp -- -j\$(nproc); \
          install -m 0755 build/arm-\$comp/lib\$comp-v\$ver-cpp.so ${current_dir}/${ARM_LIBDIR}/; \
          mkdir -p ${current_dir}/${ARM_INCDIR}/\$comp/\$ver; \
          cp -r \$comp/\$ver/include ${current_dir}/${ARM_INCDIR}/\$comp/\$ver/; \
        done" \
        >/tmp/arm_module_build.log 2>&1; then
        echo "✅ ARM component snapshots cross-compiled + staged"
        echo ""
    else
        echo "❌ ARM component cross-compile FAILED!"
        echo ""
        echo "Last 40 lines:"
        tail -40 /tmp/arm_module_build.log
        echo ""
        echo "Full log: /tmp/arm_module_build.log"
        return 1
    fi
    
    # Step 6: Verify output directory exists (default path)
    echo "==> Step 6: Verifying ARM build outputs (default paths)..."
    if [ ! -d "${current_dir}/out/target/lib/rdk-halif-aidl" ]; then
        echo "❌ HAL library directory not found: ${current_dir}/out/target/lib/rdk-halif-aidl"
        echo ""
        echo "Contents of out/target/lib:"
        ls -la "${current_dir}/out/target/lib" 2>&1 || echo "Directory doesn't exist"
        return 1
    fi
    echo "✅ Default output directory exists: ${current_dir}/out/target/lib/rdk-halif-aidl"
    echo ""
    
    # Step 7: Count and list built libraries (default path)
    echo "==> Step 7: Listing built ARM libraries (default paths)..."
    local lib_count=$(find "${current_dir}/out/target/lib/rdk-halif-aidl" -name "*.so" 2>/dev/null | wc -l)
    if [ $lib_count -eq 0 ]; then
        echo "❌ No .so files found in ${current_dir}/out/target/lib/rdk-halif-aidl"
        echo ""
        echo "Directory contents:"
        ls -la "${current_dir}/out/target/lib/rdk-halif-aidl"
        return 1
    fi
    
    echo "Found ${lib_count} HAL libraries:"
    ls -lh "${current_dir}/out/target/lib/rdk-halif-aidl"/*.so
    echo ""
    
    # Step 8: Verify ARM architecture of built libraries
    echo "==> Step 8: Verifying HAL module ARM architecture (default paths)..."
    if ! verify_architecture "${current_dir}/out/target/lib/rdk-halif-aidl" "ARM" "Docker cross-compilation"; then
        return 1
    fi
    echo ""
    
    # Step 9: custom install path override. HALIF_INSTALL_LIBDIR relocates a
    # snapshot's install destination (bootreason links no HAL siblings, so it needs
    # no dependency staging) - the overridable-install contract from the README.
    echo "==> Step 9: Testing custom install path override (HALIF_INSTALL_LIBDIR)..."
    echo "Build log: /tmp/arm_module_build_custom.log"
    echo ""
    rm -rf "${current_dir}/build/arm-custom" "${current_dir}/out/target/lib/custom_test" >/dev/null 2>&1
    if sc docker run --local rdk-kirkstone \
        ". /opt/toolchains/rdk-glibc-x86_64-arm-toolchain/environment-setup-armv7vet2hf-neon-oe-linux-gnueabi; \
        unset CMAKE_TOOLCHAIN_FILE; \
        cd ${current_dir}; set -e; \
        cmake -S bootreason/0.1.0.0 -B build/arm-custom \
          -DBINDER_SDK_DIR=${current_dir}/out/target \
          -DBINDER_SDK_INCLUDE_DIR=${current_dir}/out/target \
          -DHALIF_INSTALL_LIBDIR=lib/custom_test \
          -DCMAKE_INSTALL_PREFIX=${current_dir}/out/target; \
        cmake --build build/arm-custom -- -j\$(nproc); \
        cmake --install build/arm-custom" \
        >/tmp/arm_module_build_custom.log 2>&1; then
        echo "✅ Custom path build successful"
        echo ""
    else
        echo "❌ Custom path build FAILED!"
        tail -40 /tmp/arm_module_build_custom.log
        return 1
    fi
    
    # Verify custom path was actually used
    if [ ! -d "${current_dir}/out/target/lib/custom_test" ]; then
        echo "❌ Custom library directory not found: ${current_dir}/out/target/lib/custom_test"
        echo "   Override mechanism is not working!"
        return 1
    fi
    
    local custom_lib_count=$(find "${current_dir}/out/target/lib/custom_test" -name "*.so" 2>/dev/null | wc -l)
    if [ $custom_lib_count -eq 0 ]; then
        echo "❌ No libraries found in custom path!"
        return 1
    fi
    
    echo "✅ Custom install path override verified: ${custom_lib_count} library in lib/custom_test/"
    ls -lh "${current_dir}/out/target/lib/custom_test"/*.so
    echo ""
    
    # Clean up custom test directory
    rm -rf "${current_dir}/out/target/lib/custom_test" "${current_dir}/build/arm-custom" >/dev/null 2>&1
    
    # Step 10: Verify ARM architecture of Binder SDK libraries
    echo "==> Step 10: Verifying Binder SDK ARM architecture..."
    if ! verify_architecture "${current_dir}/out/target/lib/binder" "ARM" "ARM Binder SDK"; then
        echo "⚠️  Warning: Binder SDK libraries are not ARM architecture"
        echo "    This means the SDK was not built correctly with ARM toolchain"
        return 1
    fi
    echo ""
    
    # Step 11: Summary
    echo "==> Step 11: Cross-compilation summary..."
    echo "✅ ARM Binder SDK: ${current_dir}/out/target/lib/binder/"
    echo "✅ ARM HAL Libraries (default): ${lib_count} modules in ${current_dir}/out/target/lib/rdk-halif-aidl/"
    echo "✅ Custom path override: Verified working"
    
    echo ""
    print_tree "${current_dir}/out/target/lib"
    
    echo ""
    echo "=========================================="
    echo "✅ Test 11 PASSED - ARM cross-compilation successful"
    echo "=========================================="

    # Clean up the ARM artifacts: they live in the shared out/, and leaving an ARM
    # Binder SDK there would make the later host-architecture tests (e.g. Test 12's
    # Yocto build) link against the wrong-arch SDK. Wiping out/ makes the next test
    # that needs a host SDK rebuild it.
    clean_build_state

    return 0
}

test_12() {
    clean_build_state
    echo "Generated C++ bindings are tracked by the build..."
    echo "Tests that they are regenerated only when needed and never left stale"
    echo ""

    if ! ensure_sdk_staged; then
        return 1
    fi

    local aidl_dir=./bootreason/current/com/rdk/hal/bootreason
    local gen_src=./bootreason/current/src/com/rdk/hal/bootreason
    local gen_inc=./bootreason/current/include/com/rdk/hal/bootreason
    local build_dir=build/test12
    local log=/tmp/cmake_test12.log
    local result=0

    # Counts how often the generator ran during one build.
    generations() {
        cmake --build "$build_dir" -- -j"$(nproc)" 2>&1 | tee "$log" | grep -c "Generating C++ bindings" || true
    }

    cmake -S . -B "$build_dir" -DBUILD_MODULES_MODE=ON -DINTERFACE_TARGET=bootreason >"$log" 2>&1 || {
        echo "❌ CMake configuration failed!"; tail -20 "$log"; return 1
    }

    echo "==> First build generates the bindings"
    if [ "$(generations)" -ge 1 ] && [ -f "$gen_src/IBootReason.cpp" ] \
        && [ -f "$gen_inc/BnBootReason.h" ] && [ -f "$gen_inc/BpBootReason.h" ] \
        && [ -f "$gen_inc/BnBootCause.h" ]; then
        echo "✅ Bindings generated"
    else
        echo "❌ Bindings were not generated"; return 1
    fi

    echo "==> Second build with nothing changed does not regenerate"
    if [ "$(generations)" -eq 0 ]; then
        echo "✅ Generator not re-run"
    else
        echo "❌ Generator re-run without any changed input"; result=1
    fi

    echo "==> A new AIDL type gets its files"
    printf 'package com.rdk.hal.bootreason;\n\n@VintfStability\nenum Test12Type {\n    A = 0,\n}\n' >"$aidl_dir/Test12Type.aidl"
    generations >/dev/null
    if [ -f "$gen_src/Test12Type.cpp" ] && [ -f "$gen_inc/Test12Type.h" ] \
        && [ -f "$gen_inc/BnTest12Type.h" ] && [ -f "$gen_inc/BpTest12Type.h" ]; then
        echo "✅ Source, header, Bn and Bp header generated"
    else
        echo "❌ Files of the new type are missing"; result=1
    fi

    echo "==> Removing the type removes its files"
    rm -f "$aidl_dir/Test12Type.aidl"
    generations >/dev/null
    if ls "$gen_src" "$gen_inc" | grep -q "Test12Type"; then
        echo "❌ Stale files of the removed type remain"; result=1
    else
        echo "✅ No stale files"
    fi

    # Leave the generated files matching the AIDL sources again.
    rm -f "$aidl_dir/Test12Type.aidl"
    return $result
}

test_13() {
    clean_build_state
    echo "Generated bindings report the frozen version and hash..."
    echo ""

    if ! ensure_sdk_staged; then
        return 1
    fi

    local iface_dir=./bootreason/current
    local gen_inc=$iface_dir/include/com/rdk/hal/bootreason/IBootReason.h
    local build_dir=build/test13
    local log=/tmp/cmake_test13.log
    local hash="0123456789abcdef0123456789abcdef01234567"
    local result=0

    restore() {
        rm -f "$iface_dir/.hash"
        git checkout -- "$iface_dir/interface.yaml" ./bootreason/metadata.yaml
        cmake -S . -B "$build_dir" -DBUILD_MODULES_MODE=ON -DINTERFACE_TARGET=bootreason >/dev/null 2>&1
        cmake --build "$build_dir" -- -j"$(nproc)" >/dev/null 2>&1
    }
    configure() {
        cmake -S . -B "$build_dir" -DBUILD_MODULES_MODE=ON -DINTERFACE_TARGET=bootreason >"$log" 2>&1
    }

    configure && cmake --build "$build_dir" -- -j"$(nproc)" >>"$log" 2>&1 || {
        echo "❌ Initial build failed!"; tail -20 "$log"; return 1
    }

    echo "==> Unfrozen interface reports version 1 and 'notfrozen'"
    if grep -q 'VERSION = 1;' "$gen_inc" && grep -q 'HASH = "notfrozen"' "$gen_inc"; then
        echo "✅ Defaults used"
    else
        echo "❌ Unexpected defaults"; result=1
    fi

    echo "==> A pinned version without a hash is rejected"
    sed -i 's/^  name: bootreason$/&\n  version: 2000/' "$iface_dir/interface.yaml"
    if configure; then
        echo "❌ Configure accepted a version without a hash"; result=1
    elif grep -q "requires a .hash" "$log"; then
        echo "✅ Rejected"
    else
        echo "❌ Rejected for the wrong reason"; tail -10 "$log"; result=1
    fi

    echo "==> A frozen interface reports its version and hash"
    printf '%s\n' "$hash" >"$iface_dir/.hash"
    if configure && cmake --build "$build_dir" -- -j"$(nproc)" >>"$log" 2>&1 \
        && grep -q 'VERSION = 2000;' "$gen_inc" && grep -q "HASH = \"$hash\"" "$gen_inc"; then
        echo "✅ Version and hash regenerated"
    else
        echo "❌ Version and hash not reflected"; tail -10 "$log"; result=1
    fi

    echo "==> A version that is not a positive integer is rejected"
    sed -i 's/^  version: 2000$/  version: abc/' "$iface_dir/interface.yaml"
    if configure; then
        echo "❌ Configure accepted a non-numeric version"; result=1
    else
        echo "✅ Rejected"
    fi

    echo "==> A development build of a frozen component reports the next ordinal"
    rm -f "$iface_dir/.hash"
    git checkout -- "$iface_dir/interface.yaml"
    sed -i 's/^version: .*/version: 1.0.3.0/' ./bootreason/metadata.yaml
    if configure && cmake --build "$build_dir" -- -j"$(nproc)" >>"$log" 2>&1 \
        && grep -q 'VERSION = 5;' "$gen_inc" && grep -q 'HASH = "notfrozen"' "$gen_inc"; then
        echo "✅ Released 1.0.3.0 (ordinal 4): development build reports 5"
    else
        echo "❌ Development build of a frozen component does not report the next ordinal"; tail -10 "$log"; result=1
    fi

    restore
    return $result
}

test_14() {
    clean_build_state
    echo "build_modules.sh honours --sdk-dir and a caller's install prefix..."
    echo ""

    if ! ensure_sdk_staged; then
        return 1
    fi

    local work=/tmp/test14
    local sdk=$work/sdk
    local build_dir=$work/build
    local prefix=$work/prefix
    local log=$work/log
    local result=0

    rm -rf "$work"
    mkdir -p "$sdk"
    ln -s "$PWD/out/target/lib" "$sdk/lib"
    touch "$sdk/.sdk_ready"

    echo "==> --sdk-dir selects the Binder libraries"
    ./build_modules.sh bootreason --sdk-dir "$sdk" --build-dir "$build_dir" >"$log" 2>&1 || {
        echo "❌ Build failed"; tail -20 "$log"; rm -rf "$work"; return 1
    }
    if grep -q "^Binder_LIBRARY:FILEPATH=$sdk/" "$build_dir/CMakeCache.txt"; then
        echo "✅ Binder found below the given SDK directory"
    else
        echo "❌ Binder not taken from the SDK directory"
        grep "^Binder_LIBRARY" "$build_dir/CMakeCache.txt"; result=1
    fi

    echo "==> A caller's CMAKE_INSTALL_PREFIX is not overridden"
    cmake -S . -B "$build_dir" -DCMAKE_INSTALL_PREFIX="$prefix" >"$log" 2>&1 \
        && cmake --install "$build_dir" >>"$log" 2>&1 \
        && [ -n "$(find "$prefix" -name 'libbootreason-vcurrent-cpp.so' 2>/dev/null)" ]
    if [ $? -eq 0 ]; then
        echo "✅ Installed to the given prefix"
    else
        echo "❌ Not installed to the given prefix"; tail -10 "$log"; result=1
    fi

    rm -rf "$work"
    return $result
}

test_15() {
    clean_build_state
    echo "The same dependency can be built at multiple versions..."
    echo ""

    if ! ensure_sdk_staged; then
        return 1
    fi

    local work
    work="$(mktemp -d "${TMPDIR:-/tmp}/rdk-halif-multiversion.XXXXXX")" || return 1
    local manifest="$work/versions.yaml"
    local build_dir="$work/build"
    local log="$work/build.log"

    cat >"$manifest" <<'EOF'
components:
  hdmicec: 0.1.0.0
  hdmiinput: 0.2.0.0
EOF

    if ! cmake -S . -B "$build_dir" \
        -DBUILD_MODULES_MODE=ON \
        -DCMAKE_PREFIX_PATH="$PWD/out/target" \
        -DINTERFACE_RELEASE_FILE="$manifest" >"$log" 2>&1; then
        echo "❌ CMake configuration failed"
        tail -20 "$log"
        rm -rf "$work"
        return 1
    fi

    if ! cmake --build "$build_dir" --target \
        hdmicec-v0.1.0.0-cpp hdmiinput-v0.2.0.0-cpp >>"$log" 2>&1; then
        echo "❌ Build failed"
        tail -20 "$log"
        rm -rf "$work"
        return 1
    fi

    echo "✅ Built hdmicec/common@0.2.0.0 and hdmiinput/common@0.3.0.0"
    rm -rf "$work"
    return 0
}

test_16() {
    clean_build_state
    echo "Installed CMake fallback paths point to installed files..."
    echo ""

    if ! ensure_sdk_staged; then
        return 1
    fi

    local work
    work="$(mktemp -d "${TMPDIR:-/tmp}/rdk-halif-config-paths.XXXXXX")" || return 1
    local prefix="$work/prefix"
    local build_dir="$work/build"
    local log="$work/build.log"

    if ! cmake -S . -B "$build_dir" \
        -DBUILD_MODULES_MODE=ON \
        -DCMAKE_PREFIX_PATH="$PWD/out/target" \
        -DCMAKE_INSTALL_PREFIX="$prefix" \
        -DINTERFACE_TARGET=common \
        -DINTERFACE_VERSION=0.3.0.0 >"$log" 2>&1 \
        || ! cmake --build "$build_dir" --target common-v0.3.0.0-cpp >>"$log" 2>&1 \
        || ! cmake --install "$build_dir" >>"$log" 2>&1; then
        echo "❌ Build or install failed"
        tail -20 "$log"
        rm -rf "$work"
        return 1
    fi

    local config
    config="$(find "$prefix" -name RdkHalifAidlCommonConfig.cmake -print -quit)"
    if [ -z "$config" ] || ! python3 - "$config" "$prefix" <<'PY'
import pathlib
import re
import sys

config = pathlib.Path(sys.argv[1]).read_text()
prefix = sys.argv[2]
paths = re.findall(r'RDK_HALIF_AIDL_COMMON_(?:SRC|HEADER)_FILES "([^"]+)"', config)
files = [path for group in paths for path in group.split(";")]
files = [path.replace("${PACKAGE_PREFIX_DIR}", prefix) for path in files]
raise SystemExit(0 if files and all(pathlib.Path(path).is_file() for path in files) else 1)
PY
    then
        echo "❌ Installed fallback paths are invalid"
        rm -rf "$work"
        return 1
    fi

    echo "✅ Installed source and header fallback paths exist"
    rm -rf "$work"
    return 0
}

# Every released version of one component, plus current, listed in one
# manifest: the shared CMake must build and install each of them, so the
# per-snapshot CMakeLists.txt files are never needed.
test_17() {
    clean_build_state
    local module="${TEST_COMPONENT:-videodecoder}"
    echo "Every version of ${module} builds from one manifest..."
    echo ""

    if [ ! -d "$module/current" ]; then
        echo "❌ Unknown component: $module"
        return 1
    fi
    if ! ensure_sdk_staged; then
        return 1
    fi

    local work
    work="$(mktemp -d "${TMPDIR:-/tmp}/rdk-halif-allversions.XXXXXX")" || return 1
    local manifest="$work/versions.yaml"
    local prefix="$work/prefix"
    local build_dir="$work/build"
    local log="$work/build.log"

    local versions=()
    local dir
    for dir in "$module"/[0-9]*.[0-9]*.[0-9]*.[0-9]*/ "$module"/current/; do
        [ -f "$dir/interface.yaml" ] || continue
        dir="${dir%/}"
        versions+=("${dir#*/}")
    done

    {
        echo "components:"
        local v
        for v in "${versions[@]}"; do
            echo "  ${module}: ${v}"
        done
    } >"$manifest"
    echo "Manifest: ${versions[*]}"

    local v bad=0
    for v in "${versions[@]}"; do
        check_interface_yaml "$module" "$v" || bad=1
    done
    if [ "$bad" -ne 0 ]; then
        echo "❌ interface.yaml faults in ${module}"
        rm -rf "$work"
        return 1
    fi
    echo "✅ interface.yaml dependencies are compliant"

    if ! cmake -S . -B "$build_dir" \
        -DBUILD_MODULES_MODE=ON \
        -DCMAKE_PREFIX_PATH="$PWD/out/target" \
        -DCMAKE_INSTALL_PREFIX="$prefix" \
        -DINTERFACE_RELEASE_FILE="$manifest" >"$log" 2>&1 \
        || ! cmake --build "$build_dir" -- -j"$(nproc)" >>"$log" 2>&1 \
        || ! cmake --install "$build_dir" >>"$log" 2>&1; then
        echo "❌ Configure, build or install failed (log: $log)"
        tail -20 "$log"
        return 1
    fi

    local failed=0 lib needed dep dver
    for v in "${versions[@]}"; do
        lib="$(find "$prefix" -name "lib${module}-v${v}-cpp.so*" -print -quit)"
        if [ -z "$lib" ]; then
            echo "❌ ${module} ${v}: no library installed"
            failed=1
            continue
        fi
        echo "✅ ${module} ${v}: ${lib#"$prefix"/}"
        # The library must link exactly the dependency versions its
        # interface.yaml declares.
        needed="$(readelf -d "$lib" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p')"
        while read -r dep dver; do
            [ -n "$dep" ] || continue
            if grep -q "^lib${dep}-v${dver}-cpp\.so" <<<"$needed"; then
                echo "   ✅ links ${dep} ${dver}"
            else
                echo "   ❌ does not link ${dep} ${dver}; links:" \
                    $(grep -- '-cpp\.so' <<<"$needed")
                failed=1
            fi
        done < <(interface_imports "$module" "$v")
    done

    if [ "$failed" -ne 0 ]; then
        echo "   (log: $log)"
        return 1
    fi
    echo "✅ Built and installed ${#versions[@]} versions of ${module}"
    rm -rf "$work"
    return 0
}

# Static check of every interface.yaml in the repository: no build needed.
test_18() {
    echo "Every interface.yaml declares compliant versioned dependencies..."
    echo ""
    local dir module version count=0 bad=0
    for dir in */[0-9]*.[0-9]*.[0-9]*.[0-9]*/ */current/; do
        [ -f "$dir/interface.yaml" ] || continue
        dir="${dir%/}"
        module="${dir%%/*}"
        version="${dir#*/}"
        count=$((count + 1))
        check_interface_yaml "$module" "$version" || bad=$((bad + 1))
    done
    # Build logic lives at the tip. Frozen snapshots are never changed (older
    # ones keep the CMakeLists they shipped with, which the root build
    # ignores), but release.sh makes a snapshot by copying current/, so
    # current/ must carry no CMakeLists.txt or the next snapshot would too.
    local current_cmake
    current_cmake="$(find */current -name CMakeLists.txt 2>/dev/null)"
    if [ -n "$current_cmake" ]; then
        echo "❌ CMakeLists.txt under current/ would be frozen into the next snapshot:"
        head -5 <<<"$current_cmake" | sed 's/^/   /'
        bad=$((bad + 1))
    fi
    if [ "$bad" -ne 0 ]; then
        echo "❌ ${bad} faults in ${count} snapshots"
        return 1
    fi
    echo "✅ ${count} interface.yaml files are compliant; no CMake under current/"
    return 0
}

# A consumer of an installed module, as a script user would write one: the
# module is installed to a staging prefix, then a small program is configured,
# built, linked and run twice, once through find_package(... CONFIG) and once
# through pkg-config. Binder's runtime libraries stay in the SDK, so the run
# puts them on LD_LIBRARY_PATH.
test_19() {
    clean_build_state
    echo "An installed module can be consumed through find_package and pkg-config..."
    echo ""
    if ! ensure_sdk_staged; then
        return 1
    fi

    local module=bootreason version=0.2.0.0
    local sdk="$PWD/out/target"
    local work
    work="$(mktemp -d "${TMPDIR:-/tmp}/rdk-halif-consumer.XXXXXX")" || return 1
    local prefix="$work/prefix" log="$work/build.log"

    if ! cmake -S . -B "$work/build" \
        -DBUILD_MODULES_MODE=ON \
        -DCMAKE_PREFIX_PATH="$sdk" \
        -DCMAKE_INSTALL_PREFIX="$prefix" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DINTERFACE_TARGET="$module" \
        -DINTERFACE_VERSION="$version" >"$log" 2>&1 \
        || ! cmake --build "$work/build" -- -j"$(nproc)" >>"$log" 2>&1 \
        || ! cmake --install "$work/build" >>"$log" 2>&1; then
        echo "❌ Installing ${module} ${version} failed (log: $log)"
        tail -20 "$log"
        return 1
    fi
    echo "✅ Installed ${module} ${version} to the staging prefix"

    mkdir -p "$work/consumer"
    cat >"$work/consumer/main.cpp" <<'CPP'
#include <com/rdk/hal/bootreason/Capabilities.h>
int main() {
    ::com::rdk::hal::bootreason::Capabilities value;
    auto read = &::com::rdk::hal::bootreason::Capabilities::readFromParcel;
    return (read == nullptr) ? 1 : 0;
}
CPP
    cat >"$work/consumer/CMakeLists.txt" <<'CMAKE'
cmake_minimum_required(VERSION 3.22)
project(halif_consumer CXX)
set(CMAKE_CXX_STANDARD 17)
find_package(RdkHalifAidlBootreason 0.2.0.0 CONFIG REQUIRED)
add_executable(consumer main.cpp)
target_link_libraries(consumer PRIVATE RdkHalifAidl::Bootreason-v0.2.0.0)
CMAKE

    local runtime="$prefix/lib:$sdk/lib/binder"
    local failed=0

    echo ""
    echo "==> find_package(RdkHalifAidlBootreason CONFIG), CMAKE_PREFIX_PATH=<prefix>;<sdk>"
    if cmake -S "$work/consumer" -B "$work/cmake-consumer" \
            -DCMAKE_PREFIX_PATH="$prefix;$sdk;$PWD/out/build" >"$work/cmake.log" 2>&1 \
        && cmake --build "$work/cmake-consumer" >>"$work/cmake.log" 2>&1 \
        && LD_LIBRARY_PATH="$runtime" "$work/cmake-consumer/consumer"; then
        echo "✅ find_package consumer configured, built, linked and ran"
    else
        echo "❌ find_package consumer failed (log: $work/cmake.log)"
        grep -aE -m3 "CMake Error|Could not|Could NOT|error:|cannot open" "$work/cmake.log" | sed 's/^/   /'
        failed=1
    fi

    echo ""
    echo "==> pkg-config --cflags --libs rdk-halif-aidl-${module}-${version}"
    local pcdir flags
    pcdir="$(dirname "$(find "$prefix" -name "rdk-halif-aidl-${module}-${version}.pc" -print -quit)")"
    if flags="$(PKG_CONFIG_PATH="$pcdir" pkg-config --cflags --libs \
                "rdk-halif-aidl-${module}-${version}" 2>"$work/pc.log")" \
        && g++ -std=c++17 "$work/consumer/main.cpp" $flags \
                -o "$work/pc-consumer" >>"$work/pc.log" 2>&1 \
        && LD_LIBRARY_PATH="$runtime" "$work/pc-consumer"; then
        echo "✅ pkg-config consumer compiled, linked and ran"
    else
        echo "❌ pkg-config consumer failed (log: $work/pc.log)"
        grep -aE -m3 "error|not found|No such" "$work/pc.log" | sed 's/^/   /'
        failed=1
    fi

    echo ""
    echo "==> binder version matches binder_sdk.version"
    local pin got
    pin="$(grep -vE '^[[:space:]]*(#|$)' binder_sdk.version | head -1 | tr -d '[:space:]')"
    got="$(PKG_CONFIG_PATH="$pcdir" pkg-config --modversion binder 2>/dev/null)"
    if [ -n "$pin" ] && [ "$got" = "$pin" ]; then
        echo "✅ binder.pc reports ${got}"
    else
        echo "❌ binder.pc reports '${got}', binder_sdk.version pins '${pin}'"
        failed=1
    fi

    if [ "$failed" -ne 0 ]; then
        return 1
    fi
    rm -rf "$work"
    return 0
}

################################################################################
# Run Tests
################################################################################

run_test "1" "Clean build artifacts" test_1
run_test "2" "Scripts exist and are executable" test_2
run_test "3" "Help flags work" test_3
run_test "4" "Clean operations work and exit" test_4
run_test "5" "Stage Binder SDK (./build_interfaces.sh sdk)" test_5
run_test "6" "Production module build (./build_modules.sh all)" test_6
run_test "7" "Development build (./build_interfaces.sh bootreason)" test_7
run_test "8" "Direct CMake build (default flags)" test_8
run_test "9" "Direct CMake build (minimal production flags)" test_9
run_test "10" "CMake multi-module build with version switching" test_10
run_test "11" "Cross-compilation build (sc docker rdk-kirkstone)" test_11
run_test "12" "Generated bindings follow the AIDL files" test_12
run_test "13" "Generated bindings report the frozen version and hash" test_13
run_test "14" "build_modules.sh honours --sdk-dir and the install prefix" test_14
run_test "15" "Multiple versions of a dependency build in one manifest" test_15
run_test "16" "Installed CMake fallback paths exist" test_16
run_test "17" "Every version of one component builds from one manifest" test_17
run_test "18" "Versioned dependencies are compliant; current/ carries no CMake" test_18
run_test "19" "An installed module can be consumed (find_package and pkg-config)" test_19

################################################################################
# Summary
################################################################################

echo ""
echo "========================================"
TOTAL_TESTS=$((TESTS_PASSED + TESTS_FAILED))
if [ $TESTS_FAILED -gt 0 ]; then
    echo -e "${RED}❌ SOME TESTS FAILED${NC}"
    echo -e "${GREEN}Passed: ${TESTS_PASSED}/${TOTAL_TESTS}${NC}"
    echo -e "${RED}Failed: ${TESTS_FAILED}/${TOTAL_TESTS}${NC}"
    exit 1
else
    echo -e "${GREEN}✅ ALL TESTS PASSED${NC}"
    echo -e "${GREEN}Passed: ${TESTS_PASSED}/${TOTAL_TESTS}${NC}"
fi
echo "========================================"
echo ""
echo "Build outputs:"
echo "  SDK:     $(realpath ./out/target 2>/dev/null || echo 'Not found')"
echo "  HAL Libs: $(realpath ./out/target/lib/rdk-halif-aidl 2>/dev/null || echo 'Not found')"
echo "  Stable:  $(realpath ./stable 2>/dev/null || echo 'Not found')"
echo ""
