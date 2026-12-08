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

"""Draw the pictures for the vDevice page of the Brick Model:
p38-vdevice-vendor-wall, p39-vdevice-x86-arm, p40-vdevice-column and
p41-vdevice-three-uses. Writes SVGs into the directory given; render each at
2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import Iso, C30, text, badge  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel, tick, arrow  # noqa: E402
from p30_p33_test_strategy import title, write, caption  # noqa: E402

GREEN, BLUE, RED, PURPLE, GOLD = "#1f7a45", "#1857a8", "#ac1c31", "#5b3aa0", "#8a6a00"
LILAC, PALE, CREAM = "#f3effa", "#f6f7f9", "#fbf5e9"
X3 = (60, 700, 1340)                # three panels, 600 wide


def tower(cx, cy, u, walls, column=None):
    """Walls of two courses on a baseplate. walls is (colour, label) from the
    bottom up; column recolours the middle third of every wall and labels it."""
    g = Iso(cx - 2 * C30 * u, cy + 0.6 * u, u)
    z = g.plate(-1, -1, 0, 8, 4)
    size = int(u * 0.9)
    for col, label in walls:
        for course in (0, 1):
            zz = z + course
            if column:
                g.brick(0, 0, zz, 2, 2, 1.0, col)
                g.brick(2, 0, zz, 2, 2, 1.0, "yellow")
                g.brick(4, 0, zz, 2, 2, 1.0, col)
            elif course:
                g.brick(0, 0, zz, 2, 2, 1.0, col)
                g.brick(2, 0, zz, 4, 2, 1.0, col)
            else:
                g.brick(0, 0, zz, 3, 2, 1.0, col)
                g.brick(3, 0, zz, 3, 2, 1.0, col)
        if label:
            g.face_text(0.25, 2, z + 0.4, label, size)
        if column:
            g.face_text(2.2, 2, z + 0.5, column, int(size * 0.62))
        z += 2.0
    return g.out, g.p(3, 1, z)


def down(x, y1, y2):
    """A green arrow pointing down: a test run from the top."""
    return ('<path d="M%d,%d V%d" stroke="%s" stroke-width="8"/>' % (x, y1, y2 - 30, GREEN)
            + '<path d="M%d,%d h44 l-22,34 z" fill="%s"/>' % (x - 22, y2 - 34, GREEN))


def head(o, x, n, small, big, fill=PURPLE):
    o.append(badge(x + 56, 248, n, fill))
    if small:
        o.append(text(x + 104, 238, small, 24, MUTED, "bold"))
        o.append(text(x + 104, 276, big, 32, weight="bold"))
    else:
        o.append(text(x + 104, 260, big, 32, weight="bold"))


def vendor_wall(path):
    o = list(HEAD)
    title(o, "vDevice is one more vendor wall",
          "Only the vendor wall differs between products. vDevice takes its place, on virtual hardware.")
    cols = (("Product A", "real hardware, chip vendor 1", "green", "v3", "Vendor wall v3",
             "from chip vendor 1", GREEN, PALE),
            ("Product B", "real hardware, chip vendor 2", "green", "v4", "Vendor wall v4",
             "from chip vendor 2", GREEN, PALE),
            ("vDevice", "virtual hardware, a virtual machine", "purple", "vD", "Vendor wall: vDevice",
             "a hardware profile picks the platform", PURPLE, LILAC))
    for x, (name, sub, col, label, wall, source, ink, fill) in zip(X3, cols):
        cx = x + 300
        o.append(panel(x, 192, 600, 760, fill))
        o.append(text(cx, 256, name, 36, weight="bold", anchor="middle"))
        o.append(text(cx, 296, sub, 23, MUTED, anchor="middle"))
        out, _ = tower(cx - 40, 565, 30, ((col, label), ("blue", "v7"), ("red", "v5")))
        o += out
        caption(o, cx, 790, wall, source, col=ink)
        caption(o, cx, 880, "Middleware v7, app v5", "identical on all three", col=BLUE)
    o.append(text(1000, 1030, "The walls above cannot tell vDevice from real hardware: "
                              "the HAL is the same join on every product.", 26, INK, "bold", anchor="middle"))
    write(path, o)


def x86_arm(path):
    o = list(HEAD)
    title(o, "On ARM, only the vendor wall changes",
          "On x86 today every wall is rebuilt. On ARM the walls above come straight off the shelf.")
    sides = ((60, 1, "Today: x86 virtual hardware", CREAM, GOLD,
              (("rebuilt for x86",), ("rebuilt for x86",), ("the virtual vendor wall",)),
              "Same source, separate builds:", "the build-once rule cannot hold yet", False),
             (1040, 2, "Target: ARM virtual hardware", "#f1f5fc", BLUE,
              (("the shelved wall", "real devices use"), ("the shelved wall", "real devices use"),
               ("the only wall that changes",)),
              "Packed, not rebuilt:", "the build-once rule holds", True))
    names = (("Application wall v5", RED), ("Middleware wall v7", BLUE), ("vDevice vendor wall", PURPLE))
    for x, n, big, fill, hue, notes, foot, foot2, ok in sides:
        o.append(panel(x, 192, 900, 760, fill))
        head(o, x, n, None, big, hue)
        out, _ = tower(x + 215, 560, 30, (("purple", "vD"), ("blue", "v7"), ("red", "v5")))
        o += out
        for m, ((name, ink), lines) in enumerate(zip(names, notes)):
            y = 360 + m * 130
            o.append(text(x + 450, y, name, 27, ink, "bold"))
            for k, s in enumerate(lines):
                o.append(text(x + 450, y + 36 + k * 30, s, 23, MUTED))
        if ok:
            o.append(tick(x + 78, 862))
        o.append(text(x + 110 if ok else x + 60, 858, foot, 27, weight="bold"))
        o.append(text(x + 110 if ok else x + 60, 894, foot2, 24, MUTED))
    o.append(arrow(968, 572, 1030, 572))
    o.append(text(1000, 1030, "vDevice is the same vendor wall in both. Moving to ARM hosts "
                              "lets the walls above come off the shelf.", 26, INK, "bold", anchor="middle"))
    write(path, o)


def column(path):
    o = list(HEAD)
    title(o, "Test a column on vDevice, or in the older stack",
          "A column is one feature's bricks through every wall, swapped as one unit and tested from the top.")
    sides = ((60, 1, "On vDevice: new bricks only", LILAC, PURPLE,
              (("purple", "vD"), ("blue", "v7"), ("red", "v5")),
              "No legacy bricks around the column", "nothing old to work around"),
             (1040, 2, "In the older stack", PALE, "#4b5360",
              (("grey", ""), ("grey", ""), ("grey", "")),
              "The same column still fits", "and is still tested from the top"))
    for x, n, big, fill, hue, walls, foot, foot2 in sides:
        o.append(panel(x, 192, 900, 760, fill))
        head(o, x, n, None, big, hue)
        out, top = tower(x + 430, 640, 30, walls, column="cec")
        o += out
        tx, ty = int(top[0]), int(top[1])
        o.append(down(tx, 330, ty))
        o.append(text(tx - 30, 350, "tested from the top,", 24, GREEN, "bold", anchor="end"))
        o.append(text(tx - 30, 382, "down through every brick", 24, GREEN, "bold", anchor="end"))
        o.append(text(x + 60, 868, foot, 27, weight="bold"))
        o.append(text(x + 60, 904, foot2, 24, MUTED))
    o.append(text(1040 + 700, 700, "legacy walls", 24, MUTED, style="italic"))
    o.append('<rect x="80" y="1006" width="30" height="30" rx="5" fill="#e0aa0e"/>')
    o.append(text(124, 1030, "the column, for example HDMI-CEC (cec)", 24, MUTED))
    o.append('<rect x="700" y="1006" width="30" height="30" rx="5" fill="#8a63d2"/>')
    o.append(text(744, 1030, "vDevice vendor wall", 24, MUTED))
    write(path, o)


def three_uses(path):
    o = list(HEAD)
    title(o, "One vendor wall, three uses",
          "Each use maps to a check the Brick Model already has. They are separate uses.")
    uses = (("Now", "Prove the VTS", "Vendor wall gate",
             ("no middleware needed; proves the", "suite before any real chip uses it")),
            ("During transformation", "Clean columns", "The column's top-down test",
             ("on new bricks only, with no legacy", "bricks; optional")),
            ("After transformation", "Test new walls", "Middleware and app wall gates",
             ("each new wall tested on vDevice", "as the wall below; no hardware")))
    for n, (x, (when, big, check, lines)) in enumerate(zip(X3, uses)):
        cx = x + 300
        o.append(panel(x, 192, 600, 760, PALE))
        head(o, x, n + 1, when, big)
        if n == 0:
            out, top = tower(cx - 40, 640, 30, (("purple", "vD"),))
            o += out
            tx, ty = int(top[0]), int(top[1])
            o.append(down(tx, 390, ty))
            o.append('<rect x="%d" y="336" width="120" height="52" rx="26" fill="%s"/>' % (tx - 60, GREEN))
            o.append(text(tx, 372, "VTS", 28, "#ffffff", "bold", anchor="middle"))
        elif n == 1:
            out, top = tower(cx - 40, 640, 30, (("purple", "vD"), ("blue", "v7"), ("red", "v5")), column="cec")
            o += out
            o.append(down(int(top[0]), 330, int(top[1])))
        else:
            out, _ = tower(cx - 80, 640, 30, (("purple", "vD"), ("blue", "v8"), ("red", "v6")))
            o += out
            o.append(text(x + 345, 590, "new app", 24, RED, "bold"))
            o.append(text(x + 345, 652, "new MW", 24, BLUE, "bold"))
        o.append(text(x + 50, 836, check, 28, weight="bold"))
        for k, s in enumerate(lines):
            o.append(text(x + 50, 874 + k * 32, s, 23, MUTED))
    o.append(text(1000, 1030, "The three uses are separate. Each has its own purpose and its own time.",
                  26, INK, "bold", anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    out = sys.argv[1]
    vendor_wall(os.path.join(out, "p38-vdevice-vendor-wall.svg"))
    x86_arm(os.path.join(out, "p39-vdevice-x86-arm.svg"))
    column(os.path.join(out, "p40-vdevice-column.svg"))
    three_uses(os.path.join(out, "p41-vdevice-three-uses.svg"))
