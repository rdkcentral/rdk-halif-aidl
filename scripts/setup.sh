#!/usr/bin/env bash
# Prepare a checkout for development: check the tools, then build the Binder SDK.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    cat <<EOF
Usage: ./scripts/setup.sh

Checks that the tools the build and the checks need are installed, and says how
to install any that are missing. Then builds the Binder SDK and AIDL compiler
with ./build_binder.sh, unless they are already built.
EOF
    exit 0
fi
[[ $# -eq 0 ]] || { echo "❌ setup takes no arguments" >&2; exit 1; }

compiler="${CXX:-g++}"
packages=()
command -v git > /dev/null || packages+=(git)
command -v cmake > /dev/null || packages+=(cmake)
command -v make > /dev/null && command -v "${compiler%% *}" > /dev/null || packages+=(build-essential)
command -v python3 > /dev/null || packages+=(python3)
python3 -c "import venv, ensurepip" 2> /dev/null || packages+=(python3-venv)
python3 -c "import yaml" 2> /dev/null || packages+=(python3-yaml)
command -v "${CLANG_FORMAT:-clang-format}" > /dev/null || packages+=(clang-format)

if [[ ${#packages[@]} -gt 0 ]]; then
    echo "❌ Tools are missing. On Debian or Ubuntu, install them with:" >&2
    echo "   sudo apt install ${packages[*]}" >&2
    exit 1
fi
echo "✅ Tools installed"

./build_binder.sh
echo "✅ Ready. Next: ./build_modules.sh <component>"
