#!/usr/bin/env bash

#** *****************************************************************************
# *
# * If not stated otherwise in this file or this component's LICENSE file the
# * following copyright and licenses apply:
# *
# * Copyright 2026 RDK Management
# *
# * Licensed under the Apache License, Version 2.0 (the "License");
# * you may not use this file except in compliance with the License.
# * You may obtain a copy of the License at
# *
# *
# * http://www.apache.org/licenses/LICENSE-2.0
# *
# * Unless required by applicable law or agreed to in writing, software
# * distributed under the License is distributed on an "AS IS" BASIS,
# * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# * See the License for the specific language governing permissions and
# * limitations under the License.
# *
#** ******************************************************************************

# Production build script for HAL modules
#
# This script compiles HAL libraries from pre-generated C++ code.
# It generates any missing C++ into <module>/<version>/{include,src} at the
# CMake configure step, then compiles it.
#
# Usage:
#   ./build_modules.sh [module|command] [options]
#
# Examples:
#   ./build_modules.sh all              # Build all modules
#   ./build_modules.sh boot             # Build boot module only
#   ./build_modules.sh all --clean      # Clean build
#   ./build_modules.sh clean            # Remove out/ directory
#   ./build_modules.sh --help           # Show help

# Show help if no arguments or help requested
if [[ $# -eq 0 ]] || [[ "${1:-}" == "--help" ]] || [[ "${1:-}" == "-h" ]] || [[ "${1:-}" == "--h" ]]; then
    cat << 'EOF'
Usage: ./build_modules.sh [module|command] [options]

Build HAL module libraries from pre-generated C++ code (Stage 3 only).

Arguments:
  module     Module to build (default: all)
             - "all"  : Build all modules
             - <name> : Build specific module (e.g., boot, videodecoder)

Commands:
  manifest   Build the component set from versions_released.yaml (each at
             its pinned version). Use --file <path> for an alternate manifest
             (e.g. versions_current.yaml for the in-development cohort).
  clean      Remove out/ directory (build artifacts)
  cleanall   Remove out/ and build/ directories

Options:
  --clean            Clean build directory before building
  --version <ver>    Version to build (default: current)
  --sdk-dir <path>   Binder SDK location (default: out/target)
  --build-dir <path> CMake build directory (default: build/current)
  --jobs <N>         Number of parallel build jobs (default: nproc)
  --help, -h         Show this help message

Description:
  This script performs Stage 3 of the build process:
  - Compiles the C++ in <module>/<version>/{include,src}, generating any that is missing
  - Links against Binder SDK (must exist from Stage 1 or Yocto)
  - Outputs libraries to out/target/lib/rdk-halif-aidl/
  - Outputs headers to out/build/include/

  ⚠️  This is a Stage 3 (compilation only) script.
  For full workflow, use ./build_interfaces.sh <module>

Prerequisites:
  1. Binder SDK must exist:
     - Development: Run ./build_interfaces.sh <module> (stages SDK)
     - Production: Provided by Yocto's linux-binder recipe

  2. Generated C++ in <module>/<version>/{include,src}:
     - current/: generated here, or by ./build_interfaces.sh <module>; never committed
     - Released snapshots: committed with the snapshot

Build Configuration:
  Use environment variables to control compiler and flags:

    # Standard build (uses system defaults)
    ./build_modules.sh all

    # Custom compiler
    CC=gcc CXX=g++ ./build_modules.sh all

    # With custom flags
    CC=gcc CFLAGS="-O2 -g" CXXFLAGS="-O2 -g" ./build_modules.sh all

  Supported variables: CC, CXX, CFLAGS, CXXFLAGS, LDFLAGS

  Cross-compilation / Yocto: this wrapper is host-only and refuses to run in a
  cross/OpenEmbedded environment. Production and cross builds invoke CMake
  directly — see docs/standards/build_integration.md.

Examples:
  # Basic usage
  ./build_modules.sh all                              # Build all modules
  ./build_modules.sh boot                             # Build boot only
  ./build_modules.sh boot --version current           # Explicit version
  ./build_modules.sh boot --version v1                # Build frozen version

  # Clean builds
  ./build_modules.sh clean                            # Remove out/ directory
  ./build_modules.sh cleanall                         # Remove out/ and build/
  ./build_modules.sh all --clean                      # Clean before build

  # Custom SDK location (host dev with a non-default SDK prefix)
  ./build_modules.sh all --sdk-dir /opt/sdk/usr

  # Parallel builds
  ./build_modules.sh all --jobs 8                     # 8 parallel jobs

  # Yocto / cross builds do NOT use this script — invoke CMake directly.
  # See docs/standards/build_integration.md.

Output:
  Libraries: out/target/lib/rdk-halif-aidl/lib<module>-vcurrent-cpp.so
  Headers:   out/build/include/<module>/

For Development Workflow:
  To modify AIDL interfaces and regenerate C++ code, use:
    ./build_interfaces.sh <module>

EOF
    exit 0
fi

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$SCRIPT_DIR"

# Host-toolchain guard (#624): build / sdk operations need a native toolchain,
# and Yocto/cross builds must call CMake directly (see
# docs/standards/build_integration.md). clean/help do no toolchain work, so
# they stay usable in any environment.
case "${1:-}" in
    clean|cleanall|--help|-h|--h|"") ;;
    *) source "$SCRIPT_DIR/dev_env_guard.sh"; halif_guard_dev_host_env || exit 1
       halif_host_compat_flags ;;
