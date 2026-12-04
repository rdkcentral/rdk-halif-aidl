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

"""Keep the project's Interface Effect field and the repo change-class labels in sync.

The same classification lives on three surfaces that do not talk to each other:
a ticket's labels, its pull request's labels, and the project field. Any of them
can be edited, so the sync has to work out which one moved rather than assuming.

  Sync state
    Each project item carries the value this script last wrote, in the
    `Interface Effect Sync` text field. Comparing labels and field against that
    stored value identifies the surface that actually changed. Without it a
    board edit is indistinguishable from a stale field and gets reverted.

  Who wins
    - Only the labels moved      -> the field is rewritten.
    - Only the field moved       -> the label is applied to the ticket.
    - Both moved                 -> the labels win; the divergence is reported.
    - PR vs its linked issue     -> only the PR carries a change class (#1053).
                                    An issue is labelled `Interface Change` or
                                    `documentation`; its field shows the
                                    strongest class of the PRs that close it,
                                    and no class label is ever written to it.
                                    A PR with no class inherits nothing: the
                                    change-class check asks for one.
    - CR                         -> a governance marker, not a change class. It
                                    is written *with* `Major Change`, never
                                    instead of it: docs/governance/versioning-sop.md
                                    is explicit that `release.sh` reads
                                    `Major Change` for the bump and never reads
                                    `CR`, so replacing it would lose the bump.
    - New Interface              -> a class of its own, below Major and above
                                    Minor (#973). Adding a component breaks
                                    nothing, and a new component releases at
                                    0.1.0.0 whatever the label, so it carries
                                    no `Major Change`. A PR that also breaks an
                                    existing component is Major.

  Milestones
    Mirrored between a PR and its linked issues on the same rule, so a release
    view slicing on the milestone shows the whole of a release - the merged
    work included - rather than whichever side happened to be stamped.

  Scope
    Open tickets, plus closed ones still inside an open milestone. A closed
    ticket in a finished release is the record of what happened, and rewriting
    its labels a year later only generates notifications. `--all` includes it
    when that is genuinely wanted.

Subcommands:
  sync-item  --number N   one ticket and its linked issues (configure_pr.sh, merge_pr.sh)
  reconcile               every ticket, both directions (a full sweep, run by hand)
  check                   fail if the field options or labels have drifted

Auth: GH_TOKEN must hold `project` scope. The Actions GITHUB_TOKEN cannot read
or write organisation projects, so a PAT or App token is required.
"""

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request

API = "https://api.github.com/graphql"

ORG = os.environ.get("PROJECT_ORG", "rdkcentral")
PROJECT_NUMBER = int(os.environ.get("PROJECT_NUMBER", "41"))
REPO_OWNER, REPO_NAME = os.environ.get(
    "GITHUB_REPOSITORY", "rdkcentral/rdk-halif-aidl"
).split("/")
FIELD_NAME = os.environ.get("PROJECT_FIELD_NAME", "Interface Effect")
STATE_FIELD_NAME = os.environ.get("PROJECT_STATE_FIELD_NAME", "Interface Effect Sync")

# Option -> (colour, labels selecting it), most significant first. A CR is a
# major change by shape raised at programme level, so it outranks Major and is
# named CR-Major. A brand-new interface adds a component and breaks nothing,
# so it ranks below Major and above Minor (#973).
MAPPING = [
    ("CR-Major", "PURPLE", ["CR"]),
    ("Major", "RED", ["Major Change", "Breaking Change"]),
    ("New Interface", "ORANGE", ["New Interface"]),
    ("Minor", "BLUE", ["Minor Change"]),
    ("BugFix", "YELLOW", ["bug"]),
    ("Documentation", "GRAY", ["documentation"]),
    # Last, so it only classifies a ticket nothing else does: repo tooling that
    # is also a Minor Change still has a minor effect on the interface, and a
    # major change must never hide behind an infrastructure tag.
    ("Infrastructure", "GREEN", ["scope:infrastructure"]),
    # A tracking ticket with no work of its own: weaker than every real class.
    ("Query", "PINK", ["Query"]),
]

# Display order of the options on the board.
OPTION_ORDER = [
    "Major",
    "CR-Major",
    "New Interface",
    "Minor",
    "BugFix",
    "Documentation",
    "Infrastructure",
    "Query",
]

# Precedence, strongest first - MAPPING order is the precedence order.
PRECEDENCE = [option for option, _colour, _labels in MAPPING]

# Mapped labels that are never removed. `scope:infrastructure` says which part
# of the repo a ticket touches, not what it does to the interface: it is read to
# derive the Infrastructure option, but deleting it because somebody picked a
# class on the board would throw away triage information this sync does not own.
# The cost is that an infrastructure-only ticket cannot be cleared from the
# board - the label is still there, so the next sweep derives the value again.
# `Query` is kept for the same reason: further information is wanted, whatever
# the ticket's class turns out to be.
KEEP_ALWAYS = {"scope:infrastructure", "Query"}

