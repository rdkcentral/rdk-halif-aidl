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

"""Tests for how the change-class labels are read: New Interface is its own
class, below Major and above Minor (#973).

Run: python3 -m unittest discover -s tests/scripts
"""

import importlib.util
import os
import re
import subprocess
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def _load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(ROOT, "scripts", name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


pie = _load("project_interface_effect")
pcc = _load("pr_change_class")
acc = _load("apply_change_class")


class ProjectInterfaceEffect(unittest.TestCase):

    def test_new_interface_alone_is_new_interface(self):
        self.assertEqual(pie.class_of(["New Interface"]), "New Interface")

    def test_new_interface_outranks_minor(self):
        self.assertEqual(pie.class_of(["New Interface", "Minor Change"]), "New Interface")

    def test_major_outranks_new_interface(self):
        self.assertEqual(pie.class_of(["New Interface", "Major Change"]), "Major")

    def test_cr_still_major(self):
        self.assertEqual(pie.class_of(["CR", "Major Change"]), "CR-Major")
        self.assertIn("Major Change", pie.WRITEBACK_LABELS["CR-Major"])

    def test_new_interface_writes_no_major(self):
        self.assertEqual(pie.WRITEBACK_LABELS["New Interface"], ["New Interface"])


class PrChangeClass(unittest.TestCase):

    def test_new_interface_is_explicit_minor(self):
        self.assertEqual(pcc.label_class("New Interface,enhancement"), ("minor", True))

    def test_major_wins_over_new_interface(self):
        self.assertEqual(pcc.label_class("New Interface,Major Change"), ("major", True))

    def test_no_class_label(self):
        self.assertEqual(pcc.label_class("enhancement"), ("minor", False))

    def test_label_below_compiler_fails(self):
        failed, line = pcc.verdict("minor", "major", override=False)
        self.assertTrue(failed)
        self.assertIn("Major Change", line)
        self.assertIn(pcc.OVERRIDE, line)

    def test_override_passes_and_shows_compiler(self):
        failed, line = pcc.verdict("minor", "major", override=True)
        self.assertFalse(failed)
        self.assertIn("**major**", line)
        self.assertIn(pcc.OVERRIDE, line)

    def test_label_covering_compiler_passes_either_way(self):
        for override in (False, True):
            failed, line = pcc.verdict("major", "minor", override)
            self.assertFalse(failed)
            self.assertIn("covers", line)

    def test_override_is_not_a_change_class(self):
        self.assertEqual(pcc.label_class("Change Class Override,Minor Change"), ("minor", True))
        self.assertEqual(pcc.label_class(pcc.OVERRIDE), ("minor", False))


class ApplyLive(unittest.TestCase):
    """The labeller re-reads the live labels before it edits (#1105)."""

    def test_override_added_since_the_check_stands(self):
        self.assertEqual(acc.decide("Major Change", ["Minor Change"], {"Minor Change", acc.OVERRIDE})[0], [])
        self.assertTrue(acc.decide("Major Change", [], {acc.OVERRIDE})[1])

    def test_a_request_cannot_lower_a_maintainers_class(self):
        self.assertTrue(acc.decide("documentation", ["Major Change"], {"Major Change"})[1])
        self.assertTrue(acc.decide("Minor Change", [], {"Major Change"})[1])

    def test_a_raise_replaces_only_live_lower_labels(self):
        self.assertEqual(acc.decide("Major Change", ["Minor Change"], {"Minor Change"}), (["Minor Change"], None))
        self.assertEqual(acc.decide("Major Change", ["Minor Change"], {"bug"}), ([], None))

    def test_already_labelled_is_left_alone(self):
        self.assertTrue(acc.decide("documentation", [], {"documentation"})[1])


if __name__ == "__main__":
    unittest.main()


class SyncVerb(unittest.TestCase):
    """release.sh sync-labels: when a PR's class label is raised, lowered or kept (#973)."""

    @staticmethod
    def verb(want, have, all_owned, labels):
        src = open(os.path.join(os.path.dirname(__file__), "..", "..", "scripts", "release.sh")).read()
        func = re.search(r"^_sync_verb\(\) \{.*?^\}", src, re.M | re.S).group(0)
        out = subprocess.run(["bash", "-c", func + '\n_sync_verb "$@"', "-", str(want), str(have), str(all_owned),
                              "\n".join(labels)], capture_output=True, text=True, check=True)
        return out.stdout.strip()

    def test_raise(self):
        self.assertEqual(self.verb(3, 2, 1, ["Minor Change"]), "raise")

    def test_lower_when_every_component_is_owned(self):
        self.assertEqual(self.verb(1, 2, 1, ["Minor Change"]), "lower")

    def test_keep_when_a_component_is_not_owned(self):
        self.assertEqual(self.verb(1, 2, 0, ["Minor Change"]), "keep")

    def test_cr_is_never_lowered(self):
        self.assertEqual(self.verb(2, 3, 1, ["CR", "Major Change"]), "keep")

    def test_new_interface_is_never_lowered(self):
        self.assertEqual(self.verb(1, 2, 1, ["New Interface"]), "keep")


class Labelling(unittest.TestCase):
    """The label the labeller applies so every PR carries its class (#1105)."""

    @staticmethod
    def run_(labels, need, rows, paths=("x/current/a.aidl",)):
        have, explicit = pcc.label_class(labels)
        names = pcc.label_names(labels)
        return pcc.labelling(names, have, explicit, pcc.OVERRIDE in names, need, rows, list(paths))

    ROW = [("audiosink", "none", "no interface change")]

    def test_unlabelled_comment_only_change_is_documentation(self):
        self.assertEqual(self.run_("component:audiosink", "none", self.ROW), ("documentation", []))

    def test_unlabelled_major_is_labelled_major(self):
        self.assertEqual(self.run_("", "major", [("a", "major", "wire")]), ("Major Change", []))

    def test_raise_replaces_the_lower_class(self):
        self.assertEqual(self.run_("Minor Change", "major", [("a", "major", "wire")]),
                         ("Major Change", ["Minor Change"]))

    def test_never_lowered(self):
        self.assertEqual(self.run_("Major Change", "none", self.ROW), (None, []))

    def test_label_already_right(self):
        self.assertEqual(self.run_("documentation", "none", self.ROW), (None, []))
        self.assertEqual(self.run_("Minor Change", "minor", [("a", "minor", "added")]), (None, []))

    def test_override_stands(self):
        self.assertEqual(self.run_("documentation," + pcc.OVERRIDE, "major", [("a", "major", "w")]), (None, []))

    def test_new_component_is_new_interface(self):
        self.assertEqual(self.run_("", "none", [("ringbuffer", "new", "new")]), ("New Interface", []))
        self.assertEqual(self.run_("Minor Change", "none", [("ringbuffer", "new", "new")]),
                         ("New Interface", ["Minor Change"]))

    def test_new_component_with_a_break_is_major(self):
        rows = [("ringbuffer", "new", "new"), ("a", "major", "w")]
        self.assertEqual(self.run_("New Interface", "major", rows), ("Major Change", []))

    def test_unknown_component_is_left_to_the_release(self):
        self.assertEqual(self.run_("", "none", [("a", "unknown", "base does not build")]), (None, []))

    def test_docs_only_pr(self):
        self.assertEqual(self.run_("", "none", [], ["docs/x.md", "README.md"]), ("documentation", []))

    def test_tooling_pr(self):
        self.assertEqual(self.run_("", "none", [], ["scripts/a.py", "docs/x.md"]),
                         ("scope:infrastructure", []))

    def test_outside_current_keeps_any_class_label(self):
        self.assertEqual(self.run_("bug", "none", [], ["scripts/a.py"]), (None, []))

    def test_no_interface_change_keeps_a_class_already_given(self):
        rows = [("audiosink", "none", "no interface change")]
        self.assertEqual(self.run_("scope:infrastructure", "none", rows), (None, []))
        self.assertEqual(self.run_("bug", "bugfix", rows), (None, []))
