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

"""Tests for scripts/release_heatmap.py: classification, scoring and checks.

Run: python3 -m unittest discover -s tests/scripts
"""

import importlib.util
import io
import os
import re
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
spec = importlib.util.spec_from_file_location("release_heatmap",
                                              os.path.join(ROOT, "scripts", "release_heatmap.py"))
rh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rh)


def issue(number=1, labels=(), milestone=None, due=None, author="someone", priority=None,
          effect=None, blocking=0, people=1, refs=0, prs=(), ref_prs=(), created=None, updated=None):
    values = []
    if priority:
        values.append({"name": priority, "field": {"name": "Priority"}})
    if effect:
        values.append({"name": effect, "field": {"name": "Interface Effect"}})
    return {
        "number": number, "title": "T%d" % number, "url": "u%d" % number,
        "author": {"login": author}, "createdAt": created, "updatedAt": updated,
        "milestone": {"title": milestone, "dueOn": due} if milestone else None,
        "labels": {"nodes": [{"name": l} for l in labels]},
        "participants": {"totalCount": people},
        "timelineItems": {"totalCount": refs, "nodes": [{"source": dict(
            {"url": "p%d" % p["number"], "isDraft": False, "reviewDecision": None, "baseRefName": "develop",
             "repository": {"isPrivate": False, "nameWithOwner": rh.REPO}, "body": "Refs #%d" % number}, **p)}
            for p in ref_prs]},
        "issueDependenciesSummary": {"blocking": blocking},
        "closedByPullRequestsReferences": {"pageInfo": {"hasNextPage": False}, "nodes": [dict(
            {"url": "p%d" % p["number"], "isDraft": False, "reviewDecision": None, "baseRefName": "develop"}, **p)
            for p in prs]},
        "projectFields": {v["field"]["name"]: v["name"] for v in values},
    }


class Classify(unittest.TestCase):

    def test_components_from_labels(self):
        t = rh.classify(issue(labels=["component:audiosink", "component:videosink"]), set(), "2026-11-03", None)
        self.assertEqual(t["components"], ["audiosink", "videosink"])

    def test_infrastructure_and_no_component(self):
        self.assertEqual(rh.classify(issue(labels=["scope:infrastructure"]), set(), "2026-11-03", None)["components"],
                         ["(infrastructure)"])
        self.assertEqual(rh.classify(issue(), set(), "2026-11-03", None)["components"], ["(no component)"])

    def test_repo_wide_rows(self):
        def comps(labels):
            return rh.classify(issue(labels=labels), set(), "2026-11-03", None)["components"]
        self.assertEqual(comps(["scope:overview", "documentation"]), ["(overview)"])
        self.assertEqual(comps(["documentation"]), ["(documentation)"])
        self.assertEqual(comps(["documentation", "component:panel"]), ["panel"])

    def test_labels_win_over_field(self):
        t = rh.classify(issue(labels=["Major Change"], effect="Minor"), set(), "2026-11-03", None)
        self.assertEqual(t["effect"], "Major")

    def test_field_fills_in_without_label(self):
        t = rh.classify(issue(effect="Minor"), set(), "2026-11-03", None)
        self.assertEqual(t["effect"], "Minor")

    def test_project_fields_only_for_this_repo(self):
        def node(n, repo, prio):
            return {"content": {"number": n, "repository": {"nameWithOwner": repo}},
                    "fieldValues": {"nodes": [{}, {"name": prio, "field": {"name": "Priority"}}]}}
        got = rh.item_fields([node(1, rh.REPO, "P1 - High"), node(1, "rdkcentral/other", "P0 - Critical"),
                              {"content": {}, "fieldValues": {"nodes": []}}])
        self.assertEqual(got, {1: {"Priority": "P1 - High"}})

    def test_query_is_the_weakest_class(self):
        def effect(labels):
            return rh.classify(issue(labels=labels), set(), "2026-11-03", None)["effect"]
        self.assertEqual(effect(["Query"]), "Query")
        self.assertEqual(effect(["Query", "Minor Change"]), "Minor")
        self.assertEqual(effect(["Query", "scope:infrastructure"]), "Infrastructure")

    def test_score(self):
        t = rh.classify(issue(labels=["Minor Change"], milestone="0.24.0", due="2026-10-30T00:00:00Z",
                              priority="P0 - Critical", blocking=1, people=3, refs=6, author="ext",
                              prs=[{"number": 9, "state": "OPEN",
                                    "labels": {"nodes": [{"name": "Major Change"}]}}]),
                        {"Ulrond"}, "2026-11-03", None)
        # P0 5 + blocks 3 + raised by other 2 + breaking 2 + overdue 2 + people 1 + refs 1
        self.assertEqual(t["score"], 16)

    def test_only_a_pr_scores_breaking(self):
        # The issue's own Major label is not a class (#1053): with no PR it scores nothing.
        t = rh.classify(issue(labels=["Major Change"]), set(), "2026-11-03", None)
        self.assertNotIn("breaking", t["why"])
        self.assertEqual(t["score"], 0)

    def test_next_due_scores_one(self):
        t = rh.classify(issue(milestone="0.25.0", due="2026-11-30T00:00:00Z"), set(), "2026-11-03", "2026-11-30")
        self.assertEqual(t["score"], 1)