esac

# Suppress four classes of unfixable upstream noise so the verification
# build output stays readable.
#
#   -Wno-write-strings  AOSP aidl-cpp emits
#                       `static constexpr char* HASHVALUE = "notfrozen";`
#                       in every generated I*.h. linux_binder_idl 2.7.2
#                       emits `const char*` (linux_binder_idl #94); the
#                       released snapshots keep the old declaration.
#
#   -Wno-attributes     binder_sdk headers (Vector.h, IBinder.h, …) carry
#                       clang-only attributes — `__attribute__((no_sanitize
#                       ("cfi")))` via UTILS_VECTOR_NO_CFI, and
#                       `[[clang::lto_visibility_public]]`. GCC accepts
#                       them syntactically but warns on every one.
#                       Vendored binder_sdk code; not ours to patch.
#
#   -Wno-return-type    aidl-cpp's parcelable-union writeToParcel/getTag
#                       dispatch generates an exhaustive switch followed
#                       by `__assert2(...); }` — but GCC doesn't see
#                       __assert2 as [[noreturn]], so it warns "control
#                       reaches end of non-void function". Should be
#                       `__builtin_unreachable()`. Bites every union
#                       (PropertyValue, DrmMetricValue, …).
#
#   -Wno-deprecated-declarations
#                       An AIDL `@deprecated` becomes
#                       `__attribute__((deprecated))` in the generated C++,
#                       and the generated code then uses it itself: the enum
#                       toString() switch and enum_values array, the proxy
#                       and the stub. aidl-cpp only guards those uses with
#                       `#pragma clang diagnostic`, which GCC ignores
#                       (e.g. sensor thermal State::CRITICAL_TEMPERATURE_RECOVERED,
#                       #846). Suppressed in this build only: the attribute
#                       stays in the shipped headers, so engineering builds
#                       (Yocto recipes, not this script) still warn on
#                       deprecated items until they move to the later
#                       revision that removes them.
#
# Plumbed two ways:
#   1. Export CXXFLAGS — picked up on first cmake configure of any
#      build dir (and by build_binder.sh if it's already exported in
#      this shell).
#   2. The top-level CMakeLists.txt re-applies env CXXFLAGS on every
#      configure. Frozen <module>/<version>/CMakeLists.txt do not, and env
#      CXXFLAGS (like CMAKE_CXX_FLAGS_INIT) only seeds a build dir's cache on
#      its FIRST configure, so the snapshot configure below passes
#      -DCMAKE_CXX_FLAGS to override a stale CMakeCache.txt.
WARNING_SUPPRESSION_FLAGS="-Wno-write-strings -Wno-attributes -Wno-return-type -Wno-deprecated-declarations"
# Once only: this script re-invokes itself for dependencies with CXXFLAGS
# already exported.
case " ${CXXFLAGS:-} " in
    *" ${WARNING_SUPPRESSION_FLAGS} "*) ;;
    *) export CXXFLAGS="${CXXFLAGS:-} ${WARNING_SUPPRESSION_FLAGS}" ;;
esac

#######################################################################
# Pre-flight checks (#571)
#######################################################################
#
# Surface broken-environment failures as a single actionable error line
# instead of cryptic CMake output deep in the run. Each check exits
# non-zero with a remediation hint pointing at the actual fix.
#
# Skipped for clean / cleanall / help — those should work in any state.

# Bootstrap the Binder SDK + AIDL toolchain via build_binder.sh.
#
# build-tools/ is gitignored and entirely untracked, and out/ is a build
# artefact, so a CLEAN CLONE has neither the toolchain nor the SDK.
# build_binder.sh is the single bootstrap for both: it clones the pinned
# linux_binder_idl toolchain and builds the SDK into out/target.
#
# Only ever auto-bootstraps the DEFAULT LOCAL layout. If the caller pointed
# at a toolchain/SDK explicitly (BINDER_SDK_DIR, BINDER_TOOLCHAIN_ROOT,
# BINDER_SOURCE_DIR or --sdk-dir — i.e. Yocto and cross-compile flows) a
# missing artefact is a recipe/configuration error and must stay a hard
# failure: we must never silently build a host SDK over a cross-compiled one.
#
# Returns 0 if the bootstrap ran and succeeded, 1 if it is not applicable.
_BINDER_BOOTSTRAP_DONE=0
bootstrap_binder_sdk() {
    local reason="$1"

    # Explicit override => not our business to bootstrap.
    if [[ -n "${BINDER_SDK_DIR:-}" || -n "${BINDER_TOOLCHAIN_ROOT:-}" || -n "${BINDER_SOURCE_DIR:-}" ]]; then
        return 1
    fi
    # Only attempt once per run.
    [[ "$_BINDER_BOOTSTRAP_DONE" -eq 1 ]] && return 1
    [[ -x "$ROOT_DIR/build_binder.sh" ]] || return 1

    _BINDER_BOOTSTRAP_DONE=1
    echo "ℹ️  ${reason}"
    echo "    Bootstrapping via ./build_binder.sh (one-time; subsequent builds reuse it)."
    echo ""
    if ! "$ROOT_DIR/build_binder.sh"; then
        echo "" >&2
        echo "❌ build_binder.sh failed; cannot continue." >&2
        exit 1
    fi
    echo ""
    return 0
}

