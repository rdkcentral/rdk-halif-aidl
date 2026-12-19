#!/usr/bin/env bash
# =============================================================================
# Release Version Bump Tool
#
# Manual release-time script that:
#   1) Looks at first-parent changes since the previous release tag/ref.
#   2) Maps changes to HAL/VSI components via component-level metadata.yaml.
#   3) Uses PR labels (Major Change / Minor Change / documentation) when available.
#   4) Computes version bumps and optionally updates metadata.yaml.
#
# Default mode is dry-run. Use --apply to write changes.
# =============================================================================

set -euo pipefail

# ----------------------------------------------------------------------------
# Platform guard — GNU userland + bash 4+ required.
# ----------------------------------------------------------------------------
# This script leans on GNU/bash-4 behaviour throughout: associative arrays
# (declare -A), mapfile, find -printf, and GNU sed's `-i -E`.
#
# The dangerous one is `sed -i -E`. BSD/macOS sed reads -i's argument as a
# BACKUP SUFFIX, so `sed -i -E 's/.../.../' file` silently treats "-E" as the
# suffix and writes a stray `file-E` instead of editing in place — no error,
# no diagnostic, and a release that looks like it worked but changed nothing.
#
# Fail loudly and early instead. Deliberately written to run under bash 3.2
# (no associative arrays, no mapfile) so macOS reaches this message rather
# than dying on a cryptic `declare: -A: invalid option`.
_platform_problems=""
if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    _platform_problems="${_platform_problems}
  - bash 4+ required (found ${BASH_VERSION:-unknown}); needs declare -A and mapfile."
fi
if ! sed --version 2>/dev/null | grep -q 'GNU sed'; then
    _platform_problems="${_platform_problems}
  - GNU sed required; BSD sed misreads 'sed -i -E' and writes stray *-E files."
fi
if ! find --version 2>/dev/null | grep -q 'GNU findutils'; then
    _platform_problems="${_platform_problems}
  - GNU findutils required; BSD find has no -printf."
fi
if [ -n "${_platform_problems}" ]; then
    printf 'ERROR: release.sh requires a GNU userland (Linux).%s\n' "${_platform_problems}" >&2
    printf '\nOn macOS: run this on a Linux host, or install GNU tools and put them\n' >&2
    printf 'first on PATH:\n' >&2
    printf '    brew install bash gnu-sed findutils\n' >&2
    printf '    PATH="$(brew --prefix)/opt/gnu-sed/libexec/gnubin:$(brew --prefix)/opt/findutils/libexec/gnubin:$PATH"\n' >&2
    printf '\nOverride at your own risk with SKIP_PLATFORM_CHECK=1.\n' >&2
    [ "${SKIP_PLATFORM_CHECK:-0}" = "1" ] || exit 1
    printf 'SKIP_PLATFORM_CHECK=1 set — continuing anyway.\n' >&2
fi
unset _platform_problems

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"


# Logging helpers — defined here so the plan subcommands below can call them.
# ANSI colors — only when stdout is a TTY and NO_COLOR isn't set.
# (Honors the conventional NO_COLOR env var: https://no-color.org/)
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    _C_RESET=$'\033[0m'
    _C_BOLD=$'\033[1m'
    _C_DIM=$'\033[2m'
    _C_RED=$'\033[31m'
    _C_GREEN=$'\033[32m'
    _C_YELLOW=$'\033[33m'
    _C_BLUE=$'\033[34m'
    _C_CYAN=$'\033[36m'
    _C_MAGENTA=$'\033[35m'
    _C_LINK=1
else
    _C_RESET= _C_BOLD= _C_DIM= _C_RED= _C_GREEN= _C_YELLOW= _C_BLUE= _C_CYAN= _C_MAGENTA=
    _C_LINK=
fi

# TEXT as an OSC 8 hyperlink to URL on a TTY (terminals without OSC 8 show
# TEXT alone); plain TEXT otherwise, so logs carry no escape codes.
_link() {
    if [[ -n "${_C_LINK}" ]]; then
        printf '\033]8;;%s\033\\%s\033]8;;\033\\' "$1" "$2"
    else
        printf '%s' "$2"
    fi
}

# TEXT left-aligned in WIDTH columns, then wrapped in COLOR, so escape
# codes never upset the column widths. WIDTH 0 means no padding.
_cell() {
    local w="$1" c="$2" s="$3"
    [[ "${w}" -gt 0 ]] && s="$(printf "%-${w}s" "${s}")"
    if [[ -n "${c}" && -n "${_C_RESET}" ]]; then
        printf '%s%s%s' "${c}" "${s}" "${_C_RESET}"
    else
        printf '%s' "${s}"
    fi
}

# Colour for a change class however it is spelt: major is a rebuild (red),
# minor additive (yellow), bugfix docs-only (cyan), a confirm or pin is a
# human override worth a second look (magenta), no change recedes (dim).
_class_color() {
    case "${1,,}" in
        major*|generation|breaking*) printf '%s' "${_C_RED}${_C_BOLD}" ;;
        minor*)                      printf '%s' "${_C_YELLOW}" ;;
        bugfix*|patch*)              printf '%s' "${_C_CYAN}" ;;
        confirmed*|pinned*)          printf '%s' "${_C_MAGENTA}${_C_BOLD}" ;;
        initial*)                    printf '%s' "${_C_GREEN}" ;;
        none|-|"")                   printf '%s' "${_C_DIM}" ;;
    esac
}

# Colour for a status cell: ok is green, a warning red, a note yellow.
_status_color() {
    case "$1" in
        ok)          printf '%s' "${_C_GREEN}" ;;
        ok\ *)       printf '%s' "${_C_GREEN}" ;;
        ⚠️*|blocked*) printf '%s' "${_C_RED}${_C_BOLD}" ;;
        *)           printf '%s' "${_C_YELLOW}" ;;
    esac
}

log() {
    # Highlight a few common idioms so the right thing draws the eye.
    local line="$*"
    case "$line" in
        '✓'*|'  ✓'*)          line="${_C_GREEN}${line}${_C_RESET}" ;;
        '❌'*|'  ❌'*)        line="${_C_RED}${line}${_C_RESET}" ;;
        '⚠️'*|'  ⚠️'*)        line="${_C_YELLOW}${line}${_C_RESET}" ;;
        'ℹ️'*|'  ℹ️'*)        line="${_C_CYAN}${line}${_C_RESET}" ;;
        'Module'*)            line="${_C_BOLD}${line}${_C_RESET}" ;;
        '------'*)            line="${_C_DIM}${line}${_C_RESET}" ;;
        Apply:*)              line="${_C_BOLD}${line}${_C_RESET}" ;;
        Plan:*)               line="${_C_BOLD}${line}${_C_RESET}" ;;
        Release\ scan\ completed*) line="${_C_GREEN}${line}${_C_RESET}" ;;
    esac
    echo "${line}"
}
phase() { echo "${_C_CYAN}==>${_C_RESET} ${_C_BOLD}$*${_C_RESET}" >&2; }
warn()  { echo "${_C_YELLOW}WARN:${_C_RESET} $*" >&2; }
die()   { echo "${_C_RED}${_C_BOLD}ERROR:${_C_RESET} ${_C_RED}$*${_C_RESET}" >&2; exit 1; }

# Rewrite a component's metadata.yaml `version:` field. Defined here with the
# other primitives because --refresh-metadata (early in the flow) and the
# release write loop (late) both call it.
update_metadata() {
    local file="$1"
    local new_version="$2"

    sed -i -E "s/^version:.*/version: ${new_version}/" "${file}"
}

# ----------------------------------------------------------------------------
# Markdown link validation (#626)
# ----------------------------------------------------------------------------
# Validates relative links in GitHub-facing, repo-ROOT markdown files only
# (README.md, CONTRIBUTING.md, CHANGELOG.md, COMMANDS.md, ...). GitHub renders
# the repo front page with filesystem-relative links, so a link to a missing
# file is a dead link for everyone who lands on the project.
#
# Component docs (<module>/.../docs/*.md) are deliberately NOT checked: they use
# mkdocs-context relative links (e.g. ../introduction/aidl_and_binder.md) that
# resolve in the rendered docs site but not on the raw filesystem — checking
# them here would produce hundreds of false positives.
#
# A link target must resolve to a GIT-TRACKED file or directory — not merely
# exist on disk. A path that exists locally but is gitignored (e.g. a
# build-tools/ clone) is a dead link for anyone who lands on the repo via
# GitHub, so it must be flagged.
#
# Prints "<file> -> <link>" per broken link to stdout; returns 1 if any
# root-level relative link is dead, 0 otherwise. When python3 is unavailable
# this one check is skipped (returns 0) so it never blocks a release — other
# release steps that need python3 (e.g. mkdocs.yml edits) still require it; the
# preflight reports the skip rather than a false "OK".
validate_doc_links() {
    command -v python3 >/dev/null 2>&1 || {
        echo "link-check skipped: python3 not found" >&2
        return 0
    }
    python3 - "${REPO_ROOT}" <<'PYEOF'
import os, re, subprocess, sys
repo = sys.argv[1]
try:
    tracked = set(subprocess.check_output(
        ["git", "-C", repo, "ls-files"], text=True).splitlines())
except Exception as e:
    print(f"link-check skipped: {e}", file=sys.stderr)
    sys.exit(0)  # never block a release on a tooling failure
# Every tracked file implies its parent directories are "tracked" too, so
# directory links (e.g. src/utils/) resolve.
dirs = set()
for t in tracked:
    parts = t.split("/")
    for i in range(1, len(parts)):
        dirs.add("/".join(parts[:i]))
# Root-level (depth 0) markdown only — GitHub renders these filesystem-relative.
root = [f for f in tracked if f.endswith(".md") and "/" not in f]
link_re = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
broken = {}
for rel in root:
    try:
        text = open(os.path.join(repo, rel), encoding="utf-8", errors="ignore").read()
    except OSError:
        continue
    for m in link_re.finditer(text):
        url = m.group(1).strip().split()[0]  # drop any optional "title"
        if url.startswith(("http://", "https://", "#", "mailto:")):
            continue
        target = url.split("#", 1)[0]
        if not target:
            continue
        norm = os.path.normpath(os.path.join(os.path.dirname(rel), target))
        if norm not in tracked and norm not in dirs:
            broken.setdefault(rel, []).append(url)
for f in sorted(broken):
    for u in broken[f]:
        print(f"  {f} -> {u}")
sys.exit(1 if broken else 0)
PYEOF
}

# Verification-build runner. Defined at top-level so it's in scope for
# both the stage path (DO_WRITES=1) and a pure --apply (DO_WRITES=0).
# ----------------------------------------------------------------------------
# Build cache — skip work that's already been done with the same inputs.
# ----------------------------------------------------------------------------
#
# Persisted at out/.build-cache (gitignored — out/ is). Format, tab-delimited:
#
#   KIND<TAB>KEY<TAB>SHA256<TAB>STATUS
#
# Kinds:
#   module     KEY=<comp>          inputs: <comp>/current/com/**/*.aidl + interface.yaml + hfp-*.yaml
#   build      KEY=<args-joined>   inputs: versions_released.yaml + all referenced snapshot .aidl files
#                                          (or for "all": every */current/*.aidl)
#
# A status of "ok" means the last build with that input hash succeeded.
# Anything else (or absence) = need to re-run.
BUILD_CACHE_FILE="${REPO_ROOT}/out/.build-cache"

build_cache_lookup() {
    local kind="$1" key="$2"
    [[ -f "${BUILD_CACHE_FILE}" ]] || return 1
    # Return the cached SHA + status for kind/key on stdout.
    awk -F'\t' -v k="${kind}" -v key="${key}" '
        $1 == k && $2 == key { print $3"\t"$4; found=1; exit }
        END { exit (found ? 0 : 1) }
    ' "${BUILD_CACHE_FILE}"
}

build_cache_record() {
    local kind="$1" key="$2" sha="$3" status="$4"
    mkdir -p "$(dirname "${BUILD_CACHE_FILE}")"
    # Remove any existing entry for kind/key, then append the new one.
    if [[ -f "${BUILD_CACHE_FILE}" ]]; then
        awk -F'\t' -v k="${kind}" -v key="${key}" '
            !($1 == k && $2 == key) { print }
        ' "${BUILD_CACHE_FILE}" > "${BUILD_CACHE_FILE}.tmp" && \
            mv "${BUILD_CACHE_FILE}.tmp" "${BUILD_CACHE_FILE}"
    fi
    printf '%s\t%s\t%s\t%s\n' "${kind}" "${key}" "${sha}" "${status}" >> "${BUILD_CACHE_FILE}"
}

# SHA of every input file relevant to building a single component from
# current/: AIDL, interface.yaml, hfp-*.yaml. Pure-input hash — doesn't
# depend on the toolchain version (that's a separate concern; if the
# toolchain changes the operator should clear the cache).
build_cache_module_hash() {
    local comp="$1"
    local src_dir="${REPO_ROOT}/${comp}/current"
    [[ -d "${src_dir}" ]] || { echo ""; return; }
    find "${src_dir}" \
        \( -name '*.aidl' -o -name 'interface.yaml' -o -name 'hfp-*.yaml' \) \
        -type f 2>/dev/null \
        | sort \
        | xargs -r sha256sum 2>/dev/null \
        | sha256sum | awk '{print $1}'
}

# SHA for a verification build invocation. Inputs:
#   - The args (so "all" vs "manifest" hash differently)
#   - The relevant source files (every */current/*.aidl for "all";
#     versions_released.yaml + every */<version>/*.aidl for "manifest")
build_cache_build_hash() {
    local args="$*"
    local files
    if [[ "$1" == "manifest" ]]; then
        # versions_released.yaml + every snapshot dir's AIDL
        # git ls-files: any depth (AIDL sits at <comp>/<ver>/com/rdk/hal/...),
        # index included, so snapshots `stage` just added are hashed too.
        files="$(git -C "${REPO_ROOT}" ls-files --full-name -- '*/[0-9]*.*.*/com/*.aidl' 2>/dev/null \
                    | sed "s|^|${REPO_ROOT}/|" | sort)"
        if [[ -f "${REPO_ROOT}/versions_released.yaml" ]]; then
            files="${REPO_ROOT}/versions_released.yaml
${files}"
        fi
    else
        # `all` or single-comp: hash every current/*.aidl
        files="$(git -C "${REPO_ROOT}" ls-files --full-name -- '*/current/com/*.aidl' 2>/dev/null \
                    | sed "s|^|${REPO_ROOT}/|" | sort)"
    fi
    # Hash the args first, then all file contents.
    {
        echo "args:${args}"
        xargs -r sha256sum <<< "${files}" 2>/dev/null
    } | sha256sum | awk '{print $1}'
}

# Publish the release's docs to GitHub Pages: `build_docs.sh release <X.Y.Z>
# --publish` deploys the version with mike, makes it the default, and waits
# for the GitHub Pages build. Warns with the retry command and returns 1 on
# failure; the caller fails the run, because the release artefact commit is
# already pushed and only the docs step needs a rerun.
deploy_versioned_docs() {
    local ver="$1"
    local docs_script="${REPO_ROOT}/docs/build_docs.sh"
    if [[ ! -x "${docs_script}" ]]; then
        warn "Versioned docs deploy: ${docs_script} not found/executable."
        return 1
    fi
    phase "Publishing docs for ${ver} → GitHub Pages"
    log ""
    if ! (cd "${REPO_ROOT}" && ./docs/build_docs.sh release "${ver}" --publish); then
        warn "Publishing the ${ver} docs failed."
        warn "  Release commit + tag are already made; retry with:"
        warn "    ./docs/build_docs.sh release ${ver} --publish"
        return 1
    fi
    log "✓ Docs for ${ver} published as the default version."
    return 0
}

# The first verification build of a release run starts from clean staging,
# so the cohort is proven to compile from a clean checkout — not from
# incrementally staged headers (out/build/include) or a stale build cache
# that could mask a missing dependency (see #638). Runs once per invocation
# (guarded); the Binder SDK in out/target is preserved, so there is no SDK
# rebuild and the clean is fast.
_VERIFY_CLEAN_DONE=0
verification_clean_once() {
    [[ "${_VERIFY_CLEAN_DONE}" -eq 1 ]] && return 0
    _VERIFY_CLEAN_DONE=1
    phase "Pre-verification clean (once): build/, out/build/include, build cache"
    rm -rf "${REPO_ROOT}/build"
    # Preserve the dev-layout binder SDK headers (out/build/include/binder_sdk):
    # deleting them while out/target/.sdk_ready survives leaves every snapshot
    # build unable to find binder/IBinder.h, failing verification.
    if [[ -d "${REPO_ROOT}/out/build/include/binder_sdk" ]]; then
        mv "${REPO_ROOT}/out/build/include/binder_sdk" "${REPO_ROOT}/out/build/.binder_sdk.keep"
    fi
    rm -rf "${REPO_ROOT}/out/build/include"
    if [[ -d "${REPO_ROOT}/out/build/.binder_sdk.keep" ]]; then
        mkdir -p "${REPO_ROOT}/out/build/include"
        mv "${REPO_ROOT}/out/build/.binder_sdk.keep" "${REPO_ROOT}/out/build/include/binder_sdk"
    fi
    rm -f "${BUILD_CACHE_FILE}"
    log "  Cleared build/, out/build/include and ${BUILD_CACHE_FILE#"${REPO_ROOT}/"} —"
    log "  verification builds from clean staging (Binder SDK in out/target kept)."
}

run_verification_build() {
    local label="$1"          # "current cohort" / "released cohort"
    local log_file="$2"
    shift 2
    mkdir -p "$(dirname "${log_file}")"

    # Force a from-scratch build for the first verification pass of this run.
    verification_clean_once

    # Cache lookup — skip if these exact inputs already built successfully.
    local key="$*"
    local input_sha cached
    input_sha="$(build_cache_build_hash "$@")"
    cached="$(build_cache_lookup "build" "${key}" 2>/dev/null || true)"
    if [[ -n "${cached}" ]]; then
        local cached_sha="${cached%%$'\t'*}"
        local cached_status="${cached##*$'\t'}"
        if [[ "${cached_sha}" == "${input_sha}" && "${cached_status}" == "ok" ]]; then
            log "  Verification build (${label}) SKIPPED — cache hit (inputs unchanged since last success)"
            return 0
        fi
    fi

    phase "Verification build (${label}): ./build_modules.sh $*"
    log ""
    log "Verification build (${label}) — output streamed to ${log_file#${REPO_ROOT}/}"
    if [[ "${VERBOSE:-0}" -eq 1 ]]; then
        if ! (cd "${REPO_ROOT}" && ./build_modules.sh "$@" 2>&1 | tee "${log_file}"); then
            die "Verification build (${label}) failed — see ${log_file}. Aborting release."
        fi
    else
        if ! (cd "${REPO_ROOT}" && ./build_modules.sh "$@" > "${log_file}" 2>&1); then
            warn "Verification build (${label}) failed. Last error lines from ${log_file}:"
            grep -E '^(❌|ERROR|FAIL|error:)' "${log_file}" | head -10 | sed 's/^/    /' >&2 \
                || tail -30 "${log_file}" | sed 's/^/    /' >&2
            die "Verification build (${label}) failed. Aborting release."
        fi
    fi
    log "  Verification build (${label}) OK"
    build_cache_record "build" "${key}" "${input_sha}" "ok"
}

# ----------------------------------------------------------------------------
# Release plan helpers (#578)
# ----------------------------------------------------------------------------
#
# The "plan" is implicit in the working tree: a module is staged when
# its <comp>/<X.Y.Z.W>/ snapshot dir exists on disk AND isn't present
# in the last release tag. `stage <module>` runs the writes that put it
# there; `drop <module>` reverts them. No separate YAML file.
#
# Subcommands:
#   ./release.sh stage <module>... [--version X.Y.Z.W]  write snapshot + metadata
#   ./release.sh stage all [<module> --version X]...    same, for every qualifying module
#   ./release.sh unpin <module>|all                     forget a remembered --version pin
#   ./release.sh drop  <module>                         revert the writes
#   ./release.sh plan                                   read-only table view
#   ./release.sh check [<module>]                       preview without staging
#   ./release.sh clean (alias: reset)                   full reset — revert all
#                                                        release artefacts, remove
#                                                        untracked snapshot dirs

