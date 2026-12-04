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

"""Draw p12-mixed-ages for the Brick Model whitepaper: walls built at
different times, assembled into one product. Writes an SVG; render with
rsvg-convert -w 2000."""
import math
import sys

C30, S30 = math.cos(math.radians(30)), 0.5
FONT = "DejaVu Sans, Verdana, sans-serif"

# colour = (top, left face, right face, edge, stud top)
COL = {
    "green": ("#4fb878", "#2f9e5b", "#237a46", "#1c6238", "#6cc891"),
    "blue": ("#4a8fe6", "#1f6fd6", "#1857a8", "#134587", "#6ea6ee"),
    "red": ("#e8566b", "#d9253f", "#ac1c31", "#8a1627", "#ee7787"),
    "grey": ("#c3c8cf", "#a9aeb6", "#8a9099", "#6f757e", "#d3d7dc"),
}
INK = {"green": "#1f7a45", "blue": "#1857a8", "red": "#ac1c31"}


class Iso:
    def __init__(self, ox, oy, u):
        self.ox, self.oy, self.u = ox, oy, u
        self.out = []

    def p(self, x, y, z):
        return (self.ox + (x - y) * C30 * self.u,
                self.oy + (x + y) * S30 * self.u - z * self.u)

    def poly(self, pts, fill, edge):
        d = " ".join("%.1f,%.1f" % q for q in pts)
        self.out.append('<polygon points="%s" fill="%s" stroke="%s" '
                        'stroke-width="1.6" stroke-linejoin="round"/>' % (d, fill, edge))

    def stud(self, cx, cy, z, col):
        top, left, right, edge, stop = COL[col]
        r, h = 0.3, 0.17
        sx, sy = self.p(cx, cy, z)
        rx, ry = r * self.u * 1.2247, r * self.u * 0.7071
        hh = h * self.u
        self.out.append(
            '<path d="M%.1f,%.1f v%.1f a%.1f,%.1f 0 0 0 %.1f,0 v%.1f z" fill="%s" '
            'stroke="%s" stroke-width="1.2"/>' % (sx - rx, sy - hh, hh, rx, ry, 2 * rx, -hh, left, edge))
        self.out.append('<ellipse cx="%.1f" cy="%.1f" rx="%.1f" ry="%.1f" fill="%s" '
                        'stroke="%s" stroke-width="1.2"/>' % (sx, sy - hh, rx, ry, stop, edge))

    def brick(self, x, y, z, w, d, h, col, studs=True):
        top, left, right, edge, _ = COL[col]
        P = self.p
        self.poly([P(x, y + d, z), P(x + w, y + d, z), P(x + w, y + d, z + h), P(x, y + d, z + h)], left, edge)
        self.poly([P(x + w, y, z), P(x + w, y + d, z), P(x + w, y + d, z + h), P(x + w, y, z + h)], right, edge)
        self.poly([P(x, y, z + h), P(x + w, y, z + h), P(x + w, y + d, z + h), P(x, y + d, z + h)], top, edge)
        if studs:
            for i in range(int(w)):
                for j in range(int(d)):
                    self.stud(x + i + 0.5, y + j + 0.5, z + h, col)

    def face_text(self, x, y, z, s, size):
        """Text lying on the long (y = max) face, baseline at (x, y, z)."""
        ex, ey = self.p(x, y, z)
        self.out.append(
            '<text transform="matrix(%.4f,%.4f,0,1,%.1f,%.1f)" font-family="%s" font-size="%d" '
            'font-weight="bold" fill="#ffffff" stroke="#1f2328" stroke-width="1.2" '
            'paint-order="stroke">%s</text>' % (C30, S30, ex, ey, FONT, size, s))

    def wall(self, x, y, z, col, label, size):
        """A wall: two courses of bricks, 6 long, 2 deep."""
        h = 1.0
        self.brick(x, y, z, 3, 2, h, col)
        self.brick(x + 3, y, z, 3, 2, h, col)
        self.brick(x, y, z + h, 2, 2, h, col)
        self.brick(x + 2, y, z + h, 4, 2, h, col)
        self.face_text(x + 0.35, y + 2, z + 0.45, label, size)
        return z + 2 * h

    def plate(self, x, y, z, w, d):
        self.brick(x, y, z, w, d, 0.35, "grey")
        return z + 0.35


