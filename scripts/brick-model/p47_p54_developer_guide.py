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

"""Draw the step pictures for the Brick Model developer guide: p47-what-you-change,
p48-change-list, p49-jig, p50-writable-target, p51-smallest-restart,
p52-test-ladder, p53-release-path and p54-test-record. Writes SVGs into the
directory given; render each at 2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import Iso, C30, text, badge  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel, tick, arrow  # noqa: E402
from p17_p19_oss_deep_dive import cross  # noqa: E402
from p30_p33_test_strategy import title, write, caption, one_brick, lone_plate, sheet  # noqa: E402
from p38_p41_vdevice import X3, LILAC, PALE, CREAM, PURPLE, GOLD  # noqa: E402
from p42_p43_vdevice_hosts import box  # noqa: E402

WALLS = (("green", "vendor"), ("blue", "middleware"), ("red", "application"))
SHORT = (("green", "v3"), ("blue", "v7"), ("red", "v5"))


def tower(cx, cy, u, walls=WALLS, colour=None, lid=None):
    """Walls of two courses, three bricks to a course, on a baseplate.
    colour(wall, course, place) may return another colour for one brick; lid
    lays a thin plate of that colour over the top wall."""
    g = Iso(cx - 2 * C30 * u, cy + 0.6 * u, u)
    z = g.plate(-1, -1, 0, 8, 4)
    for w, (col, label) in enumerate(walls):
        for c in (0, 1):
            for p in (0, 1, 2):
                g.brick(p * 2, 0, z + c, 2, 2, 1.0, (colour and colour(w, c, p)) or col)
        if label:
            g.face_text(0.25, 2, z + 0.4, label, int(u * 0.62))
        z += 2.0
    if lid:
        g.brick(0, 0, z, 6, 2, 0.35, lid)
    return g.out


def hot(*bricks):
    return lambda w, c, p: "yellow" if (w, c, p) in bricks else None


def head(o, x, n, s, w=600, fill=PALE, top=192, height=760):
    o.append(panel(x, top, w, height, fill))
    o.append(badge(x + 56, top + 56, n, PURPLE))
    o.append(text(x + 104, top + 68, s, 32, weight="bold"))
    return x + w // 2


def foot(o, s):
    o.append(text(1000, 1030, s, 26, INK, "bold", anchor="middle"))


def what_you_change(path):
    o = list(HEAD)
    title(o, "One brick, several, or a column",
          "The yellow bricks are the ones you changed. Everything else on the target stays as released.")
    cases = (("One brick", hot((1, 1, 1)), "A fix inside one component", ("the simplest case", "")),
             ("Several in one layer", hot((1, 1, 0), (1, 1, 1)), "Components that change together",
              ("build and install each; test each", "in its jig, then together (L4)")),
             ("A column across layers", hot((0, 1, 1), (1, 1, 1), (2, 1, 1)), "One feature, top to bottom",
              ("one clone for each layer;", "test the column from the top")))
    for n, (name, colour, what, lines) in enumerate(cases):
        cx = head(o, X3[n], n + 1, name, fill=LILAC if n == 2 else PALE)
        o += tower(cx - 20, 560, 24, colour=colour)
        caption(o, cx, 800, what, *lines)
    foot(o, "They stay separate bricks: each has its own tests, its own version and its own release.")
    write(path, o)


def change_list(path):
    o = list(HEAD)
    title(o, "Your target is a released image plus a change list",
          "You do not assemble an image. You install the few bricks that differ from the released pick lists.")
    cx = head(o, 60, 1, "The baseline")
    o += tower(cx - 20, 560, 24, SHORT)
    caption(o, cx, 800, "An image of released walls", "assembled already, by someone else;", "its pick lists are your baseline")
    o.append(text(680, 590, "+", 70, MUTED, "bold", anchor="middle"))

    cx = head(o, 700, 2, "Your change list", fill=CREAM)
    o += one_brick(cx - 130, 470, 20, "hdmicec", 15, "yellow")
    o += one_brick(cx + 130, 470, 20, "bluetooth", 15, "yellow")
    o += sheet(cx - 230, 560, 460, 150, "Change list", (("hdmicec", "1.4.0-r7"), ("bluetooth", "2.1.0-r3")), GOLD)
    caption(o, cx, 800, "Only what you rebuilt", "the packages that differ", "from the baseline")
    o.append(text(1320, 590, "=", 70, MUTED, "bold", anchor="middle"))

    cx = head(o, 1340, 3, "Your target", fill=LILAC)
    o += tower(cx - 20, 560, 24, SHORT, hot((1, 1, 0), (1, 1, 2)))
    caption(o, cx, 800, "Released, except your bricks", "installed with opkg on the", "running target; nothing rebuilt")
    foot(o, "Image assembly is not a developer's job. A target with a changed brick is not a released stack.")
    write(path, o)


def jig_parts(o, cx, cy, u):
    g = Iso(cx - 4.3 * u, cy - 0.5 * u, u)
    g.brick(0, 0, 0, 10, 2, 0.35, "grey")
    g.brick(0, 0, 0.35, 2, 2, 1.0, "grey")
    g.brick(2, 0, 0.35, 6, 2, 1.0, "yellow")
    g.brick(8, 0, 0.35, 2, 2, 1.0, "grey")
    g.face_text(2.9, 2, 0.6, "my brick", int(u * 0.75))
    g.brick(2, 0, 2.2, 6, 2, 0.35, "purple")
    for px in (2, 8):
        a, b = g.p(px, 2, 1.35), g.p(px, 2, 2.2)
        g.out.append('<path d="M%.1f,%.1f L%.1f,%.1f" stroke="%s" stroke-width="2.5" '
                     'stroke-dasharray="6 6"/>' % (a + b + (PURPLE,)))
    return g.out


def jig(path):
    o = list(HEAD)
    title(o, "A jig: the brick on its own",
          "The jig stands in for everything the brick talks to. The same tests run on the build host and on the target.")
    cx = head(o, 60, 1, "What a jig is", w=600)
    o += jig_parts(o, cx + 10, 520, 26)
    o.append(text(cx, 350, "test plate: the brick's own tests, L1 to L3", 22, PURPLE, "bold", anchor="middle"))
    o.append(text(cx, 690, "grey bricks: stand-ins for its neighbours", 22, MUTED, "bold", anchor="middle"))
    caption(o, cx, 800, "One brick, nothing real around it", "a fault found here is", "a fault in this brick")
    o.append(arrow(662, 572, 696, 572))

    cx = head(o, 700, 2, "On the build host", fill=LILAC)
    o += jig_parts(o, cx + 10, 520, 26)
    o.append(tick(cx + 220, 330))
    caption(o, cx, 800, "No target, no image, no network", "on every change,", "many times a day")
    o.append(arrow(1302, 572, 1336, 572))

    cx = head(o, 1340, 3, "On the target", fill=LILAC)
    o += jig_parts(o, cx + 10, 520, 26)
    o.append(tick(cx + 220, 330))
    caption(o, cx, 800, "The same suite, the same result", "plus what only a target can show;", "the brick is isolated from the stack")
    foot(o, "A failure anywhere later comes back here: reproduce it as a brick test before fixing it.")
    write(path, o)


def writable_target(path):
    o = list(HEAD)
    title(o, "A target you can write to, and put back",
          "A product's file system is read-only. A developer image adds a writable layer over it.")
    cx = head(o, 60, 1, "As it ships")
    o += tower(cx - 20, 580, 24, SHORT)
    o.append(cross(cx + 190, 360))
    caption(o, cx, 800, "Read-only", "a package cannot be installed", "on the image a customer gets")

    cx = head(o, 700, 2, "A developer image", fill=LILAC)
    o += tower(cx - 20, 580, 24, SHORT, lid="yellow")
    o += one_brick(cx + 200, 370, 16, "my brick", 12, "yellow")
    o.append(arrow(cx + 140, 395, cx + 80, 432))
    caption(o, cx, 800, "A writable layer on top", "your files sit over the released", "files, which are untouched")

    cx = head(o, 1340, 3, "Reset")
    o += tower(cx - 20, 580, 24, SHORT)
    o.append(tick(cx + 190, 360))
    caption(o, cx, 800, "The layer comes off", "one step back to the released image,", "without writing it to the device again")
    foot(o, "Every target a developer uses provides this: real platforms and the vDevice alike.")
    write(path, o)


def smallest_restart(path):
    o = list(HEAD)
    title(o, "Use the smallest restart that loads the change",
          "Coloured bricks are started again. Grey bricks keep running. A reboot is not normally needed.")
    grey_but = lambda keep: (lambda w, c, p: None if keep(w, c, p) else "grey")
    cases = (("One program", lambda w, c, p: (w, c, p) == (1, 1, 1), "Stop it and start it again",
              ("most changes: the brick", "is used by one program"), PALE),
             ("The running system", lambda w, c, p: w > 0, "Close it and open a new one",
              ("the brick is used by several", "programs, or you want a clean start"), PALE),
             ("The whole target", lambda w, c, p: True, "Reboot, bricks still installed",
              ("optional, and planned: needs", "boot loader support for overlayfs"), CREAM))
    for n, (name, keep, what, lines, fill) in enumerate(cases):
        cx = head(o, X3[n], n + 1, name, fill=fill)
        paint = grey_but(keep)
        o += tower(cx - 20, 560, 24, colour=(lambda w, c, p, paint=paint, n=n:
                                             "yellow" if n == 0 and (w, c, p) == (1, 1, 1) else paint(w, c, p)))
        caption(o, cx, 800, what, *lines)
    foot(o, "Installing a package does not change what is already running.")
    write(path, o)


def group_bricks(cx, cy, u):
    g = Iso(cx - 2.6 * u, cy - 0.5 * u, u)
    g.brick(0, 0, 0, 6, 2, 0.35, "grey")
    g.brick(0, 0, 0.35, 2, 2, 1.0, "teal")
    g.brick(2, 0, 0.35, 2, 2, 1.0, "yellow")
    g.brick(4, 0, 0.35, 2, 2, 1.0, "orange")
    g.brick(0, 0, 1.9, 6, 2, 0.35, "purple")
    return g.out


def layer_bricks(cx, cy, u, walls, lit):
    out = tower(cx, cy, u, walls, hot(lit))
    g = Iso(cx - 2 * C30 * u, cy + 0.6 * u, u)
    g.brick(0, 0, 0.35 + 2 * len(walls) + 0.6, 6, 2, 0.35, "purple")
    return out + g.out


def test_ladder(path):
    o = list(HEAD)
    title(o, "The test ladder: more around the brick at every rung",
          "Each rung assumes the one before it passed. Rungs 1 to 4 are yours, before any commit. Rung 5 is not.")
    rungs = (("Host jig", "L1 to L3", ("the brick on its own,", "on the build host")),
             ("Target jig", "L1 to L3", ("the same suite, on the", "target, brick isolated")),
             ("Group", "L4", ("with the components", "it works with")),
             ("Layer", "L4", ("the whole layer:", "speed, memory, worst case")),
             ("Image", "L5", ("end to end, at integration", "test, by the Layer", "Release Manager")))
    for n, (name, level, lines) in enumerate(rungs):
        x = 60 + n * 380
        cx = x + 180
        o.append(panel(x, 192, 360, 760, CREAM if n == 4 else (LILAC if n in (1, 2, 3) else PALE)))
        o.append(badge(x + 50, 248, n + 1, GOLD if n == 4 else PURPLE))
        o.append(text(x + 94, 258, name, 28, weight="bold"))
        if n < 4:
            o.append(arrow(x + 361, 572, x + 377, 572))
        if n < 2:
            o += one_brick(cx, 620, 20, "my brick", 15, "yellow")
            o += lone_plate(cx, 535, 20)
        elif n == 2:
            o += group_bricks(cx, 600, 22)
        elif n == 3:
            o += layer_bricks(cx - 15, 620, 20, (("blue", "middleware"),), (0, 1, 1))
        else:
            o += layer_bricks(cx - 15, 630, 18, SHORT, (1, 1, 1))
        if n < 4:
            o.append(tick(cx + 130, 330))
        caption(o, cx, 790, level, *lines)
    foot(o, "A failure on any rung goes back to the jig.")
    write(path, o)


def release_path(path):
    o = list(HEAD)
    title(o, "Your changed brick never ships. A released brick does.",
          "A local build is for your own target. Only the release job's build, from a tag, reaches the store.")
    o.append(panel(60, 192, 1880, 340, CREAM))
    o.append(text(100, 250, "Your changed brick: a local build", 32, weight="bold"))
    o += one_brick(330, 400, 22, "my brick", 17, "yellow")
    o.append(arrow(480, 400, 640, 400))
    o += tower(800, 400, 15, SHORT, hot((1, 1, 1)))
    o.append(text(800, 505, "your own target", 22, MUTED, "bold", anchor="middle"))
    o.append(arrow(960, 400, 1120, 400))
    o.append(cross(1180, 400))
    o.append(text(1240, 392, "No gate result. Never picked into a wall.", 26, INK, "bold"))
    o.append(text(1240, 430, "It proves your change to you, and nothing to anyone else.", 23, MUTED))

    o.append(panel(60, 560, 1880, 400, PALE))
    o.append(text(100, 618, "A released brick: built by the team's release job", 32, weight="bold"))
    steps = (("Commit and", "pull request", "with its test record"), ("Tag", "the source", "by the brick's team"),
             ("Build", "from the tag", "each architecture"), ("Brick gate", "every test", "passes"),
             ("Store", "brick and tests", "two feeds"))
    for n, (a, b, c) in enumerate(steps):
        x = 100 + n * 370
        o.append(box(x, 660, 320, 150, "#ffffff"))
        o.append(text(x + 160, 712, a, 26, INK, "bold", anchor="middle"))
        o.append(text(x + 160, 746, b, 26, INK, "bold", anchor="middle"))
        o.append(text(x + 160, 786, c, 21, MUTED, anchor="middle"))
        if n < 4:
            o.append(arrow(x + 322, 735, x + 366, 735))
    o += one_brick(1600, 895, 16, "v1.4.1", 13, "blue")
    o += lone_plate(1800, 885, 16)
    o.append(tick(1480, 880))
    o.append(text(100, 890, "Once L1 to L4 pass for you on the lead platform.", 24, MUTED))
    o.append(text(100, 925, "A released brick is never rebuilt. A further change is a new version.", 24, MUTED))
    foot(o, "A new version reaches a product only when the Layer Release Manager picks it into a wall.")
    write(path, o)


def test_record(path):
    o = list(HEAD)
    title(o, "The test record: proof that you ran the tests",
          "Planned, not built yet. The pull request carries the record, so CI does not run every test again.")
    cx = head(o, 60, 1, "You run L1 to L4")
    o += one_brick(cx, 560, 24, "my brick", 18, "yellow")
    o += lone_plate(cx, 455, 24)
    o.append(tick(cx + 190, 360))
    caption(o, cx, 800, "On the lead platform", "from a clean tree, with", "everything committed")
    o.append(arrow(662, 572, 696, 572))

    cx = head(o, 700, 2, "The runner writes a record", fill=LILAC)
    o += sheet(cx - 250, 320, 500, 372, "Test record",
               (("source tree", "git tree hash"), ("packages tested", "a hash for each"), ("suites", "version and level"),
                ("results", "every test"), ("coverage", "gcov"), ("platform", "and architecture"),
                ("time", "of run and commit")), PURPLE)
    caption(o, cx, 800, "It names the exact tree", "any later change makes", "the record stale")
    o.append(arrow(1302, 572, 1336, 572))

    cx = head(o, 1340, 3, "The check reads it", fill=PALE)
    o.append(box(cx - 220, 380, 440, 230, "#ffffff"))
    o.append(text(cx, 440, "Pull request check", 28, INK, "bold", anchor="middle"))
    o.append(text(cx, 490, "this tree, lead platform,", 23, MUTED, anchor="middle"))
    o.append(text(cx, 522, "every suite passed,", 23, MUTED, anchor="middle"))
    o.append(text(cx, 554, "new code reached by a test", 23, MUTED, anchor="middle"))
    o.append(tick(cx + 190, 400))
    caption(o, cx, 800, "It builds nothing", "a small random share of pull", "requests is run again in full")
    foot(o, "No record, a stale record, a failing record or untested new code: the pull request cannot merge.")
    write(path, o)


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, draw in (("p47-what-you-change", what_you_change), ("p48-change-list", change_list), ("p49-jig", jig),
                       ("p50-writable-target", writable_target), ("p51-smallest-restart", smallest_restart),
                       ("p52-test-ladder", test_ladder), ("p53-release-path", release_path),
                       ("p54-test-record", test_record)):
        draw(os.path.join(out, name + ".svg"))
