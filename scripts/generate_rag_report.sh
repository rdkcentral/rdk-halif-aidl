#!/bin/bash
# =============================================================================
# RAG Status Report Generator
# Parses metadata.yaml files across all HAL/VSI components and generates
# a markdown dashboard showing interface readiness on develop.
# =============================================================================

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT="${REPO_ROOT}/RAG_STATUS_REPORT.md"
TODAY=$(date +%Y-%m-%d)

# Collect all metadata.yaml files (exclude docs)
METADATA_FILES=$(find "$REPO_ROOT" -name "metadata.yaml" -not -path "*/docs/*" -not -path "*/scripts/*" | sort)

# Counters
GREEN_COUNT=0
AMBER_COUNT=0
RED_COUNT=0
TOTAL=0

# Temporary arrays for each status, split by SOC/OEM/Shared
GREEN_SOC_ROWS=""
GREEN_OEM_ROWS=""
GREEN_SHARED_ROWS=""
AMBER_SOC_ROWS=""
AMBER_OEM_ROWS=""
AMBER_SHARED_ROWS=""
RED_SOC_ROWS=""
RED_OEM_ROWS=""
RED_SHARED_ROWS=""
GREEN_SOC_REVIEW_ROWS=""
GREEN_OEM_REVIEW_ROWS=""
AMBER_SOC_REVIEW_ROWS=""
AMBER_OEM_REVIEW_ROWS=""
RED_SOC_REVIEW_ROWS=""
RED_OEM_REVIEW_ROWS=""

# RAG colour indicators
RAG_GREEN="🟢"
RAG_AMBER="🟡"
RAG_RED="🔴"

# Parse a single YAML value by key (top-level only)
yaml_val() {
    local file="$1" key="$2"
    awk -v k="$key" '$0 ~ "^"k": " {gsub("^"k": *",""); gsub(/"/,""); print; exit}' "$file"
}

# Parse a nested YAML value (e.g. notes.priority)
yaml_nested() {
    local file="$1" parent="$2" key="$3"
    awk -v p="$parent" -v k="$key" '
        $0 ~ "^"p":" {found=1; next}
        found && /^[^ #]/ {found=0}
        found && $0 ~ "^  "k": " {
            gsub("^  "k": *","")
            gsub(/"/,"")
            print
            exit
        }
    ' "$file"
}

# Parse reviewer map (Team: status) and return "reviewed/total" count
yaml_review_progress() {
    local file="$1"
    # Indentation-agnostic: yaml_reviewer_status below matches any depth, so a
    # depth-specific pattern here silently reported 0/0 for a component whose
    # reviewers block was indented differently, while its per-team columns
    # still rendered correctly.
    awk '
        /^reviewers:/ {found=1; next}
        found && /^[^ #]/ {found=0}
        found && /^[ \t]+[A-Za-z]/ {
            split($0, a, ": ")
            gsub(/^[ \t]+/, "", a[1])
            total++
            if (a[2] == "reviewed") reviewed++
            else if (a[2] == "abstained") abstained++
        }
        END { printf "%d/%d", reviewed+0, total+0 }
    ' "$file"
}

# Get review status for a specific team from a file
yaml_reviewer_status() {
    local file="$1" team="$2"
    awk -v t="$team" '
        /^reviewers:/ {found=1; next}
        found && /^[^ #]/ {found=0}
        found && index($0, t": ") {
            sub(/.*: /, "")
            print
            exit
        }
    ' "$file"
}

# Map reviewer status to visual indicator
review_icon() {
    case "$1" in
        reviewed)           echo "✅" ;;
        in_review)          echo "🔍" ;;
        changes_requested)  echo "🔁" ;;
        recheck)            echo "🔄" ;;
        pending)            echo "☐" ;;
        abstained)          echo "➖" ;;
        *)                  echo "N/A" ;;
    esac
}

# All teams (column order)
ALL_TEAMS="Architecture Product_Architecture AV_Architecture Broadcast_Team Control_Manager_Architecture Graphics_Architecture Connectivity_Architecture Kernel_Architecture Vendor_Layer_Team"

# Derive component path label (e.g. "vsi/kernel" or "boot")
component_path() {
    local file="$1"
    local rel="${file#$REPO_ROOT/}"
    echo "$rel" | sed 's|/metadata.yaml||'
}

# Map status to colour indicator
rag_icon() {
    case "$1" in
        GREEN) echo "$RAG_GREEN" ;;
        AMBER) echo "$RAG_AMBER" ;;
        RED)   echo "$RAG_RED" ;;
        *)     echo "⚪" ;;
    esac
}