preflight_check() {
    # Toolchain artefacts present. Honour BINDER_TOOLCHAIN_ROOT /
    # BINDER_SOURCE_DIR / BINDER_SDK_DIR overrides used by Yocto and
    # cross-compile flows (a non-default toolchain location is a
    # legitimate state and shouldn't fail the local-tree check).
    local toolchain_root="${BINDER_TOOLCHAIN_ROOT:-${BINDER_SOURCE_DIR:-$ROOT_DIR/build-tools/linux_binder_idl}}"
    if [[ ! -f "$toolchain_root/host/aidl_ops.py" ]]; then
        # Clean clone: build-tools/ is untracked, so bootstrap it rather
        # than failing with instructions the caller would just follow.
        bootstrap_binder_sdk "AIDL toolchain not found at $toolchain_root/host/aidl_ops.py." || true
    fi
    if [[ ! -f "$toolchain_root/host/aidl_ops.py" ]]; then
        echo "❌ AIDL toolchain not found at $toolchain_root/host/aidl_ops.py." >&2
        echo "   Fix: run ./build_binder.sh to bootstrap, symlink build-tools/" >&2
        echo "        from a known-good worktree, or set BINDER_TOOLCHAIN_ROOT" >&2
        echo "        (or BINDER_SOURCE_DIR) to the toolchain location." >&2
        exit 1
    fi

    # Binder SDK runtime present (Stage 1 must have completed).
    # Honour --sdk-dir <path> flag, BINDER_SDK_DIR env var, or the
    # default out/target/lib/binder location in order of preference.
    local sdk_dir="${BINDER_SDK_DIR:-}"
    # Scan args for --sdk-dir <path>
    local -a args=("$@")
    local i=0
    while [[ $i -lt ${#args[@]} ]]; do
        if [[ "${args[$i]}" == "--sdk-dir" ]] && [[ $((i+1)) -lt ${#args[@]} ]]; then
            sdk_dir="${args[$((i+1))]}/lib/binder"
            break
        fi
        i=$((i + 1))
    done
    if [[ -z "$sdk_dir" ]]; then
        sdk_dir="$ROOT_DIR/out/target/lib/binder"
    fi
    if [[ ! -d "$sdk_dir" ]]; then
        # Clean clone / out/ wiped: stage the SDK instead of hard-failing.
        # No-op when the caller pinned --sdk-dir or BINDER_SDK_DIR (Yocto).
        bootstrap_binder_sdk "Binder SDK runtime not found at $sdk_dir." || true
    fi
    if [[ ! -d "$sdk_dir" ]]; then
        echo "❌ Binder SDK runtime not found at $sdk_dir." >&2
        echo "   Fix: run ./build_interfaces.sh <module> (stages the SDK and" >&2
        echo "        delegates here), or ./build_binder.sh to stage it directly." >&2
        echo "        For cross-compile / Yocto, set BINDER_SDK_DIR to the staged path" >&2
        echo "        or pass --sdk-dir <path>." >&2
        exit 1
    fi
}

# Snapshot-version builds (--version <released>) and toolchain-bootstrap
# commands (clean / cleanall / sdk / sdk-only / help) bypass preflight —
# they either don't touch the toolchain at all or are the very mechanism
# that stages it.
skip_preflight=0
case "${1:-}" in
    clean|cleanall|sdk|sdk-only|--help|-h|--h|"") skip_preflight=1 ;;
esac
# Also skip when caller pinned a released snapshot via --version <X>
# (where X != "current"): the snapshot's own pre-generated bindings are
# all that's needed; no toolchain regen happens.
for ((j=1; j<=$#; j++)); do
    if [[ "${!j}" == "--version" ]]; then
        next=$((j+1))
        if [[ $next -le $# ]] && [[ "${!next}" != "current" ]]; then
            skip_preflight=1
            break
        fi
    fi
done

if [[ "$skip_preflight" -eq 0 ]]; then
    preflight_check "$@"
fi

#######################################################################
# Parse Arguments
#######################################################################

# Check for clean commands first
case "${1:-}" in
    clean)
        echo "🧹 Cleaning out/ directory..."
        rm -rf "$ROOT_DIR/out"
        echo "✓ Removed: $ROOT_DIR/out/"
        echo ""
        echo "✅ Clean complete"
        exit 0
        ;;
    cleanall)
        echo "🧹 Cleaning out/ and build/ directories..."
        rm -rf "$ROOT_DIR/out"
        rm -rf "$ROOT_DIR/build"
        echo "✓ Removed: $ROOT_DIR/out/"
        echo "✓ Removed: $ROOT_DIR/build/"
        echo ""
        echo "✅ Clean complete"
        exit 0
        ;;
    sdk|sdk-only)
        echo "→ Redirecting: ./build_modules.sh sdk → ./build_binder.sh sdk"
        echo ""

        BUILD_BINDER_SCRIPT="$ROOT_DIR/build_binder.sh"

        if [ ! -f "$BUILD_BINDER_SCRIPT" ]; then
            echo "❌ ERROR: build_binder.sh not found at $BUILD_BINDER_SCRIPT"
            exit 1
        fi

        # Execute build_binder.sh
        exec "$BUILD_BINDER_SCRIPT" "${@:2}"
        ;;
    manifest)
        # Build the component set described by the manifest, each at the
        # version the manifest pins it to. Default file is the released
        # cohort (`versions_released.yaml`); dev users override with
        # `--file versions_current.yaml` to build the in-development tree.
        MANIFEST="$ROOT_DIR/versions_released.yaml"
        if [[ "${2:-}" == "--file" && -n "${3:-}" ]]; then
            MANIFEST="$3"
        fi
        if [[ ! -f "$MANIFEST" ]]; then
            echo "❌ ERROR: version manifest not found: $MANIFEST"
            exit 1
        fi

        DEFAULT_VER="$(grep -E '^default:' "$MANIFEST" | head -1 | awk '{print $2}')"
        DEFAULT_VER="${DEFAULT_VER:-current}"

        # Read "<component> <version>" pairs from the components: map.
        mapfile -t MANIFEST_PAIRS < <(awk -v def="$DEFAULT_VER" '
            /^components:/      { inmap=1; next }
            inmap && /^[^[:space:]#]/ { inmap=0 }
            inmap && /^[[:space:]]+[A-Za-z0-9_\/]+:/ {
                gsub(/:/, " "); print $1, ($2 == "" ? def : $2)
            }' "$MANIFEST")

        if [[ ${#MANIFEST_PAIRS[@]} -eq 0 ]]; then
            echo "❌ ERROR: no components listed in $MANIFEST"
            exit 1
        fi
        # Nested components (vsi/<comp>) have no manifest build path yet;
        # stop rather than build a manifest that silently leaves one out.
        for _pair in "${MANIFEST_PAIRS[@]}"; do
            if [[ "${_pair%% *}" == */* ]]; then
                echo "❌ ERROR: $MANIFEST lists nested component '${_pair%% *}'; the manifest build supports top-level components only"
                exit 1
            fi
        done

        echo "📋 Version manifest: $MANIFEST"
        echo "   ${#MANIFEST_PAIRS[@]} component(s), default version '${DEFAULT_VER}'"

        # Topologically sort MANIFEST_PAIRS so each component's
        # dependencies build (and install their headers/libs into
        # out/target) before the component itself does. Without this,
        # alphabetical iteration breaks any importer of `common`:
        # audiodecoder builds before common, can't find common's
        # PropertyValue.h etc. (#583). The dep graph comes from each
        # component's <version>/interface.yaml `imports:` list (or
        # <comp>/current/interface.yaml when version=current).
        mapfile -t MANIFEST_PAIRS < <(python3 - "$ROOT_DIR" "${MANIFEST_PAIRS[@]}" <<'PYEOF'
import os, re, sys
root = sys.argv[1]
pairs = [arg.split(None, 1) for arg in sys.argv[2:]]
version_of = {comp: ver for comp, ver in pairs}

def imports_of(comp, ver):
    """Parse <comp>/<ver>/interface.yaml `imports:` -> [dep names]."""
    iface = os.path.join(root, comp, ver, "interface.yaml")
    if not os.path.isfile(iface):
        return []
    deps = []
    in_block = False
    with open(iface) as f:
        for line in f:
            if re.match(r'^  imports:\s*$', line):
                in_block = True
                continue
            if in_block and re.match(r'^  [^ ]', line):
                break  # next top-level key
            if in_block:
                m = re.match(r'^    - ([A-Za-z0-9_]+)(?:@.*)?\s*$', line)
                if m:
                    deps.append(m.group(1))
    return deps

# Build graph + Kahn's BFS toposort.
graph = {comp: set(imports_of(comp, ver)) for comp, ver in pairs}
# Restrict edges to deps that are actually in the manifest — external
# refs (e.g. android.hardware.common.fmq) shouldn't block toposort.
#
# A dropped edge that names a sibling HAL component (i.e. a directory in the
# repo) is NOT an external ref — it means the manifest is incomplete, and the
# importer will sort ahead of a dependency that never gets built at all. Warn
# loudly rather than silently producing a build order that cannot work.
for comp, deps in graph.items():
    missing = {d for d in deps if d not in version_of}
    for d in sorted(missing):
        if os.path.isdir(os.path.join(root, d)):
            sys.stderr.write(
                f"⚠️  toposort: '{comp}' imports '{d}', which is not in the "
                f"manifest — edge dropped and '{d}' will NOT be built.\n")
    graph[comp] = {d for d in deps if d in version_of}

indegree = {comp: 0 for comp in graph}
for comp, deps in graph.items():
    for d in deps:
        indegree[comp] += 1

# Reverse map: dep -> [importers]
importers = {comp: [] for comp in graph}
for comp, deps in graph.items():
    for d in deps:
        importers[d].append(comp)

ready = sorted(c for c, deg in indegree.items() if deg == 0)
ordered = []
while ready:
    c = ready.pop(0)
    ordered.append(c)
    for imp in sorted(importers[c]):
        indegree[imp] -= 1
        if indegree[imp] == 0:
            ready.append(imp)
    ready.sort()

if len(ordered) != len(graph):
    sys.stderr.write("toposort: cycle detected; falling back to alphabetical\n")
    ordered = sorted(graph.keys())

for c in ordered:
    print(f"{c} {version_of[c]}")
PYEOF
        )

        # Echo the resolved build order so the operator can see what's
        # being built when and why.
        echo "   build order (toposort by imports): $(awk '{print $1}' <<< "$(printf '%s\n' "${MANIFEST_PAIRS[@]}")" | tr '\n' ' ')"
        echo ""

        # Pre-stage each component's include/ tree into
        # out/build/include/<comp>/<ver>/include/ so downstream snapshot
        # builds can satisfy their `${HALIF_INCLUDE_DIR}/<dep>/<ver>/include`
        # references. The root CMakeLists copy step only handles
        # */current/include (it pre-dates module-local snapshots), so for
        # snapshot manifest builds we need this here. Pure copy, no build —
        # snapshot include/ trees are committed pre-generated C++.
        echo "   pre-staging snapshot headers into out/build/include/ ..."
        INC_STAGE="$ROOT_DIR/out/build/include"
        for pair in "${MANIFEST_PAIRS[@]}"; do
            read -r comp ver <<< "$pair"
            src_inc="$ROOT_DIR/$comp/$ver/include"
            [[ -d "$src_inc" ]] || continue
            dst_inc="$INC_STAGE/$comp/$ver/include"
            mkdir -p "$dst_inc"
            cp -RT "$src_inc" "$dst_inc"
        done
        echo ""

        # Components pinned to 'current' build together in one pass; any
        # component pinned to a released version is built individually.
        ALL_CURRENT=true
        for pair in "${MANIFEST_PAIRS[@]}"; do
            read -r _ ver <<< "$pair"
            [[ "$ver" != "current" ]] && ALL_CURRENT=false
        done

        rc=0
        if $ALL_CURRENT; then
            "$0" all || rc=$?
        else
            for pair in "${MANIFEST_PAIRS[@]}"; do
                read -r comp ver <<< "$pair"
                echo "── building ${comp} (version ${ver}) ──"
                "$0" "$comp" --version "$ver" || rc=$?
            done
        fi
        exit $rc
        ;;
esac

MODULE="${1:-all}"
VERSION="current"
SDK_DIR=""
BUILD_DIR=""
JOBS=$(nproc 2>/dev/null || echo 4)
CLEAN=false

shift 1 2>/dev/null || true

while [[ $# -gt 0 ]]; do
    case "$1" in
        --clean)
            CLEAN=true
            shift
            ;;
        --version)
            VERSION="$2"
            shift 2
            ;;
        --sdk-dir)
            SDK_DIR="$2"
            shift 2
            ;;
        --build-dir)
            BUILD_DIR="$2"
            shift 2
            ;;
        --jobs|-j)
            JOBS="$2"
            shift 2
            ;;
        *)
            echo "❌ Unknown option: $1"
            echo "Run './build_modules.sh --help' for usage"
            exit 1
            ;;
    esac
done

# Set defaults
if [[ -z "$SDK_DIR" ]]; then
    SDK_DIR="$ROOT_DIR/out/target"
fi

if [[ -z "$BUILD_DIR" ]]; then
    BUILD_DIR="$ROOT_DIR/build/current"
fi

#######################################################################
# Validation
#######################################################################

echo "========================================="
echo "  HAL Module Build (Stage 3)"
echo "========================================="
echo "Module:     $MODULE"
echo "Version:    $VERSION"
echo "SDK:        $SDK_DIR"
echo "Build Dir:  $BUILD_DIR"
echo "Jobs:       $JOBS"
echo "========================================="
echo ""

# Check for Binder SDK. In local dev (SDK at the default out/target path)
# we auto-stage it via build_binder.sh so './build_modules.sh all' works
# out of the box. In Yocto the SDK is staged by the linux-binder recipe
# (DEPENDS = "linux-binder") and SDK_DIR points outside the repo, so we
# never auto-build there - that case is a recipe configuration error.
#
# This re-checks the .sdk_ready MARKER (preflight only proves the lib dir
# exists): an interrupted build_binder.sh can leave the directory behind
# with no marker, and that SDK is not safe to build against.
if [[ ! -f "$SDK_DIR/.sdk_ready" ]]; then
    if [[ "$SDK_DIR" == "$ROOT_DIR/out/target" ]]; then
        bootstrap_binder_sdk "Binder SDK at $SDK_DIR is missing its .sdk_ready marker." || true
    fi
    if [[ ! -f "$SDK_DIR/.sdk_ready" ]]; then
        echo "❌ ERROR: Binder SDK not found at $SDK_DIR"
        echo ""
        echo "Production (Yocto): the linux-binder recipe must stage the SDK to"
        echo "                    \${BINDER_SDK_DIR}; declare DEPENDS = \"linux-binder\"."
        echo ""
        exit 1
    fi
fi

echo "✓ Binder SDK found at $SDK_DIR"

# Module-local layout: each component holds its own AIDL and generates its
# own C++ into <module>/current/{include,src}. The CMake configure step
# generates any missing sources, so there is no central stable/generated
# tree to pre-check here.
MODULE_COUNT=$(ls -d "$ROOT_DIR"/*/current/interface.yaml 2>/dev/null | wc -l)
echo "✓ Found $MODULE_COUNT component interface(s)"

# Validate specific module exists if not building all. A released snapshot is
# checked by the snapshot build below: its component may have no current/
# (e.g. common, which survives only as frozen snapshots).
if [[ "$MODULE" != "all" && "$VERSION" == "current" ]]; then
    if [[ ! -f "$ROOT_DIR/$MODULE/current/interface.yaml" ]]; then
        # Header-only component (e.g. halcompat): hand-authored headers at
        # <module>/current/*.h and no AIDL, so nothing to generate or compile.
        # Stage the headers where a consumer expects them — the same layout
        # cmake_stage_modules.cmake produces for every module.
        if compgen -G "$ROOT_DIR/$MODULE/current/*.h" >/dev/null; then
            HDR_DST="$ROOT_DIR/out/build/include/$MODULE/current/include"
            echo "📄 '$MODULE' is a header-only component — no AIDL to generate or build."
            mkdir -p "$HDR_DST" && cp "$ROOT_DIR/$MODULE"/current/*.h "$HDR_DST"/ || {
                echo "❌ Failed to stage $MODULE headers into $HDR_DST"; exit 1; }
            echo "✅ Headers staged: $HDR_DST/"
            exit 0
        fi
        echo "❌ ERROR: Component '$MODULE' not found ($ROOT_DIR/$MODULE/current/interface.yaml)"
        echo ""
        echo "Available components:"
        ls -d "$ROOT_DIR"/*/current/interface.yaml 2>/dev/null \
            | sed -E 's#.*/([^/]+)/current/interface.yaml#  \1#' | sort
        echo ""
        exit 1
    fi
    echo "✓ Component '$MODULE' exists"
fi

#######################################################################
# Snapshot build (released version)
#
# A non-'current' version selects a released snapshot at <MODULE>/<VERSION>/.
# The snapshot carries committed pre-generated C++ and a standalone
# CMakeLists.txt written by release.sh - we just compile and install it.
# No toolchain involvement, no code generation.
#######################################################################

# Stage a snapshot's committed include/ tree into out/build/include so that
# dependents resolve their ${HALIF_INCLUDE_DIR}/<comp>/<ver>/include refs.
# Pure copy — snapshot include/ trees are committed pre-generated C++.
stage_snapshot_headers() {
    local comp="$1" ver="$2"
    local src_inc="$ROOT_DIR/$comp/$ver/include"
    [[ -d "$src_inc" ]] || return 0
    local dst_inc="$ROOT_DIR/out/build/include/$comp/$ver/include"
    mkdir -p "$dst_inc" || return 1
    # Fail fast: a silent cp failure leaves dependents to fail later with
    # missing headers, obscuring the root cause.
    cp -RT "$src_inc" "$dst_inc" || return 1
}

# Extract the "<comp> <ver>" dependency pairs a snapshot declares via its
# ${HALIF_INCLUDE_DIR}/<comp>/<ver>/include references in CMakeLists.txt.
#
# The version segment matches `current` as well as numeric snapshots. A
# digits-only pattern silently returned an empty dep list for any snapshot
# still pointing at an unreleased dependency (e.g. broadcast -> ringbuffer@current),
# so the dependency-closure loop below built nothing and CMake then failed on
# the missing headers with no indication of the real cause.
snapshot_deps() {
    local cmake_file="$1"
    # `|| true`: grep exits 1 when a snapshot declares no HAL deps — that is a
    # normal "empty list", not an error, so don't let it trip `set -o pipefail`.
    { grep -oE 'HALIF_INCLUDE_DIR\}/[a-z][a-z0-9_]*/(current|[0-9][0-9.]*)/include' "$cmake_file" 2>/dev/null || true; } \
        | sed -E 's#HALIF_INCLUDE_DIR\}/([^/]+)/([^/]+)/include#\1 \2#' \
        | sort -u
}

if [[ "$VERSION" != "current" ]]; then
    if [[ "$MODULE" == "all" ]]; then
        echo "❌ ERROR: --version $VERSION cannot be combined with 'all'."
        echo "   Specify a component, e.g. './build_modules.sh boot --version $VERSION'"
        echo "   or use './build_modules.sh manifest' for mixed-version builds."
        exit 1
    fi
    SNAPSHOT_DIR="$ROOT_DIR/$MODULE/$VERSION"
    # A header-only snapshot (e.g. halcompat) has include/ and no
    # CMakeLists.txt: there is no library, only headers to stage.
    if [[ ! -f "$SNAPSHOT_DIR/CMakeLists.txt" && -d "$SNAPSHOT_DIR/include" ]]; then
        stage_snapshot_headers "$MODULE" "$VERSION" \
            || { echo "❌ Failed to stage snapshot headers for $MODULE/$VERSION"; exit 1; }
        echo "✅ Header-only snapshot $MODULE/$VERSION staged (no library)"
        exit 0
    fi
    if [[ ! -f "$SNAPSHOT_DIR/CMakeLists.txt" ]]; then
        echo "❌ ERROR: snapshot $MODULE/$VERSION not found at $SNAPSHOT_DIR."
        echo "   Snapshots are produced by './release.sh stage <module>' at release time;"
        echo "   verify the version number is one that has been released."
        exit 1
    fi

    SNAPSHOT_BUILD_DIR="$ROOT_DIR/build/$MODULE/$VERSION"
    if [[ "$CLEAN" == true ]]; then
        echo "🧹 Cleaning snapshot build directory: $SNAPSHOT_BUILD_DIR"
        rm -rf "$SNAPSHOT_BUILD_DIR"
    fi

    echo ""
    echo "📸 Snapshot build: $MODULE/$VERSION"
    echo "    source: $SNAPSHOT_DIR"
    echo "    build:  $SNAPSHOT_BUILD_DIR"
    echo ""

    # Resolve and build this snapshot's dependency closure first, so its
    # dependency headers (out/build/include) and libraries
    # (out/target/lib/rdk-halif-aidl) are present before we configure. Each dependency
    # is itself a snapshot build, so transitive deps resolve recursively, and
    # an already-built dependency is skipped. Without this, a standalone
    # snapshot build on a fresh checkout fails to find a dependency header
    # such as com/rdk/hal/PropertyValue.h (#638).
    while read -r dep dep_ver; do
        [[ -n "$dep" ]] || continue
        dep_so="$ROOT_DIR/out/target/lib/rdk-halif-aidl/lib${dep}-v${dep_ver}-cpp.so"
        dep_inc="$ROOT_DIR/out/build/include/$dep/$dep_ver/include"
        if [[ -f "$dep_so" && -d "$dep_inc" ]]; then
            echo "   ✓ dependency ${dep}/${dep_ver} already built"
            continue
        fi
        echo "   ↳ building dependency ${dep}/${dep_ver} ..."
        "$0" "$dep" --version "$dep_ver" --jobs "$JOBS" --sdk-dir "$SDK_DIR" || {
            echo "❌ Failed to build dependency ${dep}/${dep_ver} for $MODULE/$VERSION"; exit 1; }
    done < <(snapshot_deps "$SNAPSHOT_DIR/CMakeLists.txt")
    echo ""

    # The local dev layout splits binder headers (out/build/include/binder_sdk)
    # from libs (out/target/lib/binder); BINDER_SDK_INCLUDE_DIR lets the
    # snapshot CMakeLists find the headers. Yocto stages a flat SDK so
    # BINDER_SDK_DIR alone resolves both. HALIF_INCLUDE_DIR is unused by
    # snapshots with no imports, hence --no-warn-unused-cli.
    cmake -S "$SNAPSHOT_DIR" -B "$SNAPSHOT_BUILD_DIR" --no-warn-unused-cli \
        -DCMAKE_CXX_FLAGS="${CXXFLAGS}" \
        -DBINDER_SDK_DIR="$SDK_DIR" \
        -DBINDER_SDK_INCLUDE_DIR="$ROOT_DIR/out/build" \
        -DHALIF_LIB_DIR="$ROOT_DIR/out/target/lib/rdk-halif-aidl" \
        -DHALIF_INCLUDE_DIR="$ROOT_DIR/out/build/include" \
        -DCMAKE_INSTALL_PREFIX="$ROOT_DIR/out/target" || {
            echo "❌ Snapshot CMake configuration failed"; exit 1; }

    cmake --build "$SNAPSHOT_BUILD_DIR" -j"$JOBS" || {
        echo "❌ Snapshot build failed"; exit 1; }

    cmake --install "$SNAPSHOT_BUILD_DIR" >/dev/null || {
        echo "❌ Snapshot install failed"; exit 1; }

    SO_PATH="$ROOT_DIR/out/target/lib/rdk-halif-aidl/lib${MODULE}-v${VERSION}-cpp.so"
    if [[ -f "$SO_PATH" ]]; then
        echo "✅ Snapshot built and installed:"
        echo "    $SO_PATH"
    else
        echo "❌ Snapshot library not found at $SO_PATH"; exit 1
    fi

    # Stage this snapshot's headers so a later dependent build resolves them.
    stage_snapshot_headers "$MODULE" "$VERSION" \
        || { echo "❌ Failed to stage snapshot headers for $MODULE/$VERSION"; exit 1; }
    exit 0
fi

echo ""

#######################################################################
# Clean if requested
#######################################################################

if [[ "$CLEAN" == true ]]; then
    echo "🧹 Cleaning build directory: $BUILD_DIR"
    rm -rf "$BUILD_DIR"
    echo "✓ Clean complete"
    echo ""
fi

#######################################################################
# CMake Configure
#######################################################################

echo "⚙️  Configuring CMake..."
echo ""

cmake -S "$ROOT_DIR" -B "$BUILD_DIR" \
    -DINTERFACE_TARGET="$MODULE" \
    -DAIDL_SRC_VERSION="$VERSION" \
    -DBINDER_SDK_DIR="$SDK_DIR"

if [[ $? -ne 0 ]]; then
    echo ""
    echo "❌ CMake configuration failed"
    exit 1
fi

echo ""
echo "✓ CMake configuration complete"
echo ""

#######################################################################
# Post-generation: re-inject AIDL documentation
#######################################################################
#
# The configure step above runs the AIDL codegen, and aidl-cpp strips every
# comment on the way out — the headers engineers include carry no docs at all
# (docs/whitepapers/release_documentation_strategy.md).
# scripts/aidl_comment_inject.py writes the AIDL Doxygen blocks back into
# <module>/current/include/, each marked with a `// @aidl-doc` line so repeat
# runs replace rather than accumulate.
#
# Runs here, before compilation, so the post-build staging step
# (cmake_stage_modules.cmake) copies the annotated headers into
# out/build/include/. Comments only, so it cannot change what is compiled —
# a failure is reported but does not fail the build.
#
# Set HALIF_SKIP_DOC_INJECT=1 to skip.

DOC_INJECT_SCRIPT="$ROOT_DIR/scripts/aidl_comment_inject.py"

if [[ "${HALIF_SKIP_DOC_INJECT:-0}" == "1" ]]; then
    echo "⏭️  Skipping AIDL documentation injection (HALIF_SKIP_DOC_INJECT=1)"
    echo ""
elif [[ ! -f "$DOC_INJECT_SCRIPT" ]]; then
    echo "⚠️  AIDL documentation injection skipped: $DOC_INJECT_SCRIPT not found"
    echo ""
else
    if ! python3 "$DOC_INJECT_SCRIPT" --repo-root "$ROOT_DIR" --version "$VERSION" "$MODULE"; then
        echo "⚠️  AIDL documentation injection failed — generated headers are"
        echo "    undocumented, but the build continues (comments only)."
    fi
    echo ""
fi

#######################################################################
# Build
#######################################################################

echo "🔨 Building HAL modules..."
echo ""

cmake --build "$BUILD_DIR" -j"$JOBS"

if [[ $? -ne 0 ]]; then
    echo ""
    echo "❌ Build failed"
    exit 1
fi

echo ""
echo "✓ Build complete"
echo ""

#######################################################################
# Summary
#######################################################################

OUT_DIR="$ROOT_DIR/out/target"
LIB_DIR="$OUT_DIR/lib/rdk-halif-aidl"
INC_DIR="$ROOT_DIR/out/build/include"

echo "========================================="
echo "  Build Summary"
echo "========================================="
echo ""

# Count built libraries
if [[ -d "$LIB_DIR" ]]; then
    LIB_COUNT=$(find "$LIB_DIR" -name "*.so" 2>/dev/null | wc -l)
    echo "Libraries: $LIB_COUNT built"
    echo "  Location: $LIB_DIR"
    echo ""
    if [[ $LIB_COUNT -gt 0 ]] && [[ $LIB_COUNT -le 10 ]]; then
        echo "  Built libraries:"
        find "$LIB_DIR" -name "*.so" -exec basename {} \; | sort | sed 's/^/    - /'
        echo ""
    fi
fi

# Count staged headers
if [[ -d "$INC_DIR" ]]; then
    HEADER_COUNT=$(find "$INC_DIR" -name "*.h" 2>/dev/null | wc -l)
    echo "Headers: $HEADER_COUNT staged"
    echo "  Location: $INC_DIR"
    echo ""
fi

echo "========================================="
echo "✅ Build completed successfully!"
echo "========================================="
echo ""

exit 0