# What a board selection writes back. CR-Major carries `Major Change` with it:
# the version bump is label-driven and `release.sh` only ever reads the change
# class, so a marker that replaced it would quietly turn a major release into a
# minor one. New Interface writes only itself: a new component releases at
# 0.1.0.0 whatever the label (docs/governance/versioning-sop.md).
#
# BugFix is the exception with no release meaning: it writes `bug`, which the
# bump logic does not read - a bugfix bump comes from `documentation` or from a
# linked issue of type Bug. Selecting BugFix on the board therefore classifies
# the ticket for people, not for the release. #827 decides whether the field or
# the labels drive the bump.
WRITEBACK_LABELS = {
    "CR-Major": ["CR", "Major Change"],
    "New Interface": ["New Interface"],
    "Major": ["Major Change"],
    "Minor": ["Minor Change"],
    "BugFix": ["bug"],
    "Documentation": ["documentation"],
    "Infrastructure": ["scope:infrastructure"],
    "Query": ["Query"],
}

# Every label the mapping owns: applying one means removing the others.
OWNED_LABELS = {label for _o, _c, labels in MAPPING for label in labels}

COLOUR_OF = {option: colour for option, colour, _l in MAPPING}
LABELS_OF = {option: labels for option, _c, labels in MAPPING}


class GraphQLError(RuntimeError):
    pass


def _token():
    tok = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if not tok:
        sys.exit("GH_TOKEN with `project` scope is required")
    return tok


def gql(query, variables=None, retries=5):
    """POST a GraphQL document, waiting out throttling and transient 5xx."""
    payload = json.dumps({"query": query, "variables": variables or {}}).encode()
    for attempt in range(retries):
        req = urllib.request.Request(
            API,
            data=payload,
            headers={
                "Authorization": f"bearer {_token()}",
                "Content-Type": "application/json",
                "User-Agent": "rdk-halif-aidl-project-sync",
            },
        )
        try:
            with urllib.request.urlopen(req) as resp:
                body = json.loads(resp.read())
        except urllib.error.HTTPError as exc:
            if exc.code in (502, 503, 504) and attempt < retries - 1:
                time.sleep(2**attempt)
                continue
            raise
        if "errors" in body:
            message = "; ".join(e.get("message", "?") for e in body["errors"])
            if "rate limit" in message.lower() and attempt < retries - 1:
                time.sleep(2**attempt * 5)
                continue
            raise GraphQLError(message)
        return body["data"]
    raise GraphQLError("retries exhausted")


def class_of(labels):
    """The option a set of labels selects, or None if it carries no mapped label."""
    names = set(labels)
    for option, _colour, mapped in MAPPING:
        if names & set(mapped):
            return option
    return None


# --------------------------------------------------------------------------
# project / repo lookups
# --------------------------------------------------------------------------

ITEM_FIELDS = """
  id
  effect: fieldValueByName(name:"%s"){
    ... on ProjectV2ItemFieldSingleSelectValue{ name }
  }
  synced: fieldValueByName(name:"%s"){
    ... on ProjectV2ItemFieldTextValue{ text }
  }
  project{ number }
"""


def _item_fields():
    return ITEM_FIELDS % (FIELD_NAME, STATE_FIELD_NAME)


class Project:
    """Ids for the project and the two fields this script maintains."""

    def __init__(self):
        data = gql(
            """
            query($org:String!,$number:Int!){
              organization(login:$org){
                projectV2(number:$number){
                  id
                  fields(first:60){
                    nodes{
                      ... on ProjectV2Field{ id name dataType }
                      ... on ProjectV2SingleSelectField{ id name options{ id name color } }
                    }
                  }
                }
              }
            }
            """,
            {"org": ORG, "number": PROJECT_NUMBER},
        )
        project = data["organization"]["projectV2"]
        if not project:
            sys.exit(f"project {ORG}/{PROJECT_NUMBER} is not visible to this token")
        self.id = project["id"]
        self.field_id = None
        self.state_field_id = None
        self.options = {}
        for node in project["fields"]["nodes"]:
            if not node:
                continue
            if node.get("name") == FIELD_NAME and "options" in node:
                self.field_id = node["id"]
                self.options = {o["name"]: o for o in node["options"]}
            elif node.get("name") == STATE_FIELD_NAME:
                self.state_field_id = node["id"]
        if not self.field_id:
            sys.exit(f"field {FIELD_NAME!r} not found on project {PROJECT_NUMBER}")
        if not self.state_field_id:
            sys.exit(
                f"text field {STATE_FIELD_NAME!r} not found on project "
                f"{PROJECT_NUMBER} — create it before running the sync"
            )


