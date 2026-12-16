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

"""Tests for scripts/wiki_mirror.py: link rewriting and the files it writes.

Run: python3 -m unittest discover -s tests/scripts
"""

import importlib.util
import os
import re
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
spec = importlib.util.spec_from_file_location("wiki_mirror",
                                              os.path.join(ROOT, "scripts", "wiki_mirror.py"))
wm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wm)

PAGES = {"docs/a/one.md": "Page:-One-—-first", "docs/a/two.md": "Page-Two"}
REPO = "org/repo"


class ToWiki(unittest.TestCase):
    def wiki(self, text, source="docs/a/one.md"):
        return wm.to_wiki(source, text, PAGES, REPO)

    def test_link_to_a_mirrored_document_points_at_its_wiki_page(self):
        out = self.wiki("See [two](two.md).")
        self.assertIn("[two](https://github.com/org/repo/wiki/Page-Two)", out)

    def test_anchor_is_kept(self):
        out = self.wiki("[two](two.md#the-rule)")
        self.assertIn("(https://github.com/org/repo/wiki/Page-Two#the-rule)", out)

    def test_page_name_is_percent_encoded(self):
        out = self.wiki("[one](one.md)", source="docs/a/two.md")
        self.assertIn("/wiki/Page:-One-%E2%80%94-first)", out)

    def test_link_through_a_parent_folder_resolves(self):
        out = wm.to_wiki("docs/b/three.md", "[two](../a/two.md)", PAGES, REPO)
        self.assertIn("/wiki/Page-Two)", out)

    def test_other_links_and_pictures_are_left_alone(self):
        text = "[x](other.md) ![p](images/p.png) [u](https://example.org/a.md)"
        self.assertTrue(self.wiki(text).endswith(text))

    def test_first_line_names_the_source(self):
        first = self.wiki("# T\n").splitlines()[0]
        self.assertTrue(first.startswith("<!--") and "docs/a/one.md" in first)


class Build(unittest.TestCase):
    def test_writes_each_page_and_replaces_each_folder(self):
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as out:
            os.makedirs(os.path.join(root, "docs/a/images"))
            for name, text in (("docs/a/one.md", "[two](two.md)"), ("docs/a/two.md", "# Two"),
                               ("docs/a/images/p.png", "png")):
                with open(os.path.join(root, name), "w", encoding="utf-8") as fh:
                    fh.write(text)
            os.makedirs(os.path.join(out, "images"))
            with open(os.path.join(out, "images", "stale.png"), "w") as fh:
                fh.write("old")
            wm.build(out, root, PAGES, {"docs/a/images": "images"}, REPO)
            self.assertEqual(sorted(os.listdir(out)),
                             ["Page-Two.md", "Page:-One-—-first.md", "images"])
            self.assertEqual(os.listdir(os.path.join(out, "images")), ["p.png"])


    def test_refuses_an_output_that_overlaps_a_source_folder(self):
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "docs/a/images"))
            with open(os.path.join(root, "docs/a/images/p.png"), "w") as fh:
                fh.write("png")
            with self.assertRaises(SystemExit):
                wm.build(os.path.join(root, "docs/a"), root, {}, {"docs/a/images": "images"}, REPO)
            self.assertTrue(os.path.isfile(os.path.join(root, "docs/a/images/p.png")))


    def test_refuses_an_output_that_overlaps_another_source_folder(self):
        with tempfile.TemporaryDirectory() as root:
            for name in ("docs/a/images/p.png", "scripts/b/draw.py"):
                os.makedirs(os.path.dirname(os.path.join(root, name)))
                with open(os.path.join(root, name), "w") as fh:
                    fh.write("x")
            with self.assertRaises(SystemExit):
                wm.build(os.path.join(root, "scripts"), root, {},
                         {"docs/a/images": "b", "scripts/b": "c"}, REPO)
            self.assertTrue(os.path.isfile(os.path.join(root, "scripts/b/draw.py")))


class Push(unittest.TestCase):
    def test_rebases_and_retries_when_another_publisher_pushed_first(self):
        # no hooks: a user's global hooks (an identity check, say) would
        # refuse the throwaway committer
        me = ["git", "-c", "user.name=t", "-c", "user.email=t@example.org",
              "-c", "core.hooksPath=/dev/null"]

        def run(*args):
            subprocess.run(me + list(args), check=True, capture_output=True)

        with tempfile.TemporaryDirectory() as tmp:
            bare, one, two = (os.path.join(tmp, n) for n in ("bare", "one", "two"))
            run("init", "-q", "--bare", bare)
            run("clone", "-q", bare, one)
            run("-C", one, "commit", "-q", "--allow-empty", "-m", "start")
            run("-C", one, "push", "-q", "origin", "HEAD")
            run("clone", "-q", bare, two)
            for clone, name in ((one, "heatmap"), (two, "mirror")):
                with open(os.path.join(clone, name + ".md"), "w") as fh:
                    fh.write(name)
                run("-C", clone, "add", "-A")
                run("-C", clone, "commit", "-q", "-m", name)
            run("-C", one, "push", "-q")
            wm.push(me, two)
            run("-C", one, "pull", "-q", "--rebase")
            self.assertEqual(sorted(f for f in os.listdir(one) if f.endswith(".md")),
                             ["heatmap.md", "mirror.md"])


class Sources(unittest.TestCase):
    """The documents and folders the script names exist, and their links resolve."""

    def test_every_source_exists(self):
        for path in list(wm.PAGES) + list(wm.FOLDERS):
            self.assertTrue(os.path.exists(os.path.join(ROOT, path)), path)

    def test_every_picture_a_page_shows_is_in_a_mirrored_folder(self):
        for source in wm.PAGES:
            here = os.path.dirname(source)
            with open(os.path.join(ROOT, source), encoding="utf-8") as fh:
                for picture in re.findall(r"!\[[^\]]*\]\(([^)\s]+)\)", fh.read()):
                    path = os.path.normpath(os.path.join(here, picture))
                    self.assertTrue(os.path.isfile(os.path.join(ROOT, path)), path)
                    self.assertTrue(any(path.startswith(f + "/") for f in wm.FOLDERS), path)


if __name__ == "__main__":
    unittest.main()