# Full release-state reset: undoes whatever a partial-or-complete
# default ./release.sh run wrote into the worktree, plus clears the
# plan. Targeted (not `git checkout -- .`) — only touches the files
# the release pipeline owns:
#   - per-component metadata.yaml
#   - versions_released.yaml
#   - mkdocs.yml
#   - CHANGELOG.md
#   - docs/releases/<release>.md  (removed if untracked)
#   - <comp>/<version>/  snapshot dirs that aren't tracked in git
# Operator's unrelated worktree edits are left alone.
plan_clean() {
    log "Resetting release state..."

    # 1. Tracked release artefacts — unstage + restore worktree.
    local touched=()
    while IFS= read -r f; do
        [[ -z "${f}" ]] || touched+=("${f}")
    done < <(
        git -C "${REPO_ROOT}" diff --cached --name-only \
            -- '*/metadata.yaml' versions_released.yaml mkdocs.yml CHANGELOG.md RAG_STATUS_REPORT.md 2>/dev/null
        git -C "${REPO_ROOT}" diff --name-only \
            -- '*/metadata.yaml' versions_released.yaml mkdocs.yml CHANGELOG.md RAG_STATUS_REPORT.md 2>/dev/null
    )
    if [[ ${#touched[@]} -gt 0 ]]; then
        mapfile -t touched < <(printf '%s\n' "${touched[@]}" | sort -u)
        for f in "${touched[@]}"; do
            git -C "${REPO_ROOT}" restore --staged --worktree -- "${f}" 2>/dev/null \
                || git -C "${REPO_ROOT}" checkout -- "${f}" 2>/dev/null || true
        done
        log "  Reverted ${#touched[@]} tracked release-artefact file(s)."
    fi

    # 2a. Tracked-snapshot worktree changes — revert any unstaged or
    # staged modifications inside <comp>/<X.Y.Z[.W]>/ dirs. Snapshots
    # are supposed to be immutable; if files inside one have been
    # modified (or deleted) since their commit, `clean` undoes that.
    # Catches the case where a prior test run regenerated the snapshot
    # contents in place.
    local restored=0
    while IFS= read -r f; do
        [[ -n "${f}" ]] || continue
        git -C "${REPO_ROOT}" restore --staged --worktree -- "${f}" 2>/dev/null || true
        restored=$((restored + 1))
    done < <(
        git -C "${REPO_ROOT}" status --short \
            | awk '{print $NF}' \
            | grep -E '^(vsi/)?[a-z][a-z0-9_]*/[0-9]+(\.[0-9]+){2,3}/' \
            || true
    )
    [[ ${restored} -gt 0 ]] && log "  Restored ${restored} modified file(s) inside tracked snapshot dir(s)."

    # 2b. Untracked snapshot directories — <comp>/<X.Y.Z[.W]>/ that
    # aren't in git's index. Tracked released snapshots stay.
    local removed=0
    while IFS= read -r -d '' d; do
        local rel="${d#${REPO_ROOT}/}"
        # Verify the dir name looks like a version (defence in depth).
        local ver="${rel##*/}"
        [[ "${ver}" =~ ^[0-9]+(\.[0-9]+){2,3}$ ]] || continue
        # Skip if anything inside is tracked.
        if [[ -n "$(git -C "${REPO_ROOT}" ls-files -- "${rel}" 2>/dev/null | head -1)" ]]; then
            continue
        fi
        rm -rf "${d}"
        removed=$((removed + 1))
    done < <(find "${REPO_ROOT}" -maxdepth 3 -mindepth 2 -type d -regextype posix-extended \
                -regex "${REPO_ROOT}/(vsi/)?[a-z][a-z0-9_]*/[0-9][0-9.]*" -print0 2>/dev/null)
    [[ ${removed} -gt 0 ]] && log "  Removed ${removed} untracked snapshot dir(s)."

    # 3. Release-notes files a release attempt created (we never overwrite
    # pre-existing ones). A file not in HEAD is the attempt's, whether it is
    # untracked or staging already added it to the index (#1077): take it
    # out of the index as well as the worktree.
    local removed_notes=0
    while IFS= read -r -d '' nf; do
        local rel="${nf#${REPO_ROOT}/}"
        if ! git -C "${REPO_ROOT}" cat-file -e "HEAD:${rel}" 2>/dev/null; then
            git -C "${REPO_ROOT}" rm -q -f --cached --ignore-unmatch -- "${rel}" >/dev/null 2>&1 || true
            rm -f "${nf}"
            removed_notes=$((removed_notes + 1))
        fi
    done < <(find "${REPO_ROOT}/docs/releases" -maxdepth 1 -type f -name '[0-9]*.md' -print0 2>/dev/null)
    [[ ${removed_notes} -gt 0 ]] && log "  Removed ${removed_notes} docs/releases/X.Y.Z.md file(s) the attempt created."

    # 4. Forget remembered --version pins (out/.release-pins).
    if [[ -f "${REPO_ROOT}/out/.release-pins" ]]; then
        rm -f "${REPO_ROOT}/out/.release-pins"
        log "  Cleared remembered version pins (out/.release-pins)."
    fi

    # 5. Wipe the gh API cache so a fresh run re-pulls PR labels in case
    # any were changed since the last run. (commit→PR mappings are
    # immutable, but labels can be re-applied.)
    if [[ -f "${REPO_ROOT}/out/.gh-cache" ]]; then
        rm -f "${REPO_ROOT}/out/.gh-cache"
        log "  Cleared gh API cache (out/.gh-cache)."
    fi

    log "✓ Release state reset. Worktree is back to the pre-release-attempt state."
}

# Per-module drop — reverts everything `stage <module>` wrote:
#   * removes the staged <comp>/<NEXT_VERSION>/ snapshot dir (only if
#     not present in the baseline release tag — never touches tracked
#     released snapshots)
#   * restores <comp>/metadata.yaml to its pre-staged version
#   * restores versions_released.yaml's <comp>: entry to what it was
#   * restores any mkdocs.yml nav entries we added
# Leaves unrelated working-tree edits alone.
plan_remove() {
    local comp="$1"
    [[ -n "${comp}" ]] || die "drop: missing <module> argument."
    [[ -f "${REPO_ROOT}/${comp}/metadata.yaml" ]] \
        || die "drop: ${comp}/metadata.yaml not found — no such component."

    local baseline removed=0
    baseline="$(git -C "${REPO_ROOT}" describe --tags --abbrev=0 2>/dev/null || true)"

    # Identify the staged version dir (one not present in baseline tag).
    local ver_dir ver
    for ver_dir in "${REPO_ROOT}/${comp}"/*/; do
        [[ -d "${ver_dir}" ]] || continue
        ver="${ver_dir%/}"
        ver="${ver##*/}"
        [[ "${ver}" =~ ^[0-9]+(\.[0-9]+){2,3}$ ]] || continue
        if [[ -n "${baseline}" ]]; then
            if [[ -n "$(git -C "${REPO_ROOT}" ls-tree -d --name-only "${baseline}" "${comp}/${ver}" 2>/dev/null)" ]]; then
                continue   # tracked released — leave it alone
            fi
        fi
        # Untracked / staged — remove it.
        git -C "${REPO_ROOT}" reset HEAD -- "${comp}/${ver}/" >/dev/null 2>&1 || true
        rm -rf "${ver_dir}"
        removed=1
    done

    # Restore metadata.yaml + versions_released.yaml + mkdocs.yml for this
    # component (only — leaves other modules' staged state intact).
    git -C "${REPO_ROOT}" restore --staged --worktree -- \
        "${comp}/metadata.yaml" versions_released.yaml mkdocs.yml 2>/dev/null || true

    if [[ "${removed}" -eq 1 ]]; then
        log "✓ ${comp} unstaged: snapshot dir + metadata.yaml + manifest entries reverted."
    else
        log "ℹ️  ${comp} was not staged — nothing to revert."
    fi
}

# (Plan is now scanned from the worktree by plan_load above.)
# Populates: PLAN_COMPONENTS (assoc: comp -> "" or explicit version),
#            PLAN_RELEASE_VERSION (top-level release_version: or empty).
# Discover what's already staged by scanning the working tree, not by
# reading a YAML file. A module is "staged" if a <comp>/<X.Y.Z.W>/
# snapshot dir exists on disk that isn't present in the baseline (last
# release tag). That captures everything `stage <module>` has written —
# the snapshot dir, metadata.yaml bump, manifest updates — without a
# separate persistence file.
declare -A PLAN_COMPONENTS=()
PLAN_RELEASE_VERSION=""
plan_load() {
    PLAN_COMPONENTS=()
    PLAN_RELEASE_VERSION=""
    local baseline
    baseline="$(git -C "${REPO_ROOT}" describe --tags --abbrev=0 2>/dev/null || true)"
    local comp_dir comp ver_dir ver
    # vsi/<comp>/current as well: the detector stages nested components too.
    for comp_dir in "${REPO_ROOT}"/*/current "${REPO_ROOT}"/vsi/*/current; do
        [[ -d "${comp_dir}" ]] || continue
        comp="${comp_dir%/current}"
        comp="${comp#${REPO_ROOT}/}"
        # Scan version-shaped subdirs of this component.
        for ver_dir in "${REPO_ROOT}/${comp}"/*/; do
            [[ -d "${ver_dir}" ]] || continue
            ver="${ver_dir%/}"
            ver="${ver##*/}"
            [[ "${ver}" =~ ^[0-9]+(\.[0-9]+){2,3}$ ]] || continue
            # In baseline? then it\'s already released, not staged.
            if [[ -n "${baseline}" ]]; then
                if [[ -n "$(git -C "${REPO_ROOT}" ls-tree -d --name-only "${baseline}" "${comp}/${ver}" 2>/dev/null)" ]]; then
                    continue
                fi
            fi
            # Staged. (One staged version per component is the model — if
            # somehow there are multiple, we record the highest.)
            PLAN_COMPONENTS[$comp]=""
        done
    done
}

# Subcommand dispatch — must run BEFORE the standard arg parser sees
# anything. The subcommands edit the plan file and exit; they don't
# trigger a release run.
# Version pins from `stage <module> --version X` — declared before the
# subcommand parser assigns into it (assoc assignment before declare -A
# degrades to arithmetic subscript evaluation).
declare -A PIN_VERSIONS=()
# Confirmed change classes from `stage <module> --confirm major|minor|bugfix
# "<reason>"` (#875): the operator settles the class, the version follows
# from the released one. Stored as the internal bump name (generation,
# minor, patch) and resolved where the released version is known.
declare -A PIN_CLASS=()
declare -A PIN_REASON=()
# A version an earlier `stage` run already wrote, which the audit accepted:
# 1 = the compiler's version, 2 = a confirmation the release notes record.
# It is reused like a pin but is not one, so the plan shows its class.
declare -A PIN_STAGED=()

# Pins are remembered in out/.release-pins (gitignored) so the operator sets
# the odd version once — `stage all avclock --version 0.2.1.0` — and later
# `stage all` / --apply runs keep it. Each line is tied to the last release
# tag, so a pin lapses once that release is tagged. Format, tab-delimited:
#   <module><TAB><X.Y.Z.W | major | minor | bugfix><TAB><last tag when pinned>[<TAB><reason>]
PIN_FILE="${REPO_ROOT}/out/.release-pins"
_pin_baseline="$(git -C "${REPO_ROOT}" describe --tags --abbrev=0 2>/dev/null || true)"
_class_bump() {   # major|minor|bugfix -> internal bump name
    case "$1" in
        major)  echo "generation" ;;
        minor)  echo "minor" ;;
        bugfix) echo "patch" ;;
        *)      return 1 ;;
    esac
}
_version_bump() {   # 0.g.m.p old, new -> internal bump name
    local -a a b
    IFS=. read -r -a a <<<"$1"; IFS=. read -r -a b <<<"$2"
    if   [[ "${a[1]:-}" != "${b[1]:-}" ]]; then echo "generation"
    elif [[ "${a[2]:-}" != "${b[2]:-}" ]]; then echo "minor"
    elif [[ "${a[3]:-}" != "${b[3]:-}" ]]; then echo "patch"
    else echo "none"
    fi
}
# Publish GitHub release <version> in <repo> from <notes> (generated notes when
# that file is missing), and stop unless it exists afterwards: a failed
# `gh release create` must not let --complete report success (#1076).
publish_github_release() {
    local version="$1" repo="$2" notes="$3"
    local retry="Re-run: ./scripts/release.sh --complete --release-version ${version}"
    command -v gh >/dev/null 2>&1 \
        || die "gh CLI not available, so the GitHub release ${version} cannot be created. Install gh. ${retry}"
    if gh release view "${version}" --repo "${repo}" >/dev/null 2>&1; then
        log "  ✓ GitHub release ${version} already exists — skipping create."
        return 0
    fi
    if [[ -f "${notes}" ]]; then
        gh release create "${version}" --repo "${repo}" --target main --title "${version}" \
            --notes-file "${notes}" || warn "gh release create failed."
    else
        warn "Release notes file ${notes} not found — creating release with generated notes."
        gh release create "${version}" --repo "${repo}" --target main --title "${version}" \
            --generate-notes || warn "gh release create failed."
    fi
    gh release view "${version}" --repo "${repo}" >/dev/null 2>&1 \
        || die "GitHub release ${version} was not created. ${retry}"
    log "  ✓ GitHub release ${version} published."
}
# The PRs merged into develop after <since> (an ISO-8601 time) in <repo> whose
# milestone is not <version>, one "#N <milestone> <title>" per line; nothing
# when all are on it. Fails if GitHub cannot be asked (#1076).
milestone_mismatches() {
    local version="$1" since="$2" repo="$3"
    gh pr list --repo "${repo}" --base develop --state merged --limit 1000 \
        --search "merged:>${since}" --json number,title,milestone \
        --jq ".[] | select(.milestone.title != \"${version}\") | \"#\\(.number) \\(.milestone.title // \"none\") \\(.title)\""
}
_bump_class() {   # internal bump name -> major|minor|bugfix
    case "$1" in
        generation) echo "major" ;;
        patch)      echo "bugfix" ;;
        *)          echo "$1" ;;
    esac
}
# The confirmation recorded for <comp> at <version> in release notes <file>,
# as "confirmed <class>: <reason>", or nothing. Reads the Component bumps
# table (#1079) and the bullet list written up to 0.23.1:
#   | `comp` | 0.3.0.0 | 0.3.1.0 | Minor (confirmed) | <reason> |
#   - `comp` → 0.3.1.0 (confirmed minor: <reason>)
_notes_confirmed() {
    local comp="$1" ver="${2//./\\.}" file="$3" row
    [[ -f "${file}" ]] || return 0
    row="$(grep -hE "^\| \`${comp}\` \| [^|]* \| ${ver} \| (Major|Minor|Bugfix) \(confirmed\) \| " "${file}" | head -1)"
    if [[ -n "${row}" ]]; then
        sed -E 's/^\|[^|]*\|[^|]*\|[^|]*\| (Major|Minor|Bugfix) \(confirmed\) \| (.*) \|$/\1\t\2/' <<<"${row}" \
            | awk -F'\t' '{ printf "confirmed %s: %s\n", tolower($1), $2 }' | sed 's/\\|/|/g'
        return 0
    fi
    grep -hoE "^- \`${comp}\` → ${ver} \(confirmed (major|minor|bugfix): .*\)$" "${file}" 2>/dev/null \
        | head -1 | sed -E 's/^[^(]*\((.*)\)$/\1/' || true
}
# One row of the Component bumps table: comp, released version (empty for a
# first release), new version, the confirmed class (empty when none) and its
# reason. _notes_confirmed reads the row back.
_notes_bump_row() {
    local comp="$1" from="$2" to="$3" confirmed="$4" reason="$5" cls why
    if [[ -n "${confirmed}" ]]; then
        cls="$(_bump_class "${confirmed}")"
        cls="${cls^} (confirmed)"
        why="${reason//|/\\|}"
    elif [[ -z "${from}" ]]; then
        cls="New"; why="First release"
    else
        cls="$(_bump_class "$(_version_bump "${from}" "${to}")")"
        cls="${cls^}"; why="The compiler's class"
    fi
    echo "| \`${comp}\` | ${from:-—} | ${to} | ${cls} | ${why} |"
}
pins_load() {
    [[ -f "${PIN_FILE}" ]] || return 0
    local comp val base reason
    while IFS=$'\t' read -r comp val base reason; do
        [[ -n "${comp}" && "${base}" == "${_pin_baseline}" ]] || continue
        if [[ "${val}" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then
            if [[ -n "$(_release_version_error "${val}")" ]]; then
                warn "Ignoring remembered pin ${comp} ${val}: $(_release_version_error "${val}")."
                continue
            fi
            PIN_VERSIONS[$comp]="${val}"
        elif _class_bump "${val}" >/dev/null; then
            PIN_CLASS[$comp]="$(_class_bump "${val}")"
        fi
        [[ -n "${reason}" ]] && PIN_REASON[$comp]="${reason}"
    done < "${PIN_FILE}"
    return 0
}
pins_save() {
    mkdir -p "$(dirname "${PIN_FILE}")"
    local comp val
    : > "${PIN_FILE}"
    for comp in $(printf '%s\n' "${!PIN_VERSIONS[@]}" "${!PIN_CLASS[@]}" | sort -u); do
        val="${PIN_VERSIONS[$comp]:-$(_bump_class "${PIN_CLASS[$comp]:-}")}"
        printf '%s\t%s\t%s\t%s\n' "${comp}" "${val}" "${_pin_baseline}" "${PIN_REASON[$comp]:-}" >> "${PIN_FILE}"
    done
    [[ ${#PIN_VERSIONS[@]} -gt 0 || ${#PIN_CLASS[@]} -gt 0 ]] || rm -f "${PIN_FILE}"
}
# The release-version rules: era 0 is 0.<major 1-99>.<minor>.<bugfix>; after
# the freeze (era 1) only minor moves, 1.0.<minor>.0. Prints why a version
# breaks them, or nothing when it is valid.
_release_version_error() {
    local v="$1"
    [[ "${v}" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || { echo "not a version (X.Y.Z.W)"; return; }
    case "${v}" in
        0.0.*) echo "an era-0 major is at least 1" ;;
        0.*)   ;;
        1.*)   [[ "${v}" =~ ^1\.0\.[0-9]+\.0$ ]] \
                   || echo "after the freeze only minor moves: 1.0.<minor>.0" ;;
        *)     echo "the era is 0 (specification) or 1 (frozen)" ;;
    esac
}
pin_set() {
    local _err
    _err="$(_release_version_error "$2")"
    [[ -z "${_err}" ]] || die "pin: '$2' — ${_err}."
    [[ -f "${REPO_ROOT}/$1/metadata.yaml" ]] || die "pin: $1/metadata.yaml not found — no such component."
    PIN_VERSIONS[$1]="$2"
    unset 'PIN_CLASS[$1]' 'PIN_REASON[$1]'
}
pin_confirm() {   # <module> <major|minor|bugfix> <reason>
    [[ -f "${REPO_ROOT}/$1/metadata.yaml" ]] || die "confirm: $1/metadata.yaml not found — no such component."
    _class_bump "$2" >/dev/null || die "confirm: '$2' is not a change class (major, minor or bugfix)."
    [[ -n "${3// /}" && "$3" != -* ]] \
        || die "confirm: say why — ./release.sh stage all $1 --confirm $2 \"<reason>\""
    PIN_CLASS[$1]="$(_class_bump "$2")"
    PIN_REASON[$1]="${3//$'\t'/ }"
    unset 'PIN_VERSIONS[$1]'
}
# One `stage all` pin: `<module> --version X.Y.Z.W` or
# `<module> --confirm <class> "<reason>"`.
_stage_pin_args() {
    case "${2:-}" in
        --version)
            [[ -n "${3:-}" ]] || die "--version requires a value"
            pin_set "$1" "$3" ;;
        --confirm)
            pin_confirm "$1" "${3:-}" "${4:-}" ;;
        *)  die "stage all: pin a module as '<module> --version X.Y.Z.W' or '<module> --confirm major|minor|bugfix \"<reason>\"'" ;;
    esac
}
pins_load

case "${1:-}" in
    stage)
        shift
        _add_comp="${1:-}"
        # `./release.sh stage all` is the bulk path — sets ACCEPT_ALL
        # and falls through to the main pipeline, which detects every
        # qualifying module and stages them in one go. Skipped + zero-
        # bump modules are excluded automatically.
        if [[ "${_add_comp}" == "all" ]]; then
            shift
            ACCEPT_ALL=1
            # `stage all` must ALSO run the writes — ACCEPT_ALL alone only
            # flips the in-memory Planned flag during the per-component
            # loop; without STAGE_AND_WRITE=1, DO_WRITES stays 0 and the
            # snapshot/metadata pipeline never fires.
            STAGE_AND_WRITE=1
            # Optional pins: `stage all <module> --version X.Y.Z.W ...` or
            # `stage all <module> --confirm <class> "<reason>" ...` override
            # the label-derived bump for that module; the audit accepts one
            # at or above the code's level. Any --flags after them fall
            # through to the main parser.
            while [[ $# -gt 0 && "$1" != -* ]]; do
                _stage_pin_args "$@"
                [[ "$2" == "--confirm" ]] && shift 4 || shift 3
            done
            pins_save
        else
            _add_ver=""
            _last_comp=""
            _staged_any=0
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --version)
                        [[ $# -ge 2 ]] || die "--version requires a value"
                        [[ -n "${_last_comp}" ]] \
                            || die "stage: --version must follow a <module> name."
                        pin_set "${_last_comp}" "$2"
                        shift 2
                        ;;
                    --confirm)
                        [[ -n "${_last_comp}" ]] \
                            || die "stage: --confirm must follow a <module> name."
                        pin_confirm "${_last_comp}" "${2:-}" "${3:-}"
                        shift 3
                        ;;
                    # Not a stage option — hand the rest to the main parser so
                    # `stage <module> --no-build` works like `stage all` does.
                    -*) break ;;
                    *)
                        [[ -f "${REPO_ROOT}/${1}/metadata.yaml" ]] \
                            || die "stage: ${1}/metadata.yaml not found — no such component."
                        STAGE_AND_WRITE_MODULES+=("${1}")
                        _last_comp="${1}"
                        _staged_any=1
                        shift
                        ;;
                esac
            done
            [[ "${_staged_any}" -eq 1 ]] \
                || die "stage: missing <module> argument. Usage: ./release.sh stage <module>... [--version X.Y.Z.W | --confirm major|minor|bugfix \"<reason>\"]"
            STAGE_AND_WRITE=1
            pins_save
            # Fall through to the standard pipeline; it processes the queue.
        fi
        ;;
    drop)
        shift
        plan_remove "${1:-}"
        exit 0
        ;;
    unpin)
        shift
        [[ -n "${1:-}" ]] || die "unpin: name a module, or 'all'."
        if [[ "$1" == "all" ]]; then
            mapfile -t _unpin < <(printf '%s\n' "${!PIN_VERSIONS[@]}" "${!PIN_CLASS[@]}" | grep . | sort -u)
        else
            [[ -n "${PIN_VERSIONS[$1]+x}" || -n "${PIN_CLASS[$1]+x}" ]] || die "unpin: $1 is not pinned."
            _unpin=("$1")
        fi
        # A module already staged at its pinned version keeps that version in
        # metadata.yaml + its snapshot, and the audit recovers it as a pin.
        # Unstage it first, or the unpin would be silently undone.
        for _c in "${_unpin[@]}"; do
            for _vd in "${REPO_ROOT}/${_c}"/*/; do
                _v="${_vd%/}"; _v="${_v##*/}"
                [[ "${_v}" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || continue
                [[ -n "${_pin_baseline}" \
                   && -n "$(git -C "${REPO_ROOT}" ls-tree -d --name-only "${_pin_baseline}" -- "${_c}/${_v}")" ]] && continue
                die "unpin: ${_c} is staged at ${_v}. Unstage it first: ./release.sh drop ${_c}"
            done
        done
        for _c in "${_unpin[@]}"; do unset 'PIN_VERSIONS[$_c]' 'PIN_CLASS[$_c]' 'PIN_REASON[$_c]'; done
        pins_save
        log "✓ Unpinned $1. It is staged by its labels on the next stage run."
        exit 0
        ;;
    plan)
        # `plan` is now a synonym for the bare-script table view.
        ;;
    clean|reset)
        plan_clean
        exit 0
        ;;
    check)
        # `check` shows what's changed and the would-be bump per module —
        # bypasses the release_plan gate so the operator can see ALL
        # detected changes before deciding what to `module`. Optional
        # positional arg restricts to one module:
        #   ./release.sh check               (all touched modules)
        #   ./release.sh check bootreason    (just bootreason)
        shift
        CHECK_MODE=1
        DRY_RUN=1
        # Consume the optional positional module name. Anything starting
        # with -- is a flag for the main parser, not the module name.
        if [[ $# -gt 0 && "${1:0:2}" != "--" ]]; then
            CHECK_MODULE="$1"
            shift
        fi
        # Fall through into the standard arg parser for any --flags.
        ;;
    "")
        # No subcommand — fall through to default plan/check view.
        ;;
    -*)
        # Starts with a flag — fall through to standard arg parser.
        ;;
    *)
        # Positional module name(s): one or more module names move from
        # "not planned" to "planned" AND run the per-module write pipeline
        # (steps 1-5: regen, snapshot, metadata, versions_released.yaml,
        # mkdocs.yml, docs/releases/<X>.md skeleton, CHANGELOG.md section).
        # No branch / no tag — those are deferred to a final `--apply`.
        #
        #   ./release.sh bootreason             stage + write bootreason
        #   ./release.sh bootreason common      stage + write both
        #
        # Anything that looks like a flag (-prefixed) falls through.
        STAGE_AND_WRITE_MODULES=()
        while [[ $# -gt 0 && "${1:0:1}" != "-" ]]; do
            _m="$1"
            if [[ ! -f "${REPO_ROOT}/${_m}/metadata.yaml" ]]; then
                die "Unknown subcommand or module: ${_m}
  Subcommands: stage | drop | plan | check | clean | reset
  Or a known module name (e.g. ./release.sh bootreason)."
            fi
            STAGE_AND_WRITE_MODULES+=("${_m}")
            shift
        done
        # Fall through into the arg parser + main pipeline. DO_WRITES is
        # forced on; --apply will turn DO_BRANCH on too.
        STAGE_AND_WRITE=1
        ;;
esac

if [[ ${#PIN_VERSIONS[@]} -gt 0 || ${#PIN_CLASS[@]} -gt 0 ]]; then
    _pin_list=""
    for _c in $(printf '%s\n' "${!PIN_VERSIONS[@]}" "${!PIN_CLASS[@]}" | sort -u); do
        _pin_list="${_pin_list:+${_pin_list}, }${_c} ${PIN_VERSIONS[$_c]:-$(_bump_class "${PIN_CLASS[$_c]:-}")}"
        [[ -n "${PIN_REASON[$_c]:-}" ]] && _pin_list="${_pin_list} (${PIN_REASON[$_c]})"
    done
    log "📌 Pinned versions: ${_pin_list}  (./release.sh unpin <module>|all to drop)"
fi

# Defaults for arg parser. Use ${VAR:-0} so the subcommand fall-throughs
# above can pre-set flags without us stomping them here.
CHECK_MODE="${CHECK_MODE:-0}"
CHECK_MODULE="${CHECK_MODULE:-}"
STAGE_AND_WRITE="${STAGE_AND_WRITE:-0}"

APPLY="${APPLY:-0}"
COMMIT="${COMMIT:-0}"
COMPLETE="${COMPLETE:-0}"
REFRESH_METADATA="${REFRESH_METADATA:-0}"
CHECK_MILESTONE="${CHECK_MILESTONE:-0}"
REFRESH_CHECK_ONLY="${REFRESH_CHECK_ONLY:-0}"
DRY_RUN="${DRY_RUN:-0}"
SINCE_REF="${SINCE_REF:-}"
NO_GH="${NO_GH:-0}"
ACCEPT_ALL="${ACCEPT_ALL:-0}"
VERBOSE=0

usage() {
    cat <<'EOF'
Release Version Bump Tool

Subcommands (manage what's staged for the next release):
  ./release.sh stage <module>... [--version X.Y.Z.W]   stage module(s) (auto-bump unless --version pinned)
  ./release.sh stage all [<module> --version X.Y.Z.W]...
                                                       stage every qualifying module, pinning the
                                                       ones named. Pins are remembered (out/.release-pins)
                                                       for later stage/--apply runs until the next tag.
  ./release.sh stage all <module> --confirm major|minor|bugfix "<reason>"
                                                       settle a label/code disagreement by class: the
                                                       version follows from the released one, the reason
                                                       goes into the derivation and the release notes.
                                                       Also works after `stage <module>`; remembered like a pin.
  ./release.sh unpin  <module>|all                     forget a remembered pin
  ./release.sh drop   <module>                         unstage module
  ./release.sh plan                                    show current plan
  ./release.sh check  [<module>]                       preview detected changes for ALL touched
                                                       modules (or one specific module) without
                                                       staging. Read-only.
  ./release.sh clean | reset                           full reset — revert all release artefacts
                                                       (metadata.yaml, versions_released.yaml,
                                                       mkdocs.yml, CHANGELOG.md), remove untracked
                                                       <comp>/<version>/ snapshot dirs and
                                                       docs/releases/X.Y.Z.md, and wipe the plan.
                                                       Use after --apply or to abort a half-done run.

Metadata + RAG report refresh:
  ./release.sh --refresh-metadata                      sync metadata.yaml version: to the tracked
                                                       snapshot, regenerate RAG_STATUS_REPORT.md,
                                                       git add both, stop. Operator commits.
  ./release.sh --check-metadata                        same comparison, read-only, non-zero exit
                                                       if either is stale. Suitable for CI.

Milestone check:
  ./release.sh --check-milestone [--release-version X.Y.Z]
                                                       read-only: list every PR merged into develop
                                                       since the last tag that is not on milestone
                                                       X.Y.Z; non-zero exit if any, or if GitHub
                                                       cannot be reached.

Release run (no subcommand):
  ./scripts/release.sh [--dry-run] [--apply] [--since <ref>]
                       [--release-version X.Y.Z]
                       [--no-gh] [--no-snapshot] [--no-mkdocs]
                       [--no-build] [--verbose]

Structural audit:
  ./scripts/release.sh --audit [--since <ref>] [--verbose]

  Read-only, always strict (exits non-zero on any flagged row). For EVERY
  component (not just touched ones) classifies the structural AIDL diff
  between the last frozen snapshot and current/ via the binder toolchain
  (aidl_ops dump-surface / diff-surface), then cross-checks it against
  the PR-label-implied change class and the metadata.yaml declared
  version. Detail of every structural change is printed for flagged rows
  (all rows with --verbose).

  The gate also runs AUTOMATICALLY on every write/branch path (stage and
  --apply), scoped to the components being written — no switches needed.
  --no-audit bypasses it (testing only; a real release MUST audit).

  (Release run only — the standalone --audit above always covers every
  buildable component.) Only components staged in the worktree are
  processed. The detector
  computes the bump level from PR labels since the base ref; an explicit
  --version pin from the plan overrides that.

Modes:
  default       PLAN view (read-only). Reads the staged state from the worktree, runs the
                detector for the staged modules, prints the per-module
                Current → Next bump table plus the change reasoning.
                Writes NOTHING. The output ends with the exact --apply
                command to run when the plan is right.

  stage         `stage <module>` (or `stage all`) writes the release
                artefacts: regenerates bindings, creates <module>/<version>/
                snapshots, updates metadata.yaml, versions_released.yaml and
                mkdocs.yml, generates the docs/releases/X.Y.Z.md skeleton,
                prepends the CHANGELOG.md section and runs both verification
                builds.

  --apply       Creates (or reuses) the release/X.Y.Z branch from the
                artefacts `stage` already wrote; writes nothing itself.
                Re-runs the released-cohort build when nothing was staged in
                the same invocation. With --commit it also commits and
                pushes that branch. No tag is created here — `git flow
                release finish X.Y.Z` makes the tag on main.

  --dry-run     Read-only like the default, plus a step-by-step preview of
                the pipeline `stage` would execute.

  --complete    Ship the release end-to-end from an already-committed
                release/X.Y.Z branch. Must be run AFTER --apply --commit
                has staged the cohort, committed snapshots, and pushed
                the release branch. Performs:
                  1. git flow release finish X.Y.Z (merges → main, tags,
                     back-merges to develop)
                  2. git push --follow-tags --atomic origin main develop
                  3. ./docs/build_docs.sh release X.Y.Z --publish (deploy + wait
                     for GitHub Pages publish + set-default — all gated
                     inside the docs script)
                  4. gh release create X.Y.Z from docs/releases/X.Y.Z.md
                Idempotent — re-runs after a partial failure pick up
                from the first incomplete step.

Options:
  --commit               On --apply, also commit the release artefacts and
                         push the release/X.Y.Z branch, then deploy the
                         versioned docs. Without it --apply stages only and
                         stops for review via `git diff --cached`.
  --refresh-metadata     Sync metadata.yaml version: to the highest tracked
                         snapshot, regenerate RAG_STATUS_REPORT.md, git add
                         both, and exit. Runs nothing else — no detector, no
                         snapshot, no build, no branch.
  --check-metadata       Read-only form of the above. Exits non-zero if
                         metadata.yaml or the report is stale. The report's
                         Generated date is ignored in the comparison.
  --check-milestone      Read-only. Every PR merged into develop since the
                         last tag must be on milestone X.Y.Z (from
                         --release-version or the release/X.Y.Z branch).
                         Lists the others and exits non-zero.
  --since <ref>          Base reference to diff from (default: nearest
                         reachable tag).
  --release-version X.Y.Z
                         Repo-level release version (e.g. "0.21.0").
                         Auto-detected from the last release tag by
                         bumping the minor segment if omitted. Override
                         only needed for point releases (0.20.0 -> 0.20.1).
  --no-gh                Disable GitHub label lookup; use local heuristics
                         only.
  --no-snapshot          Skip creating <module>/<version>/ frozen snapshots
                         (regenerate-then-copy step). Testing only — a
                         real release MUST snapshot.
  --no-mkdocs            Skip updating mkdocs.yml and the documentation
                         build.
  --no-build             Skip the verification builds (./build_modules.sh
                         all, ./docs/build_docs.sh build). Testing only —
                         a real release MUST build.
  --sync-labels [--write]
                         Record the release's decision on each PR (#875):
                         set its change-class label to the class its
                         components were released at, with a comment
                         saying why (and the --confirm reason). Previews;
                         --write applies. --complete runs it before the tag.
  --audit                Structural change-class audit (see above). Read-only,
                         always strict.
  --no-audit             Skip the automatic write-path audit gate. Testing
                         only — a real release MUST audit.
  --verbose              Print extra diagnostics.
  --help                 Show this help.

Environment:
  Prerequisites are bootstrapped automatically. build-tools/ is untracked
  and out/ is a build artefact, so on a CLEAN CLONE any mutating run
  (staged writes, --apply, --audit) stages the pinned AIDL toolchain and
  the Binder SDK via ./build_binder.sh before the detector runs. Read-only
  runs (bare scan, --dry-run, --check-metadata) never trigger it.

  BINDER_SDK_DIR         Pre-staged Binder SDK (Yocto / cross-compile).
  BINDER_TOOLCHAIN_ROOT  Pre-staged AIDL toolchain location.
  BINDER_SOURCE_DIR      Alias for the above.
                         Setting any of these disables auto-bootstrap: a
                         missing artefact is then a recipe error, and
                         building a host SDK over a cross-compiled one
                         would be wrong.
  SKIP_SDK_BOOTSTRAP=1   Skip the toolchain/SDK preflight entirely.
  SKIP_LINK_CHECK=1      Skip the repo-root markdown link validation.
  SKIP_PLATFORM_CHECK=1  Skip the GNU-userland / bash-4 guard. Risky: BSD sed
                         misreads `sed -i -E` as a backup suffix and silently
                         writes stray *-E files instead of editing in place.

Behavior (#712 change-class labels — label names mean what the fields mean):
  - "Major Change"    label   => major bump (0.g.m.p -> 0.(g+1).0.0) — breaking
  - "Minor Change"    label   => minor bump (0.g.m.p -> 0.g.(m+1).0) — additive
  - "New Interface"   label   => a new component starts at 0.1.0.0; any existing
                                 component the PR touches takes a minor bump
  - "documentation"   label   => bugfix bump (0.g.m.p -> 0.g.m.(p+1))
  - "Breaking Change" label   => retired; accepted as a deprecated alias of
                                 Major Change during transition
  - no relevant label         => minor bump (default), unless docs-only heuristic
                                 says bugfix

Per bumped component, `stage` runs:
  1. ./build_modules.sh <component>        # regenerate current/include + current/src
  2. cp -r <component>/current/ <component>/<NEXT_VERSION>/
  3. git add <component>/<NEXT_VERSION>/
  4. sed -i version: in <component>/metadata.yaml

Once per release, `stage` then runs:
  5. Update versions_released.yaml components: map entries
  6. Insert mkdocs.yml nav entries for each <component>/<version>/
  7. Generate docs/releases/<release>.md skeleton (if absent) and list it
     under Release Notes in mkdocs.yml
  8. Prepend CHANGELOG.md section for <release>, then
     ./docs/build_docs.sh build     # site builds; nav covers every doc set
  9. Audit docs + build configs for version-shaped strings (review only)
 10. ./build_modules.sh all                # build current cohort
 11. ./build_modules.sh manifest           # build released cohort via
                                            # versions_released.yaml

--apply then runs:
 12. git checkout -b release/<release>
 13. git commit  (with --commit)
 14. git push origin release/<release>  (with --commit)

The tag is NOT created by this script. `git flow release finish
<release>` creates the tag on main when it merges the release branch
in. This script stops at the pushed release branch.

No-op when no component changed:
  If no metadata.yaml moves, the script writes nothing, creates no
  snapshot, leaves mkdocs.yml unchanged, and does not create a release
  branch. Exit clean.

Notes:
  - Script is intended for manual release-time usage (not CI).
  - A bare ./release.sh is read-only. `stage <module>` writes the release
    artefacts; --apply only cuts the release branch from them.
EOF
}

# (log/phase/warn/die now defined above the plan helpers, near the top.)

RELEASE_VERSION=""
NO_SNAPSHOT="${NO_SNAPSHOT:-0}"
NO_MKDOCS="${NO_MKDOCS:-0}"
NO_BUILD="${NO_BUILD:-0}"
AUDIT=0
NO_AUDIT="${NO_AUDIT:-0}"
SYNC_LABELS=0
SYNC_WRITE=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --since)
            [[ $# -ge 2 ]] || die "--since requires a value"
            SINCE_REF="$2"
            shift 2
            ;;
        --apply)
            APPLY=1
            shift
            ;;
        --commit)
            COMMIT=1
            shift
            ;;
        --complete)
            COMPLETE=1
            shift
            ;;
        --refresh-metadata)
            REFRESH_METADATA=1
            shift
            ;;
        --check-metadata)
            REFRESH_METADATA=1
            REFRESH_CHECK_ONLY=1
            shift
            ;;
        --check-milestone)
            CHECK_MILESTONE=1
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --release-version)
            [[ $# -ge 2 ]] || die "--release-version requires a value (e.g. 0.21.0)"
            RELEASE_VERSION="$2"
            shift 2
            ;;
        --no-gh)
            NO_GH=1
            shift
            ;;
        --no-snapshot)
            NO_SNAPSHOT=1
            shift
            ;;
        --no-mkdocs)
            NO_MKDOCS=1
            shift
            ;;
        --no-build)
            NO_BUILD=1
            shift
            ;;
        --audit)
            AUDIT=1
            shift
            ;;
        --sync-labels)
            SYNC_LABELS=1
            shift
            ;;
        --write)
            SYNC_WRITE=1
            shift
            ;;
        --strict)
            warn "--strict is deprecated: the audit is always strict (#714)."
            shift
            ;;
        --no-audit)
            NO_AUDIT=1
            shift
            ;;
        --verbose|-v)
            VERBOSE=1
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            die "Unknown argument: $1"
            ;;
    esac
done

[[ "${DRY_RUN}" -eq 1 && "${APPLY}" -eq 1 ]] && die "--dry-run and --apply are mutually exclusive"

# ----------------------------------------------------------------------------
# --refresh-metadata / --check-metadata
# ----------------------------------------------------------------------------
#
# metadata.yaml is the SOURCE OF TRUTH, not a generated file: `status`,
# `reviewers`, `description`, `scope` and `notes` are human judgements that no
# script can derive. Only two things about it are machine-owned:
#
#   1. `version:` — must equal the highest frozen <comp>/<version>/ snapshot
#      actually tracked in git (the field header says "[release.sh] ... Do not
#      edit by hand").
#   2. RAG_STATUS_REPORT.md — generated FROM every metadata.yaml.
#
# release.sh already maintains both, but only on a write path with something
# staged. A PR that edits metadata.yaml alone (say, flipping reviewers to
# `recheck` after a breaking change) therefore leaves the committed report
# stale until the next release — which is exactly how videodecoder advertised
# "4/4 reviewed" for seven weeks while its metadata said `recheck`.
#
# This mode closes that gap without touching the release pipeline:
#   --refresh-metadata   sync version:, regenerate the report, git add both,
#                        and stop. The operator reviews and commits.
#   --check-metadata     same comparison, writes nothing, non-zero exit if
#                        anything is out of date. Suitable for CI.
#
# The report embeds today's date, so the comparison deliberately ignores the
# `Generated` row — otherwise a check would fail every day regardless of
# content.
# --check-milestone (#1076): read-only. A release ships every PR merged into
# develop since the last tag, so each must be on the release's milestone.
# GitHub, not commit subjects, says which PRs merged, so squash and merge
# commits are both covered.
if [[ "${CHECK_MILESTONE}" -eq 1 ]]; then
    if [[ -z "${RELEASE_VERSION}" ]]; then
        _cm_branch="$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD)"
        [[ "${_cm_branch}" =~ ^release/([0-9]+\.[0-9]+\.[0-9]+)$ ]] \
            || die "--check-milestone needs --release-version X.Y.Z, or to run on a release/X.Y.Z branch."
        RELEASE_VERSION="${BASH_REMATCH[1]}"
    fi
    command -v gh >/dev/null 2>&1 || die "--check-milestone needs the gh CLI."
    _cm_base="$(git -C "${REPO_ROOT}" describe --tags --abbrev=0 2>/dev/null)" \
        || die "--check-milestone: no release tag to compare against."
    _cm_since="$(git -C "${REPO_ROOT}" log -1 --format=%cI "${_cm_base}")"
    _cm_repo="$(git -C "${REPO_ROOT}" config --get remote.origin.url \
                | sed -E 's|.*github.com[:/](.*/.+).git$|\1|; s|.*github.com[:/](.*/.+)$|\1|')"
    phase "PRs merged into develop since ${_cm_base} must be on milestone ${RELEASE_VERSION}"
    _cm_out="$(milestone_mismatches "${RELEASE_VERSION}" "${_cm_since}" "${_cm_repo}")" \
        || die "Could not list merged PRs from GitHub (${_cm_repo}); nothing was checked."
    if [[ -n "${_cm_out}" ]]; then
        printf '%s\n' "${_cm_out}" | sed 's/^/  /'
        die "$(grep -c . <<<"${_cm_out}") merged PR(s) not on milestone ${RELEASE_VERSION}: set their milestone, then re-run."
    fi
    log "✓ Every PR merged since ${_cm_base} is on milestone ${RELEASE_VERSION}."
    exit 0
fi

if [[ "${REFRESH_METADATA}" -eq 1 ]]; then
    if [[ "${REFRESH_CHECK_ONLY}" -eq 1 ]]; then
        phase "Checking metadata.yaml + RAG_STATUS_REPORT.md are up to date (read-only)"
    else
        phase "Refreshing metadata.yaml + RAG_STATUS_REPORT.md"
    fi
    log ""

    _refresh_stale=0

    # 1. version: must match the highest tracked snapshot dir.
    _version_fixed=()
    _version_unreleased=()
    for _meta in "${REPO_ROOT}"/*/metadata.yaml; do
        [[ -f "${_meta}" ]] || continue
        _comp="${_meta%/metadata.yaml}"
        _comp="${_comp#${REPO_ROOT}/}"
        _meta_ver="$(awk -F': *' '$1=="version"{print $2; exit}' "${_meta}")"
        # Highest frozen snapshot tracked in git for this component.
        # `|| true`: grep exits 1 when a component has no frozen snapshot yet,
        # which under `set -o pipefail` would abort the whole run.
        _tracked_ver="$(git -C "${REPO_ROOT}" ls-tree -d --name-only HEAD "${_comp}/" 2>/dev/null \
            | awk -F/ '{print $NF}' \
            | grep -E '^[0-9]+(\.[0-9]+){2,3}$' \
            | sort -V | tail -1 || true)"
        if [[ -z "${_tracked_ver}" ]]; then
            # Never released — nothing to derive from, so metadata.yaml's
            # value is the only statement of intent. Report, never rewrite.
            _version_unreleased+=("${_comp} (metadata.yaml=${_meta_ver:-unset})")
            continue
        fi
        [[ "${_meta_ver}" == "${_tracked_ver}" ]] && continue
        _refresh_stale=1
        _version_fixed+=("${_comp}: ${_meta_ver:-unset} -> ${_tracked_ver}")
        if [[ "${REFRESH_CHECK_ONLY}" -ne 1 ]]; then
            update_metadata "${_meta}" "${_tracked_ver}"
            (cd "${REPO_ROOT}" && git add -- "${_comp}/metadata.yaml") || \
                warn "git add ${_comp}/metadata.yaml failed"
        fi
    done

    if [[ ${#_version_fixed[@]} -gt 0 ]]; then
        if [[ "${REFRESH_CHECK_ONLY}" -eq 1 ]]; then
            warn "metadata.yaml version: disagrees with the tracked snapshot:"
        else
            log "  version: synced to the highest tracked snapshot:"
        fi
        for _f in "${_version_fixed[@]}"; do log "      ${_f}"; done
    else
        log "  ✓ every released component's version: matches its tracked snapshot"
    fi
    if [[ ${#_version_unreleased[@]} -gt 0 ]]; then
        log ""
        log "  ℹ️  No released snapshot yet (version: left as declared):"
        for _f in "${_version_unreleased[@]}"; do log "      ${_f}"; done
    fi

    # 2. RAG_STATUS_REPORT.md — regenerate and compare ignoring the date row.
    log ""
    _rag_script="${REPO_ROOT}/scripts/generate_rag_report.sh"
    _rag_report="${REPO_ROOT}/RAG_STATUS_REPORT.md"
    if [[ ! -x "${_rag_script}" ]]; then
        warn "scripts/generate_rag_report.sh not executable — skipping report refresh."
    else
        _rag_before="$(mktemp)"
        cp "${_rag_report}" "${_rag_before}" 2>/dev/null || : >"${_rag_before}"
        if ! "${_rag_script}" >/dev/null; then
            rm -f "${_rag_before}"
            die "generate_rag_report.sh failed."
        fi
        # `Generated` carries today's date; comparing it would make the check
        # fail every day regardless of content.
        if diff -q <(grep -v '^| \*\*Generated\*\*' "${_rag_before}") \
                   <(grep -v '^| \*\*Generated\*\*' "${_rag_report}") >/dev/null 2>&1; then
            log "  ✓ RAG_STATUS_REPORT.md already up to date"
            # Restore the original so a no-op refresh doesn't dirty the
            # worktree with nothing but a date change.
            cp "${_rag_before}" "${_rag_report}"
        else
            _refresh_stale=1
            if [[ "${REFRESH_CHECK_ONLY}" -eq 1 ]]; then
                warn "RAG_STATUS_REPORT.md is out of date with respect to metadata.yaml:"
                diff <(grep -v '^| \*\*Generated\*\*' "${_rag_before}") \
                     <(grep -v '^| \*\*Generated\*\*' "${_rag_report}") \
                    | head -40 >&2 || true
                cp "${_rag_before}" "${_rag_report}"
            else
                log "  ✓ RAG_STATUS_REPORT.md regenerated"
                (cd "${REPO_ROOT}" && git add -- RAG_STATUS_REPORT.md) || \
                    warn "git add RAG_STATUS_REPORT.md failed"
            fi
        fi
        rm -f "${_rag_before}"
    fi

    log ""
    if [[ "${REFRESH_CHECK_ONLY}" -eq 1 ]]; then
        if [[ "${_refresh_stale}" -eq 1 ]]; then
            warn "Out of date. Regenerate and commit with:"
            warn "    ./release.sh --refresh-metadata"
            exit 1
        fi
        log "✓ metadata.yaml and RAG_STATUS_REPORT.md are up to date."
        exit 0
    fi
    if [[ "${_refresh_stale}" -eq 1 ]]; then
        log "Staged for commit. Review and commit with:"
        log "    git diff --cached"
        log "    git commit -m 'chore(metadata): refresh metadata.yaml + RAG status report'"
    else
        log "Nothing to do — already up to date."
    fi
    exit 0
fi

# ----------------------------------------------------------------------------
# --complete: ship the release end-to-end (#TBD follow-up)
# ----------------------------------------------------------------------------
#
# Assumes --apply --commit has already run on this branch: the cohort
# is bumped, snapshots are committed and pushed on release/X.Y.Z, the
# released-cohort verification build passes, release notes + CHANGELOG
# + mkdocs nav are in place. --complete picks up from there and:
#
#   1. Refuses if we're not on a release/X.Y.Z branch.
#   2. Refuses if the X.Y.Z tag already exists on origin (avoids the
#      stale-tag trap we hit on 0.21.0).
#   3. git flow release finish X.Y.Z  — merges → main + creates the
#      annotated tag on main + back-merges to develop.
#   4. git push --follow-tags --atomic origin main develop — pushes
#      branches AND the new tag in one operation.
#   5. ./docs/build_docs.sh release X.Y.Z --publish — deploys versioned docs,
#      waits for GitHub Pages to publish, sets X.Y.Z as default
#      (all gated inside the docs script).
#   6. gh release create X.Y.Z — publishes the GitHub release from
#      docs/releases/X.Y.Z.md.
#
# Idempotency: each step checks current state before acting, so a
# re-run after a partial success picks up from the first incomplete
# step. The git-flow finish + tag-push step is the riskiest — if
# git-flow already finished locally, --complete detects the tag is
# present on HEAD's reachable history and skips to the push.

if [[ "${COMPLETE}" -eq 1 ]]; then
    # Determine RELEASE_VERSION. --complete is RESUMABLE — a partial
    # run (e.g. git flow finish succeeded locally but push failed) may
    # have moved HEAD off release/X.Y.Z onto develop. So check, in
    # order:
    #   1. HEAD is on release/X.Y.Z    → use it
    #   2. RELEASE_VERSION pinned via --release-version → use that
    #   3. exactly one local release/X.Y.Z branch exists → use it
    #      (typical resume case after git-flow finish moved HEAD)
    branch="$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD)"
    if [[ "${branch}" =~ ^release/([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
        RELEASE_VERSION="${BASH_REMATCH[1]}"
    elif [[ -n "${RELEASE_VERSION}" ]]; then
        : # honour pin
    else
        _release_branches=()
        while IFS= read -r _rb; do
            [[ -n "${_rb}" ]] && _release_branches+=("${_rb}")
        done < <(git -C "${REPO_ROOT}" for-each-ref \
            --format='%(refname:short)' refs/heads/release/)
        if [[ "${#_release_branches[@]}" -eq 1 ]] \
                && [[ "${_release_branches[0]}" =~ ^release/([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
            RELEASE_VERSION="${BASH_REMATCH[1]}"
            log "  ℹ️  HEAD is on '${branch}'; resuming --complete for ${RELEASE_VERSION} from local release/${RELEASE_VERSION} branch."
        else
            die "--complete must run on a release/X.Y.Z branch or with --release-version pin (current: ${branch}; found ${#_release_branches[@]} release branches locally)."
        fi
    fi
    log ""
    phase "Completing release ${RELEASE_VERSION} (--complete)"
    log ""

    # Pre-flight: tag-on-origin state.
    # If the tag is already on origin, that's the "tag pushed" mile-
    # stone — DON'T refuse. We can still pick up at docs deploy / gh
    # release if those didn't run. The stale-tag-from-aborted-cycle
    # case (the trap 0.21.0 originally hit) is now caught by the
    # local-state checks below: if the local tag isn't on the same
    # commit as origin's tag, we die with a clear pointer.
    _tag_remote="$(git -C "${REPO_ROOT}" ls-remote --tags origin "refs/tags/${RELEASE_VERSION}" 2>/dev/null | head -1)"
    _tag_remote_sha="${_tag_remote%%[[:space:]]*}"
    _tag_local_sha="$(git -C "${REPO_ROOT}" rev-parse --verify "refs/tags/${RELEASE_VERSION}" 2>/dev/null || true)"
    if [[ -n "${_tag_remote_sha}" ]] && [[ -n "${_tag_local_sha}" ]]; then
        _tag_local_commit="$(git -C "${REPO_ROOT}" rev-parse "refs/tags/${RELEASE_VERSION}^{commit}" 2>/dev/null)"
        if [[ "${_tag_remote_sha}" != "${_tag_local_sha}" ]] \
                && [[ "${_tag_remote_sha}" != "${_tag_local_commit}" ]]; then
            die "--complete: tag ${RELEASE_VERSION} exists on origin at ${_tag_remote_sha:0:10} but local tag points elsewhere. Reconcile manually."
        fi
        log "  ✓ tag ${RELEASE_VERSION} already on origin (matches local)."
    elif [[ -n "${_tag_remote_sha}" ]]; then
        log "  ✓ tag ${RELEASE_VERSION} already on origin (no local tag — that's fine for resume from later steps)."
    else
        log "  ✓ tag ${RELEASE_VERSION} not yet on origin."
    fi

    # 2. Make sure local main + develop are current. git flow release
    #    finish refuses to run if either branch has diverged from its
    #    remote ("Branches 'main' and 'origin/main' have diverged"),
    #    so fast-forward both — refuse with a clear error if either
    #    branch has local commits not on origin (in which case the
    #    operator needs to reconcile manually before we can ship).
    log "Fetching origin main + develop..."
    (cd "${REPO_ROOT}" && git fetch origin main develop) || \
        die "--complete: git fetch origin failed."
    _curr_branch="$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD)"
    for _ref in main develop; do
        # Skip the fast-forward if we're currently sitting on the
        # branch we want to advance — update-ref refuses while the
        # branch is checked out. We're on release/X.Y.Z anyway, so
        # this is defence in depth.
        if [[ "${_curr_branch}" = "${_ref}" ]]; then
            log "  ⚠️  HEAD is on ${_ref} — unusual for --complete; expecting release/${RELEASE_VERSION}."
            continue
        fi
        _local_sha="$(git -C "${REPO_ROOT}" rev-parse --verify "${_ref}" 2>/dev/null || true)"
        _remote_sha="$(git -C "${REPO_ROOT}" rev-parse --verify "origin/${_ref}" 2>/dev/null || true)"
        if [[ -z "${_local_sha}" ]]; then
            (cd "${REPO_ROOT}" && git branch --track "${_ref}" "origin/${_ref}") || \
                die "--complete: failed to create local ${_ref} tracking origin/${_ref}."
            log "  ✓ created local ${_ref} tracking origin/${_ref}."
            continue
        fi
        if [[ "${_local_sha}" = "${_remote_sha}" ]]; then
            log "  ✓ local ${_ref} already at origin/${_ref}."
            continue
        fi
        # Three relationships matter:
        #   - local is an ancestor of remote  → local is behind, fast-forward.
        #   - remote is an ancestor of local  → local is ahead. This is the
        #                                       normal post-git-flow-finish
        #                                       state where the back-merge
        #                                       sits on local main / develop
        #                                       waiting to be pushed.
        #                                       Leave it — the push step
        #                                       will handle it.
        #   - neither                         → real divergence, die.
        if git -C "${REPO_ROOT}" merge-base --is-ancestor "${_local_sha}" "${_remote_sha}" 2>/dev/null; then
            if (cd "${REPO_ROOT}" && git update-ref "refs/heads/${_ref}" "${_remote_sha}"); then
                log "  ✓ fast-forwarded local ${_ref} → origin/${_ref}."
            else
                die "--complete: failed to fast-forward local ${_ref} to origin/${_ref}."
            fi
        elif git -C "${REPO_ROOT}" merge-base --is-ancestor "${_remote_sha}" "${_local_sha}" 2>/dev/null; then
            _ahead_count="$(git -C "${REPO_ROOT}" rev-list --count "${_remote_sha}..${_local_sha}" 2>/dev/null || echo "?")"
            log "  ✓ local ${_ref} is ${_ahead_count} commit(s) ahead of origin/${_ref} (will push later)."
        else
            die "--complete: local ${_ref} has diverged from origin/${_ref} (each side has commits the other doesn't). Reconcile manually before re-running."
        fi
    done

    # 3. git flow release finish — only if the tag isn't already
    #    created locally from a prior partial run.
    if git -C "${REPO_ROOT}" rev-parse --verify "refs/tags/${RELEASE_VERSION}" >/dev/null 2>&1; then
        log "  ✓ tag ${RELEASE_VERSION} already exists locally — skipping git flow release finish."
    else
        # Labels record the release's decision; after the tag the baseline
        # moves on and the pins lapse, so this is the last point to write it.
        log "Recording the released change classes on the PRs..."
        "${SCRIPT_DIR}/release.sh" --sync-labels --write --release-version "${RELEASE_VERSION}" \
            || warn "--sync-labels failed; labels are hints, so the release continues. Re-run it from a checkout of ${RELEASE_VERSION}^ if wanted."
        log "Running git flow release finish ${RELEASE_VERSION}..."
        if ! (cd "${REPO_ROOT}" && \
                GIT_MERGE_AUTOEDIT=no \
                git flow release finish -m "Release ${RELEASE_VERSION}" "${RELEASE_VERSION}"); then
            die "--complete: git flow release finish ${RELEASE_VERSION} failed."
        fi
    fi
    log "  ✓ release ${RELEASE_VERSION} finished locally."

    # 4. Push branches + tag atomically. Idempotent: only push the
    #    refs that are actually behind origin. If everything's already
    #    pushed, skip with a ✓.
    phase "Pushing main + develop + ${RELEASE_VERSION} tag to origin"
    log ""
    (cd "${REPO_ROOT}" && git fetch origin main develop --tags) >/dev/null 2>&1 || true
    _to_push=()
    for _ref in main develop; do
        _local="$(git -C "${REPO_ROOT}" rev-parse --verify "${_ref}" 2>/dev/null || true)"
        _remote="$(git -C "${REPO_ROOT}" rev-parse --verify "origin/${_ref}" 2>/dev/null || true)"
        if [[ -n "${_local}" ]] && [[ "${_local}" != "${_remote}" ]]; then
            _to_push+=("${_ref}")
        else
            log "  ✓ origin/${_ref} already at ${_local:0:10}."
        fi
    done
    _tag_remote_sha="$(git -C "${REPO_ROOT}" ls-remote --tags origin "refs/tags/${RELEASE_VERSION}" 2>/dev/null | head -1 | awk '{print $1}')"
    _push_tag=0
    if [[ -z "${_tag_remote_sha}" ]]; then
        _push_tag=1
    else
        log "  ✓ tag ${RELEASE_VERSION} already on origin."
    fi
    if [[ "${#_to_push[@]}" -eq 0 ]] && [[ "${_push_tag}" -eq 0 ]]; then
        log "  ✓ nothing to push — main, develop, and ${RELEASE_VERSION} tag all up to date."
    else
        if [[ "${#_to_push[@]}" -gt 0 ]]; then
            log "Pushing branch(es): ${_to_push[*]}${_push_tag:+ + tag ${RELEASE_VERSION}}"
            if ! (cd "${REPO_ROOT}" && \
                    git push --follow-tags --atomic origin "${_to_push[@]}"); then
                die "--complete: atomic push of ${_to_push[*]} failed. Inspect remote state before retrying."
            fi
            log "  ✓ pushed ${_to_push[*]}."
        fi
        # If branches were already at origin but the tag isn't, push
        # the tag on its own (--follow-tags only pushes tags reachable
        # from the just-pushed branches, which is empty when we have
        # nothing to push).
        if [[ "${_push_tag}" -eq 1 ]] && [[ "${#_to_push[@]}" -eq 0 ]]; then
            if ! (cd "${REPO_ROOT}" && git push origin "refs/tags/${RELEASE_VERSION}"); then
                die "--complete: standalone tag push of ${RELEASE_VERSION} failed."
            fi
            log "  ✓ pushed tag ${RELEASE_VERSION}."
        fi
    fi

    # 4a. Delete the remote release/X.Y.Z branch if git-flow finish
    #     didn't get to delete it (typical when push failed after the
    #     local finish completed). Skip if it's already gone.
    if (cd "${REPO_ROOT}" && \
            git ls-remote --exit-code --heads origin "release/${RELEASE_VERSION}" >/dev/null 2>&1); then
        log "Deleting remote release/${RELEASE_VERSION} branch..."
        if ! (cd "${REPO_ROOT}" && \
                git push origin --delete "release/${RELEASE_VERSION}"); then
            warn "Failed to delete remote release/${RELEASE_VERSION}. Delete manually after sorting access:"
            warn "    git push origin --delete release/${RELEASE_VERSION}"
        else
            log "  ✓ deleted remote release/${RELEASE_VERSION}."
        fi
    else
        log "  ✓ remote release/${RELEASE_VERSION} already gone."
    fi

    # 5. Versioned docs deploy (deploy + wait for GH Pages + set-default,
    #    all gated inside build_docs.sh).
    phase "Releasing versioned docs (./docs/build_docs.sh release ${RELEASE_VERSION} --publish)"
    log ""
    _docs_ok=0
    if [[ ! -x "${REPO_ROOT}/docs/build_docs.sh" ]]; then
        warn "docs/build_docs.sh not found/executable — skipping versioned docs release."
        warn "  Run manually when ready: ./docs/build_docs.sh release ${RELEASE_VERSION} --publish"
    else
        if ! (cd "${REPO_ROOT}" && ./docs/build_docs.sh release "${RELEASE_VERSION}" --publish); then
            warn "./docs/build_docs.sh release ${RELEASE_VERSION} failed."
            warn "  Tag + branches are pushed; retry the docs release later:"
            warn "    ./docs/build_docs.sh release ${RELEASE_VERSION} --publish"
        else
            _docs_ok=1
            log "  ✓ versioned docs released and set as default."
        fi
    fi

    # 6. GitHub release from docs/releases/X.Y.Z.md.
    phase "Publishing GitHub release ${RELEASE_VERSION}"
    log ""
    _repo_slug="$(git -C "${REPO_ROOT}" config --get remote.origin.url \
                   | sed -E 's|.*github.com[:/](.*/.+).git$|\1|; s|.*github.com[:/](.*/.+)$|\1|')"
    publish_github_release "${RELEASE_VERSION}" "${_repo_slug}" "${REPO_ROOT}/docs/releases/${RELEASE_VERSION}.md"

    # The GitHub release above is independent of the docs, so it is created
    # either way; an undeployed site still fails the run.
    if [[ "${_docs_ok}" -ne 1 ]]; then
        log ""
        log "  Tag:      ${RELEASE_VERSION} (on main)"
        log "  Branches: main + develop updated"
        log "  Docs:     NOT deployed — retry with ./docs/build_docs.sh release ${RELEASE_VERSION} --publish"
        die "Release ${RELEASE_VERSION} is incomplete: its documentation is not published."
    fi

    log ""
    log "🎉 Release ${RELEASE_VERSION} complete."
    log ""
    log "  Tag:      ${RELEASE_VERSION} (on main)"
    log "  Branches: main + develop updated"
    log "  Docs:     deployed to GitHub Pages, ${RELEASE_VERSION} set as default"
    log "  Release:  https://github.com/${_repo_slug:-rdkcentral/rdk-halif-aidl}/releases/tag/${RELEASE_VERSION}"
    exit 0
fi


# Two modes consumed by the rest of the script:
#   DO_WRITES   1 -> regen/snapshot/metadata/manifests/docs writes (per-module)
#   DO_BRANCH   1 -> create release branch + commit (once per release; tag is made by git-flow release finish on main)
# Mapping:
#   bare ./release.sh              read-only plan/check view (DO_WRITES=0, DO_BRANCH=0)
#   ./release.sh <module>...       writes for staged modules (DO_WRITES=1, DO_BRANCH=0)
#   ./release.sh --apply           branch (+ commit/push with --commit) only
#                                  (DO_WRITES=0, DO_BRANCH=1). No tag — git
#                                  flow release finish makes that on main.
#                                  Writes are expected to be done already by
#                                  prior `./release.sh stage <module>` runs.
DO_WRITES=0
DO_BRANCH=0
if [[ "${STAGE_AND_WRITE}" -eq 1 ]]; then
    DO_WRITES=1
fi
if [[ "${APPLY}" -eq 1 ]]; then
    DO_BRANCH=1
fi

# Writing a release needs to be told its version: --release-version, or a
# release/X.Y.Z branch. Guessing the next minor from the last tag is how a
# 0.24.0 cut was written in place of 0.23.1 (#1077). Checked here, before
# any bootstrap, so a missing version fails at once.
if [[ ( "${DO_WRITES}" -eq 1 || "${DO_BRANCH}" -eq 1 ) && -z "${RELEASE_VERSION}" ]] \
        && ! [[ "$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD 2>/dev/null)" =~ ^release/[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    die "No release version given. Run on a release/X.Y.Z branch, or pass --release-version X.Y.Z."
fi

# Preflight: dead relative links in GitHub-facing repo-root markdown (#626).
# Fatal for any mutating run (staged writes, --apply, --commit) so a release
# never ships a broken front-page link; a non-fatal warning in read-only
# plan/check mode. Escape hatch: SKIP_LINK_CHECK=1.
if [[ "${SKIP_LINK_CHECK:-0}" -ne 1 ]]; then
    phase "Validating root-level markdown links..."
    if ! command -v python3 >/dev/null 2>&1; then
        warn "    ↷ skipped (python3 not found) — link check did not run"
    elif _link_errs="$(validate_doc_links)"; then
        log "    ✓ root-level markdown links OK"
    elif [[ "${DO_WRITES}" -eq 1 || "${DO_BRANCH}" -eq 1 || "${COMMIT}" -eq 1 ]]; then
        warn "Broken relative links in repo-root markdown:"
        printf '%s\n' "${_link_errs}" >&2
        die "Fix the dead links above (or re-run with SKIP_LINK_CHECK=1) before releasing."
    else
        warn "Broken relative links in repo-root markdown (non-fatal in read-only mode):"
        printf '%s\n' "${_link_errs}" >&2
    fi
fi

# Preflight: Binder SDK + AIDL toolchain (clean-clone bootstrap).
#
# build-tools/ is gitignored and untracked and out/ is a build artefact, so a
# CLEAN CLONE has neither the pinned AIDL toolchain nor the Binder SDK.
# Every mutating path needs both: snapshots regenerate bindings through
# build_modules.sh, and the change-class audit shells out to aidl_ops.py.
#
# Done HERE, before the detector, deliberately. Without it the first demand
# for the toolchain comes minutes later during snapshot creation — after
# commit-walking, GitHub label lookups and planning — and aborts the run
# mid-pipeline. Bootstrapping up front costs the same build but leaves the
# pipeline intact.
#
# Read-only runs (bare scan, --dry-run, --check-metadata) are NOT gated: they
# never invoke the toolchain, and forcing a multi-minute SDK build on someone
# just previewing the plan would be hostile.
#
# Skipped when the caller pinned a toolchain/SDK explicitly (Yocto and
# cross-compile set BINDER_SDK_DIR / BINDER_TOOLCHAIN_ROOT / BINDER_SOURCE_DIR)
# — there a missing artefact is a recipe error, not something to paper over by
# building a host SDK. Escape hatch: SKIP_SDK_BOOTSTRAP=1.
if [[ ( "${DO_WRITES}" -eq 1 || "${DO_BRANCH}" -eq 1 || "${AUDIT}" -eq 1 ) \
      && "${SKIP_SDK_BOOTSTRAP:-0}" -ne 1 \
      && -z "${BINDER_SDK_DIR:-}${BINDER_TOOLCHAIN_ROOT:-}${BINDER_SOURCE_DIR:-}" ]]; then
    phase "Validating Binder SDK + AIDL toolchain..."
    _tc="${REPO_ROOT}/build-tools/linux_binder_idl/host/aidl_ops.py"
    _sdk_marker="${REPO_ROOT}/out/target/.sdk_ready"
    if [[ -f "${_tc}" && -f "${_sdk_marker}" ]]; then
        log "    ✓ toolchain and Binder SDK present"
    else
        [[ -f "${_tc}" ]]         || log "    • AIDL toolchain missing (${_tc#"${REPO_ROOT}/"})"
        [[ -f "${_sdk_marker}" ]] || log "    • Binder SDK missing (${_sdk_marker#"${REPO_ROOT}/"})"
        [[ -x "${REPO_ROOT}/build_binder.sh" ]] \
            || die "build_binder.sh not found or not executable — cannot bootstrap the Binder SDK."
        log "    Bootstrapping via ./build_binder.sh (one-time; several minutes)..."
        log ""
        (cd "${REPO_ROOT}" && ./build_binder.sh) \
            || die "build_binder.sh failed — cannot continue the release."
        log ""
        [[ -f "${_sdk_marker}" ]] \
            || die "build_binder.sh completed but ${_sdk_marker#"${REPO_ROOT}/"} is still absent."
        log "    ✓ Binder SDK bootstrapped"
    fi
fi

# Standalone `--commit`: commit + tag whatever is staged in the index.
# Useful after `./release.sh --apply` left the release branch with staged
# release artefacts and the operator has reviewed `git diff --cached`.
# Bypasses the detector entirely — just runs the git commands.
if [[ "${COMMIT}" -eq 1 && "${APPLY}" -ne 1 ]]; then
    # The version comes from --release-version or the release/X.Y.Z branch,
    # as for stage; never a guess from the last tag (#1077).
    if [[ -z "${RELEASE_VERSION}" ]]; then
        _commit_branch="$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD)"
        [[ "${_commit_branch}" =~ ^release/([0-9]+\.[0-9]+\.[0-9]+)$ ]] \
            || die "--commit needs --release-version X.Y.Z, or to run on a release/X.Y.Z branch."
        RELEASE_VERSION="${BASH_REMATCH[1]}"
    fi
    branch="$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD)"
    if [[ ! "${branch}" =~ ^release/ ]]; then
        warn "Current branch is '${branch}', not a release branch."
        warn "  --commit is normally run on a release/X.Y.Z branch created by --apply."
    fi

    # Idempotency: --apply already did all the regen / snapshot / writes.
    # --commit's job is just commit + push + mike deploy. If there's
    # nothing staged AND HEAD already has a release commit AND the branch
    # is already pushed, skip straight to mike deploy (idempotent re-run).
    if (cd "${REPO_ROOT}" && git diff --cached --quiet); then
        if (cd "${REPO_ROOT}" && git log -1 --pretty=%B 2>/dev/null) | \
                grep -qE "^chore\(release\): cut ${RELEASE_VERSION//./\\.}\b"; then
            log "Release commit for ${RELEASE_VERSION} already on HEAD — skipping commit."
            if ! (cd "${REPO_ROOT}" && \
                    git rev-parse --verify --quiet "origin/${branch}" >/dev/null) || \
               [[ "$(cd "${REPO_ROOT}" && git rev-parse HEAD)" != \
                  "$(cd "${REPO_ROOT}" && git rev-parse "origin/${branch}" 2>/dev/null)" ]]; then
                phase "Pushing release branch to origin"
                log ""
                if ! (cd "${REPO_ROOT}" && git push origin "${branch}"); then
                    die "git push origin ${branch} failed."
                fi
                log "✓ Pushed ${branch} to origin."
            else
                log "Branch ${branch} already up-to-date on origin — skipping push."
            fi
        else
            die "--commit: nothing staged in the index and HEAD has no ${RELEASE_VERSION} release commit. Use ./release.sh --apply first."
        fi
    else
        log "Committing staged release artefacts on ${branch}..."
        (cd "${REPO_ROOT}" && \
            git commit -m "chore(release): cut ${RELEASE_VERSION} — frozen snapshots + mkdocs nav") || \
            die "git commit failed."
        log ""
        log "✓ Committed ${RELEASE_VERSION} release artefacts on ${branch}."

        # Push the release branch — no tag. The tag is made by
        # `git flow release finish` on main when the release branch
        # merges in, not on the release branch itself.
        phase "Pushing release branch to origin"
        log ""
        if ! (cd "${REPO_ROOT}" && git push origin "${branch}"); then
            die "git push origin ${branch} failed."
        fi
        log "✓ Pushed ${branch} to origin."
    fi
    log ""

    # Versioned docs deploy. deploy_versioned_docs runs mike deploy and
    # then (only on success) mike set-default — sequential, blocking,
    # so set-default sees the just-deployed version. mike treats the
    # version as a string; no git tag required. A failed deploy exits
    # non-zero: the release branch is pushed, but the release is not done
    # until its documentation is published.
    if ! deploy_versioned_docs "${RELEASE_VERSION}"; then
        log ""
        log "Release branch ${branch} is committed and pushed; its documentation is NOT deployed."
        log "Retry the deploy with the commands above, then: git flow release finish ${RELEASE_VERSION}"
        die "Documentation deploy for ${RELEASE_VERSION} failed."
    fi
    log ""
    log "Next step (git-flow):"
    log "    git flow release finish ${RELEASE_VERSION}"
    log "  (merges ${branch} → main, tags ${RELEASE_VERSION} on main, merges back to develop)"
    exit 0
fi

phase "Resolving base reference..."
if [[ -z "${SINCE_REF}" ]]; then
    if ! SINCE_REF="$(git describe --tags --abbrev=0 2>/dev/null)"; then
        SINCE_REF="$(git rev-list --max-parents=0 HEAD | tail -n 1)"
        warn "No tags found; using first commit as base: ${SINCE_REF}"
    fi
fi
phase "    Base: ${SINCE_REF}"

git rev-parse --verify "${SINCE_REF}^{commit}" >/dev/null 2>&1 || die "Invalid --since ref: ${SINCE_REF}"

phase "Walking first-parent commits in ${SINCE_REF}..HEAD..."
mapfile -t FP_COMMITS < <(git rev-list --first-parent --reverse "${SINCE_REF}..HEAD")
if [[ ${#FP_COMMITS[@]} -eq 0 ]]; then
    phase "    0 commits — nothing to release"
    log "No first-parent commits found in ${SINCE_REF}..HEAD. Nothing to release."
    exit 0
fi
phase "    ${#FP_COMMITS[@]} commit(s) to analyse"

phase "Scanning component metadata files..."
mapfile -t COMPONENTS < <(
    find . -name "metadata.yaml" -not -path "./docs/*" -not -path "./scripts/*" -printf '%h\n' \
        | sed 's|^\./||' \
        | awk '{print length($0) " " $0}' \
        | sort -rn \
        | cut -d' ' -f2-
)

[[ ${#COMPONENTS[@]} -gt 0 ]] || die "No component metadata files found"
phase "    ${#COMPONENTS[@]} component(s) found"

component_from_path() {
    local path="$1"
    local comp
    for comp in "${COMPONENTS[@]}"; do
        if [[ "$path" == "$comp" || "$path" == "$comp/"* ]]; then
            printf '%s\n' "$comp"
            return 0
        fi
    done
    return 1
}

is_doc_like_path() {
    local path="$1"
    case "$path" in
        docs/*|*/docs/*|*.md|*.rst|*.txt|*/README|*/README.*|*/CHANGELOG|*/CHANGELOG.*|*/metadata.yaml|*/hfp-*.yaml|mkdocs.yml|*/mkdocs.yml)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

GH_REPO=""
if [[ "${NO_GH}" -eq 0 ]]; then
    REMOTE_URL="$(git config --get remote.origin.url || true)"
    if [[ "${REMOTE_URL}" =~ github.com[:/]([^/]+)/([^/.]+)(\.git)?$ ]]; then
        GH_REPO="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}"
    fi
fi

ENABLE_GH_LABELS=0
if [[ "${NO_GH}" -eq 0 ]] && command -v gh >/dev/null 2>&1 && [[ -n "${GH_REPO}" ]]; then
    if gh auth status -h github.com >/dev/null 2>&1; then
        ENABLE_GH_LABELS=1
    else
        warn "gh is installed but not authenticated; falling back to heuristics"
    fi
elif [[ "${NO_GH}" -eq 0 ]]; then
    warn "GitHub labels unavailable (missing gh or non-GitHub origin); using heuristics"
fi

if [[ "${ENABLE_GH_LABELS}" -eq 1 ]]; then
    phase "GitHub PR-label lookup: enabled (${GH_REPO})"
else
    phase "GitHub PR-label lookup: disabled (using local heuristics)"
fi

declare -A PR_LABEL_CACHE=()
declare -A PR_TYPE_CACHE=()
declare -A PR_REFS_CACHE=()
declare -A PR_EFFECT_CACHE=()   # PR -> Interface Effect (project field), PR first then its issue
declare -A COMMIT_PR_CACHE=()
declare -A COMP_TOUCHED=()
declare -A COMP_BREAKING=()
declare -A COMP_NON_DOC=()
declare -A COMP_DOC=()
declare -A COMP_REASONS=()
declare -A COMP_FILES=()
declare -A COMP_LABEL_PRS=()   # "comp:level" -> " PR PR ..." that set it

# Persistent gh-API cache. Commit→PR pairs and PR titles never change, so
# they are kept. Labels, issue types and the Interface Effect can change
# at any time: an online run re-reads them once per run, and the cached
# copy serves only offline (--no-gh) runs.
#
# File: out/.gh-cache  (gitignored — out/ already is)
# Format, tab-delimited:
#   m<TAB>SHA<TAB>PR_NUMBER          (resolved through GitHub, merged PRs only)
#   l<TAB>PR_NUMBER<TAB>LABEL1|LABEL2|LABEL3
#   n<TAB>PR_NUMBER<TAB>ISSUE1,ISSUE2<US>TITLE   (US = \x1f; non-empty only)
#   e<TAB>PR_NUMBER<TAB>INTERFACE_EFFECT         (non-empty only)
# Labels are joined with `|` (which can't appear in label names).
GH_CACHE_FILE="${REPO_ROOT}/out/.gh-cache"

gh_cache_load() {
    [[ -f "${GH_CACHE_FILE}" ]] || return 0
    local kind key value
    while IFS=$'\t' read -r kind key value; do
        case "${kind}" in
            # `c` entries came from the subject-first lookup and may name
            # an issue (#920); `p` entries may name an open PR whose branch
            # merely contains the commit. Both are ignored so it is re-asked.
            m)  COMMIT_PR_CACHE[$key]="${value}" ;;
            # Labels, issue types and the Interface Effect can be edited at
            # any time, so an online run asks again; the cached value is the
            # offline (--no-gh) fallback only. A relabel was invisible before.
            l)  [[ "${ENABLE_GH_LABELS}" -eq 1 ]] && continue
                # Restore newlines from |-encoded labels
                PR_LABEL_CACHE[$key]="${value//|/$'\n'}"
                ;;
            t)  [[ "${ENABLE_GH_LABELS}" -eq 1 ]] || PR_TYPE_CACHE[$key]="${value}" ;;
            # `r` entries used a tab separator that the reader mangled;
            # they are ignored so the PR is re-asked.
            n)  [[ "${value}" =~ ^[0-9,]*$'\x1f'. ]] && PR_REFS_CACHE[$key]="${value}" ;;
            e)  [[ "${ENABLE_GH_LABELS}" -eq 1 ]] || PR_EFFECT_CACHE[$key]="${value}" ;;
        esac
    done < "${GH_CACHE_FILE}"
    # Online, drop the soft entries from the file too, so it holds one
    # current copy of each instead of growing by a copy per run.
    if [[ "${ENABLE_GH_LABELS}" -eq 1 ]]; then
        grep -vE $'^(l|t|e)\t' "${GH_CACHE_FILE}" > "${GH_CACHE_FILE}.tmp" || true
        mv "${GH_CACHE_FILE}.tmp" "${GH_CACHE_FILE}"
    fi
    return 0
}

gh_cache_append() {
    local kind="$1" key="$2" value="$3"
    mkdir -p "$(dirname "${GH_CACHE_FILE}")"
    printf '%s\t%s\t%s\n' "${kind}" "${key}" "${value}" >> "${GH_CACHE_FILE}"
}

gh_cache_load

get_pr_for_commit() {
    local sha="$1"
    local subject="$2"

    if [[ -n "${COMMIT_PR_CACHE[$sha]+x}" ]]; then
        printf '%s\n' "${COMMIT_PR_CACHE[$sha]}"
        return 0
    fi

    # GitHub's commit -> PR association is authoritative. A trailing "(#N)"
    # in the subject is only a fallback (local or cherry-picked commits):
    # squash merges often carry the ISSUE number there, not the PR (#920).
    # Only a resolved mapping is persisted: a subject guess or an empty
    # result (offline, --no-gh, API failure) is returned uncached so a
    # later online run asks GitHub again.
    local pr=""
    if [[ "${subject}" =~ ^Merge\ pull\ request\ \#([0-9]+) ]]; then
        pr="${BASH_REMATCH[1]}"
    elif [[ "${ENABLE_GH_LABELS}" -eq 1 ]]; then
        # The list names every PR whose branch contains the commit, open
        # ones included: a release branch merged into a feature branch makes
        # that PR claim every release commit. Only the earliest merged PR
        # brought the commit in.
        pr="$(gh api "repos/${GH_REPO}/commits/${sha}/pulls" \
            --jq '[.[] | select(.merged_at != null)] | sort_by(.merged_at) | .[0].number // empty' \
            2>/dev/null || true)"
        if ! [[ "${pr}" =~ ^[0-9]+$ ]]; then
            pr=""
        fi
    fi
    if [[ -n "${pr}" ]]; then
        COMMIT_PR_CACHE[$sha]="${pr}"
        gh_cache_append "m" "${sha}" "${pr}"
    elif [[ "${subject}" =~ \(#([0-9]+)\)$ ]]; then
        pr="${BASH_REMATCH[1]}"
    fi
    printf '%s\n' "${pr}"
}

get_pr_labels() {
    local pr="$1"
    if [[ -n "${PR_LABEL_CACHE[$pr]+x}" ]]; then
        printf '%s\n' "${PR_LABEL_CACHE[$pr]}"
        return 0
    fi

    local labels=""
    if [[ "${ENABLE_GH_LABELS}" -eq 1 ]]; then
        labels="$(gh api "repos/${GH_REPO}/pulls/${pr}" --jq '.labels[].name' 2>/dev/null || true)"
    fi

    PR_LABEL_CACHE[$pr]="${labels}"
    # Encode newlines as | for disk storage.
    gh_cache_append "l" "${pr}" "${labels//$'\n'/|}"
    printf '%s\n' "${labels}"
}

# GitHub-native issue type of the PR's linked (closing) issue. A PR with
# no change-class label whose linked issue is type "Bug" implies the
# bugfix bump (#712) — the type field carries the signal; no label needed.
# Returns "Bug" when any linked issue is a Bug, else the first linked
# issue's type, else "".
get_pr_issue_type() {
    local pr="$1"
    if [[ -n "${PR_TYPE_CACHE[$pr]+x}" ]]; then
        printf '%s\n' "${PR_TYPE_CACHE[$pr]}"
        return 0
    fi
    local t=""
    if [[ "${ENABLE_GH_LABELS}" -eq 1 ]]; then
        t="$(gh api graphql \
            -f query='query($o:String!,$r:String!,$n:Int!){repository(owner:$o,name:$r){pullRequest(number:$n){closingIssuesReferences(first:5){nodes{issueType{name}}}}}}' \
            -f o="${GH_REPO%%/*}" -f r="${GH_REPO##*/}" -F n="${pr}" \
            --jq '[.data.repository.pullRequest.closingIssuesReferences.nodes[].issueType.name // empty] | if any(. == "Bug") then "Bug" else (first // "") end' \
            2>/dev/null || true)"
    fi
    PR_TYPE_CACHE[$pr]="${t}"
    gh_cache_append "t" "${pr}" "${t}"
    printf '%s\n' "${t}"
}

# Title and closing-issue numbers of a PR, cached as "ISSUES<US>TITLE"
# (ISSUES comma-separated, US = \x1f — not a tab, which the cache reader
# collapses when ISSUES is empty). Only feeds the derivation text, so a
# reviewer can look up what each label came from (#923).
#
# Called directly, never in $(...), so the in-memory cache survives for
# every component the PR touched. An empty result (offline, --no-gh, API
# failure) is reused for this run but not persisted, so a later online
# run retries; a real response always carries the title.
load_pr_refs() {
    local pr="$1" refs=""
    [[ -n "${pr}" && -z "${PR_REFS_CACHE[$pr]+x}" ]] || return 0
    if [[ "${ENABLE_GH_LABELS}" -eq 1 ]]; then
        # A failed query (e.g. #N is an issue, not a PR) prints its error
        # body on stdout; keep only a well-formed "ISSUES<US>TITLE".
        refs="$(gh api graphql \
            -f query='query($o:String!,$r:String!,$n:Int!){repository(owner:$o,name:$r){pullRequest(number:$n){title closingIssuesReferences(first:10){nodes{number}}}}}' \
            -f o="${GH_REPO%%/*}" -f r="${GH_REPO##*/}" -F n="${pr}" \
            --jq '.data.repository.pullRequest | select(.title) | ([.closingIssuesReferences.nodes[].number | tostring] | join(",")) + "\u001f" + .title' \
            2>/dev/null)" || refs=""
        [[ "${refs}" =~ ^[0-9,]*$'\x1f'. ]] || refs=""
    fi
    PR_REFS_CACHE[$pr]="${refs}"
    [[ -n "${refs}" ]] && gh_cache_append "n" "${pr}" "${refs}"
    return 0
}

# " — "TITLE"; issues #A, #B; files: F1, F2 +N more" for a derivation line.
# Issues are the PR's closing issues plus any other #N the subject cites
# (e.g. "gh #836", or "(#846)" when the subject names the issue).
# The Interface Effect project field for a PR (#875): the PR's own value, or
# its closing issue's when the PR has none. A hint, like the labels; the
# compiler check decides. Empty when unset, offline or without project scope.
# Fills PR_EFFECT_CACHE in the calling shell; never call it inside $(...).
load_pr_effect() {
    local pr="$1" effect=""
    [[ -n "${pr}" ]] || return 0
    if [[ -z "${PR_EFFECT_CACHE[$pr]+x}" ]]; then
        if [[ "${ENABLE_GH_LABELS}" -eq 1 ]]; then
            effect="$(gh api graphql \
                -f query='query($o:String!,$r:String!,$n:Int!){repository(owner:$o,name:$r){pullRequest(number:$n){projectItems(first:5){nodes{fieldValues(first:40){nodes{... on ProjectV2ItemFieldSingleSelectValue{name field{... on ProjectV2SingleSelectField{name}}}}}}} closingIssuesReferences(first:5){nodes{projectItems(first:5){nodes{fieldValues(first:40){nodes{... on ProjectV2ItemFieldSingleSelectValue{name field{... on ProjectV2SingleSelectField{name}}}}}}}}}}}}' \
                -f o="${GH_REPO%%/*}" -f r="${GH_REPO##*/}" -F n="${pr}" \
                --jq 'def eff: [.projectItems.nodes[].fieldValues.nodes[] | select(.field.name? and ((.field.name | ascii_downcase) == "interface effect")) | .name][0] // empty;
                      .data.repository.pullRequest | (eff // ([.closingIssuesReferences.nodes[] | eff][0]) // empty)' \
                2>/dev/null)" || effect=""
            [[ "${effect}" =~ ^[A-Za-z][A-Za-z\ -]*$ ]] || effect=""
        fi
        PR_EFFECT_CACHE[$pr]="${effect}"
        [[ -n "${effect}" ]] && gh_cache_append "e" "${pr}" "${effect}"
    fi
    return 0
}

pr_ref_suffix() {
    local pr="$1" subject="$2" files="$3"
    local refs="" title="" issues="" n out=""
    [[ -n "${pr}" ]] && refs="${PR_REFS_CACHE[$pr]:-}"
    if [[ -n "${refs}" ]]; then
        issues="${refs%%$'\x1f'*}"
        title="${refs#*$'\x1f'}"
    fi
    while read -r n; do
        [[ -n "${n}" && "${n}" != "${pr}" && ",${issues}," != *",${n},"* ]] \
            && issues="${issues:+${issues},}${n}"
    done < <(grep -oE '#[0-9]+' <<<"${subject}" | tr -d '#')
    [[ -n "${title}" ]] && out=" — \"${title}\""
    if [[ -n "${issues}" ]]; then
        local -a nums
        local linked=""
        IFS=, read -ra nums <<<"${issues}"
        for n in "${nums[@]}"; do
            linked="${linked:+${linked}, }$(_link "https://github.com/${GH_REPO:-rdkcentral/rdk-halif-aidl}/issues/${n}" "#${n}")"
        done
        out="${out}; issues ${linked}"
    fi
    if [[ -n "${files}" ]]; then
        local -a f
        mapfile -t f < <(printf '%s' "${files}" | grep .)
        local shown="${f[*]:0:6}"
        out="${out}; files: ${shown// /, }"
        (( ${#f[@]} > 6 )) && out="${out} +$(( ${#f[@]} - 6 )) more"
    fi
    printf '%s' "${out}"
}

phase "Analysing ${#FP_COMMITS[@]} commit(s) for component impact..."
_commit_idx=0
_commit_total=${#FP_COMMITS[@]}
for sha in "${FP_COMMITS[@]}"; do
    _commit_idx=$((_commit_idx + 1))
    subject="$(git show -s --format=%s "${sha}")"
    # one-line per-commit progress: counter, short sha, truncated subject.
    # Keeps the user oriented during the GH api stretch.
    _subj_short="${subject:0:72}"
    [[ "${#subject}" -gt 72 ]] && _subj_short="${_subj_short}..."
    phase "    [${_commit_idx}/${_commit_total}] ${sha:0:8} ${_subj_short}"
    parent="$(git rev-parse "${sha}^1" 2>/dev/null || true)"
    [[ -n "${parent}" ]] || continue

    # Skip merge commits (#715): in the squash-merge workflow every
    # reviewable change is a non-merge commit; merges on develop are
    # release back-merges (e.g. "Merge tag '0.21.0' into develop") whose
    # thousand-file diffs would classify every component default-minor.
    if git rev-parse -q --verify "${sha}^2" >/dev/null 2>&1; then
        continue
    fi

    mapfile -t changed_files < <(git diff --name-only "${parent}" "${sha}")
    [[ ${#changed_files[@]} -gt 0 ]] || continue

    pr_number="$(get_pr_for_commit "${sha}" "${subject}")"
    labels=""
    if [[ -n "${pr_number}" ]]; then
        labels="$(get_pr_labels "${pr_number}")"
    fi

    # Change-class labels (#712): the label names mean what the version
    # fields mean — Major Change = breaking (major bump), Minor Change =
    # additive (minor bump), documentation = bugfix bump. New Interface adds
    # a component, which releases at 0.1.0.0 on its own; for any existing
    # component the PR also touches it reads as Minor (#973). The retired
    # "Breaking Change" label (and its legacy lowercase form) is accepted
    # as a deprecated alias of Major Change while in-flight PRs migrate.
    has_major_label=0
    has_minor_label=0
    has_bugfix_label=0
    while IFS= read -r lbl; do
        [[ -n "${lbl}" ]] || continue
        case "${lbl}" in
            "Major Change"|"Breaking Change"|"breaking-change") has_major_label=1 ;;
            "Minor Change"|"New Interface")                     has_minor_label=1 ;;
            "documentation")                                    has_bugfix_label=1 ;;
        esac
    done <<< "${labels}"

    declare -A COMMIT_COMP_TOUCHED=()
    declare -A COMMIT_COMP_DOCS_ONLY=()
    declare -A COMMIT_COMP_FILES=()

    for file in "${changed_files[@]}"; do
        comp="$(component_from_path "${file}" || true)"
        [[ -n "${comp}" ]] || continue

        COMP_TOUCHED[$comp]=1
        COMMIT_COMP_TOUCHED[$comp]=1
        COMP_FILES[$comp]="${COMP_FILES[$comp]:-}${file}"$'\n'
        # Component-relative, so current/ and a released snapshot's copy of
        # the same file stay distinguishable in the derivation.
        COMMIT_COMP_FILES[$comp]="${COMMIT_COMP_FILES[$comp]:-}${file#"${comp}"/}"$'\n'

        if [[ -z "${COMMIT_COMP_DOCS_ONLY[$comp]+x}" ]]; then
            COMMIT_COMP_DOCS_ONLY[$comp]=1
        fi
        if ! is_doc_like_path "${file}"; then
            COMMIT_COMP_DOCS_ONLY[$comp]=0
        fi
    done

    load_pr_refs "${pr_number}"
    for comp in "${!COMMIT_COMP_TOUCHED[@]}"; do
        # Colour on a TTY only (the _C_* are empty otherwise): PR bold, the
        # label by severity, the references dim.
        reason_prefix="${_C_BOLD}commit ${sha:0:8}${_C_RESET}"
        [[ -n "${pr_number}" ]] && reason_prefix="${_C_BOLD}PR $(_link "https://github.com/${GH_REPO:-rdkcentral/rdk-halif-aidl}/pull/${pr_number}" "#${pr_number}")${_C_RESET} (${sha:0:8})"
        reason_refs="${_C_DIM}$(pr_ref_suffix "${pr_number}" "${subject}" "${COMMIT_COMP_FILES[$comp]:-}")${_C_RESET}"

        # Order matters: highest severity wins if multiple change-class
        # labels are (accidentally) present on a single PR. Major >
        # Minor > documentation (a Minor+doc combo resolves to Minor).
        if [[ "${has_major_label}" -eq 1 ]]; then
            COMP_BREAKING[$comp]=1
            COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}${reason_prefix}: ${_C_RED}Major Change label (breaking)${_C_RESET}${reason_refs}"$'\n'
            [[ -n "${pr_number}" ]] && COMP_LABEL_PRS["${comp}:generation"]+=" ${pr_number}"
        elif [[ "${has_minor_label}" -eq 1 ]]; then
            COMP_NON_DOC[$comp]=1
            COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}${reason_prefix}: ${_C_YELLOW}Minor Change label (additive)${_C_RESET}${reason_refs}"$'\n'
            [[ -n "${pr_number}" ]] && COMP_LABEL_PRS["${comp}:minor"]+=" ${pr_number}"
        elif [[ "${has_bugfix_label}" -eq 1 ]]; then
            COMP_DOC[$comp]=1
            COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}${reason_prefix}: ${_C_GREEN}documentation label (bugfix)${_C_RESET}${reason_refs}"$'\n'
            [[ -n "${pr_number}" ]] && COMP_LABEL_PRS["${comp}:patch"]+=" ${pr_number}"
        elif [[ -n "${pr_number}" ]] && [[ "$(get_pr_issue_type "${pr_number}")" == "Bug" ]]; then
            COMP_DOC[$comp]=1
            COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}${reason_prefix}: ${_C_GREEN}linked issue type Bug (bugfix)${_C_RESET}${reason_refs}"$'\n'
        elif [[ "${COMMIT_COMP_DOCS_ONLY[$comp]}" -eq 1 ]]; then
            COMP_DOC[$comp]=1
            COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}${reason_prefix}: ${_C_GREEN}docs-only heuristic${_C_RESET}${reason_refs}"$'\n'
        else
            COMP_NON_DOC[$comp]=1
            COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}${reason_prefix}: ${_C_YELLOW}default minor (no relevant label)${_C_RESET}${reason_refs}"$'\n'
            [[ -n "${pr_number}" ]] && COMP_LABEL_PRS["${comp}:default"]+=" ${pr_number}"
        fi
    done
done

if [[ ${#COMP_TOUCHED[@]} -eq 0 && "${AUDIT}" -ne 1 ]]; then
    log "No component-level changes found in ${SINCE_REF}..HEAD."
    exit 0
fi

# ----------------------------------------------------------------------------
# Release plan gate
# ----------------------------------------------------------------------------
#
# The release runs over components STAGED in the worktree — not over
# every component the detector found changes in. This is deliberate: the
# operator decides per-component whether a change is release-worthy this
# cycle. Use `./release.sh stage <module>` to stage a component, and
# `./release.sh plan` to view what's queued.

plan_load
# Merge anything `stage <module>` or positional `./release.sh <module>`
# pushed onto STAGE_AND_WRITE_MODULES into PLAN_COMPONENTS so the per-
# component loop processes them. Without this, those modules would
# never reach the write loop — the loop iterates PLAN_COMPONENTS.
for _m in "${STAGE_AND_WRITE_MODULES[@]:-}"; do
    [[ -n "${_m}" ]] || continue
    PLAN_COMPONENTS[$_m]=""
done
# Snapshot the ACTUAL plan-file contents now, BEFORE check mode or the
# read-only fallback synthesise PLAN_COMPONENTS with every touched
# module. The "Planned" table column queries ACTUAL_PLAN — a module
# shows `yes` only if it was really staged via `./release.sh <m>`.
declare -A ACTUAL_PLAN=()
for _c in "${!PLAN_COMPONENTS[@]}"; do
    ACTUAL_PLAN[$_c]="${PLAN_COMPONENTS[$_c]}"
done

# Pure read-only view (no writes, no branch, no check subcommand): show
# the global picture — every touched module with the Planned column
# flagging what's staged. The operator uses this to decide what to add
# next via `./release.sh <module>`.
if [[ "${DO_WRITES}" -eq 0 && "${DO_BRANCH}" -eq 0 && "${CHECK_MODE}" -eq 0 ]]; then
    PLAN_COMPONENTS=()
    for comp in "${!COMP_TOUCHED[@]}"; do
        PLAN_COMPONENTS[$comp]=""
    done
fi

# `check` mode bypasses the plan: surfaces all touched components (or just
# one if a module name was passed) so the operator can preview what would
# happen before deciding what to stage.
if [[ "${CHECK_MODE}" -eq 1 ]]; then
    phase "Check mode — bypassing release_plan gate"
    if [[ -n "${CHECK_MODULE}" ]]; then
        [[ -f "${REPO_ROOT}/${CHECK_MODULE}/metadata.yaml" ]] \
            || die "check: ${CHECK_MODULE}/metadata.yaml not found — no such component."
        for comp in "${!COMP_TOUCHED[@]}"; do
            if [[ "${comp}" != "${CHECK_MODULE}" ]]; then
                unset 'COMP_TOUCHED[$comp]' \
                      'COMP_BREAKING[$comp]' 'COMP_NON_DOC[$comp]' 'COMP_DOC[$comp]'
            fi
        done
        # If the requested module had no detected change, inject it so
        # the table still renders with a "no changes" note.
        if [[ -z "${COMP_TOUCHED[$CHECK_MODULE]:-}" ]]; then
            COMP_TOUCHED[$CHECK_MODULE]=1
            COMP_REASONS[$CHECK_MODULE]="check: no commits affecting ${CHECK_MODULE}/current/ in ${SINCE_REF}..HEAD"$'\n'
        fi
    fi
    # Synthesize PLAN_COMPONENTS so the rest of the pipeline runs without
    # actually requiring an explicit plan.
    PLAN_COMPONENTS=()
    for comp in "${!COMP_TOUCHED[@]}"; do
        PLAN_COMPONENTS[$comp]=""
    done
elif [[ ${#PLAN_COMPONENTS[@]} -eq 0 && "${STAGE_AND_WRITE}" -ne 1 && "${ACCEPT_ALL}" -ne 1 ]]; then
    # Nothing staged on the filesystem, no stage/positional request, no
    # accept-all. If --apply was asked for, error — there's literally
    # nothing to release. Otherwise show the read-only table view of
    # detected changes so the operator can decide what to stage.
    if [[ "${DO_BRANCH}" -eq 1 ]]; then
        log ""
        log "❌ --apply requested but nothing is staged."
        log ""
        log "  Stage modules first:"
        log "    ./release.sh stage <module>     (or: ./release.sh <module>)"
        log "    ./release.sh stage all          (stage every qualifying module)"
        log "  Then apply:"
        log "    ./release.sh --apply --release-version ${RELEASE_VERSION:-<X.Y.Z>}"
        exit 1
    fi
    # Fall through to read-only table view (no writes happen).
    PLAN_COMPONENTS=()
    for comp in "${!COMP_TOUCHED[@]}"; do
        PLAN_COMPONENTS[$comp]=""
    done
fi

# Inject planned components even if the detector didn't see direct
# changes (operator may have other reasons — re-cut, version pin, etc.).
# Then either drop the rest (when this is a targeted single-module write)
# or keep them all (read-only display + `stage all`).
PLAN_EXTRA=()
PLAN_DROPPED=()
for comp in "${!PLAN_COMPONENTS[@]}"; do
    if [[ -z "${COMP_TOUCHED[$comp]:-}" ]]; then
        COMP_TOUCHED[$comp]=1
        COMP_NON_DOC[$comp]=1
        COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}plan: manually staged via ./release.sh stage ${comp}"$'\n'
        PLAN_EXTRA+=("${comp}")
    fi
done

# Drop touched-but-not-planned ONLY when this is a targeted write
# (single-module stage). For read-only views and for `stage all`, the
# table should show every touched module so the operator sees the full
# picture — the per-component loop's ACCEPT_ALL branch then decides
# which ones to actually write.
_should_filter=0
if [[ "${DO_WRITES}" -eq 1 && "${ACCEPT_ALL}" -ne 1 && "${STAGE_AND_WRITE}" -eq 1 ]]; then
    # Targeted single-module-stage call (`stage <m>` / positional <m>),
    # not `stage all`. Filter to only what's planned.
    _should_filter=1
fi
if [[ "${_should_filter}" -eq 1 ]]; then
    phase "Targeted stage — filtering to ${#PLAN_COMPONENTS[@]} planned component(s)..."
    declare -A KEEP=()
    for comp in "${!PLAN_COMPONENTS[@]}"; do
        KEEP[$comp]=1
    done
    for comp in "${!COMP_TOUCHED[@]}"; do
        if [[ -z "${KEEP[$comp]:-}" ]]; then
            unset 'COMP_TOUCHED[$comp]' \
                  'COMP_BREAKING[$comp]' 'COMP_NON_DOC[$comp]' 'COMP_DOC[$comp]'
            PLAN_DROPPED+=("${comp}")
        fi
    done
fi

if [[ ${#PLAN_DROPPED[@]} -gt 0 ]] || [[ ${#PLAN_EXTRA[@]} -gt 0 ]]; then
    log ""
    log "ℹ️  Release plan vs detected changes:"
    if [[ ${#PLAN_DROPPED[@]} -gt 0 ]]; then
        log "    Detected changes but NOT in plan (excluded from this release):"
        for c in $(printf '%s\n' "${PLAN_DROPPED[@]}" | sort); do
            log "      - ${c}"
        done
    fi
    if [[ ${#PLAN_EXTRA[@]} -gt 0 ]]; then
        log "    In plan but no detected changes (manually staged — will release anyway):"
        for c in $(printf '%s\n' "${PLAN_EXTRA[@]}" | sort); do
            log "      - ${c}"
        done
    fi
fi

# ----------------------------------------------------------------------------
# AIDL-surface helpers (defined here so the propagation gate below can use
# them; also used by the per-component write loop and the --audit mode).
# ----------------------------------------------------------------------------

# Highest released <comp>/<version>/ present at the last tag (the released
# baseline). Empty when the component has never been released.
discover_current_version() {
    local comp="$1"
    local baseline
    baseline="$(git describe --tags --abbrev=0 2>/dev/null || true)"
    [[ -n "${baseline}" ]] || return 0   # no tags → no released baseline
    git ls-tree -d --name-only "${baseline}" "${comp}/" 2>/dev/null \
        | awk -F/ '{print $NF}' \
        | grep -E '^[0-9]+(\.[0-9]+){2,3}$' \
        | sort -V \
        | tail -1 || true
}

# When a component has no released baseline (new since last tag), check
# whether the operator has pre-staged a snapshot under <comp>/<version>/
# in HEAD (committed via a "chore" or release-prep PR). If yes, use
# that as the initial-release version. If no, seed at 0.1.0.0.
discover_pre_staged_version() {
    local comp="$1"
    git ls-tree -d --name-only HEAD "${comp}/" 2>/dev/null \
        | awk -F/ '{print $NF}' \
        | grep -E '^[0-9]+(\.[0-9]+){2,3}$' \
        | sort -V \
        | tail -1 || true
}

# Aggregate SHA256 of every .aidl file under a directory tree, sorted by
# path. Two trees with identical AIDL contents produce the same hash;
# any add/remove/modify changes the hash. Returns empty string if the
# directory doesn't exist or has no .aidl files. NOTE: only *.aidl files
# are hashed — hand-authored C++ headers (e.g. halcompat.h) and docs under
# current/ are deliberately NOT part of the interface hash (#722).
compute_aidl_hash_for_dir() {
    local dir="$1"
    [[ -d "${dir}" ]] || { echo ""; return 0; }
    local h
    h="$(find "${dir}" -name '*.aidl' -type f 2>/dev/null \
        | sort \
        | while IFS= read -r f; do
            printf '%s:%s\n' "${f#${dir}/}" "$(sha256sum "${f}" 2>/dev/null | awk '{print $1}')"
          done \
        | sha256sum 2>/dev/null | awk '{print $1}')"
    [[ "${h}" == "$(echo -n "" | sha256sum | awk '{print $1}')" ]] && h=""
    echo "${h}"
}

# The compiler's verdict on a component (scripts/aidl_compat.py, #875):
# aidl --checkapi for the wire, and the C++ headers regenerated for both
# sides - its own, plus the types it uses from other components - for the
# source. Sets COMP_RECOMMENDED[comp] to a bump token (generation, minor,
# patch, none; empty when it could not check) and COMP_COMPAT_EVIDENCE[comp].
# The labels and the Interface Effect are hints checked against it.
declare -A COMP_RECOMMENDED=() COMP_COMPAT_EVIDENCE=() COMP_COMPAT_SPLIT=()
compat_check() {
    local comp="$1" prev="$2"
    [[ -n "${COMP_RECOMMENDED[$comp]+x}" ]] && return 0
    local tc="${BINDER_TOOLCHAIN_ROOT:-${REPO_ROOT}/build-tools/linux_binder_idl}"
    local aidl="${tc}/out/host/bin/aidl" out rec
    COMP_RECOMMENDED[$comp]=""
    if [[ ! -x "${aidl}" || ! -d "${REPO_ROOT}/${comp}/${prev}" ]]; then
        COMP_COMPAT_EVIDENCE[$comp]="compiler: not run (aidl not built — ./build_binder.sh)"
        return 0
    fi
    out="$(python3 "${REPO_ROOT}/scripts/aidl_compat.py" --repo "${REPO_ROOT}" --aidl "${aidl}" \
            --cache "${REPO_ROOT}/out/.compat-cache.json" "${comp}" "${prev}" 2>/dev/null \
        | python3 -c 'import json, sys
r = json.load(sys.stdin)
print(r["recommended"]); print(r["wire"], r["source"], r["inherited"])
for e in r["evidence"]: print(e)' 2>/dev/null)" || out=""
    rec="$(head -1 <<<"${out}")"
    COMP_COMPAT_SPLIT[$comp]="$(sed -n 2p <<<"${out}")"
    COMP_COMPAT_EVIDENCE[$comp]="$(tail -n +3 <<<"${out}")"
    case "${rec}" in
        major)  COMP_RECOMMENDED[$comp]="generation" ;;
        minor)  COMP_RECOMMENDED[$comp]="minor" ;;
        bugfix) COMP_RECOMMENDED[$comp]="patch" ;;
        none)   [[ "$(aidl_hash_status "${comp}")" == "unchanged" ]] \
                    && COMP_RECOMMENDED[$comp]="none" || COMP_RECOMMENDED[$comp]="patch" ;;
        *)      COMP_COMPAT_EVIDENCE[$comp]="compiler: could not check${COMP_COMPAT_EVIDENCE[$comp]:+ — $(head -1 <<<"${COMP_COMPAT_EVIDENCE[$comp]}")}" ;;
    esac
    return 0
}

# Aggregate SHA256 of the *.h files in an include tree, keyed by relative path.
# Used for a header-only component's interface: its current/include/ against
# the released <version>/include/. Empty when there are
# no headers.
compute_header_hash_for_dir() {
    local dir="$1"
    [[ -d "${dir}" ]] || { echo ""; return 0; }
    local h
    h="$(find "${dir}" -name '*.h' -type f 2>/dev/null \
        | sort \
        | while IFS= read -r f; do
            printf '%s:%s\n' "${f#"${dir}"/}" "$(sha256sum "${f}" 2>/dev/null | awk '{print $1}')"
          done \
        | sha256sum 2>/dev/null | awk '{print $1}')"
    [[ "${h}" == "$(echo -n "" | sha256sum | awk '{print $1}')" ]] && h=""
    echo "${h}"
}

is_header_only_component() {
    local comp="$1"
    [[ ! -f "${REPO_ROOT}/${comp}/current/interface.yaml" ]] || return 1
    local dir="${REPO_ROOT}/${comp}/current"
    [[ -d "${dir}/include" ]] || return 1
    [[ -n "$(find "${dir}/include" -name '*.h' -type f -print -quit)" ]] || return 1
    [[ -z "$(find "${dir}" -type f \( -name '*.aidl' -o -name '*.c' -o -name '*.cc' \
        -o -name '*.cpp' -o -name '*.cxx' \) -print -quit)" ]]
}

# Compare a module's current/ AIDL hash against the highest tracked
# snapshot. Echoes one of: "unchanged" / "CHANGED" / "new" / "missing".
# A header-only component compares its current/include/ and <latest>/include/
# trees instead, since the headers are its whole interface.
aidl_hash_status() {
    local comp="$1"
    local latest
    latest="$(discover_current_version "${comp}")"
    if [[ -z "${latest}" ]]; then
        echo "new"      # never released; no baseline to compare against
        return 0
    fi
    local cur_hash snap_hash
    if is_header_only_component "${comp}"; then
        cur_hash="$(compute_header_hash_for_dir "${REPO_ROOT}/${comp}/current/include")"
        snap_hash="$(compute_header_hash_for_dir "${REPO_ROOT}/${comp}/${latest}/include")"
    else
        cur_hash="$(compute_aidl_hash_for_dir "${REPO_ROOT}/${comp}/current")"
        snap_hash="$(compute_aidl_hash_for_dir "${REPO_ROOT}/${comp}/${latest}")"
    fi
    if [[ -z "${cur_hash}" || -z "${snap_hash}" ]]; then
        echo "missing"  # one side has no .aidl files
        return 0
    fi
    if [[ "${cur_hash}" == "${snap_hash}" ]]; then
        echo "unchanged"
    else
        echo "CHANGED"
    fi
}

# ----------------------------------------------------------------------------
# Transitive bump propagation (subsume rule)
# ----------------------------------------------------------------------------
#
# When component X bumps, every component that imports X must also bump at
# AT LEAST the same level — its compiled binary is now linked against a
# different version of X, and the cohort manifest needs that pin updated.
# This walks each component's current/interface.yaml `imports:` list and
# propagates the highest reachable bump level upward via fixed-point
# iteration. Bump precedence: Breaking > Major (non-doc) > Minor/Patch (doc).

# AIDL-surface gate BEFORE propagation (#722): a component whose declared
# AIDL surface (its *.aidl files) is byte-identical to its last released
# snapshot is not an interface change and must not seed the subsume
# propagation — even when non-AIDL files under current/ changed (a
# hand-authored C++ helper like halcompat.h, or docs) and a change-class
# label was applied. Clearing its direct-bump flags here stops a phantom
# bump propagating to every importer. (The per-component write loop applies
# the same suppression to the component's own bump; doing it here as well
# closes the ordering gap where propagation ran on the un-gated flags.)
for _gc in "${!COMP_TOUCHED[@]}"; do
    if [[ "$(aidl_hash_status "${_gc}")" == "unchanged" ]] \
       && { [[ "${COMP_BREAKING[$_gc]:-0}" -eq 1 ]] \
            || [[ "${COMP_NON_DOC[$_gc]:-0}" -eq 1 ]] \
            || [[ "${COMP_DOC[$_gc]:-0}" -eq 1 ]]; }; then
        unset 'COMP_BREAKING[$_gc]' 'COMP_NON_DOC[$_gc]' 'COMP_DOC[$_gc]' 2>/dev/null || true
        COMP_REASONS[$_gc]="${COMP_REASONS[$_gc]:-}gate: AIDL surface unchanged — not a propagation source (#722)"$'\n'
    fi
done

# Resolve the cohort version a dependency should be pinned to.
#
# Checks the in-flight release plan FIRST, then falls back to the manifest on
# disk. Ordering matters: create_snapshot runs BEFORE update_versions_released
# rewrites versions_released.yaml, so a dependency being released for the first
# time in this same cycle is not yet in the file. Reading only the file left
# such a dep unresolved and the snapshot pinned to `current`.
#
# Echoes the version and returns 0, or returns 1 when the dep is unknown.
# BUMPED_COMPONENTS is populated later in the script, so the expansion is
# guarded — early callers (the dependency-closure pass) see an empty plan and
# fall through to the manifest, which is exactly what they want.
cohort_version_of() {
    local dep="$1"
    local entry
    for entry in "${BUMPED_COMPONENTS[@]:-}"; do
        [[ -z "${entry}" ]] && continue
        if [[ "${entry%%:*}" == "${dep}" ]]; then
            printf '%s\n' "${entry##*:}"
            return 0
        fi
    done
    local versions_yaml="${REPO_ROOT}/versions_released.yaml"
    if [[ -f "${versions_yaml}" ]]; then
        local dep_ver
        dep_ver="$(awk -v k="${dep}:" '$1==k{print $2; exit}' "${versions_yaml}")"
        if [[ -n "${dep_ver}" ]]; then
            printf '%s\n' "${dep_ver}"
            return 0
        fi
    fi
    return 1
}

phase "Propagating transitive bumps via interface.yaml imports..."

declare -A COMP_IMPORTS=()       # comp -> "dep1 dep2 ..." (just names, no @version)
declare -A COMP_TRANSITIVE=()    # comp -> 1 (this comp's bump came from a dep, not direct)

while IFS= read -r iface; do
    _comp_for_iface="${iface#./}"
    _comp_for_iface="${_comp_for_iface%/current/interface.yaml}"
    # Parse the imports: block. Strip the @version suffix; we only care
    # about the dep name for graph traversal — version is resolved by
    # versions_released.yaml at build time.
    deps="$(awk '
        /^  imports:/      { inblock=1; next }
        inblock && /^  [^ ]/ { inblock=0 }
        inblock && /^    - / {
            sub(/^    - /, "");
            sub(/@.*/, "");
            print
        }' "${iface}" 2>/dev/null | tr "\n" " ")"
    COMP_IMPORTS[$_comp_for_iface]="${deps}"
done < <(find . -maxdepth 3 -path '*/current/interface.yaml' -print)

# Fixed-point: keep walking until no new bumps land. Worst-case O(N*depth).
_iter=0
_changed=1
while [[ "${_changed}" -eq 1 ]]; do
    _changed=0
    _iter=$((_iter + 1))
    for comp in "${!COMP_IMPORTS[@]}"; do
        # Plan gate dropped this component — don't reintroduce it via
        # subsume. The operator explicitly chose not to release it; if a
        # dependency bump should force its release, they'll re-stage it.
        [[ -n "${COMP_TOUCHED[$comp]:-}" ]] || continue
        deps="${COMP_IMPORTS[$comp]}"
        for dep in ${deps}; do
            # Apply subsume: dep at level L → comp at min(level >= L).
            # Breaking > NON_DOC (Major) > DOC (Minor/Patch).
            if [[ "${COMP_BREAKING[$dep]:-0}" -eq 1 && "${COMP_BREAKING[$comp]:-0}" -ne 1 ]]; then
                COMP_BREAKING[$comp]=1
                unset 'COMP_NON_DOC[$comp]' 'COMP_DOC[$comp]' 2>/dev/null || true
                COMP_TOUCHED[$comp]=1
                COMP_TRANSITIVE[$comp]=1
                COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}subsume: ${dep} bumped Breaking → propagating Breaking"$'\n'
                _changed=1
            elif [[ "${COMP_NON_DOC[$dep]:-0}" -eq 1 && "${COMP_BREAKING[$comp]:-0}" -ne 1 && "${COMP_NON_DOC[$comp]:-0}" -ne 1 ]]; then
                COMP_NON_DOC[$comp]=1
                unset 'COMP_DOC[$comp]' 2>/dev/null || true
                COMP_TOUCHED[$comp]=1
                COMP_TRANSITIVE[$comp]=1
                COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}subsume: ${dep} bumped Major → propagating Major"$'\n'
                _changed=1
            elif [[ "${COMP_DOC[$dep]:-0}" -eq 1 && "${COMP_BREAKING[$comp]:-0}" -ne 1 && "${COMP_NON_DOC[$comp]:-0}" -ne 1 && "${COMP_DOC[$comp]:-0}" -ne 1 ]]; then
                COMP_DOC[$comp]=1
                COMP_TOUCHED[$comp]=1
                COMP_TRANSITIVE[$comp]=1
                COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}subsume: ${dep} bumped Minor/Patch → propagating Minor/Patch"$'\n'
                _changed=1
            fi
        done
    done
    [[ "${_iter}" -gt 20 ]] && break  # safety net; real graphs are shallow
done

# ----------------------------------------------------------------------------
# Reverse dependency closure — pull unreleased deps INTO the cohort.
#
# The subsume pass above walks forwards (dep bumps -> dependents inherit). It
# cannot pull a component in, because it is gated on COMP_TOUCHED. That left a
# gap: releasing a component whose dependency has never been released at all
# (e.g. broadcast imports ringbuffer@current, and ringbuffer is absent from
# versions_released.yaml) produced a frozen snapshot pinned to a dependency
# with no released version. The manifest build then dropped the edge, sorted
# the importer first, and failed.
#
# So: for every component being released, walk its interface.yaml imports and
# pull in any sibling dep that has no released version yet. Such a dep must be
# cut in the same cohort or the importer's snapshot cannot be pinned.
#
# Deps that ARE already released are left alone — they only join the cohort if
# they changed, which the subsume pass handles.
phase "Closing over unreleased dependencies..."

declare -A COMP_DEP_CLOSURE=()   # comp -> 1 (pulled in purely as a dependency)
declare -A COMP_DEP_UNRELEASABLE=()  # comp -> importer (unreleased AND not buildable)

_iter=0
_changed=1
while [[ "${_changed}" -eq 1 ]]; do
    _changed=0
    _iter=$((_iter + 1))
    for comp in "${!COMP_IMPORTS[@]}"; do
        [[ -n "${COMP_TOUCHED[$comp]:-}" ]] || continue
        for dep in ${COMP_IMPORTS[$comp]}; do
            # Already in the cohort — nothing to do.
            [[ -n "${COMP_TOUCHED[$dep]:-}" ]] && continue
            # Not a component in this repo (external ref) — skip.
            [[ -d "${REPO_ROOT}/${dep}" ]] || continue
            # Already has a released version — it does not need to be re-cut
            # just to be pinnable.
            if cohort_version_of "${dep}" >/dev/null 2>&1; then
                continue
            fi
            # Unreleased AND not buildable (no current/interface.yaml) — it
            # cannot be cut, so the importer cannot be released either.
            # Record it; the gate below turns this into a hard error.
            if [[ ! -f "${REPO_ROOT}/${dep}/current/interface.yaml" ]]; then
                COMP_DEP_UNRELEASABLE[$dep]="${comp}"
                continue
            fi
            # Unreleased dependency of a released component: pull it in at the
            # lowest bump level, since nothing about it necessarily changed —
            # it simply needs a first released version to be pinnable.
            COMP_DOC[$dep]=1
            COMP_TOUCHED[$dep]=1
            COMP_DEP_CLOSURE[$dep]=1
            COMP_REASONS[$dep]="${COMP_REASONS[$dep]:-}dependency closure: ${comp} imports ${dep}, which has no released version"$'\n'
            _changed=1
        done
    done
    [[ "${_iter}" -gt 20 ]] && break  # safety net; real graphs are shallow
done

if [[ ${#COMP_DEP_UNRELEASABLE[@]} -gt 0 ]]; then
    warn "Components staged for release depend on unreleasable components:"
    for _dep in $(printf '%s\n' "${!COMP_DEP_UNRELEASABLE[@]}" | sort); do
        warn "    ${COMP_DEP_UNRELEASABLE[$_dep]} imports ${_dep}, which has no released"
        warn "      version and no ${_dep}/current/interface.yaml (so it cannot be cut)."
    done
    warn "  Either add the missing current/interface.yaml so the dependency can be"
    warn "  released, or drop the importing component from this release."
    # Mirrors the root-markdown link check: fatal for any mutating run so a
    # broken cohort can never be cut, advisory in read-only plan mode so the
    # operator still gets the full table.
    if [[ "${DO_WRITES}" -eq 1 || "${DO_BRANCH}" -eq 1 || "${COMMIT}" -eq 1 ]]; then
        die "Aborting release: unreleasable dependency in the cohort."
    fi
fi

if [[ ${#COMP_DEP_CLOSURE[@]} -gt 0 ]]; then
    log ""
    log "ℹ️  Pulled into the release as unreleased dependencies:"
    for comp in $(printf '%s\n' "${!COMP_DEP_CLOSURE[@]}" | sort); do
        log "      - ${comp}"
    done
    log "    These have no released version, so importers cannot pin them."
    log "    They are cut at the lowest bump level alongside their importers."
else
    log "    ✓ every dependency of a released component already has a released version"
fi

# Diagnostic block: list every component that bumped purely transitively
# so the operator sees WHY a "quiet" component is suddenly on the list.
if [[ ${#COMP_TRANSITIVE[@]} -gt 0 ]]; then
    phase "Transitive bumps applied (subsume rule)"
fi

compute_next_versions() {
    local current_version="$1"
    local bump="$2"

    NEXT_VERSION="${current_version}"
    NEXT_NOTE=""

    if [[ "${bump}" == "none" ]]; then
        NEXT_NOTE="no bump"
        return 0
    fi

    if [[ "${current_version}" =~ ^0\.([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
        local gen="${BASH_REMATCH[1]}"
        local minor="${BASH_REMATCH[2]}"
        local patch="${BASH_REMATCH[3]}"

        if [[ "${bump}" == "generation" ]]; then
            gen=$((gen + 1))
            minor=0
            patch=0
        elif [[ "${bump}" == "minor" ]]; then
            minor=$((minor + 1))
            patch=0
        elif [[ "${bump}" == "patch" ]]; then
            patch=$((patch + 1))
        fi

        NEXT_VERSION="0.${gen}.${minor}.${patch}"
        return 0
    fi

    # Era 1 (frozen, strict AIDL): 1.0.<minor>.0, reported as Android ordinal
    # minor+1. Every release takes the next ordinal — a documentation-only
    # change too, because the contract hash covers comments — so the bugfix
    # field stays 0 and a breaking change is refused.
    if [[ "${current_version}" =~ ^1\.0\.([0-9]+)\.0$ ]]; then
        if [[ "${bump}" == "generation" ]]; then
            NEXT_NOTE="breaking change on frozen interface: create new component instead"
            return 0
        fi
        NEXT_VERSION="1.0.$((BASH_REMATCH[1] + 1)).0"
        [[ "${bump}" == "patch" ]] && NEXT_NOTE="docs-only change on frozen interface: next ordinal"
        return 0
    fi

    if [[ "${current_version}" =~ ^[0-9]+$ ]]; then
        if [[ "${bump}" == "generation" ]]; then
            NEXT_NOTE="breaking change on frozen interface: create new component instead"
            return 0
        fi
        if [[ "${bump}" == "minor" ]]; then
            NEXT_VERSION="$((current_version + 1))"
        else
            NEXT_NOTE="docs-only change on frozen interface: version unchanged"
        fi
        return 0
    fi

    NEXT_NOTE="unsupported version format"
}

# ----------------------------------------------------------------------------
# Snapshot creation (#513)
# ----------------------------------------------------------------------------
#
# Per the cohort-locked snapshot model, a release tags each bumped
# component's `current/` state into an immutable `<module>/<version>/`
# directory. Because `current/include/` and `current/src/` are gitignored
# (#566/#567), the snapshot creation MUST regenerate the bindings first
# so they're captured into the frozen tree.
#
# Sequence per component:
#   1. ./build_modules.sh <component>   # regenerate current/include + current/src
#   2. cp -r <component>/current/ <component>/<version>/
#   3. git add <component>/<version>/   # snapshot now contains bindings
#
# Frozen `<version>/` includes everything from `current/`: AIDL,
# generated include/src, docs, interface.yaml and hfp-*.yaml. The root
# CMake build consumes the snapshot through the release manifest; current/
# no longer needs a per-version CMakeLists.txt.

# A component is considered "buildable" if it has a current/interface.yaml.
# Components without one (broadcast, ffv, r4ce, …) are incubating — they
# carry a metadata.yaml declaring intent but their AIDL isn't yet wired
# into the build (see metadata.yaml `notes.status_detail`). The release
# script excludes them: no bump, no snapshot, no build. They re-enter the
# release flow as soon as interface.yaml is added.
is_buildable_component() {
    local comp="$1"
    [[ -f "${REPO_ROOT}/${comp}/current/interface.yaml" ]]
}

# A header-only component (e.g. halcompat) ships hand-authored C++ headers
# and no AIDL: current/include/*.h and no current/interface.yaml. It is released and
# versioned like any other component — bumped by its labels, gated on its
# header content instead of an AIDL hash — but has no bindings or library,
# so its snapshot is simply a copy of current/.
# ----------------------------------------------------------------------------
# Frozen interface VERSION + contract HASH (#633)
# ----------------------------------------------------------------------------
# getInterfaceVersion() depends on the era of the release:
#
#  - Era 0 (0.<major>.<minor>.<bugfix>, specification phase): the release
#    packed into a fixed-width positional int, widths 1-2-2-1 over
#    era.major.minor.bugfix:
#      0.1.0.0 -> 0|01|00|0 ->  1000
#      0.1.0.1 -> 0|01|00|1 ->  1001
#      0.2.0.0 -> 0|02|00|0 ->  2000
#      0.3.1.0 -> 0|03|01|0 ->  3010
#    Decode: major=(v/1000)%100, minor=(v/10)%100, bugfix=v%10. The lowest
#    value is 1000 (0.1.0.0); 0.0.x.y is not encodable, so era-0 values never
#    enter the era-1 range below.
#  - Era 1 (1.0.<minor>.0, frozen): the strict Android AIDL ordinal,
#    minor+1 — 1.0.0.0 -> 1, 1.0.1.0 -> 2, 1.0.3.0 -> 4. Every release takes
#    the next ordinal: the major never bumps, and a documentation-only change
#    bumps minor because the contract hash covers comments. Ordinals stay
#    below 1000, so the value range alone tells the eras apart.
#
# Anything else (era >= 2, a non-zero era-1 major or bugfix, a field beyond
# its width) is not encodable and leaves the snapshot unfrozen rather than
# emit a wrong number — note the era-0 bugfix field caps at 9: a 10th
# doc-only respin of the same minor forces a minor bump.
# getInterfaceHash() is the toolchain's aidl_hash_gen digest. current/ carries
# neither field, so dev builds report HASH="notfrozen" — the pre-freeze
# marker (see HandleModules.cmake for the version a dev build reports).
# Snapshot builds compile the generated src/*.cpp without regenerating
# bindings, so both values are baked in at freeze time: stamp current/,
# regenerate, copy into the snapshot, restore current/.
_snapshot_version_int() {
    local ver="$1" out="" f i
    # Require EXACTLY four numeric dot-separated fields (X.Y.Z.W); malformed
    # inputs (0.2.0, 0.2.0.0., 0.2..0) could otherwise collide after encoding.
    if ! [[ "${ver}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo ""
        return 0
    fi
    local widths=(1 2 2 1) fields
    IFS='.' read -ra fields <<< "${ver}"
    for i in 0 1 2 3; do fields[i]="$((10#${fields[i]}))"; done
    case "${fields[0]}" in
        0)
            (( fields[1] >= 1 )) || { echo ""; return 0; }
            for i in 0 1 2 3; do
                if (( fields[i] >= 10 ** widths[i] )); then
                    echo ""
                    return 0
                fi
                out+=$(printf "%0${widths[i]}d" "${fields[i]}")
            done
            echo "$((10#${out}))"        # base-10 (avoid octal on leading zeros)
            ;;
        1)
            if (( fields[1] != 0 || fields[3] != 0 || fields[2] > 998 )); then
                echo ""
                return 0
            fi
            echo "$(( fields[2] + 1 ))"
            ;;
        *)
            echo ""
            ;;
    esac
}

# Contract hash via the toolchain's own hasher (aidl_hash_gen), so the
# committed .hash is exactly what the generator bakes into getInterfaceHash()
# and what its check_integrity() recomputes at every regeneration. The hashgen
# label MUST be 'latest-version' — check_integrity() rehashes with
# version_for_hashgen(), which resolves to 'latest-version' for module-local
# interfaces (gen version 1); any other label fails the integrity check and
# aborts generation.
_toolchain_hash() {
    local aidl_dir="$1" out="$2"
    local hash_gen="${BINDER_TOOLCHAIN_ROOT:-${REPO_ROOT}/build-tools/linux_binder_idl}/host/aidl_hash_gen"
    if [[ ! -x "${hash_gen}" ]]; then
        warn "aidl_hash_gen not found/executable at ${hash_gen} — is the binder toolchain cloned?"
        return 1
    fi
    rm -f "${out}"
    "${hash_gen}" "${aidl_dir}" "latest-version" "${out}"
}

# Insert/replace `version: N` in an interface.yaml (top-level, after name:).
_set_interface_version() {
    python3 - "$1" "$2" <<'PYEOF'
import sys, re
path, n = sys.argv[1], sys.argv[2]
s = open(path).read()
if re.search(r'^\s*version:\s*\d+\s*$', s, re.M):
    s = re.sub(r'(^\s*version:\s*)\d+(\s*)$', r'\g<1>' + n + r'\2', s, count=1, flags=re.M)
else:
    s = re.sub(r'(\n\s*name:[^\n]*\n)', r'\1  version: ' + n + '\n', s, count=1)
open(path, 'w').write(s)
PYEOF
}

# freeze_snapshot_docs <comp> <version> <tag> : Rewrite <comp>/<version>/docs/
# so the frozen page documents <version>, not current/ (#796).
#
#   tree/main/<comp>/current  ->  tree/<tag>/<comp>/<version>
#   <comp>/current            ->  <comp>/<version>
#   Interface Version `current` -> `<version>`
#
# <tag> is the release that ships the snapshot; a tag-pinned link cannot move
# as main does. Safe to repeat: a rewritten page no longer matches.
freeze_snapshot_docs() {
    local comp="$1" version="$2" tag="$3"
    local docs_dir="${REPO_ROOT}/${comp}/${version}/docs"
    local doc

    [[ -d "${docs_dir}" ]] || return 0
    [[ -n "${tag}" ]] || { warn "  [${comp}/${version}] no release tag to pin the docs links to."; return 1; }
    while IFS= read -r -d '' doc; do
        # -i.bak + rm: the in-place form GNU and BSD sed both accept.
        sed -i.bak \
            -e "s#/tree/main/${comp}/current#/tree/${tag}/${comp}/${version}#g" \
            -e "s#${comp}/current#${comp}/${version}#g" \
            -e "s#|\*\*Interface Version\*\*|\`current\`|#|**Interface Version**|\`${version}\`|#" \
            "${doc}" && rm -f "${doc}.bak" || return 1
    done < <(find "${docs_dir}" -name '*.md' -type f -print0)
}

# check_snapshot_docs : Fail, naming each line, when a snapshot doc's
# Interface Definition or Interface Version still refers to current/ (#796).
check_snapshot_docs() {
    local hits
    hits="$(cd "${REPO_ROOT}" && find . -path '*/[0-9]*.[0-9]*.[0-9]*.[0-9]*/docs/*' -name '*.md' -type f \
              -not -path './docs/*' -not -path './build/*' -not -path './out/*' -print0 \
            | xargs -0 grep -nE '\*\*Interface (Version\*\*\|`current`|Definition\*\*\|.*/current[/)])' 2>/dev/null)"
    if [[ -n "${hits}" ]]; then
        warn "  Snapshot docs still reference current/:"
        while IFS= read -r _hit; do warn "    ${_hit#./}"; done <<< "${hits}"
        return 1
    fi
    return 0
}

create_snapshot() {
    local comp="$1"
    local version="$2"
    local snapshot_dir="${REPO_ROOT}/${comp}/${version}"

    # Placeholder-component guard (#517): components like ffv, r4ce, and
    # vsi/abstractfilesystem ship as metadata-only stubs — they have a
    # `metadata.yaml` declaring intent, but no `current/` directory, no
    # AIDL, no docs, no build wiring. Skip them with a friendly note; the
    # version bump in `metadata.yaml` still records the cycle.
    if [[ ! -d "${REPO_ROOT}/${comp}/current" ]]; then
        log "  [${comp}] no current/ directory — placeholder component (see #517); skipping snapshot."
        return 0
    fi

    # Verbose mode dumps full per-step progress; default mode buffers
    # and prints one summary line per module at the end (✓ or ✗).
    # Refresh: the old snapshot is deleted only AFTER regeneration succeeds
    # (below, just before the copy). Deleting it first leaves a hole in the
    # interfaces dependency tree — any consumer snapshot cohort-pinned to
    # this version makes the regeneration itself fail (unresolved
    # versioned-import target).
    local refresh_marker=""
    if [[ -d "${snapshot_dir}" ]]; then
        [[ "${VERBOSE}" -eq 1 ]] && log "  [${comp}] refreshing existing ${version}/ snapshot (re-create after regen)"
        refresh_marker=" (refreshed)"
    fi

    # Freeze-stamp current/ so the regenerated bindings carry the real
    # interface VERSION (era 0: positional, 0.2.0.0 -> 2000; era 1: Android
    # ordinal, 1.0.3.0 -> 4) +
    # contract HASH instead of 1/"notfrozen" (#633). Restored right after the
    # copy below; current/'s own generated code returns to notfrozen at the
    # next dev build.
    local _cur="${REPO_ROOT}/${comp}/current"
    local _iface_version _ifyaml_bak=""
    _iface_version="$(_snapshot_version_int "${version}")"
    _restore_current() {
        [[ -n "${_ifyaml_bak}" ]] && mv -f "${_ifyaml_bak}" "${_cur}/interface.yaml"
        rm -f "${_cur}/.hash"
        _ifyaml_bak=""
    }
    if [[ -z "${_iface_version}" && "${version}" != 0.* ]]; then
        warn "  [${comp}] version ${version} is not a frozen release (1.0.<0-998>.0: after the freeze only minor moves); refusing to snapshot it."
        return 1
    elif [[ -z "${_iface_version}" ]]; then
        warn "  [${comp}] version ${version} is not encodable (needs 0.<1-99>.<0-99>.<0-9>); ${version}/ will be left unfrozen (VERSION=1/notfrozen)."
    elif [[ -f "${_cur}/interface.yaml" ]]; then
        if _toolchain_hash "${_cur}" "${_cur}/.hash"; then
            _ifyaml_bak="$(mktemp)"
            cp "${_cur}/interface.yaml" "${_ifyaml_bak}"
            _set_interface_version "${_cur}/interface.yaml" "${_iface_version}"
            [[ "${VERBOSE}" -eq 1 ]] && log "  [${comp}] freezing ${version} as interface version ${_iface_version} (hash $(head -c12 "${_cur}/.hash")…)"
        else
            warn "  [${comp}] contract-hash generation failed; ${version}/ will be left unfrozen (VERSION=1/notfrozen)."
            rm -f "${_cur}/.hash"
        fi
    fi

    local build_log="${REPO_ROOT}/out/release-snapshot-${comp//\//_}.log"
    mkdir -p "$(dirname "${build_log}")"
    if is_header_only_component "${comp}"; then
        # No AIDL, so no bindings to regenerate and no library to build.
        [[ "${VERBOSE}" -eq 1 ]] && log "  [${comp}] header-only: no bindings to regenerate"
    elif [[ "${VERBOSE}" -eq 1 ]]; then
        log "  [${comp}] regenerating bindings via build_modules.sh..."
        if ! (cd "${REPO_ROOT}" && ./build_modules.sh "${comp}" 2>&1 | tee "${build_log}"); then
            warn "Failed to regenerate ${comp} bindings — see ${build_log}."
            _restore_current
            return 1
        fi
    else
        if ! (cd "${REPO_ROOT}" && ./build_modules.sh "${comp}" >"${build_log}" 2>&1); then
            log "  [${comp}] → ${version}/  ${_C_RED}✗ build failed${_C_RESET} (see ${build_log#${REPO_ROOT}/})"
            grep -E '^(❌|ERROR|FAIL)' "${build_log}" | head -3 | sed 's/^/    /' >&2 \
                || tail -10 "${build_log}" | sed 's/^/    /' >&2
            _restore_current
            return 1
        fi
    fi

    # Copy current/ (including the stamped interface.yaml + .hash, which the
    # snapshot keeps as its frozen identity), then restore current/ to its
    # unfrozen source-of-truth.
    [[ "${VERBOSE}" -eq 1 ]] && log "  [${comp}] copying current/ to ${version}/"
    local _cp_rc=0
    if [[ -d "${snapshot_dir}" ]]; then
        rm -rf "${snapshot_dir}" || {
            warn "Failed to remove existing ${comp}/${version}/ — manual cleanup needed."
            _restore_current
            return 1
        }
    fi
    cp -r "${REPO_ROOT}/${comp}/current" "${snapshot_dir}" || _cp_rc=$?
    _restore_current
    if [[ "${_cp_rc}" -ne 0 ]]; then
        warn "cp failed for ${comp}/${version}/."
        return 1
    fi

    # Legacy compatibility: if current/ still has a per-module CMakeLists.txt,
    # patch the copied file to use cohort-pinned versioned names. The root
    # CMake build no longer uses per-snapshot CMakeLists.txt; current modules
    # without one are built from the release manifest instead.
    #
    # Rewrite three things using the cohort versions read from
    # versions_released.yaml (the post-bump file just written by
    # update_versions_released):
    #   1. own LIB_NAME: <comp>-vcurrent-cpp → <comp>-v${version}-cpp
    #   2. dep link names: <dep>-vcurrent-cpp → <dep>-v${cohort}-cpp
    #   3. dep include paths: <dep>/current/include → <dep>/${cohort}/include
    local snapshot_cmake="${snapshot_dir}/CMakeLists.txt"
    if [[ -f "${snapshot_cmake}" ]] && grep -q "vcurrent-cpp\|current/include" "${snapshot_cmake}"; then
        # Own LIB_NAME first (no cohort lookup needed)
        sed -i "s/${comp}-vcurrent-cpp/${comp}-v${version}-cpp/g" "${snapshot_cmake}" || {
            warn "Failed to patch own LIB_NAME in ${comp}/${version}/CMakeLists.txt."
            return 1
        }
        # Dep names + include paths — read each <dep>-vcurrent-cpp occurrence
        # (own module already replaced above) and resolve to its cohort version
        # via cohort_version_of (in-flight plan, then versions_released.yaml).
        #
        # An unresolvable dep is fatal. Leaving the ref as `-vcurrent-cpp`
        # produces a frozen snapshot that points at a moving target and that
        # cannot link, and the failure only surfaced minutes later in the
        # verification build with no pointer back to the real cause.
        local dep dep_ver
        while read -r dep; do
            [[ -z "${dep}" ]] && continue
            if ! dep_ver="$(cohort_version_of "${dep}")"; then
                warn "  [${comp}/${version}] dependency '${dep}' has no released version."
                warn "    '${comp}' imports '${dep}', but '${dep}' is neither staged in this"
                warn "    release nor present in versions_released.yaml, so the frozen"
                warn "    snapshot cannot pin it. Stage '${dep}' in the same release:"
                warn "        ./release.sh stage ${dep} ${comp}"
                warn "    (or mark '${comp}' incubating by removing ${comp}/current/interface.yaml)."
                return 1
            fi
            if [[ "${dep_ver}" == "current" ]]; then
                warn "  [${comp}/${version}] dependency '${dep}' resolves to 'current'."
                warn "    A frozen snapshot must not import @current — it is non-deterministic."
                warn "    Stage '${dep}' so it gets a real released version."
                return 1
            fi
            sed -i "s/${dep}-vcurrent-cpp/${dep}-v${dep_ver}-cpp/g" "${snapshot_cmake}"
            sed -i "s|HALIF_INCLUDE_DIR}/${dep}/current/|HALIF_INCLUDE_DIR}/${dep}/${dep_ver}/|g" "${snapshot_cmake}"
        done < <(grep -oE '[a-z][a-z0-9_]*-vcurrent-cpp' "${snapshot_cmake}" | grep -oE '^[a-z][a-z0-9_]*' | sort -u)
    fi

    # Give the snapshot's mkdocs.yml its own site_name (#604). The copy above
    # brings `site_name: <comp>` across verbatim from current/, so once the
    # top-level nav registers current/ and the snapshot together the
    # mkdocs-monorepo plugin aborts the whole build on the duplicate:
    #   [mkdocs-monorepo] You cannot have duplicated site names.
    # current/ keeps the bare component name; the snapshot takes
    # <comp>-<version>, matching what the docs nav already expects.
    local snapshot_mkdocs="${snapshot_dir}/mkdocs.yml"
    if [[ -f "${snapshot_mkdocs}" ]]; then
        if grep -qE '^site_name:' "${snapshot_mkdocs}"; then
            sed -i "s|^site_name:.*|site_name: ${comp}-${version}|" "${snapshot_mkdocs}" || {
                warn "Failed to set site_name in ${comp}/${version}/mkdocs.yml."
                return 1
            }
        else
            warn "  [${comp}/${version}] mkdocs.yml has no site_name; docs build will treat it as a duplicate."
        fi
    fi

    # Freeze the copied docs to this version (#796): the References table and
    # any other self-reference still name current/.
    freeze_snapshot_docs "${comp}" "${version}" "${RELEASE_VERSION}" || {
        warn "Failed to freeze the docs of ${comp}/${version}."
        return 1
    }

    # Stage hand-authored module-root headers (e.g. avbufferhelper.h) into the
    # snapshot's include/ tree (#623). These are public, versioned contract
    # headers that live at the module root in current/ — current/include/ is
    # gitignored generator output, so they cannot live there in the dev tree.
    # Copying them into the snapshot's include/ makes them ship and version with
    # the generated headers and be picked up by the include/-tree staging copy
    # that downstream snapshot builds rely on.
    local _nullglob_was=0; shopt -q nullglob && _nullglob_was=1
    shopt -s nullglob
    local _root_hdrs=("${snapshot_dir}"/*.h)
    [[ "${_nullglob_was}" -eq 0 ]] && shopt -u nullglob
    if [[ "${#_root_hdrs[@]}" -gt 0 ]]; then
        mkdir -p "${snapshot_dir}/include"
        if ! cp "${_root_hdrs[@]}" "${snapshot_dir}/include/"; then
            warn "Failed to stage module-root header(s) into ${comp}/${version}/include/."
            return 1
        fi
    fi

    # Stage the snapshot. No -f needed: .gitignore scopes the binding
    # rules to */current/include/ and */current/src/ only — files under
    # <module>/<version>/ are outside that scope and stage cleanly with
    # a plain `git add`. Using -f here would risk staging unrelated
    # ignored artefacts if any ever leak into the snapshot tree.
    (cd "${REPO_ROOT}" && git add "${comp}/${version}/") || {
        warn "git add failed for ${comp}/${version}/."
        return 1
    }

    # One summary line per module — visible by default. Verbose output
    # already showed every step above.
    if [[ "${VERBOSE}" -ne 1 ]]; then
        log "  [${comp}] → ${version}/  ${_C_GREEN}✓${_C_RESET}${refresh_marker}"
    fi
    return 0
}

# ----------------------------------------------------------------------------
# Cohort snapshot dependency-version normalization (#623, #616)
# ----------------------------------------------------------------------------
#
# create_snapshot() pins a fresh snapshot's cross-component dependency versions
# to the cohort at the moment it is cut. But a component whose AIDL did not
# change in a later release is NOT re-cut — so its snapshot keeps the dependency
# versions that were current when it was first generated. After a dependency
# advances (e.g. common 0.1.0.0 -> 0.2.0.0), those stale snapshots reference a
# version the cohort manifest no longer builds, and the manifest build fails.
# Snapshots also inherit current/'s `<dep>@current` AIDL imports, which are
# non-deterministic in a frozen interface (#616).
#
# This pass rewrites, for the cohort snapshot of every component listed in
# versions_released.yaml, each reference to ANOTHER component to that
# dependency's cohort version. It pins imports in interface.yaml and updates
# link/include references in legacy per-snapshot CMakeLists.txt files, when
# present. A snapshot's own version is never touched, and non-cohort historical
# snapshots are left frozen.
normalize_cohort_snapshot_deps() {
    local changed
    changed="$(python3 - "${REPO_ROOT}" <<'PYEOF'
import os, re, sys
repo = sys.argv[1]
manifest = os.path.join(repo, "versions_released.yaml")
cohort = {}
in_components = False
with open(manifest) as fh:
    for line in fh:
        if re.match(r"^components:\s*$", line):
            in_components = True
            continue
        if in_components:
            m = re.match(r"^\s+([A-Za-z0-9_]+):\s*(\S+)\s*$", line)
            if m:
                cohort[m.group(1)] = m.group(2)
            elif line.strip() and not line[0].isspace():
                in_components = False
changed = []
for comp, ver in sorted(cohort.items()):
    if ver == "current":
        continue
    # 1. Legacy per-snapshot CMakeLists.txt — link names + include paths (#623).
    cmake = os.path.join(repo, comp, ver, "CMakeLists.txt")
    if os.path.isfile(cmake):
        text = orig = open(cmake).read()
        for dep, dep_ver in cohort.items():
            if dep == comp or dep_ver == "current":
                continue
            text = re.sub(rf"(?<![A-Za-z0-9_]){re.escape(dep)}-v(?:current|[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)-cpp",
                          f"{dep}-v{dep_ver}-cpp", text)
            text = re.sub(rf"(HALIF_INCLUDE_DIR}}/{re.escape(dep)}/)(?:current|[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)/",
                          rf"\g<1>{dep_ver}/", text)
        if text != orig:
            open(cmake, "w").write(text)
            changed.append(f"{comp}/{ver}/CMakeLists.txt")
    # 2. interface.yaml — AIDL import pins, e.g. common@current -> common@0.2.0.0 (#616).
    # A frozen snapshot must not import @current (non-deterministic); pin every
    # cross-component import to the cohort version.
    iface = os.path.join(repo, comp, ver, "interface.yaml")
    if os.path.isfile(iface):
        text = orig = open(iface).read()
        for dep, dep_ver in cohort.items():
            if dep == comp or dep_ver == "current":
                continue
            text = re.sub(rf"(?<![A-Za-z0-9_]){re.escape(dep)}@[A-Za-z0-9._]+",
                          f"{dep}@{dep_ver}", text)
        if text != orig:
            open(iface, "w").write(text)
            changed.append(f"{comp}/{ver}/interface.yaml")
for c in changed:
    print(c)
PYEOF
)" || { warn "  cohort dependency normalization: python step failed"; return 1; }

    if [[ -n "${changed}" ]]; then
        log "  Rewrote cohort dependency versions in:"
        while IFS= read -r _f; do
            [[ -z "${_f}" ]] && continue
            log "    ${_f}"
            # The file was just rewritten on disk; if it can't be staged the
            # release diff would be incomplete, so abort rather than warn.
            (cd "${REPO_ROOT}" && git add "${_f}") || {
                warn "  git add ${_f} failed"
                return 1
            }
        done <<< "${changed}"
    else
        log "  All cohort snapshots already reference cohort dependency versions."
    fi
    return 0
}

# ----------------------------------------------------------------------------
# mkdocs.yml update (#513)
# ----------------------------------------------------------------------------
#
# Add an entry for the new component release into mkdocs.yml so the
# released doc set is reachable from the built site. Idempotent — skips
# entries that already exist.

update_mkdocs_for_release() {
    local comp="$1"
    local version="$2"
    local mkdocs="${REPO_ROOT}/mkdocs.yml"

    # Placeholder-component guard (#517): components without a current/
    # directory have no docs to add a nav entry for. Skip silently — the
    # metadata.yaml bump already recorded the cycle in create_snapshot().
    if [[ ! -d "${REPO_ROOT}/${comp}/current" ]]; then
        log "  [${comp}] no current/ directory — placeholder component (see #517); skipping mkdocs entry."
        return 0
    fi


    if [[ ! -f "${mkdocs}" ]]; then
        warn "mkdocs.yml not found — skipping mkdocs update."
        return 1
    fi

    local entry="'!include ${comp}/${version}/mkdocs.yml'"
    if grep -qF "${entry}" "${mkdocs}"; then
        log "  [${comp}] mkdocs.yml already contains ${version} entry"
        return 0
    fi

    # The nav groups each component as a parent with one child per version:
    #
    #   - Sensor:
    #     - Current: '!include sensor/current/mkdocs.yml'
    #     - 0.2.0.0: '!include sensor/0.2.0.0/mkdocs.yml'
    #
    # Add the new version as a child under the component's parent. Two cases:
    #   * already nested (a "Current:" child exists) — insert the new version
    #     child immediately after Current (newest first).
    #   * still flat (single "<Label>: '!include <comp>/current/...'" line, the
    #     state of a component getting its first release) — convert it in place
    #     to the nested parent + Current + versioned children.
    # Python does the edit so YAML indentation stays exact byte-for-byte.
    local current_entry="'!include ${comp}/current/mkdocs.yml'"
    if ! grep -qF "${current_entry}" "${mkdocs}"; then
        warn "  [${comp}] no current/ mkdocs entry found; manual mkdocs.yml edit required"
        return 1
    fi

    if ! python3 - "${mkdocs}" "${comp}" "${version}" <<'PYEOF'; then
import re, sys
mkdocs_path, comp, version = sys.argv[1:4]
lines = open(mkdocs_path).read().splitlines(keepends=True)

inc_re = re.compile(rf"'!include\s+{re.escape(comp)}/([^/]+)/mkdocs\.yml'")
idxs = [i for i, l in enumerate(lines) if inc_re.search(l)]
cur_idx = next((i for i in idxs if f"{comp}/current/" in lines[i]), None)
if cur_idx is None:
    sys.stderr.write(f"current entry not found for {comp}\n")
    sys.exit(1)
m = re.match(r"^(\s*)-\s+(.*?):\s*'!include", lines[cur_idx])
if not m:
    sys.stderr.write(f"could not parse mkdocs label for {comp}\n")
    sys.exit(1)
indent, label = m.group(1), m.group(2)

def vkey(v):
    return tuple(int(x) for x in v.split("."))

new_inc = f"!include {comp}/{version}/mkdocs.yml"
if label == "Current":
    # Already nested — insert the new version child right after Current.
    lines.insert(cur_idx + 1, f"{indent}- {version}: '{new_inc}'\n")
else:
    # Flat — fold the current line (and any legacy flat versioned siblings)
    # into a nested parent->version block.
    span = sorted(idxs)
    versions = {inc_re.search(lines[i]).group(1) for i in span}
    versions.discard("current")
    versions.add(version)
    child = indent + "  "
    block = [f"{indent}- {label}:\n",
             f"{child}- Current: '!include {comp}/current/mkdocs.yml'\n"]
    for v in sorted(versions, key=vkey, reverse=True):
        block.append(f"{child}- {v}: '!include {comp}/{v}/mkdocs.yml'\n")
    lines[span[0]:span[-1] + 1] = block

open(mkdocs_path, "w").write("".join(lines))
sys.exit(0)
PYEOF
        warn "  [${comp}] python mkdocs edit failed; manual mkdocs.yml edit required"
        return 1
    fi
    log "  [${comp}] added mkdocs.yml entry: ${version}"
    return 0
}

# ----------------------------------------------------------------------------
# Release notes nav entry (#848)
# ----------------------------------------------------------------------------
#
# Add docs/releases/<release>.md as the first (newest) child of the
# "Release Notes:" nav section:
#
#   - Release Notes:
#     - 0.23.0: releases/0.23.0.md     <- inserted
#     - 0.22.0: releases/0.22.0.md
#
# Idempotent — skips when the entry already exists.

update_mkdocs_release_notes() {
    local release_version="$1"
    local mkdocs="${REPO_ROOT}/mkdocs.yml"
    local entry="releases/${release_version}.md"

    if [[ ! -f "${mkdocs}" ]]; then
        warn "mkdocs.yml not found — skipping Release Notes nav update."
        return 1
    fi
    if grep -qE "^[[:space:]]*-[[:space:]]+[^:]+:[[:space:]]+${entry//./\\.}[[:space:]]*$" "${mkdocs}"; then
        log "  mkdocs.yml Release Notes already lists ${release_version}"
        return 0
    fi

    if ! python3 - "${mkdocs}" "${release_version}" <<'PYEOF'; then
import re, sys
mkdocs_path, version = sys.argv[1:3]
lines = open(mkdocs_path).read().splitlines(keepends=True)

parent = next((i for i, l in enumerate(lines)
               if re.match(r"^\s*-\s+Release Notes:\s*$", l)), None)
if parent is None:
    sys.stderr.write("'Release Notes:' nav section not found\n")
    sys.exit(1)
indent = re.match(r"^(\s*)", lines[parent]).group(1) + "  "
lines.insert(parent + 1, f"{indent}- {version}: releases/{version}.md\n")
open(mkdocs_path, "w").write("".join(lines))
sys.exit(0)
PYEOF
        warn "  python mkdocs edit failed; add '${entry}' under Release Notes by hand"
        return 1
    fi
    log "  added Release Notes nav entry: ${release_version}"
    return 0
}

# ----------------------------------------------------------------------------
# Documentation build check (#848)
# ----------------------------------------------------------------------------
#
# Build the site with ./docs/build_docs.sh build, which also fails when a
# snapshot or release notes page has no nav entry. Output goes to
# out/release-docs-build.log; the tail is printed on failure.

run_docs_build() {
    local log_file="${REPO_ROOT}/out/release-docs-build.log"
    mkdir -p "$(dirname "${log_file}")"
    phase "Building the documentation site (./docs/build_docs.sh build)..."
    log "  log: ${log_file#"${REPO_ROOT}"/}"
    if ! (cd "${REPO_ROOT}" && ./docs/build_docs.sh build) >"${log_file}" 2>&1; then
        tail -n 30 "${log_file}" >&2
        return 1
    fi
    log "  ✓ documentation built."
    return 0
}

# ----------------------------------------------------------------------------
# Release branch (#513)
#
# Creates / reuses release/<version> and stages all generated artefacts.
# Does NOT create a git tag — `git flow release finish <version>` creates
# the tag on main when the release branch merges in.
# ----------------------------------------------------------------------------

create_release_branch() {
    local release_version="$1"
    local branch="release/${release_version}"

    # Tag existence is not a failure condition: this script never creates
    # the tag. `git flow release finish` does. If the tag exists already
    # (e.g. the operator already finished a prior cycle), warn — don't die.
    if git -C "${REPO_ROOT}" rev-parse --verify "refs/tags/${release_version}" >/dev/null 2>&1; then
        warn "Tag ${release_version} already exists. (Tag is created by 'git flow release finish' on main, not by this script.)"
    fi

    if git -C "${REPO_ROOT}" rev-parse --verify "refs/heads/${branch}" >/dev/null 2>&1; then
        log "Branch ${branch} already exists locally — checking it out."
        # -q: don't dump the M/A file list. Operator can use --verbose
        # to see it if they need the diff summary at checkout time.
        if [[ "${VERBOSE:-0}" -eq 1 ]]; then
            (cd "${REPO_ROOT}" && git checkout "${branch}") || die "Failed to checkout existing ${branch}"
        else
            (cd "${REPO_ROOT}" && git checkout -q "${branch}") || die "Failed to checkout existing ${branch}"
        fi
    else
        log "Creating release branch ${branch}"
        if [[ "${VERBOSE:-0}" -eq 1 ]]; then
            (cd "${REPO_ROOT}" && git checkout -b "${branch}") || die "Failed to create ${branch}"
        else
            (cd "${REPO_ROOT}" && git checkout -q -b "${branch}") || die "Failed to create ${branch}"
        fi
    fi

    # Stage all release artefacts on the release branch — but DO NOT
    # commit unless --commit was passed. Operator reviews with
    # `git diff --cached` and commits manually (or re-runs with --commit
    # to let release.sh commit + tag in one go).
    #
    # Never `git add -A` — only release-owned files, so an unrelated
    # worktree edit doesn't accidentally land in the release commit.
    for entry in "${BUMPED_COMPONENTS[@]}"; do
        local _comp="${entry%%:*}"
        (cd "${REPO_ROOT}" && git add "${_comp}/metadata.yaml") || \
            die "git add ${_comp}/metadata.yaml failed."
    done
    # The RAG report is built from every metadata.yaml, so regenerate it now
    # that the bumped versions are written (#1084); an earlier run reflects
    # the previous release.
    [[ -x "${REPO_ROOT}/scripts/generate_rag_report.sh" ]] \
        || die "scripts/generate_rag_report.sh is missing or not executable; the release would commit a stale RAG_STATUS_REPORT.md."
    "${REPO_ROOT}/scripts/generate_rag_report.sh" >/dev/null \
        || die "generate_rag_report.sh failed; the release would commit a stale RAG_STATUS_REPORT.md."
    local rel_notes_file="docs/releases/${release_version}.md"
    for _f in mkdocs.yml versions_released.yaml CHANGELOG.md RAG_STATUS_REPORT.md "${rel_notes_file}"; do
        if [[ -f "${REPO_ROOT}/${_f}" ]]; then
            (cd "${REPO_ROOT}" && git add -- "${_f}") || \
                die "git add ${_f} failed."
        fi
    done

    # Belt-and-braces: pick up any other tracked-file modifications the
    # script's writes touched but the explicit list above missed.
    (cd "${REPO_ROOT}" && git add -u) || true
    # Also pick up any docs/releases/<X.Y.Z>.md that's been hand-edited
    # and is now untracked.
    if [[ -f "${REPO_ROOT}/docs/releases/${release_version}.md" ]]; then
        (cd "${REPO_ROOT}" && git add -- "docs/releases/${release_version}.md") || true
    fi
    # Pick up any UNTRACKED snapshot dirs that should be released this
    # cycle — <comp>/<X.Y.Z.W>/ dirs that aren't in the baseline tag
    # AND aren't already tracked. Catches the case where `stage` created
    # the dirs (and git-added them) but they got unstaged before --apply
    # ran, leaving them untracked. Filtered by version-shape regex so
    # unrelated junk dirs can't sneak in.
    local baseline
    baseline="$(git -C "${REPO_ROOT}" describe --tags --abbrev=0 2>/dev/null || true)"
    while IFS= read -r -d '' _vd; do
        local _rel="${_vd#${REPO_ROOT}/}"
        local _ver="${_rel##*/}"
        [[ "${_ver}" =~ ^[0-9]+(\.[0-9]+){2,3}$ ]] || continue
        # Skip if already tracked.
        if [[ -n "$(git -C "${REPO_ROOT}" ls-files -- "${_rel}" 2>/dev/null | head -1)" ]]; then
            continue
        fi
        # Skip if it's in the baseline release tag (shouldn't happen for
        # untracked dirs, but defence in depth).
        if [[ -n "${baseline}" ]] && \
           [[ -n "$(git -C "${REPO_ROOT}" ls-tree -d --name-only "${baseline}" "${_rel}" 2>/dev/null)" ]]; then
            continue
        fi
        (cd "${REPO_ROOT}" && git add -- "${_rel}/") || \
            warn "git add ${_rel}/ failed"
    done < <(find "${REPO_ROOT}" -maxdepth 3 -mindepth 2 -type d -regextype posix-extended \
                -regex "${REPO_ROOT}/(vsi/)?[a-z][a-z0-9_]*/[0-9][0-9.]*" -print0 2>/dev/null)

    if [[ "${COMMIT}" -eq 1 ]]; then
        # Idempotent: if nothing's staged and HEAD already has the
        # release commit, skip the commit step (re-run after a prior
        # --apply --commit). Otherwise commit normally.
        if (cd "${REPO_ROOT}" && git diff --cached --quiet) && \
           (cd "${REPO_ROOT}" && git log -1 --pretty=%B 2>/dev/null) | \
                grep -qE "^chore\(release\): cut ${release_version//./\\.}\b"; then
            log "Release commit for ${release_version} already on HEAD — skipping commit."
        else
            log "Committing release artefacts to ${branch}"
            (cd "${REPO_ROOT}" && \
                git commit -m "chore(release): cut ${release_version} — frozen snapshots + mkdocs nav") || \
                die "Failed to commit release artefacts."
            log ""
            log "✓ Release branch ${branch} committed."
        fi

        # Push the release branch — no tag. The tag is made by
        # `git flow release finish` on main when the release branch
        # merges in, not on the release branch itself.
        phase "Pushing release branch to origin"
        log ""
        if ! (cd "${REPO_ROOT}" && git push origin "${branch}"); then
            die "git push origin ${branch} failed."
        fi
        log "✓ Pushed ${branch} to origin."
        log ""

        # mike deploy + set-default (sequential, blocking). mike treats
        # the version as a string; no git tag required.
        if ! deploy_versioned_docs "${release_version}"; then
            log ""
            log "Release branch ${branch} is committed and pushed; its documentation is NOT deployed."
            log "Retry the deploy with the commands above, then: git flow release finish ${release_version}"
            die "Documentation deploy for ${release_version} failed."
        fi
        log ""
        log "Next step (git-flow):"
        log "    git flow release finish ${release_version}"
        log "  (merges ${branch} → main, tags ${release_version} on main, merges back to develop)"
    else
        log ""
        log "Release branch ${branch} created with all release artefacts staged."
        log "Nothing committed (no --commit flag). Review with:"
        log "    git status"
        log "    git diff --cached"
        log ""
        log "When ready:"
        log "    ./release.sh --apply --release-version ${release_version} --commit"
        log "  or commit manually:"
        log "    git commit -m 'chore(release): cut ${release_version}'"
        log "    git push origin ${branch}"
        log ""
        log "After --commit (or manual push), finish via git-flow:"
        log "    git flow release finish ${release_version}"
        log "  (tags ${release_version} on main and merges back to develop)"
    fi
}

# Auto-detect next release version from (in order of precedence):
#   1. --release-version pin from the caller
#   2. Current branch name when on release/X.Y.Z (honours the operator
#      having already cut the release branch; avoids the stale-tag
#      footgun where a leftover X.Y.Z tag from an aborted prior cycle
#      makes the next-minor bump suggest X.(Y+1).0 instead of X.Y.Z)
#   3. Bump the minor segment of the last release tag (0.20.0 → 0.21.0).
# Point releases (0.20.0 → 0.20.1) require --release-version.
auto_detect_release_version() {
    [[ -n "${RELEASE_VERSION}" ]] && return 0
    local current_branch
    current_branch="$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
    if [[ "${current_branch}" =~ ^release/([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
        RELEASE_VERSION="${BASH_REMATCH[1]}"
        RELEASE_VERSION_AUTO=1
        return 0
    fi
    local last_tag
    last_tag="$(git -C "${REPO_ROOT}" describe --tags --abbrev=0 2>/dev/null || true)"
    if [[ "${last_tag}" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
        local maj="${BASH_REMATCH[1]}"
        local min="${BASH_REMATCH[2]}"
        RELEASE_VERSION="${maj}.$((min + 1)).0"
        RELEASE_VERSION_AUTO=1
    fi
}
RELEASE_VERSION_AUTO=0
auto_detect_release_version


# ----------------------------------------------------------------------------
# versions_released.yaml updater
# ----------------------------------------------------------------------------
#
# Rewrites the `components:` map so each bumped component points at its
# newly-released version. New components (not previously listed) are
# appended in alphabetic order. Lines outside the components: block are
# preserved verbatim.

update_versions_released() {
    local manifest="${REPO_ROOT}/versions_released.yaml"
    if [[ ! -f "${manifest}" ]]; then
        warn "versions_released.yaml not found — skipping manifest update."
        return 1
    fi
    if [[ ${#BUMPED_COMPONENTS[@]} -eq 0 ]]; then
        return 0
    fi
    python3 - "${manifest}" "${BUMPED_COMPONENTS[@]}" <<'PYEOF' || return 1
import re, sys
manifest_path = sys.argv[1]
bumps = dict(arg.split(":", 1) for arg in sys.argv[2:])

with open(manifest_path) as f:
    lines = f.readlines()

# Locate `components:` block.
start = None
for i, line in enumerate(lines):
    if re.match(r'^components:\s*$', line):
        start = i + 1
        break
if start is None:
    sys.stderr.write("versions_released.yaml: missing 'components:' block\n")
    sys.exit(1)

end = len(lines)
for i in range(start, len(lines)):
    line = lines[i]
    if line.strip() == "":
        continue
    if not (line.startswith("  ") or line.startswith("\t")):
        end = i
        break

# Parse existing entries, preserve leading comments / blank lines.
entry_re = re.compile(r'^(\s+)([A-Za-z][\w/]*):\s*(\S+)\s*$')
existing = {}
for i in range(start, end):
    m = entry_re.match(lines[i])
    if m:
        existing[m.group(2)] = (m.group(1), i)

# Strip any stale "<comp>: current" entries — versions_released.yaml is
# the released-cohort manifest, so by definition no component should pin
# to `current`. A `<comp>: current` entry is leftover
# placeholder state from before the component's first release.
stale_current = [
    (comp, idx) for comp, (indent, idx) in existing.items()
    if lines[idx].rstrip().endswith(": current")
]
# Remove from highest idx down so earlier indices stay valid.
for comp, idx in sorted(stale_current, key=lambda t: -t[1]):
    del lines[idx]
    del existing[comp]
    end -= 1
    # Shift subsequent indices in `existing` down by 1.
    existing = {
        c: (i, (j - 1 if j > idx else j))
        for c, (i, j) in existing.items()
    }

# Apply bumps to existing entries; collect components new to the map.
new_components = []
for comp, version in bumps.items():
    if comp in existing:
        indent, idx = existing[comp]
        lines[idx] = f"{indent}{comp}: {version}\n"
    else:
        new_components.append((comp, version))

# Append new components alphabetically just before the end of the block.
if new_components:
    indent = "  "
    for i in range(start, end):
        m = entry_re.match(lines[i])
        if m:
            indent = m.group(1)
            break
    insertion = [f"{indent}{c}: {v}\n" for c, v in sorted(new_components)]
    lines[end:end] = insertion

with open(manifest_path, "w") as f:
    f.writelines(lines)
PYEOF
}

# ----------------------------------------------------------------------------
# Release notes skeleton generator
# ----------------------------------------------------------------------------
#
# Drops a docs/releases/<release>.md skeleton listing the bumped components.
# Idempotent: if the file already exists it's left untouched (the operator
# may have hand-written prose already).

generate_release_notes_skeleton() {
    local release_version="$1"
    local notes_dir="${REPO_ROOT}/docs/releases"
    local notes_file="${notes_dir}/${release_version}.md"
    mkdir -p "${notes_dir}"
    if [[ -f "${notes_file}" ]]; then
        log "  Release notes already exist: docs/releases/${release_version}.md (preserving)"
        return 0
    fi
    {
        echo "# RDK HALIF AIDL ${release_version} Release Notes"
        echo ""
        echo "Release date: TBD"
        echo ""
        echo "Base comparison: \`${SINCE_REF}...${release_version}\`"
        echo ""
        echo "## Headline"
        echo ""
        echo "<!-- One paragraph: what's the headline change for this cohort? -->"
        echo ""
        echo "## Component bumps"
        echo ""
        echo "| Component | From | To | Class | Why |"
        echo "| --- | --- | --- | --- | --- |"
        for entry in "${BUMPED_COMPONENTS[@]}"; do
            local comp="${entry%%:*}"
            local version="${entry##*:}"
            _notes_bump_row "${comp}" "$(discover_current_version "${comp}")" "${version}" \
                "${PIN_CLASS[$comp]:-}" "${PIN_REASON[$comp]:-}"
        done
        echo ""
        echo "## Highlights"
        echo ""
        echo "<!-- Hand-edit the prose. Use the git log on the release branch as source material:"
        echo "        git log --first-parent --pretty='- %s' ${SINCE_REF}..HEAD"
        echo "-->"
        echo ""
        echo "## Upgrade Guide"
        echo ""
        echo "<!-- Hand-edit. -->"
    } > "${notes_file}"
    log "  Generated skeleton: docs/releases/${release_version}.md"
}

# ----------------------------------------------------------------------------
# CHANGELOG.md regenerator (#580)
# ----------------------------------------------------------------------------
#
# Prepends a new "#### [X.Y.Z](compare-url)" section to CHANGELOG.md
# containing every first-parent commit since SINCE_REF. Subject lines
# are formatted to match the existing auto-changelog style. The PR
# reference is extracted from the trailing "(#NNN)" pattern in the
# commit subject.
#
# Idempotent: if a section for this release_version is already present,
# the function leaves the file untouched (the operator may have hand-
# edited the prose).

# One "- <title> [`#N`](url)" line per first-parent commit in <range>. A PR
# merge commit ("Merge pull request #N from ...") is listed by the PR title,
# the first line of its body (#1082); other merges of branches and tags are
# skipped. A plain commit is listed by its subject, linked to the PR in a
# trailing "(#N)" when it has one.
changelog_entries() {
    local range="$1" repo="$2" sha subject title pr
    local _merge_regex='^Merge pull request #([0-9]+) ' _pr_regex='\(#([0-9]+)\)[[:space:]]*$'
    git -C "${REPO_ROOT}" log --first-parent --format='%H%x09%s' "${range}" \
        | while IFS=$'\t' read -r sha subject; do
            pr=""
            if [[ "${subject}" =~ $_merge_regex ]]; then
                pr="${BASH_REMATCH[1]}"
                # awk reads the whole body: a reader that quits early would kill git log
                # with SIGPIPE on a long body, and pipefail would abort the release.
                title="$(git -C "${REPO_ROOT}" log -1 --format=%b "${sha}" | awk 'NF && !seen { print; seen = 1 }')"
                subject="${title:-${subject}}"
            elif [[ "${subject}" =~ ^Merge\ (branch|tag|remote-tracking\ branch)\  ]]; then
                continue
            elif [[ "${subject}" =~ $_pr_regex ]]; then
                pr="${BASH_REMATCH[1]}"
            fi
            if [[ -n "${pr}" ]]; then
                echo "- ${subject} [\`#${pr}\`](https://github.com/${repo}/pull/${pr})"
            else
                echo "- ${subject}"
            fi
        done
}

regenerate_changelog() {
    local release_version="$1"
    local changelog="${REPO_ROOT}/CHANGELOG.md"
    if [[ ! -f "${changelog}" ]]; then
        warn "CHANGELOG.md not found — skipping."
        return 0
    fi

    if grep -qF "[${release_version}]" "${changelog}"; then
        log "  CHANGELOG.md already has a section for ${release_version} — preserving."
        return 0
    fi

    local gh_owner_repo="${GH_REPO:-rdkcentral/rdk-halif-aidl}"
    local compare_url="https://github.com/${gh_owner_repo}/compare/${SINCE_REF}...${release_version}"

    # Build the new section in a tempfile to keep the python prepend logic
    # simple.
    local tmp_section
    tmp_section="$(mktemp)"
    {
        echo ""
        echo "#### [${release_version}](${compare_url})"
        echo ""
        changelog_entries "${SINCE_REF}..HEAD" "${gh_owner_repo}"
        echo ""
    } > "${tmp_section}"

    # Prepend the new section after the existing intro lines (before the
    # first "####" entry, or at the end of the file if no entries exist).
    python3 - "${changelog}" "${tmp_section}" <<'PYEOF' || { rm -f "${tmp_section}"; return 1; }
import sys
changelog_path, section_path = sys.argv[1:3]
with open(changelog_path) as f:
    existing = f.read()
with open(section_path) as f:
    new_section = f.read()
# Insert the new section before the first `#### ` heading. If none exists,
# append to end (intro-only file).
idx = existing.find("\n#### ")
if idx == -1:
    out = existing.rstrip() + "\n" + new_section
else:
    out = existing[:idx + 1] + new_section + existing[idx + 1:]
with open(changelog_path, "w") as f:
    f.write(out)
PYEOF
    rm -f "${tmp_section}"
    log "  CHANGELOG.md: prepended ${release_version} section"
}

# ----------------------------------------------------------------------------
# Doc + build-config version-ref audit (#581 / #582)
# ----------------------------------------------------------------------------
#
# Surfaces every version-shaped string ("0.X.Y.Z") found in:
#   - <comp>/current/docs/*.md           (#581)
#   - <comp>/current/CMakeLists.txt      (#582; legacy files only)
#   - <comp>/current/interface.yaml      (#582)
#   - <comp>/current/hfp-*.yaml          (#582)
#   - <comp>/current/mkdocs.yml          (#582)
#
# These are NOT auto-rewritten — most are intentional historical /
# migration / changelog refs that would be corrupted by a blind sed.
# Instead, the audit prints each hit so the operator can review.

audit_version_refs() {
    local hits=0
    local found=()
    local file
    while IFS= read -r -d '' file; do
        local matches
        matches="$(grep -nE '\b0\.[0-9]+\.[0-9]+\.[0-9]+\b' "${file}" 2>/dev/null || true)"
        [[ -z "${matches}" ]] || found+=("${file}|${matches}")
    # Every depth (vsi/<comp>/current/, sensor/current/docs/<sub>/), tracked
    # or new, but never build/ or out/ (gitignored).
    done < <(git -C "${REPO_ROOT}" ls-files -z --cached --others --exclude-standard -- \
        '*/current/docs/*.md' '*/current/*CMakeLists.txt' '*/current/*interface.yaml' \
        '*/current/*hfp-*.yaml' '*/current/*mkdocs.yml' \
        | sort -zu | sed -z "s|^|${REPO_ROOT}/|")

    [[ ${#found[@]} -eq 0 ]] && return 0

    # One row per hit: where, which version(s), a short excerpt around the
    # first, and the likely kind - a changelog row is history, 0.0.0.0 is a
    # CEC physical address - so only the "check" rows need reading.
    log ""
    local _rows=() _f _rest _line _n _txt
    for entry in "${found[@]}"; do
        _f="${entry%%|*}"; _f="${_f#${REPO_ROOT}/}"
        _rest="${entry#*|}"
        while IFS= read -r _line; do
            [[ -n "${_line}" ]] || continue
            _n="${_line%%:*}"; _txt="${_line#*:}"
            _rows+=("${_f}"$'\t'"${_n}"$'\t'"${_txt}")
        done <<< "${_rest}"
    done
    printf '%s\n' "${_rows[@]}" | python3 -c '
import re, sys
ver = re.compile(r"\b0\.[0-9]+\.[0-9]+\.[0-9]+\b")
rows = []
for raw in sys.stdin.read().splitlines():
    f, n, txt = raw.split("\t", 2)
    vs = list(dict.fromkeys(ver.findall(txt)))
    if vs == ["0.0.0.0"]:
        kind = "address"
    elif txt.lstrip().startswith("|"):
        kind = "history"
    else:
        kind = "check"
    m = ver.search(txt)
    a = max(0, m.start() - 30)
    ex = re.sub(r"\s+", " ", txt[a:a + 80]).strip()
    ex = ("…" if a else "") + ex + ("…" if a + 80 < len(txt) else "")
    rows.append((f, n, ", ".join(vs), kind, ex))
checks = sum(1 for r in rows if r[3] == "check")
print("ℹ️  Version strings in current/ docs and build files: %d hit(s), %d to check (review only, not rewritten)" % (len(rows), checks))
print()
w = [max(len(r[i]) for r in rows + [("File", "Line", "Version", "Kind", "")]) for i in range(4)]
fmt = "  %%-%ds  %%%ds  %%-%ds  %%-%ds  %%s" % tuple(w)
print(fmt % ("File", "Line", "Version", "Kind", "Excerpt"))
print(fmt % ("-" * 4, "-" * 4, "-" * 7, "-" * 4, "-" * 7))
for r in sorted(rows, key=lambda r: (r[3] != "check", r[0], int(r[1]))):
    print(fmt % r)
' | while IFS= read -r _line; do log "${_line}"; done
}

MODE="PLAN (read-only — what the staged plan would do)"
[[ "${APPLY}"   -eq 1 ]] && MODE="APPLY (writes + release branch; tag made by git-flow release finish)"
[[ "${DRY_RUN}" -eq 1 ]] && MODE="DRY-RUN (preview only — same as bare ./release.sh)"
[[ "${CHECK_MODE}" -eq 1 ]] && MODE="CHECK (detected-changes preview, bypasses plan)"
[[ "${AUDIT}" -eq 1 ]] && MODE="AUDIT (read-only — structural change-class audit, all components)"

phase "Computing per-component version bumps..."
log ""
log "Release version scan"
log "  Mode: ${MODE}"
log "  Base ref: ${SINCE_REF}"
log "  Range: ${SINCE_REF}..HEAD"
if [[ -n "${RELEASE_VERSION}" ]]; then
    if [[ "${RELEASE_VERSION_AUTO}" -eq 1 ]]; then
        log "  Release version: ${RELEASE_VERSION} (auto-detected; override with --release-version)"
    else
        log "  Release version: ${RELEASE_VERSION}"
    fi
fi
if [[ "${ENABLE_GH_LABELS}" -eq 1 ]]; then
    log "  Labels: GitHub PR labels enabled (${GH_REPO})"
else
    log "  Labels: heuristic only"
fi
log ""

# Map internal bump tokens to operator-readable change classes.
bump_label() {
    case "$1" in
        generation) echo "Major" ;;
        minor)      echo "Minor" ;;
        patch)      echo "Bugfix" ;;
        pinned)     echo "Pinned" ;;
        confirmed)  echo "Confirmed" ;;
        none)       echo "-" ;;
        *)          echo "$1" ;;
    esac
}

