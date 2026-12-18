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

"""Draw Brick Model pictures from a YAML file, in the style of the other
scripts here, using their helpers.

    brickdraw.py pictures.yaml OUTDIR [--png]

Writes OUTDIR/<name>.svg for every picture in the file; --png also writes
OUTDIR/<name>.png at 2000 px wide with rsvg-convert. The YAML format is in
brickdraw.md beside this script.
"""
import html
import os
import subprocess
import sys

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import Iso, C30, S30, COL, FONT, text, badge  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel, tick, arrow, person  # noqa: E402
from p17_p19_oss_deep_dive import ghost  # noqa: E402  (also adds orange, teal, purple, yellow, tan)
from p30_p33_test_strategy import title, write, caption, one_brick, lone_plate, sheet  # noqa: E402
from p38_p41_vdevice import LILAC, PALE, CREAM, PURPLE, GOLD, GREEN, BLUE, RED  # noqa: E402
from p42_p43_vdevice_hosts import box  # noqa: E402
from p47_p54_developer_guide import tower  # noqa: E402

# one more brick colour: the darker gold of a legacy column
COL.setdefault("gold", ("#d9ab3a", "#b8870c", "#8f6a08", "#6e5206", "#e2bd62"))

FILLS = {"pale": PALE, "lilac": LILAC, "cream": CREAM, "blue": "#f1f5fc", "white": "#ffffff"}
INKS = {"purple": PURPLE, "gold": GOLD, "green": GREEN, "blue": BLUE, "red": RED, "ink": INK, "muted": MUTED}
LEFT, RIGHT, GAP, TOP = 60, 1940, 36, 192


def colour(name, table):
    return table.get(name, name)


# --- things that sit in a panel: each returns (svg lines, height used) ----------------------

