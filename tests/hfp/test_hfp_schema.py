#!/usr/bin/env python3
# * If not stated otherwise in this file or this component's LICENSE file the
# * following copyright and licenses apply:
# *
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
"""Run by hand: python3 -m unittest discover -s tests/hfp

Every HAL Feature Profile with a schema beside it is valid against it.

For each */current/hfp-<name>.schema.json, the hfp-<name>.yaml next to it is
validated. For deviceinfo, each example value must also match its own
pattern and the general regex its PropertyType gives in PropertyType.aidl,
so the profile, the AIDL and VTS share one rule.
"""
import copy
import glob
import os
import re
import sys
import tempfile
import unittest

import jsonschema
import yaml

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import validate_hfp  # noqa: E402
DEVICEINFO = os.path.join(ROOT, "deviceinfo", "current")


def _load(path):
    with open(path, encoding="utf-8") as f:
        return yaml.safe_load(f) if path.endswith(".yaml") else __import__("json").load(f)


def _type_regexes():
    return validate_hfp.property_type_regexes(ROOT)


class EveryProfileMatchesItsSchema(unittest.TestCase):
    def test_profiles(self):
        schemas = glob.glob(os.path.join(ROOT, "*", "current", "hfp-*.schema.json"))
        self.assertTrue(schemas, "no HFP schema found")
        for schema_path in schemas:
            hfp = schema_path.replace(".schema.json", ".yaml")
            with self.subTest(hfp=os.path.relpath(hfp, ROOT)):
                schema = _load(schema_path)
                jsonschema.Draft202012Validator.check_schema(schema)
                jsonschema.Draft202012Validator(
                    schema, format_checker=jsonschema.FormatChecker()).validate(_load(hfp))


class DeviceInfo(unittest.TestCase):
    def setUp(self):
        self.schema = _load(os.path.join(DEVICEINFO, "hfp-deviceinfo.schema.json"))
        self.hfp = _load(os.path.join(DEVICEINFO, "hfp-deviceinfo.yaml"))
        self.types = _type_regexes()

    def test_every_type_has_a_regex(self):
        self.assertEqual(set(self.types), set(self.schema["$defs"]["property"]["properties"]["format"]["enum"]))

    def test_each_value_matches_its_pattern_and_type(self):
        for p in self.hfp["deviceinfo"]["properties"]:
            with self.subTest(key=p["name"]):
                self.assertTrue(re.fullmatch(p["pattern"], p["value"]))
                self.assertTrue(re.fullmatch(self.types[p["format"]], p["value"]))

    def test_mac_takes_six_or_eight_pairs_only(self):
        rx = self.types["MAC"]
        for good in ("00:11:22:33:44:55", "00:12:4B:00:01:02:03:04"):
            self.assertTrue(re.fullmatch(rx, good), good)
        for bad in ("AA:AA:AA:AA:AA", "AA:AA:AA:AA:AA:AA:AA", "aa:bb:cc:dd:ee:ff"):
            self.assertFalse(re.fullmatch(rx, bad), bad)

    def test_names_are_unique(self):
        names = [p["name"] for p in self.hfp["deviceinfo"]["properties"]]
        self.assertEqual(len(names), len(set(names)))

    def test_a_missing_mandatory_key_fails(self):
        bad = copy.deepcopy(self.hfp)
        bad["deviceinfo"]["properties"] = [
            p for p in bad["deviceinfo"]["properties"] if p["name"] != "SERIAL_NUMBER"]
        with self.assertRaises(jsonschema.ValidationError):
            jsonschema.validate(bad, self.schema)

    def test_an_unknown_field_fails(self):
        bad = copy.deepcopy(self.hfp)
        bad["deviceinfo"]["properties"][0]["max_size"] = 32
        with self.assertRaises(jsonschema.ValidationError):
            jsonschema.validate(bad, self.schema)

    def test_a_bad_schema_version_fails(self):
        for version in ("1.0", "2.0.0", "0.9.0", "1.0.0-rc.1"):
            bad = copy.deepcopy(self.hfp)
            bad["deviceinfo"]["schema_version"] = version
            with self.subTest(version=version), self.assertRaises(jsonschema.ValidationError):
                jsonschema.validate(bad, self.schema)

    def test_a_compatible_schema_version_passes(self):
        for version in ("1.0.0", "1.2.0", "1.0.3"):
            good = copy.deepcopy(self.hfp)
            good["deviceinfo"]["schema_version"] = version
            with self.subTest(version=version):
                jsonschema.validate(good, self.schema)


class Validator(unittest.TestCase):
    """scripts/validate_hfp.py, as a platform team runs it on its own profile."""

    def _run(self, hfp):
        with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False) as f:
            yaml.safe_dump(hfp, f)
        try:
            return validate_hfp.main([f.name])
        finally:
            os.unlink(f.name)

    def setUp(self):
        self.hfp = _load(os.path.join(DEVICEINFO, "hfp-deviceinfo.yaml"))

    def test_the_reference_profile_is_valid(self):
        self.assertEqual(self._run(self.hfp), 0)

    def test_a_value_that_breaks_its_pattern_fails(self):
        bad = copy.deepcopy(self.hfp)
        bad["deviceinfo"]["properties"][0]["value"] = "x" * 40
        self.assertEqual(self._run(bad), 1)

    def test_an_unreadable_file_is_status_2(self):
        self.assertEqual(validate_hfp.main(["/nonexistent/hfp-deviceinfo.yaml"]), 2)


if __name__ == "__main__":
    unittest.main()