def add_item(project, content_id):
    data = gql(
        """
        mutation($project:ID!,$content:ID!){
          addProjectV2ItemById(input:{projectId:$project,contentId:$content}){ item{ id } }
        }
        """,
        {"project": project.id, "content": content_id},
    )
    return data["addProjectV2ItemById"]["item"]["id"]


def set_effect(project, item_id, option):
    gql(
        """
        mutation($p:ID!,$i:ID!,$f:ID!,$o:String!){
          updateProjectV2ItemFieldValue(input:{
            projectId:$p,itemId:$i,fieldId:$f,value:{singleSelectOptionId:$o}
          }){ projectV2Item{ id } }
        }
        """,
        {
            "p": project.id,
            "i": item_id,
            "f": project.field_id,
            "o": project.options[option]["id"],
        },
    )


def read_item(project, item_id):
    """Re-read one item's two fields, to check nothing moved under a sweep."""
    data = gql(
        """
        query($id:ID!){ node(id:$id){ ... on ProjectV2Item{ %s } } }
        """
        % _item_fields(),
        {"id": item_id},
    )
    return data.get("node")


def clear_effect(project, item_id):
    gql(
        """
        mutation($p:ID!,$i:ID!,$f:ID!){
          clearProjectV2ItemFieldValue(input:{projectId:$p,itemId:$i,fieldId:$f}){
            projectV2Item{ id }
          }
        }
        """,
        {"p": project.id, "i": item_id, "f": project.field_id},
    )


def set_state(project, item_id, value):
    gql(
        """
        mutation($p:ID!,$i:ID!,$f:ID!,$t:String!){
          updateProjectV2ItemFieldValue(input:{
            projectId:$p,itemId:$i,fieldId:$f,value:{text:$t}
          }){ projectV2Item{ id } }
        }
        """,
        {"p": project.id, "i": item_id, "f": project.state_field_id, "t": value or ""},
    )


_label_ids = {}


def label_id(name):
    if name not in _label_ids:
        data = gql(
            """
            query($owner:String!,$name:String!,$label:String!){
              repository(owner:$owner,name:$name){ label(name:$label){ id } }
            }
            """,
            {"owner": REPO_OWNER, "name": REPO_NAME, "label": name},
        )
        node = data["repository"]["label"]
        _label_ids[name] = node["id"] if node else None
    return _label_ids[name]


def remove_owned_labels(content_id, current_labels):
    """Strip every classification label, for a ticket cleared on the board."""
    ids = [
        label_id(name)
        for name in current_labels
        if name in OWNED_LABELS and name not in KEEP_ALWAYS
    ]
    ids = [i for i in ids if i]
    if not ids:
        return
    gql(
        """
        mutation($l:ID!,$ids:[ID!]!){
          removeLabelsFromLabelable(input:{labelableId:$l,labelIds:$ids}){ clientMutationId }
        }
        """,
        {"l": content_id, "ids": ids},
    )


def apply_labels(content_id, option, current_labels):
    """Apply every label an option implies, and strip only what it displaces.

    Returns False when a label the option needs does not exist in the repo, so
    the caller can leave the sync state alone and let the next sweep retry.
    """
    wanted = WRITEBACK_LABELS[option]
    missing = [name for name in wanted if not label_id(name)]
    if missing:
        print(f"    ! label(s) {missing} missing from the repo — skipped")
        return False

    additions = [label_id(name) for name in wanted if name not in current_labels]
    if additions:
        gql(
            """
            mutation($l:ID!,$ids:[ID!]!){
              addLabelsToLabelable(input:{labelableId:$l,labelIds:$ids}){ clientMutationId }
            }
            """,
            {"l": content_id, "ids": additions},
        )

    # A retired alias of the same class (Breaking Change for Major) is left
    # alone; only a label belonging to a class this option replaces is removed.
    keep = set(wanted) | set(LABELS_OF[option]) | KEEP_ALWAYS
    stale = [label_id(name) for name in current_labels if name in OWNED_LABELS and name not in keep]
    stale = [i for i in stale if i]
    if stale:
        gql(
            """
            mutation($l:ID!,$ids:[ID!]!){
              removeLabelsFromLabelable(input:{labelableId:$l,labelIds:$ids}){ clientMutationId }
            }
            """,
            {"l": content_id, "ids": stale},
        )
    return True


# --------------------------------------------------------------------------
# the sync itself
# --------------------------------------------------------------------------


def our_item(ticket):
    for item in ticket["projectItems"]["nodes"]:
        if item["project"]["number"] == PROJECT_NUMBER:
            return item
    return None


