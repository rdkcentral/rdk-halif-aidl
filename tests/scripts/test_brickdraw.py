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
import struct
import tempfile
import unittest
from unittest import mock
import xml.etree.ElementTree as ET

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCRIPTS = os.path.join(ROOT, "scripts", "brick-model")
IMAGES = os.path.join(ROOT, "docs", "whitepapers", "images", "brick-model")
YAML = os.path.join(SCRIPTS, "testing-end-to-end.yaml")
WHITEPAPER = os.path.join(SCRIPTS, "whitepaper-pictures.yaml")
SOURCES = (YAML, WHITEPAPER)

spec = importlib.util.spec_from_file_location("brickdraw", os.path.join(SCRIPTS, "brickdraw.py"))
bd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bd)


def draw(src, out, *flags):
    """Run brickdraw without its list of written files on stdout."""
    with contextlib.redirect_stdout(io.StringIO()):
        bd.main(["brickdraw.py", src, out] + list(flags))


def png_size(path):
    """Width and height from a PNG's IHDR chunk."""
    with open(path, "rb") as fh:
        head = fh.read(24)
    return struct.unpack(">II", head[16:24])


def write_yaml(out, pictures):
    src = os.path.join(out, "p.yaml")
    with open(src, "w") as fh:
        yaml.safe_dump({"pictures": pictures}, fh, allow_unicode=True)
    return src


# One of every canvas item and iso part, so each kind is drawn at least once.
EVERY_KIND = {"name": "every-kind", "layout": "canvas", "size": [800, 600], "title": "t", "subtitle": "s", "items": [
    {"kind": "text", "x": 10, "y": 20, "lines": ["a", "b"], "anchor": "middle", "rotate": -90},
    {"kind": "rect", "x": 1, "y": 1, "w": 9, "h": 9, "fill": "blue", "dash": "4 4", "opacity": 0.5},
    {"kind": "panel", "x": 1, "y": 1, "w": 99, "h": 99, "badge": 1, "head": "h", "sub": ["s"]},
    {"kind": "badge", "x": 5, "y": 5, "n": 2},
    {"kind": "line", "points": [[0, 0], [9, 9]], "arrow": True, "arrow_start": True, "colour": "red"},
    {"kind": "path", "d": "M0,0 L5,5", "dash": "2 2"},
    {"kind": "circle", "x": 5, "y": 5},
    {"kind": "tick", "x": 5, "y": 5}, {"kind": "cross", "x": 5, "y": 5}, {"kind": "plus", "x": 5, "y": 5},
    {"kind": "person", "x": 5, "y": 5}, {"kind": "people", "x": 5, "y": 5, "n": 3, "per_row": 2},
    {"kind": "node", "x": 1, "y": 1, "w": 99, "h": 50, "head": "n", "sub": ["s"]},
    {"kind": "diamond", "x": 50, "y": 50, "w": 99, "h": 50, "head": "d"},
    {"kind": "legend", "x": 5, "y": 5, "rows": [["green", "g"], ["#123456", "h"]]},
    {"kind": "magnifier", "x": 5, "y": 5},
    {"kind": "iso", "x": 300, "y": 300, "u": 10, "opacity": 0.5, "parts": [
        {"plate": [0, 0, 0, 4, 2]},
        {"brick": [0, 0, 0, 2, 2, 1], "colour": "gold", "label": "v1", "face": "side"},
        {"brick": [2, 0, 0, 2, 2, 1], "ghost": True, "label": "g", "size": 10},
        {"wall": [0, 0, 1], "colour": "blue", "label": "w"},
        {"label": "l", "at": [0, 2, 0], "face": "top", "stroke": "none"},
        {"line": [[0, 0, 0], [0, 0, 2]], "dash": "3 3"},
        {"dot": [0, 0, 0]}]},
    {"kind": "group", "dx": 5, "dy": 5, "scale": 0.5, "opacity": 0.5,
     "items": [{"kind": "text", "x": 0, "y": 0, "s": "in a group"}]},
    {"kind": "title", "s": "again", "sub": "under"},
]}


class TestBrickdraw(unittest.TestCase):

    def test_every_picture_draws_valid_svg(self):
        for src in SOURCES:
            with open(src) as fh:
                pictures = yaml.safe_load(fh)["pictures"]
            with tempfile.TemporaryDirectory() as out:
                draw(src, out)
                for pic in pictures:
                    svg = os.path.join(out, pic["name"] + ".svg")
                    self.assertTrue(os.path.isfile(svg), pic["name"])
                    ET.parse(svg)  # raises if the SVG is not well-formed

    def test_every_canvas_kind_draws(self):
        self.assertEqual(set(bd.CANVAS), {i["kind"] for i in EVERY_KIND["items"]})
        with tempfile.TemporaryDirectory() as out:
            draw(write_yaml(out, [EVERY_KIND]), out)
            ET.parse(os.path.join(out, "every-kind.svg"))

    def test_canvas_text_is_escaped(self):
        pic = {"name": "esc", "layout": "canvas", "title": "a < b", "items": [
            {"kind": "text", "x": 0, "y": 0, "s": "x & y"},
            {"kind": "group", "items": [{"kind": "node", "x": 0, "y": 0, "w": 9, "h": 9, "head": "<n>"}]}]}
        with tempfile.TemporaryDirectory() as out:
            draw(write_yaml(out, [pic]), out)
            svg = os.path.join(out, "esc.svg")
            ET.parse(svg)
            with open(svg) as fh:
                body = fh.read()
            for s in ("a &lt; b", "x &amp; y", "&lt;n&gt;"):
                self.assertIn(s, body)

    def test_only_draws_the_named_pictures_at_their_png_width(self):
        pics = [{"name": n, "layout": "canvas", "size": [400, 200], "png_width": 300, "items": []}
                for n in ("one", "two")]
        # check the converter call, not the converter: CI has no rsvg-convert
        calls = []
        with tempfile.TemporaryDirectory() as out, \
                mock.patch.object(bd.subprocess, "run", side_effect=lambda cmd, **kw: calls.append(cmd)):
            draw(write_yaml(out, pics), out, "--png", "--only", "two")
            self.assertFalse(os.path.exists(os.path.join(out, "one.svg")))
            self.assertEqual(calls, [["rsvg-convert", "-w", "300", "-o", os.path.join(out, "two.png"),
                                      os.path.join(out, "two.svg")]])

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
        for src in SOURCES:
            with open(src) as fh:
                for pic in yaml.safe_load(fh)["pictures"]:
                    png = os.path.join(IMAGES, pic["name"] + ".png")
                    self.assertTrue(os.path.isfile(png), pic["name"])
                    self.assertEqual(png_size(png)[0], pic.get("png_width", 2000), pic["name"])


if __name__ == "__main__":
    unittest.main()