class Render(unittest.TestCase):

    def test_ticket_badge_is_coloured_by_class_and_the_pr_sets_it(self):
        # The issue says Minor, but only the PR sets the class (#1053): its Major PR wins.
        t1 = rh.classify(issue(1, labels=["Minor Change", "component:panel"], milestone="0.24.0",
                               prs=[{"number": 9, "state": "OPEN",
                                     "labels": {"nodes": [{"name": "Major Change"}]}}]), set(), "2026-11-03", None)
        # No PR: no class and no letter, even when the issue is labelled Major (#1053).
        t2 = rh.classify(issue(2, labels=["Major Change", "component:panel"], milestone="0.24.0"),
                         set(), "2026-11-03", None)
        # An open PR with no class: "?", PR not classified yet.
        t3 = rh.classify(issue(3, labels=["Minor Change", "component:panel"], milestone="0.24.0",
                               prs=[{"number": 7, "state": "OPEN", "labels": {"nodes": []}}]),
                         set(), "2026-11-03", None)
        page = rh.render([t1, t2, t3], [{"title": "0.24.0", "due": None}], "now")
        # An issue shows its number only, whatever its PR or its own labels say (#1053).
        for n in (1, 2, 3):
            self.assertIn("[![#%d Interface Change, not prioritised](https://img.shields.io/badge/P%%3F-%%23%d-fbca04"
                          "?labelColor=d0d7de)](u%d)" % (n, n, n), page)
        self.assertNotIn("https://img.shields.io/badge/%231-M", page)
        self.assertNotIn("no change class", page)
        self.assertIn("![PR not classified yet](https://img.shields.io/badge/%3F-PR%20not%20classified%20yet-d0d7de)",
                      page)
        self.assertIn("⬜ an effect is not known yet", page)
        self.assertIn("never its change class", page)
        # The PR carries the class: number and letter in the class's colour, then its review state.
        self.assertIn("[![PR 9 Major review](https://img.shields.io/badge/%E2%86%B3%20M-review-bf8700?labelColor=d73a4a)](p9)",
                      page)
        self.assertIn("[![PR 7 PR not classified yet review](https://img.shields.io/badge/%E2%86%B3%20%3F-review-bf8700"
                      "?labelColor=d0d7de)](p7)", page)
        self.assertIn("| 🟧<br>", page)   # a Major PR makes the cell amber
        # The key is the colour chart, and the intro is how to read the page.
        self.assertIn("\n\n![Major](https://img.shields.io/badge/M-Major-d73a4a)", page)
        self.assertIn("GitHub's name for its review state", page)
        self.assertIn("**How to read it.**", page)
        self.assertNotIn("open issues, each shown once", page)

    def test_component_cell_states_its_whole_row(self):
        def t(n, *effects, ms="0.24.0"):
            return {"number": n, "open_prs": [{"effect": e} for e in effects], "milestone": ms}
        self.assertEqual(rh.row_marker([t(1, "Minor"), t(2, "Major", ms="0.25.0")]), "🟧 ")
        self.assertEqual(rh.row_marker([t(1, "Minor"), t(2, "BugFix")]), "🟩 ")
        self.assertEqual(rh.row_marker([t(1), t(2)]), "⬜ ")   # interface issues, no PR yet: unknown
        one = rh.classify(issue(1, labels=["component:panel"], milestone="0.24.0",
                                prs=[{"number": 9, "state": "OPEN",
                                      "labels": {"nodes": [{"name": "Major Change"}]}}]), set(), "2026-11-03", None)
        two = rh.classify(issue(2, labels=["component:panel"], milestone="0.25.0",
                                prs=[{"number": 8, "state": "OPEN",
                                      "labels": {"nodes": [{"name": "Minor Change"}]}}]), set(), "2026-11-03", None)
        page = rh.render([one, two], [{"title": "0.24.0", "due": "2026-11-30T00:00:00Z"},
                                      {"title": "0.25.0", "due": "2026-12-31T00:00:00Z"}], "now", root=EMPTY)
        self.assertIn("| 🔴 🟪 panel |", page)   # not on develop here, so new: purple, whatever its PRs

    def test_an_unclassified_pr_is_not_green(self):
        def t(n, *effects):
            return {"number": n, "open_prs": [{"effect": e} for e in effects], "milestone": "0.24.0"}
        self.assertEqual(rh.cell_colour([t(1, "Minor"), t(2, None)]), "⬜")
        self.assertEqual(rh.cell_colour([t(1, None), t(2, "Major")]), "🟧")
        self.assertEqual(rh.cell_colour([t(1, "Minor")]), "🟩")

    def test_an_unclassified_pr_leaves_its_ticket_unclassified(self):
        t = {"number": 4, "url": "u4", "effect": "Minor", "open_prs": [{"effect": None}]}
        self.assertIsNone(rh.ticket_class(t))
        self.assertEqual(rh.badge(t), "[![#4 Interface Change, not prioritised](https://img.shields.io/badge/P%3F-%234-fbca04?labelColor=d0d7de)](u4)")

    def test_an_issue_without_a_pr_has_no_class(self):
        # Only a PR sets the class (#1053): the issue's own label or board field never does.
        t = {"number": 5, "url": "u5", "effect": "Major", "open_prs": []}
        self.assertIsNone(rh.ticket_class(t))
        self.assertEqual(rh.badge(t), "[![#5 Interface Change, not prioritised](https://img.shields.io/badge/P%3F-%235-fbca04?labelColor=d0d7de)](u5)")
        self.assertNotIn("not classified", rh.badge(t))

    def test_an_issue_is_coloured_by_what_it_changes(self):
        for labels, alt, colour in ((["Interface Change", "component:panel"], "#8 Interface Change", "fbca04"),
                                    (["documentation"], "#8 documentation", "c2e0c6"),
                                    (["Major Change"], "#8 Interface Change", "fbca04"),
                                    ([], "#8 Interface Change", "fbca04")):
            t = rh.classify(issue(8, labels=labels, milestone="0.24.0"), set(), "2026-11-03", None)
            self.assertEqual(rh.badge(t), "[![%s, not prioritised](https://img.shields.io/badge/P%%3F-%%238-%s?labelColor=d0d7de)](u8)" % (alt, colour))
        page = rh.render([t], [{"title": "0.24.0", "due": None}], "now")
        self.assertIn("![Interface Change](https://img.shields.io/badge/%23n-Interface%20Change-fbca04)", page)

    def test_an_issue_leads_with_its_priority_in_the_boards_colour(self):
        for p, colour in (("P0", "cf222e"), ("P1", "bc4c00"), ("P2", "0969da"), ("P3", "6e7781")):
            t = {"number": 1101, "url": "u1101", "priority": p, "kind": "documentation", "open_prs": []}
            self.assertEqual(rh.badge(t), "[![#1101 documentation, %s](https://img.shields.io/badge/%s-%%231101-c2e0c6"
                                          "?labelColor=%s)](u1101)" % (p, p, colour))

    def test_an_issue_needing_triage_carries_a_t(self):
        t = rh.classify(issue(165, labels=["Triage", "component:deepsleep"], milestone="0.25.0"),
                        set(), "2026-11-03", None)
        self.assertEqual(rh.badge(t), "[![#165 Interface Change, not prioritised, needs triage]"
                                      "(https://img.shields.io/badge/T%20P%3F-%23165-fbca04?labelColor=4d23df)](u165)")
        t["priority"] = "P1"
        self.assertIn("badge/T%20P1-%23165-fbca04?labelColor=4d23df", rh.badge(t))
        page = rh.render([t], [{"title": "0.25.0", "due": None}], "now")
        self.assertIn("![needs triage](https://img.shields.io/badge/T%20P1-%23n-fbca04?labelColor=4d23df)", page)

    def test_the_strongest_pr_class_wins(self):
        t = {"number": 6, "url": "u6", "effect": "BugFix",
             "open_prs": [{"effect": "Minor"}, {"effect": None}, {"effect": "CR-Major"}, {"effect": "Major"}]}
        self.assertEqual(rh.ticket_class(t), "CR-Major")   # the PRs' class, never the issue's BugFix
        self.assertEqual(rh.ticket_class({"open_prs": [{"effect": "BugFix"}, {"effect": "Minor"}]}), "Minor")

    def test_a_retired_component_label_makes_no_row(self):
        t = rh.classify(issue(1, labels=["component:flash"]), set(), "2026-11-03", None)
        self.assertEqual(t["components"], ["(no component)"])
        t = rh.classify(issue(2, labels=["component:flash", "component:panel"]), set(), "2026-11-03", None)
        self.assertEqual(t["components"], ["panel"])

    def test_a_pr_closing_several_tickets_shows_under_each(self):
        pr = {"number": 387, "state": "OPEN", "labels": {"nodes": [{"name": "New Interface"}]}}
        ts = [rh.classify(issue(n, labels=["component:crypto"], milestone="0.25.0", prs=[dict(pr, url="p387")]),
                          set(), "2026-11-03", None) for n in (385, 636, 637)]
        c = rh.cell(ts)
        self.assertEqual(c.count("](p387)"), 3)
        self.assertEqual(sum(c.count("](u%d)" % n) for n in (385, 636, 637)), 3)

    def test_an_issue_with_a_pr_has_a_line_of_its_own(self):
        # Two issues side by side above one PR left it unclear which issue the PR was for.
        def tk(n, *prs):
            pr = lambda u: {"number": int(u[1:]), "state": "OPEN", "labels": {"nodes": []}, "url": u}
            return rh.classify(issue(n, labels=["component:panel"], milestone="0.25.0", prs=[pr(u) for u in prs]),
                               set(), "2026-11-03", None)
        lines = rh.cell([tk(1101, "p1102"), tk(982, "p1102"), tk(800), tk(801)]).split("<br>")
        issues = lambda line: sorted(int(n) for n in re.findall(r"\]\(u(\d+)\)", line))
        for line in lines:
            if "](p1102)" in line:
                self.assertEqual(issues(line), [])          # a PR line holds only its PR
        with_pr = [i for i, line in enumerate(lines) if issues(line) in ([1101], [982])]
        self.assertEqual(len(with_pr), 2)
        for i in with_pr:
            self.assertEqual(len(issues(lines[i])), 1)      # alone on its line
            self.assertIn("](p1102)", lines[i + 1])         # its PR right below it
        self.assertIn([800, 801], [issues(l) for l in lines])   # issues with no PR still share a line

    def test_a_parent_with_a_pr_stands_for_its_sub_issues(self):
        def tk(n, *prs, parent=None):
            pr = lambda u: {"number": int(u[1:]), "state": "OPEN", "labels": {"nodes": []}, "url": u}
            i = issue(n, labels=["component:panel"], milestone="0.25.0", prs=[pr(u) for u in prs])
            i["parent"] = {"number": parent} if parent else None
            return rh.classify(i, set(), "2026-11-03", None)
        parent = tk(607, "p900")
        same, none, own = tk(863, "p900", parent=607), tk(864, parent=607), tk(865, "p901", parent=607)
        kept = [t["number"] for t in rh.under_parent([parent, same, none, own])]
        self.assertEqual(kept, [607, 865])          # only a sub-issue with its own PR stays
        # A parent with no PR yet folds nothing; nor does a parent not on the page.
        idle = tk(607)
        self.assertEqual(len(rh.under_parent([idle, tk(864, parent=607)])), 2)
        self.assertEqual(len(rh.under_parent([tk(864, parent=999)])), 1)
        page = rh.render([parent, same, none, own], [{"title": "0.25.0", "due": None}], "now")
        self.assertNotIn("](u863)", page); self.assertNotIn("](u864)", page)
        self.assertIn("](u865)", page)

    def test_pr_state_is_githubs_review_state(self):
        def st(decision=None, draft=False, requested=1, reviews=0, state="OPEN"):
            return rh.pr_state({"state": state, "isDraft": draft, "reviewDecision": decision,
                                "reviewRequests": {"totalCount": requested}, "latestReviews": {"totalCount": reviews}})
        self.assertEqual(st(draft=True), "draft")
        self.assertEqual(st("REVIEW_REQUIRED"), "open")
        self.assertEqual(st("REVIEW_REQUIRED", requested=0), "noreviewer")         # nobody asked
        self.assertEqual(st("REVIEW_REQUIRED", requested=0, reviews=1), "open")    # a comment review was given
        self.assertEqual(st("CHANGES_REQUESTED", requested=0), "changes")
        self.assertEqual(st("APPROVED", requested=0), "approved")
        self.assertEqual([rh.PR_STATE[k][0] for k in ("open", "changes", "noreviewer")],
                         ["review", "changes", "no reviewer"])
        self.assertEqual([rh.PR_STATE_GITHUB[k] for k in ("open", "changes")], ["review required", "changes requested"])

    def test_a_component_not_yet_on_develop_is_red(self):
        self.assertEqual(rh.status_marker("crypto", root=EMPTY), "🔴 ")
        self.assertEqual(rh.status_marker("(infrastructure)", root=EMPTY), "")

    def test_a_new_interface_is_purple(self):
        def t(*effects):
            return {"number": 1, "open_prs": [{"effect": e} for e in effects], "milestone": "0.25.0"}
        self.assertEqual(rh.cell_colour([t("New Interface")]), "🟪")          # Crypto: a new component
        self.assertEqual(rh.cell_colour([t("New Interface", "Major")]), "🟧")  # a break still wins
        self.assertEqual(rh.cell_colour([t("New Interface", None)]), "⬜")     # an unknown could be a break
        self.assertEqual(rh.cell_colour([t("Minor")]), "🟩")
        self.assertEqual(rh.cell_colour([t()]), "⬜")   # an interface issue with no PR: unknown

    def test_an_issue_with_no_pr_is_a_coming_change(self):
        doc = {"open_prs": [], "kind": "documentation"}
        iface = {"open_prs": [], "kind": "Interface Change"}
        self.assertEqual(rh.cell_colour([doc]), "🟩")            # Wi-Fi: one documentation issue
        self.assertEqual(rh.cell_colour([doc, iface]), "⬜")      # an interface issue could still break
        self.assertEqual(rh.cell_colour([]), "")                  # no open ticket: no square

    def test_an_unreleased_component_is_all_new_interface(self):
        root = tmpdir()
        for d, v in (("vsi/wifi", "0.0.0.1"), ("panel", "0.2.0.1")):
            os.makedirs(os.path.join(root, d))
            with open(os.path.join(root, d, "metadata.yaml"), "w") as fh:
                fh.write("component: %s\nversion: %s\nstatus: RED\n" % (d, v))
        self.assertTrue(rh.new_interface("vsi/wifi", root))
        self.assertTrue(rh.new_interface("crypto", root))          # not on develop yet
        self.assertFalse(rh.new_interface("panel", root))
        self.assertFalse(rh.new_interface("(infrastructure)", root))
        doc = {"number": 63, "url": "u63", "score": 0, "open_prs": [], "kind": "documentation"}
        self.assertEqual(rh.cell_colour([doc], new=True), "🟪")
        self.assertEqual(rh.cell_colour([doc]), "🟩")
        c = rh.cell([doc], new=True)
        self.assertTrue(c.startswith("🟪<br>"))
        self.assertIn("#63 Interface Change", c)                  # the documentation is the interface

    def test_age_text_for_the_backlog_page(self):
        self.assertEqual([rh.age_text(d) for d in (3, 20, 400, 365)], ["3d", "2w", "1y+", "1y"])
        self.assertEqual(rh.age_days("2026-10-03T10:00:00Z", "2026-11-03"), 31)

    def test_cell_colour_comes_from_the_prs(self):
        def t(*effects):
            return {"open_prs": [{"effect": e} for e in effects]}
        self.assertEqual(rh.cell_colour([t("Minor"), t("BugFix", "New Interface")]), "🟪")
        self.assertEqual(rh.cell_colour([t("Minor"), t("CR-Major")]), "🟧")
        self.assertEqual(rh.cell_colour([t(), t()]), "⬜")

    def test_unknown_class_letter_shows_its_name(self):
        self.assertEqual((rh.class_letter("Spike"), rh.class_letter(None), rh.class_letter("Major")), ("Spike", "?", "M"))

    def test_shield_escapes_dashes_and_spaces(self):
        self.assertEqual(rh.shield("CR", "CR-Major", "8b0000"),
                         "https://img.shields.io/badge/CR-CR--Major-8b0000")
        self.assertEqual(rh.shield("NI", "New Interface", "8250df"),
                         "https://img.shields.io/badge/NI-New%20Interface-8250df")

    def test_page_is_only_the_heatmap(self):
        t = rh.classify(issue(1, labels=["Minor Change"], milestone="0.24.0"), set(), "2026-11-03", None)
        page = rh.render([t], [{"title": "0.24.0", "due": None}], "now", sections=SECTIONS, components=["drm"])
        self.assertEqual([l for l in page.splitlines() if l.startswith("# ") or l.startswith("## ")],
                         ["# Release heatmap", "## P1 – Critical", "## P3 – Low", "## Not yet prioritised"])
        self.assertNotIn("Aged tickets", page)


    def test_closed_milestone_has_no_column(self):
        # A ticket left on a closed milestone shows under No milestone, and is named above the tables.
        t = rh.classify(issue(1, labels=["component:panel"], milestone="0.23.0 - Next Release"),
                        set(), "2026-11-03", None)
        u = rh.classify(issue(2, labels=["component:panel"], milestone="0.24.0"), set(), "2026-11-03", None)
        page = rh.render([t, u], [{"title": "0.24.0", "due": None}], "now")
        self.assertIn("| Component | Devices | No date&nbsp;&nbsp; | Triage required&nbsp;&nbsp; | Total |", page)
        self.assertNotIn("0.23.0", page.split("| Component")[1])
        self.assertIn("⚠️ Open on a closed milestone, so shown under Triage required: [#1](u1) (0.23.0 - Next Release).",
                      page)
        self.assertNotIn("⚠️", rh.render([u], [{"title": "0.24.0", "due": None}], "now"))

    def test_maintainer_takes_several_logins(self):
        a = rh.parse_args(["--maintainer", "alice", "bob", "--maintainer", "carol"])
        self.assertEqual(a.maintainer, ["alice", "bob", "carol"])

    def test_pr_states(self):
        def states(prs):
            return [(p["number"], p["state"]) for p in rh.pr_states(issue(prs=prs))]
        self.assertEqual(states([{"number": 5, "state": "OPEN", "isDraft": True},
                                 {"number": 7, "state": "OPEN", "reviewDecision": "APPROVED"},
                                 {"number": 6, "state": "MERGED"},
                                 {"number": 4, "state": "CLOSED"}]),
                         [(7, "approved"), (6, "merged"), (5, "draft")])
        self.assertEqual(states([{"number": 4, "state": "CLOSED"}]), [])
        self.assertEqual(states([{"number": 8, "state": "OPEN", "reviewDecision": "CHANGES_REQUESTED"}]),
                         [(8, "changes")])

    def test_open_prs_take_closing_and_referencing_prs(self):
        t = issue(prs=[{"number": 961, "state": "CLOSED"}, {"number": 970, "state": "MERGED"}],
                  ref_prs=[{"number": 962, "state": "OPEN"},
                           {"number": 963, "state": "OPEN", "isDraft": True},
                           {"number": 964, "state": "CLOSED"},
                           {"number": 965, "state": "OPEN",
                            "repository": {"isPrivate": False, "nameWithOwner": "other/repo"}}])
        t["timelineItems"]["nodes"].append({"source": {}})   # a cross-reference from an issue, not a PR
        self.assertEqual([(p["number"], p["state"]) for p in rh.open_prs(t)], [(963, "draft"), (962, "open")])

    def test_a_mention_is_not_a_reference(self):
        t = issue(783, ref_prs=[{"number": 1014, "state": "OPEN",
                                 "body": "Closes #1008\nas the AV components do in #792 (... (#783))."},
                                {"number": 1015, "state": "OPEN", "body": "Refs #7830"},
                                {"number": 1016, "state": "OPEN", "body": "Part of the work.\n\nRefs: #783"},
                                {"number": 1017, "state": "OPEN", "title": "Refs #783: metrics", "body": ""}])
        self.assertEqual([p["number"] for p in rh.open_prs(t)], [1017, 1016])

    def test_a_pr_both_closing_and_referencing_shows_once(self):
        t = issue(prs=[{"number": 962, "state": "OPEN"}], ref_prs=[{"number": 962, "state": "OPEN"}])
        self.assertEqual([p["number"] for p in rh.open_prs(t)], [962])

    def test_a_pr_closed_between_snapshots_is_not_open(self):
        for first, second in (("OPEN", "CLOSED"), ("CLOSED", "OPEN"), ("OPEN", "MERGED")):
            t = issue(prs=[{"number": 5, "state": first}], ref_prs=[{"number": 5, "state": second}])
            self.assertEqual(rh.open_prs(t), [], (first, second))

    def test_same_number_in_another_repo_is_a_different_pr(self):
        t = issue(prs=[{"number": 12, "state": "OPEN", "url": "https://github.com/a/x/pull/12"},
                       {"number": 12, "state": "OPEN", "url": "https://github.com/b/y/pull/12"}])
        self.assertEqual(len(rh.open_prs(t)), 2)

    def test_open_ticket_shows_only_open_prs(self):
        t = rh.classify(issue(1, labels=["component:panel"], milestone="0.24.0",
                              prs=[{"number": 8, "state": "CLOSED"}, {"number": 7, "state": "MERGED"}],
                              ref_prs=[{"number": 9, "state": "OPEN"}]), set(), "2026-11-03", None)
        page = rh.render([t], [{"title": "0.24.0", "due": None}], "now")
        self.assertIn("(p9)", page)
        self.assertNotIn("(p8)", page)
        self.assertNotIn("(p7)", page)
        self.assertNotIn("closed unmerged", page)

    def test_private_prs_are_left_out(self):
        prs = rh.pr_states(issue(prs=[{"number": 3, "state": "OPEN", "repository": {"isPrivate": True}},
                                      {"number": 4, "state": "OPEN", "repository": {"isPrivate": False}}]))
        self.assertEqual([p["number"] for p in prs], [4])

    def test_gh_json_retries_a_transient_5xx(self):
        import subprocess
        real = subprocess.run
        replies = [subprocess.CompletedProcess([], 1, "", "gh: HTTP 504"),
                   subprocess.CompletedProcess([], 0, '{"data": 1}', "")]
        waits = []
        try:
            subprocess.run = lambda *a, **k: replies.pop(0)
            self.assertEqual(rh.gh_json(["api", "x"], sleep=waits.append), {"data": 1})
            self.assertEqual(waits, [1])
        finally:
            subprocess.run = real

    def test_gh_json_gives_up_on_a_lasting_or_other_error(self):
        import subprocess
        real = subprocess.run
        waits = []
        try:
            subprocess.run = lambda *a, **k: subprocess.CompletedProcess(a, 1, "", "gh: HTTP 503")
            with self.assertRaises(subprocess.CalledProcessError):
                rh.gh_json(["api", "x"], retries=3, sleep=waits.append)
            self.assertEqual(waits, [1, 2])
            waits.clear()
            subprocess.run = lambda *a, **k: subprocess.CompletedProcess(a, 1, "", "gh: Not Found (HTTP 404)")
            with self.assertRaises(subprocess.CalledProcessError):
                rh.gh_json(["api", "x"], sleep=waits.append)
            self.assertEqual(waits, [])
        finally:
            subprocess.run = real

    def test_cell_has_the_pr_under_the_ticket(self):
        t = rh.classify(issue(1, labels=["Minor Change", "component:panel"], milestone="0.24.0",
                              prs=[{"number": 9, "state": "OPEN"}]), set(), "2026-11-03", None)
        page = rh.render([t], [{"title": "0.24.0", "due": None}], "now")
        self.assertIn("(u1)<br>[![PR 9 PR not classified yet review](https://img.shields.io/badge/%E2%86%B3%20%3F-review-bf8700?labelColor=d0d7de)](p9)", page)

    def test_a_ticket_on_several_components_is_in_its_first_row(self):
        one = rh.classify(issue(1, labels=["component:panel"], milestone="0.24.0"), set(), "2026-11-03", None)
        two = rh.classify(issue(2, labels=["component:videosink", "component:audiosink"], milestone="0.24.0"),
                          set(), "2026-11-03", None)
        page = rh.render([one, two], [{"title": "0.24.0", "due": None}], "now", root=EMPTY)
        self.assertEqual(page.count("](u2)"), 1)
        self.assertIn("| 🔴 🟪 audiosink |  | 🟪<br>[", page)
        self.assertNotIn("| videosink |", page)
        self.assertNotIn("several components) |", page)
        totals = [int(l.rsplit("|", 2)[1]) for l in page.splitlines()
                  if l.startswith("| ") and not l.startswith(("| Component", "| ---", "| **"))]
        self.assertEqual(sum(totals), 2)

    def test_ticket_with_a_pr_gets_its_own_line(self):
        self.assertEqual(rh.flow(["a", "b", "c", "d"], [False, True, False, False]), "a<br>b<br>c d")


