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

"""Draw p34-discovery for the Brick Model whitepaper: one middleware wall finds
what each vendor wall offers. Writes an SVG into the directory given; render it
at 2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import Iso, C30, text  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, GREY, panel, tick  # noqa: E402
from p30_p33_test_strategy import title, write  # noqa: E402

GREEN, BLUE, GOLD = "#1f7a45", "#1857a8", "#8a6a00"


def course(g, z, col, label, size, first=None):
    """One wall, two courses; first recolours the feature brick of the top course."""
    g.brick(0, 0, z, 3, 2, 1.0, col)
    g.brick(3, 0, z, 3, 2, 1.0, col)
    g.brick(0, 0, z + 1.0, 2, 2, 1.0, first or col)
    g.brick(2, 0, z + 1.0, 4, 2, 1.0, col)
    g.face_text(0.35, 2, z + 0.45, label, size)
    return z + 2.0


def product(cx, cy, u, vendor, offers):
    """Middleware v7 on a vendor wall; offers says whether the vendor wall has the feature."""
    g = Iso(cx - 2 * C30 * u, cy + 0.6 * u, u)
    z = g.plate(-1, -1, 0, 8, 4)
    z = course(g, z, "green", vendor, int(u * 0.62), "yellow" if offers else None)
    top = course(g, z, "blue", "middleware v7", int(u * 0.62), "yellow" if offers else "grey")
    return g.out, g.p(1, 1, top), g.p(0, 2, z - 0.5)


def side(o, x, vendor, offers, answer, result, col):
    o.append(panel(x, 192, 900, 760, "#fdf7e6" if offers else "#f6f7f9"))
    o.append(text(x + 40, 254, "Middleware v7 on " + vendor, 32, weight="bold"))
    out, feature, low = product(x + 215, 590, 30, vendor.replace(" wall", ""), offers)
    o += out
    fx, fy = feature
    if offers:
        o.append(tick(int(fx), int(fy) - 60))
    else:
        o.append('<circle cx="%d" cy="%d" r="17" fill="%s"/><path d="M%d,%d h16" stroke="#ffffff" '
                 'stroke-width="4.5" stroke-linecap="round"/>' % (fx, fy - 60, GREY, fx - 8, fy - 60))
    tx = x + 440
    rows = (("1. The middleware asks", BLUE, ("Which version are you,", "and what do you support?")),
            ("2. The vendor wall answers", GREEN, answer),
            ("3. The middleware decides", col, result))
    for n, (head, hue, lines) in enumerate(rows):
        y = 350 + n * 190
        o.append(text(tx, y, head, 26, hue, "bold"))
        for m, s in enumerate(lines):
            o.append(text(tx, y + 40 + m * 32, s, 23, MUTED))


def discovery(path):
    o = list(HEAD)
    title(o, "One middleware finds what each vendor wall offers",
          "The same middleware release asks the HAL what is there, and switches on only what it finds.")
    side(o, 60, "vendor wall v3", False, ("HDMI output, interface v1:", "no low-latency mode"),
         ("The feature stays off.", "Everything else works as before."), INK)
    side(o, 1040, "vendor wall v4", True, ("HDMI output, interface v2:", "low-latency mode supported"),
         ("The feature is switched on.", "No new middleware release."), GOLD)
    o.append('<rect x="872" y="852" width="256" height="64" rx="32" fill="#ffffff" stroke="%s" '
             'stroke-width="2.5"/>' % BLUE)
    o.append(text(1000, 894, "same middleware", 25, BLUE, "bold", anchor="middle"))
    o.append(text(1000, 1030, "A vendor adds a feature in a newer wall; the middleware "
                              "already in the field can use it there, and leaves it off elsewhere.",
                  26, INK, "bold", anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    discovery(os.path.join(sys.argv[1], "p34-discovery.svg"))