def draw_brick(it, cx, y, w):
    u = it.get("size", min(26, w // 17))
    plate = it.get("plate")
    h = int(3.6 * u) + (int(plate * u) + int(0.4 * u) if plate is not None else 0)
    cy = y + h - int(1.6 * u)
    return one_brick(cx, cy, u, it.get("label", ""), it.get("font", int(u * 0.72)),
                     it.get("colour", "yellow"), plate), h


def draw_plate(it, cx, y, w):
    u = it.get("size", min(26, w // 17))
    h = int(2.2 * u)
    return lone_plate(cx, y + h - int(0.6 * u), u, it.get("opacity", 1.0)), h


def draw_bricks(it, cx, y, w):
    """A row of bricks side by side, each {label, colour}."""
    row = it["row"]
    u = it.get("size", min(18, w // (9 * len(row) + 2)))
    step = int(9.2 * u)
    x0 = cx - step * (len(row) - 1) // 2
    out, h = [], int(3.6 * u)
    for n, b in enumerate(row):
        out += one_brick(x0 + n * step, y + h - int(1.6 * u), u, b.get("label", ""),
                         b.get("font", int(u * 0.8)), b.get("colour", "grey"))
    return out, h


def draw_stack(it, cx, y, w):
    u = it.get("size", min(30, w // 14))
    walls = [tuple(x) for x in it.get("walls", [["green", "vendor"], ["blue", "middleware"]])]
    hot = {tuple(b) for b in it.get("hot", [])}
    h = int((2.2 * len(walls) + 4.2) * u)
    out = tower(cx, y + h - int(2.6 * u), u, walls, (lambda a, b, c: "yellow" if (a, b, c) in hot else None),
                it.get("lid"))
    return out, h


def draw_sheet(it, cx, y, w):
    rows = [tuple(r) for r in it.get("rows", [])]
    sw = min(it.get("width", w - 60), w - 40)
    h = 76 + 38 * len(rows)
    return sheet(cx - sw // 2, y, sw, h, it.get("head", ""), rows, colour(it.get("colour", "purple"), INKS)), h + 10


def draw_box(it, cx, y, w):
    """A plain labelled box: a tool or a service, not a brick."""
    lines = it.get("lines", [])
    bw = min(it.get("width", w - 80), w - 40)
    h = it.get("height", 40 + 40 * len(lines))
    ink = colour(it.get("colour", "purple"), INKS)
    out = [box(cx - bw // 2, y, bw, h, "#ffffff", ink, width=3, dash="10 8" if it.get("planned") else "")]
    for n, s in enumerate(lines):
        first = (30 if w > 380 else 24) if n == 0 else (24 if w > 380 else 20)
        out.append(text(cx, y + 48 + n * 40, s, first, ink if n == 0 else MUTED,
                        "bold" if n == 0 else "normal", anchor="middle"))
    return out, h


def draw_people(it, cx, y, w):
    narrow = w < 380
    big, small, step = (22, 18, 80) if narrow else (26, 21, 92)
    out = []
    x = cx - (w - (50 if narrow else 80)) // 2
    for n, p in enumerate(it["who"]):
        py = y + n * step
        out.append('<g opacity="0.55">' if p.get("planned") else "<g>")
        out.append(person(x + 24, py + 16, colour(p.get("colour", "blue"), INKS)))
        out.append("</g>")
        out.append(text(x + 66, py + 30, p["name"], big, INK, "bold"))
        if p.get("note"):
            out.append(text(x + 66, py + 58, p["note"], small, MUTED))
    return out, step * len(it["who"])


def draw_text(it, cx, y, w):
    lines = it["lines"]
    out = [text(cx, y + 30 + n * 34, s, it.get("font", 24), colour(it.get("colour", "muted"), INKS),
                it.get("weight", "normal"), anchor="middle") for n, s in enumerate(lines)]
    return out, 34 * len(lines) + 10


def draw_gap(it, cx, y, w):
    return [], it.get("height", 30)


DRAW = {"brick": draw_brick, "plate": draw_plate, "bricks": draw_bricks, "stack": draw_stack,
        "sheet": draw_sheet, "box": draw_box, "people": draw_people, "text": draw_text, "gap": draw_gap}


# --- a picture: title, panels left to right, optional footer ---------------------------------

def picture(spec, outdir):
    o = list(HEAD)
    title(o, spec["title"], spec.get("subtitle", ""))
    panels = spec["panels"]
    n = len(panels)
    flow = spec.get("flow", True)
    widths = spec.get("widths") or [1] * n
    room = RIGHT - LEFT - GAP * (n - 1)
    footer = spec.get("footer")
    height = spec.get("height", 760 if footer else 868)
    x = LEFT
    for i, p in enumerate(panels):
        w = int(room * widths[i] / sum(widths))
        o.append(panel(x, TOP, w, height, colour(p.get("fill", "pale"), FILLS)))
        if p.get("planned"):
            o.append(box(x, TOP, w, height, "none", "#8f96a1", rx=28, width=3, dash="14 10"))
        o.append(badge(x + 56, TOP + 56, p.get("number", i + 1), colour(p.get("badge", "purple"), INKS)))
        o.append(text(x + 104, TOP + 68, p["head"], p.get("head_size", 32 if w > 380 else 27), weight="bold"))
        if p.get("tick"):
            o.append(tick(x + w - 50, TOP + 56))
        cx = x + w // 2
        # the panel's things, stacked and centred between the heading and the caption
        drawn = [DRAW[it["kind"]](it, cx, 0, w) for it in p.get("show", [])]
        used = sum(h for _, h in drawn) + 24 * max(len(drawn) - 1, 0)
        cap = p.get("caption")
        cap_top = TOP + height - (60 + 32 * len(cap.get("lines", []))) - 40 if cap else TOP + height - 30
        y = TOP + 110 + max(0, (cap_top - TOP - 140 - used) // 2)
        for it in p.get("show", []):
            out, h = DRAW[it["kind"]](it, cx, y, w)
            o += out
            y += h + 24
        if cap:
            caption(o, cx, cap_top + 30, cap["head"], *cap.get("lines", []))
        if flow and i < n - 1:
            mid = TOP + height // 2
            o.append(arrow(x + w + 2, mid, x + w + GAP - 2, mid))
        x += w + GAP
    if footer:
        o.append(text(1000, TOP + height + 70, footer, 26, INK, "bold", anchor="middle"))
    svg = os.path.join(outdir, spec["name"] + ".svg")
    write(svg, o)
    return svg


# --- a canvas: things placed at absolute positions, for pictures that are not panels in a row --

def fillcol(name):
    """A fill by name: a panel fill first, else as hexcol."""
    return FILLS[name] if name in FILLS else hexcol(name)


def hexcol(name):
    """A colour by name (the inks, the fills, a brick colour) or as #rrggbb."""
    if name in INKS:
        return INKS[name]
    if name in FILLS:
        return FILLS[name]
    if name in COL:
        return COL[name][1]
    return name


class Canvas:
    def __init__(self, w, h):
        self.w, self.h, self.o, self.marks = w, h, [], {}

    def mark(self, col):
        """An arrow head in this colour, made once."""
        col = hexcol(col)
        if col not in self.marks:
            self.marks[col] = "m%d" % len(self.marks)
        return self.marks[col]

    def svg(self):
        defs = "".join('<marker id="%s" markerUnits="userSpaceOnUse" markerWidth="30" markerHeight="30" '
                       'refX="22" refY="15" orient="auto"><path d="M0,2 L28,15 L0,28 z" fill="%s"/></marker>'
                       '<marker id="%sb" markerUnits="userSpaceOnUse" markerWidth="30" markerHeight="30" '
                       'refX="6" refY="15" orient="auto"><path d="M28,2 L0,15 L28,28 z" fill="%s"/></marker>'
                       % (i, c, i, c) for c, i in self.marks.items())
        return ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">'
                % (self.w, self.h, self.w, self.h),
                '<rect width="100%" height="100%" fill="#ffffff"/>', "<defs>%s</defs>" % defs] + self.o + ["</svg>"]


def lines_of(it):
    v = it.get("lines", it.get("s", ""))
    return v if isinstance(v, list) else [v]


def c_text(c, it):
    size = it.get("font", 24)
    lead = it.get("leading", int(size * 1.32))
    if it.get("rotate"):
        c.o.append('<g transform="rotate(%s,%s,%s)">' % (it["rotate"], it["x"], it["y"]))
    for n, s in enumerate(lines_of(it)):
        c.o.append(text(it["x"], it["y"] + n * lead, s, size, hexcol(it.get("colour", "ink")),
                        it.get("weight", "normal"), it.get("style", "normal"), it.get("anchor", "start")))
    if it.get("rotate"):
        c.o.append("</g>")


def c_rect(c, it):
    dash = it.get("dash")
    c.o.append('<rect x="%s" y="%s" width="%s" height="%s" rx="%s" fill="%s" stroke="%s" stroke-width="%s"%s%s/>'
               % (it["x"], it["y"], it["w"], it["h"], it.get("rx", 14), fillcol(it.get("fill", "none")),
                  hexcol(it.get("stroke", "#c9d1dc")), it.get("width", 2),
                  ' stroke-dasharray="%s"' % dash if dash else "",
                  ' opacity="%s"' % it["opacity"] if "opacity" in it else ""))


def c_panel(c, it):
    """A rounded panel; optional badge and heading at its top left, and lines under the heading."""
    x, y = it["x"], it["y"]
    c_rect(c, dict(it, rx=it.get("rx", 28), fill=it.get("fill", "pale")))
    hx = x + it.get("pad", 32)
    if "badge" in it:
        c.o.append(badge(x + 56, y + 56, it["badge"], hexcol(it.get("badge_colour", "purple"))))
        hx = x + 104
    if "head" in it:
        c.o.append(text(hx, y + 68, it["head"], it.get("head_size", 32), hexcol(it.get("head_colour", "ink")),
                        "bold"))
    for n, s in enumerate(it.get("sub", [])):
        c.o.append(text(hx, y + 108 + n * 30, s, it.get("sub_size", 22), MUTED))


def c_badge(c, it):
    r = it.get("r", 30)
    c.o.append('<circle cx="%s" cy="%s" r="%s" fill="%s"/>' % (it["x"], it["y"], r, hexcol(it.get("colour", "purple")))
               + text(it["x"], it["y"] + int(r / 3), str(it["n"]), int(r * 0.93), "#ffffff", "bold",
                      anchor="middle"))


def stroke_attrs(c, it, default="#8f96a1"):
    col = hexcol(it.get("colour", default))
    a = 'fill="%s" stroke="%s" stroke-width="%s"' % (hexcol(it.get("fill", "none")), col, it.get("width", 5))
    if it.get("dash"):
        a += ' stroke-dasharray="%s"' % it["dash"]
    if it.get("arrow"):
        a += ' marker-end="url(#%s)"' % c.mark(col)
    if it.get("arrow_start"):
        a += ' marker-start="url(#%sb)"' % c.mark(col)
    if "opacity" in it:
        a += ' opacity="%s"' % it["opacity"]
    return a + ' stroke-linejoin="round" stroke-linecap="round"'


def c_line(c, it):
    pts = it["points"]
    d = "M" + " L".join("%s,%s" % tuple(p) for p in pts)
    c.o.append('<path d="%s" %s/>' % (d, stroke_attrs(c, it)))


def c_path(c, it):
    c.o.append('<path d="%s" %s/>' % (it["d"], stroke_attrs(c, it)))


def c_circle(c, it):
    c.o.append('<circle cx="%s" cy="%s" r="%s" fill="%s" stroke="%s" stroke-width="%s"/>'
               % (it["x"], it["y"], it.get("r", 6), hexcol(it.get("fill", "#8f96a1")),
                  hexcol(it.get("stroke", "none")), it.get("width", 2)))


def mark_icon(x, y, r, fill, d):
    k = r / 17.0
    return ('<g transform="translate(%s,%s) scale(%.3f)"><circle r="17" fill="%s"/>'
            '<path d="%s" fill="none" stroke="#ffffff" stroke-width="4.5" stroke-linecap="round" '
            'stroke-linejoin="round"/></g>' % (x, y, k, fill, d))


def c_tick(c, it):
    c.o.append(mark_icon(it["x"], it["y"], it.get("r", 17), hexcol(it.get("colour", "#2f9e5b")), "M-9,0 l7,8 l13,-15"))


def c_cross(c, it):
    c.o.append(mark_icon(it["x"], it["y"], it.get("r", 17), hexcol(it.get("colour", "#d9253f")),
                         "M-6,-6 l12,12 M6,-6 l-12,12"))


def c_plus(c, it):
    c.o.append(mark_icon(it["x"], it["y"], it.get("r", 17), hexcol(it.get("colour", "#f0b400")), "M-7,0 h14 M0,-7 v14"))


def c_person(c, it):
    k = it.get("scale", 1.0)
    c.o.append('<g transform="translate(%s,%s) scale(%s)">%s</g>'
               % (it["x"], it["y"], k, person(0, 0, hexcol(it.get("colour", "blue")))))


def c_people(c, it):
    per = it.get("per_row", it["n"])
    for i in range(it["n"]):
        c_person(c, dict(it, x=it["x"] + (i % per) * it.get("dx", 40), y=it["y"] + (i // per) * it.get("dy", 70)))


def c_diamond(c, it):
    x, y, w, h = it["x"], it["y"], it["w"] / 2, it["h"] / 2
    c.o.append('<path d="M%s,%s L%s,%s L%s,%s L%s,%s z" fill="%s" stroke="%s" stroke-width="%s"/>'
               % (x, y - h, x + w, y, x, y + h, x - w, y, hexcol(it.get("fill", "#ffffff")),
                  hexcol(it.get("stroke", "red")), it.get("width", 2.5)))
    c_lines_centred(c, it, x, y)


def c_lines_centred(c, it, cx, cy):
    """head (bold) and sub lines, centred on (cx, cy)."""
    rows = []
    if it.get("head"):
        rows.append((it["head"], it.get("head_size", 24), hexcol(it.get("head_colour", "ink")), "bold"))
    for s in it.get("sub", []):
        rows.append((s, it.get("sub_size", 18), MUTED, "normal"))
    total = sum(r[1] * 1.3 for r in rows)
    y = cy - total / 2
    for s, size, col, weight in rows:
        y += size * 1.3
        c.o.append(text(cx, int(y - size * 0.3), s, size, col, weight, anchor="middle"))


def c_node(c, it):
    """A box with a bold heading and lines under it, all centred."""
    c_rect(c, dict(it, fill=it.get("fill", "#ffffff"), stroke=it.get("stroke", "ink"), width=it.get("width", 3)))
    c_lines_centred(c, it, it["x"] + it["w"] / 2, it["y"] + it["h"] / 2)


def c_legend(c, it):
    step, sw = it.get("step", 40), it.get("swatch", 26)
    for n, (col, s) in enumerate(it["rows"]):
        y = it["y"] + n * step
        c.o.append('<rect x="%s" y="%s" width="%s" height="%s" rx="5" fill="%s"/>'
                   % (it["x"], y - sw + 4, sw, sw, COL[col][1] if col in COL else hexcol(col)))
        c.o.append(text(it["x"] + sw + 18, y, s, it.get("font", 22), hexcol(it.get("colour", "muted"))))


def c_magnifier(c, it):
    x, y, k = it["x"], it["y"], it.get("scale", 1.0)
    c.o.append('<g transform="translate(%s,%s) scale(%s)"><circle r="34" fill="none" stroke="#1f2328" '
               'stroke-width="7"/><path d="M24,24 L58,58" stroke="#1f2328" stroke-width="11" '
               'stroke-linecap="round"/></g>' % (x, y, k))


def iso_face_text(g, at, s, size, face="front", fill="#ffffff", stroke="#1f2328", weight="bold", style="normal"):
    """Text on a brick face: front (y = max), side (x = max) or top."""
    ex, ey = g.p(*at)
    m = {"front": (C30, S30, 0, 1), "side": (C30, -S30, 0, 1), "top": (C30, S30, -C30, S30)}[face]
    sw = ' stroke="%s" stroke-width="1.2" paint-order="stroke"' % stroke if stroke != "none" else ""
    g.out.append('<text transform="matrix(%.4f,%.4f,%.4f,%.4f,%.1f,%.1f)" font-family="%s" font-size="%s" '
                 'font-weight="%s" font-style="%s" fill="%s"%s>%s</text>'
                 % (m + (ex, ey, FONT, size, weight, style, fill, sw, s)))


def c_iso(c, it):
    """Bricks in the isometric style of the other pictures. parts, drawn in order (back first):
    brick [x,y,z,w,d,h], wall [x,y,z], plate [x,y,z,w,d], ghost [x,y,z,w,d,h], label, line, dot."""
    g = Iso(it["x"], it["y"], it.get("u", 26))
    for p in it.get("parts", []):
        col = p.get("colour", "grey")
        if "brick" in p:
            x, y, z, w, d, h = p["brick"]
            if p.get("ghost"):
                ghost(g, x, y, z, w, d, h, col, p.get("label", ""), p.get("size", 0))
            else:
                g.brick(x, y, z, w, d, h, col, p.get("studs", True))
                if p.get("label"):
                    iso_face_text(g, p.get("at", (x + 0.3, y + d, z + 0.28)), p["label"], p.get("size", 20),
                                  p.get("face", "front"))
        elif "wall" in p:
            x, y, z = p["wall"]
            g.wall(x, y, z, col, p.get("label", ""), p.get("size", 24))
        elif "plate" in p:
            x, y, z, w, d = p["plate"]
            g.plate(x, y, z, w, d)
        elif "label" in p:
            iso_face_text(g, p["at"], p["label"], p.get("size", 20), p.get("face", "front"),
                          hexcol(p.get("fill", "#ffffff")), hexcol(p.get("stroke", "#1f2328")),
                          p.get("weight", "bold"), p.get("style", "normal"))
        elif "line" in p:
            a, b = g.p(*p["line"][0]), g.p(*p["line"][1])
            g.out.append('<path d="M%.1f,%.1f L%.1f,%.1f" stroke="%s" stroke-width="%s"%s/>'
                         % (a + b + (hexcol(p.get("colour", "#8f96a1")), p.get("width", 2.5),
                                     ' stroke-dasharray="%s"' % p["dash"] if p.get("dash") else "")))
        elif "dot" in p:
            x, y = g.p(*p["dot"])
            g.out.append('<circle cx="%.1f" cy="%.1f" r="%s" fill="%s"/>'
                         % (x, y, p.get("r", 6), hexcol(p.get("colour", "#8f96a1"))))
    if "opacity" in it:
        c.o += ['<g opacity="%s">' % it["opacity"]] + g.out + ["</g>"]
    else:
        c.o += g.out


def c_group(c, it):
    """Items moved by (dx, dy) and scaled; reuse a drawing with a YAML anchor."""
    fade = ' opacity="%s"' % it["opacity"] if "opacity" in it else ""
    c.o.append('<g transform="translate(%s,%s) scale(%s)"%s>'
               % (it.get("dx", 0), it.get("dy", 0), it.get("scale", 1), fade))
    for sub in it["items"]:
        CANVAS[sub["kind"]](c, sub)
    c.o.append("</g>")


def c_title(c, it):
    c.o.append(text(it.get("x", 80), it.get("y", 95), it["s"], it.get("font", 52), weight="bold"))
    if it.get("sub"):
        c.o.append(text(it.get("x", 80), it.get("y", 95) + 50, it["sub"], it.get("sub_font", 26), MUTED))


CANVAS = {"title": c_title, "text": c_text, "rect": c_rect, "panel": c_panel, "badge": c_badge, "line": c_line,
          "path": c_path, "circle": c_circle, "tick": c_tick, "cross": c_cross, "plus": c_plus,
          "person": c_person, "people": c_people, "diamond": c_diamond, "node": c_node, "legend": c_legend,
          "magnifier": c_magnifier, "iso": c_iso, "group": c_group}


def canvas(spec, outdir):
    w, h = spec.get("size", [2000, 1120])
    c = Canvas(w, h)
    if spec.get("title"):
        c_title(c, {"s": spec["title"], "sub": spec.get("subtitle", ""), "font": spec.get("title_size", 52)})
    for it in spec["items"]:
        CANVAS[it["kind"]](c, it)
    svg = os.path.join(outdir, spec["name"] + ".svg")
    with open(svg, "w") as fh:
        fh.write("\n".join(c.svg()))
    return svg


def escaped(v):
    """The helpers write text into SVG as is: escape &, < and > from the YAML."""
    if isinstance(v, str):
        return html.escape(v, quote=False)
    if isinstance(v, list):
        return [escaped(x) for x in v]
    if isinstance(v, dict):
        return {k: escaped(x) for k, x in v.items()}
    return v


def main(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    spec, outdir = escaped(yaml.safe_load(open(argv[1]))), argv[2]
    os.makedirs(outdir, exist_ok=True)
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else None
    for pic in spec["pictures"]:
        if only and pic["name"] not in only:
            continue
        svg = canvas(pic, outdir) if pic.get("layout") == "canvas" else picture(pic, outdir)
        if "--png" in argv:
            subprocess.run(["rsvg-convert", "-w", str(pic.get("png_width", 2000)), "-o", svg[:-4] + ".png", svg],
                           check=True)
        print(svg)


if __name__ == "__main__":
    main(sys.argv)
