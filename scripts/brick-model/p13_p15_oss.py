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

"""Draw the open-source pictures for the Brick Model whitepaper:
p13-oss-gate, p15-oss-clock and p16-oss-tiers. Writes SVGs into the directory given;
render each with rsvg-convert -w 2000."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import Iso, text, badge  # noqa: E402

W, H = 2000, 1120
GREY, MUTED, INK = "#8f96a1", "#5b6472", "#1f2328"
HEAD = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (W, H, W, H),
        '<rect width="100%" height="100%" fill="#ffffff"/>',
        '<defs><marker id="a" markerUnits="userSpaceOnUse" markerWidth="30" markerHeight="30" '
        'refX="22" refY="15" orient="auto"><path d="M0,2 L28,15 L0,28 z" fill="%s"/></marker></defs>' % GREY]


def scope(*on):
    """Top-right strip saying how much open source the picture is about."""
    labels = ("one brick", "a group", "all open source")
    out, x = [], 1940.0
    for i in (2, 1, 0):
        w = 30 + len(labels[i]) * 11.6
        x -= w
        hit = i in on
        out.append('<rect x="%.0f" y="14" width="%.0f" height="36" rx="18" fill="%s" stroke="%s" '
                   'stroke-width="2"/>' % (x, w, INK if hit else "#ffffff", INK if hit else "#c9d1dc")
                   + text(x + w / 2, 39, labels[i], 19, "#ffffff" if hit else GREY, "bold", anchor="middle"))
        x -= 12
    out.append(text(x - 4, 39, "This picture is about:", 19, MUTED, anchor="end"))
    return "".join(out)


def panel(x, y, w, h, fill):
    return ('<rect x="%d" y="%d" width="%d" height="%d" rx="28" fill="%s" stroke="#c9d1dc" '
            'stroke-width="2"/>' % (x, y, w, h, fill))


def person(x, y, fill):
    return ('<circle cx="%d" cy="%d" r="15" fill="%s"/>'
            '<path d="M%d,%d a24,26 0 0 1 48,0 v6 h-48 z" fill="%s"/>' % (x, y, fill, x - 24, y + 44, fill))


def tick(x, y):
    return ('<circle cx="%d" cy="%d" r="17" fill="#2f9e5b"/>'
            '<path d="M%d,%d l7,8 l13,-15" fill="none" stroke="#ffffff" stroke-width="4.5" '
            'stroke-linecap="round" stroke-linejoin="round"/>' % (x, y, x - 9, y))


def arrow(x1, y1, x2, y2):
    return ('<path d="M%d,%d L%d,%d" fill="none" stroke="%s" stroke-width="5" marker-end="url(#a)"/>'
            % (x1, y1, x2, y2, GREY))


def oss_brick(ox, oy, u, label, size):
    g = Iso(ox, oy, u)
    g.brick(0, 0, 0, 6, 2, 1.0, "grey")
    g.face_text(0.3, 2, 0.28, label, size)
    return g.out


def oss_group(ox, oy, u):
    """A small group of open-source bricks released together."""
    g = Iso(ox, oy, u)
    g.brick(0, 0, 0, 3, 2, 1.0, "grey")
    g.brick(3, 0, 0, 3, 2, 1.0, "grey")
    g.brick(0, 0, 1.0, 2, 2, 1.0, "grey")
    g.brick(2, 0, 1.0, 4, 2, 1.0, "grey")
    return g.out


def gate(path):
    o = list(HEAD)
    o.append(scope(0, 1))
    o.append(text(80, 95, "Open source comes in through one gate", 52, weight="bold"))
    o.append(text(80, 145, "Anyone can ask. The OSS Group consumes it, tests it and approves it. "
                           "Then it is ready for a wall to use.", 26, MUTED))

    o.append(panel(60, 192, 600, 868, "#f1f5fc"))
    o.append(badge(116, 248, 1, "#1a5fc0"))
    o.append(text(164, 260, "Who asks", 34, weight="bold"))
    rows = [(410, "The community", "new upstream releases"),
            (630, "Product", "a product requirement"),
            (850, "Engineering", "needed to build a feature")]
    for y, name, why in rows:
        o.append(person(150, y - 28, "#1a5fc0"))
        o.append(text(210, y - 8, name, 30, weight="bold"))
        o.append(text(210, y + 30, why, 25, MUTED))
        o.append(arrow(662, y, 716, y))

    o.append(panel(730, 192, 600, 868, "#fdf7e6"))
    o.append(badge(786, 248, 2, "#8a6a00"))
    o.append(text(834, 260, "The OSS Group signs it in", 34, weight="bold"))
    o.append('<rect x="780" y="340" width="500" height="430" rx="18" fill="#ffffff" stroke="#c98a00" '
             'stroke-width="2.5"/>')
    o.append(text(812, 396, "Signed in against", 26, MUTED))
    checks = [(470, "Needed for a feature"),
              (570, "Security fixes reviewed"),
              (670, "Acceptance criteria met")]
    for y, s in checks:
        o.append(tick(830, y - 9))
        o.append(text(866, y, s, 29, weight="bold"))
    o.append(text(1030, 850, "The only way into a product.", 26, "#8a6a00", "bold", anchor="middle"))
    o.append(text(1030, 890, "A request that fails goes back", 24, MUTED, style="italic", anchor="middle"))
    o.append(text(1030, 922, "to whoever asked.", 24, MUTED, style="italic", anchor="middle"))
    o.append(arrow(1332, 630, 1386, 630))

    o.append(panel(1400, 192, 540, 868, "#f6f7f9"))
    o.append(badge(1456, 248, 3, "#4a5261"))
    o.append(text(1504, 260, "Approved: ready for use", 34, weight="bold"))
    o += oss_brick(1600, 470, 34, "openssl v3", 27)
    o.append(text(1670, 770, "An approved brick", 30, weight="bold", anchor="middle"))
    o.append(text(1670, 810, "the source, at one fixed version,", 26, MUTED, anchor="middle"))
    o.append(text(1670, 846, "tagged on the OSS Group's mirror", 26, MUTED, anchor="middle"))
    o.append(text(1670, 916, "Each wall takes it from the mirror,", 24, MUTED, style="italic", anchor="middle"))
    o.append(text(1670, 948, "configures it and builds it once.", 24, MUTED, style="italic", anchor="middle"))
    o.append("</svg>")
    open(path, "w").write("\n".join(o))


def chip(x, y, s_, stroke="#8a9099", fill="#ffffff", ink=INK):
    w = 26 + len(s_) * 13.2
    return ('<rect x="%.0f" y="%d" width="%.0f" height="44" rx="10" fill="%s" stroke="%s" stroke-width="2.5"/>'
            % (x - w / 2, y, w, fill, stroke) + text(x, y + 30, s_, 22, ink, "bold", anchor="middle"))


def clock(path):
    o = list(HEAD)
    o.append(scope(0))
    o.append(text(80, 95, "Each wall picks its open source on its own clock", 52, weight="bold"))
    o.append(text(80, 145, "The build tools have releases of their own. "
                           "They do not decide which open-source versions a product ships.", 26, MUTED))
    o.append(panel(60, 192, 1880, 868, "#f6f7f9"))
    x0, x1 = 520, 1860

    ya = 300
    o.append(text(110, ya - 2, "Build tools", 28, MUTED, "bold"))
    o.append(text(110, ya + 30, "their clock", 23, MUTED, style="italic"))
    o.append('<path d="M%d,%d L%d,%d" stroke="%s" stroke-width="4" stroke-dasharray="14 10" '
             'marker-end="url(#a)" fill="none"/>' % (x0, ya, x1, ya, GREY))
    for x in (860, 1330, 1750):
        o.append('<path d="M%d,%d l16,16 l-16,16 l-16,-16 z" fill="#ffffff" stroke="%s" stroke-width="3"/>'
                 % (x, ya - 16, GREY))
        o.append(text(x, ya - 30, "tools release", 21, MUTED, anchor="middle"))
        o.append('<path d="M%d,%d L%d,%d" stroke="#c9d1dc" stroke-width="3" stroke-dasharray="4 8"/>'
                 % (x, ya + 22, x, 790))

    def row(y, name, col, marks):
        o.append(text(110, y - 2, name, 30, col, "bold"))
        o.append(text(110, y + 32, "its own clock", 23, col, style="italic"))
        o.append('<path d="M%d,%d L%d,%d" stroke="%s" stroke-width="6" marker-end="url(#a)" fill="none"/>'
                 % (x0, y, x1, y, col))
        for x, lab, pick, kind in marks:
            if kind == "fix":
                o.append('<circle cx="%d" cy="%d" r="15" fill="#ffffff" stroke="#c98a00" stroke-width="5"/>' % (x, y))
                o.append(text(x, y + 52, lab, 23, "#8a6a00", "bold", anchor="middle"))
                o.append(chip(x, y - 78, pick, "#c98a00", "#fdf7e6", "#8a6a00"))
            else:
                o.append('<circle cx="%d" cy="%d" r="13" fill="%s"/>' % (x, y, col))
                o.append(text(x, y + 52, lab, 25, INK, "bold", anchor="middle"))
                o.append(chip(x, y - 78, pick))

    row(500, "Middleware wall", "#1857a8", [(640, "wall v6", "openssl v1", "rel"),
                                            (1100, "wall v7", "openssl v3", "rel"),
                                            (1560, "wall v8", "openssl v3", "rel")])
    row(720, "Vendor wall", "#1f7a45", [(700, "wall v3", "openssl v1", "rel"),
                                        (1450, "security fix", "openssl v1, patched", "fix")])
    o.append(text(1075, 822, "no other change: this wall keeps what it picked", 23, "#1f7a45",
                  style="italic", anchor="middle"))

    o.append('<rect x="110" y="850" width="1780" height="170" rx="18" fill="#fdf7e6" stroke="#c98a00" '
             'stroke-width="2"/>')
    o.append(text(150, 905, "The supported set holds both versions", 28, INK, "bold"))
    o.append(text(150, 945, "An old version is kept, with security fixes, while a wall in a", 23, MUTED))
    o.append(text(150, 977, "shipping product uses it. When the product is retired, it goes.", 23, MUTED))
    o += oss_brick(1040, 880, 20, "openssl v1", 16)
    o += oss_brick(1260, 880, 20, "openssl v3", 16)
    o.append(text(1470, 899, "Shared libraries are the exception:", 23, MUTED, style="italic"))
    o.append(text(1470, 931, "they live in the VSI and take a", 23, MUTED, style="italic"))
    o.append(text(1470, 963, "major change only at a new", 23, MUTED, style="italic"))
    o.append(text(1470, 995, "generation.", 23, MUTED, style="italic"))
    o.append("</svg>")
    open(path, "w").write("\n".join(o))


def tiers(path):
    o = list(HEAD)
    o.append(scope(2))
    o.append(text(80, 95, "Two sets of open source; only one ships", 52, weight="bold"))
    o.append(text(80, 145, "Engineers can try anything. A product is built only from what the OSS Group "
                           "has signed in.", 26, MUTED))

    o.append(panel(60, 192, 700, 868, "#f6f7f9"))
    o.append(badge(116, 248, 1, "#4a5261"))
    o.append(text(164, 260, "Open set", 34, weight="bold"))
    o.append('<g opacity="0.45">')
    for ox, oy in ((250, 360), (470, 430), (300, 540)):
        o += oss_brick(ox, oy, 24, "", 10)
    o.append('</g>')
    o.append(text(410, 760, "Anything engineers want to try", 30, weight="bold", anchor="middle"))
    o.append(text(410, 802, "no owner, no promise", 26, MUTED, anchor="middle"))
    o.append(text(410, 900, "Never goes into a product.", 26, "#ac1c31", "bold", anchor="middle"))

    o.append(panel(1240, 192, 700, 868, "#fdf7e6"))
    o.append(badge(1296, 248, 2, "#8a6a00"))
    o.append(text(1344, 260, "Supported set", 34, weight="bold"))
    for ox, oy, lab in ((1440, 350, "openssl v3"), (1660, 420, "curl v8"), (1490, 530, "zlib v1")):
        o += oss_brick(ox, oy, 24, lab, 19)
    for i, s_ in enumerate(("An owning team", "Tested", "Security fixes while in use")):
        y = 740 + i * 56
        o.append(tick(1400, y - 9))
        o.append(text(1436, y, s_, 27, weight="bold"))
    o.append(text(1590, 950, "Only these go into a product.", 26, "#8a6a00", "bold", anchor="middle"))

    # between the panels
    o.append('<path d="M764,400 L1232,400" fill="none" stroke="#c98a00" stroke-width="6" '
             'marker-end="url(#g)"/>')
    o.append(text(1000, 372, "signed in through the gate", 25, "#8a6a00", "bold", anchor="middle"))
    o.append('<path d="M1236,630 L772,630" fill="none" stroke="#ac1c31" stroke-width="5" '
             'stroke-dasharray="14 10" marker-end="url(#r)"/>')
    o.append('<circle cx="1000" cy="630" r="26" fill="#ffffff" stroke="#ac1c31" stroke-width="5"/>')
    o.append('<path d="M988,618 l24,24 M1012,618 l-24,24" stroke="#ac1c31" stroke-width="5" '
             'stroke-linecap="round"/>')
    o.append(text(1000, 584, "may not depend on", 25, "#ac1c31", "bold", anchor="middle"))
    o.append(text(1000, 692, "if it needs one, that brick", 22, MUTED, style="italic", anchor="middle"))
    o.append(text(1000, 720, "goes through the gate too", 22, MUTED, style="italic", anchor="middle"))
    o.append(arrow(1236, 880, 772, 880))
    o.append(text(1000, 852, "no wall uses it any more", 25, MUTED, "bold", anchor="middle"))
    o.append("</svg>")
    s_ = "\n".join(o).replace(
        "</defs>",
        '<marker id="g" markerUnits="userSpaceOnUse" markerWidth="30" markerHeight="30" refX="22" refY="15" '
        'orient="auto"><path d="M0,2 L28,15 L0,28 z" fill="#c98a00"/></marker>'
        '<marker id="r" markerUnits="userSpaceOnUse" markerWidth="30" markerHeight="30" refX="22" refY="15" '
        'orient="auto"><path d="M0,2 L28,15 L0,28 z" fill="#ac1c31"/></marker></defs>', 1)
    open(path, "w").write(s_)


if __name__ == "__main__":
    out = sys.argv[1]
    gate(os.path.join(out, "p13-oss-gate.svg"))
    clock(os.path.join(out, "p15-oss-clock.svg"))
    tiers(os.path.join(out, "p16-oss-tiers.svg"))
