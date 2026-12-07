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

"""Draw the pictures for the open-source deep dive of the Brick Model:
p17-oss-life, p18-oss-test, p19-oss-build, p20-oss-scale, p21-oss-build-once,
p22-oss-cadence, p23-oss-security-fix, p24-ubuntu-sets, p25-ubuntu-cve, p27-oss-towers and p28-oss-copy-per-wall. Writes SVGs into the directory given;
render each with rsvg-convert -w 2000."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import Iso, COL, C30, S30, FONT, text, badge  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, GREY, panel, tick, arrow, chip, oss_group, scope  # noqa: E402

GOLD, RED = "#c98a00", "#ac1c31"
COL.update({
    "orange": ("#f6a35a", "#ee7d1c", "#c0620f", "#96500f", "#f9bb84"),
    "teal": ("#3fb3bd", "#149aa6", "#0f7882", "#0b5d65", "#63c4cc"),
    "purple": ("#9a7fe0", "#7656cf", "#5b40a6", "#463181", "#b29cea"),
    "yellow": ("#f3cf55", "#e6b41a", "#b98f10", "#8f6f0c", "#f7dc80"),
    "tan": ("#d9bb7d", "#c9a44f", "#a0843f", "#7a6530", "#e4cc9a"),
})
MARKERS = "".join(
    '<marker id="%s" markerUnits="userSpaceOnUse" markerWidth="30" markerHeight="30" refX="22" refY="15" '
    'orient="auto"><path d="M0,2 L28,15 L0,28 z" fill="%s"/></marker>' % m
    for m in (("g", GOLD), ("r", RED), ("b", "#1857a8"))) + "</defs>"


def write(path, o):
    o.append("</svg>")
    open(path, "w").write("\n".join(o).replace("</defs>", MARKERS, 1))


def line(d, col, marker, width=5, dash=""):
    return ('<path d="%s" fill="none" stroke="%s" stroke-width="%d" %smarker-end="url(#%s)"/>'
            % (d, col, width, 'stroke-dasharray="%s" ' % dash if dash else "", marker))


def cross(x, y):
    return ('<circle cx="%d" cy="%d" r="17" fill="%s"/>'
            '<path d="M%d,%d l12,12 M%d,%d l-12,12" stroke="#ffffff" stroke-width="4.5" '
            'stroke-linecap="round"/>' % (x, y, RED, x - 6, y - 6, x + 6, y - 6))


def brick(cx, cy, u, label, size):
    """An open-source brick centred near (cx, cy)."""
    g = Iso(cx - 1.73 * u, cy - 1.5 * u, u)
    g.brick(0, 0, 0, 6, 2, 1.0, "grey")
    if label:
        g.face_text(0.3, 2, 0.28, label, size)
    return g.out


def life(path):
    o = list(HEAD)
    o.append(scope(0))
    o.append(text(80, 95, "The life of one version", 52, weight="bold"))
    o.append(text(80, 145, "A version is signed in once, fixed for as long as a wall uses it, "
                           "and goes back when none does.", 26, MUTED))

    o.append(panel(60, 192, 540, 640, "#f6f7f9"))
    o.append(badge(116, 248, 1, "#4a5261"))
    o.append(text(164, 260, "Open set", 34, weight="bold"))
    o.append('<g opacity="0.45">')
    o += brick(330, 450, 30, "", 10)
    o.append('</g>')
    o.append(text(330, 640, "Added by anyone", 30, weight="bold", anchor="middle"))
    o.append(text(330, 682, "no owner, no promise", 26, MUTED, anchor="middle"))
    o.append(text(330, 760, "Cannot ship.", 26, RED, "bold", anchor="middle"))

    o.append(line("M604,440 L722,440", GOLD, "g", 6))
    o.append(text(665, 412, "request", 23, "#8a6a00", "bold", anchor="middle"))
    o.append(line("M726,640 L608,640", RED, "r", 5, "14 10"))
    o.append(text(665, 684, "criteria", 22, RED, "bold", anchor="middle"))
    o.append(text(665, 712, "not met", 22, RED, "bold", anchor="middle"))

    o.append(panel(730, 192, 540, 640, "#fdf7e6"))
    o.append(badge(786, 248, 2, "#8a6a00"))
    o.append(text(834, 260, "In review", 34, weight="bold"))
    o += brick(1000, 410, 34, "openssl 3.0.1", 22)
    for i, s_ in enumerate(("Needed for a feature", "Security fixes reviewed", "Acceptance criteria met")):
        y = 580 + i * 58
        o.append(tick(830, y - 9))
        o.append(text(866, y, s_, 26, weight="bold"))
    o.append(text(1000, 790, "The OSS Group decides.", 24, "#8a6a00", "bold", anchor="middle"))

    o.append(line("M1274,440 L1392,440", GOLD, "g", 6))
    o.append(text(1335, 412, "signed in", 23, "#8a6a00", "bold", anchor="middle"))

    o.append(panel(1400, 192, 540, 640, "#fdf7e6"))
    o.append(badge(1456, 248, 3, "#8a6a00"))
    o.append(text(1504, 260, "Supported set", 34, weight="bold"))
    o += brick(1560, 400, 26, "3.0.1", 26)
    o += brick(1790, 560, 26, "3.0.2", 26)
    o.append(line("M1600,480 Q1610,560 1690,570", GOLD, "g", 5))
    o.append(text(1450, 600, "security fix:", 22, "#8a6a00", "bold"))
    o.append(text(1450, 630, "a new version,", 22, "#8a6a00", "bold"))
    o.append(text(1450, 660, "tested again", 22, "#8a6a00", "bold"))
    o.append(text(1670, 740, "Owned, tested, security-fixed", 26, weight="bold", anchor="middle"))
    o.append(text(1670, 782, "for as long as a wall uses it", 24, MUTED, anchor="middle"))

    o.append(line("M1670,836 L1670,940 L330,940 L330,842", GREY, "a", 5))
    o.append(text(1000, 918, "no wall uses it any more", 26, MUTED, "bold", anchor="middle"))
    o.append(text(1000, 990, "It goes back to the open set, and can be asked for again.", 24, MUTED,
                  style="italic", anchor="middle"))
    write(path, o)


def test(path):
    o = list(HEAD)
    o.append(scope(0, 1))
    o.append(text(80, 95, "The gate is also a test", 52, weight="bold"))
    o.append(text(80, 145, "At every release, the OSS Group tests the brick on its own "
                           "and each group it belongs to.", 26, MUTED))

    o.append(panel(60, 192, 900, 640, "#f6f7f9"))
    o.append(badge(116, 248, 1, "#4a5261"))
    o.append(text(164, 260, "The brick on its own", 34, weight="bold"))
    o += brick(510, 450, 44, "curl v8", 34)
    o.append(text(510, 690, "At its new version", 30, weight="bold", anchor="middle"))
    o.append(text(510, 732, "does this one brick still do its job?", 26, MUTED, anchor="middle"))

    o.append(panel(1040, 192, 900, 640, "#f6f7f9"))
    o.append(badge(1096, 248, 2, "#4a5261"))
    o.append(text(1144, 260, "Each group it belongs to", 34, weight="bold"))
    o += oss_group(1300, 400, 40)
    for i, s_ in enumerate(("curl v8", "openssl v3", "nghttp2 v1", "zlib v1")):
        o.append(chip(1760, 350 + i * 62, s_))
    o.append(text(1490, 690, "At the versions released together", 30, weight="bold", anchor="middle"))
    o.append(text(1490, 732, "do these bricks still work with each other?", 26, MUTED, anchor="middle"))

    o.append('<rect x="60" y="870" width="1880" height="190" rx="18" fill="#fdf7e6" stroke="%s" '
             'stroke-width="2"/>' % GOLD)
    o.append(tick(130, 925))
    o.append(text(170, 935, "Both pass", 28, weight="bold"))
    o.append(text(470, 935, "The version is signed in to the supported set, and a wall can pick it.", 26, MUTED))
    o.append(cross(130, 1005))
    o.append(text(170, 1015, "Either fails", 28, RED, "bold"))
    o.append(text(470, 1015, "The version stays out of the supported set. Walls keep what they have.", 26, MUTED))
    write(path, o)


def build(path):
    o = list(HEAD)
    o.append(scope(2))
    o.append(text(80, 95, "The pick list decides; the build tools only pack", 52, weight="bold"))
    o.append(text(80, 145, "A newer release of the build tools offers newer open source. "
                           "A wall takes it only if its pick list says so.", 26, MUTED))

    o.append(panel(60, 192, 540, 868, "#f1f5fc"))
    o.append(badge(116, 248, 1, "#1a5fc0"))
    o.append(text(164, 260, "The wall's pick list", 34, weight="bold"))
    o.append('<rect x="130" y="330" width="400" height="400" rx="14" fill="#ffffff" stroke="#1a5fc0" '
             'stroke-width="2.5"/>')
    o.append(text(160, 384, "Middleware wall v7", 26, "#1857a8", "bold"))
    o.append('<path d="M160,404 L500,404" stroke="#c9d1dc" stroke-width="2"/>')
    for i, s_ in enumerate(("openssl v3", "curl v8", "zlib v1")):
        y = 470 + i * 84
        o.append(tick(182, y - 9))
        o.append(text(220, y, s_, 28, weight="bold"))
    o.append(text(220, 706, "and every other one", 24, MUTED, style="italic"))
    o.append(text(330, 820, "Names every version", 30, weight="bold", anchor="middle"))
    o.append(text(330, 862, "changed only for a product", 25, MUTED, anchor="middle"))
    o.append(text(330, 894, "requirement or a security fix", 25, MUTED, anchor="middle"))

    o.append(arrow(604, 560, 722, 560))

    o.append(panel(730, 192, 540, 868, "#f6f7f9"))
    o.append(badge(786, 248, 2, "#4a5261"))
    o.append(text(834, 260, "The build tools", 34, weight="bold"))
    for i, (name, offer) in enumerate((("tools release A", "offers openssl v3"),
                                       ("tools release B", "offers openssl v4"))):
        y = 370 + i * 190
        o.append('<path d="M%d,%d l18,18 l-18,18 l-18,-18 z" fill="#ffffff" stroke="%s" stroke-width="3"/>'
                 % (810, y - 18, GREY))
        o.append(text(848, y + 9, name, 28, weight="bold"))
        o.append(text(848, y + 48, offer, 24, MUTED, style="italic"))
        o.append(tick(848 + 12, y + 92))
        o.append(text(890, y + 101, "packs openssl v3", 25, "#1f7a45", "bold"))
    o.append(text(1000, 820, "Packs what is named", 30, weight="bold", anchor="middle"))
    o.append(text(1000, 862, "what a tools release offers", 25, MUTED, anchor="middle"))
    o.append(text(1000, 894, "is not what a wall takes", 25, MUTED, anchor="middle"))

    o.append(arrow(1274, 560, 1392, 560))

    o.append(panel(1400, 192, 540, 868, "#f6f7f9"))
    o.append(badge(1456, 248, 3, "#4a5261"))
    o.append(text(1504, 260, "The wall", 34, weight="bold"))
    g = Iso(1600, 400, 34)
    g.wall(0, 0, 0, "blue", "v7", 38)
    o += g.out
    for i, s_ in enumerate(("openssl v3", "curl v8", "zlib v1")):
        o.append(chip((1532, 1690, 1828)[i], 640, s_))
    o.append(text(1670, 820, "The same open source", 30, weight="bold", anchor="middle"))
    o.append(text(1670, 862, "before and after", 25, MUTED, anchor="middle"))
    o.append(text(1670, 894, "a build-tools upgrade", 25, MUTED, anchor="middle"))
    write(path, o)


def scale(path):
    o = list(HEAD)
    o.append(text(80, 95, "Three sizes of open source", 52, weight="bold"))
    o.append(text(80, 145, "The gate and the test work on one brick or one group at a time. "
                           "The supported set is everything that has passed.", 26, MUTED))

    o.append(panel(60, 192, 540, 640, "#f6f7f9"))
    o.append(badge(116, 248, 1, "#4a5261"))
    o.append(text(164, 260, "One brick", 34, weight="bold"))
    o += brick(330, 440, 34, "openssl 3.0.1", 22)
    o.append(text(330, 640, "One component, one version", 28, weight="bold", anchor="middle"))
    o.append(text(330, 682, "asked for, tested, signed in", 25, MUTED, anchor="middle"))
    o.append(text(330, 714, "and picked by a wall, by version", 25, MUTED, anchor="middle"))

    o.append(panel(730, 192, 540, 640, "#f6f7f9"))
    o.append(badge(786, 248, 2, "#4a5261"))
    o.append(text(834, 260, "A group", 34, weight="bold"))
    o += oss_group(900, 380, 30)
    for i, s_ in enumerate(("curl v8", "openssl v3", "nghttp2 v1", "zlib v1")):
        o.append(chip(1160, 340 + i * 56, s_))
    o.append(text(1000, 640, "Bricks released together", 28, weight="bold", anchor="middle"))
    o.append(text(1000, 682, "each at its own version; tested", 25, MUTED, anchor="middle"))
    o.append(text(1000, 714, "and signed in as one unit", 25, MUTED, anchor="middle"))

    o.append(panel(1400, 192, 540, 640, "#fdf7e6"))
    o.append(badge(1456, 248, 3, "#8a6a00"))
    o.append(text(1504, 260, "The supported set", 34, weight="bold"))
    o += tower_bricks(1640, 350, 14, 0).out
    o.append(text(1670, 640, "Hundreds of bricks", 28, weight="bold", anchor="middle"))
    o.append(text(1670, 682, "some at several versions;", 25, MUTED, anchor="middle"))
    o.append(text(1670, 714, "a catalogue walls pick from", 25, MUTED, anchor="middle"))

    o.append('<rect x="60" y="870" width="1880" height="190" rx="18" fill="#ffffff" stroke="#c9d1dc" '
             'stroke-width="2"/>')
    o.append(text(110, 935, "One brick or one group", 28, weight="bold"))
    o.append(text(520, 935, "is what goes through the gate, what is tested, and what a pick list names.", 26, MUTED))
    o.append(text(110, 1015, "The supported set", 28, "#8a6a00", "bold"))
    o.append(text(520, 1015, "is never released or tested as one thing. It grows one brick or group at a time.",
                  26, MUTED))
    write(path, o)


def build_once(path):
    o = list(HEAD)
    o.append(scope(0))
    o.append(text(80, 95, "Approved once; built once by each wall", 52, weight="bold"))
    o.append(text(80, 145, "The OSS Group approves the source. Each wall configures it, builds it, "
                           "and stores the package. It is never built again.", 26, MUTED))

    o.append(panel(60, 192, 420, 816, "#fdf7e6"))
    o.append(badge(116, 248, 1, "#8a6a00"))
    o.append(text(164, 260, "Approved", 34, weight="bold"))
    o += brick(270, 500, 30, "openssl v3", 24)
    o.append(text(270, 690, "Ready for use", 30, weight="bold", anchor="middle"))
    o.append(text(270, 732, "the source, at one version,", 24, MUTED, anchor="middle"))
    o.append(text(270, 764, "consumed, tested, approved", 24, MUTED, anchor="middle"))
    o.append(text(270, 796, "by the OSS Group", 24, MUTED, anchor="middle"))

    rows = ((192, "Vendor wall", "#1f7a45", "#eef8f1",
             (("Configure", "for the SoC ideally,", "the platform at worst"),
              ("Build", "32/64-bit as needed;", "common switches, ideally"),
              ("Store", "opkg package repository", ""),
              ("Use", "into the vendor wall", "from the repository"))),
            (610, "Middleware wall", "#1857a8", "#f1f5fc",
             (("Configure", "for the middleware", ""),
              ("Build", "32/64-bit as needed;", "common switches, ideally"),
              ("Store", "opkg package repository", ""),
              ("Use", "consumed into the", "middleware wall"))))
    for y, name, col, fill, steps in rows:
        o.append(arrow(484, y + 199, 556, y + 199))
        o.append(panel(560, y, 1380, 398, fill))
        o.append(text(600, y + 62, name, 32, col, "bold"))
        for i, (head, l1, l2) in enumerate(steps):
            x = 600 + i * 335
            o.append('<rect x="%d" y="%d" width="295" height="230" rx="16" fill="#ffffff" stroke="%s" '
                     'stroke-width="2.5"/>' % (x, y + 110, col))
            o.append(badge(x + 50, y + 165, i + 1, col))
            o.append(text(x + 96, y + 177, head, 30, weight="bold"))
            o.append(text(x + 24, y + 250, l1, 20, MUTED))
            o.append(text(x + 24, y + 282, l2, 20, MUTED))
            if i < 3:
                o.append(arrow(x + 297, y + 225, x + 333, y + 225))
    o.append(text(1250, 1068, "Never built again: every later release of the wall, and every image, "
                              "uses the stored package.", 26, INK, "bold", anchor="middle"))
    write(path, o)


def cadence(path):
    o = list(HEAD)
    o.append(scope(0))
    o.append(text(80, 95, "Each brick is consumed on its own cadence", 52, weight="bold"))
    o.append(text(80, 145, "A wall release changes only the bricks its pick list changes. "
                           "Open source does not move as a train.", 26, MUTED))
    o.append(panel(60, 192, 1880, 868, "#f6f7f9"))
    x0, x1, blue = 520, 1860, "#1857a8"
    rel = ((700, "wall v6"), (1050, "wall v7"), (1400, "wall v8"), (1750, "wall v9"))

    o.append(text(110, 298, "Middleware wall", 30, blue, "bold"))
    o.append(text(110, 332, "its releases", 23, blue, style="italic"))
    o.append(line("M%d,300 L%d,300" % (x0, x1), blue, "a", 6).replace("url(#a)", "url(#b)"))
    for x, lab in rel:
        o.append('<path d="M%d,322 L%d,800" stroke="#c9d1dc" stroke-width="3" stroke-dasharray="4 8"/>' % (x, x))
        o.append('<circle cx="%d" cy="300" r="13" fill="%s"/>' % (x, blue))
        o.append(text(x, 262, lab, 25, INK, "bold", anchor="middle"))

    def row(y, name, segs, note_x, note, col=MUTED):
        o.append(text(110, y + 10, name, 30, weight="bold"))
        for a, b, lab, fill in segs:
            o.append('<rect x="%d" y="%d" width="%d" height="64" rx="12" fill="%s" stroke="#6b7280" '
                     'stroke-width="2.5"/>' % (a + 4, y - 32, b - a - 8, fill))
            o.append(text((a + b) / 2, y + 9, lab, 25, INK, "bold", anchor="middle"))
        o.append(text(note_x, y + 66, note, 22, col, "bold", anchor="middle"))

    row(440, "openssl", ((x0, 1050, "v1", "#e3e6eb"), (1050, x1, "v3", "#c3c8d1")),
        1050, "changed at wall v7: a product requirement", "#1857a8")
    row(590, "curl", ((x0, 1400, "v7", "#e3e6eb"), (1400, x1, "v8", "#c3c8d1")),
        1400, "changed at wall v8: a security fix", "#8a6a00")
    row(740, "zlib", ((x0, x1, "v1", "#e3e6eb"),),
        1190, "no reason to change: it stays through every release")

    o.append('<rect x="110" y="850" width="1780" height="170" rx="18" fill="#ffffff" stroke="#c9d1dc" '
             'stroke-width="2"/>')
    o.append(text(150, 912, "One brick, one decision", 28, weight="bold"))
    o.append(text(560, 912, "Each change is asked for, approved and picked for that brick alone.", 26, MUTED))
    o.append(text(150, 976, "No train", 28, weight="bold"))
    o.append(text(560, 976, "A newer version of one brick never brings newer versions of the others with it.",
                  26, MUTED))
    write(path, o)


def security_fix(path):
    o = list(HEAD)
    o.append(scope(0, 1))
    o.append(text(80, 95, "A security fix after approval", 52, weight="bold"))
    o.append(text(80, 145, "The OSS Group checks the fix and tells the teams. "
                           "The business decides, wall by wall, whether to take it.", 26, MUTED))

    o.append(panel(60, 192, 1340, 410, "#fdf7e6"))
    o.append(badge(116, 248, 1, "#8a6a00"))
    o.append(text(164, 260, "The OSS Group checks the fix", 34, weight="bold"))
    steps = (("Check", "is the patch valid", "for our version?"),
             ("Assess risk", "what it fixes,", "what it could break"),
             ("Test", "the brick and", "each of its groups"),
             ("Consume", "the fixed version joins", "the supported set"))
    for i, (head, l1, l2) in enumerate(steps):
        x = 100 + i * 320
        o.append('<rect x="%d" y="310" width="290" height="150" rx="16" fill="#ffffff" stroke="%s" '
                 'stroke-width="2.5"/>' % (x, GOLD))
        o.append(text(x + 24, 362, head, 28, weight="bold"))
        o.append(text(x + 24, 402, l1, 20, MUTED))
        o.append(text(x + 24, 430, l2, 20, MUTED))
        if i < 3:
            o.append(arrow(x + 292, 385, x + 318, 385))
    o.append('<path d="M100,490 L1350,490" stroke="%s" stroke-width="4" stroke-dasharray="14 10"/>' % RED)
    o.append(cross(124, 540))
    o.append(text(160, 550, "Rejected at any step: the fix is not consumed.", 26, RED, "bold"))

    o.append(arrow(1402, 396, 1438, 396))
    o.append(panel(1440, 192, 500, 410, "#f6f7f9"))
    o.append(badge(1496, 248, 2, "#4a5261"))
    o.append(text(1544, 260, "Security note", 34, weight="bold"))
    o.append(text(1690, 380, "Goes out to the teams", 28, weight="bold", anchor="middle"))
    for j, l in enumerate(("what is affected,", "the risk,", "and the fixed version")):
        o.append(text(1690, 430 + j * 34, l, 24, MUTED, anchor="middle"))

    o.append(line("M1690,606 L1690,626 L350,626 L350,646", GREY, "a", 5))

    o.append(panel(60, 650, 580, 410, "#f1f5fc"))
    o.append(badge(116, 706, 3, "#1a5fc0"))
    o.append(text(164, 718, "The business decides", 34, weight="bold"))
    o.append(text(350, 830, "Risk to each product", 28, weight="bold", anchor="middle"))
    o.append(text(350, 872, "against its release schedule", 24, MUTED, anchor="middle"))
    o.append(text(350, 950, "decided by a board", 24, MUTED, style="italic", anchor="middle"))
    o.append(text(350, 982, "(a product board or an OSS board)", 24, MUTED, style="italic", anchor="middle"))

    o.append(arrow(642, 855, 678, 855))
    o.append(panel(680, 650, 1260, 410, "#f6f7f9"))
    o.append(badge(736, 706, 4, "#4a5261"))
    o.append(text(784, 718, "Each wall is asked to upgrade, or not", 34, weight="bold"))
    o.append('<rect x="720" y="770" width="1180" height="112" rx="16" fill="#ffffff" stroke="#1857a8" '
             'stroke-width="2.5"/>')
    o.append(tick(772, 826))
    o.append(text(812, 818, "Middleware wall: asked", 26, "#1857a8", "bold"))
    o.append(text(812, 854, "its pick list names the fixed version; built once; the wall is tested and released",
                  21, MUTED))
    o.append('<rect x="720" y="906" width="1180" height="112" rx="16" fill="#ffffff" stroke="#1f7a45" '
             'stroke-width="2.5"/>')
    o.append('<circle cx="772" cy="962" r="17" fill="%s"/><path d="M763,962 L781,962" stroke="#ffffff" '
             'stroke-width="4.5" stroke-linecap="round"/>' % GREY)
    o.append(text(812, 954, "Vendor wall: not asked", 26, "#1f7a45", "bold"))
    o.append(text(812, 990, "the wall is frozen, or the vulnerability has no effect on it: it stays as it is",
                  21, MUTED))
    write(path, o)


def ubuntu_sets(path):
    o = list(HEAD)
    o.append(scope(2))
    o.append(text(80, 95, "Ubuntu runs the same two sets", 52, weight="bold"))
    o.append(text(80, 145, "Each part of the open-source model has a counterpart in how Ubuntu "
                           "builds its distribution.", 26, MUTED))
    rows = ((192, ("Ubuntu",), "#f6f7f9",
             (("universe", None, ("maintained by", "the community")),
              ("Main Inclusion Review", ("An owning team", "A test suite", "Dependencies in main"),
               ("reviewed by the MIR team",)),
              ("main", ("apt", "openssl", "curl"), ("supported by Canonical",)))),
            (650, ("Brick", "Model"), "#fdf7e6",
             (("Open set", None, ("anyone adds it;", "no promise")),
              ("The gate", ("Needed for a feature", "Security fixes reviewed", "Acceptance criteria met"),
               ("approved by the OSS Group",)),
              ("Supported set", ("zlib v1", "openssl v3", "curl v8"), ("only these ship",)))))
    for y, name, fill, cols in rows:
        for j, n in enumerate(name):
            o.append(text(80, y + 200 + j * 50, n, 42, weight="bold"))
        for i, (head, items, lines) in enumerate(cols):
            x = 320 + i * 560
            o.append(panel(x, y, 500, 408, fill if i == 2 else "#f6f7f9"))
            o.append(text(x + 40, y + 66, head, 32, weight="bold"))
            if i == 1:
                for k, it in enumerate(items):
                    o.append(tick(x + 70, y + 136 + k * 56))
                    o.append(text(x + 106, y + 145 + k * 56, it, 25, weight="bold"))
            else:
                if items is None:
                    o.append('<g opacity="0.45">')
                for k, (dx, dy) in enumerate(((120, 150), (330, 170), (220, 250))):
                    o += brick(x + dx, y + dy, 20, items[k] if items else "", 16)
                if items is None:
                    o.append('</g>')
            for k, l in enumerate(lines):
                o.append(text(x + 250, y + 340 + k * 34, l, 24, MUTED, anchor="middle"))
            if i < 2:
                o.append(arrow(x + 502, y + 204, x + 558, y + 204))
    for i in range(3):
        o.append(text(570 + i * 560, 634, "the same as", 22, MUTED, style="italic", anchor="middle"))
    write(path, o)


def ubuntu_cve(path):
    o = list(HEAD)
    o.append(scope(0))
    o.append(text(80, 95, "Ubuntu does not take every fix either", 52, weight="bold"))
    o.append(text(80, 145, "Its security team reviews each vulnerability, sets a priority, "
                           "and records a status for each release.", 26, MUTED))
    heads = ((60, 400, "Review"), (500, 440, "Priority"), (980, 480, "Status, per release"), (1500, 440, "Notice"))
    for i, (x, w, head) in enumerate(heads):
        o.append(panel(x, 192, w, 640, "#f6f7f9"))
        o.append(badge(x + 56, 248, i + 1, "#4a5261"))
        o.append(text(x + 104, 260, head, 34, weight="bold"))
        if i < 3:
            o.append(arrow(x + w + 2, 512, x + w + 38, 512))
    for j, l in enumerate(("The Ubuntu Security", "team reviews each new", "vulnerability and",
                           "assesses its impact")):
        o.append(text(260, 440 + j * 40, l, 26, MUTED if j else INK, "bold" if not j else "normal", anchor="middle"))
    for j, (l, col) in enumerate((("Critical", RED), ("High", RED), ("Medium", "#8a6a00"),
                                  ("Low", "#5b6472"), ("Negligible", "#5b6472"))):
        o.append(chip(720, 330 + j * 62, l, col, "#ffffff", col))
    o.append(text(720, 690, "low and negligible are usually", 22, MUTED, style="italic", anchor="middle"))
    o.append(text(720, 720, "fixed only when something", 22, MUTED, style="italic", anchor="middle"))
    o.append(text(720, 750, "else needs an update", 22, MUTED, style="italic", anchor="middle"))
    for j, (l, col) in enumerate((("Not affected", "#5b6472"), ("Ignored: will not be fixed", "#5b6472"),
                                  ("Vulnerable, fix deferred", "#8a6a00"), ("Fixed", "#1f7a45"))):
        o.append(chip(1220, 350 + j * 78, l, col, "#ffffff", col))
    o.append(text(1220, 720, "decided release by release", 22, MUTED, style="italic", anchor="middle"))
    for j, l in enumerate(("An Ubuntu Security", "Notice is issued when", "the issue is fixed")):
        o.append(text(1720, 460 + j * 40, l, 26, MUTED if j else INK, "bold" if not j else "normal", anchor="middle"))
    o.append('<rect x="60" y="870" width="1880" height="190" rx="18" fill="#fdf7e6" stroke="%s" '
             'stroke-width="2"/>' % GOLD)
    o.append(text(110, 935, "In the Brick Model", 28, weight="bold"))
    o.append(text(520, 935, "the OSS Group reviews, the risk is the priority, and the security note is the notice.",
                  26, MUTED))
    o.append(text(520, 1005, "The status is decided wall by wall, as Ubuntu decides it release by release.", 26, MUTED))
    write(path, o)


def ghost(g, x, y, z, w, d, h, col, label, size):
    """A dashed, see-through brick: a version that is not in the set yet."""
    top, left, right, edge, stop = COL[col]
    P = g.p
    faces = (([P(x, y + d, z), P(x + w, y + d, z), P(x + w, y + d, z + h), P(x, y + d, z + h)], 0.9),
             ([P(x + w, y, z), P(x + w, y + d, z), P(x + w, y + d, z + h), P(x + w, y, z + h)], 0.6),
             ([P(x, y, z + h), P(x + w, y, z + h), P(x + w, y + d, z + h), P(x, y + d, z + h)], 0.45))
    for pts, alpha in faces:
        g.out.append('<polygon points="%s" fill="%s" fill-opacity="%.2f" stroke="%s" stroke-width="2" '
                     'stroke-dasharray="7 5" stroke-linejoin="round"/>'
                     % (" ".join("%.1f,%.1f" % q for q in pts), stop, alpha, edge))
    if size:
        ex, ey = P(x + 0.25, y + d, z + 0.3)
        g.out.append('<text transform="matrix(%.4f,%.4f,0,1,%.1f,%.1f)" font-family="%s" font-size="%d" '
                     'font-weight="bold" font-style="italic" fill="%s">%s</text>'
                     % (C30, S30, ex, ey, FONT, size, edge, label))


# One tower per component: (name, colour, versions in use, next version or None).
BACK = (("openssl", "red", (1, 2, 3), 4), ("curl", "orange", (7, 8), 9),
        ("nghttp2", "orange", (1, 2), 3), ("c-ares", "orange", (1, 2), 3))
MIDDLE = (("glib", "blue", (2, 3), None), ("sqlite", "purple", (3,), 4),
          ("zlib", "teal", (1, 2), None), ("dbus", "green", (1,), 2))
FRONT = (("libpng", "yellow", (1,), None), ("expat", "grey", (2,), None),
         ("pcre", "purple", (2,), None), ("icu", "red", (7,), None))
PLATE = 0.35


def tower_bricks(ox, oy, u, size):
    """The open-source towers; size 0 leaves the labels off. The last three
    towers of the back row are a group and stand on one gold plate."""
    g = Iso(ox, oy, u)
    g.brick(0, 0, -PLATE, 19.6, 14, PLATE, "tan", studs=False)
    g.brick(4.9, 0.3, 0, 14.0, 2.4, PLATE, "yellow", studs=False)
    for y, row in ((0.5, BACK), (6.9, MIDDLE), (11.3, FRONT)):
        for c, (name, colour, versions, nxt) in enumerate(row):
            x = 0.5 + c * 4.6
            z = PLATE if row is BACK and c else 0
            for v in versions:
                g.brick(x, y, z, 4, 2, 1.0, colour)
                if size:
                    g.face_text(x + 0.25, y + 2, z + 0.3, "%s v%d" % (name, v), size)
                z += 1
            if nxt:
                ghost(g, x, y, z, 4, 2, 1.0, colour, "%s v%d" % (name, nxt), size)
    return g


def towers(path):
    o = list(HEAD)
    o.append(scope(2))
    o.append(text(80, 95, "Open source is a set of towers, one per component", 52, weight="bold"))
    o.append(text(80, 145, "Each brick in a tower is one version still in use. "
                           "Hundreds of components; the picture shows twelve.", 26, MUTED))
    o.append(panel(60, 192, 1300, 868, "#f6f7f9"))
    g = tower_bricks(610, 420, 36, 19)
    o += g.out
    for i, (lab, nxt) in enumerate((("web group v3", 0), ("web group v4", 0), ("web group v5", 1))):
        x, y = g.p(18.3, 1.5, PLATE + i + 0.5)
        o.append('<path d="M%.0f,%.0f h34" stroke="#a37a00" stroke-width="3" %s/>'
                 % (x + 34, y, 'stroke-dasharray="7 5"' if nxt else ""))
        o.append(text(x + 76, y + 8, lab, 22, "#6b5200", "bold", "italic" if nxt else "normal"))

    o.append(panel(1400, 192, 540, 868, "#ffffff"))
    notes = (("One tower", ("one component",)),
             ("One brick in it", ("one version, kept for as", "long as a wall uses it")),
             ("Gold plate", ("a group: its towers grow", "one level at a time; each", "level is one group version")),
             ("Dashed brick", ("the next version, due in", "the next baseline")),
             ("No common version", ("the set has no version", "of its own")))
    y = 262
    for head, lines in notes:
        o.append(text(1450, y, head, 30, weight="bold"))
        for j, l in enumerate(lines):
            o.append(text(1450, y + 42 + j * 34, l, 25, MUTED))
        y += 56 + len(lines) * 34 + 30
    write(path, o)


def copy_per_wall(path):
    o = list(HEAD)
    o.append(scope(0))
    o.append(text(80, 95, "Each wall keeps its own copy", 52, weight="bold"))
    o.append(text(80, 145, "A product may carry one copy of a component per wall. "
                           "That is the cost of walls moving independently.", 26, MUTED))

    o.append(panel(60, 192, 1000, 868, "#f6f7f9"))
    o.append(badge(116, 248, 1, "#4a5261"))
    o.append(text(164, 260, "Each wall builds its own", 34, weight="bold"))
    rows = (("blue", "v7", 470, "#1857a8", "Middleware wall v7", "openssl v3",
             ("keeps openssl v3,", "configured for the middleware")),
            ("green", "v3", 820, "#1f7a45", "Vendor wall v3", "openssl v1",
             ("keeps openssl v1,", "configured for the SoC")))
    for col, lab, cy, ink, name, oss, lines in rows:
        g = Iso(200, cy - 55, 26)
        g.wall(0, 0, 0, col, lab, 30)
        o += g.out
        o.append(text(398, cy + 14, "+", 44, MUTED, "bold", anchor="middle"))
        o += brick(510, cy - 6, 22, oss, 17)
        o.append(text(640, cy - 22, name, 30, ink, "bold"))
        for j, l in enumerate(lines):
            o.append(text(640, cy + 16 + j * 34, l, 24, MUTED))

    for cy in (470, 820):
        o.append('<path d="M1064,%d C1135,%d 1135,640 1204,640" fill="none" stroke="%s" '
                 'stroke-width="5" marker-end="url(#a)"/>' % (cy, cy, GREY))

    o.append(panel(1210, 192, 730, 868, "#fdf7e6"))
    o.append(badge(1266, 248, 2, "#8a6a00"))
    o.append(text(1314, 260, "One product, two copies", 34, weight="bold"))
    g = Iso(1440, 500, 25)
    z = g.plate(-1, -1, 0, 14, 4)
    for col, lab, oss in (("green", "v3", "openssl v1"), ("blue", "v7", "openssl v3")):
        g.wall(0, 0, z, col, lab, 30)
        g.brick(6, 0, z, 6, 2, 2.0, "grey")
        g.face_text(6.3, 2, z + 0.75, oss, 21)
        z += 2
    g.wall(0, 0, z, "red", "v5", 30)
    o += g.out
    o.append(text(1575, 850, "One product image", 30, weight="bold", anchor="middle"))
    o.append(text(1575, 890, "two copies of openssl, on purpose", 26, MUTED, anchor="middle"))
    o.append(text(1575, 968, "Each wall moves on its own clock. The footprint", 23, MUTED, style="italic",
                  anchor="middle"))
    o.append(text(1575, 1000, "of both copies counts against the product.", 23, MUTED, style="italic",
                  anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    out = sys.argv[1]
    life(os.path.join(out, "p17-oss-life.svg"))
    test(os.path.join(out, "p18-oss-test.svg"))
    build(os.path.join(out, "p19-oss-build.svg"))
    scale(os.path.join(out, "p20-oss-scale.svg"))
    build_once(os.path.join(out, "p21-oss-build-once.svg"))
    cadence(os.path.join(out, "p22-oss-cadence.svg"))
    security_fix(os.path.join(out, "p23-oss-security-fix.svg"))
    ubuntu_sets(os.path.join(out, "p24-ubuntu-sets.svg"))
    ubuntu_cve(os.path.join(out, "p25-ubuntu-cve.svg"))
    towers(os.path.join(out, "p27-oss-towers.svg"))
    copy_per_wall(os.path.join(out, "p28-oss-copy-per-wall.svg"))
