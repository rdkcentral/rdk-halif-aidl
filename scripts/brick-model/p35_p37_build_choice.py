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

"""Draw the pictures for the build-choice study of the Brick Model:
p35-build-two-cases, p36-generic-bespoke and p37-tuned-one-binary. Writes SVGs
into the directory given; render each at 2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import Iso, C30, text  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel, tick, arrow  # noqa: E402
from p30_p33_test_strategy import title, write, one_brick  # noqa: E402
from p34_discovery import course  # noqa: E402

GOLD, BLUE, GREEN, RED = "#8a6a00", "#1857a8", "#1f7a45", "#ac1c31"
CHIPS = ("A55", "A65", "A78")


def stack(cx, cy, u, vendor, mw="blue", mw_label="middleware", base="grey", app=False, hot=False):
    """A product: base plate, vendor wall, middleware wall and, when asked, application wall."""
    g = Iso(cx - 2 * C30 * u, cy + 0.6 * u, u)
    g.brick(-1, -1, 0, 8, 4, 0.35, base)
    z = course(g, 0.35, "green", vendor, int(u * 0.62), "yellow" if hot else None)
    z = course(g, z, mw, mw_label, int(u * 0.62))
    if app:
        course(g, z, "red", "application", int(u * 0.62))
    return g.out


def two_cases(path):
    o = list(HEAD)
    title(o, "One binary, or one per SoC",
          "The same middleware, built once for every chip or built again for each. Both cases cost the business something.")
    sides = ((60, "One binary for every platform", "#f1f5fc", ("blue",) * 3,
              "Test once, use many", "one build, one component test run and one", "package to deploy, however many products"),
             (1040, "A build for each SoC", "#fdf7e6", ("teal", "blue", "orange"),
              "Every cost, again for each SoC", "builds, tests, infrastructure and deployment", "multiply; a failure may come from the build"))
    for x, head, fill, cols, cost, l1, l2 in sides:
        o.append(panel(x, 192, 900, 760, fill))
        o.append(text(x + 40, 254, head, 32, weight="bold"))
        once = len(set(cols)) == 1
        if once:
            o += one_brick(x + 450, 350, 22, "middleware v7", 16)
            o.append(tick(x + 580, 300))
        for i, chip in enumerate(CHIPS):
            cx = x + 170 + i * 280
            if once:
                o.append(arrow(x + 450 + (i - 1) * 60, 410, cx + (1 - i) * 40, 470))
            else:
                o += one_brick(cx, 350, 20, "for " + chip, 15, cols[i])
                o.append(tick(cx + 110, 300))
                o.append(arrow(cx, 410, cx, 468))
            o += stack(cx, 600, 19, chip, cols[i], "mw v7")
            o.append(text(cx, 745, "Cortex-" + chip, 22, MUTED, "bold", anchor="middle"))
        o.append(text(x + 450, 820, cost, 30, weight="bold", anchor="middle"))
        o.append(text(x + 450, 862, l1, 24, MUTED, anchor="middle"))
        o.append(text(x + 450, 894, l2, 24, MUTED, anchor="middle"))
    o.append(text(1000, 1030, "The cost on the right grows with every product. The cost on the left is speed on the better chips.",
                  26, INK, "bold", anchor="middle"))
    write(path, o)


def generic_bespoke(path):
    o = list(HEAD)
    title(o, "Generic and bespoke: what is built for the chip today",
          "The base and the vendor wall are built for the SoC. The study is about the two walls above them.")
    o.append(panel(60, 192, 760, 760, "#f6f7f9"))
    o += stack(440, 640, 40, "vendor", app=True, base="yellow")
    rows = ((250, RED, "Application wall", "The question", "one binary for every platform, or one per SoC?", "#fdf1f2"),
            (430, BLUE, "Middleware wall", "The question", "one binary for every platform, or one per SoC?", "#f1f5fc"),
            (610, GREEN, "Vendor wall and gold section", "Bespoke, per SoC",
             "video, audio and graphics run on the chip's own hardware", "#eef8f1"),
            (790, GOLD, "Base: kernel and glibc", "Bespoke, per SoC",
             "a tuned glibc speeds up every brick above, with no rebuild", "#fdf7e6"))
    for y, col, name, kind, why, fill in rows:
        o.append('<rect x="900" y="%d" width="1040" height="150" rx="20" fill="%s" stroke="%s" '
                 'stroke-width="2.5"/>' % (y - 58, fill, col))
        o.append(text(936, y, name, 30, col, "bold"))
        o.append(text(1904, y, kind, 28, INK, "bold", anchor="end"))
        o.append(text(936, y + 46, why, 24, MUTED))
    o.append(text(1000, 1030, "Whatever the answer for the upper walls, they stand on a base "
                              "that is already tuned for the chip.", 26, INK, "bold", anchor="middle"))
    write(path, o)


def tuned(path):
    o = list(HEAD)
    title(o, "Three ways one binary still runs tuned",
          "Each gives performance for the chip without rebuilding the middleware, "
          "and reduces what a rebuild could add.")
    heads = (("Tuned base", "The glibc under every brick", "is built for the SoC"),
             ("Run-time selection", "A library carries several versions of", "a hot routine and picks one at start"),
             ("Work in the vendor wall", "Decode, render and mix run on", "the chip's own hardware"))
    for i, (head, l1, l2) in enumerate(heads):
        x = 60 + i * 640
        o.append(panel(x, 192, 600, 760, "#f6f7f9"))
        o.append(text(x + 40, 254, "%d. %s" % (i + 1, head), 32, weight="bold"))
        cx = x + 300
        if i == 0:
            o += stack(cx, 560, 30, "vendor", base="yellow")
        elif i == 1:
            o += one_brick(cx, 420, 30, "one library", 24)
            for n, chip in enumerate(CHIPS):
                bx = x + 60 + n * 165
                on = n == 1
                o.append('<rect x="%d" y="590" width="150" height="70" rx="14" fill="%s" stroke="%s" '
                         'stroke-width="2.5"/>' % (bx, "#fdf7e6" if on else "#ffffff", GOLD if on else "#c9d1dc"))
                o.append(text(bx + 75, 634, "for " + chip, 24, INK if on else MUTED, "bold", anchor="middle"))
                o.append(arrow(cx + (n - 1) * 40, 500, bx + 75, 582))
                if on:
                    o.append(tick(bx + 140, 590))
            o.append(text(cx, 716, "this box is a Cortex-A65", 22, GOLD, "bold", anchor="middle"))
        else:
            o += stack(cx, 560, 30, "vendor", hot=True)
        o.append(text(cx, 820, l1, 25, MUTED, anchor="middle"))
        o.append(text(cx, 854, l2, 25, MUTED, anchor="middle"))
    o.append(text(1000, 1030, "How much a tuned middleware adds on top of these is the measurement the study needs.",
                  26, INK, "bold", anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    out = sys.argv[1]
    two_cases(os.path.join(out, "p35-build-two-cases.svg"))
    generic_bespoke(os.path.join(out, "p36-generic-bespoke.svg"))
    tuned(os.path.join(out, "p37-tuned-one-binary.svg"))
