#!/usr/bin/env python3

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
"""pr_change_class.py - check a pull request's change-class label against the compiler.

For every component whose current/ the pull request touches, aidl_compat.py
compares the base checkout's current/ with the head's. The pull request's label
must be at least the highest class found, so a break is labelled while the pull
request is open, not discovered at the release. A label above the compiler is
accepted: behaviour can change behind an unchanged API. A label below it is
accepted only with "Change Class Override", a maintainer's decision that the
label stands against the compiler (#1016); the compiler's finding is still shown.

Labels map as release.sh reads them: "Major Change" (or the retired "Breaking
Change") is major, "Minor Change" minor, "documentation" bugfix, and no class
label is release.sh's default, minor.

Usage: pr_change_class.py --aidl <aidl> --base <base checkout> --base-ref <sha>
                          --labels <comma-separated> [--summary <file>] [--result <file>]

With --result, the label the pull request should carry is written there as
JSON ({"add": label or null, "remove": [labels]}) for the labeller workflow to
apply (#1105); a label it will add does not fail the check.

Writes a Markdown table to --summary (e.g. $GITHUB_STEP_SUMMARY) and stdout.
Exits 1 when the label is below the compiler's class without the override, and 2 when --aidl does not
run, since nothing can be classified without it. A component the
compiler cannot classify (its base does not build, say) is reported, not failed:
the release audit classifies it again at the cut.
"""

import argparse
import json
import os
import re
import subprocess
import sys

RANK = {"none": 0, "bugfix": 1, "minor": 2, "major": 3}
LABEL = {"major": "Major Change", "minor": "Minor Change", "bugfix": "documentation"}
OVERRIDE = "Change Class Override"
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)


def label_class(labels):
    names = {l.strip() for l in labels.split(",") if l.strip()}
    if names & {"Major Change", "Breaking Change"}:
        return "major", True
    if "Minor Change" in names:
        return "minor", True
    # New Interface is its own class (#973): the new component releases at
    # 0.1.0.0, and any existing component the PR also touches reads as minor.
    if "New Interface" in names:
        return "minor", True
    if "documentation" in names:
        return "bugfix", True
    return "minor", False


def label_names(labels):
    return {l.strip() for l in labels.split(",") if l.strip()}


def verdict(have, need, override):
    """Whether the check fails, and the line that says why."""
    below = RANK[need] > RANK[have]
    if below and override:
        return False, ("☑️ The compiler finds **%s**, above the label. Accepted by **%s**: "
                       "a maintainer has decided the label stands." % (need, OVERRIDE))
    if below:
        return True, ("❌ The compiler finds **%s**, above the label. Label this pull request "
                      "**%s**, or add **%s** if a maintainer has decided the label stands."
                      % (need, LABEL[need], OVERRIDE))
    return False, "✅ The label covers what the compiler found."


def changed_paths(base_ref):
    out = subprocess.run(["git", "-C", REPO, "diff", "--name-only", base_ref + "...HEAD"],
                         capture_output=True, text=True, check=True).stdout
    return [p for p in out.splitlines() if p]


def touched_components(paths):
    comps = set()
    for path in paths:
        m = re.match(r"^(.+?)/current/", path)
        if m and os.path.isfile(os.path.join(REPO, m.group(1), "current", "interface.yaml")):
            comps.add(m.group(1))
    return sorted(comps)


# Every label that already gives a pull request a change class on the board
# (scripts/project_interface_effect.py's MAPPING): a PR carrying one is classified.
CLASS_LABELS = {"CR", "Major Change", "Breaking Change", "New Interface", "Minor Change", "bug",
                "documentation", "scope:infrastructure", "Query"}
# Labels a raise replaces, as release.sh --sync-labels does: never New Interface or CR.
REPLACED = ("Major Change", "Breaking Change", "Minor Change")


def is_doc(path):
    return path.startswith("docs/") or path.endswith((".md", ".png", ".svg", ".jpg", ".drawio"))


