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

"""release_heatmap.py - the open work by component and due date, from GitHub.

Run at any time. It reads the open issues, their labels and milestones, and
the Priority and Interface Effect fields of project 41, and writes one markdown
page, the heatmap: components against the due dates of their open milestones,
earliest first, in one section per
priority (#1053). A component is a directory with a metadata.yaml, which holds
its version, priority, devices (stb, tv) and, where they are not
component:<directory>, the labels that point tickets at it. Repo-wide work has
its scope:infrastructure, scope:overview or documentation row. Every component
is listed, whether or not it has tickets. Milestones that share a due date
share a column, a date already past is flagged overdue, a ticket whose
milestone has no due date is under No date, and a ticket with no milestone is
under Triage required. Each cell lists
its tickets, most urgent first, with its open PRs below it, each showing
its change class and review state. A cell is amber when
any of its PRs is breaking, green when they are all compatible. A second
page, Backlog-Review, lists the issues open longer than a year, for review by
hand (#1061).

Priorities come from each component's metadata.yaml (`priority`, with `name`
and `devices`), so there is one place to change them. A ticket takes the
priority of its highest-priority component:* label; one with no component label
takes its repo-wide row's (documentation, scope:infrastructure, scope:overview:
P1). A label with no component directory yet, such as component:crypto, is shown
under Not yet prioritised while a ticket carries it.

--set-priority writes each open ticket's and PR's component priority into the
project's Priority field. P0 set by hand on a ticket is never lowered; on a
ticket with no component label only an empty Priority is filled in.

Usage:
    scripts/release_heatmap.py                 # print the page
    scripts/release_heatmap.py -o page.md      # write it to a file
    scripts/release_heatmap.py --publish       # push both pages to the wiki
    [--backlog-output page.md]                 # also write the backlog review page
    [--maintainer LOGIN ...]                   # raised by anyone else scores 2
    scripts/release_heatmap.py --set-priority [--dry-run]

Needs `gh`, logged in with read access to the repo and the project; --publish
also needs push access to the wiki, through the same login or WIKI_TOKEN, and
refuses a private project. The release-heatmap workflow runs it with the job's
own GITHUB_TOKEN, which can read the public project's items and push the wiki,
so no repository secret is needed (#986).
"""

import argparse
import datetime
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.parse

REPO = os.environ.get("GITHUB_REPOSITORY", "rdkcentral/rdk-halif-aidl")
OWNER, NAME = REPO.split("/")
PROJECT_NUMBER = int(os.environ.get("PROJECT_NUMBER", "41"))
WIKI_PAGE = "Release-Heatmap"
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

# The change classes are the project sync's: one mapping from labels to the
# Interface Effect, so this page and the board never read a label differently.
_spec = importlib.util.spec_from_file_location(
    "project_interface_effect", os.path.join(HERE, "project_interface_effect.py"))
pie = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pie)

BREAKING = {"Major", "CR-Major"}
PRIORITY_POINTS = {"P0": 5, "P1": 3, "P2": 1, "P3": 0}
NO_MILESTONE = "No milestone"
TRIAGE = "Triage required"   # the heading of the no-milestone column: untriaged work
NO_DATE = "No date"          # the heading of the column for milestones with no due date
UNCLASSIFIED = "PR not classified yet"   # an open PR with no change class
# What an issue changes, in its label's own colour on GitHub: documentation when labelled so,
# otherwise an interface. Neither is a change class: the PR's code decides whether an interface
# change is Major, Minor or New Interface.
ISSUE_KIND = {"Interface Change": "fbca04", "documentation": "c2e0c6"}
# An issue labelled Triage waits on a decision before work starts: a T leads its badge, in the
# label's GitHub colour, so it stands out wherever it sits.
NEEDS_TRIAGE = ("Triage", "T", "4d23df")
# The issue's Priority on the board, in the board option's colour (RED, ORANGE, BLUE, GRAY), so the
# badge reads as the board does; P? when it has none.
PRIORITY_COLOUR = {"P0": "cf222e", "P1": "bc4c00", "P2": "0969da", "P3": "6e7781"}
NO_PRIORITY = ("P?", "d0d7de")
# Change class -> badge letter and colour; the order is the legend's.
BADGE = {"Major": ("M", "d73a4a"), "CR-Major": ("CR", "8b0000"), "New Interface": ("NI", "8250df"),
         "Minor": ("m", "0969da"), "BugFix": ("B", "1a7f37"), "Documentation": ("D", "6e7781"),
         "Infrastructure": ("I", "bf8700"), "Query": ("Q", "bf3989"), UNCLASSIFIED: ("?", "d0d7de")}
REPO_WIDE = [("scope:infrastructure", "(infrastructure)"), ("scope:overview", "(overview)"),
             ("documentation", "(documentation)")]
UNPRIORITISED = {"priority": None, "title": "Not yet prioritised", "rows": [],
                 "about": "Components with no priority in their metadata.yaml, and labels with no "
                          "component directory yet."}
# The priority sections, in order, with the line under each heading.
PRIORITY_SECTIONS = [("P0", "P0 – Highest priority", "Worked on before everything else."),
                     ("P1", "P1 – Critical priority", "Worked on after P0."),
                     ("P2", "P2 – Medium priority", "Worked on after P1."),
                     ("P3", "P3 – Low priority", "Worked on after P2.")]
# The repo-wide rows, for work with no component directory to change: all P1.
REPO_WIDE_ROWS = {"(documentation)": "General documentation",
                  "(infrastructure)": "Repository infrastructure and CI/CD",
                  "(overview)": "HAL overview"}
# A component directory renamed since a release, by its old name: flash shipped as
# firmwareupdate, boot as bootreason.
RENAMED = {"flash": "firmwareupdate", "boot": "bootreason"}
# component:* labels of components that no longer exist: flash is firmwareupdate, cdm became drm,
# and factory was dropped. Not rows even while an old ticket still carries the label.
RETIRED = {"flash", "cdm", "factory"}
# The device classes in metadata.yaml's devices field, as the heatmap groups them.
DEVICE_GROUPS = [("stb", "tv"), ("stb",), ("tv",)]


TRANSIENT = re.compile(r"HTTP 50[234]")


def gh_json(args, retries=4, sleep=None):
    """Run gh and parse its JSON, retrying a transient 502, 503 or 504 (#1037)."""
    sleep = sleep or time.sleep
    for attempt in range(retries):
        r = subprocess.run(["gh"] + args, capture_output=True, text=True)
        if r.returncode == 0:
            return json.loads(r.stdout)
        if TRANSIENT.search(r.stderr) and attempt < retries - 1:
            sys.stderr.write("gh: %s; retrying\n" % r.stderr.strip())
            sleep(2 ** attempt)
            continue
        sys.stderr.write(r.stderr)
        raise subprocess.CalledProcessError(r.returncode, ["gh"] + args, r.stdout, r.stderr)


def graphql(query, **variables):
    args = ["api", "graphql", "-f", "query=" + query]
    for k, v in variables.items():
        if v is not None:
            args += ["-f", "%s=%s" % (k, v)]
    return gh_json(args)["data"]