for f in $METADATA_FILES; do
    comp=$(yaml_val "$f" "component")

    # Components with no vendor interface contract to review: halcompat is a
    # client-side helper header (no AIDL, no HFP). It still versions and
    # releases normally; it is just omitted from this report.
    case "$comp" in
        halcompat) continue ;;
    esac

    version=$(yaml_val "$f" "version")
    status=$(yaml_val "$f" "status")
    description=$(yaml_val "$f" "description")
    comp_type=$(yaml_val "$f" "type")
    priority=$(yaml_nested "$f" "notes" "priority")
    status_detail=$(yaml_nested "$f" "notes" "status_detail")
    action=$(yaml_nested "$f" "notes" "action")
    owners=$(yaml_nested "$f" "notes" "owners")
    risk=$(yaml_nested "$f" "notes" "risk")
    review_deadline=$(yaml_nested "$f" "lifecycle" "review_deadline")
    target_green=$(yaml_nested "$f" "lifecycle" "target_green_date")
    # Normalize YAML null (~) to empty so the ${var:-—} default triggers
    [ "$review_deadline" = "~" ] && review_deadline=""
    [ "$target_green" = "~" ] && target_green=""
    review_progress=$(yaml_review_progress "$f")
    path=$(component_path "$f")
    icon=$(rag_icon "$status")

    # sensor ships two cleanly separated sub-interfaces — motion and thermal —
    # each with its own HFP, and the programme tracks them as two capabilities
    # (component:motion_sensor / component:thermal_sensor). Render one dashboard
    # row per sub-interface so both show up. Report-only: the module stays one
    # (one metadata.yaml / interface.yaml / version); every row shares its
    # status, version and reviews. The sub-interface labels are read from the
    # snapshot's HFP directories, not hard-coded, so they track the interface.
    # Scoped to sensor by name: other multi-directory components (e.g. broadcast
    # demux/frontend) have no per-sub HFP and are not separate capabilities.
    row_paths="$path"
    if [ "$comp" = "sensor" ]; then
        subs=""
        for d in "$(dirname "$f")/current/com/rdk/hal/${comp}"/*/; do
            [ -d "$d" ] || continue
            ls "${d}"hfp-*.yaml >/dev/null 2>&1 || continue
            subs="${subs}${subs:+ }${comp}/$(basename "$d")"
        done
        [ -n "$subs" ] && row_paths="$subs"
    fi

    # Helper: append row to the correct SOC/OEM/Shared bucket
    append_row() {
        local soc_var="$1" oem_var="$2" shared_var="$3" the_row="$4"
        if [ "$comp_type" = "SOC" ]; then
            eval "${soc_var}=\"\${${soc_var}}\${the_row}\\n\""
        elif [ "$comp_type" = "OEM" ]; then
            eval "${oem_var}=\"\${${oem_var}}\${the_row}\\n\""
        else
            eval "${shared_var}=\"\${${shared_var}}\${the_row}\\n\""
        fi
    }

    # Helper: append review row to the correct SOC/OEM bucket
    append_review_row() {
        local soc_var="$1" oem_var="$2" the_row="$3"
        if [ "$comp_type" = "SOC" ]; then
            eval "${soc_var}=\"\${${soc_var}}\${the_row}\\n\""
        else
            eval "${oem_var}=\"\${${oem_var}}\${the_row}\\n\""
        fi
    }

    # One row per presentation path (one for most components; two for sensor).
    # Each presented capability counts once in the totals.
    for row_path in $row_paths; do
        TOTAL=$((TOTAL + 1))

        # Build row (AMBER/RED use full detail, with lifecycle dates — no Reviews column)
        row="| ${icon} | ${row_path} | ${version} | ${priority:-—} | ${status_detail:-—} | ${action:-—} | ${review_deadline:-—} | ${target_green:-—} | ${owners:-—} |"

        # Build GREEN row (per-team detail is in the Review Status section)
        green_row="| ${icon} | ${row_path} | ${version} | ${description:-—} | ${review_progress} | ${owners:-—} |"

        # Build review detail row with per-team columns
        detail_row="| ${icon} | ${row_path} | ${review_progress}"
        for team in $ALL_TEAMS; do
            team_status=$(yaml_reviewer_status "$f" "$team")
            detail_row="${detail_row} | $(review_icon "$team_status")"
        done
        detail_row="${detail_row} |"

        case "$status" in
            GREEN)
                GREEN_COUNT=$((GREEN_COUNT + 1))
                append_row GREEN_SOC_ROWS GREEN_OEM_ROWS GREEN_SHARED_ROWS "$green_row"
                append_review_row GREEN_SOC_REVIEW_ROWS GREEN_OEM_REVIEW_ROWS "$detail_row"
                # If component has a risk note, also list it in AMBER as a watch item
                if [ -n "$risk" ]; then
                    amber_row="| ${RAG_AMBER} | ${row_path} *(risk)* | ${version} | ${priority:-—} | ${status_detail:-—} | ${risk} | ${review_deadline:-—} | ${target_green:-—} | ${owners:-—} |"
                    append_row AMBER_SOC_ROWS AMBER_OEM_ROWS AMBER_SHARED_ROWS "$amber_row"
                fi
                ;;
            AMBER)
                AMBER_COUNT=$((AMBER_COUNT + 1))
                append_row AMBER_SOC_ROWS AMBER_OEM_ROWS AMBER_SHARED_ROWS "$row"
                append_review_row AMBER_SOC_REVIEW_ROWS AMBER_OEM_REVIEW_ROWS "${priority:-99}\t${detail_row}"
                ;;
            RED)
                RED_COUNT=$((RED_COUNT + 1))
                append_row RED_SOC_ROWS RED_OEM_ROWS RED_SHARED_ROWS "$row"
                append_review_row RED_SOC_REVIEW_ROWS RED_OEM_REVIEW_ROWS "${priority:-99}\t${detail_row}"
                ;;
        esac
    done
done

# Generate report. Written to a temporary file beside the report, which
# replaces it only when every write succeeded; any failed write exits non-zero
# so release.sh stops instead of staging a partial report (#1084).
FINAL_OUTPUT="$OUTPUT"
OUTPUT="$(mktemp "${FINAL_OUTPUT}.XXXXXX")" || { echo "generate_rag_report.sh: cannot create a temporary file beside ${FINAL_OUTPUT}" >&2; exit 1; }
# pipefail, so a failed stage inside a pipeline (e.g. sort before cut) also trips the trap.
set -o pipefail
trap 'echo "generate_rag_report.sh: writing ${FINAL_OUTPUT} failed" >&2; rm -f "$OUTPUT"; exit 1' ERR
cat > "$OUTPUT" << HEADER
# HAL Interface RAG Status Report

| | |
|---|---|
| **Generated** | ${TODAY} |
| **Components** | ${TOTAL} |
| ${RAG_GREEN} **GREEN** | ${GREEN_COUNT} |
| ${RAG_AMBER} **AMBER** | ${AMBER_COUNT} |
| ${RAG_RED} **RED** | ${RED_COUNT} |

---

## Summary

| Status | Count | Meaning |
|--------|-------|---------|
| ${RAG_GREEN} GREEN | **${GREEN_COUNT}** | Reviewed & Approved — Interface stable on develop |
| ${RAG_AMBER} AMBER | **${AMBER_COUNT}** | Under Active Ingestion — Will enter sprint review when ready |
| ${RAG_RED} RED | **${RED_COUNT}** | Not Started / Blocked — Strategy or definition required |

---

## ${RAG_GREEN} GREEN — Reviewed & Approved

### SOC Components

| | Component | Current Version | Description | Reviews | Owners |
|---|-----------|---------|-------------|---------|--------|
HEADER

echo -e "$GREEN_SOC_ROWS" >> "$OUTPUT"

cat >> "$OUTPUT" << 'GREEN_OEM'

### OEM Components

| | Component | Current Version | Description | Reviews | Owners |
|---|-----------|---------|-------------|---------|--------|
GREEN_OEM

echo -e "$GREEN_OEM_ROWS" >> "$OUTPUT"

if [ -n "$GREEN_SHARED_ROWS" ]; then
cat >> "$OUTPUT" << 'GREEN_SHARED'

### Shared

| | Component | Current Version | Description | Reviews | Owners |
|---|-----------|---------|-------------|---------|--------|
GREEN_SHARED
echo -e "$GREEN_SHARED_ROWS" >> "$OUTPUT"
fi

cat >> "$OUTPUT" << 'SECTION2'

---

## 🟡 AMBER — Under Active Ingestion

### SOC Components

| | Component | Current Version | Priority | Detail | Action Required | Review Deadline | Target GREEN | Owners |
|---|-----------|---------|----------|--------|-----------------|-----------------|--------------|--------|
SECTION2

printf '%b' "$AMBER_SOC_ROWS" | sed '/^$/d' | sort -t'|' -k5 -n >> "$OUTPUT"
echo "" >> "$OUTPUT"

cat >> "$OUTPUT" << 'AMBER_OEM'

### OEM Components

| | Component | Current Version | Priority | Detail | Action Required | Review Deadline | Target GREEN | Owners |
|---|-----------|---------|----------|--------|-----------------|-----------------|--------------|--------|
AMBER_OEM

printf '%b' "$AMBER_OEM_ROWS" | sed '/^$/d' | sort -t'|' -k5 -n >> "$OUTPUT"
echo "" >> "$OUTPUT"

if [ -n "$AMBER_SHARED_ROWS" ]; then
cat >> "$OUTPUT" << 'AMBER_SHARED'

### Shared

| | Component | Current Version | Priority | Detail | Action Required | Review Deadline | Target GREEN | Owners |
|---|-----------|---------|----------|--------|-----------------|-----------------|--------------|--------|
AMBER_SHARED
printf '%b' "$AMBER_SHARED_ROWS" | sed '/^$/d' | sort -t'|' -k5 -n >> "$OUTPUT"
echo "" >> "$OUTPUT"
fi

cat >> "$OUTPUT" << 'SECTION3'

---

## 🔴 RED — Not Started / Blocked

### SOC Components

| | Component | Current Version | Priority | Detail | Action Required | Review Deadline | Target GREEN | Owners |
|---|-----------|---------|----------|--------|-----------------|-----------------|--------------|--------|
SECTION3

printf '%b' "$RED_SOC_ROWS" | sed '/^$/d' | sort -t'|' -k5 -n >> "$OUTPUT"
echo "" >> "$OUTPUT"

cat >> "$OUTPUT" << 'RED_OEM'

### OEM Components

| | Component | Current Version | Priority | Detail | Action Required | Review Deadline | Target GREEN | Owners |
|---|-----------|---------|----------|--------|-----------------|-----------------|--------------|--------|
RED_OEM

printf '%b' "$RED_OEM_ROWS" | sed '/^$/d' | sort -t'|' -k5 -n >> "$OUTPUT"
echo "" >> "$OUTPUT"

if [ -n "$RED_SHARED_ROWS" ]; then
cat >> "$OUTPUT" << 'RED_SHARED'

### Shared

| | Component | Current Version | Priority | Detail | Action Required | Review Deadline | Target GREEN | Owners |
|---|-----------|---------|----------|--------|-----------------|-----------------|--------------|--------|
RED_SHARED
echo -e "$RED_SHARED_ROWS" >> "$OUTPUT"
fi

REVIEW_HEADER="| | Component | Progress | Arch | Prod | AV | Broadcast | Ctrl Mgr | Graphics | Connectivity | Kernel | Vendor |
|---|-----------|----------|------|------|-----|-----------|----------|----------|--------------|--------|--------|"

cat >> "$OUTPUT" << 'REVIEW_SECTION'

---

## Review Status by Component

**Column key:** Arch = Architecture · Prod = Product Architecture · AV = AV Architecture · Broadcast = Broadcast Team · Ctrl Mgr = Control Manager Architecture · Graphics = Graphics Architecture · Connectivity = Connectivity Architecture · Kernel = Kernel Architecture · Vendor = Vendor Layer Team. (Architecture and Product Architecture are the same organisational group reviewing as separate stakeholders.)

> ✅ Reviewed | 🔍 In Review | 🔁 Changes Requested | 🔄 Recheck | ☐ Pending | ➖ Abstained | N/A Not assigned

### SOC — 🟢 GREEN

REVIEW_SECTION

echo "$REVIEW_HEADER" >> "$OUTPUT"
printf '%b' "$GREEN_SOC_REVIEW_ROWS" >> "$OUTPUT"

cat >> "$OUTPUT" << 'SOC_AMBER_REVIEW'

### SOC — 🟡 AMBER

SOC_AMBER_REVIEW

echo "$REVIEW_HEADER" >> "$OUTPUT"
printf '%b' "$AMBER_SOC_REVIEW_ROWS" | sed '/^$/d' | sort -t$'\t' -k1 -n | cut -f2- >> "$OUTPUT"

cat >> "$OUTPUT" << 'SOC_RED_REVIEW'

### SOC — 🔴 RED

SOC_RED_REVIEW

echo "$REVIEW_HEADER" >> "$OUTPUT"
printf '%b' "$RED_SOC_REVIEW_ROWS" | sed '/^$/d' | sort -t$'\t' -k1 -n | cut -f2- >> "$OUTPUT"

cat >> "$OUTPUT" << 'OEM_GREEN_REVIEW'

### OEM — 🟢 GREEN

OEM_GREEN_REVIEW

echo "$REVIEW_HEADER" >> "$OUTPUT"
printf '%b' "$GREEN_OEM_REVIEW_ROWS" >> "$OUTPUT"

cat >> "$OUTPUT" << 'OEM_AMBER_REVIEW'

### OEM — 🟡 AMBER

OEM_AMBER_REVIEW

echo "$REVIEW_HEADER" >> "$OUTPUT"
printf '%b' "$AMBER_OEM_REVIEW_ROWS" | sed '/^$/d' | sort -t$'\t' -k1 -n | cut -f2- >> "$OUTPUT"

cat >> "$OUTPUT" << 'OEM_RED_REVIEW'

### OEM — 🔴 RED

OEM_RED_REVIEW

echo "$REVIEW_HEADER" >> "$OUTPUT"
printf '%b' "$RED_OEM_REVIEW_ROWS" | sed '/^$/d' | sort -t$'\t' -k1 -n | cut -f2- >> "$OUTPUT"

cat >> "$OUTPUT" << 'FOOTER'

---

## Reviewer Team Coverage

> **Note:** Architecture and Product_Architecture are the same organisational group reviewing as separate stakeholders, with members drawn from various teams.

| Team | Role | GitHub Team (add members here) |
| ---- | ---- | ------------------------------ |
| Architecture | All components | [hal-arch-reviewers](https://github.com/orgs/rdkcentral/teams/hal-arch-reviewers) |
| Product_Architecture | All components | [hal-product-arch-reviewers](https://github.com/orgs/rdkcentral/teams/hal-product-arch-reviewers) |
| AV_Architecture | Audio/Video pipeline components | [hal-av-arch-reviewers](https://github.com/orgs/rdkcentral/teams/hal-av-arch-reviewers) |
| Broadcast_Team | Broadcast/tuner components | [hal-broadcast-reviewers](https://github.com/orgs/rdkcentral/teams/hal-broadcast-reviewers) |
| Control_Manager_Architecture | Remote control & input management | [hal-control-manager-reviewers](https://github.com/orgs/rdkcentral/teams/hal-control-manager-reviewers) |
| Graphics_Architecture | Graphics, display & composition | [hal-graphics-arch-reviewers](https://github.com/orgs/rdkcentral/teams/hal-graphics-arch-reviewers) |
| Connectivity_Architecture | Bluetooth, Wi-Fi & connectivity | [hal-connectivity-arch-reviewers](https://github.com/orgs/rdkcentral/teams/hal-connectivity-arch-reviewers) |
| Kernel_Architecture | System, kernel, boot & platform | [hal-kernel-arch-reviewers](https://github.com/orgs/rdkcentral/teams/hal-kernel-arch-reviewers) |
| Vendor_Layer_Team | Vendor HAL implementation review | [rdk-halif-aidl-pr-review-team](https://github.com/orgs/rdkcentral/teams/rdk-halif-aidl-pr-review-team) |

---

### Version Key

Pre-baseline versions use the format `0.<generation>.<minor>.<patch>`:

| Field | Meaning | Bumped when |
|-------|---------|-------------|
| `0` | Pre-baseline prefix | Changes to AIDL integer at freeze |
| `generation` | ABI generation — incremented on any ABI-breaking change, however small | A change that breaks a client built against the previous release |
| `minor` | ABI-compatible enhancement counter | Non-breaking feature added |
| `patch` | Documentation or trivial fix counter | No interface change |

Post-baseline (frozen) versions use AIDL stable versioning: `1`, `2`, `3`... (100% backwards compatible, additive only).

---

### RAG Key

- 🟢 **GREEN** — Interface reviewed, approved and stable. Ready for implementation.
- 🟡 **AMBER** — Interface under active ingestion. Will enter sprint review when ready.
- 🔴 **RED** — Interface not yet started or blocked. Requires architecture strategy, AIDL definition, or team alignment.

---

*Report generated by `scripts/generate_rag_report.sh`*
FOOTER

trap - ERR
set +o pipefail
chmod 644 "$OUTPUT" && mv -f "$OUTPUT" "$FINAL_OUTPUT" \
    || { rm -f "$OUTPUT"; echo "generate_rag_report.sh: cannot replace ${FINAL_OUTPUT}" >&2; exit 1; }
echo "Report generated: ${FINAL_OUTPUT}"