def pr_wins(winner, reason, prefer):
    """A linked issue's board edit gives way to its PR's class: the PR is the change."""
    if prefer and winner != prefer and reason == "board edit":
        return prefer, "PR wins over a board edit"
    return winner, reason


def same_repo_links(ticket):
    """The closing references in this repository: a cross-repo one is that repo's to sync."""
    nodes = (ticket.get("closingIssuesReferences") or {}).get("nodes") or []
    here = f"{REPO_OWNER}/{REPO_NAME}".lower()
    return [n for n in nodes if (n.get("repository") or {}).get("nameWithOwner", here).lower() == here]


def pr_classes(prs):
    """{issue node id: strongest class among the PRs that close it}."""
    out = {}
    for pr in prs:
        cls = class_of([n["name"] for n in pr["labels"]["nodes"]])
        if not cls:
            continue
        for issue in same_repo_links(pr):
            have = out.get(issue["id"])
            out[issue["id"]] = cls if have is None else min(have, cls, key=PRECEDENCE.index)
    return out


def strongest_class(issue, own=None):
    """The strongest class among an issue's open and merged closing PRs, and `own` (the class of
    the PR being synced). A closed, unmerged PR does not count. None when none is classified."""
    nodes = (issue.get("closedByPullRequestsReferences") or {}).get("nodes") or []
    classes = [class_of([l["name"] for l in (n.get("labels") or {}).get("nodes") or []])
               for n in nodes if n and n.get("state") != "CLOSED"]
    classes = [c for c in classes + [own] if c]
    return min(classes, key=PRECEDENCE.index) if classes else None


def resolve(labels_class, field_class, synced):
    """Which class wins, and why, given the three surfaces and the stored state.

    Returns (winner, reason). `winner` may be None when nothing is classified.
    """
    if labels_class == field_class:
        return labels_class, "agree"
    labels_moved = labels_class != synced
    field_moved = field_class != synced
    if field_moved and not labels_moved:
        # Someone classified it on the board: that is the new truth.
        return field_class, "board edit"
    if labels_moved and not field_moved:
        return labels_class, "label edit"
    if labels_moved and field_moved:
        return labels_class, "both moved, labels win"
    # Neither moved but they differ: the field was never written. Labels lead.
    return labels_class, "field never set"


def read_content(content_id):
    """Re-read an issue's or PR's labels and milestone."""
    data = gql(
        """
        query($id:ID!){ node(id:$id){
          ... on Issue{ milestone{ id } labels(first:100){ nodes{ name } } }
          ... on PullRequest{ milestone{ id } labels(first:100){ nodes{ name } } }
        } }
        """,
        {"id": content_id},
    )
    return data.get("node") or {}


def labels_moved(content_id, snapshot_labels):
    """True when a ticket's labels changed after the snapshot was taken."""
    fresh = read_content(content_id)
    if "labels" not in fresh:
        return False
    return {n["name"] for n in fresh["labels"]["nodes"]} != set(snapshot_labels)


def milestone_moved(content_id, snapshot_milestone):
    """True when a ticket's milestone changed after the snapshot was taken."""
    fresh = read_content(content_id)
    if not fresh:
        return False
    return ((fresh.get("milestone") or {}).get("id")) != ((snapshot_milestone or {}).get("id"))


def moved_since_read(project, item, field_class, synced, ticket=None, labels=None):
    """True when the board item, or the ticket's labels, changed after this
    snapshot was taken. Both feed the decision being written."""
    fresh = read_item(project, item["id"])
    if fresh is not None:
        fresh_class = (fresh.get("effect") or {}).get("name")
        fresh_state = (fresh.get("synced") or {}).get("text") or None
        if fresh_class != field_class or fresh_state != synced:
            return True
    return ticket is not None and labels_moved(ticket["id"], labels or [])


