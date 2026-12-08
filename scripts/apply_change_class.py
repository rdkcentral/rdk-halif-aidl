#!/usr/bin/env python3
"""Apply the change-class label that pr-change-class.yml recorded (#1105).

Run by pr-change-class-label.yml from the default branch, never from the pull
request. The artifact is untrusted and may be stale: label edits leave the
head SHA unchanged, so every decision is checked against the live labels
immediately before the edit. A label is only ever raised: a class a person
set, or a Change Class Override added after the check ran, always stands.

Environment: RESULT (artifact path), RUN_HEAD, GH_TOKEN, GH_REPO, and
GITHUB_OUTPUT (optional, receives labelled=1).
"""

import json
import os
import re
import subprocess
import sys

ADD = {"Major Change", "Minor Change", "New Interface", "documentation", "scope:infrastructure"}
REMOVE = {"Major Change", "Breaking Change", "Minor Change"}
OVERRIDE = "Change Class Override"
RANK = {"Major Change": 3, "Breaking Change": 3, "Minor Change": 2, "New Interface": 2,
        "documentation": 1, "scope:infrastructure": 1}


def decide(add, remove, have):
    """Return (labels to remove, reason to skip) for the live label set `have`."""
    if OVERRIDE in have:
        return [], "carries %s" % OVERRIDE
    if add in have:
        return [], "already carries %s" % add
    live = max((RANK[l] for l in have if l in RANK), default=0)
    if RANK[add] < live:
        return [], "a higher class is already set"
    return [l for l in remove if l in have and RANK[l] <= RANK[add]], None


def main():
    r = json.load(open(os.environ["RESULT"]))
    pr, head, add = r.get("pr"), r.get("head"), r.get("add")
    remove = r.get("remove") or []
    if not isinstance(pr, int) or isinstance(pr, bool) or not re.fullmatch(r"[0-9a-f]{40}", str(head)):
        sys.exit("malformed artifact")
    if head != os.environ["RUN_HEAD"]:
        sys.exit("artifact head %s is not the run's head" % head)
    if not add:
        print("#%d already carries its class" % pr)
        return
    if add not in ADD or not isinstance(remove, list) or not set(remove) <= REMOVE or add in remove:
        sys.exit("refusing labels: add %r remove %r" % (add, remove))

    def gh(*args):
        return subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout

    now = json.loads(gh("pr", "view", str(pr), "--json", "headRefOid,labels,state"))
    if now["state"] != "OPEN" or now["headRefOid"] != head:
        print("#%d moved on since the check; its next run labels it" % pr)
        return
    have = {l["name"] for l in now["labels"]}
    drop, why = decide(add, remove, have)
    if why:
        print("#%d left alone: %s" % (pr, why))
        return
    args = ["pr", "edit", str(pr), "--add-label", add]
    for l in drop:
        args += ["--remove-label", l]
    gh(*args)
    print("#%d labelled %s%s" % (pr, add, (", replacing " + ", ".join(drop)) if drop else ""))
    if os.environ.get("GITHUB_OUTPUT"):
        open(os.environ["GITHUB_OUTPUT"], "a").write("labelled=1\n")


if __name__ == "__main__":
    main()