# Buffer table rows — printed at the END of the report (after all
# diagnostic blocks) so the final-decision table is the last thing
# the operator sees.
TABLE_ROWS=()
TABLE_ROWS+=("$(printf "%-24s %-10s %-10s %-18s %-8s %s" "Module" "Current" "Next" "Bump" "Planned" "Status")")
TABLE_ROWS+=("$(printf "%-24s %-10s %-10s %-18s %-8s %s" "------" "-------" "----" "----" "-------" "------")")

changed_count=0
error_count=0
BUMPED_COMPONENTS=()
declare -A METADATA_DRIFT=()  # comp -> "metadata_says|discovered_truth"


# ----------------------------------------------------------------------------
# --audit: structural change-class audit (#633 / #568)
# ----------------------------------------------------------------------------
#
# Cross-checks THREE independent signals for EVERY component — not just the
# ones touched since the base ref:
#
#   structural  what the AIDL actually changed: the binder toolchain's
#               dump-surface/diff-surface (linux_binder_idl#27) classifies
#               last-frozen vs current/ as breaking / major / none (the
#               tool's literal classes: `breaking` displays as major,
#               `major` means additive and displays as minor).
#               A surface-identical pair whose .aidl sources still differ
#               is doc-only (comment/doc edits are stripped from dumps).
#   label       the change class the PR labels imply (same detector the
#               release run uses; none when untouched in the window).
#   declared    metadata.yaml's version field (written by release.sh at the cut).
#
# Gate table (era 0): structural breaking => major bump, additive =>
# minor, surface-identical respin => bugfix, identical => none. Era >= 1
# components must never
# classify breaking (standard AIDL discipline) — that row hard-fails
# regardless of labels. Any disagreement flags the row, and flags
# produce a non-zero exit (strict is the only mode, #714) so tagging
# is gated on a clean audit.
# Runs the structural audit over the given components (all buildable
# components when none are given). Strict is the only mode: returns
# non-zero when any row is flagged or errors. (#714)
run_structural_audit() {
    local _audit_targets=("$@")
    [[ ${#_audit_targets[@]} -gt 0 ]] || _audit_targets=("${COMPONENTS[@]}")
    _audit_toolchain="${BINDER_TOOLCHAIN_ROOT:-${REPO_ROOT}/build-tools/linux_binder_idl}"
    _audit_ops="${_audit_toolchain}/host/aidl_ops.py"
    [[ -f "${_audit_ops}" ]] \
        || die "aidl_ops.py not found at ${_audit_ops} — clone the pinned toolchain first (./build_binder.sh)."
    [[ -f "${_audit_toolchain}/host/aidl_surface.py" ]] \
        || die "toolchain at ${_audit_toolchain} predates dump-surface/diff-surface — needs linux_binder_idl >= 2.6.0 (the binder_sdk.version pin); re-run ./build_binder.sh."

    log ""
    phase "Structural change-class audit — ${#_audit_targets[@]} component(s)"
    log ""

    _audit_tmp="$(mktemp -d)"
    trap 'rm -rf "${_audit_tmp}"' EXIT

    # Map a diff-surface class (+ source-hash state) to the bump token the
    # rest of release.sh speaks (generation/minor/patch/none).
    _audit_structural_bump() {
        local klass="$1" hash_state="$2"
        case "${klass}" in
            breaking) echo "generation" ;;
            major)    echo "minor" ;;
            none)     [[ "${hash_state}" == "CHANGED" ]] && echo "patch" || echo "none" ;;
            *)        echo "" ;;
        esac
    }

    # Human-readable class for the table — field words, matching the
    # label scheme (#712): major = breaking, minor = additive,
    # bugfix = surface-identical respin.
    # "To resolve" commands for a label/code disagreement: each fix the
    # operator can pick, with the PRs and versions filled in.
    _audit_label_hints() {
        local comp="$1" label="$2" code="$3" code_next="$4"
        local -A rank=([none]=0 [patch]=1 [minor]=2 [generation]=3)
        local -A name=([none]="documentation" [patch]="documentation" [minor]="Minor Change" [generation]="Major Change")
        local repo="${GH_REPO:-rdkcentral/rdk-halif-aidl}"
        _pr_links() {   # " 1 2 2" -> "#1, #2" as links
            local pr out=""
            for pr in $(tr ' ' '\n' <<<"$1" | grep . | sort -un); do
                out="${out:+${out}, }$(_link "https://github.com/${repo}/pull/${pr}" "#${pr}")"
            done
            printf '%s' "${out}"
        }
        local set_by defaulted inherited
        set_by="$(_pr_links "${COMP_LABEL_PRS[${comp}:${label}]:-}")"
        defaulted="$(_pr_links "${COMP_LABEL_PRS[${comp}:default]:-}")"
        inherited="$(grep -oE '^subsume: [^ ]+' <<<"${COMP_REASONS[$comp]:-}" | awk '{print $2}' | sort -u | paste -sd, - | sed 's/,/, /g')"
        local lc cc
        lc="$(_audit_class_display "${label}")"; cc="$(_audit_class_display "${code}")"
        if (( rank[$label] > rank[$code] )); then
            echo "The hints say ${lc}; the compiler says ${cc}, and ${cc} (${code_next}) is what is released."
            echo "  • if behaviour changed behind the static API, confirm it, saying what changed:"
            echo "      ./release.sh stage all ${comp} --confirm ${lc} \"<what behaviour changed>\""
            [[ -n "${set_by}" ]] && echo "  • otherwise the '${name[$label]}' label on ${set_by} over-states it; correct it (and the Interface Effect)"
            [[ -n "${inherited}" ]] && echo "  • the level is also inherited from ${inherited}, which it imports"
        else
            local touched
            touched="$(_pr_links "${COMP_LABEL_PRS[${comp}:patch]:-} ${COMP_LABEL_PRS[${comp}:minor]:-} ${COMP_LABEL_PRS[${comp}:generation]:-} ${COMP_LABEL_PRS[${comp}:default]:-}")"
            echo "The compiler says ${cc} (${code_next}), which is released; the hints say ${lc}."
            echo "  Correct the hint on the PR that made the change${touched:+ (one of ${touched})}: label '${name[$code]}', Interface Effect ${cc}."
        fi
        return 0   # a trailing false [[ ]] above would fail the caller under set -e
    }

    _bump_rank() {
        case "$1" in generation) echo 3 ;; minor) echo 2 ;; patch) echo 1 ;; *) echo 0 ;; esac
    }

    _audit_class_display() {
        case "$1" in
            generation) echo "major" ;;
            minor)      echo "minor" ;;
            patch)      echo "bugfix" ;;
            none)       echo "none" ;;
            *)          echo "$1" ;;
        esac
    }

    AUDIT_ROWS=()
    AUDIT_ROWS+=("$(printf "%-24s %-10s %-11s %-11s %-10s %-10s %s" \
        "Component" "Frozen" "Compiler" "Label" "Expected" "Declared" "Status")")
    AUDIT_ROWS+=("$(printf "%-24s %-10s %-11s %-11s %-10s %-10s %s" \
        "---------" "------" "--------" "-----" "--------" "--------" "------")")
    AUDIT_DETAIL=()          # buffered per-component diff detail blocks
    DOUBT_ROWS=()            # label/code disagreements, settled or not

    # PR numbers -> "#1, #2": the plain text (for column width) and the
    # same text with each number a clickable link.
    _doubt_prs() {
        local repo="${GH_REPO:-rdkcentral/rdk-halif-aidl}" pr plain="" linked=""
        for pr in $(tr ' ' '\n' <<<"$1" | grep . | sort -un); do
            plain="${plain:+${plain}, }#${pr}"
            linked="${linked:+${linked}, }$(_link "https://github.com/${repo}/pull/${pr}" "#${pr}")"
        done
        printf '%s\t%s' "${plain:--}" "${linked:--}"
    }
    _audit_flagged=0
    _audit_errors=0

    for comp in $(printf '%s\n' "${_audit_targets[@]}" | sort); do
        if ! is_buildable_component "${comp}"; then
            AUDIT_ROWS+=("$(printf "%-24s %-10s %-11s %-11s %-10s %-10s %s" \
                "${comp}" "-" "-" "-" "-" "-" "skipped (not buildable)")")
            continue
        fi

        _meta_ver="$(awk -F': *' '$1=="version"{print $2; exit}' "${REPO_ROOT}/${comp}/metadata.yaml" 2>/dev/null)"
        _prev="$(discover_current_version "${comp}")"

        if [[ -z "${_prev}" ]]; then
            AUDIT_ROWS+=("$(printf "%-24s %-10s %-11s %-11s %-10s %-10s %s" \
                "${comp}" "(none)" "initial" "-" "-" "${_meta_ver:--}" "ok (no released baseline)")")
            continue
        fi

        if [[ ! -d "${REPO_ROOT}/${comp}/${_prev}" ]]; then
            AUDIT_ROWS+=("$(printf "%-24s %-10s %-11s %-11s %-10s %-10s %s" \
                "${comp}" "${_prev}" "?" "-" "-" "${_meta_ver:--}" "⚠️ frozen snapshot dir missing from worktree")")
            _audit_errors=$((_audit_errors + 1))
            continue
        fi

        # Dump both surfaces; classify. Tool exit != 0 is an audit error,
        # not a classification.
        _prev_dump="${_audit_tmp}/${comp//\//_}.prev"
        _curr_dump="${_audit_tmp}/${comp//\//_}.curr"
        if ! python3 "${_audit_ops}" dump-surface "${REPO_ROOT}/${comp}/${_prev}" --out "${_prev_dump}" 2>"${_audit_tmp}/err" \
        || ! python3 "${_audit_ops}" dump-surface "${REPO_ROOT}/${comp}/current" --out "${_curr_dump}" 2>>"${_audit_tmp}/err"; then
            AUDIT_ROWS+=("$(printf "%-24s %-10s %-11s %-11s %-10s %-10s %s" \
                "${comp}" "${_prev}" "?" "-" "-" "${_meta_ver:--}" "⚠️ dump-surface failed: $(head -1 "${_audit_tmp}/err")")")
            _audit_errors=$((_audit_errors + 1))
            continue
        fi
        _diff_out="$(python3 "${_audit_ops}" diff-surface "${_prev_dump}" "${_curr_dump}" 2>"${_audit_tmp}/err")" || {
            AUDIT_ROWS+=("$(printf "%-24s %-10s %-11s %-11s %-10s %-10s %s" \
                "${comp}" "${_prev}" "?" "-" "-" "${_meta_ver:--}" "⚠️ diff-surface failed: $(head -1 "${_audit_tmp}/err")")")
            _audit_errors=$((_audit_errors + 1))
            continue
        }
        _class="$(head -1 <<<"${_diff_out}")"
        _class="${_class#class: }"
        _detail="$(tail -n +2 <<<"${_diff_out}")"

        _hash_state="$(aidl_hash_status "${comp}")"
        _structural="$(_audit_structural_bump "${_class}" "${_hash_state}")"
        [[ -n "${_structural}" ]] || {
            AUDIT_ROWS+=("$(printf "%-24s %-10s %-11s %-11s %-10s %-10s %s" \
                "${comp}" "${_prev}" "${_class}" "-" "-" "${_meta_ver:--}" "⚠️ unknown diff class '${_class}'")")
            _audit_errors=$((_audit_errors + 1))
            continue
        }

        # Label-implied bump from the same detector state the release run
        # uses (highest severity wins). A hint, like the Interface Effect.
        _label="none"
        [[ "${COMP_DOC[$comp]:-0}"      -eq 1 ]] && _label="patch"
        [[ "${COMP_NON_DOC[$comp]:-0}"  -eq 1 ]] && _label="minor"
        [[ "${COMP_BREAKING[$comp]:-0}" -eq 1 ]] && _label="generation"

        # The compiler decides the class (#875): aidl --checkapi for the
        # wire, the regenerated C++ headers for the source, including the
        # types used from other components. The parser's class stays as
        # evidence and stands in only when the compiler could not check.
        compat_check "${comp}" "${_prev}"
        _code="${COMP_RECOMMENDED[$comp]:-${_structural}}"
        _era="${_prev%%.*}"
        _expected="-"
        _code_next="-"
        if [[ "${_prev}" =~ ^0\. || "${_prev}" =~ ^1\.0\.[0-9]+\.0$ ]]; then
            compute_next_versions "${_prev}" "${_code}"
            _code_next="${NEXT_VERSION}"
            _expected="${_code_next}"
        fi

        _flags=()
        _notes=()
        _hints=()
        [[ -n "${COMP_RECOMMENDED[$comp]}" ]] || _notes+=("${COMP_COMPAT_EVIDENCE[$comp]:-compiler: could not check} — parser class used")
        if [[ "${_era}" =~ ^[0-9]+$ ]] && (( _era >= 1 )) && [[ "${_code}" == "generation" ]]; then
            _flags+=("era ${_era} forbids breaking changes — new component required")
        fi
        # A label that disagrees with the compiler is a doubt, not a failure:
        # the release takes the compiler's class unless the operator confirms
        # a higher one for a behaviour change the static API does not show.
        # Nothing to release (AIDL bytes unchanged) is no doubt at all.
        _doubt=""
        if [[ "${_code}" != "${_label}" && ! ( "${_code}" == "none" && "${_hash_state}" == "unchanged" ) ]]; then
            _doubt="label says $(_audit_class_display "${_label}"), compiler says $(_audit_class_display "${_code}")"
        fi

        # Operator pin (`stage all <comp> --version X`) or confirmed class
        # (`--confirm major "<reason>"`): accepted at or above the compiler's
        # class, never below it.
        _pin="${PIN_VERSIONS[$comp]:-}"
        _pin_note="pinned to ${_pin} by stage --version"
        _pin_recovered=0
        if [[ -z "${_pin}" && -n "${PIN_CLASS[$comp]:-}" && ( "${_prev}" =~ ^0\. || "${_prev}" =~ ^1\.0\.[0-9]+\.0$ ) ]]; then
            compute_next_versions "${_prev}" "${PIN_CLASS[$comp]}"
            _pin="${NEXT_VERSION}"
            _pin_note="confirmed $(_bump_class "${PIN_CLASS[$comp]}") (${_pin}): ${PIN_REASON[$comp]:-}"
        fi
        # A version an earlier `stage` run wrote: metadata.yaml moved off the
        # released version, with a <comp>/<version>/ snapshot beside it that
        # the last release tag does not hold (stage git-adds it, so test the
        # tag, not the index). It stands when it is the compiler's version, or
        # when the release notes record a confirmation and its reason.
        if [[ -z "${_pin}" && -n "${_meta_ver}" && "${_meta_ver}" != "${_prev}" \
              && -d "${REPO_ROOT}/${comp}/${_meta_ver}" \
              && ( -z "${_pin_baseline}" \
                   || -z "$(git -C "${REPO_ROOT}" ls-tree -d --name-only "${_pin_baseline}" -- "${comp}/${_meta_ver}")" ) ]]; then
            _pin="${_meta_ver}"
            _pin_recovered=1
            _pin_note="staged at ${_pin} by an earlier stage run"
            local _confirmed
            local _nf
            _confirmed=""
            for _nf in "${REPO_ROOT}"/docs/releases/*.md; do
                _confirmed="$(_notes_confirmed "${comp}" "${_pin}" "${_nf}")"
                [[ -n "${_confirmed}" ]] && break
            done
            if [[ -n "${_confirmed}" ]]; then
                _pin_note="${_confirmed/:/ (${_pin}):}"
                _pin_recovered=2
            fi
        fi
        _code_class="$(_audit_class_display "${_code}")"
        if [[ -n "${_pin}" && "${_code_next}" != "-" ]]; then
            if [[ "${_pin_recovered}" -eq 1 && "${_pin}" != "${_code_next}" ]]; then
                _flags+=("staged at ${_pin} by an earlier run; the compiler says ${_code_class} (${_code_next})")
                _hints+=("Re-stage at the compiler's version: ./release.sh drop ${comp} && ./release.sh stage ${comp}")
                _hints+=("or, if behaviour changed behind the static API: ./release.sh drop ${comp} && ./release.sh stage ${comp} --confirm <class> \"<what behaviour changed>\"")
            elif [[ "$(printf '%s\n%s\n' "${_pin}" "${_code_next}" | sort -V | head -1)" == "${_code_next}" ]]; then
                _notes+=("${_pin_note}")
                _expected="${_pin}"
                PIN_VERSIONS[$comp]="${_pin}"
                [[ "${_pin_recovered}" -gt 0 ]] && PIN_STAGED[$comp]="${_pin_recovered}"
            else
                if [[ -n "${PIN_CLASS[$comp]:-}" && -z "${PIN_VERSIONS[$comp]:-}" ]]; then
                    _flags+=("confirmed $(_bump_class "${PIN_CLASS[$comp]}") is below the compiler's ${_code_class}")
                else
                    _flags+=("pin ${_pin} is below the compiler's ${_code_class} (${_code_next})")
                fi
                if [[ -n "${PIN_VERSIONS[$comp]:-}${PIN_CLASS[$comp]:-}" && "${_meta_ver}" == "${_prev}" ]]; then
                    _hints+=("Drop the pin, the compiler's class stands: ./release.sh unpin ${comp}")
                else
                    _hints+=("Re-stage at the compiler's version: ./release.sh drop ${comp} && ./release.sh unpin ${comp} && ./release.sh stage ${comp}")
                fi
            fi
        fi
        [[ -n "${_doubt}" && ${#_flags[@]} -eq 0 && "${_expected}" == "${_code_next}" ]] \
            && _hints+=("$(_audit_label_hints "${comp}" "${_label}" "${_code}" "${_code_next}")")
        # metadata.yaml version is written by release.sh at the cut (#872):
        # before the cut it holds the last released version, after the cut
        # the computed next one. Either is valid; anything else is a hand edit.
        if [[ "${_expected}" != "-" && -n "${_meta_ver}" && "${_meta_ver}" != "${_expected}" && "${_pin_recovered}" -ne 1 ]]; then
            if [[ "${_meta_ver}" == "${_prev}" ]]; then
                [[ "${_code}" != "none" ]] && _notes+=("release.sh writes ${_expected} at the cut")
            else
                _flags+=("metadata.yaml says ${_meta_ver}: neither released ${_prev} nor next ${_expected} — hand edit")
                _hints+=("Set version: ${_prev} in ${comp}/metadata.yaml — release.sh writes ${_expected} at the cut.")
            fi
        fi

        _status="ok"
        if [[ ${#_flags[@]} -gt 0 ]]; then
            _status="⚠️ $(IFS='; '; echo "${_flags[*]}")"
            _audit_flagged=$((_audit_flagged + 1))
        elif [[ ${#_notes[@]} -gt 0 ]]; then
            _status="ok ($(IFS='; '; echo "${_notes[*]}"))"
        fi

        # Colour carries the review: the compiler's class by severity, the
        # label yellow where it disagrees, the version bold where it moves.
        _lbl_disp="$(_audit_class_display "${_label}")"
        _lbl_color="${_C_DIM}"
        [[ -n "${_doubt}" ]] && _lbl_color="${_C_YELLOW}${_C_BOLD}"
        _exp_color=""
        [[ "${_expected}" != "${_prev}" && "${_expected}" != "-" ]] && _exp_color="${_C_BOLD}"
        AUDIT_ROWS+=("$(printf "%-24s %-10s %s %s %s %-10s %s" \
            "${comp}" "${_prev}" \
            "$(_cell 11 "$(_class_color "${_code_class}")" "${_code_class}")" \
            "$(_cell 11 "${_lbl_color}" "${_lbl_disp}")" \
            "$(_cell 10 "${_exp_color}" "${_expected}")" \
            "${_meta_ver:--}" \
            "$(_cell 0 "$(_status_color "${_status}")" "${_status}")")")

        # A doubt stays visible after it is settled: its row says what the
        # hints claim (labels, Interface Effect), the PRs behind them, what
        # the compiler found, and the decision.
        if [[ -n "${_doubt}" ]]; then
            local _lc _by _prs _effects _pr _changes _decision
            _lc="$(_audit_class_display "${_label}")"
            if [[ "${_label}" == "none" ]]; then
                _prs="${COMP_LABEL_PRS[${comp}:default]:-}"
            else
                _prs="${COMP_LABEL_PRS[${comp}:${_label}]:-}"
            fi
            _by="$(_doubt_prs "${_prs}")"
            _effects=""
            for _pr in $(tr ' ' '\n' <<<"${_prs}" | grep . | sort -un); do
                load_pr_effect "${_pr}"
                [[ -n "${PR_EFFECT_CACHE[$_pr]:-}" ]] && _effects+="${PR_EFFECT_CACHE[$_pr]}"$'\n'
            done
            _effects="$(grep . <<<"${_effects}" | sort -u | paste -sd/ - || true)"
            _changes="$(grep -m1 . <<<"${COMP_COMPAT_EVIDENCE[$comp]:-}" | sed -E 's/^(wire|source [^:]*|inherited via [^:]*): //' | cut -c1-60 || true)"
            [[ -n "${_changes}" ]] || _changes="$(awk 'NF { n[$1]++ } END { for (k in n) { s = k; gsub(/_/, " ", s); printf "%s%d %s", sep, n[k], s; sep = ", " } }' <<<"${_detail}")"
            if [[ ${#_flags[@]} -gt 0 ]]; then
                _decision="blocked: see to resolve"
            elif [[ "${_expected}" != "${_code_next}" ]]; then
                _decision="${_pin_note}"
            elif [[ "$(_bump_rank "${_label}")" -gt "$(_bump_rank "${_code}")" ]]; then
                _decision="released at ${_code_class}; --confirm ${_lc} \"<why>\" if behaviour changed"
            else
                _decision="released at ${_code_class}; the label under-states it"
            fi
            DOUBT_ROWS+=("${comp}"$'\t'"${_code_class}"$'\t'"${_lc}"$'\t'"${_effects:--}"$'\t'"${_by}"$'\t'"${_changes:-AIDL source changed}"$'\t'"${_decision}")
        fi

        # Buffer diff detail for flagged and doubted rows (all rows under --verbose).
        if [[ -n "${COMP_COMPAT_EVIDENCE[$comp]:-}" && ( ${#_flags[@]} -gt 0 || -n "${_doubt}" || "${VERBOSE}" -eq 1 ) ]]; then
            read -r _w _s _i <<<"${COMP_COMPAT_SPLIT[$comp]:-? ? ?}"
            AUDIT_DETAIL+=("${comp} — compiler: wire ${_w}, source ${_s}, inherited ${_i}:"$'\n'"$(sed 's/^/  /' <<<"${COMP_COMPAT_EVIDENCE[$comp]}")")
        fi
        if [[ -n "${_detail}" && ( ${#_flags[@]} -gt 0 || -n "${_doubt}" || "${VERBOSE}" -eq 1 ) ]]; then
            AUDIT_DETAIL+=("${comp} — parser ($(_audit_class_display "${_structural}")):"$'\n'"${_detail}")
        fi
        if [[ ( ${#_flags[@]} -gt 0 || -n "${_doubt}" ) && -n "${COMP_REASONS[$comp]:-}" ]]; then
            AUDIT_DETAIL+=("${comp} — label derivation:"$'\n'"$(sed 's/^/  /' <<<"${COMP_REASONS[$comp]%$'\n'}")")
        fi
        if [[ ${#_hints[@]} -gt 0 ]]; then
            AUDIT_DETAIL+=("${_C_CYAN}${comp} — to resolve:${_C_RESET}"$'\n'"$(printf '%s\n' "${_hints[@]}" | sed 's/^/  /')")
        fi
    done

    for row in "${AUDIT_ROWS[@]}"; do
        log "  ${row}"
    done
    if [[ ${#DOUBT_ROWS[@]} -gt 0 ]]; then
        log ""
        phase "Doubts — the hints and the compiler disagree (${#DOUBT_ROWS[@]})"
        log ""
        # Width from the plain text; the link escapes print no characters.
        # Fields: comp, compiler, label, effect, PRs (plain), PRs (linked),
        # what the compiler found, decision.
        local _w=(9 8 5 6 11 13) _r _f
        for _r in "${DOUBT_ROWS[@]}"; do
            IFS=$'\t' read -r -a _f <<<"${_r}"
            (( ${#_f[0]} > _w[0] )) && _w[0]=${#_f[0]}
            (( ${#_f[1]} > _w[1] )) && _w[1]=${#_f[1]}
            (( ${#_f[2]} > _w[2] )) && _w[2]=${#_f[2]}
            (( ${#_f[3]} > _w[3] )) && _w[3]=${#_f[3]}
            (( ${#_f[4]} > _w[4] )) && _w[4]=${#_f[4]}
            (( ${#_f[6]} > _w[5] )) && _w[5]=${#_f[6]}
        done
        # Optional 9th..11th args colour the compiler, label and decision.
        _doubt_line() {
            local pad=$(( _w[4] - ${#5} ))
            log "$(printf "  %-${_w[0]}s  %s  %s  %-${_w[3]}s  %s%*s  %-${_w[5]}s  %s" "$1" \
                "$(_cell "${_w[1]}" "${9:-}" "$2")" "$(_cell "${_w[2]}" "${10:-}" "$3")" \
                "$4" "$6" "${pad}" "" "$7" "$(_cell 0 "${11:-}" "$8")")"
        }
        # Decision: blocked must be fixed (red), a confirm or label to
        # correct needs a human call (yellow), a recorded confirm is settled.
        _decision_color() {
            case "$1" in
                blocked*)                      printf '%s' "${_C_RED}${_C_BOLD}" ;;
                *--confirm*|*under-states*)    printf '%s' "${_C_YELLOW}${_C_BOLD}" ;;
                *)                             printf '%s' "${_C_GREEN}" ;;
            esac
        }
        _doubt_line "Component" "Compiler" "Label" "Effect" "Labelled by" "Labelled by" "Compiler found" "Decision" \
            "${_C_BOLD}" "${_C_BOLD}" "${_C_BOLD}"
        _doubt_line "---------" "--------" "-----" "------" "-----------" "-----------" "--------------" "--------" \
            "${_C_DIM}" "${_C_DIM}" "${_C_DIM}"
        for _r in "${DOUBT_ROWS[@]}"; do
            IFS=$'\t' read -r -a _f <<<"${_r}"
            _doubt_line "${_f[0]}" "${_f[1]}" "${_f[2]}" "${_f[3]}" "${_f[4]}" "${_f[5]}" "${_f[6]}" "${_f[7]}" \
                "$(_class_color "${_f[1]}")" "${_C_YELLOW}" "$(_decision_color "${_f[7]}")"
        done
        log ""
        log "  $(_cell 0 "${_C_RED}${_C_BOLD}" blocked): fix before the cut   $(_cell 0 "${_C_YELLOW}${_C_BOLD}" yellow): your call — confirm or correct the label   $(_cell 0 "${_C_GREEN}" green): settled"
    fi
    if [[ ${#AUDIT_DETAIL[@]} -gt 0 ]]; then
        log ""
        phase "Structural diff detail"
        for block in "${AUDIT_DETAIL[@]}"; do
            log ""
            while IFS= read -r line; do log "  ${line}"; done <<<"${block}"
        done
    fi

    log ""
    _audit_total=$((_audit_flagged + _audit_errors))
    if [[ "${_audit_total}" -eq 0 ]]; then
        log "✅ Audit clean — every version is the compiler's class, or a confirmation above it, and metadata.yaml agrees."
    else
        log "⚠️  Audit flagged ${_audit_flagged} mismatch(es) + ${_audit_errors} error(s) — see rows above."
    fi
    [[ "${_audit_total}" -eq 0 ]] || return 1
    return 0
}

if [[ "${AUDIT}" -eq 1 ]]; then
    run_structural_audit
    exit $?
fi

# ----------------------------------------------------------------------------
# --sync-labels: write the release's change classes back to the PRs (#875)
# ----------------------------------------------------------------------------
#
# Labels are hints until the release decides; afterwards they should record
# what was released. A component's released class goes to a PR when that PR
# is the only one that changed the component's AIDL since the last tag, or
# when the component's --confirm reason names it (#N). A PR takes the highest
# class attributed to it. Its label is raised to that, and lowered only when
# every component it changed is attributed to it — a PR sharing a component
# with others may own the higher class, so it is never lowered on a guess.
# The Interface Effect follows the label: each PR relabelled here is synced to
# the project at once, under the caller's gh login (#970).
# Each changed PR gets one comment listing its components' released classes.

_SYNC_LABEL=([3]="Major Change" [2]="Minor Change" [1]="documentation")
_sync_rank() {
    case "$1" in major) echo 3 ;; minor) echo 2 ;; bugfix) echo 1 ;; *) echo 0 ;; esac
}
_sync_verb() {   # want have all-owned labels -> raise | lower | keep
    local want="$1" have="$2" all="$3" labels="$4"
    if [[ "${want}" -gt "${have}" ]]; then echo raise
    # New Interface is the new-component marker as well as a Minor floor, and
    # CR always reads as Major; the label cleanup removes neither, so lowering
    # either would be undone by the next sync and retried on every run.
    elif [[ "${want}" -lt "${have}" && "${all}" -eq 1 ]] && ! grep -qxE 'New Interface|CR' <<<"${labels}"; then echo lower
    else echo keep
    fi
}
_sync_label_rank() {   # labels (newline-separated) -> rank of the class they carry
    local labels="$1"
    if grep -qxE 'Major Change|Breaking Change' <<<"${labels}"; then echo 3
    elif grep -qxE 'Minor Change|New Interface' <<<"${labels}"; then echo 2
    elif grep -qx 'documentation' <<<"${labels}"; then echo 1
    else echo 0
    fi
}

# The project's Interface Effect for one PR and its linked issues, from labels.
_sync_effect() {
    GH_TOKEN="${GH_TOKEN:-$(gh auth token)}" GITHUB_REPOSITORY="${GH_REPO}" \
        python3 "${REPO_ROOT}/scripts/project_interface_effect.py" sync-item --number "$1" --labels-win >/dev/null
}

run_sync_labels() {
    local base="${_pin_baseline}" release_version="${RELEASE_VERSION:-}"
    [[ -n "${base}" ]] || die "--sync-labels: no release tag to compare against."
    [[ "${ENABLE_GH_LABELS}" -eq 1 ]] || die "--sync-labels needs GitHub access (gh, not --no-gh)."
    if [[ -z "${release_version}" ]]; then
        release_version="$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD | sed -nE 's#^release/##p')"
    fi
    [[ -n "${release_version}" ]] || die "--sync-labels: run on release/X.Y.Z or pass --release-version."
    local marker="<!-- release.sh sync-labels ${release_version} -->"

    phase "Change-class labels from the ${release_version} cut (since ${base})"
    local -A PR_TOUCHED=() PR_OWNED=() PR_RANK=() PR_LINES=()
    local comp prev rel cls note line sha subject pr prs reason
    for comp in "${COMPONENTS[@]}"; do
        prev="$(discover_current_version "${comp}")"
        rel="$(awk -F': *' '$1=="version"{print $2; exit}' "${REPO_ROOT}/${comp}/metadata.yaml" 2>/dev/null)"
        [[ -n "${prev}" && -n "${rel}" && "${rel}" != "${prev}" ]] || continue
        cls="$(_bump_class "$(_version_bump "${prev}" "${rel}")")"
        prs=""
        while IFS=$'\t' read -r sha subject; do
            [[ -n "${sha}" ]] || continue
            pr="$(get_pr_for_commit "${sha}" "${subject}")"
            [[ -n "${pr}" ]] && prs+="${pr}"$'\n'
        done < <(git -C "${REPO_ROOT}" log --no-merges --format='%H%x09%s' "${base}..HEAD" \
                    -- ":(glob)${comp}/current/**/*.aidl")
        prs="$(grep . <<<"${prs}" | sort -un || true)"
        for pr in ${prs}; do PR_TOUCHED[$pr]+="${comp} "; done
        reason="${PIN_REASON[$comp]:-}"
        if [[ -z "${reason}" ]]; then
            reason="$(_notes_confirmed "${comp}" "${rel}" "${REPO_ROOT}/docs/releases/${release_version}.md" \
                | sed -E 's/^confirmed [a-z]+: //')"
        fi
        local owners=""
        if [[ -n "${reason}" ]]; then
            owners="$(grep -oE '#[0-9]+' <<<"${reason}" | tr -d '#' | sort -un || true)"
            note="${comp} ${prev} → ${rel}: ${cls}, confirmed — ${reason}"
        else
            note="${comp} ${prev} → ${rel}: ${cls}, the compiler's class"
        fi
        [[ -z "${owners}" && "$(grep -c . <<<"${prs}")" -eq 1 ]] && owners="${prs}"
        for pr in ${owners}; do
            PR_OWNED[$pr]+="${comp} "
            PR_LINES[$pr]+="- ${note}"$'\n'
            [[ "$(_sync_rank "${cls}")" -gt "${PR_RANK[$pr]:-0}" ]] && PR_RANK[$pr]="$(_sync_rank "${cls}")"
        done
    done

    local changed=0 have want labels verb c all sync_failed=""
    log ""
    log "$(printf "  %-6s %-14s %-14s %s" "PR" "Label now" "Released as" "Action")"
    log "$(printf "  %-6s %-14s %-14s %s" "--" "---------" "-----------" "------")"
    for pr in $(printf '%s\n' "${!PR_RANK[@]}" | sort -n); do
        labels="$(get_pr_labels "${pr}")"
        have="$(_sync_label_rank "${labels}")"
        want="${PR_RANK[$pr]}"
        all=1
        for c in ${PR_TOUCHED[$pr]}; do
            [[ " ${PR_OWNED[$pr]} " == *" ${c} "* ]] || all=0
        done
        verb="$(_sync_verb "${want}" "${have}" "${all}" "${labels}")"
        log "$(printf "  %-6s %-14s %-14s %s" "$(_link "https://github.com/${GH_REPO}/pull/${pr}" "#${pr}")" \
            "${_SYNC_LABEL[$have]:-none}" "${_SYNC_LABEL[$want]}" \
            "$(_cell 0 "$([[ "${verb}" == keep ]] && printf '%s' "${_C_DIM}" || printf '%s' "${_C_YELLOW}${_C_BOLD}")" "${verb}")")"
        if [[ "${verb}" == "keep" ]]; then
            # A label already right may still have a stale field, e.g. from a
            # sync that failed on an earlier run: syncing is idempotent.
            [[ "${SYNC_WRITE}" -eq 1 ]] && { _sync_effect "${pr}" || sync_failed+=" ${pr}"; }
            continue
        fi
        changed=$((changed + 1))
        [[ "${SYNC_WRITE}" -eq 1 ]] || continue
        local l
        for l in "Major Change" "Breaking Change" "Minor Change"; do
            [[ "${l}" != "${_SYNC_LABEL[$want]}" ]] && grep -qx "${l}" <<<"${labels}" \
                && gh api -X DELETE "repos/${GH_REPO}/issues/${pr}/labels/${l// /%20}" >/dev/null
        done
        gh api -X POST "repos/${GH_REPO}/issues/${pr}/labels" -f "labels[]=${_SYNC_LABEL[$want]}" >/dev/null \
            || { warn "#${pr}: could not set '${_SYNC_LABEL[$want]}'"; continue; }
        _sync_effect "${pr}" || sync_failed+=" ${pr}"
        if ! gh api --paginate "repos/${GH_REPO}/issues/${pr}/comments" --jq '.[].body' 2>/dev/null | grep -qF "${marker}"; then
            gh api "repos/${GH_REPO}/issues/${pr}/comments" -f body="${marker}
