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

"""Draw Brick Model pictures from a YAML file, in the style of the other
scripts here, using their helpers.

    brickdraw.py pictures.yaml OUTDIR [--png]

Writes OUTDIR/<name>.svg for every picture in the file; --png also writes
OUTDIR/<name>.png at 2000 px wide with rsvg-convert. The YAML format is in
brickdraw.md beside this script.
"""
import html
import os
import subprocess
import sys

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import text, badge  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel, tick, arrow, person  # noqa: E402
import p17_p19_oss_deep_dive  # noqa: E402,F401  (adds orange, teal, purple, yellow, tan)
from p30_p33_test_strategy import title, write, caption, one_brick, lone_plate, sheet  # noqa: E402
from p38_p41_vdevice import LILAC, PALE, CREAM, PURPLE, GOLD, GREEN, BLUE, RED  # noqa: E402
from p42_p43_vdevice_hosts import box  # noqa: E402
from p47_p54_developer_guide import tower  # noqa: E402

FILLS = {"pale": PALE, "lilac": LILAC, "cream": CREAM, "blue": "#f1f5fc", "white": "#ffffff"}
INKS = {"purple": PURPLE, "gold": GOLD, "green": GREEN, "blue": BLUE, "red": RED, "ink": INK, "muted": MUTED}
LEFT, RIGHT, GAP, TOP = 60, 1940, 36, 192


def colour(name, table):
    return table.get(name, name)


# --- things that sit in a panel: each returns (svg lines, height used) ----------------------

