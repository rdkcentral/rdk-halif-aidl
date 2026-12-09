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

"""Draw p45-developer-loop for the Brick Model developer guide: the steps
a developer repeats, jig first, and the L5 run that follows at image assembly.
Writes an SVG into the directory given; render it at 2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import text, badge  # noqa: E402
from p13_p15_oss import HEAD, INK, panel, tick, arrow  # noqa: E402
from p30_p33_test_strategy import title, write, caption, one_brick, lone_plate, stack  # noqa: E402
from p38_p41_vdevice import tower, LILAC, PALE, PURPLE  # noqa: E402
from p42_p43_vdevice_hosts import box  # noqa: E402

WALLS = (("green", "v3"), ("blue", "v7"), ("red", "v5"))
STEPS = (("Local build", "Your bricks", ("edited and built by you;", "no CI, no build system")),
         ("Host jig", "L1 to L3", ("the brick's own tests;", "no target needed")),
         ("Target jig", "L1 to L3, again", ("installed on a target;", "the brick on its own")),
         ("Layer", "L4", ("with its group, then", "the whole layer")),
         ("Release", "Tag, gate, store", ("the brick and its tests", "get a version")),
         ("Assembly", "L5, not yours", ("the end-to-end suite,", "at integration test")))


def jig(o, cx, label):
    o.append(box(cx - 130, 400, 260, 300, "#ffffff"))
    o.append(text(cx - 110, 440, label, 21, PURPLE, "bold"))
    o += one_brick(cx, 610, 20, "my brick", 15, col="yellow")
    o += lone_plate(cx, 525, 20)
    o.append(tick(cx + 100, 432))


def loop(path):
    o = list(HEAD)
    title(o, "A developer's day with bricks",
          "Prove each changed brick in a jig, on the host and on a target, then in its layer. L5 comes later.")
    for n, (head, what, lines) in enumerate(STEPS):
        x = 60 + n * 316
        cx = x + 150
        o.append(panel(x, 192, 300, 760, LILAC if n in (2, 3) else PALE))
        o.append(badge(x + 50, 248, n + 1, PURPLE))
        o.append(text(x + 94, 258, head, 28, weight="bold"))
        if n < 5:
            o.append(arrow(x + 301, 572, x + 315, 572))
        if n == 0:
            o += one_brick(cx, 560, 22, "my brick", 17, col="yellow")
        elif n == 1:
            jig(o, cx, "jig, on host")
        elif n == 2:
            jig(o, cx, "jig, on target")
        elif n == 3:
            o += stack(cx - 15, 600, 20, lift=0.9, new=True)
            o.append(tick(cx + 110, 400))
        elif n == 4:
            o += one_brick(cx, 560, 22, "v1.4.1", 17, col="blue")
            o.append(tick(cx + 110, 470))
        else:
            out, _ = tower(cx - 25, 620, 20, WALLS)
            o += out
            o.append(tick(cx + 110, 400))
        caption(o, cx, 790, what, *lines)
    o.append(text(1000, 1008, "You run steps 2 to 4, L1 to L4, many times before any commit.", 26, INK, "bold",
                  anchor="middle"))
    o.append(text(1000, 1048, "L5 belongs to image assembly: the Layer Release Manager runs it at integration test, "
                              "and checks dependencies again.", 24, INK, anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    loop(os.path.join(sys.argv[1], "p45-developer-loop.svg"))
