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

# ----------------------------------------------------------------------------
# Build the slide decks under docs/presentations/ with Slidev.
#
# Two deck layouts are recognised:
#   - Slidev deck:    <deck>/slides.md (+ optional style.css and assets)
#   - Fragment deck:  <deck>/NN-*.md, one slide per file, in file-name order.
#                     The fragments are joined into a single Slidev deck.
#
# Every deck is staged into a private npm workspace with a pinned Slidev, so
# the build is reproducible and never touches the source directories.
# ----------------------------------------------------------------------------
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(realpath "${BASH_SOURCE[0]}")")" && pwd)"   # docs/presentations
OUT_DIR="${SCRIPT_DIR}/out"
FORMAT="pdf"
ACTION="build"
SERVE_DECK=""

SLIDEV_VERSION="53.4.0"
SLIDEV_THEME_VERSION="0.25.0"

function ECHO()  { echo -e "$*"; }
function INFO()  { ECHO "[INFO] $*"; }
function ERROR() { ECHO "[ERROR] $*" >&2; }

function usage()
{
    cat <<EOF
Usage: $(basename "$0") [options] [deck ...]

Build the presentations in ${SCRIPT_DIR}.
With no deck named, every deck is built.

Options:
  -o, --output DIR      Output directory (default: ${OUT_DIR})
  -f, --format FORMAT   Export format: pdf, pptx or png (default: ${FORMAT})
  -s, --serve DECK      Present DECK in the browser with live reload
  -l, --list            List the decks and their layout, then exit
  -c, --clean           Remove the output directory, then exit
  -h, --help            Show this help

Requires Node.js 20 or later. A local Chrome/Chromium is used for export when
found (override with CHROME_PATH); otherwise Playwright's Chromium is fetched.

Examples:
  $(basename "$0")                                  # all decks to PDF
  $(basename "$0") building-and-packaging           # one deck
  $(basename "$0") -f pptx change-request-process   # PowerPoint export
  $(basename "$0") -s middleware-interface-version-consumption
EOF
}

# ----------------------------------------------------------------------------
# deck_layout <dir> : print "slidev", "fragments" or nothing.
# ----------------------------------------------------------------------------
function deck_layout()
{
    local dir="$1"
    if [[ -f "${dir}/slides.md" ]]; then
        echo "slidev"
    elif compgen -G "${dir}/[0-9][0-9]-*.md" > /dev/null; then
        echo "fragments"
    fi
}