def sync_ticket(project, ticket, dry_run, report, prefer=None):
    """Bring one ticket's labels, project item and stored state into agreement.

    Returns "changed", "would-add", None for nothing to do, or "skipped" when
    the item moved while the sweep ran - the caller must then not propagate
    from this ticket's stale snapshot.
    """
    number = ticket["number"]
    labels = [n["name"] for n in ticket["labels"]["nodes"]]
    labels_class = class_of(labels)

    item = our_item(ticket)
    if item is None:
        if dry_run:
            report.append(f"#{number}: would add to project")
            return "would-add"
        item = {"id": add_item(project, ticket["id"]), "effect": None, "synced": None}
        report.append(f"#{number}: added to project")

    field_class = (item.get("effect") or {}).get("name")
    synced = (item.get("synced") or {}).get("text") or None

    # An option nobody mapped (a stale rename, or one added by hand on the
    # board) must not be resolved into a label lookup that raises.
    if field_class and field_class not in WRITEBACK_LABELS:
        report.append(f"#{number}: board value {field_class!r} is not in the mapping")
        return None

    # Only a PR fetches its closing references: anything else here is an issue.
    if "closingIssuesReferences" not in ticket:
        return sync_issue(project, ticket, item, labels_class, field_class, synced, dry_run, report, prefer)

    winner, reason = pr_wins(*resolve(labels_class, field_class, synced), prefer)

    if winner is None:
        # Nothing is classified in this snapshot. Check the board has not been
        # classified since the read before clearing, or before letting a PR with
        # linked issues inherit their class over a value someone just chose.
        has_links = bool((ticket.get("closingIssuesReferences") or {}).get("nodes"))
        to_clear = bool(field_class or synced or labels_class)
        if not dry_run and (to_clear or has_links):
            if moved_since_read(project, item, field_class, synced, ticket, labels):
                report.append(f"#{number}: skipped, the item moved while the sweep ran")
                return "skipped"
        # The classification is gone from whichever surface still held it.
        # Clearing only the field would leave the labels to restore it on the
        # next sweep, so clearing on the board has to take the labels with it.
        if to_clear:
            if not dry_run:
                if field_class:
                    clear_effect(project, item["id"])
                if labels_class:
                    remove_owned_labels(ticket["id"], labels)
                set_state(project, item["id"], "")
                # Keep the in-memory ticket in step, so propagation in the same
                # run sees the cleared state and does not reapply the old class.
                item["effect"] = None
                item["synced"] = None
                ticket["labels"]["nodes"] = [
                    {"name": name}
                    for name in labels
                    if name not in OWNED_LABELS or name in KEEP_ALWAYS
                ]
            report.append(f"#{number}: cleared, classification removed")
            return "changed"
        return None

    # A ticket carrying only `CR` already resolves to CR-Major, so comparing
    # classes alone would never add the `Major Change` that carries the bump.
    # Normalise whenever any label the option implies is absent.
    absent = [name for name in WRITEBACK_LABELS[winner] if name not in labels]
    needs_write = (
        winner != field_class or winner != labels_class or absent or winner != synced
    )

    # A sweep reads every ticket and then writes, so an event-driven run can
    # land in between and this snapshot goes stale. Re-read the item before the
    # first write and step aside if it moved - the next sweep sees the new value
    # rather than this one overwriting it.
    if needs_write and not dry_run:
        if moved_since_read(project, item, field_class, synced, ticket, labels):
            report.append(f"#{number}: skipped, the item moved while the sweep ran")
            return "skipped"

    actions = []
    labels_written = True
    if winner != field_class:
        if not dry_run:
            set_effect(project, item["id"], winner)
        actions.append(f"field->{winner}")
    if winner != labels_class or absent:
        if not dry_run:
            labels_written = apply_labels(ticket["id"], winner, labels)
        actions.append(f"label->{'+'.join(WRITEBACK_LABELS[winner])}")
    # Record the sync only once the writes landed: a label that could not be
    # written must be retried by the next sweep, not marked as done.
    if winner != synced and labels_written and not dry_run:
        set_state(project, item["id"], winner)

    # Keep the in-memory ticket in step with what was just written, so a second
    # pass over the same ticket in one run sees the new state rather than
    # re-deriving from stale values (or tripping the moved-under-us check).
    if actions and not dry_run:
        item["effect"] = {"name": winner}
        if labels_written:
            item["synced"] = {"text": winner}
            kept = {
                name
                for name in labels
                if name not in OWNED_LABELS or name in KEEP_ALWAYS
            }
            ticket["labels"]["nodes"] = [
                {"name": name} for name in sorted(kept | set(WRITEBACK_LABELS[winner]))
            ]

    if actions:
        report.append(f"#{number}: {', '.join(actions)} ({reason})")
        return "changed"
    return None


# The stored state of an issue value taken from its PRs carries this mark, so a later sync can
# tell it from one someone chose on the board, which must stand however many syncs run.
FROM_PRS = " (from its PRs)"


def issue_pr_class(issue_id):
    """The strongest class of the open and merged PRs that close the issue, read now: the sweep's
    own PR list holds only PRs in scope, so an issue's PR in a finished release is not in it."""
    node = gql(
        """
        query($id:ID!){ node(id:$id){ ... on Issue{
          closedByPullRequestsReferences(first:50,includeClosedPrs:true){
            nodes{ state labels(first:50){nodes{name}} } } } } }
        """,
        {"id": issue_id},
    )["node"]
    return strongest_class(node or {})


