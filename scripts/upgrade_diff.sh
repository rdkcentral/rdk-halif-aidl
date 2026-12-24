#!/usr/bin/env bash
# Show what changed in a component's contract between two released versions.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

usage() {
    cat <<EOF
Usage: ./scripts/upgrade_diff.sh <component> <old-version> <new-version>
       ./scripts/upgrade_diff.sh <component>      List its released versions

Shows what changed in a component's contract between the version your HAL
service implements and the version you are moving to.

Example: ./scripts/upgrade_diff.sh audiomixer 0.3.0.0 0.4.1.0

Writes to out/upgrade/<component>-<old-version>-to-<new-version>/:
  interface-changes.txt  Every type, method, field and enum value changed
  contract.diff          Full diff: AIDL, hand-written headers, documentation,
                         feature profile and imported versions
  prompt.md              Prompt for an AI agent, to upgrade your code
EOF
}

die() {
    echo "❌ $*" >&2
    exit 1
}

versions() {
    local dir
    for dir in "$1"/[0-9]*/; do
        if [[ -f "${dir}interface.yaml" ]]; then basename "${dir}"; fi
    done | sort -V
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    "") usage >&2; exit 1 ;;
esac

COMPONENT="${1%/}"
[[ "${COMPONENT}" != */* && -n "$(versions "${COMPONENT}")" ]] \
    || die "No component with released versions: ${COMPONENT}"
if [[ $# -eq 1 ]]; then
    versions "${COMPONENT}"
    exit 0
fi
[[ $# -eq 3 ]] || { usage >&2; exit 1; }

OLD="$2"
NEW="$3"
for version in "${OLD}" "${NEW}"; do
    versions "${COMPONENT}" | grep -qxF -- "${version}" \
        || die "${COMPONENT} has no released version ${version}. Released: $(versions "${COMPONENT}" | xargs)"
done
[[ "${OLD}" != "${NEW}" ]] || die "The two versions are the same."

# The structural comparison is part of the AIDL toolchain. Use the copy that
# build_binder.sh staged, or fetch the pinned release; neither needs a build.
TOOLCHAIN="build-tools/linux_binder_idl"
if [[ ! -f "${TOOLCHAIN}/host/aidl_surface.py" ]]; then
    PIN="$(grep -vE '^[[:space:]]*(#|$)' binder_sdk.version | tr -d '[:space:]')"
    TOOLCHAIN="out/upgrade/.linux_binder_idl-${PIN}"
    if [[ ! -f "${TOOLCHAIN}/host/aidl_surface.py" ]]; then
        echo "Fetching linux_binder_idl ${PIN} ..."
        rm -rf "${TOOLCHAIN}"
        git -c advice.detachedHead=false clone --quiet --depth 1 --branch "${PIN}" \
            https://github.com/rdkcentral/linux_binder_idl "${TOOLCHAIN}" \
            || die "Could not fetch linux_binder_idl ${PIN}."
    fi
fi

OUT="out/upgrade/${COMPONENT}-${OLD}-to-${NEW}"
rm -rf "${OUT}"
mkdir -p "${OUT}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

python3 "${TOOLCHAIN}/host/aidl_surface.py" dump-surface "${COMPONENT}/${OLD}" --out "${WORK}/old"
python3 "${TOOLCHAIN}/host/aidl_surface.py" dump-surface "${COMPONENT}/${NEW}" --out "${WORK}/new"
python3 "${TOOLCHAIN}/host/aidl_surface.py" diff-surface "${WORK}/old" "${WORK}/new" \
    > "${WORK}/changes"
# When a type's members are reordered, diff-surface does not list the members
# added to it (rdkcentral/linux_binder_idl#110). Add any that are missing.
python3 -B - "${TOOLCHAIN}/host" "${WORK}" > "${OUT}/interface-changes.txt" <<'EOF'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import aidl_surface

work = Path(sys.argv[2])
old, new = (aidl_surface.parse_dump((work / v).read_text()) for v in ("old", "new"))
lines = (work / "changes").read_text().splitlines()
for line in lines:
    print(line)
    change, _, rest = line.strip().partition("  ")
    if not change.endswith("_reordered"):
        continue
    where = rest.split("  ")[0]
    kind, name = where.split()
    added_kind = "union_arm_added" if kind == "union" else change.replace("reordered", "added")
    before = {aidl_surface._member_name(kind, m) for m in old[name]["members"]}
    for member in new[name]["members"]:
        if member.startswith("const "):  # always listed, as const_added
            continue
        added = f"  {added_kind}  {where}  {member}"
        if aidl_surface._member_name(kind, member) not in before and added not in lines:
            print(added)
EOF

# Copy only the contract, with any hand-written headers beside it. include/ and
# src/ are C++ generated from the AIDL.
for version in "${OLD}" "${NEW}"; do
    mkdir -p "${WORK}/${COMPONENT}/${version}"
    for item in com docs interface.yaml "hfp-${COMPONENT}.yaml"; do
        if [[ -e "${COMPONENT}/${version}/${item}" ]]; then
            cp -r "${COMPONENT}/${version}/${item}" "${WORK}/${COMPONENT}/${version}/"
        fi
    done
    find "${COMPONENT}/${version}" -maxdepth 1 -name '*.h' \
        -exec cp {} "${WORK}/${COMPONENT}/${version}/" \;
done
# git diff exits 1 when it finds differences; anything higher is an error.
rc=0
(cd "${WORK}" && git diff --no-index --no-color "${COMPONENT}/${OLD}" "${COMPONENT}/${NEW}") \
    > "${OUT}/contract.diff" || rc=$?
[[ "${rc}" -le 1 ]] || die "git diff failed."

header_row="" profile_row="" profile_step=""
headers="$(find "${COMPONENT}/${NEW}" -maxdepth 1 -name '*.h' -printf '%f\n' | sort | paste -sd ' ')"
if [[ -n "${headers}" ]]; then
    header_row="
   - every changed declaration in the hand-written headers (${headers// /, }),
     linkage included: interface-changes.txt does not cover them"
fi
# Some components keep their profiles beside the AIDL, one for each interface.
profiles="$(find "${COMPONENT}/${NEW}" -name 'hfp-*.yaml' -printf '%f\n' | sort | paste -sd ' ')"
if [[ -n "${profiles}" ]]; then
    profile_row="
   - every change to the feature profile (${profiles// /, })"
    profile_step=" Update my platform's feature
   profile, and make getCapabilities() return the same values."
fi

cat > "${OUT}/prompt.md" <<EOF
Upgrade my HAL service from ${COMPONENT} ${OLD} to ${COMPONENT} ${NEW}.

- My code: <path to your source>
- Interface changes: ${REPO_ROOT}/${OUT}/interface-changes.txt
- Full contract diff: ${REPO_ROOT}/${OUT}/contract.diff
- New contract: ${REPO_ROOT}/${COMPONENT}/${NEW}

1. Before changing any code, give me a table with a row for each of these:
   - every line of interface-changes.txt${header_row}
   - every behaviour change in the comments and documentation in contract.diff
   - every changed import in interface.yaml: my service must build against the
     new versions of those interfaces too${profile_row}
   In each row, name the file and function in my code it affects and the change
   needed, or say why none is needed.
2. List anything that needs a decision from me or information about the
   hardware. Don't guess hardware behaviour or return placeholder values.
3. When I have agreed the table, make the changes.${profile_step}
   Set every new field explicitly: a field left at its default still compiles.
4. Build against ${NEW} and report the result for each row. Change nothing else.
EOF

echo "${COMPONENT} ${OLD} -> ${NEW}"
cat "${OUT}/interface-changes.txt"
echo
echo "✅ Written to ${OUT}/"