_TMP = []


def tmpdir():
    """A temporary directory, removed when the test run ends."""
    _TMP.append(tempfile.TemporaryDirectory())
    return _TMP[-1].name


EMPTY = tmpdir()   # a repo root with no metadata.yaml: rows carry no version
SECTIONS = [
    {"priority": "P1", "title": "P1 – Critical", "about": "Core.",
     "rows": [{"name": "DRM", "row": "drm"}, {"name": "Video Sink", "row": "videosink"}]},
    {"priority": "P3", "title": "P3 – Low", "about": "Later.",
     "rows": [{"name": "Panel", "row": "panel"}, {"name": "General documentation", "row": "(documentation)"}]},
]


class Priorities(unittest.TestCase):

    def test_reads_the_component_priority_list(self):
        secs = rh.read_priorities()
        self.assertEqual([s["priority"] for s in secs], ["P0", "P1", "P2", "P3"])
        rank = rh.rank_of(secs)
        self.assertEqual(rank["hdmicec"], 0)   # the first module SoC vendors bring up
        self.assertEqual((rank["drm"], rank["avclock"]), (1, 1))
        self.assertEqual((rank["hdmioutput"], rank["planecontrol"], rank["deviceinfo"]), (0, 0, 0))
        self.assertNotIn("common", rank)   # retired: not on the heatmap
        self.assertEqual((rank["bootreason"], rank["vsi/abstractfilesystem"], rank["sensor"]), (1, 3, 1))
        self.assertEqual((rank["panel"], rank["(documentation)"], rank["(infrastructure)"]), (3, 1, 1))
        self.assertTrue(all(s["about"] for s in secs))
        # The HAL architecture documentation row has no label, so it is no heatmap row.
        self.assertNotIn("HAL architecture documentation", [r["name"] for s in secs for r in s["rows"]])

    def test_every_component_is_listed_even_without_tickets(self):
        page = rh.render([], [], "now", sections=SECTIONS, components=["drm", "videosink", "ffv"], root=EMPTY)
        p1 = page.split("## P1")[1].split("## P3")[0]
        # No open milestone: every row has the header's three cells.
        self.assertIn("| Component | Devices | Total |\n| --- | --- | --- |", p1)
        self.assertIn("| 🔴 DRM |  | 0 |", p1)
        self.assertIn("| 🔴 Video Sink |  | 0 |", p1)
        self.assertIn("| 🔴 ffv |  | 0 |", page.split("## Not yet prioritised")[1])

    def test_a_ticket_goes_to_its_highest_priority_component(self):
        t = rh.classify(issue(4, labels=["component:panel", "component:videosink"], milestone="0.24.0"),
                        set(), "2026-11-03", None)
        page = rh.render([t], [{"title": "0.24.0", "due": None}], "now", sections=SECTIONS,
                         components=["panel", "videosink"], root=EMPTY)
        self.assertIn("| 🔴 🟪 Video Sink |  | 🟪<br>[![#4", page)
        self.assertIn("| 🔴 Panel |  | · | 0 |", page)

    def test_row_heading_has_the_component_version(self):
        root = tmpdir()
        for d, v in (("drm", "0.2.0.0"), ("bootreason", "0.2.1.0")):
            os.makedirs(os.path.join(root, d))
            with open(os.path.join(root, d, "metadata.yaml"), "w") as fh:
                fh.write("component: %s\nversion: %s\nstatus: GREEN\n" % (d, v))
        self.assertEqual(rh.row_heading("drm", "DRM", root), "DRM<br>Version: ![0.2.0.0](https://img.shields.io/badge/0.2.0.0-0969da)")
        self.assertEqual(rh.row_heading("bootreason", "Boot", root), "Boot<br>Version: ![0.2.1.0](https://img.shields.io/badge/0.2.1.0-0969da)")
        self.assertEqual(rh.row_heading("crypto", "Crypto", root), "Crypto")
        self.assertEqual(rh.row_heading("(documentation)", "General documentation", root), "General documentation")
        # With metadata.yaml in the repo, a label is not a component on its own.
        self.assertEqual(rh.all_components(root, ["component:crypto", "component:boot", "bug"]),
                         ["bootreason", "drm"])

    def test_columns_are_due_dates_not_milestones(self):
        mk = lambda n, m: rh.classify(issue(n, labels=["component:drm"], milestone=m), set(), "2026-11-26", None)
        ts = [mk(1, "0.25.0"), mk(2, "0.24.0"), mk(3, "0.24.1 - Infrastructure"), mk(4, "0.26.0"), mk(5, None),
              mk(6, "0.23.1")]
        ms = [{"title": "0.23.1", "due": "2026-11-22T08:00:00Z"}, {"title": "0.24.0", "due": "2026-12-13T08:00:00Z"},
              {"title": "0.24.1 - Infrastructure", "due": "2026-12-13T08:00:00Z"},
              {"title": "0.25.0", "due": "2027-01-31T08:00:00Z"}, {"title": "0.26.0", "due": None}]
        page = rh.render(ts, ms, "2026-11-26 09:00 UTC", sections=SECTIONS, root=EMPTY)
        self.assertIn("| Component | Devices | ⚠️ 2026‑11‑22<br>overdue&nbsp;&nbsp; | 2026‑12‑13&nbsp;&nbsp; | 2027‑01‑31&nbsp;&nbsp; | No date&nbsp;&nbsp; "
                      "| Triage required&nbsp;&nbsp; | Total |", page)
        self.assertIn("| **Tickets** |  | **1** | **2** | **1** | **1** | **1** | **6** |", page)
        self.assertNotIn("0.24.0", page.split("| Component")[1])

    def test_wanted_priority(self):
        w = lambda labels, cur=None: rh.wanted_priority(labels, cur, SECTIONS)
        self.assertEqual(w(["component:panel", "component:drm"]), "P1")
        self.assertEqual(w(["component:panel"], "P1"), "P3")
        self.assertIsNone(w(["component:panel"], "P3"))          # already right
        self.assertIsNone(w(["component:drm"], "P0"))            # P0 is a hand-set override
        self.assertIsNone(w(["component:ffv"], "P2"))            # not yet prioritised
        self.assertEqual(w(["component:ffv", "component:panel"]), "P3")
        self.assertEqual(w(["documentation"]), "P3")             # repo-wide: filled in when empty
        self.assertIsNone(w(["documentation"], "P1"))            # ... but a hand-set value stays
        self.assertIsNone(w(["scope:overview", "documentation"]))  # the overview row is not prioritised

    def test_set_priorities_dry_run_changes_nothing(self):
        def node(n, labels, prio=None, state="OPEN", repo=rh.REPO):
            return {"id": "I%d" % n, "fieldValueByName": {"name": prio} if prio else None,
                    "content": {"number": n, "issueState": state, "repository": {"nameWithOwner": repo},
                                "labels": {"nodes": [{"name": l} for l in labels]}}}
        page = {"data": {"organization": {"projectV2": {
            "id": "P", "field": {"id": "F", "options": [{"id": "o1", "name": "P1 - High"},
                                                        {"id": "o3", "name": "P3 - Low"}]},
            "items": {"pageInfo": {"hasNextPage": False}, "nodes": [
                node(1, ["component:drm"], "P3 - Low"), node(2, ["component:drm"], "P1 - High"),
                node(3, ["component:drm"], state="CLOSED"), node(4, ["component:drm"], repo="other/x"),
                node(5, ["component:panel"])]}}}}}
        calls, real = [], rh.gh_json
        try:
            rh.gh_json = lambda args, **k: calls.append(args) or page
            out = io.StringIO()
            self.assertEqual(rh.set_priorities(True, SECTIONS, out), 2)
            self.assertEqual(len(calls), 1)
            self.assertIn("#1: P3 -> P1", out.getvalue())
            self.assertIn("#5: none -> P3", out.getvalue())
            calls.clear()
            rh.set_priorities(False, SECTIONS, io.StringIO())
            self.assertEqual([c[-1] for c in calls[1:]], ["o=o1", "o=o3"])
        finally:
            rh.gh_json = real


