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

"""Draw more pictures for the Brick Model test strategy: p55-who-writes-tests,
p56-gate-or-developer, p57-what-runs-again, p58-three-gates and
p59-wall-lists. Writes SVGs into the directory given; render each at
2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import text  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel, tick, arrow  # noqa: E402
from p17_p19_oss_deep_dive import cross  # noqa: E402
from p30_p33_test_strategy import title, write, caption, one_brick, lone_plate, sheet  # noqa: E402
from p38_p41_vdevice import X3, LILAC, PALE, CREAM, PURPLE, GOLD, BLUE  # noqa: E402
from p47_p54_developer_guide import tower, hot, head, foot, layer_bricks, SHORT  # noqa: E402


def who_writes(path):
    o = list(HEAD)
    title(o, "Engineering writes the tests, from the specification",
          "Code testing code: written by the engineers who write the component, and measured on every run.")
    cx = head(o, 60, 1, "The specification")
    o += sheet(cx - 250, 330, 500, 300, "Architecture specification",
               (("the interface", "what it must do"), ("its version", "upgraded first"),
                ("its test requirements", "how it is tested"), ("written by", "engineering")), GOLD)
    caption(o, cx, 800, "Says what must be true", "a test checks that, not what", "the code happens to do")
    o.append(arrow(662, 572, 696, 572))

    cx = head(o, 700, 2, "Brick and tests, together", fill=LILAC)
    o += one_brick(cx, 580, 26, "my brick", 19, "yellow")
    o += lone_plate(cx, 470, 26)
    caption(o, cx, 800, "One team, one source, one tag", "new functionality and new code", "paths bring their tests with them")
    o.append(arrow(1302, 572, 1336, 572))

    cx = head(o, 1340, 3, "Coverage on every run")
    o += sheet(cx - 250, 330, 500, 300, "Test report",
               (("tests", "every result"), ("lines reached", "gcov"), ("functions reached", "gcov"),
                ("branches reached", "gcov")), PURPLE)
    caption(o, cx, 800, "It shows code no test ran", "new code with no test", "cannot merge")
    foot(o, "The same on every layer: VTS, MTS, TTS and FTS are engineering suites, run locally from packages.")
    write(path, o)


def gate_or_developer(path):
    o = list(HEAD)
    title(o, "A suite clips on in two places, and they differ",
          "At a gate the thing under test is an assembled image. On a developer's target it is a changed brick.")
    sides = ((60, "At the wall gate and the product gate", PALE, None,
              ("An assembled image", "as it will ship; nothing rebuilt", "bricks are never replaced",
               "suite from the test feed", "result: a result sheet", "run by the Layer Release Manager")),
             (1040, "On a developer's target", LILAC, hot((1, 1, 1)),
              ("A changed brick", "on released walls, already running", "no image is generated",
               "brick and suite from your own feed", "result: a test record (planned)",
               "run by the developer, many times")))
    for x, name, fill, colour, lines in sides:
        o.append(panel(x, 192, 900, 760, fill))
        o.append(text(x + 40, 254, name, 32, weight="bold"))
        o += layer_bricks(x + 220, 600, 26, SHORT, (1, 1, 1)) if colour else layer_bricks(x + 220, 600, 26, SHORT, (9, 9, 9))
        o.append(text(x + 450, 400, lines[0], 28, INK, "bold"))
        for n, s in enumerate(lines[1:]):
            o.append(text(x + 450, 456 + n * 50, s, 22, MUTED))
    foot(o, "The gate's rules protect one claim: what ships is what was tested. A developer's target is never shipped.")
    write(path, o)


def what_runs_again(path):
    o = list(HEAD)
    title(o, "What runs again, and what does not",
          "A result belongs to a binary, on what that binary stands on. Copying a brick does not change it.")
    o.append(panel(60, 192, 560, 760, PALE))
    o.append(text(100, 254, "Once, on the brick", 32, weight="bold"))
    o += one_brick(340, 560, 26, "hdmicec v1.4", 17, "blue")
    o += lone_plate(340, 450, 26)
    o.append(tick(540, 360))
    caption(o, 340, 790, "L1 to L3, and group L4", "proved once, at the brick or", "group gate; the result holds", "wherever the same binaries go")
    for n in range(3):
        o.append(arrow(626, 572, 690, 572))
    o.append(panel(700, 192, 1240, 760, LILAC))
    o.append(text(740, 254, "Again, on each platform", 32, weight="bold"))
    for n, (chip, vendor) in enumerate((("A55", "teal"), ("A65", "green"), ("A78", "orange"))):
        cx = 900 + n * 400
        o += layer_bricks(cx, 600, 21, ((vendor, chip), ("blue", "v7"), ("red", "v5")), (1, 1, 1) if False else (9, 9, 9))
        o.append(text(cx + 20, 740, "Cortex-" + chip, 22, MUTED, "bold", anchor="middle"))
    caption(o, 1320, 800, "Layer L4 and L5", "the same brick binary, on a different vendor wall:", "what it depends on has changed")
    foot(o, "Built for another architecture, it is a different binary: everything runs again.")
    write(path, o)


def three_gates(path):
    o = list(HEAD)
    title(o, "Three gates, each proving one thing",
          "Nothing is versioned, released or used until it passes the gate below it.")
    cx = head(o, 60, 1, "Brick gate")
    o += one_brick(cx, 580, 26, "hdmicec v1.4", 17, "blue")
    o += lone_plate(cx, 470, 26)
    o.append(tick(cx + 220, 340))
    caption(o, cx, 790, "The brick's team", "the brick's own tests, and group", "tests for a group; then stamp", "the version and store both")
    o.append(arrow(662, 572, 696, 572))

    cx = head(o, 700, 2, "Wall gate", fill=LILAC)
    o += layer_bricks(cx - 20, 610, 24, (("green", "v3"), ("blue", "v7")), (9, 9, 9))
    o.append(tick(cx + 220, 340))
    caption(o, cx, 790, "The Layer Release Manager", "the wall alone, then on a released", "wall below: the integration test,", "and L5 once the stack is complete")
    o.append(arrow(1302, 572, 1336, 572))

    cx = head(o, 1340, 3, "Product gate", fill=CREAM)
    o += layer_bricks(cx - 150, 590, 18, (("green", "v3"), ("blue", "v6"), ("red", "v5")), (9, 9, 9))
    o += layer_bricks(cx + 130, 590, 18, (("green", "v3"), ("blue", "v7"), ("red", "v5")), (9, 9, 9))
    o.append(text(cx - 140, 735, "in the field", 21, MUTED, "bold", anchor="middle"))
    o.append(text(cx + 140, 735, "the new image", 21, MUTED, "bold", anchor="middle"))
    o.append(tick(cx + 220, 340))
    caption(o, cx, 800, "The Release Manager", "the same suites on both images;", "every difference is judged", "and signed off")
    foot(o, "A gate confirms what was already seen to pass. It is not where a fault should first be found.")
    write(path, o)


def wall_lists(path):
    o = list(HEAD)
    title(o, "A wall's pick list is two lists",
          "Each is a package with no files: it names what it depends on, at exact versions.")
    o.append(panel(60, 192, 900, 760, "#f1f5fc"))
    o.append(text(100, 254, "Release feed", 32, BLUE, "bold"))
    o += sheet(140, 300, 740, 210, "middleware-wall 7.0.0: the wall's list",
               (("av-group", "= 12.0.0"), ("hdmicec", "= 1.4.0"), ("bluetooth", "= 2.1.0")), BLUE)
    for n, (label, col) in enumerate((("videodecoder", "red"), ("hdmicec", "blue"), ("bluetooth", "blue"))):
        o += one_brick(260 + n * 250, 690, 18, label, 13, col)
    caption(o, 510, 810, "Read by wall builds and image assembly", "bricks only: a product reads", "this feed and no other")

    o.append(panel(1040, 192, 900, 760, LILAC))
    o.append(text(1080, 254, "Test feed", 32, PURPLE, "bold"))
    o += sheet(1120, 300, 740, 210, "middleware-wall-tests 7.0.0: the test list",
               (("middleware-wall", "= 7.0.0"), ("MTS", "= 3.2.0"), ("ut-core", "= 5.1.0")), PURPLE)
    for n in range(3):
        o += lone_plate(1240 + n * 250, 690, 18)
    caption(o, 1490, 810, "Read by test rigs only", "it names the wall's list and every", "suite the wall is tested with")
    o.append(arrow(1114, 400, 890, 400))
    foot(o, "Every dependency is pinned exactly, so the pick list decides the version, never the newest package.")
    write(path, o)


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, draw in (("p55-who-writes-tests", who_writes), ("p56-gate-or-developer", gate_or_developer),
                       ("p57-what-runs-again", what_runs_again), ("p58-three-gates", three_gates),
                       ("p59-wall-lists", wall_lists)):
        draw(os.path.join(out, name + ".svg"))