PR_NODE = ("number url state isDraft reviewDecision reviewRequests{ totalCount } latestReviews{ totalCount } "
           "baseRefName createdAt labels(first:30){ nodes{ name } } "
           "repository{ isPrivate nameWithOwner }")

PR_FIELDS = """
          pageInfo{ hasNextPage endCursor }
          nodes{ %s }
""" % PR_NODE

# The PRs that mention a ticket without closing it (Refs #n, or a bare #n).
REF_FIELDS = """
          totalCount pageInfo{ hasNextPage endCursor }
          nodes{ ... on CrossReferencedEvent{ source{ ... on PullRequest{ %s title body } } } }
""" % PR_NODE

ISSUE_FIELDS = """
        number title url closedAt stateReason createdAt updatedAt
        closedByPullRequestsReferences(first:20,includeClosedPrs:true){ %s }
        author{ login }
        milestone{ title dueOn }
        labels(first:50){ nodes{ name } }
        participants{ totalCount }
        timelineItems(itemTypes:[CROSS_REFERENCED_EVENT],first:100){ %s }
        issueDependenciesSummary{ blocking }
        parent{ number }
""" % (PR_FIELDS, REF_FIELDS)

# The project's fields, read from the project's own item list: a workflow's
# GITHUB_TOKEN can read a public project's items, but not an issue's projectItems.
PROJECT_ITEMS = """
query($owner:String!,$number:Int!,$cursor:String){
  organization(login:$owner){ projectV2(number:$number){ items(first:100,after:$cursor){
    pageInfo{ hasNextPage endCursor }
    nodes{
      content{ ... on Issue{ number repository{ nameWithOwner } } }
      fieldValues(first:30){ nodes{
        ... on ProjectV2ItemFieldSingleSelectValue{ name field{ ... on ProjectV2SingleSelectField{ name } } }
      } }
    }
  } } }
}
"""

# The rest of one issue's closing PRs, for the rare ticket with more than a page.
MORE_PRS = """
query($owner:String!,$name:String!,$number:Int!,$cursor:String){
  repository(owner:$owner,name:$name){ issue(number:$number){
    closedByPullRequestsReferences(first:50,after:$cursor,includeClosedPrs:true){ %s }
  } }
}
""" % PR_FIELDS

# The rest of one issue's cross-references, for a ticket referenced more than a page of times.
MORE_REFS = """
query($owner:String!,$name:String!,$number:Int!,$cursor:String){
  repository(owner:$owner,name:$name){ issue(number:$number){
    timelineItems(itemTypes:[CROSS_REFERENCED_EVENT],first:100,after:$cursor){ %s }
  } }
}
""" % REF_FIELDS

ISSUES = """
query($owner:String!,$name:String!,$cursor:String){
  repository(owner:$owner,name:$name){
    issues(first:50,after:$cursor,states:[OPEN]){
      pageInfo{ hasNextPage endCursor }
      nodes{ %s }
    }
  }
}
""" % ISSUE_FIELDS



def fetch_issues(query=ISSUES, repo=REPO, **extra):
    owner, name = repo.split("/")
    out, cursor = [], None
    while True:
        page = graphql(query, owner=owner, name=name, cursor=cursor, **extra)["repository"]["issues"]
        for issue in page["nodes"]:
            complete_prs(issue, repo)
        out += page["nodes"]
        if not page["pageInfo"]["hasNextPage"]:
            return out
        cursor = page["pageInfo"]["endCursor"]


def complete_prs(issue, repo=REPO):
    owner, name = repo.split("/")
    for key, query in (("closedByPullRequestsReferences", MORE_PRS), ("timelineItems", MORE_REFS)):
        conn = issue[key]
        while conn["pageInfo"]["hasNextPage"]:
            more = gh_json(["api", "graphql", "-f", "query=" + query, "-f", "owner=" + owner, "-f", "name=" + name,
                            "-F", "number=%d" % issue["number"], "-f", "cursor=" + conn["pageInfo"]["endCursor"]])
            page = more["data"]["repository"]["issue"][key]
            conn["nodes"] += page["nodes"]
            conn["pageInfo"] = page["pageInfo"]


def version_key(title):
    nums = re.findall(r"\d+", title.split(" ")[0])
    return [int(n) for n in nums] or [10 ** 6]


def fetch_project():
    """The project's title and whether it is public."""
    q = "query($o:String!,$n:Int!){ organization(login:$o){ projectV2(number:$n){ title public } } }"
    data = gh_json(["api", "graphql", "-f", "query=" + q, "-f", "o=" + OWNER, "-F", "n=%d" % PROJECT_NUMBER])
    return ((data["data"].get("organization") or {}).get("projectV2")) or {"title": None, "public": False}


def metadata_dirs(root=ROOT):
    """Every directory, at any depth, with a metadata.yaml: the repo's components."""
    dirs = set()
    for here, subdirs, files in os.walk(root):
        subdirs[:] = [d for d in subdirs if not d.startswith(".") and d not in ("build-tools", "node_modules")]
        if "metadata.yaml" in files and here != root:
            dirs.add(os.path.relpath(here, root).replace(os.sep, "/"))
            subdirs[:] = []
    return dirs


def _labels_field(path):
    with open(path) as fh:
        m = re.search(r"^labels:[ \t]*\[(.*)\]", fh.read(), re.M)
    return [l.strip() for l in m.group(1).split(",") if l.strip()] if m else []


def label_map(root=ROOT):
    """{component label name: component directory}. A component's labels are component:<its
    directory>, unless its metadata.yaml names others in its labels field (bootreason's is
    component:boot; sensor's are component:motion_sensor and component:thermal_sensor)."""
    out = {}
    for d in metadata_dirs(root):
        for label in _labels_field(os.path.join(root, d, "metadata.yaml")) or ["component:" + d]:
            out[label[len("component:"):] if label.startswith("component:") else label] = d
    return out


_LABEL_MAPS = {}


def label_dirs(root=ROOT):
    """label_map(root), read once per root."""
    if root not in _LABEL_MAPS:
        _LABEL_MAPS[root] = label_map(root)
    return _LABEL_MAPS[root]


def row_name(label, dirs=None):
    """The heatmap row of a label: the component directory it names, or the bracketed
    repo-wide row. A label no metadata.yaml claims is its own row. `dirs` is the label map
    to use; by default, this checkout's."""
    if label.startswith("component:"):
        name = label[len("component:"):]
        return (label_dirs() if dirs is None else dirs).get(name, name)
    return dict(REPO_WIDE).get(label, label)


def read_priorities():
    """The priority sections, P0 to P3, each holding only the repo-wide rows (P1) until
    with_metadata adds every component from its metadata.yaml."""
    return [{"priority": pri, "title": title, "about": about,
             "rows": [{"name": n, "row": r} for r, n in REPO_WIDE_ROWS.items()] if pri == "P1" else []}
            for pri, title, about in PRIORITY_SECTIONS]


def rank_of(sections):
    """{row: priority number}; a row in no section ranks below them all."""
    return {r["row"]: int(s["priority"][1:]) for s in sections for r in s["rows"]}