def _meta(root, d, version):
    os.makedirs(os.path.join(root, d), exist_ok=True)
    with open(os.path.join(root, d, "metadata.yaml"), "w") as fh:
        fh.write("component: %s\nversion: %s\nstatus: GREEN\n" % (d, version))


class Backlog(unittest.TestCase):




    def test_announcements_are_not_discussions(self):
        node = lambda n, cat: {"number": n, "title": "t", "url": "u", "createdAt": "2026-01-01T00:00:00Z",
                               "updatedAt": "2026-01-02T00:00:00Z", "isAnswered": None,
                               "category": {"name": cat}, "comments": {"totalCount": 0}}
        page = {"repository": {"discussions": {"pageInfo": {"hasNextPage": False},
                                               "nodes": [node(1, "Announcements"), node(2, "General")]}}}
        real = rh.graphql
        try:
            rh.graphql = lambda *a, **k: page
            self.assertEqual([d["number"] for d in rh.fetch_discussions("2026-11-25")], [2])
        finally:
            rh.graphql = real
    def test_open_discussions_are_listed_oldest_first(self):
        raw = lambda n, created, answered=None, cat="General": {
            "number": n, "title": "D%d | x" % n, "url": "d%d" % n, "createdAt": created,
            "updatedAt": "2026-11-01T00:00:00Z", "isAnswered": answered,
            "category": {"name": cat, "isAnswerable": cat == "Q&A"}, "comments": {"totalCount": 2}}
        # GitHub can say isAnswered false for a General discussion too; it has no answer to give.
        ds = [rh.discussion_row(raw(9, "2026-10-01T00:00:00Z", False), "2026-11-25"),
              rh.discussion_row(raw(3, "2025-12-02T00:00:00Z", False, "Q&A"), "2026-11-25")]
        page = rh.render_backlog([], "now", discussions=ds)
        self.assertIn("## Open discussions", page)
        self.assertIn("2 open discussions, oldest first.", page)
        rows = [l for l in page.split("## Open discussions")[1].splitlines() if l.startswith("| [#")]
        self.assertEqual([r.split("](d")[1][0] for r in rows], ["3", "9"])
        self.assertIn("| [#3 D3 \\| x](d3) | Q&A | 51w | 2026-11-01 | 2 | no |", page)
        self.assertIn("| General | 7w | 2026-11-01 | 2 | — |", page)        # not Q&A: no answer to give
        self.assertNotIn("## Open discussions", rh.render_backlog([], "now"))  # none fetched, no section
    def test_an_issue_with_a_merged_refs_pr_is_not_backlog(self):
        mk = lambda n, **kw: rh.classify(issue(n, labels=["component:panel"], created="2024-06-01T00:00:00Z", **kw),
                                         set(), "2026-11-25", None)
        merged_ref = mk(1, ref_prs=[{"number": 7, "state": "MERGED"}])
        closed_ref = mk(2, ref_prs=[{"number": 8, "state": "CLOSED"}])
        bare = mk(3)
        page = rh.render_backlog([merged_ref, closed_ref, bare], "now")
        self.assertNotIn("(u1)", page)              # merged `Refs #1` work: not backlog
        self.assertIn("(u2)", page)                 # a closed, unmerged PR is no work on it
        self.assertIn("(u3)", page)
    def test_lists_only_issues_older_than_the_limit_oldest_first(self):
        mk = lambda n, created, ms=None: rh.classify(issue(n, labels=["component:panel"], milestone=ms, created=created,
                                                          updated="2026-10-01T00:00:00Z"), set(), "2026-11-25", None)
        ts = [mk(1, "2025-11-01T00:00:00Z", "0.24.0"), mk(2, "2024-06-01T00:00:00Z"), mk(3, "2026-11-01T00:00:00Z")]
        page = rh.render_backlog(ts, "now")
        rows = [l for l in page.splitlines() if l.startswith("| [")]
        self.assertEqual([r.split("](u")[1][0] for r in rows], ["2", "1"])
        self.assertIn("| T2 | panel | Triage required | 2y+ | 2026-10-01 |", page)
        self.assertIn("2 open issues with no PR have been open for 365 days or more", page)
        self.assertIn("None.", rh.render_backlog([ts[2]], "now"))

    def test_an_issue_with_a_pr_is_not_backlog(self):
        mk = lambda n, prs=(), refs=(): rh.classify(issue(n, labels=["component:panel"], created="2024-06-01T00:00:00Z",
                                                          prs=prs, ref_prs=refs), set(), "2026-11-25", None)
        ts = [mk(1), mk(2, prs=[{"number": 9, "state": "OPEN"}]), mk(3, prs=[{"number": 8, "state": "MERGED"}]),
              mk(4, refs=[{"number": 7, "state": "OPEN"}]), mk(5, prs=[{"number": 6, "state": "CLOSED"}])]
        rows = [l for l in rh.render_backlog(ts, "now").splitlines() if l.startswith("| [")]
        # Only #1 (no PR) and #5 (its one PR closed unmerged) are backlog.
        self.assertEqual([r.split("](u")[1][0] for r in rows], ["1", "5"])

    def test_heatmap_links_the_backlog_page(self):
        page = rh.render([], [], "now", backlog_page=rh.BACKLOG_PAGE)
        self.assertIn("](%s)" % rh.BACKLOG_PAGE, page)
        self.assertNotIn(rh.BACKLOG_PAGE, rh.render([], [], "now"))