def issue_class(ticket, labels_class, field_class, synced, prefer):
    """(class, reason, state) for an issue's field: the strongest class of the PRs that close it,
    else whatever its labels or the board last said. A class of None leaves the field as it is;
    "" clears it. `state` is what to store, marked when the value came from the PRs.

    A value taken from the PRs whose PRs no longer have a class (checked against the issue's own
    PRs, not only those in the sweep) is cleared. A value someone chose on the board is never
    marked, so it stands."""
    if prefer:
        return prefer, "from its PRs", prefer + FROM_PRS
    from_prs = bool(synced) and synced.endswith(FROM_PRS)
    plain = synced[: -len(FROM_PRS)] if from_prs else synced
    if from_prs and labels_class is None and field_class == plain:
        now = issue_pr_class(ticket["id"])
        if now:
            return now, "from its PRs", now + FROM_PRS
        return "", "its PRs' class is gone", ""
    winner, reason = resolve(labels_class, field_class, plain)
    return winner, reason, winner


def sync_issue(project, ticket, item, labels_class, field_class, synced, dry_run, report, prefer):
    """Set an issue's field; never its labels (#1053). The change class is the PR's: an issue
    says only Interface Change or documentation, and its field shows its PRs' class."""
    winner, reason, state = issue_class(ticket, labels_class, field_class, synced, prefer)
    if winner is None or (winner == (field_class or "") and state == (synced or "")):
        return None
    if not dry_run:
        if moved_since_read(project, item, field_class, synced):
            report.append(f"#{ticket['number']}: skipped, the item moved while the sweep ran")
            return "skipped"
        if winner == "":
            clear_effect(project, item["id"])
        elif winner != field_class:
            set_effect(project, item["id"], winner)
        set_state(project, item["id"], state)
        item["effect"] = {"name": winner} if winner else None
        item["synced"] = {"text": state} if state else None
    if winner == (field_class or ""):
        return None
    report.append(f"#{ticket['number']}: " + (f"field->{winner}" if winner else "field cleared") + f" ({reason})")
    return "changed"


def set_milestone(node_id, milestone_id, is_pr):
    mutation = (
        "mutation($id:ID!,$m:ID){updatePullRequest(input:{pullRequestId:$id,"
        "milestoneId:$m}){clientMutationId}}"
        if is_pr
        else "mutation($id:ID!,$m:ID){updateIssue(input:{id:$id,milestoneId:$m})"
        "{clientMutationId}}"
    )
    gql(mutation, {"id": node_id, "m": milestone_id})


def mirror_milestone(pr, linked, dry_run, report):
    """Keep a PR and its linked issues on the same milestone, PR first.

    A release view slices on the milestone, so a PR stamped for the release
    whose issue is not (or the reverse) leaves half the release invisible.
    """
    # Settle on the source before touching anything, so a PR with no milestone
    # and several linked issues does not adopt one and leave the earlier issues
    # outside the release view.
    pr_milestone = pr.get("milestone")
    source = pr_milestone or next(
        (issue["milestone"] for issue in linked if issue.get("milestone")), None
    )
    if not source:
        return

    # Each write re-reads its target first: a milestone someone set while the
    # sweep ran is newer than this snapshot, so it is left for the next sweep.
    if not pr_milestone:
        if not dry_run:
            if milestone_moved(pr["id"], pr_milestone):
                report.append(f"PR #{pr['number']}: milestone skipped, it moved while the sweep ran")
                return
            set_milestone(pr["id"], source["id"], is_pr=True)
        pr["milestone"] = source
        report.append(f"PR #{pr['number']}: milestone -> {source['title']} (inherited)")

    for issue in linked:
        issue_milestone = issue.get("milestone")
        if not issue_milestone or issue_milestone["title"] != source["title"]:
            if not dry_run:
                if milestone_moved(issue["id"], issue_milestone):
                    report.append(f"#{issue['number']}: milestone skipped, it moved while the sweep ran")
                    continue
                set_milestone(issue["id"], source["id"], is_pr=False)
            report.append(
                f"#{issue['number']}: milestone -> {source['title']} "
                f"(from PR #{pr['number']})"
            )


def propagate_pr_to_issues(pr, dry_run, report):
    """Mirror the PR's milestone onto its linked issues.

    The change class goes no further than the PR (#1053): an issue's field is
    set from its PRs' classes by sync_issue, and no class label is written to
    the issue, nor inherited from it by a PR with none. Returns the linked
    issues, whose fields the caller brings up to the PR's class.
    """
    linked = same_repo_links(pr)
    if not linked:
        return []
    mirror_milestone(pr, linked, dry_run, report)
    return [issue["id"] for issue in linked]