def text(x, y, s, size, fill="#1f2328", weight="normal", style="normal", anchor="start"):
    return ('<text x="%d" y="%d" font-family="%s" font-size="%d" font-weight="%s" font-style="%s" '
            'fill="%s" text-anchor="%s">%s</text>' % (x, y, FONT, size, weight, style, fill, anchor, s))


def badge(x, y, n, fill):
    return ('<circle cx="%d" cy="%d" r="30" fill="%s"/>' % (x, y, fill)
            + text(x, y + 10, str(n), 28, "#ffffff", "bold", anchor="middle"))


def main(path):
    W, H = 2000, 1120
    o = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (W, H, W, H),
         '<rect width="100%" height="100%" fill="#ffffff"/>',
         '<defs><marker id="a" markerUnits="userSpaceOnUse" markerWidth="30" markerHeight="30" '
         'refX="22" refY="15" orient="auto"><path d="M0,2 L28,15 L0,28 z" fill="#8f96a1"/></marker></defs>']
    o.append(text(80, 95, "Walls of different ages build one product", 52, weight="bold"))
    o.append(text(80, 145, "Image assembly packs finished walls together. "
                           "It does not matter when, or with which build tools, each was made.", 26, "#5b6472"))

    # panel 1
    o.append('<rect x="60" y="192" width="1000" height="868" rx="28" fill="#f1f5fc" stroke="#c9d1dc" stroke-width="2"/>')
    o.append(badge(116, 248, 1, "#1a5fc0"))
    o.append(text(164, 260, "Built at different times", 34, weight="bold"))
    rows = [
        ("red", "v5", 400, "Application wall v5", "built this week", "current build tools"),
        ("blue", "v7", 640, "Middleware wall v7", "built last quarter", "current build tools"),
        ("green", "v3", 880, "Vendor wall v3", "built last year", "an older release of the build tools (Yocto)"),
    ]
    for col, lab, cy, name, when, tools in rows:
        g = Iso(250, cy - 55, 26)
        g.wall(0, 0, 0, col, lab, 30)
        o += g.out
        o.append(text(470, cy - 12, name, 30, INK[col], "bold"))
        o.append(text(470, cy + 26, when, 26, "#5b6472"))
        o.append(text(470, cy + 60, tools, 24, "#5b6472", style="italic"))

    # arrows panel 1 -> panel 2
    for cy in (400, 640, 880):
        o.append('<path d="M1064,%d C1135,%d 1135,640 1204,640" fill="none" stroke="#8f96a1" '
                 'stroke-width="5" marker-end="url(#a)"/>' % (cy, cy))
    o.append(text(1135, 318, "packed,", 22, "#5b6472", "bold", anchor="middle"))
    o.append(text(1135, 346, "not rebuilt", 22, "#5b6472", "bold", anchor="middle"))

    # panel 2
    o.append('<rect x="1210" y="192" width="730" height="868" rx="28" fill="#f6f7f9" stroke="#c9d1dc" stroke-width="2"/>')
    o.append(badge(1266, 248, 2, "#8a6a00"))
    o.append(text(1314, 260, "Assembled today, unchanged", 34, weight="bold"))
    g = Iso(1530, 590, 34)
    z = g.plate(-1, -1, 0, 8, 4)
    z = g.wall(0, 0, z, "green", "v3", 38)
    z = g.wall(0, 0, z, "blue", "v7", 38)
    g.wall(0, 0, z, "red", "v5", 38)
    o += g.out
    o.append(text(1575, 860, "One product image", 30, weight="bold", anchor="middle"))
    o.append(text(1575, 898, "every wall exactly as it was tested", 26, "#5b6472", anchor="middle"))
    o.append(text(1575, 990, "Holds within one generation. A major VSI change", 23, "#5b6472", style="italic", anchor="middle"))
    o.append(text(1575, 1022, "(RDK9 to RDK10) rebuilds every wall.", 23, "#5b6472", style="italic", anchor="middle"))
    o.append("</svg>")
    open(path, "w").write("\n".join(o))


if __name__ == "__main__":
    main(sys.argv[1])