class History(unittest.TestCase):

    HISTORY = {"tags": ["0.21.0", "0.22.0", "0.23.0"],
               "versions": {"drm": {"0.21.0": "0.1.0.0", "0.22.0": "0.1.0.0", "0.23.0": "0.2.0.0"},
                            "videosink": {"0.21.0": "0.2.0.0", "0.22.0": "0.2.1.0", "0.23.0": "0.3.0.0"},
                            "panel": {"0.22.0": "0.1.0.0", "0.23.0": "0.1.0.0"}}}

    def test_a_component_in_the_last_release_stays_listed(self):
        # Gone from develop, no label and no priority row: still in 0.23.0, so still shown.
        page = rh.render([], [], "now", sections=[], components=[], root=EMPTY, history=self.HISTORY)
        self.assertNotIn("## Settling", page)
        self.assertIn("| 🔴 panel |  | 0 |", page.split("## Not yet prioritised")[1])
        gone = dict(self.HISTORY, versions={"drm": {"0.21.0": "0.1.0.0"}})
        self.assertNotIn("| DRM |", rh.render([], [], "now", sections=[], root=EMPTY, history=gone))

    def test_release_history_reads_each_tag(self):
        root = tmpdir()
        git = lambda *a: rh.subprocess.run(["git", "-C", root, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a),
                                           check=True, capture_output=True)
        git("init", "-q")
        for tag, v in (("0.1.0", "0.1.0.0"), ("0.2.0", "0.2.0.0")):
            _meta(root, "sensor", v)
            _meta(root, "vsi/wifi", "0.0.0.1")
            git("add", "-A"); git("commit", "-qm", tag); git("tag", tag)
        git("tag", "not-a-release")
        h = rh.release_history(root)
        self.assertEqual(h["tags"], ["0.1.0", "0.2.0"])
        self.assertEqual(h["versions"]["sensor"], {"0.1.0": "0.1.0.0", "0.2.0": "0.2.0.0"})
        self.assertEqual(h["versions"]["vsi/wifi"]["0.2.0"], "0.0.0.1")
        self.assertIsNone(rh.release_history(EMPTY))

    def test_nested_and_shared_component_directories(self):
        root = tmpdir()
        for d in ("sensor", "vsi/wifi", "vsi/kernel", "bootreason", "drm"):
            _meta(root, d, "0.1.0.0")
        self.assertEqual(rh.all_components(root), ["bootreason", "drm", "sensor", "vsi/kernel", "vsi/wifi"])
        self.assertEqual(rh.version_of("sensor", root), "0.1.0.0")
        self.assertEqual(rh.version_of("vsi/wifi", root), "0.1.0.0")

    def test_priority_query_aliases_the_two_state_types(self):
        # Issue.state and PullRequest.state are different enum types; one response name
        # for both is a GraphQL field conflict.
        self.assertIn("issueState: state", rh.PRIORITY_ITEMS)
        self.assertIn("prState: state", rh.PRIORITY_ITEMS)
        self.assertNotIn("number state", rh.PRIORITY_ITEMS)


