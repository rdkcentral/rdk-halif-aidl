#!/usr/bin/env python3
# Copyright 2026 RDK Management
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# SPDX-License-Identifier: Apache-2.0
"""release.sh behaviour the runbook (#1076) relies on: --check-milestone, the
GitHub release step of --complete, writes that never guess the release version,
and clean removing a notes file that staging added (#1077)."""

import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ENV = dict(os.environ, NO_COLOR="1", GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.com",
           GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.com")

FAKE_GH = """#!/bin/sh
echo "$@" >> "$FAKE_GH_LOG"
[ -n "$FAKE_GH_OUT" ] && printf '%s\\n' "$FAKE_GH_OUT"
exit "${FAKE_GH_RC:-0}"
"""


class CheckMilestone(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.repo = os.path.join(self.tmp, "repo")
        os.makedirs(os.path.join(self.repo, "scripts"))
        shutil.copy(os.path.join(ROOT, "scripts", "release.sh"), os.path.join(self.repo, "scripts"))
        bin_dir = os.path.join(self.tmp, "bin")
        os.makedirs(bin_dir)
        with open(os.path.join(bin_dir, "gh"), "w") as fh:
            fh.write(FAKE_GH)
        os.chmod(os.path.join(bin_dir, "gh"), 0o755)
        self.log = os.path.join(self.tmp, "gh.log")
        self.env = dict(ENV, PATH=bin_dir + os.pathsep + ENV["PATH"], FAKE_GH_LOG=self.log)
        for args in (["init", "-q", "-b", "develop"], ["commit", "-q", "--allow-empty", "-m", "base"],
                     ["tag", "-a", "0.1.0", "-m", "0.1.0"],
                     ["remote", "add", "origin", "https://github.com/org/repo.git"]):
            subprocess.run(["git", "-C", self.repo, "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false"] + args,
                           check=True, capture_output=True, env=self.env)

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def run_check(self, *args, out="", rc=0):
        env = dict(self.env, FAKE_GH_OUT=out, FAKE_GH_RC=str(rc))
        return subprocess.run([os.path.join(self.repo, "scripts", "release.sh"), "--check-milestone"] + list(args),
                              cwd=self.repo, env=env, capture_output=True, text=True)

    def test_passes_when_every_merged_pr_is_on_the_milestone(self):
        r = self.run_check("--release-version", "0.2.0")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("is on milestone 0.2.0", r.stdout)
        call = open(self.log).read()
        self.assertIn("pr list --repo org/repo --base develop --state merged", call)
        self.assertIn("--search merged:>", call)
        self.assertIn('select(.milestone.title != "0.2.0")', call)

    def test_lists_the_others_and_fails(self):
        r = self.run_check("--release-version", "0.2.0", out="#7 0.3.0 Add #6: Thing\n#9 none Fix #8: Other")
        self.assertEqual(r.returncode, 1)
        self.assertIn("#7 0.3.0 Add #6: Thing", r.stdout + r.stderr)
        self.assertIn("2 merged PR(s) not on milestone 0.2.0", r.stdout + r.stderr)

    def test_a_failed_lookup_fails_instead_of_passing(self):
        r = self.run_check("--release-version", "0.2.0", rc=1)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("Could not list merged PRs", r.stdout + r.stderr)

    def test_takes_the_version_from_the_release_branch(self):
        subprocess.run(["git", "-C", self.repo, "switch", "-q", "-c", "release/0.2.0"], check=True, env=self.env)
        r = self.run_check()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn('select(.milestone.title != "0.2.0")', open(self.log).read())

    def test_needs_a_version(self):
        r = self.run_check()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("needs --release-version", r.stdout + r.stderr)


RELEASE_GH = """#!/bin/sh
# A gh whose release exists once "created": view reads a state file, create writes it
# unless FAKE_CREATE_FAILS is set.
echo "$@" >> "$FAKE_GH_LOG"
case "$1 $2" in
  "release view") [ -f "$FAKE_STATE" ] ;;
  "release create") [ -z "$FAKE_CREATE_FAILS" ] && touch "$FAKE_STATE" ;;
esac
"""


class PublishGithubRelease(unittest.TestCase):
    """--complete's last step: the GitHub release must exist before it reports success."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        bin_dir = os.path.join(self.tmp, "bin")
        os.makedirs(bin_dir)
        with open(os.path.join(bin_dir, "gh"), "w") as fh:
            fh.write(RELEASE_GH)
        os.chmod(os.path.join(bin_dir, "gh"), 0o755)
        self.log, self.state = os.path.join(self.tmp, "gh.log"), os.path.join(self.tmp, "created")
        self.notes = os.path.join(self.tmp, "0.2.0.md")
        open(self.notes, "w").write("notes\n")
        self.env = dict(ENV, PATH=bin_dir + os.pathsep + ENV["PATH"], FAKE_GH_LOG=self.log, FAKE_STATE=self.state)
        text = open(os.path.join(ROOT, "scripts", "release.sh")).read()
        start = text.index("publish_github_release() {")
        self.fn = text[start:text.index("\n}\n", start) + 3]

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def publish(self, **extra):
        stubs = "log() { echo \"$*\"; }\nwarn() { echo \"WARN: $*\" >&2; }\ndie() { echo \"ERROR: $*\" >&2; exit 1; }\n"
        return subprocess.run(["bash", "-c", "set -euo pipefail\n" + stubs + self.fn
                               + '\npublish_github_release 0.2.0 org/repo "%s"' % self.notes],
                              env=dict(self.env, **extra), capture_output=True, text=True)

    def test_creates_the_release_from_the_notes(self):
        r = self.publish()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("published", r.stdout)
        self.assertIn("release create 0.2.0 --repo org/repo --target main --title 0.2.0 --notes-file", open(self.log).read())

    def test_a_failed_create_stops_the_release(self):
        r = self.publish(FAKE_CREATE_FAILS="1")
        self.assertEqual(r.returncode, 1)
        self.assertIn("was not created", r.stderr)
        self.assertIn("--complete --release-version 0.2.0", r.stderr)

    def test_an_existing_release_is_left_alone(self):
        open(self.state, "w").close()
        r = self.publish()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn("release create", open(self.log).read())


class ReleaseVersionAndClean(unittest.TestCase):
    """Writes never guess the release version, and clean undoes what staging added (#1077)."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.repo = os.path.join(self.tmp, "repo")
        os.makedirs(os.path.join(self.repo, "scripts"))
        os.makedirs(os.path.join(self.repo, "docs", "releases"))
        shutil.copy(os.path.join(ROOT, "scripts", "release.sh"), os.path.join(self.repo, "scripts"))
        open(os.path.join(self.repo, "docs", "releases", "0.1.0.md"), "w").write("released\n")
        for args in (["init", "-q", "-b", "develop"], ["add", "-A"], ["commit", "-q", "-m", "base"],
                     ["tag", "-a", "0.1.0", "-m", "0.1.0"],
                     ["remote", "add", "origin", "https://github.com/org/repo.git"]):
            self.git(*args)

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def git(self, *args):
        return subprocess.run(["git", "-C", self.repo, "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false"]
                              + list(args), check=True, capture_output=True, text=True, env=ENV).stdout

    def release(self, *args):
        return subprocess.run([os.path.join(self.repo, "scripts", "release.sh")] + list(args), cwd=self.repo,
                              env=ENV, capture_output=True, text=True, timeout=120)

    def test_writes_refuse_a_guessed_version(self):
        for args in (["stage", "all"], ["--apply"], ["--commit"]):
            r = self.release(*args)
            self.assertNotEqual(r.returncode, 0, args)
            self.assertRegex(r.stdout + r.stderr, r"needs --release-version|No release version given", args)

    def test_a_release_branch_gives_the_version(self):
        self.git("switch", "-q", "-c", "release/0.2.0")
        r = self.release("stage", "all")
        self.assertNotIn("No release version given", r.stdout + r.stderr)

    def test_clean_removes_notes_that_staging_added(self):
        notes = os.path.join(self.repo, "docs", "releases", "0.2.0.md")
        open(notes, "w").write("draft\n")
        self.git("add", "docs/releases/0.2.0.md")
        r = self.release("clean")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertFalse(os.path.exists(notes))
        self.assertEqual(self.git("status", "--short"), "")
        self.assertTrue(os.path.exists(os.path.join(self.repo, "docs", "releases", "0.1.0.md")))


if __name__ == "__main__":
    unittest.main()
