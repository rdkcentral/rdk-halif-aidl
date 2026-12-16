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

"""Tests for scripts/brick-model/brickdraw.py: pictures drawn from YAML.

Run: python3 -m unittest discover -s tests/scripts
"""

import contextlib
import importlib.util
import io
import os
import tempfile
import unittest
import xml.etree.ElementTree as ET

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCRIPTS = os.path.join(ROOT, "scripts", "brick-model")
IMAGES = os.path.join(ROOT, "docs", "whitepapers", "images", "brick-model")
YAML = os.path.join(SCRIPTS, "testing-end-to-end.yaml")

spec = importlib.util.spec_from_file_location("brickdraw", os.path.join(SCRIPTS, "brickdraw.py"))
bd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bd)


def draw(src, out):
    """Run brickdraw without its list of written files on stdout."""
    with contextlib.redirect_stdout(io.StringIO()):
        bd.main(["brickdraw.py", src, out])


class TestBrickdraw(unittest.TestCase):

    def test_every_picture_draws_valid_svg(self):
        with open(YAML) as fh:
            pictures = yaml.safe_load(fh)["pictures"]
        with tempfile.TemporaryDirectory() as out:
            draw(YAML, out)
            for pic in pictures:
                svg = os.path.join(out, pic["name"] + ".svg")
                self.assertTrue(os.path.isfile(svg), pic["name"])
                ET.parse(svg)  # raises if the SVG is not well-formed

    def test_text_from_yaml_is_escaped(self):
        pic = {"pictures": [{"name": "esc", "title": "a < b & c", "panels": [
            {"head": "x & y", "show": [{"kind": "text", "lines": ["<tag>"]}],
             "caption": {"head": "1 < 2", "lines": ["&"]}}]}]}
        with tempfile.TemporaryDirectory() as out:
            src = os.path.join(out, "p.yaml")
            with open(src, "w") as fh:
                yaml.safe_dump(pic, fh)
            draw(src, out)
            svg = os.path.join(out, "esc.svg")
            ET.parse(svg)
            with open(svg) as fh:
                self.assertIn("a &lt; b &amp; c", fh.read())

    def test_every_picture_has_its_png_beside_the_whitepapers(self):
        # The wiki mirror replaces the wiki's images folder with this one,
        # so a picture missing here disappears from the wiki.
        with open(YAML) as fh:
            for pic in yaml.safe_load(fh)["pictures"]:
                self.assertTrue(os.path.isfile(os.path.join(IMAGES, pic["name"] + ".png")), pic["name"])


if __name__ == "__main__":
    unittest.main()