def _meta_fields(root, d, version, priority="~", devices="[stb, tv]"):
    os.makedirs(os.path.join(root, d), exist_ok=True)
    with open(os.path.join(root, d, "metadata.yaml"), "w") as fh:
        fh.write("component: %s\nversion: %s\ntype: SOC\npriority: %s\ndevices: %s\n"
                 % (d, version, priority, devices))


class MetadataPriority(unittest.TestCase):

    def test_metadata_reads_priority_and_devices(self):
        root = tmpdir()
        _meta_fields(root, "panel", "0.1.0.0", "P3", "[TV]")
        _meta_fields(root, "ffv", "0.0.0.1")
        self.assertEqual(rh.metadata("panel", root), {"version": "0.1.0.0", "priority": "P3", "devices": ("tv",),
                                                      "status": None})
        self.assertEqual(rh.metadata("ffv", root)["priority"], None)
        self.assertEqual(rh.devices_of("ffv", root), "STB, TV")
        self.assertEqual(rh.metadata("crypto", root), {})

    def test_metadata_reads_status_and_marks_the_row(self):
        root = tmpdir()
        for d, status in (("wifi", "RED"), ("panel", "AMBER"), ("drm", "GREEN"), ("ffv", None)):
            os.makedirs(os.path.join(root, d))
            with open(os.path.join(root, d, "metadata.yaml"), "w") as fh:
                fh.write("component: %s\nversion: 0.0.0.1\n" % d + ("status: %s\n" % status if status else ""))
        self.assertEqual(rh.metadata("wifi", root)["status"], "RED")
        self.assertEqual(rh.metadata("ffv", root)["status"], None)
        self.assertEqual([rh.status_marker(d, root) for d in ("wifi", "panel", "drm")], ["🔴 ", "🟡 ", "🟢 "])
        self.assertEqual([rh.status_marker(d, root) for d in ("ffv", "crypto", "(overview)")], ["", "🔴 ", ""])   # no status set; not on develop yet; repo-wide

    def test_metadata_priority_places_the_component_and_rows_group_by_device(self):
        root = tmpdir()
        _meta_fields(root, "drm", "0.2.0.0", "P1")
        _meta_fields(root, "videosink", "0.3.0.0", "P1", "[stb]")
        _meta_fields(root, "hdmiinput", "0.2.0.0", "P1", "[tv]")    # moved up from no section
        _meta_fields(root, "panel", "0.1.0.0", "P2", "[tv]")        # moved from P3 to a new P2
        secs = rh.with_metadata(SECTIONS, rh.all_components(root), root)
        self.assertEqual([s["priority"] for s in secs], ["P1", "P2", "P3"])
        self.assertEqual([r["row"] for r in secs[0]["rows"]], ["drm", "videosink", "hdmiinput"])
        self.assertEqual(secs[1]["rows"], [{"name": "Panel", "row": "panel"}])
        self.assertEqual([r["row"] for r in secs[2]["rows"]], ["(documentation)"])
        self.assertEqual([r["row"] for r in SECTIONS[1]["rows"]], ["panel", "(documentation)"])  # not changed
        page = rh.render([], [], "now", sections=secs, components=rh.all_components(root), root=root)
        self.assertIn("| DRM<br>Version: ![0.2.0.0](https://img.shields.io/badge/0.2.0.0-0969da) | STB, TV | 0 |", page)
        self.assertIn("| hdmiinput<br>Version: ![0.2.0.0](https://img.shields.io/badge/0.2.0.0-0969da) | TV | 0 |", page)

    def test_retired_names_are_not_rows(self):
        # cdm became drm, flash shipped as firmwareupdate, factory was dropped; metrics is label-only.
        root = tmpdir()
        _meta_fields(root, "firmwareupdate", "0.2.0.1", "P2")
        labels = ["component:cdm", "component:flash", "component:factory", "component:metrics"]
        self.assertEqual(rh.all_components(root, labels), ["firmwareupdate"])
        # A repo with no metadata.yaml (linux_binder_idl) has its labels, less the retired ones.
        self.assertEqual(rh.all_components(EMPTY, labels), ["metrics"])
        git = lambda *a: rh.subprocess.run(["git", "-C", root, "-c", "user.name=t", "-c", "user.email=t@t"] + list(a),
                                           check=True, capture_output=True)
        git("init", "-q")
        os.rename(os.path.join(root, "firmwareupdate"), os.path.join(root, "flash"))
        git("add", "-A"); git("commit", "-qm", "a"); git("tag", "0.20.0")
        os.rename(os.path.join(root, "flash"), os.path.join(root, "firmwareupdate"))
        git("add", "-A"); git("commit", "-qm", "b"); git("tag", "0.21.0")
        h = rh.release_history(root)
        self.assertEqual(h["versions"], {"firmwareupdate": {"0.20.0": "0.2.0.1", "0.21.0": "0.2.0.1"}})

    def test_labels_point_tickets_at_their_component(self):
        root = tmpdir()
        _meta_fields(root, "drm", "0.2.0.0", "P1")
        _meta_fields(root, "sensor", "0.3.0.0", "P1")
        with open(os.path.join(root, "sensor", "metadata.yaml"), "a") as fh:
            fh.write("labels: [component:motion_sensor, component:thermal_sensor]\n")
        dirs = rh.label_map(root)
        self.assertEqual(dirs, {"drm": "drm", "motion_sensor": "sensor", "thermal_sensor": "sensor"})
        self.assertEqual(rh.row_name("component:thermal_sensor", dirs), "sensor")
        self.assertEqual(rh.row_name("component:metrics", dirs), "metrics")   # claimed by none
        self.assertEqual(rh.label_dirs(root), dirs)
        # The repo's own: one ticket on both sensor labels is one sensor ticket.
        _meta_fields(root, "bootreason", "0.2.0.0", "P2")
        with open(os.path.join(root, "bootreason", "metadata.yaml"), "a") as fh:
            fh.write("labels: [component:boot]\n")
        dirs = rh.label_map(root)
        # One ticket on both sensor labels is one sensor ticket.
        t = rh.classify(issue(7, labels=["component:motion_sensor", "component:thermal_sensor", "component:boot"]),
                        set(), "2026-11-03", None, dirs=dirs)
        self.assertEqual(t["components"], ["bootreason", "sensor"])
        # Another repo's labels are not mapped through this checkout's metadata.yaml.
        other = rh.classify(issue(8, labels=["component:boot"]), set(), "2026-11-03", None, "rdkcentral/linux_binder_idl")
        self.assertEqual(other["components"], ["boot"])

    def test_a_listed_label_shows_only_with_an_open_ticket(self):
        # Crypto is on the priority list but has no metadata.yaml: it ranks, and shows only with a ticket.
        secs = [{"priority": "P3", "title": "P3 – Low", "about": None, "rows": [
            {"name": "Panel", "row": "panel"}, {"name": "Crypto", "row": "crypto"},
            {"name": "General documentation", "row": "(documentation)"}]}]
        page = rh.render([], [], "now", sections=secs, components=["panel"], root=EMPTY)
        self.assertNotIn("| Crypto |", page)
        self.assertIn("| General documentation |", page)
        t = rh.classify(issue(9, labels=["component:crypto"], milestone="0.24.0"), set(), "2026-11-03", None)
        page = rh.render([t], [{"title": "0.24.0", "due": None}], "now", sections=secs, components=["panel"], root=EMPTY)
        self.assertIn("| 🔴 🟪 Crypto |  | 🟪<br>[![#9", page.split("## P3")[1])

    def test_rows_with_no_directory_are_p1(self):
        # Repo-wide work, and halcompat which has no directory, are P1 (#1053).
        rank = rh.rank_of(rh.read_priorities())
        for row in ("(infrastructure)", "(overview)", "(documentation)", "halcompat"):
            self.assertEqual(rank.get(row), 1, row)
        self.assertEqual(rh.wanted_priority(["scope:overview"], None, rh.read_priorities()), "P1")

    def test_priority_list_agrees_with_metadata(self):
        # The list names a component's priority for people; its metadata.yaml sets it for the
        # scripts. A component in both must not have two priorities.
        listed = {r["row"]: s["priority"] for s in rh.read_priorities() for r in s["rows"]}
        for row in rh.all_components():
            if row in listed:
                self.assertEqual(rh.metadata(row).get("priority"), listed[row], row)



