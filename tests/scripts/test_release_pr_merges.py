"""release.sh analyses PRs merged with a merge commit, and skips only the
merges that bring a release back into develop."""

import re
import subprocess
import unittest
from pathlib import Path

RELEASE_SH = (Path(__file__).resolve().parents[2] / "scripts/release.sh").read_text()


def is_back_merge(subject):
    function = re.search(r"^is_release_back_merge\(\) \{.*?^\}\n", RELEASE_SH, re.S | re.M)
    assert function
    script = function.group(0) + 'is_release_back_merge "$1"'
    return subprocess.run(["bash", "-c", script, "_", subject], check=False).returncode == 0


class ReleasePrMerges(unittest.TestCase):
    def test_pr_merges_are_analysed(self):
        for subject in (
            "Merge pull request #910 from rdkcentral/feature/869-common-removal",
            "Merge #1010: Sort IAudioSinkController imports (#1007)",
            "Fix #954: Script needs only Python and git",
            "Merge branch 'maintenance' into develop",
            "Merge branch 'main-feature' into develop",
        ):
            with self.subTest(subject=subject):
                self.assertFalse(is_back_merge(subject))

    def test_release_back_merges_are_skipped(self):
        for subject in (
            "Merge tag '0.23.1' into develop",
            "Merge branch 'release/0.22.0' into develop",
            "Merge branch 'main' into develop",
        ):
            with self.subTest(subject=subject):
                self.assertTrue(is_back_merge(subject))

    def test_the_commit_walk_uses_it(self):
        walk = RELEASE_SH[RELEASE_SH.index('for sha in "${FP_COMMITS[@]}"'):]
        self.assertIn('if is_release_back_merge "${subject}"', walk[:1500])

    def test_plan_is_consumed_before_the_options_are_read(self):
        self.assertRegex(RELEASE_SH, r"\n    plan\)\n(?:\s+#.*\n)*\s+shift\n")


if __name__ == "__main__":
    unittest.main()
