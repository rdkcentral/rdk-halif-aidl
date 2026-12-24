"""Tests for scripts/upgrade_diff.sh, run on released snapshots."""

import shutil
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def run(*args):
    return subprocess.run(
        [str(REPO / "scripts/upgrade_diff.sh"), *args],
        capture_output=True, text=True, timeout=120, check=False,
    )


class UpgradeDiff(unittest.TestCase):
    def compare(self, component, old, new):
        out = REPO / f"out/upgrade/{component}-{old}-to-{new}"
        shutil.rmtree(out, ignore_errors=True)
        self.addCleanup(shutil.rmtree, out, ignore_errors=True)
        result = run(component, old, new)
        self.assertEqual(result.returncode, 0, result.stderr)
        return out, result.stdout

    def test_lists_released_versions_only(self):
        result = run("audiomixer")
        self.assertEqual(result.returncode, 0, result.stderr)
        listed = result.stdout.split()
        self.assertLessEqual({"0.2.0.0", "0.3.0.0"}, set(listed))
        self.assertNotIn("current", listed)

    def test_retired_component_can_still_be_compared(self):
        # common has released versions but no metadata.yaml.
        out, _ = self.compare("common", "0.1.0.0", "0.3.0.0")
        self.assertTrue((out / "contract.diff").read_text())
        # It has no feature profile either, so the prompt does not ask for one.
        self.assertNotIn("feature profile", (out / "prompt.md").read_text())

    def test_writes_the_three_files(self):
        out, stdout = self.compare("audiomixer", "0.2.0.0", "0.3.0.0")
        self.assertEqual(
            sorted(p.name for p in out.iterdir()),
            ["contract.diff", "interface-changes.txt", "prompt.md"])
        changes = (out / "interface-changes.txt").read_text()
        self.assertTrue(changes.startswith("class: "), changes)
        self.assertIn(changes, stdout)
        prompt = (out / "prompt.md").read_text()
        self.assertIn("from audiomixer 0.2.0.0 to audiomixer 0.3.0.0", prompt)
        self.assertIn(str(out / "interface-changes.txt"), prompt)
        self.assertIn("interface.yaml", prompt)
        self.assertIn("hfp-audiomixer.yaml", prompt)

    def test_lists_methods_added_beside_a_reorder(self):
        out, _ = self.compare("audiomixer", "0.2.0.0", "0.3.0.0")
        changes = (out / "interface-changes.txt").read_text()
        self.assertIn("method_reordered  interface com.rdk.hal.audiomixer.IAudioMixer ", changes)
        for method in ("registerEventListener", "unregisterEventListener"):
            self.assertEqual(changes.count(
                "method_added  interface com.rdk.hal.audiomixer.IAudioMixer  "
                f"boolean {method}("), 1, changes)

    def test_prompt_names_profiles_kept_beside_the_aidl(self):
        out, _ = self.compare("sensor", "0.1.0.0", "0.3.0.0")
        prompt = (out / "prompt.md").read_text()
        diff = (out / "contract.diff").read_text()
        for profile in ("hfp-sensor-motion.yaml", "hfp-sensor-thermal.yaml"):
            self.assertIn(profile, prompt)
        self.assertIn("hfp-sensor-thermal.yaml", diff)

    def test_contract_diff_leaves_out_generated_code(self):
        out, _ = self.compare("audiomixer", "0.2.0.0", "0.3.0.0")
        diff = (out / "contract.diff").read_text()
        self.assertIn(".aidl", diff)
        self.assertIn("interface.yaml", diff)
        self.assertNotIn("/include/", diff)
        self.assertNotIn("/src/", diff)

    def test_contract_diff_has_hand_written_headers(self):
        out, _ = self.compare("avbuffer", "0.2.0.0", "0.2.1.0")
        diff = (out / "contract.diff").read_text()
        self.assertIn("avbufferhelper.h", diff)
        self.assertIn("releaseAVBufferHelperInstance", diff)
        self.assertIn("avbufferhelper.h", (out / "prompt.md").read_text())

    def test_rejects_bad_arguments(self):
        for args, message in (
            (("nosuch",), "No component with released versions"),
            (("audiomixer", "9.9.9.9", "0.3.0.0"), "no released version 9.9.9.9"),
            (("audiomixer", "0.3.0.0", "current"), "no released version current"),
            (("audiomixer", "0.3.0.0", "0.3.0.0"), "the same"),
            (("audiomixer", "0.3.0.0"), "Usage"),
            ((), "Usage"),
        ):
            with self.subTest(args=args):
                result = run(*args)
                self.assertEqual(result.returncode, 1)
                self.assertIn(message, result.stderr)


if __name__ == "__main__":
    unittest.main()
