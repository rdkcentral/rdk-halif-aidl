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

"""Draw p45-developer-loop for the Brick Model developer guide: the five steps
a developer repeats, jig first. Writes an SVG into the directory given; render it at
2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import text, badge  # noqa: E402
from p13_p15_oss import HEAD, INK, panel, tick, arrow  # noqa: E402
from p30_p33_test_strategy import title, write, caption, one_brick, lone_plate, stack  # noqa: E402
from p38_p41_vdevice import tower, LILAC, PALE, PURPLE  # noqa: E402
from p42_p43_vdevice_hosts import box  # noqa: E402

WALLS = (("green", "v3"), ("blue", "v7"), ("red", "v5"))
STEPS = (("Build", "Your changed brick", ("one brick, from source,", "on your build host")),
         ("Test in a jig", "On the build host", ("the brick's own tests;", "no target needed")),
         ("Install", "On a working stack", ("pull or push your brick,", "then restart what changed")),
         ("Test again", "With the stack", ("the layer test: do the", "bricks work together?")),
         ("Release", "Tag, gate, store", ("the brick and its tests", "get a version")))


def loop(path):
    o = list(HEAD)
    title(o, "A developer's day with bricks",
          "Change one brick, prove it in a jig, prove it on a working stack, release it. Nothing else is rebuilt.")
    for n, (head, what, lines) in enumerate(STEPS):
        x = 60 + n * 380
        cx = x + 180
        o.append(panel(x, 192, 360, 760, LILAC if n in (2, 3) else PALE))
        o.append(badge(x + 56, 248, n + 1, PURPLE))
        o.append(text(x + 104, 260, head, 32, weight="bold"))
        if n < 4:
            o.append(arrow(x + 362, 572, x + 376, 572))
        if n == 0:
            o += one_brick(cx, 560, 24, "my brick", 19, col="yellow")
        elif n == 1:
            o.append(box(cx - 150, 400, 300, 300, "#ffffff"))
            o.append(text(cx, 440, "jig", 22, PURPLE, "bold", anchor="middle"))
            o += one_brick(cx, 600, 22, "my brick", 17, col="yellow")
            o += lone_plate(cx, 510, 22)
            o.append(tick(cx + 120, 440))
        elif n == 2:
            out, _ = tower(cx - 30, 620, 22, WALLS)
            o += out
            o += one_brick(cx, 380, 17, "my brick", 14, col="yellow")
            o.append(arrow(cx, 420, cx, 462))
        elif n == 3:
            o += stack(cx - 20, 600, 22, lift=0.9, new=True)
            o.append(tick(cx + 140, 400))
        else:
            o += one_brick(cx, 560, 24, "v1.4.1", 19, col="blue")
            o.append(tick(cx + 130, 470))
        caption(o, cx, 790, what, *lines)
    o.append(text(1000, 1030, "Your changed brick is for development. "
                              "Only a released brick is picked into a wall.", 26, INK, "bold", anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    loop(os.path.join(sys.argv[1], "p45-developer-loop.svg"))