TICKET_QUERY = """
query($owner:String!,$name:String!,$cursor:String){
  repository(owner:$owner,name:$name){
    %(kind)s(first:50,after:$cursor,states:[%(states)s]){
      pageInfo{ hasNextPage endCursor }
      nodes{
        id number state
        milestone{ id title state }
        labels(first:50){ nodes{ name } }
        %(links)s
        projectItems(first:20,includeArchived:false){ nodes{ %(item)s } }
      }
    }
  }
}
"""

LINKS = """
        closingIssuesReferences(first:10){
          nodes{ id number repository{ nameWithOwner } milestone{ id title state } labels(first:50){ nodes{ name } } }
        }
"""


def fetch(kind, states, links):
    cursor = None
    while True:
        data = gql(
            TICKET_QUERY
            % {
                "kind": kind,
                "states": states,
                "links": LINKS if links else "",
                "item": _item_fields(),
            },
            {"owner": REPO_OWNER, "name": REPO_NAME, "cursor": cursor},
        )
        block = data["repository"][kind]
        for node in block["nodes"]:
            yield node
        if not block["pageInfo"]["hasNextPage"]:
            return
        cursor = block["pageInfo"]["endCursor"]


def in_scope(ticket, everything):
    """Open work, plus closed work still inside an open milestone.

    A closed ticket in a finished release is the record of what happened;
    rewriting its labels once the release has shipped only sends notifications
    to everyone who touched it.
    """
    if everything:
        return True
    if ticket.get("state") == "OPEN":
        return True
    milestone = ticket.get("milestone")
    return bool(milestone and milestone.get("state") == "OPEN")


def cmd_reconcile(args):
    project = Project()
    missing = [o for o in OPTION_ORDER if o not in project.options]
    if missing:
        sys.exit(f"field is missing options {missing} — run `check` first")

    report = []
    prs = [
        pr
        for pr in fetch("pullRequests", "OPEN,CLOSED,MERGED", links=True)
        if in_scope(pr, args.all)
    ]
    settled = []
    for pr in prs:
        # The PR's own surfaces settle first. Propagating an inherited label
        # before that would make a board edit on the PR look like a label edit,
        # and the linked issue's class would quietly win.
        if sync_ticket(project, pr, args.dry_run, report) == "skipped":
            continue   # stale snapshot: the next sweep propagates from fresh values
        before = class_of([n["name"] for n in pr["labels"]["nodes"]])
        propagate_pr_to_issues(pr, args.dry_run, report)
        if class_of([n["name"] for n in pr["labels"]["nodes"]]) != before:
            if sync_ticket(project, pr, args.dry_run, report) == "skipped":
                continue
        settled.append(pr)   # only a PR read fresh may overrule its issues' board values

    issues = [
        issue
        for issue in fetch("issues", "OPEN,CLOSED", links=False)
        if in_scope(issue, args.all)
    ]
    prefer = pr_classes(settled)
    for ticket in issues:
        sync_ticket(project, ticket, args.dry_run, report, prefer=prefer.get(ticket["id"]))

    for line in report:
        print(f"  {line}")
    seen = len(prs) + len(issues)
    headline = f"{seen} tickets in scope, {len(report)} change(s)"
    print(f"\n{headline}")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as handle:
            handle.write(f"### Interface Effect sync\n\n{headline}\n\n")
            for line in report[:100]:
                handle.write(f"- {line}\n")