function list_decks()
{
    local dir
    for dir in "${SCRIPT_DIR}"/*/; do
        dir="${dir%/}"
        [[ "$(basename "${dir}")" == "out" ]] && continue
        [[ -n "$(deck_layout "${dir}")" ]] && basename "${dir}"
    done
    return 0
}

function find_chrome()
{
    local candidate
    if [[ -n "${CHROME_PATH:-}" ]]; then
        echo "${CHROME_PATH}"
        return
    fi
    for candidate in google-chrome google-chrome-stable chromium chromium-browser; do
        if command -v "${candidate}" > /dev/null; then
            command -v "${candidate}"
            return
        fi
    done
}

# ----------------------------------------------------------------------------
# setup_workspace : install the pinned toolchain once into ${WORKSPACE}.
# ----------------------------------------------------------------------------
function setup_workspace()
{
    command -v node > /dev/null || { ERROR "node not found; install Node.js 20 or later"; exit 1; }
    command -v npm  > /dev/null || { ERROR "npm not found; install Node.js 20 or later"; exit 1; }

    local node_major
    node_major="$(node -p 'process.versions.node.split(".")[0]')"
    if (( node_major < 20 )); then
        ERROR "Node.js 20 or later is required (found $(node --version))"
        exit 1
    fi

    mkdir -p "${WORKSPACE}"
    local stamp="${WORKSPACE}/.installed-${SLIDEV_VERSION}-${SLIDEV_THEME_VERSION}"
    [[ -f "${stamp}" ]] && return

    INFO "Installing Slidev ${SLIDEV_VERSION} into ${WORKSPACE}"
    cat > "${WORKSPACE}/package.json" <<EOF
{
  "name": "rdk-halif-aidl-presentations",
  "private": true,
  "type": "module",
  "dependencies": {
    "@slidev/cli": "${SLIDEV_VERSION}",
    "@slidev/theme-default": "${SLIDEV_THEME_VERSION}",
    "playwright-chromium": "^1.40.0"
  }
}
EOF
    # A local Chrome makes Playwright's own browser download unnecessary.
    if [[ -n "${CHROME}" ]]; then
        export PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1
    fi
    (cd "${WORKSPACE}" && npm install --no-audit --no-fund --loglevel=error)
    if [[ -z "${CHROME}" ]]; then
        (cd "${WORKSPACE}" && npx --no-install playwright-chromium install chromium)
    fi
    rm -f "${WORKSPACE}"/.installed-*
    touch "${stamp}"
}

# ----------------------------------------------------------------------------
# join_fragments <src> <dest.md> : combine NN-*.md into one Slidev deck.
# A fragment's own trailing "---" is dropped, so it cannot add a blank slide.
# ----------------------------------------------------------------------------
function join_fragments()
{
    local src="$1" dest="$2" name first=1 file
    name="$(basename "${src}")"
    {
        printf -- '---\ntheme: default\ncolorSchema: dark\ntitle: %s\n---\n\n' "${name}"
        for file in "${src}"/[0-9][0-9]-*.md; do
            (( first )) || printf '\n---\n\n'
            first=0
            awk '{ lines[NR] = $0 }
                 END {
                     n = NR
                     while (n > 0 && (lines[n] ~ /^[[:space:]]*$/ || lines[n] ~ /^---[[:space:]]*$/)) n--
                     for (i = 1; i <= n; i++) print lines[i]
                 }' "${file}"
        done
    } > "${dest}"
}

# ----------------------------------------------------------------------------
# stage_deck <name> : copy or assemble the deck inside the workspace, so the
# workspace's node_modules resolve. Prints the staged slides.md path.
# ----------------------------------------------------------------------------
function stage_deck()
{
    local name="$1" src="${SCRIPT_DIR}/$1" stage="${WORKSPACE}/decks/$1"
    rm -rf "${stage}"
    mkdir -p "${stage}"
    case "$(deck_layout "${src}")" in
        slidev)
            (cd "${src}" && find . -type f ! -name '*.pdf' -exec cp --parents {} "${stage}/" \;)
            ;;
        fragments)
            join_fragments "${src}" "${stage}/slides.md"
            ;;
        *)
            ERROR "'${name}' is not a deck (no slides.md and no NN-*.md files)"
            return 1
            ;;
    esac
    echo "${stage}/slides.md"
}

function build_deck()
{
    local name="$1" entry output
    entry="$(stage_deck "${name}")"
    output="${OUT_DIR}/${name}.${FORMAT}"

    INFO "Building ${name} -> ${output}"
    local args=(export "${entry}" --format "${FORMAT}" --output "${output}" --timeout 120000)
    [[ -n "${CHROME}" ]] && args+=(--executable-path "${CHROME}")
    (cd "${WORKSPACE}" && ./node_modules/.bin/slidev "${args[@]}")
}

function serve_deck()
{
    local entry
    entry="$(stage_deck "$1")"
    INFO "Serving $1 (edits to the source are not live; re-run after changes)"
    (cd "${WORKSPACE}" && ./node_modules/.bin/slidev "${entry}" --open)
}

# ----------------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------------
DECKS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        -o|--output) OUT_DIR="$(realpath -m "${2:?missing directory}")"; shift 2 ;;
        -f|--format) FORMAT="${2:?missing format}"; shift 2 ;;
        -s|--serve)  ACTION="serve"; SERVE_DECK="${2:?missing deck}"; shift 2 ;;
        -l|--list)   ACTION="list"; shift ;;
        -c|--clean)  ACTION="clean"; shift ;;
        -h|--help)   usage; exit 0 ;;
        -*)          ERROR "unknown option: $1"; usage >&2; exit 1 ;;
        *)           DECKS+=("${1%/}"); shift ;;
    esac
done

case "${FORMAT}" in
    pdf|pptx|png) ;;
    *) ERROR "unsupported format '${FORMAT}' (use pdf, pptx or png)"; exit 1 ;;
esac

WORKSPACE="${OUT_DIR}/.workspace"
CHROME="$(find_chrome || true)"

case "${ACTION}" in
    list)
        for deck in $(list_decks); do
            printf '%-45s %s\n' "${deck}" "$(deck_layout "${SCRIPT_DIR}/${deck}")"
        done
        exit 0
        ;;
    clean)
        INFO "Removing ${OUT_DIR}"
        rm -rf "${OUT_DIR}"
        exit 0
        ;;
    serve)
        setup_workspace
        serve_deck "${SERVE_DECK}"
        exit 0
        ;;
esac

if [[ ${#DECKS[@]} -eq 0 ]]; then
    mapfile -t DECKS < <(list_decks)
fi

setup_workspace
mkdir -p "${OUT_DIR}"

FAILED=()
for deck in "${DECKS[@]}"; do
    deck="$(basename "${deck}")"
    build_deck "${deck}" || FAILED+=("${deck}")
done

if [[ ${#FAILED[@]} -gt 0 ]]; then
    ERROR "failed: ${FAILED[*]}"
    exit 1
fi
INFO "Done: ${#DECKS[@]} deck(s) in ${OUT_DIR}"