def metadata(row, root=ROOT):
    """The component's version, priority, devices and RAG status from its metadata.yaml; {} without
    one. A priority of ~ is none; devices is a tuple in DEVICE_GROUPS order; status is GREEN, AMBER
    or RED, or None when unset."""
    path = os.path.join(root, row, "metadata.yaml")
    if row.startswith("(") or not os.path.exists(path):
        return {}
    with open(path) as fh:
        text = fh.read()
    field = lambda key: (re.search(r"^%s:[ \t]*(.*?)\s*$" % key, text, re.M) or [None, None])[1]
    priority = field("priority")
    devices = {d.strip().lower() for d in (field("devices") or "").strip("[]").split(",") if d.strip()}
    status = (field("status") or "").split(" ")[0].upper()
    return {"version": (field("version") or "").split(" ")[0] or None,
            "name": (field("name") or "").strip("\"'") or None,
            "priority": priority if priority and re.match(r"P\d$", priority) else None,
            "devices": tuple(d for d in DEVICE_GROUPS[0] if d in devices),
            "status": status if status in ("GREEN", "AMBER", "RED") else None}


# A component's metadata.yaml status, as a circle before its name. Circles, so they never read as
# the row's PR markers, which are squares.
STATUS_MARKER = {"GREEN": "🟢 ", "AMBER": "🟡 ", "RED": "🔴 "}


def status_marker(row, root=ROOT):
    """🟢, 🟡 or 🔴 before a component whose metadata.yaml status is GREEN, AMBER or RED. A component
    with no metadata.yaml on the branch yet (Crypto, while its interface is still in review) is RED:
    nothing about it is agreed. A repo-wide row, such as (infrastructure), has no status."""
    if row.startswith("("):
        return ""
    meta = metadata(row, root)
    return STATUS_MARKER.get(meta.get("status") if meta else "RED", "")


def version_of(row, root=ROOT):
    """The component's version from its metadata.yaml, or None."""
    return metadata(row, root).get("version")


def devices_of(row, root=ROOT):
    """The devices that use the component, as the heatmap shows them: STB, TV."""
    return ", ".join(d.upper() for d in metadata(row, root).get("devices", ()))


def all_components(root=ROOT, labels=()):
    """Every component: each directory with a metadata.yaml. Labels only point tickets at them;
    a repo with no metadata.yaml at all (linux_binder_idl) has its component:* labels, but the
    RETIRED ones, as its components instead. A label-only name with an open ticket still gets
    a row, from the ticket."""
    dirs = metadata_dirs(root)
    if dirs:
        return sorted(dirs)
    return sorted({l[len("component:"):] for l in labels if l.startswith("component:")} - RETIRED)


def fetch_labels():
    pages = gh_json(["api", "--paginate", "--slurp", "repos/%s/labels?per_page=100" % REPO])
    return [l["name"] for page in pages for l in page]


def device_order(row, root=ROOT):
    """Where a row sorts by its devices: STB and TV, then STB only, then TV only, then unknown."""
    devices = metadata(row, root).get("devices")
    return DEVICE_GROUPS.index(devices) if devices in DEVICE_GROUPS else len(DEVICE_GROUPS)


def with_metadata(sections, components, root=ROOT):
    """The priority sections with each component in the one its metadata.yaml's priority names,
    under the name it gives, and each section's rows grouped by device. The repo-wide rows stay
    where read_priorities puts them."""
    sections = [dict(s, rows=list(s["rows"])) for s in sections]
    names = {r["row"]: r["name"] for s in sections for r in s["rows"]}
    names.update({row: metadata(row, root)["name"] for row in components if metadata(row, root).get("name")})
    for row in components:
        want = metadata(row, root).get("priority")
        if not want:
            continue
        for s in sections:
            s["rows"] = [r for r in s["rows"] if r["row"] != row]
        sec = next((s for s in sections if s["priority"] == want), None)
        if sec is None:
            sec = {"priority": want, "title": want, "about": None, "rows": []}
            sections.append(sec)
            sections.sort(key=lambda s: s["priority"])
        sec["rows"].append({"name": names.get(row), "row": row})
    for s in sections:
        s["rows"].sort(key=lambda r: (r["row"].startswith("("), device_order(r["row"], root),
                                      (r["name"] or r["row"]).lower()))
    return sections


def fetch_milestones(repo=REPO):
    """Open milestones, in version order, with their due dates."""
    pages = gh_json(["api", "--paginate", "--slurp", "repos/%s/milestones?state=open&per_page=100" % repo])
    ms = [m for page in pages for m in page]
    return sorted(({"title": m["title"], "due": m["due_on"]} for m in ms), key=lambda m: version_key(m["title"]))


def fetch_project_fields(repo=REPO):
    """{issue number: {field: value}} for one repo's issues on the project."""
    nodes, cursor = [], None
    while True:
        args = ["api", "graphql", "-f", "query=" + PROJECT_ITEMS, "-f", "owner=" + OWNER,
                "-F", "number=%d" % PROJECT_NUMBER] + (["-f", "cursor=" + cursor] if cursor else [])
        page = gh_json(args)["data"]["organization"]["projectV2"]["items"]
        nodes += page["nodes"]
        if not page["pageInfo"]["hasNextPage"]:
            return item_fields(nodes, repo)
        cursor = page["pageInfo"]["endCursor"]


def item_fields(nodes, repo=REPO):
    out = {}
    for item in nodes:
        content = item.get("content") or {}
        # The project spans repositories: only the asked-for repo's issues count.
        if content.get("number") and (content.get("repository") or {}).get("nameWithOwner") == repo:
            out[content["number"]] = {v["field"]["name"]: v["name"]
                                      for v in item["fieldValues"]["nodes"] if v and v.get("field")}
    return out


def project_fields(issue):
    return issue.get("projectFields") or {}


def age_days(created, today):
    """Whole days from an ISO timestamp to today (YYYY-MM-DD), or None without both."""
    if not created or not today:
        return None
    try:
        return (datetime.date.fromisoformat(today[:10]) - datetime.date.fromisoformat(created[:10])).days
    except ValueError:
        return None