def cmd_sync_item(args):
    project = Project()
    data = gql(
        """
        query($owner:String!,$name:String!,$number:Int!){
          repository(owner:$owner,name:$name){
            issueOrPullRequest(number:$number){
              ... on Issue{ id number milestone{ id title } labels(first:50){nodes{name}}
                closedByPullRequestsReferences(first:50,includeClosedPrs:true){
                  nodes{ state labels(first:50){nodes{name}} } }
                projectItems(first:20,includeArchived:false){nodes{ %(item)s }} }
              ... on PullRequest{ id number milestone{ id title } labels(first:50){nodes{name}}
                %(links)s
                projectItems(first:20,includeArchived:false){nodes{ %(item)s }} }
            }
          }
        }
        """
        % {"item": _item_fields(), "links": LINKS},
        {"owner": REPO_OWNER, "name": REPO_NAME, "number": args.number},
    )
    ticket = data["repository"]["issueOrPullRequest"]
    if not ticket:
        sys.exit(f"#{args.number} not found")

    report = []
    # Same ordering as the sweep: this ticket's own surfaces first, so an edit
    # made on the board is not mistaken for a label edit once propagation runs.
    # --labels-win: the caller's labels are the decision (release.sh after a cut),
    # so a board value that differs is repaired, never adopted.
    own = class_of([n["name"] for n in ticket["labels"]["nodes"]]) if args.labels_win else None
    if "closingIssuesReferences" not in ticket:
        # An issue synced directly takes its PRs' class, as it does when one of its PRs is synced.
        own = strongest_class(ticket) or own
    # A skipped sync exits non-zero: with no scheduled sweep to retry it, the
    # caller (merge_pr.sh, release.sh) has to know the work is incomplete.
    if sync_ticket(project, ticket, args.dry_run, report, prefer=own) == "skipped":
        for line in report:
            print(f"  {line}")
        sys.exit(f"#{args.number}: skipped, it moved while syncing; run sync-item again")
    skipped = []
    before = class_of([n["name"] for n in ticket["labels"]["nodes"]])
    touched = propagate_pr_to_issues(ticket, args.dry_run, report)
    if class_of([n["name"] for n in ticket["labels"]["nodes"]]) != before:
        if sync_ticket(project, ticket, args.dry_run, report, prefer=own) == "skipped":
            skipped.append(args.number)

    # Every linked issue gets its own item synced, not only one whose labels
    # just changed: an issue already carrying the PR's class can still have no
    # project item or an unset field, and there is no sweep to repair it.
    # Fetched by node id, not number: a number is only unique within one repository.
    linked = [n["id"] for n in same_repo_links(ticket)]
    prefer = class_of([n["name"] for n in ticket["labels"]["nodes"]]) if "closingIssuesReferences" in ticket else None
    for node_id in dict.fromkeys(touched + linked):
        follow = gql(
            """
            query($id:ID!){
              node(id:$id){ ... on Issue{ id number labels(first:50){nodes{name}}
                closedByPullRequestsReferences(first:50,includeClosedPrs:true){
                  nodes{ state labels(first:50){nodes{name}} } }
                projectItems(first:20,includeArchived:false){nodes{ %s }} } }
            }
            """
            % _item_fields(),
            {"id": node_id},
        )["node"]
        # The issue's field is the strongest of all its PRs, not only this one: syncing a Minor
        # PR must not lower an issue another, Major PR also closes.
        if follow and sync_ticket(project, follow, args.dry_run, report,
                                  prefer=strongest_class(follow, prefer)) == "skipped":
            skipped.append(follow["number"])

    for line in report or [f"#{args.number}: already in sync"]:
        print(f"  {line}")
    if skipped:
        sys.exit("skipped, moved while syncing: " + ", ".join(f"#{n}" for n in skipped)
                 + f"; run sync-item --number {args.number} again")


def cmd_check(args):
    """Fail when the field options or the mapped labels have drifted."""
    project = Project()
    problems = []

    for option in OPTION_ORDER:
        got = project.options.get(option)
        if not got:
            problems.append(f"option {option!r} is missing from the field")
        elif got["color"] != COLOUR_OF[option]:
            problems.append(
                f"option {option!r} is {got['color']}, the mapping says {COLOUR_OF[option]}"
            )
    for extra in set(project.options) - set(OPTION_ORDER):
        problems.append(f"option {extra!r} on the field is not in the mapping")

    have = set()
    cursor = None
    while True:
        data = gql(
            """
            query($owner:String!,$name:String!,$cursor:String){
              repository(owner:$owner,name:$name){
                labels(first:100,after:$cursor){
                  pageInfo{ hasNextPage endCursor } nodes{ name }
                }
              }
            }
            """,
            {"owner": REPO_OWNER, "name": REPO_NAME, "cursor": cursor},
        )["repository"]["labels"]
        have.update(n["name"] for n in data["nodes"])
        if not data["pageInfo"]["hasNextPage"]:
            break
        cursor = data["pageInfo"]["endCursor"]

    for label in sorted(OWNED_LABELS):
        if label not in have:
            problems.append(f"label {label!r} is mapped but does not exist in the repo")

    for problem in problems:
        print(f"  drift: {problem}")
    if problems:
        sys.exit(f"{len(problems)} drift(s) between the labels and the project field")
    print("labels and field options agree")


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    sub = parser.add_subparsers(dest="command", required=True)

    one = sub.add_parser("sync-item", help="sync one ticket after a label event")
    one.add_argument("--number", type=int, required=True)
    one.add_argument("--dry-run", action="store_true")
    one.add_argument("--labels-win", action="store_true",
                     help="the ticket's labels are authoritative: a differing board value is overwritten")
    one.set_defaults(func=cmd_sync_item)

    every = sub.add_parser("reconcile", help="sweep tickets in scope, both directions")
    every.add_argument("--dry-run", action="store_true")
    every.add_argument(
        "--all",
        action="store_true",
        help="include closed tickets whose milestone has shipped",
    )
    every.set_defaults(func=cmd_reconcile)

    guard = sub.add_parser("check", help="fail on drift between labels and options")
    guard.set_defaults(func=cmd_check)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