def draw_brick(it, cx, y, w):
    u = it.get("size", min(26, w // 17))
    plate = it.get("plate")
    h = int(3.6 * u) + (int(plate * u) + int(0.4 * u) if plate is not None else 0)
    cy = y + h - int(1.6 * u)
    return one_brick(cx, cy, u, it.get("label", ""), it.get("font", int(u * 0.72)),
                     it.get("colour", "yellow"), plate), h


def draw_plate(it, cx, y, w):
    u = it.get("size", min(26, w // 17))
    h = int(2.2 * u)
    return lone_plate(cx, y + h - int(0.6 * u), u, it.get("opacity", 1.0)), h


def draw_bricks(it, cx, y, w):
    """A row of bricks side by side, each {label, colour}."""
    row = it["row"]
    u = it.get("size", min(18, w // (9 * len(row) + 2)))
    step = int(9.2 * u)
    x0 = cx - step * (len(row) - 1) // 2
    out, h = [], int(3.6 * u)
    for n, b in enumerate(row):
        out += one_brick(x0 + n * step, y + h - int(1.6 * u), u, b.get("label", ""),
                         b.get("font", int(u * 0.8)), b.get("colour", "grey"))
    return out, h


def draw_stack(it, cx, y, w):
    u = it.get("size", min(30, w // 14))
    walls = [tuple(x) for x in it.get("walls", [["green", "vendor"], ["blue", "middleware"]])]
    hot = {tuple(b) for b in it.get("hot", [])}
    h = int((2.2 * len(walls) + 4.2) * u)
    out = tower(cx, y + h - int(2.6 * u), u, walls, (lambda a, b, c: "yellow" if (a, b, c) in hot else None),
                it.get("lid"))
    return out, h


def draw_sheet(it, cx, y, w):
    rows = [tuple(r) for r in it.get("rows", [])]
    sw = min(it.get("width", w - 60), w - 40)
    h = 76 + 38 * len(rows)
    return sheet(cx - sw // 2, y, sw, h, it.get("head", ""), rows, colour(it.get("colour", "purple"), INKS)), h + 10


def draw_box(it, cx, y, w):
    """A plain labelled box: a tool or a service, not a brick."""
    lines = it.get("lines", [])
    bw = min(it.get("width", w - 80), w - 40)
    h = it.get("height", 40 + 40 * len(lines))
    ink = colour(it.get("colour", "purple"), INKS)
    out = [box(cx - bw // 2, y, bw, h, "#ffffff", ink, width=3, dash="10 8" if it.get("planned") else "")]
    for n, s in enumerate(lines):
        first = (30 if w > 380 else 24) if n == 0 else (24 if w > 380 else 20)
        out.append(text(cx, y + 48 + n * 40, s, first, ink if n == 0 else MUTED,
                        "bold" if n == 0 else "normal", anchor="middle"))
    return out, h


def draw_people(it, cx, y, w):
    narrow = w < 380
    big, small, step = (22, 18, 80) if narrow else (26, 21, 92)
    out = []
    x = cx - (w - (50 if narrow else 80)) // 2
    for n, p in enumerate(it["who"]):
        py = y + n * step
        out.append('<g opacity="0.55">' if p.get("planned") else "<g>")
        out.append(person(x + 24, py + 16, colour(p.get("colour", "blue"), INKS)))
        out.append("</g>")
        out.append(text(x + 66, py + 30, p["name"], big, INK, "bold"))
        if p.get("note"):
            out.append(text(x + 66, py + 58, p["note"], small, MUTED))
    return out, step * len(it["who"])


def draw_text(it, cx, y, w):
    lines = it["lines"]
    out = [text(cx, y + 30 + n * 34, s, it.get("font", 24), colour(it.get("colour", "muted"), INKS),
                it.get("weight", "normal"), anchor="middle") for n, s in enumerate(lines)]
    return out, 34 * len(lines) + 10


def draw_gap(it, cx, y, w):
    return [], it.get("height", 30)


DRAW = {"brick": draw_brick, "plate": draw_plate, "bricks": draw_bricks, "stack": draw_stack,
        "sheet": draw_sheet, "box": draw_box, "people": draw_people, "text": draw_text, "gap": draw_gap}


# --- a picture: title, panels left to right, optional footer ---------------------------------

def picture(spec, outdir):
    o = list(HEAD)
    title(o, spec["title"], spec.get("subtitle", ""))
    panels = spec["panels"]
    n = len(panels)
    flow = spec.get("flow", True)
    widths = spec.get("widths") or [1] * n
    room = RIGHT - LEFT - GAP * (n - 1)
    footer = spec.get("footer")
    height = spec.get("height", 760 if footer else 868)
    x = LEFT
    for i, p in enumerate(panels):
        w = int(room * widths[i] / sum(widths))
        o.append(panel(x, TOP, w, height, colour(p.get("fill", "pale"), FILLS)))
        if p.get("planned"):
            o.append(box(x, TOP, w, height, "none", "#8f96a1", rx=28, width=3, dash="14 10"))
        o.append(badge(x + 56, TOP + 56, p.get("number", i + 1), colour(p.get("badge", "purple"), INKS)))
        o.append(text(x + 104, TOP + 68, p["head"], p.get("head_size", 32 if w > 380 else 27), weight="bold"))
        if p.get("tick"):
            o.append(tick(x + w - 50, TOP + 56))
        cx = x + w // 2
        # the panel's things, stacked and centred between the heading and the caption
        drawn = [DRAW[it["kind"]](it, cx, 0, w) for it in p.get("show", [])]
        used = sum(h for _, h in drawn) + 24 * max(len(drawn) - 1, 0)
        cap = p.get("caption")
        cap_top = TOP + height - (60 + 32 * len(cap.get("lines", []))) - 40 if cap else TOP + height - 30
        y = TOP + 110 + max(0, (cap_top - TOP - 140 - used) // 2)
        for it in p.get("show", []):
            out, h = DRAW[it["kind"]](it, cx, y, w)
            o += out
            y += h + 24
        if cap:
            caption(o, cx, cap_top + 30, cap["head"], *cap.get("lines", []))
        if flow and i < n - 1:
            mid = TOP + height // 2
            o.append(arrow(x + w + 2, mid, x + w + GAP - 2, mid))
        x += w + GAP
    if footer:
        o.append(text(1000, TOP + height + 70, footer, 26, INK, "bold", anchor="middle"))
    svg = os.path.join(outdir, spec["name"] + ".svg")
    write(svg, o)
    return svg


def escaped(v):
    """The helpers write text into SVG as is: escape &, < and > from the YAML."""
    if isinstance(v, str):
        return html.escape(v, quote=False)
    if isinstance(v, list):
        return [escaped(x) for x in v]
    if isinstance(v, dict):
        return {k: escaped(x) for k, x in v.items()}
    return v


def main(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    spec, outdir = escaped(yaml.safe_load(open(argv[1]))), argv[2]
    os.makedirs(outdir, exist_ok=True)
    for pic in spec["pictures"]:
        svg = picture(pic, outdir)
        if "--png" in argv:
            subprocess.run(["rsvg-convert", "-w", "2000", "-o", svg[:-4] + ".png", svg], check=True)
        print(svg)


if __name__ == "__main__":
    main(sys.argv)