def age_text(days):
    if days is None:
        return "?"
    return "%dd" % days if days < 14 else "%dw" % (days // 7) if days < 365 else "%dy%s" % (
        days // 365, "+" if days % 365 >= 30 else "")


def classify(issue, maintainers, today, next_due, repo=REPO, dirs=None):
    labels = [l["name"] for l in issue["labels"]["nodes"]]
    fields = project_fields(issue)
    label_class = pie.class_of(labels)
    # Labels win, as in the project sync; the field fills in where none is set.
    # The issue's own class, kept for reference only: an issue cannot know its effect until its
    # PR's code exists, so only a PR sets the class shown or scored (#1053).
    effect = label_class or fields.get("Interface Effect")
    prs_open = open_prs(issue, repo)
    priority = (fields.get("Priority") or "").split(" ")[0] or None
    ms = issue["milestone"]
    due = ms["dueOn"][:10] if ms and ms["dueOn"] else None
    # This checkout's metadata.yaml maps this repo's labels; another repo's labels are their own rows.
    if dirs is None:
        dirs = label_dirs() if repo == REPO else {}
    # A retired component has no row: its tickets fall back as if they had no component label.
    comps = sorted({row_name(l, dirs) for l in labels
                    if l.startswith("component:") and l[len("component:"):] not in RETIRED})
    if not comps:
        # Repo-wide work has no component: its row comes from the scope or class label.
        comps = next(([row] for lbl, row in REPO_WIDE if lbl in labels), ["(no component)"])

    score, why = 0, []
    if priority in PRIORITY_POINTS and PRIORITY_POINTS[priority]:
        score += PRIORITY_POINTS[priority]; why.append(priority)
    if issue["issueDependenciesSummary"]["blocking"]:
        score += 3; why.append("blocks %d" % issue["issueDependenciesSummary"]["blocking"])
    login = (issue["author"] or {}).get("login", "")
    if maintainers and login not in maintainers:
        score += 2; why.append("raised by %s" % login)
    if ticket_class({"open_prs": prs_open}) in BREAKING:
        score += 2; why.append("breaking")
    if due and due < today:
        score += 2; why.append("overdue")
    elif due and due == next_due:
        score += 1; why.append("next due")
    if issue["participants"]["totalCount"] >= 3:
        score += 1; why.append("%d people" % issue["participants"]["totalCount"])
    if issue["timelineItems"]["totalCount"] >= 6:
        score += 1; why.append("%d refs" % issue["timelineItems"]["totalCount"])

    return {
        "number": issue["number"], "title": issue["title"], "url": issue["url"],
        "milestone": ms["title"] if ms else NO_MILESTONE, "due": due, "components": comps,
        "kind": "documentation" if "documentation" in labels else "Interface Change",
        "triage": NEEDS_TRIAGE[0] in labels,
        "parent": (issue.get("parent") or {}).get("number"),
        "effect": effect, "label_class": label_class, "field": fields.get("Interface Effect"),
        "priority": priority, "score": score, "why": why, "prs": pr_states(issue),
        "open_prs": prs_open, "ref_prs": ref_prs(issue, repo),
        "age": age_days(issue.get("createdAt"), today), "updated": (issue.get("updatedAt") or "")[:10],
    }


# PR state -> badge text and colour; the order is the legend's.
# The PR's state in GitHub's own words, as its pull request list and filters show it
# (is:draft, review:required, review:changes_requested, review:approved), so the page
# matches what anyone filtering on GitHub sees. "no reviewer" is a review that is
# required but that nobody has been asked for, or given.
# Short, so a PR badge is no wider than an issue badge: GitHub shrinks an image wider than its
# column. Each word stands for GitHub's state, as the legend says.
PR_STATE = {"draft": ("draft", "6e7781"), "noreviewer": ("no reviewer", "a40e26"),
            "open": ("review", "bf8700"), "changes": ("changes", "bc4c00"),
            "approved": ("approved", "1a7f37"), "merged": ("merged", "8250df")}
# GitHub's own name for each state, for the legend, so the page matches its filters.
PR_STATE_GITHUB = {"draft": "draft", "noreviewer": "review required, nobody asked",
                   "open": "review required", "changes": "changes requested", "approved": "approved"}
OPEN = ("draft", "noreviewer", "open", "changes", "approved")


def pr_state(p):
    """The badge state of one PR node: merged, closed, draft, approved, changes, open (review
    required) or noreviewer (review required, but none requested or given)."""
    if p["state"] == "MERGED":
        return "merged"
    if p["state"] == "CLOSED":
        return "closed"
    if p.get("isDraft"):
        return "draft"
    decided = {"APPROVED": "approved", "CHANGES_REQUESTED": "changes"}.get(p.get("reviewDecision"))
    if decided:
        return decided
    count = lambda key: (p.get(key) or {}).get("totalCount")
    if count("reviewRequests") == 0 and count("latestReviews") == 0:
        return "noreviewer"
    return "open"


def pr_entries(nodes):
    """Public PRs as badge entries, one per PR (by URL, so same-numbered PRs in other repos stay apart),
    newest first; closed unmerged PRs are left out."""
    out = {}
    for p in nodes:
        if not p or "number" not in p or (p.get("repository") or {}).get("isPrivate"):
            continue   # not a PR, or a private repository's PR, which never goes on the public wiki
        k = pr_state(p)
        # The same PR can arrive in several snapshots taken moments apart. Closed
        # and merged are final, so they win over an earlier or later open one.
        if (out.get(p["url"]) or {}).get("state") in ("closed", "merged"):
            continue
        labels = [l["name"] for l in ((p.get("labels") or {}).get("nodes") or [])]
        out[p["url"]] = {"number": p["number"], "url": p["url"], "state": k, "base": p.get("baseRefName"),
                         "effect": pie.class_of(labels), "created": p.get("createdAt")}
    return sorted((e for e in out.values() if e["state"] != "closed"), key=lambda p: (-p["number"], p["url"]))


def pr_states(issue):
    """The PRs that close the ticket (Closes #n, or linked under Development): the ones that resolve it."""
    return pr_entries((issue.get("closedByPullRequestsReferences") or {}).get("nodes") or [])


def ref_nodes(issue, repo=REPO):
    """The PR nodes in its repo that name the ticket with `Refs #n`. Any other mention (a quoted
    title, a "see #n") is not work on the ticket."""
    refs = [(e.get("source") or {}) for e in (issue.get("timelineItems") or {}).get("nodes") or []]
    names_it = re.compile(r"\bRefs\b:?\s+#%d\b" % issue["number"], re.I)
    return [p for p in refs if (p.get("repository") or {}).get("nameWithOwner") == repo
            and names_it.search("%s\n%s" % (p.get("title") or "", p.get("body") or ""))]


def ref_prs(issue, repo=REPO):
    """The ticket's `Refs #n` PRs, open or merged; a closed, unmerged one is not work on it."""
    return pr_entries(ref_nodes(issue, repo))


def open_prs(issue, repo=REPO):
    """The ticket's open PRs: those that close it, and those in its repo that name it with `Refs #n`."""
    closing = (issue.get("closedByPullRequestsReferences") or {}).get("nodes") or []
    return [p for p in pr_entries(closing + ref_nodes(issue, repo)) if p["state"] in OPEN]


def row_of(t, rank=None):
    """The one row a ticket is shown in: its highest-priority component, then the first alphabetically."""
    rank = rank or {}
    return min(t["components"], key=lambda c: (rank.get(c, 9), c))


def rows(tickets, rank=None):
    """Row names in display order: components first, then the bracketed catch-all rows."""
    return sorted({row_of(t, rank) for t in tickets}, key=lambda c: (c.startswith("("), c))


VERSION_COLOUR = "0969da"   # the version badge in a row heading, apart from the ticket badges' grey


def version_badge(v):
    """The component version as a badge: the wiki strips text colour, so colour comes from an image."""
    return "![%s](https://img.shields.io/badge/%s-%s)" % (
        v, urllib.parse.quote(v.replace("-", "--").replace("_", "__"), safe=""), VERSION_COLOUR)


def row_heading(row, name=None, root=ROOT):
    """The row's name, then on the next line its component version, as a badge, where it has one."""
    v = version_of(row, root)
    # A label with no component directory yet (component:crypto) has no name: capitalise its own.
    name = name or (row if row.startswith("(") else row[:1].upper() + row[1:])
    return "%s<br>Version: %s" % (name, version_badge(v)) if v else name


def column_heading(col, today=None):
    """A due date, flagged when it has already passed; the two catch-all columns as they are."""
    if col in (NO_DATE, TRIAGE) or not today or col >= today:
        return col
    return "⚠️ %s<br>overdue" % col


RELEASE_TAG = re.compile(r"^\d+\.\d+\.\d+$")


def _git(root, *args):
    r = subprocess.run(["git", "-C", root] + list(args), capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else ""


def release_history(root=ROOT, count=4):
    """The last `count` releases and the one before them, oldest first, with each component's
    version at each: {"tags": [...], "versions": {row: {tag: version}}}. None when the checkout
    has fewer than two release tags (a shallow clone has none)."""
    tags = sorted((t for t in _git(root, "tag").split() if RELEASE_TAG.match(t)), key=version_key)
    tags = tags[-(count + 1):]
    if len(tags) < 2:
        return None
    versions = {}
    for tag in tags:
        for path in _git(root, "ls-tree", "-r", "--name-only", tag).split():
            if not path.endswith("/metadata.yaml"):
                continue
            m = re.search(r"^version:\s*(\S+)", _git(root, "show", "%s:%s" % (tag, path)), re.M)
            d = path[:-len("/metadata.yaml")]
            d = RENAMED.get(d, d)
            if m:
                versions.setdefault(d, {})[tag] = m.group(1)
    return {"tags": tags, "versions": versions}


BACKLOG_PAGE = "Backlog-Review"
BACKLOG_DAYS = 365   # an issue open this long is listed for review (#1061)


DISCUSSIONS = """
query($owner:String!,$name:String!,$cursor:String){
  repository(owner:$owner,name:$name){
    discussions(first:100,after:$cursor,states:OPEN,orderBy:{field:CREATED_AT,direction:ASC}){
      pageInfo{ hasNextPage endCursor }
      nodes{ number title url createdAt updatedAt isAnswered category{ name isAnswerable } comments{ totalCount } }
    }
  }
}
"""
# A category that holds notices, not questions: never backlog.
NOT_DISCUSSED = {"Announcements"}


def fetch_discussions(today, repo=REPO):
    """The repo's open discussions, oldest first, as backlog rows."""
    owner, name = repo.split("/")
    out, cursor = [], None
    while True:
        page = graphql(DISCUSSIONS, owner=owner, name=name, cursor=cursor)["repository"]["discussions"]
        out += [discussion_row(d, today) for d in page["nodes"]
                if (d.get("category") or {}).get("name") not in NOT_DISCUSSED]
        if not page["pageInfo"]["hasNextPage"]:
            return out
        cursor = page["pageInfo"]["endCursor"]


def discussion_row(d, today):
    return {"number": d["number"], "title": d["title"], "url": d["url"],
            "category": (d.get("category") or {}).get("name") or "?",
            "age": age_days(d.get("createdAt"), today), "updated": (d.get("updatedAt") or "")[:10],
            "comments": (d.get("comments") or {}).get("totalCount", 0),
            # Only a discussion in an answerable category (Q&A) can be answered; for the rest
            # GitHub may still say false, so the category decides.
            "answered": ({True: "yes"}.get(d.get("isAnswered"), "no")
                         if (d.get("category") or {}).get("isAnswerable") else "—")}


def render_discussions(discussions):
    """Every open discussion, oldest first: each needs a conclusion, an issue, or closing."""
    ds = sorted(discussions, key=lambda d: (-(d["age"] or 0), d["number"]))
    lines = ["", "## Open discussions", "",
             "%d open discussions, oldest first. Each one needs an outcome: a conclusion written into it, "
             "an issue raised from it, or closing. A discussion is never closed automatically." % len(ds), ""]
    if not ds:
        return lines + ["None."]
    lines += [md_row(["Discussion", "Category", "Age", "Last activity", "Comments", "Answered"]),
              md_row(["---"] * 6)]
    for d in ds:
        lines.append(md_row(["[#%d %s](%s)" % (d["number"], d["title"].replace("|", "\\|"), d["url"]),
                             d["category"], age_text(d["age"]), d["updated"] or "?", str(d["comments"]),
                             d["answered"]]))
    return lines


def render_backlog(tickets, generated, days=BACKLOG_DAYS, discussions=None):
    """Every open issue older than `days` with no PR, oldest first, for review by hand: nothing is
    closed here. An issue with a PR, open or merged, has work on it and is not backlog. Then, when
    given, every open discussion."""
    old = sorted((t for t in tickets if (t.get("age") or 0) >= days and not t["prs"] and not t["open_prs"]
                  and not t.get("ref_prs")),
                 key=lambda t: (-t["age"], t["number"]))
    lines = ["# Backlog review", "",
             "_Generated %s by [`scripts/release_heatmap.py`](https://github.com/%s/blob/develop/"
             "scripts/release_heatmap.py). Do not edit it by hand._" % (generated, REPO), "",
             "%d open issues with no PR have been open for %d days or more. An issue open that long is probably "
             "not important: review each one, then close it or give it a milestone. Nothing here is "
             "closed automatically. The open work by component is on [Release heatmap](%s)." % (
                 len(old), days, WIKI_PAGE), ""]
    if not old:
        lines.append("None.")
    else:
        lines += [md_row(["Issue", "Title", "Component", "Milestone", "Age", "Last activity"]), md_row(["---"] * 6)]
        for t in old:
            lines.append(md_row([badge(t), t["title"].replace("|", "\\|"), ", ".join(t["components"]),
                                 TRIAGE if t["milestone"] == NO_MILESTONE else t["milestone"],
                                 age_text(t["age"]), t.get("updated") or "?"]))
    if discussions is not None:
        lines += render_discussions(discussions)
    return "\n".join(lines) + "\n"



# A date column's heading is padded with non-breaking spaces, so the column is never narrower than
# a badge: GitHub scales an image down to its column, which made the wider PR badges small.
# The dates take non-breaking hyphens too: a browser otherwise breaks 2026-12-14 at each hyphen,
# leaving the column as narrow as "2026-".
COLUMN_PAD = "&nbsp;" * 2
NB_HYPHEN = "\u2011"


def md_row(cells):
    """One markdown table row: as many cells as the header, whatever their content."""
    return "| " + " | ".join(cells) + " |"


def shield(label, message, colour, label_colour=None):
    # shields.io static badge: "-" and "_" are doubled, everything else URL-encoded.
    q = lambda s: urllib.parse.quote(s.replace("-", "--").replace("_", "__"), safe="")
    if message is None:   # one part only: the label, alone
        return "https://img.shields.io/badge/%s-%s" % (q(label), colour)
    url = "https://img.shields.io/badge/%s-%s-%s" % (q(label), q(message), colour)
    return url + ("?labelColor=" + label_colour if label_colour else "")


def ticket_class(t):
    """The ticket's change class: the strongest of its open PRs' (only a PR sets the class, #1053).
    None when no open PR is classified, or when there is no open PR: an issue's own labels or
    board field never set it, as an issue cannot know its effect until its PR's code exists."""
    classes = [p["effect"] for p in t.get("open_prs") or [] if p.get("effect") in pie.PRECEDENCE]
    return min(classes, key=pie.PRECEDENCE.index) if classes else None


def badge(t):
    """The issue as a badge: its priority, in the board's colour for it, then its number, coloured by
    what it changes: documentation, or else an interface. A T leads it, in purple, when it needs
    triage. An issue never shows a change class: the class is known only once a PR's code is
    compared, so only the PR badge below carries it (#1053)."""
    kind = t.get("kind") or "Interface Change"
    number = "#%d" % t["number"]
    priority = t.get("priority")
    lead, lead_colour = (priority, PRIORITY_COLOUR[priority]) if priority in PRIORITY_COLOUR else NO_PRIORITY
    alt = "%s %s, %s" % (number, kind, priority if lead != NO_PRIORITY[0] else "not prioritised")
    if t.get("triage"):
        lead, lead_colour = "%s %s" % (NEEDS_TRIAGE[1], lead), NEEDS_TRIAGE[2]
        alt += ", needs triage"
    return "[![%s](%s)](%s)" % (alt, shield(lead, number, ISSUE_KIND[kind], lead_colour), t["url"])


def class_letter(effect):
    """A change class's letter; a class added to the project after BADGE shows its full name."""
    return BADGE.get(effect or UNCLASSIFIED, (effect, None))[0]


def pr_badge(p):
    """The PR as a badge under its issue: an arrow and its change-class letter in the class's colour,
    then its review state in the state's colour. The PR is the only place a change class shows
    (#1053). Its number is left to the link and the alt text: the arrow ties it to the issue above."""
    word, colour = PR_STATE[p["state"]]
    effect = p.get("effect") or UNCLASSIFIED
    letter, class_colour = BADGE.get(effect, (effect, "57606a"))
    # The arrow is inside the badge, so it cannot wrap away from it; short, to fit a narrow column.
    return "[![PR %d %s %s](%s)](%s)" % (p["number"], effect, word,
                                         shield("↳ %s" % letter, word, colour, class_colour), p["url"])


def ticket(t):
    """The issue's badge, then each of its open PRs on the line below, marked ↳. A PR that resolves
    several issues is shown under each of them, so a PR is never left between two issues."""
    return under(badge(t), [pr_badge(p) for p in t["open_prs"]])


def under(ticket_badge, pr_badges):
    # On the line below, not beside: a narrow column would otherwise wrap a PR away from its ticket.
    return "<br>".join([ticket_badge] + pr_badges)


def legend():
    """The page's key: the change-class colours, the PR review states and the cell markers."""
    classes = " ".join("![%s](%s)" % (cls, shield(letter, cls, colour)) for cls, (letter, colour) in BADGE.items())
    states = " · ".join("![PR %s](%s) %s" % (PR_STATE[k][0], shield("↳", *PR_STATE[k]), PR_STATE_GITHUB[k])
                        for k in OPEN)
    return (classes + "\n\nPR, with GitHub's name for its review state: " + states + ". "
            "A PR sits under the issue it resolves; one resolving several issues is shown under each. "
            "A parent issue with an open PR stands for its sub-issues: they are not listed unless they "
            "have a PR of their own." +
            "\n\nIssue: its priority on the board, then its number. Priority: " +
            " ".join("![%s](%s)" % (p, shield(p, None, c)) for p, c in PRIORITY_COLOUR.items()) +
            " ![not prioritised](%s) none set. Number: " % shield(NO_PRIORITY[0], None, NO_PRIORITY[1]) +
            " ".join("![%s](%s)" % (k, shield("#n", k, c)) for k, c in ISSUE_KIND.items()) +
            " (an issue not labelled documentation changes an interface). "
            "![needs triage](%s) labelled Triage: a decision is needed before work starts. An issue shows what it changes, "
            "never its change class: that is known only once a PR's code is compared, so the letter is on "
            "the PR (↳)." % shield("T P1", "#n", ISSUE_KIND["Interface Change"], NEEDS_TRIAGE[2]) +
            "\n\nSquares are the coming changes, from the open issues and their PRs: 🟧 a Major or CR-Major PR is open · "
            "🟪 a new interface is coming: a New Interface PR is open, or the component is not yet released "
            "(version 0.0.x.x, or not on develop), so all its work, documentation included, is new · 🟩 every change is known to be compatible · "
            "⬜ an effect is not known yet (an interface issue with no PR, or a PR not classified), so it could "
            "still be a break · no square: no open ticket. "
            "On a component it covers the whole row, on a cell just that due date. "
            "Circles are the component's status in metadata.yaml, always shown first: 🟢 GREEN, stable · 🟡 AMBER · 🔴 RED, "
            "or not yet on develop.")


def new_interface(row, root=ROOT):
    """Whether the row is a component not yet released: no metadata.yaml on develop (Crypto), or a
    version still at 0.0.x.x (FFV, RF4CE, every VSI component). All its work is a new interface,
    documentation included: for VSI the documentation is the interface."""
    if row.startswith("("):
        return False
    version = metadata(row, root).get("version")
    return not version or version.startswith("0.0.")


def row_marker(tickets, new=False):
    """The component's own marker, from every open PR in its row: 🟧 a major change is coming,
    🟪 a new interface is, 🟩 only compatible changes are, ⬜ a PR has no class yet, nothing when no
    PR is open."""
    colour = cell_colour(tickets, new)
    return colour + " " if colour else ""


def coming_effects(tickets):
    """The effect of every coming change in the tickets: each open PR's class, and for an issue with
    no PR yet, Documentation when it is labelled so, otherwise None (an interface change whose class
    is unknown until its PR's code exists)."""
    out = []
    for t in tickets:
        if t["open_prs"]:
            out += [p.get("effect") for p in t["open_prs"]]
        else:
            out.append("Documentation" if t.get("kind") == "documentation" else None)
    return out


def cell_colour(tickets, new=False):
    """The coming change, as a square: 🟧 when any open PR is breaking; ⬜ when an effect is not known
    yet (an interface issue with no PR, or a PR with no class), as it could be a break; 🟪 when a PR
    adds a new interface; 🟩 when every change is known to be compatible; no square with no open
    ticket. Squares are only ever coming changes: the metadata.yaml status is a circle."""
    effects = coming_effects(tickets)
    if not effects:
        return ""
    if new:   # a component not yet released: nothing it changes can break anyone
        return "🟪"
    if any(e in BREAKING for e in effects):
        return "🟧"
    if not all(e in pie.PRECEDENCE and e != UNCLASSIFIED for e in effects):
        return "⬜"
    return "🟪" if "New Interface" in effects else "🟩"


def cell(tickets, new=False):
    """Every ticket in the cell as a class badge, most urgent first. In a component not yet released
    every issue is new-interface work, so a documentation issue there shows as an interface change."""
    if not tickets:
        return "·"
    if new:
        tickets = [dict(t, kind="Interface Change") for t in tickets]
    ranked = sorted(tickets, key=lambda t: (-t["score"], t["number"]))
    # An issue with a PR takes a line of its own, so its PR can only belong to it.
    body = flow([ticket(t) for t in ranked], [bool(t["open_prs"]) for t in ranked])
    colour = cell_colour(tickets, new)
    return "%s<br>%s" % (colour, body) if colour else body


def flow(items, alone):
    """Badges side by side; one marked alone gets a line of its own, so its PR never wraps away from it."""
    lines, run = [], []
    for item, own in zip(items, alone):
        if own:
            lines += [" ".join(run)] if run else []
            lines.append(item)
            run = []
        else:
            run.append(item)
    return "<br>".join(lines + ([" ".join(run)] if run else []))


def sectioned(tickets, sections, components, root=ROOT):
    """The page's sections: each priority's rows, then every other row under Not yet prioritised.
    A priority row is shown when it is a component, has an open ticket, or is a repo-wide row: a
    listed label with neither, such as Crypto with no open ticket, still ranks but is not shown."""
    rank = rank_of(sections)
    shown = set(components) | {row_of(t, rank) for t in tickets}
    rest = sorted(shown - set(rank), key=lambda c: (c.startswith("("), device_order(c, root), c))
    kept = [dict(s, rows=[r for r in s["rows"] if r["row"] in shown or r["row"].startswith("(")])
            for s in sections]
    other = dict(UNPRIORITISED, rows=[{"name": metadata(r, root).get("name"), "row": r} for r in rest])
    return [s for s in kept if s["rows"]] + ([other] if rest else []), rank



def due_dates(tickets, milestones):
    """Each milestone's due date, YYYY-MM-DD: the open milestones' own, else the date a ticket carries."""
    due = {t["milestone"]: t["due"][:10] for t in tickets if t.get("due")}
    due.update({m["title"]: m["due"][:10] for m in milestones if m["due"]})
    return due


def column_of(t, due):
    """The ticket's column: its milestone's due date, No date, or Triage required with no milestone."""
    if t["milestone"] == NO_MILESTONE:
        return TRIAGE
    return due.get(t["milestone"]) or NO_DATE


def date_columns(tickets, due, today=None):
    """The due dates the tickets use, earliest first, then No date, then Triage required, and each
    one's heading. Tickets on a closed milestone are expected under Triage required (see on_open_milestones)."""
    used = {column_of(t, due) for t in tickets}
    cols = sorted(used - {NO_DATE, TRIAGE}) + [c for c in (NO_DATE, TRIAGE) if c in used]
    return cols, {c: column_heading(c, today) for c in cols}


def on_open_milestones(tickets, milestones):
    """The tickets with any closed milestone taken off, so they show under No milestone, and the
    ones that were on a closed milestone. A closed milestone has no column: an open ticket on one
    is a fault, the work done but not closed or the milestone never moved."""
    open_titles = {m["title"] for m in milestones}
    stray = [t for t in tickets if t["milestone"] not in open_titles and t["milestone"] != NO_MILESTONE]
    return [dict(t, milestone=NO_MILESTONE) if t in stray else t for t in tickets], stray


def generated_note(generated, project_title, what):
    return ("_Generated %s by [`scripts/release_heatmap.py`](https://github.com/%s/blob/develop/"
            "scripts/release_heatmap.py) from %s and the [%s](https://github.com/orgs/%s/"
            "projects/%d) project. It updates itself when a ticket changes; do not edit it by "
            "hand._" % (generated, REPO, what, project_title, OWNER, PROJECT_NUMBER))


def under_parent(tickets):
    """The tickets without the sub-issues their parent's PR resolves: a sub-issue is left out when
    its parent is open and has an open PR, and the sub-issue has no open PR of its own (every one it
    has is also the parent's). The parent and its PR stand for it, so one PR is not repeated under
    each child. A sub-issue with a PR of its own still shows."""
    by_number = {t["number"]: t for t in tickets}
    def folded(t):
        parent = by_number.get(t.get("parent"))
        if not parent or not parent["open_prs"]:
            return False
        return {p["url"] for p in t["open_prs"]} <= {p["url"] for p in parent["open_prs"]}
    return [t for t in tickets if not folded(t)]


def render(tickets, milestones, generated, project_title="halif_aidl", sections=(), components=(), root=ROOT,
           history=None, backlog_page=None):
    tickets, stray = on_open_milestones(under_parent(tickets), milestones)
    today = generated[:10] if re.match(r"\d{4}-\d\d-\d\d", generated) else None
    due = due_dates(tickets, milestones)
    cols, short = date_columns(tickets, due, today)
    if history:
        # A component in the last release stays on the page until a release without it.
        last = history["tags"][-1]
        components = set(components) | {r for r, v in history["versions"].items() if last in v}
    groups, rank = sectioned(tickets, list(sections), components, root)
    lines = ["# Release heatmap", "", generated_note(generated, project_title, "the open issues"), ""]
    lines += [
        "**How to read it.** A row is a component, grouped by priority. A column is a due date; "
        "**No date** is a milestone without one, **Triage required** is no milestone. A cell lists "
        "its issues, most urgent first, each with its open PRs below it, marked ↳. Only a PR shows a "
        "change class: an arrow and its letter in the class's colour, then its review state; the badge links to the PR.", "",
        legend(),
    ]
    if stray:
        lines += ["", "⚠️ Open on a closed milestone, so shown under Triage required: " + ", ".join(
            "[#%d](%s) (%s)" % (t["number"], t["url"], t["milestone"]) for t in sorted(stray, key=lambda t: t["number"]))
            + ". Move each to an open milestone, or close it."]
    for sec in groups:
        lines += ["", "## " + sec["title"], ""] + ([sec["about"], ""] if sec["about"] else []) + [
            md_row(["Component", "Devices"] + [short[c].replace("-", NB_HYPHEN) + COLUMN_PAD for c in cols] + ["Total"]),
            md_row(["---"] * (len(cols) + 3))]
        in_sec = []
        for r in sec["rows"]:
            row = [t for t in tickets if row_of(t, rank) == r["row"]]
            in_sec += row
            new = new_interface(r["row"], root)
            lines.append(md_row([status_marker(r["row"], root) + row_marker(row, new) + row_heading(r["row"], r["name"], root), devices_of(r["row"], root)] + [
                cell([t for t in row if column_of(t, due) == c], new) for c in cols] + [str(len(row))]))
        lines.append(md_row(["**Tickets**", ""] + ["**%d**" % sum(1 for t in in_sec if column_of(t, due) == c)
                                                  for c in cols] + ["**%d**" % len(in_sec)]))

    if backlog_page:
        lines += ["", "Issues open longer than a year: [%s](%s)." % (backlog_page.replace("-", " "), backlog_page)]
    return "\n".join(lines) + "\n"


# Every open item on the project, issues and PRs alike, with its Priority.
PRIORITY_ITEMS = """
query($owner:String!,$number:Int!,$cursor:String){
  organization(login:$owner){ projectV2(number:$number){
    id
    field(name:"Priority"){ ... on ProjectV2SingleSelectField{ id options{ id name } } }
    items(first:100,after:$cursor){
      pageInfo{ hasNextPage endCursor }
      nodes{
        id
        fieldValueByName(name:"Priority"){ ... on ProjectV2ItemFieldSingleSelectValue{ name } }
        content{
          ... on Issue{ number issueState: state repository{ nameWithOwner } labels(first:50){ nodes{ name } } }
          ... on PullRequest{ number prState: state repository{ nameWithOwner } labels(first:50){ nodes{ name } } }
        }
      }
    }
  } }
}
"""

SET_PRIORITY = """
mutation($p:ID!,$i:ID!,$f:ID!,$o:String!){
  updateProjectV2ItemFieldValue(input:{projectId:$p,itemId:$i,fieldId:$f,value:{singleSelectOptionId:$o}}){
    projectV2Item{ id }
  }
}
"""


def wanted_priority(labels, current, sections):
    """The Priority an open ticket or PR should carry, or None to leave it as it is.

    Its highest-priority component's; with no component label, its repo-wide
    row's, but only where Priority is empty. P0 is a hand-set override.
    """
    if current == "P0":
        return None
    rank = rank_of(sections)
    comps = [row_name(l) for l in labels if l.startswith("component:")]
    if comps:
        ranks = [rank[c] for c in comps if c in rank]
    else:
        row = next((r for lbl, r in REPO_WIDE if lbl in labels), None)
        ranks = [rank[row]] if row in rank and not current else []
    want = "P%d" % min(ranks) if ranks else None
    return want if want != current else None


def set_priorities(dry_run, sections, out=sys.stdout):
    """Align every open ticket's and PR's Priority with its component's (#1053)."""
    items, cursor, project = [], None, None
    while True:
        args = ["api", "graphql", "-f", "query=" + PRIORITY_ITEMS, "-f", "owner=" + OWNER,
                "-F", "number=%d" % PROJECT_NUMBER] + (["-f", "cursor=" + cursor] if cursor else [])
        project = gh_json(args)["data"]["organization"]["projectV2"]
        items += project["items"]["nodes"]
        if not project["items"]["pageInfo"]["hasNextPage"]:
            break
        cursor = project["items"]["pageInfo"]["endCursor"]
    options = {o["name"].split(" ")[0]: o["id"] for o in project["field"]["options"]}
    changed = 0
    for item in items:
        c = item.get("content") or {}
        if (c.get("issueState") or c.get("prState")) != "OPEN" or (c.get("repository") or {}).get("nameWithOwner") != REPO:
            continue
        current = ((item.get("fieldValueByName") or {}).get("name") or "").split(" ")[0] or None
        want = wanted_priority([l["name"] for l in c["labels"]["nodes"]], current, sections)
        if not want:
            continue
        changed += 1
        out.write("#%d: %s -> %s\n" % (c["number"], current or "none", want))
        if not dry_run:
            gh_json(["api", "graphql", "-f", "query=" + SET_PRIORITY, "-f", "p=" + project["id"],
                     "-f", "i=" + item["id"], "-f", "f=" + project["field"]["id"], "-f", "o=" + options[want]])
    out.write("%d to change%s\n" % (changed, " (dry run)" if dry_run else ""))
    return changed


def wiki_git():
    """git with one credential helper: WIKI_TOKEN when set (CI), else the caller's gh login."""
    helper = ("!f(){ echo username=x-access-token; echo password=$WIKI_TOKEN; }; f"
              if os.environ.get("WIKI_TOKEN") else "!gh auth git-credential")
    return ["git", "-c", "credential.helper=", "-c", "credential.helper=" + helper]


def push(git, wiki, tries=3):
    """Push the wiki clone; when another publisher pushed first, rebase on it and try again."""
    for attempt in range(tries):
        if subprocess.run(git + ["-C", wiki, "push", "-q"]).returncode == 0:
            return
        if attempt + 1 < tries:
            subprocess.run(git + ["-C", wiki, "pull", "-q", "--rebase"], check=True)
    raise SystemExit("wiki: push rejected %d times" % tries)


def publish(pages):
    """Commit {wiki page: markdown} to the wiki repo in one commit; a no-op when nothing changed."""
    git = wiki_git()
    with tempfile.TemporaryDirectory() as tmp:
        wiki = os.path.join(tmp, "wiki")
        subprocess.run(git + ["clone", "-q", "--depth", "1",
                        "https://github.com/%s.wiki.git" % REPO, wiki], check=True)
        for name, page in pages.items():
            with open(os.path.join(wiki, name + ".md"), "w") as fh:
                fh.write(page)
            subprocess.run(["git", "-C", wiki, "add", name + ".md"], check=True)
        if subprocess.run(["git", "-C", wiki, "diff", "--cached", "--quiet"]).returncode == 0:
            print("wiki: %s unchanged" % ", ".join(pages))
            return
        subprocess.run(["git", "-C", wiki, "commit", "-q", "-m", "Update release heatmap"], check=True)
        push(git, wiki)
        for name in pages:
            print("wiki: https://github.com/%s/wiki/%s" % (REPO, name))


def parse_args(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("-o", "--output")
    ap.add_argument("--backlog-output", metavar="PATH", help="also write the backlog review page here")
    ap.add_argument("--publish", action="store_true")
    ap.add_argument("--maintainer", action="extend", nargs="+", default=[], metavar="LOGIN")
    ap.add_argument("--set-priority", action="store_true",
                    help="set each open ticket's and PR's project Priority from its component")
    ap.add_argument("--dry-run", action="store_true", help="with --set-priority: print, change nothing")
    return ap.parse_args(argv)


def main(argv):
    a = parse_args(argv)
    if a.set_priority:
        set_priorities(a.dry_run, with_metadata(read_priorities(), all_components()))
        return 0
    components = all_components(labels=fetch_labels())
    sections = with_metadata(read_priorities(), components)

    now = datetime.datetime.now(datetime.timezone.utc)
    today = now.strftime("%Y-%m-%d")
    milestones = fetch_milestones()
    upcoming = sorted(m["due"][:10] for m in milestones if m["due"] and m["due"][:10] >= today)
    next_due = upcoming[0] if upcoming else None
    fields = fetch_project_fields()
    with_fields = lambda issues: [dict(i, projectFields=fields.get(i["number"], {})) for i in issues]
    tickets = [classify(i, set(a.maintainer), today, next_due) for i in with_fields(fetch_issues())]
    project = fetch_project()
    generated = now.strftime("%Y-%m-%d %H:%M UTC")
    title = project["title"] or "project %d" % PROJECT_NUMBER
    page = render(tickets, milestones, generated, title, sections, components,
                  history=release_history(), backlog_page=BACKLOG_PAGE)
    backlog = render_backlog(tickets, generated, discussions=fetch_discussions(today))

    if a.output:
        with open(a.output, "w") as fh:
            fh.write(page)
    if a.backlog_output:
        with open(a.backlog_output, "w") as fh:
            fh.write(backlog)
    if a.publish:
        if not project["public"]:
            sys.exit("project %d is not public: its fields cannot go on the public wiki" % PROJECT_NUMBER)
        publish({WIKI_PAGE: page, BACKLOG_PAGE: backlog})
    if not a.output and not a.publish:
        sys.stdout.write(page)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
