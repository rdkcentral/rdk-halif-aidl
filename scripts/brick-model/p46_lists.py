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

"""Draw p46-bricks-all-the-way-up for the Brick Model: an image, a wall and a
group are lists, and the bricks they name are the only binaries. Writes the
SVG into the directory given; render it at 2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import text  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel, arrow  # noqa: E402
from p30_p33_test_strategy import title, write, one_brick, sheet  # noqa: E402

GOLD = "#8a6a00"
LISTS = ((80, "Image: product v3", "a list of walls",
          (("application wall", "v4"), ("middleware wall", "v7"), ("vendor wall", "v2"))),
         (720, "Wall: middleware wall v7", "a list of groups and bricks",
          (("av group", "v12"), ("hdmicec", "v1.4"), ("bluetooth", "v2.1"))),
         (1360, "Group: av group v12", "a list of bricks",
          (("videodecoder", "v5"), ("audiodecoder", "v4"), ("avclock", "v5"))))
BRICKS = ((860, "hdmicec v1.4", "blue"), (1140, "bluetooth v2.1", "blue"),
          (1450, "videodecoder v5", "red"), (1640, "audiodecoder v4", "orange"), (1830, "avclock v5", "teal"))


def lists(path):
    o = list(HEAD)
    title(o, "Bricks all the way up",
          "An image, a wall and a group are lists. The bricks they name are the only binaries.")
    for n, (x, head, kind, rows) in enumerate(LISTS):
        o += sheet(x, 200, 560, 230, head, rows, GOLD)
        o.append(text(x + 280, 472, kind, 24, MUTED, anchor="middle"))
        if n < 2:
            o.append(arrow(x + 568, 315, x + 632, 315))
    o.append(panel(60, 540, 1880, 420, "#f1f5fc"))
    o.append(text(100, 602, "The bricks: built once, tested, versioned", 32, weight="bold"))
    for n, s in enumerate(("Followed to the bottom, the image is", "these binaries at these versions,",
                           "and nothing else.")):
        o.append(text(100, 720 + n * 40, s, 26, MUTED))
    o.append(arrow(1000, 500, 1000, 650))      # the wall names two bricks directly
    o.append(arrow(1640, 500, 1640, 650))      # the group names three
    for cx, label, col in BRICKS:
        o += one_brick(cx, 790, 21, label, 13, col)
    o.append(text(1000, 900, "named by the wall", 22, MUTED, anchor="middle"))
    o.append(text(1640, 900, "named by the group", 22, MUTED, anchor="middle"))
    o.append(text(1000, 1030, "Nothing above the bricks is a binary. Changing a product changes "
                              "which brick versions its lists name.", 26, INK, "bold", anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    lists(os.path.join(out, "p46-bricks-all-the-way-up.svg"))