OTHER = "rdkcentral/linux_binder_idl"


class OtherRepo(unittest.TestCase):
    # The fetch and classify helpers take a repo, for a copy of this script in another repo (#1047).

    def test_refs_come_from_the_named_repo(self):
        ref = {"number": 7, "state": "OPEN", "repository": {"isPrivate": False, "nameWithOwner": OTHER},
               "body": "Refs #1"}
        here = rh.classify(issue(1, ref_prs=[ref]), set(), "2026-11-18", None, OTHER)
        elsewhere = rh.classify(issue(1, ref_prs=[ref]), set(), "2026-11-18", None)
        self.assertEqual([p["number"] for p in here["open_prs"]], [7])
        self.assertEqual(elsewhere["open_prs"], [])

    def test_project_fields_for_the_named_repo(self):
        def node(n, repo, prio):
            return {"content": {"number": n, "repository": {"nameWithOwner": repo}},
                    "fieldValues": {"nodes": [{"name": prio, "field": {"name": "Priority"}}]}}
        nodes = [node(1, rh.REPO, "P1 - High"), node(1, OTHER, "P0 - Critical")]
        self.assertEqual(rh.item_fields(nodes, OTHER), {1: {"Priority": "P0 - Critical"}})
        self.assertEqual(rh.item_fields(nodes), {1: {"Priority": "P1 - High"}})


if __name__ == "__main__":
    unittest.main()
