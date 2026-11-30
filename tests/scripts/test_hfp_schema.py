#!/usr/bin/env python3
"""Tests for scripts/hfp_schema.py (needs ruamel.yaml and pykwalify)."""

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import hfp_schema  # noqa: E402


class SchemaFixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name).resolve()
        self.saved_root = hfp_schema.REPO_ROOT
        hfp_schema.REPO_ROOT = root
        self.addCleanup(setattr, hfp_schema, "REPO_ROOT", self.saved_root)
        self.cur = root / "demo" / "current"
        pkg = self.cur / "com" / "rdk" / "hal" / "demo"
        pkg.mkdir(parents=True)
        (pkg / "Caps.aidl").write_text(
            "package com.rdk.hal.demo;\nparcelable Caps {\n"
            "    double[] ratesHz;\n    int count;\n}\n")
        (pkg / "Kind.aidl").write_text(
            "package com.rdk.hal.demo;\nenum Kind {\n    A = 0,\n    B = 1,\n}\n")

    def generate(self, hfp_text):
        hfp = self.cur / "hfp-demo.yaml"
        hfp.write_text(hfp_text)
        hfp_schema._CTX["problems"] = []
        return hfp_schema.generate_schema(hfp)


class DoubleFields(SchemaFixture):
    def test_double_array_accepts_fractions(self):
        text = self.generate("demo:\n  ratesHz:\n    - 50\n    - 60\n  count: 3\n")
        self.assertIn("type: number", text)
        # the int field stays an int
        self.assertEqual(text.count("type: int"), 1)


class InvalidReferenceMembers(SchemaFixture):
    def test_stale_member_is_reported(self):
        self.generate("demo:\n  supportedKinds:\n    - A\n    - GONE\n")
        problems = hfp_schema._CTX["problems"]
        self.assertEqual(len(problems), 1)
        self.assertIn("GONE", problems[0])
        self.assertIn("Kind", problems[0])

    def test_valid_members_report_nothing(self):
        text = self.generate("demo:\n  supportedKinds:\n    - A\n")
        self.assertEqual(hfp_schema._CTX["problems"], [])
        self.assertIn("AIDL enum com.rdk.hal.demo.Kind", text)


class ReleaseNeedsFiles(unittest.TestCase):
    def test_release_without_files_is_rejected(self):
        with self.assertRaises(SystemExit) as cm:
            hfp_schema.main(["validate", "--release", "0.1.0.0"])
        self.assertEqual(cm.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
