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

"""Draw the pictures for the test strategy deep dive of the Brick Model:
p30-test-suite-life, p31-test-feeds, p32-test-clip-on and p33-test-failure.
Writes SVGs into the directory given; render each at 2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import Iso, C30, text, badge  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel, tick, arrow  # noqa: E402
from p17_p19_oss_deep_dive import RED, MARKERS, line, cross  # noqa: E402

PURPLE, PALE = "#5b40a6", "#f3f0fb"
GREEN = "#1f7a45"
X4 = (60, 540, 1020, 1500)          # four panels, 440 wide
PURPLE_MARKER = ('<marker id="p" markerUnits="userSpaceOnUse" markerWidth="30" markerHeight="30" refX="22" '
                 'refY="15" orient="auto"><path d="M0,2 L28,15 L0,28 z" fill="%s"/></marker>' % PURPLE)


def write(path, o):
    o.append("</svg>")
    with open(path, "w") as fh:
        fh.write("\n".join(o).replace("</defs>", PURPLE_MARKER + MARKERS, 1))


def title(o, head, sub):
    o.append(text(80, 95, head, 52, weight="bold"))
    o.append(text(80, 145, sub, 26, MUTED))


def step(o, i, head, fill="#f6f7f9", top=192, height=760):
    x = X4[i]
    o.append(panel(x, top, 440, height, fill))
    o.append(badge(x + 56, top + 56, i + 1, PURPLE))
    o.append(text(x + 104, top + 68, head, 32, weight="bold"))
    if i < 3:
        o.append(arrow(x + 442, top + height // 2, x + 476, top + height // 2))
    return x + 220


def caption(o, cx, y, head, *lines, col=INK):
    o.append(text(cx, y, head, 28, col, "bold", anchor="middle"))
    for n, s in enumerate(lines):
        o.append(text(cx, y + 40 + n * 32, s, 23, MUTED, anchor="middle"))


def one_brick(cx, cy, u, label, size, col="blue", plate=None):
    """A brick centred near (cx, cy); plate is the height a test plate floats above it."""
    g = Iso(cx - 1.73 * u, cy - 1.5 * u, u)
    g.brick(0, 0, 0, 6, 2, 1.0, col)
    g.face_text(0.3, 2, 0.28, label, size)
    if plate is not None:
        test_plate(g, 0, 0, 1.0, plate)
    return g.out


def test_plate(g, x, y, z, lift, w=6, d=2):
    """The purple test plate over (x, y, z); a lifted plate hangs on dashed lines."""
    if lift:
        for px, py in ((x, y + d), (x + w, y + d), (x + w, y)):
            a, b = g.p(px, py, z), g.p(px, py, z + lift)
            g.out.append('<path d="M%.1f,%.1f L%.1f,%.1f" stroke="%s" stroke-width="2.5" '
                         'stroke-dasharray="6 6"/>' % (a + b + (PURPLE,)))
    g.brick(x, y, z + lift, w, d, 0.35, "purple")


def lone_plate(cx, cy, u, opacity=1.0):
    g = Iso(cx - 1.73 * u, cy - 0.8 * u, u)
    g.brick(0, 0, 0, 6, 2, 0.35, "purple")
    return ['<g opacity="%.2f">' % opacity] + g.out + ['</g>']


def stack(cx, cy, u, lift=None, new=False):
    """A vendor wall and a middleware wall on a baseplate; lift floats a test plate above."""
    g = Iso(cx - 2 * C30 * u, cy + 0.6 * u, u)
    z = g.plate(-1, -1, 0, 8, 4)
    z = g.wall(0, 0, z, "green", "vendor", int(u * 0.62))
    top = g.wall(0, 0, z, "blue", "middleware", int(u * 0.62))
    if new:                                     # the brick the pick list changed
        g.brick(0, 0, z + 1.0, 2, 2, 1.0, "yellow")
    if lift is not None:
        test_plate(g, 0, 0, top, lift)
    return g.out


def sheet(x, y, w, h, head, rows, col=PURPLE):
    out = ['<rect x="%d" y="%d" width="%d" height="%d" rx="12" fill="#ffffff" stroke="%s" '
           'stroke-width="2.5"/>' % (x, y, w, h, col),
           text(x + 22, y + 42, head, 24, col, "bold"),
           '<path d="M%d,%d h%d" stroke="%s" stroke-width="2"/>' % (x + 22, y + 58, w - 44, col)]
    for n, (left, right) in enumerate(rows):
        out.append(text(x + 22, y + 96 + n * 38, left, 22))
        out.append(text(x + w - 22, y + 96 + n * 38, right, 22, MUTED, "bold", anchor="end"))
    return out


def suite_life(path):
    o = list(HEAD)
    title(o, "A test suite is a brick",
          "It is built once from the brick's tag, passes the brick gate with the brick, "
          "and is stored beside it.")

    cx = step(o, 0, "Make")
    o += one_brick(cx, 420, 30, "hdmi-cec 1.4", 23)
    o += lone_plate(cx, 610, 30)
    caption(o, cx, 740, "One tag, built once", "a brick package", "and a test package")

    cx = step(o, 1, "Brick gate")
    o += one_brick(cx, 500, 30, "hdmi-cec 1.4", 23, plate=0)
    o.append(tick(cx + 150, 400))
    caption(o, cx, 740, "Every test passes", "the suite runs on the brick", "it was built with")

    cx = step(o, 2, "Store")
    for y, name, fill, edge in ((300, "Release feed", "#f1f5fc", "#1857a8"),
                                (530, "Test feed", PALE, PURPLE)):
        o.append('<rect x="%d" y="%d" width="380" height="200" rx="16" fill="%s" stroke="%s" '
                 'stroke-width="2.5"/>' % (cx - 190, y, fill, edge))
        o.append(text(cx - 168, y + 40, name, 24, edge, "bold"))
    o += one_brick(cx + 20, 420, 20, "hdmi-cec 1.4", 15)
    o += lone_plate(cx + 20, 650, 20)
    caption(o, cx, 800, "Both at one version", "in the opkg package repository")

    cx = step(o, 3, "Pick")
    o += sheet(cx - 180, 310, 360, 330, "Pick list",
               (("hdmi-cec", "1.4.0"), ("its brick tests", "1.4.0"), ("avsync", "2.1.0"),
                ("its brick tests", "2.1.0"), ("VTS", "3.2.0"), ("ut-core", "5.1.0")))
    caption(o, cx, 740, "The pick list names both", "the bricks in the wall, and", "the suites it is tested with")

    o.append(text(1000, 1030, "Never rebuilt: the test package that passed the brick "
                              "is the one that runs at every later gate.", 26, INK, "bold", anchor="middle"))
    write(path, o)


def feeds(path):
    o = list(HEAD)
    title(o, "One store, two feeds",
          "Brick packages and test packages are kept apart. Only a test rig reads the test feed.")

    o.append(panel(60, 192, 900, 820, "#f6f7f9"))
    o.append(text(100, 254, "The store: opkg package repository", 32, weight="bold"))
    for y, name, fill, edge, sub in ((300, "Release feed", "#f1f5fc", "#1857a8", "brick packages"),
                                     (660, "Test feed", PALE, PURPLE, "test packages and debug symbols")):
        o.append('<rect x="100" y="%d" width="820" height="310" rx="20" fill="%s" stroke="%s" '
                 'stroke-width="2.5"/>' % (y, fill, edge))
        o.append(text(134, y + 52, name, 30, edge, "bold"))
        o.append(text(134, y + 90, sub, 23, MUTED))
    for i, (label, col) in enumerate((("hdmi-cec 1.4", "blue"), ("avsync 2.1", "blue"), ("audio 3.0", "green"))):
        o += one_brick(250 + i * 260, 520, 22, label, 16, col)
        o += lone_plate(250 + i * 260, 840, 22)
        o.append(text(250 + i * 260, 940, label + " tests", 20, PURPLE, "bold", anchor="middle"))

    for y, name, l1, l2, fill in ((192, "Wall builds and image assembly", "read the release feed only;",
                                   "they build and pack what ships", "#f1f5fc"),
                                  (622, "Test rigs", "take the wall under test, and from the test",
                                   "feed the suites its pick list names", PALE)):
        o.append(panel(1180, y, 760, 390, fill))
        o.append(text(1220, y + 62, name, 32, weight="bold"))
        o.append(text(1220, y + 108, l1, 24, MUTED))
        o.append(text(1220, y + 140, l2, 24, MUTED))
    o += stack(1560, 430, 20)
    o += stack(1560, 880, 20, lift=0.9)

    o.append(line("M924,420 L1172,420", "#1857a8", "b", 6))
    o.append(arrow(1340, 586, 1340, 614))
    o.append(text(1362, 608, "the wall under test", 20, MUTED, "bold"))
    o.append(line("M924,850 L1172,850", PURPLE, "p", 6))
    o.append(line("M924,740 Q1090,720 1172,540", RED, "r", 5, "14 10"))
    o.append(cross(1078, 690))
    o.append(text(1000, 1072, "A test package cannot enter a product image: "
                              "nothing that builds or packs an image reads the test feed.", 26, INK, "bold",
                  anchor="middle"))
    write(path, o)


def clip_on(path):
    o = list(HEAD)
    title(o, "A suite clips on, proves one thing, and comes off",
          "At a wall or product gate: the image under test is the image that ships. The purple plate is the test suite.")

    cx = step(o, 0, "Flash")
    o += stack(cx, 480, 26)
    caption(o, cx, 760, "The wall, as it will ship", "built from the release feed;", "nothing rebuilt to test it")

    cx = step(o, 1, "Install", PALE)
    o += stack(cx, 520, 26, lift=1.6)
    caption(o, cx, 760, "The named suites go on", "those in the pick list, from the", "test feed, by exact file name")

    cx = step(o, 2, "Run", PALE)
    o += stack(cx, 500, 26, lift=0)
    o.append(tick(cx + 160, 330))
    caption(o, cx, 760, "Results on a result sheet", "every test, with the suite version", "and the wall version")

    cx = step(o, 3, "Remove")
    o += stack(cx, 480, 26)
    caption(o, cx, 760, "The suites come off", "what ships is what was tested", col=GREEN)

    o.append(text(1000, 1030, "A test package only adds files. The rig checks the bricks "
                              "installed first, and never replaces one.", 26, INK, "bold", anchor="middle"))
    write(path, o)


def failure(path):
    o = list(HEAD)
    title(o, "A failure becomes a brick test",
          "A failure found in a wall or a product is reproduced in the brick's own tests before it is fixed.")

    cx = step(o, 0, "Found", "#fdf1f2")
    o += stack(cx, 500, 26, lift=0)
    o.append(cross(cx + 160, 330))
    caption(o, cx, 760, "The wall's suite fails", "at the wall gate", "or the product gate", col=RED)

    cx = step(o, 1, "Reproduce", "#fdf1f2")
    o += one_brick(cx, 480, 30, "hdmi-cec 1.4.0", 21, plate=0)
    o.append(cross(cx + 150, 380))
    caption(o, cx, 760, "A new brick test fails", "in the same way,", "on the brick alone", col=RED)

    cx = step(o, 2, "Fix")
    o += one_brick(cx, 480, 30, "hdmi-cec 1.4.1", 21, "yellow", plate=0)
    o.append(tick(cx + 150, 380))
    caption(o, cx, 760, "A new version passes", "the new test and every other;", "brick and tests go to the store",
            col=GREEN)

    cx = step(o, 3, "Confirm")
    o += stack(cx, 500, 26, lift=0, new=True)
    o.append(tick(cx + 160, 330))
    caption(o, cx, 760, "The wall passes", "built from a pick list that", "names the new version", col=GREEN)

    o.append(text(1000, 1030, "The new test stays in the brick's test package: every later version "
                              "is checked for the fault at the brick gate.", 26, INK, "bold", anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    out = sys.argv[1]
    suite_life(os.path.join(out, "p30-test-suite-life.svg"))
    feeds(os.path.join(out, "p31-test-feeds.svg"))
    clip_on(os.path.join(out, "p32-test-clip-on.svg"))
    failure(os.path.join(out, "p33-test-failure.svg"))