Release ${release_version} labels this pull request **${_SYNC_LABEL[$want]}**, the class its components were released at:

${PR_LINES[$pr]}
The AIDL compiler classifies each component at the cut (\`release.sh\`); a confirmed class is the release owner's override, with the reason given." >/dev/null \
                || warn "#${pr}: label set, comment failed"
        fi
    done
    log ""
    if [[ "${changed}" -eq 0 ]]; then
        log "✓ Every attributable PR's label already matches the release."
    elif [[ "${SYNC_WRITE}" -eq 1 ]]; then
        log "✓ ${changed} PR label(s) updated."
    else
        log "ℹ️  ${changed} PR label(s) to change. Apply with: ./release.sh --sync-labels --write"
    fi
    if [[ -n "${sync_failed}" ]]; then
        warn "Interface Effect sync failed for:${sync_failed// / #}"
        warn "Retry each with: GH_TOKEN=\"\${GH_TOKEN:-\$(gh auth token)}\" GITHUB_REPOSITORY=${GH_REPO} python3 scripts/project_interface_effect.py sync-item --number <PR> --labels-win"
        return 1
    fi
    return 0
}

if [[ "${SYNC_LABELS}" -eq 1 ]]; then
    run_sync_labels
    exit $?
fi

# Write and branch paths run the audit automatically (#714): the
# components being staged (DO_WRITES) or released (--apply/DO_BRANCH)
# must have agreeing structural class, labels and metadata BEFORE
# anything is written or branched. The full-repo sweep remains the
# standalone --audit; --no-audit (testing only) bypasses this gate.
if [[ ( "${DO_WRITES}" -eq 1 || "${DO_BRANCH}" -eq 1 ) && "${NO_AUDIT}" -ne 1 ]]; then
    # `stage all` picks its modules later, in the per-component loop, so on
    # a fresh tree PLAN_COMPONENTS is empty here. Audit everything it may
    # write instead: every touched module and every pinned one.
    declare -A _gate_set=()
    for _c in "${!PLAN_COMPONENTS[@]}"; do _gate_set[$_c]=1; done
    if [[ "${ACCEPT_ALL}" -eq 1 ]]; then
        for _c in "${!COMP_TOUCHED[@]}" "${!PIN_VERSIONS[@]}"; do _gate_set[$_c]=1; done
    fi
    _gate_targets=()
    for _c in $(printf '%s\n' "${!_gate_set[@]}" | sort); do
        is_buildable_component "${_c}" && _gate_targets+=("${_c}")
    done
    if [[ ${#_gate_targets[@]} -gt 0 ]] && ! run_structural_audit "${_gate_targets[@]}"; then
        die "structural audit failed for the staged component(s) — fix the label/metadata/AIDL disagreement before writing (full report: ./scripts/release.sh --audit; bypass for testing ONLY: --no-audit)."
    fi
fi

mapfile -t TOUCHED_COMPONENTS < <(printf '%s\n' "${!COMP_TOUCHED[@]}" | sort)
declare -A SKIPPED_NOT_BUILDABLE=()
for comp in "${TOUCHED_COMPONENTS[@]}"; do
    meta="${REPO_ROOT}/${comp}/metadata.yaml"
    if [[ ! -f "${meta}" ]]; then
        TABLE_ROWS+=("$(printf "%-24s %-10s %-10s %-18s %-8s %s" "${comp}" "-" "-" "-" "no" "metadata missing")")
        error_count=$((error_count + 1))
        continue
    fi

    # Non-buildable components (no current/interface.yaml — broadcast,
    # ffv, r4ce, …) get a one-line "skipped" row and are excluded from
    # bumping/snapshotting. They re-enter as soon as interface.yaml is
    # added. Reason text is sourced from metadata.yaml notes.status_detail
    # when present, so the operator sees WHY without spelunking.
    if ! is_buildable_component "${comp}" && ! is_header_only_component "${comp}"; then
        reason="$(awk '
            /^notes:/ {in_notes=1; next}
            in_notes && /^[^ ]/ {in_notes=0}
            in_notes && /^[[:space:]]+status_detail:/ {
                sub(/^[[:space:]]+status_detail:[[:space:]]*/, "");
                gsub(/^"|"$/, "");
                print; exit
            }' "${meta}" 2>/dev/null)"
        TABLE_ROWS+=("$(printf "%-24s %-10s %-10s %-18s %-8s %s" "${comp}" "-" "-" "skipped" "no" "not buildable")")
        SKIPPED_NOT_BUILDABLE[$comp]="${reason:-no current/interface.yaml}"
        continue
    fi

    metadata_version="$(awk -F': *' '$1=="version"{print $2; exit}' "${meta}")"

    # Source of truth: the highest tracked <comp>/<version>/ in git. If
    # nothing is tracked yet (component added since last release), seed
    # the first release at 0.1.0.0 and treat this as the initial cut —
    # no further bump (the very act of creating 0.1.0.0/ IS the release).
    current_version="$(discover_current_version "${comp}")"
    is_initial=0
    if [[ -z "${current_version}" ]]; then
        is_initial=1
        # Pre-staged snapshot in HEAD (e.g. firmwareupdate/0.2.0.0/
        # added via a chore commit) IS the operator's intent for the
        # initial release version. Use it. Otherwise default to 0.1.0.0.
        current_version="$(discover_pre_staged_version "${comp}")"
        [[ -n "${current_version}" ]] || current_version="0.1.0.0"
    fi

    # (Drift detection happens after compute_next_versions below — we
    # compare metadata.yaml against the computed NEXT_VERSION, not
    # against tracked-latest. metadata.yaml is *supposed* to be pre-
    # bumped to the upcoming version by PR authors; that's not drift.)

    bump="none"
    if [[ "${COMP_BREAKING[$comp]:-0}" -eq 1 ]]; then
        bump="generation"
    elif [[ "${COMP_NON_DOC[$comp]:-0}" -eq 1 ]]; then
        bump="minor"
    elif [[ "${COMP_DOC[$comp]:-0}" -eq 1 ]]; then
        bump="patch"
    fi

    if [[ "${is_initial}" -eq 1 ]]; then
        # Initial release of a new component — the seed (0.1.0.0) IS the
        # release. Suppress any label-driven bump so we don't ship a
        # brand-new component already at 0.2.0.0.
        bump="none"
    fi

    # AIDL-hash gate: the cohort versioning is about INTERFACE STABILITY.
    # If the .aidl files in current/ hash byte-identical to the latest
    # tracked snapshot, the binary interface hasn't moved — no bump is
    # warranted, regardless of what PR labels said. Catches the case
    # where a Breaking-Change PR (e.g. a build-infrastructure change like
    # #567 gitignoring */current/include) touched non-interface files
    # under a component, falsely flagging it Breaking.
    _hash_for_bump="$(aidl_hash_status "${comp}")"
    if [[ "${_hash_for_bump}" == "unchanged" && "${bump}" != "none" && "${is_initial}" -ne 1 ]]; then
        COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}gate: AIDL hash unchanged — interface byte-identical to ${current_version}, label-derived bump (${bump}) suppressed"$'\n'
        bump="none"
        # Drop the label flags so the transitive subsume pass doesn't
        # use them to re-promote downstream importers.
        unset 'COMP_BREAKING[$comp]' 'COMP_NON_DOC[$comp]' 'COMP_DOC[$comp]' 2>/dev/null || true
    fi

    # The compiler decides the class (#875); the labels above are hints. A
    # pin or a confirmed class below may only raise it, and the audit gate
    # rejects one below it.
    if [[ "${is_initial}" -ne 1 ]]; then
        compat_check "${comp}" "${current_version}"
        if [[ -n "${COMP_RECOMMENDED[$comp]}" ]]; then
            [[ "${COMP_RECOMMENDED[$comp]}" != "${bump}" ]] \
                && COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}compiler: $(bump_label "${COMP_RECOMMENDED[$comp]}") (labels said $(bump_label "${bump}"))"$'\n'
            bump="${COMP_RECOMMENDED[$comp]}"
        else
            COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}${COMP_COMPAT_EVIDENCE[$comp]} — the label-derived bump stands"$'\n'
        fi
    fi

    compute_next_versions "${current_version}" "${bump}"

    # Explicit version pin from `stage <module> --version X.Y.Z.W` wins
    # over the label-derived auto-bump. PIN_VERSIONS lives in-memory
    # only — once the stage call's writes complete, the pinned version
    # is recorded in the snapshot dir + metadata.yaml.
    # The Bump column always shows the class; bump_source says who set it
    # when it was not the compiler: "confirmed" (stage --confirm, with a
    # reason) or "pinned" (stage --version). A version an earlier stage run
    # wrote keeps the class it was staged at.
    bump_source=""
    if [[ -n "${PIN_STAGED[$comp]:-}" ]]; then
        NEXT_VERSION="${PIN_VERSIONS[$comp]}"
        bump="$(_version_bump "${current_version}" "${NEXT_VERSION}")"
        [[ "${PIN_STAGED[$comp]}" -eq 2 ]] && bump_source="confirmed"
    elif [[ -n "${PIN_VERSIONS[$comp]:-}" && -z "${PIN_CLASS[$comp]:-}" ]]; then
        NEXT_VERSION="${PIN_VERSIONS[$comp]}"
        bump="$(_version_bump "${current_version}" "${NEXT_VERSION}")"
        bump_source="pinned"
        COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}stage: explicit --version ${NEXT_VERSION}"$'\n'
    elif [[ -n "${PIN_CLASS[$comp]:-}" ]]; then
        compute_next_versions "${current_version}" "${PIN_CLASS[$comp]}"
        bump="${PIN_CLASS[$comp]}"
        bump_source="confirmed"
        COMP_REASONS[$comp]="${COMP_REASONS[$comp]:-}stage: confirmed $(_bump_class "${PIN_CLASS[$comp]}") — ${PIN_REASON[$comp]:-}"$'\n'
    fi

    # Drift detection: metadata.yaml holds the released version until
    # release.sh writes the next one. If it matches the detector's
    # NEXT_VERSION (already written), no drift either.
    # Real drift = metadata.yaml says X but detector computes Y for the
    # next release. Surface that case so the operator sees the
    # mismatch before it's silently healed (overwritten) at apply time.
    # metadata.yaml still holding the released version is the normal state
    # before the cut (release.sh writes the next one, #872) — not drift.
    if [[ -n "${metadata_version}" && "${metadata_version}" != "${NEXT_VERSION}" \
          && "${metadata_version}" != "${current_version}" ]]; then
        METADATA_DRIFT[$comp]="${metadata_version}|${NEXT_VERSION}"
    fi

    status="ok"
    if [[ "${NEXT_NOTE}" == "breaking change on frozen interface: create new component instead" ]]; then
        status="manual action required"
        error_count=$((error_count + 1))
    elif [[ "${NEXT_NOTE}" == "unsupported version format" ]]; then
        status="unsupported version format"
        error_count=$((error_count + 1))
    fi

    # For an initial release, NEXT_VERSION == current_version but we
    # DO want to ship the snapshot — override changed-detection so the
    # 0.1.0.0/ dir actually gets created.
    if [[ "${is_initial}" -eq 1 ]]; then
        status="initial release"
    fi

    # Decide qualification for `--accept-all` BEFORE building the table
    # row, so the Planned column reflects the auto-staged state.
    _qualifies_for_staging=0
    if [[ "${is_initial}" -eq 1 && "${status}" == "initial release" ]]; then
        _qualifies_for_staging=1
    elif [[ "${current_version}" != "${NEXT_VERSION}" && "${status}" == "ok" ]]; then
        _qualifies_for_staging=1
    fi
    if [[ "${ACCEPT_ALL}" -eq 1 && "${_qualifies_for_staging}" -eq 1 \
          && -z "${ACTUAL_PLAN[$comp]+x}" ]]; then
        ACTUAL_PLAN[$comp]=""
    fi

    _planned="no"
    [[ -n "${ACTUAL_PLAN[$comp]+x}" ]] && _planned="yes"

    # Initial release IS the bump — surface it in the Bump column rather
    # than leaving Bump="-" with Status="initial release" (redundant).
    _bump_display="$(bump_label "${bump}")${bump_source:+ (${bump_source})}"
    _status_display="${status}"
    if [[ "${is_initial}" -eq 1 && "${status}" == "initial release" ]]; then
        _bump_display="initial release"
        _status_display="ok"
    fi

    _next_color=""
    [[ "${NEXT_VERSION}" != "${current_version}" ]] && _next_color="${_C_BOLD}"
    _planned_color="${_C_DIM}"
    [[ "${_planned}" == "yes" ]] && _planned_color=""
    TABLE_ROWS+=("$(printf "%-24s %-10s %s %s %s %s" \
        "${comp}" "${current_version}" \
        "$(_cell 10 "${_next_color}" "${NEXT_VERSION}")" \
        "$(_cell 18 "$(_class_color "${bump_source:-${_bump_display}}")" "${_bump_display}")" \
        "$(_cell 8 "${_planned_color}" "${_planned}")" \
        "$(_cell 0 "$(_status_color "${_status_display}")" "${_status_display}")")")

    # Verbose detail: enabled only by --verbose. Keeps the default view a
    # compact one-line-per-module table; `--verbose` shows AIDL hash status,
    # the per-commit/PR derivation, and the file list.
    if [[ "${VERBOSE}" -eq 1 ]]; then
        # AIDL hash status — did the .aidl contents actually change since
        # the latest released snapshot? Catches "silent drift": current/
        # changed but no PR label was applied, so the auto-bump came out
        # as `none` despite the interface having moved.
        _hash_status="$(aidl_hash_status "${comp}")"
        case "${_hash_status}" in
            unchanged) echo "    AIDL hash: unchanged since ${current_version}" ;;
            CHANGED)
                echo "    AIDL hash: CHANGED since ${current_version} — interface contents differ"
                if [[ "${bump}" == "none" && "${is_initial}" -ne 1 ]]; then
                    echo "             ⚠️  No PR label triggered a bump but AIDL changed —"
                    echo "                operator should review whether a bump is needed."
                fi
                ;;
            new)       echo "    AIDL hash: (new module — no prior snapshot to compare)" ;;
            missing)   echo "    AIDL hash: (n/a — placeholder component, no .aidl files)" ;;
        esac
        # Reasons (commit/PR → bump-level derivation, plus subsume/plan).
        if [[ -n "${COMP_REASONS[$comp]:-}" ]]; then
            echo "    Why this bump:"
            while IFS= read -r line; do
                [[ -n "${line}" ]] && echo "      - ${line}"
            done <<< "${COMP_REASONS[$comp]:-}"
        fi
        # File summary — count + first 5 paths.
        if [[ -n "${COMP_FILES[$comp]:-}" ]]; then
            _file_count=$(printf '%s' "${COMP_FILES[$comp]}" | grep -c .)
            echo "    Files touched (${_file_count}):"
            printf '%s' "${COMP_FILES[$comp]}" | sort -u | head -5 | sed 's/^/      /'
            if [[ "${_file_count}" -gt 5 ]]; then
                echo "      ... ($((_file_count - 5)) more)"
            fi
        fi
        echo ""
    fi

    needs_snapshot=0
    if [[ "${is_initial}" -eq 1 && "${status}" == "initial release" ]]; then
        needs_snapshot=1
    elif [[ "${current_version}" != "${NEXT_VERSION}" && "${status}" == "ok" ]]; then
        needs_snapshot=1
    fi

    if [[ "${needs_snapshot}" -eq 1 ]]; then
        # Record this component as bumped so the snapshot / mkdocs /
        # release-tag steps and the dry-run preview block can iterate
        # them. metadata.yaml is NOT written here — that happens in the
        # snapshot loop below, AFTER the snapshot succeeds, so a partial
        # release abort doesn't leave behind "metadata says X but no X/
        # snapshot exists" state.
        BUMPED_COMPONENTS+=("${comp}:${NEXT_VERSION}")
        changed_count=$((changed_count + 1))
    fi
done

# Surface metadata.yaml drift — but only for modules that AREN'T about
# to be staged this run. Modules in BUMPED_COMPONENTS will have their
# metadata.yaml rewritten by update_metadata in the write loop below;
# warning about them here would be misleading ("disagrees" → about to
# be fixed). Read-only invocations still show every drift case.
declare -A _staged_now=()
for entry in "${BUMPED_COMPONENTS[@]}"; do
    _staged_now[${entry%%:*}]=1
done
_unstaged_drift=()
for comp in $(printf '%s\n' "${!METADATA_DRIFT[@]}" | sort); do
    [[ -n "${_staged_now[$comp]:-}" ]] && continue
    _unstaged_drift+=("${comp}")
done
if [[ ${#_unstaged_drift[@]} -gt 0 ]]; then
    log ""
    log "⚠️  metadata.yaml disagrees with the computed Next version for some modules"
    log "    (these are NOT in the current stage set — staging them will fix the drift):"
    log ""
    for comp in "${_unstaged_drift[@]}"; do
        v="${METADATA_DRIFT[$comp]}"
        log "    ${comp}: metadata.yaml=${v%|*}   detector Next=${v#*|}"
    done
fi

# Non-buildable components — broadcast, ffv, r4ce — have no
# current/interface.yaml so the build can't snapshot them. Surface them
# with the metadata.yaml status_detail reason so the operator sees WHY
# they're skipped, not just that they are.
if [[ ${#SKIPPED_NOT_BUILDABLE[@]} -gt 0 ]]; then
    log ""
    log "ℹ️  Skipped (not yet integrated into the build — no current/interface.yaml):"
    for comp in $(printf '%s\n' "${!SKIPPED_NOT_BUILDABLE[@]}" | sort); do
        log "    ${comp}: ${SKIPPED_NOT_BUILDABLE[$comp]}"
    done
    log ""
    log "    These re-enter the release flow as soon as their interface.yaml is added."
fi

# Transitive-bump diagnostic. Components that didn't have any direct PR-label
# change but are bumping because a dependency bumped — surface them here so
# the operator sees the cascade reasoning at a glance.
if [[ ${#COMP_TRANSITIVE[@]} -gt 0 ]]; then
    log ""
    log "ℹ️  Transitive bumps (subsume rule — dependent components inherit the highest dep bump):"
    for comp in $(printf '%s\n' "${!COMP_TRANSITIVE[@]}" | sort); do
        # The subsume: line in COMP_REASONS captures which dep caused which level.
        sub_lines="$(printf '%s' "${COMP_REASONS[$comp]:-}" | grep '^subsume:' | head -3)"
        log "    ${comp}:"
        while IFS= read -r r; do
            [[ -n "${r}" ]] && log "        ${r}"
        done <<< "${sub_lines}"
    done
fi

# ----------------------------------------------------------------------------
# Stale-snapshot detection
# ----------------------------------------------------------------------------
#
# A component's <module>/<version>/ directory should be either (a) tracked
# in git (a released snapshot) or (b) the next version about to be created
# by this run. Anything else is leftover from a previous half-run or from
# the retired per-component release tool — surface it so the operator can
# clean up before --apply.

declare -A NEXT_VERSION_BY_COMP=()
for entry in "${BUMPED_COMPONENTS[@]}"; do
    NEXT_VERSION_BY_COMP["${entry%%:*}"]="${entry##*:}"
done

stale_snapshots=()
for comp in "${TOUCHED_COMPONENTS[@]}"; do
    [[ -d "${REPO_ROOT}/${comp}" ]] || continue
    while IFS= read -r -d '' versioned_dir; do
        version="${versioned_dir##*/}"
        # Skip current/ and non-version dirs (e.g. docs/).
        [[ "${version}" =~ ^[0-9]+(\.[0-9]+)*$ ]] || continue
        # Tracked snapshots are fine. A snapshot doesn't carry a
        # metadata.yaml at the version-dir level (metadata lives at the
        # component root), so test by asking git whether anything at all
        # is tracked under <comp>/<version>/.
        if [[ -n "$(git ls-files -- "${comp}/${version}/" 2>/dev/null | head -1)" ]]; then
            continue
        fi
        # Untracked but matches the about-to-be-created next version: fine,
        # create_snapshot() regenerates, deletes and re-copies it.
        if [[ "${NEXT_VERSION_BY_COMP[$comp]:-}" == "${version}" ]]; then
            continue
        fi
        stale_snapshots+=("${comp}/${version}")
    done < <(find "${REPO_ROOT}/${comp}" -maxdepth 1 -mindepth 1 -type d -print0)
done

if [[ ${#stale_snapshots[@]} -gt 0 ]]; then
    log ""
    log "⚠️  Stale snapshot directories detected (untracked, not the next-to-be-created version):"
    for snap in "${stale_snapshots[@]}"; do
        log "    ${snap}/"
    done
    log ""
    log "    These look like leftovers from a previous half-run or the retired"
    log "    per-component release tool. Remove them before --apply, e.g.:"
    log ""
    for snap in "${stale_snapshots[@]}"; do
        log "        rm -rf -- \"${snap}/\""
    done
fi

# ----------------------------------------------------------------------------
# Dry-run preview (--dry-run only)
# ----------------------------------------------------------------------------

if [[ "${DRY_RUN}" -eq 1 && ${#BUMPED_COMPONENTS[@]} -gt 0 ]]; then
    # A tagless clone has no derivable version; show where it is needed.
    _rv="${RELEASE_VERSION:-<X.Y.Z>}"
    _skip() { [[ "$1" -eq 1 ]] && printf '  [SKIPPED: %s]' "$2"; return 0; }
    log ""
    log "Pipeline preview — what ./release.sh stage would do:"
    [[ -z "${RELEASE_VERSION}" ]] && log "  (no release tag to derive a version from — pass --release-version X.Y.Z)"
    log ""
    log "  For each bumped component (in order):"
    for entry in "${BUMPED_COMPONENTS[@]}"; do
        comp="${entry%%:*}"
        version="${entry##*:}"
        if [[ ! -d "${REPO_ROOT}/${comp}/current" ]]; then
            log "    ${comp} ${version}: placeholder component (no current/) — metadata.yaml bump only, no snapshot"
            continue
        fi
        if is_header_only_component "${comp}"; then
            log "    ${comp} ${version}: header-only component — cp -r ${comp}/current/ ${comp}/${version}/, git add, bump metadata.yaml"
            continue
        fi
        log "    ${comp} ${version}:"
        log "        1. ./build_modules.sh ${comp}     (regenerate current/include + current/src)$(_skip "${NO_SNAPSHOT}" --no-snapshot)"
        log "        2. cp -r ${comp}/current/  ${comp}/${version}/$(_skip "${NO_SNAPSHOT}" --no-snapshot)"
        log "        3. git add ${comp}/${version}/$(_skip "${NO_SNAPSHOT}" --no-snapshot)"
        log "        4. sed -i version: in ${comp}/metadata.yaml -> ${version}"
    done
    log ""
    log "  Then once per release:"
    log "    5. Update versions_released.yaml components: map"
    log "    6. Insert mkdocs.yml nav entries for the ${#BUMPED_COMPONENTS[@]} new <module>/<version>/ doc sets$(_skip "${NO_MKDOCS}" --no-mkdocs)"
    log "    7. Generate docs/releases/${_rv}.md release-notes skeleton (if absent) and list it under Release Notes"
    log "    8. Prepend a new ${_rv} section to CHANGELOG.md, then ./docs/build_docs.sh build$(_skip "${NO_MKDOCS}" "--no-mkdocs: build")"
    log "    9. Audit docs + build configs for version-shaped strings (review only)"
    log "   10. ./build_modules.sh all                 (build current cohort)$(_skip "${NO_BUILD}" --no-build)"
    log "   11. ./build_modules.sh manifest            (build released cohort via versions_released.yaml)$(_skip "${NO_BUILD}" --no-build)"
    log ""
    log "  Then ./release.sh --apply:"
    log "   12. git checkout -b release/${_rv}"
    log "  With --apply --commit, additionally:"
    log "   13. git commit  release artefacts (snapshots + manifests + nav + notes + CHANGELOG)"
    log "   14. git push origin release/${_rv}"
    log "   15. mike deploy ${_rv} --push  &&  mike set-default ${_rv} --push"
    log ""
    log "  The tag is created by 'git flow release finish ${_rv}' on main,"
    log "  not by this script."
fi

# ----------------------------------------------------------------------------
# Stage pipeline (default + --apply)
# ----------------------------------------------------------------------------
#
# stage (DO_WRITES=1, DO_BRANCH=0): regenerate, snapshot, update
# metadata.yaml + versions_released.yaml + mkdocs.yml + release-notes
# skeleton, run a verification build. Leaves changes in the working tree
# for review via `git diff --cached`.
#
# --apply (DO_WRITES=0, DO_BRANCH=1): none of the above; creates the
# release/X.Y.Z branch below, and commits and pushes it with --commit.

if [[ "${DO_WRITES}" -eq 1 && "${changed_count}" -gt 0 ]]; then
    if [[ -x "${REPO_ROOT}/scripts/generate_rag_report.sh" ]]; then
        "${REPO_ROOT}/scripts/generate_rag_report.sh" >/dev/null || warn "Failed to regenerate RAG_STATUS_REPORT.md"
    fi

    if [[ -z "${RELEASE_VERSION}" ]]; then
        die "no --release-version, and auto-detect found no prior release tag to derive from. Provide e.g. --release-version 0.21.0"
    fi

    # 1. Frozen snapshots — regen-during-freeze, copy current/ → <version>/, git add.
    if [[ "${NO_SNAPSHOT}" -eq 1 ]]; then
        log ""
        log "Snapshot creation: SKIPPED (--no-snapshot)"
    else
        phase "Creating frozen snapshots (${changed_count} component(s))..."
        log ""
        log "Creating frozen snapshots for ${changed_count} bumped component(s):"
        snapshot_fail=0
        snapshot_failed_names=()
        for entry in "${BUMPED_COMPONENTS[@]}"; do
            comp="${entry%%:*}"
            version="${entry##*:}"
            if create_snapshot "${comp}" "${version}"; then
                # metadata.yaml is bumped only AFTER the snapshot has
                # been successfully created and staged. Any per-component
                # failure leaves metadata.yaml untouched, preserving the
                # invariant: every metadata.yaml `version:` corresponds
                # to a snapshot dir that actually exists.
                update_metadata "${REPO_ROOT}/${comp}/metadata.yaml" "${version}"
            else
                snapshot_fail=$((snapshot_fail + 1))
                snapshot_failed_names+=("${comp}")
            fi
        done
        if [[ "${snapshot_fail}" -gt 0 ]]; then
            log ""
            log "❌ Snapshot creation failed for ${snapshot_fail} component(s):"
            for failed in "${snapshot_failed_names[@]}"; do
                log "    ${failed}  (build log: out/release-snapshot-${failed//\//_}.log)"
            done
            log ""
            log "    If a failing component isn't ready for release yet, mark it"
            log "    incubating by removing its current/interface.yaml — the release"
            log "    script then skips it cleanly. Otherwise inspect the build logs"
            log "    above and fix the underlying issue."
            die "Aborting release: ${snapshot_fail} snapshot(s) failed (${snapshot_failed_names[*]})."
        fi
    fi

    # 2. versions_released.yaml — the released-cohort build manifest.
    phase "Updating versions_released.yaml..."
    log ""
    log "Updating versions_released.yaml for ${changed_count} bumped component(s)..."
    if ! update_versions_released; then
        die "versions_released.yaml update failed. Aborting release."
    fi
    (cd "${REPO_ROOT}" && git add versions_released.yaml) \
        || warn "git add versions_released.yaml failed (file may be untracked)"

    # 2b. Normalize cohort snapshot dependency versions (#623). Snapshots not
    # re-cut this release still reference the dependency versions current when
    # they were first generated; after versions_released.yaml advances, rewrite
    # their cross-component dep refs to the cohort versions so the manifest
    # build below stays internally consistent.
    phase "Normalizing cohort snapshot dependency versions..."
    log ""
    if ! normalize_cohort_snapshot_deps; then
        die "Cohort snapshot dependency normalization failed. Aborting release."
    fi

    # 2c. Every snapshot's docs name their own version, never current/ (#796).
    phase "Checking snapshot docs reference their frozen version..."
    if ! check_snapshot_docs; then
        die "Snapshot docs still reference current/. Aborting release."
    fi

    # 3. mkdocs.yml entries.
    if [[ "${NO_MKDOCS}" -eq 1 ]]; then
        log ""
        log "mkdocs.yml update: SKIPPED (--no-mkdocs)"
    else
        phase "Updating mkdocs.yml..."
        log ""
        log "Updating mkdocs.yml for ${changed_count} bumped component(s):"
        mkdocs_fail=0
        for entry in "${BUMPED_COMPONENTS[@]}"; do
            comp="${entry%%:*}"
            version="${entry##*:}"
            if ! update_mkdocs_for_release "${comp}" "${version}"; then
                mkdocs_fail=$((mkdocs_fail + 1))
            fi
        done
        if [[ "${mkdocs_fail}" -gt 0 ]]; then
            die "${mkdocs_fail} mkdocs.yml update(s) failed. Aborting release (re-run with --no-mkdocs to bypass for testing)."
        fi
    fi

    # Stage the bumped metadata.yaml files so `git status` / `git diff --cached`
    # shows the operator the full release diff for review before --apply.
    for entry in "${BUMPED_COMPONENTS[@]}"; do
        _bm_comp="${entry%%:*}"
        (cd "${REPO_ROOT}" && git add "${_bm_comp}/metadata.yaml") \
            || warn "git add ${_bm_comp}/metadata.yaml failed"
    done

    # 4. Release-notes skeleton.
    phase "Generating release-notes skeleton..."
    log ""
    generate_release_notes_skeleton "${RELEASE_VERSION}"
    (cd "${REPO_ROOT}" && git add "docs/releases/${RELEASE_VERSION}.md") 2>/dev/null || true
    if [[ "${NO_MKDOCS}" -ne 1 ]]; then
        update_mkdocs_release_notes "${RELEASE_VERSION}" \
            || die "Release Notes nav update failed. Aborting release (re-run with --no-mkdocs to bypass for testing)."
    fi

    # 5. CHANGELOG.md — prepend a new section for this release (#580).
    phase "Regenerating CHANGELOG.md section for ${RELEASE_VERSION}..."
    log ""
    regenerate_changelog "${RELEASE_VERSION}"
    (cd "${REPO_ROOT}" && git add CHANGELOG.md) 2>/dev/null || true

    # 5b. Documentation build (#848). The nav, snapshots, release notes and
    # CHANGELOG are all in place, so this is the site --commit will deploy.
    # A cut whose documentation does not build stops here.
    if [[ "${NO_MKDOCS}" -eq 1 || "${NO_BUILD}" -eq 1 ]]; then
        log ""
        log "Documentation build: SKIPPED (--no-mkdocs / --no-build)"
    elif ! run_docs_build; then
        die "Documentation build failed. Aborting release — fix the site before --apply."
    fi

    # 6. Version-ref audit across docs + build configs (#581 / #582).
    # Informational only — surfaces strings that look like versions so
    # the operator can manually review before --apply.
    phase "Auditing docs + build configs for version refs..."
    audit_version_refs

    # 7. Verification builds. Two passes so each catches a different class
    # of failure before --apply locks the release in:
    #   (a) ./build_modules.sh all
    #       Builds every component from its current/ tree. Proves the
    #       in-development source compiles before we freeze it. Catches
    #       broken AIDL in current/ that snapshot creation copied as-is.
    #   (b) ./build_modules.sh manifest
    #       Reads versions_released.yaml (which the script just rewrote)
    #       and builds every component at its newly-pinned snapshot
    #       version. Proves the freshly-cut <comp>/<version>/ snapshots
    #       are reachable, intact, and produce valid build artefacts —
    #       i.e. the manifest update and the snapshots agree.
    # Either failure aborts the release before the branch/tag is created.
    # After all per-module writes land (single `stage <m>` or `stage all`),
    # run the manifest verification build — compiles every component at
    # its versions_released.yaml pin, so the operator sees IMMEDIATELY if
    # the staged snapshot breaks cross-component compatibility (videosink
    # 0.2.0.0 expects common 0.2.0.0 etc.). The current-cohort build is
    # deferred to --apply (it's slower and catches a different failure
    # mode — broken in-development tree, which CI also catches).
    if [[ "${NO_BUILD}" -eq 1 ]]; then
        log ""
        log "Manifest verification: SKIPPED (--no-build)"
    else
        run_verification_build \
            "released cohort via versions_released.yaml" \
            "${REPO_ROOT}/out/release-build-released.log" \
            manifest
    fi
fi

# Branch + commit — runs only with --apply. The tag is made by git flow.
if [[ "${DO_BRANCH}" -eq 1 ]]; then
    if [[ "${changed_count}" -eq 0 ]]; then
        die "--apply requested but nothing is staged for release. Use ./release.sh stage <module> first."
    fi
    # Checked before the manifest build, so a tagless clone fails in seconds.
    [[ -n "${RELEASE_VERSION}" ]] \
        || die "--apply needs a release version: no prior release tag to derive one from. Pass --release-version X.Y.Z"
    # Manifest verification: re-run only if writes didn't happen this
    # invocation (operator ran --apply cold on a pre-staged worktree).
    # When writes happened, stage already ran it at the end. The current
    # cohort verification is intentionally NOT re-run here — if `stage`
    # succeeded, every per-module build_modules.sh <comp> compile passed
    # AND the manifest build at end-of-stage validated the released
    # cohort. A full current-cohort rebuild at --apply time catches
    # nothing new but costs minutes.
    if [[ "${NO_BUILD}" -ne 1 && "${DO_WRITES}" -ne 1 ]]; then
        run_verification_build \
            "released cohort via versions_released.yaml" \
            "${REPO_ROOT}/out/release-build-released.log" \
            manifest
    fi
    phase "Creating release branch release/${RELEASE_VERSION}..."
    log ""
    create_release_branch "${RELEASE_VERSION}"
fi

# Print the buffered table NOW — after all diagnostic blocks above,
# so the final-decision view is the last thing the operator reads.
log ""
for _row in "${TABLE_ROWS[@]}"; do
    log "${_row}"
done
log ""
log "Bump is the compiler's class unless marked: $(_cell 0 "${_C_MAGENTA}${_C_BOLD}" "(confirmed)") = stage --confirm, with a reason; $(_cell 0 "${_C_MAGENTA}${_C_BOLD}" "(pinned)") = stage --version."

# Count modules by Planned state for the summary line below.
_planned_count=${#ACTUAL_PLAN[@]}
_qualifying_count=0
for _comp in "${BUMPED_COMPONENTS[@]}"; do
    _qualifying_count=$((_qualifying_count + 1))
done
_total_touched=${#COMP_TOUCHED[@]}

log ""
if [[ "${DO_BRANCH}" -eq 1 ]]; then
    if [[ "${COMMIT}" -eq 1 ]]; then
        log "Release ${RELEASE_VERSION} applied: ${_planned_count} module(s) — branch + commit + push complete."
        log "Tag will be created on main by: git flow release finish ${RELEASE_VERSION}"
    else
        log "Release ${RELEASE_VERSION} staged on branch: ${_planned_count} module(s) — release artefacts in the index, no commit yet."
        log "Review with \`git diff --cached\`, then: ./release.sh --commit"
    fi
elif [[ "${CHECK_MODE}" -eq 1 ]]; then
    log "Stage modules with: ./release.sh <module>     Apply with: ./release.sh --apply --release-version ${RELEASE_VERSION:-<X.Y.Z>}"
elif [[ "${_planned_count}" -eq 0 ]]; then
    log "Plan: 0 / ${_qualifying_count} qualifying module(s) staged (of ${_total_touched} touched)."
    log "Stage with: ./release.sh stage <module>   or   ./release.sh stage all"
else
    log "Plan: ${_planned_count} / ${_qualifying_count} qualifying module(s) staged (of ${_total_touched} touched)."
    if [[ "${error_count}" -gt 0 ]]; then
        log "⚠️  ${error_count} module(s) need manual action above before applying."
    fi
    # On release/X.Y.Z with every planned snapshot committed and unmodified,
    # the cut is done: the next step is --complete, not another --apply.
    _cut_committed=0
    if [[ "$(git -C "${REPO_ROOT}" rev-parse --abbrev-ref HEAD)" == "release/${RELEASE_VERSION}" ]]; then
        _cut_committed=1
        for _cv in "${BUMPED_COMPONENTS[@]}"; do
            if [[ -z "$(git -C "${REPO_ROOT}" ls-tree -d --name-only HEAD -- "${_cv%%:*}/${_cv#*:}")" \
                  || -n "$(git -C "${REPO_ROOT}" status --porcelain -- "${_cv%%:*}/${_cv#*:}")" ]]; then
                _cut_committed=0
                break
            fi
        done
    fi
    if [[ "${_cut_committed}" -eq 1 ]]; then
        log "Cut committed on release/${RELEASE_VERSION}. Next: ./release.sh --complete    |    Labels: ./release.sh --sync-labels"
    else
        log "Apply: ./release.sh --apply --release-version ${RELEASE_VERSION:-<X.Y.Z>}    |    Reset: ./release.sh clean"
    fi
fi

if [[ "${error_count}" -gt 0 ]]; then
    log "Completed with ${error_count} item(s) requiring manual action."
    exit 2
fi

log "Release scan completed successfully."