def labelling(names, have, explicit, override, need, rows, paths):
    """The label to add, and the labels it replaces, so the PR carries its class (#1105).

    A label is raised to the compiler's class, never lowered: behaviour can change
    behind an unchanged API, so a class a person set above the compiler stands, as
    does one under Change Class Override. A component the compiler could not
    classify leaves the label to the release audit, unless the PR is already major.
    A PR touching no component's current/ is documentation when it changes only
    documents, otherwise scope:infrastructure.
    """
    if override:
        return None, []
    if not rows:
        if names & CLASS_LABELS:
            return None, []
        return ("documentation" if paths and all(is_doc(p) for p in paths)
                else "scope:infrastructure"), []
    if RANK[need] <= RANK["bugfix"] and names & CLASS_LABELS and not any(k == "new" for _c, k, _e in rows):
        # No interface change: a class already given (bug, infrastructure, ...) stands.
        return None, []
    if need == "major":
        want, rank = "Major Change", RANK["major"]
    elif any(k == "unknown" for _c, k, _e in rows):
        return None, []
    elif any(k == "new" for _c, k, _e in rows):
        want, rank = "New Interface", RANK["minor"]
    else:
        want = LABEL.get(need, "documentation")
        rank = max(RANK[need], RANK["bugfix"])
    if want in names or (explicit and rank < RANK[have]):
        return None, []
    if explicit and rank == RANK[have] and want != "New Interface":
        return None, []
    return want, [l for l in REPLACED if l in names and l != want]


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--aidl", required=True)
    ap.add_argument("--base", required=True)
    ap.add_argument("--base-ref", required=True)
    ap.add_argument("--labels", default="")
    ap.add_argument("--summary")
    ap.add_argument("--result", help="write the labels to add and remove as JSON, for the labeller")
    a = ap.parse_args(argv)

    try:
        probe = subprocess.run([a.aidl, "--help"], capture_output=True, text=True)
    except OSError as e:
        print("error: no aidl compiler at %s: %s" % (a.aidl, e), file=sys.stderr)
        return 2
    if probe.returncode != 0:
        print("error: aidl compiler at %s does not run: %s" % (a.aidl, probe.stderr.strip()),
              file=sys.stderr)
        return 2
    have, explicit = label_class(a.labels)
    names = label_names(a.labels)
    new_iface = "New Interface" in names
    override = OVERRIDE in names
    rows, need, unknown = [], "none", []
    paths = changed_paths(a.base_ref)
    for comp in touched_components(paths):
        if not os.path.isdir(os.path.join(a.base, comp, "current")):
            rows.append((comp, "new", "a new component starts at its initial release"))
            continue
        r = subprocess.run([sys.executable, os.path.join(HERE, "aidl_compat.py"), "--repo", REPO,
                            "--aidl", a.aidl, "--old-repo", a.base, comp, "current"],
                           capture_output=True, text=True)
        try:
            v = json.loads(r.stdout)
        except ValueError:
            rows.append((comp, "unknown", (r.stderr.strip().splitlines() or ["no output"])[-1]))
            unknown.append(comp)
            continue
        cls = v["recommended"]
        if cls == "unknown":
            unknown.append(comp)
        else:
            need = max(need, cls, key=lambda c: RANK[c])
        rows.append((comp, cls, "; ".join(v["evidence"][:3]) or "no interface change"))

    shown = LABEL[have] if explicit else "none (release.sh reads it as minor)"
    if new_iface and have == "minor" and "Minor Change" not in a.labels.split(","):
        shown = "New Interface"
    lines = ["### Change class: compiler vs label", "",
             "Label: **%s**" % shown, "",
             "| Component | Compiler | Evidence |", "| --- | --- | --- |"]
    lines += ["| `%s` | %s | %s |" % (c, k, e.replace("|", "\\|")) for c, k, e in rows]
    lines.append("")
    failed, line = verdict(have, need, override)
    add, remove = labelling(names, have, explicit, override, need, rows, paths)
    if a.result and add:
        # The labeller (pr-change-class-label.yml) applies it once this run ends.
        failed = False
        line = "🏷️ Labelling this pull request **%s**, the compiler's class." % add
        if remove:
            line += " It replaces %s." % ", ".join("**%s**" % l for l in remove)
    elif not rows:
        line = "No component's `current/` changed."
    lines.append(line)
    if override and rows and RANK[need] <= RANK[have]:
        lines.append("")
        lines.append("ℹ️ Labelled **%s**, but the label already covers the compiler: "
                     "remove the override." % OVERRIDE)
    new_comps = [c for c, k, _e in rows if k == "new"]
    if new_comps and not new_iface and "major" not in (need, have):
        lines.append("")
        lines.append("ℹ️ Adds a new component (%s): label this pull request **New Interface**."
                     % ", ".join("`%s`" % c for c in new_comps))
    elif new_iface and rows and not new_comps:
        lines.append("")
        lines.append("ℹ️ Labelled **New Interface**, but no component here is new.")
    if unknown:
        lines.append("")
        lines.append("⚠️ Not classified: %s. The release audit checks %s at the cut."
                     % (", ".join("`%s`" % c for c in unknown), "it" if len(unknown) == 1 else "them"))
    text = "\n".join(lines) + "\n"
    sys.stdout.write(text)
    if a.result:
        with open(a.result, "w") as fh:
            json.dump({"add": add, "remove": remove if add else []}, fh)
    if a.summary:
        with open(a.summary, "a") as fh:
            fh.write(text)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
