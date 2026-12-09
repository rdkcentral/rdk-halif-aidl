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

"""Draw the mock-ups of where vDevice runs, for the vDevice page of the Brick
Model (p42-vdevice-hosts, p43-vdevice-workbench), and the install picture of
the developer guide (p44-developer-install). Writes SVGs into the directory
given; render each at 2000 x 1120."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from p12_mixed_ages import text  # noqa: E402
from p13_p15_oss import HEAD, MUTED, INK, panel  # noqa: E402
from p30_p33_test_strategy import title, write, caption, one_brick  # noqa: E402
from p38_p41_vdevice import tower, X3, LILAC, PALE, BLUE, PURPLE, GREEN  # noqa: E402

WALLS = (("purple", "vD"), ("blue", "v7"), ("red", "v5"))
DARK, EDGE = "#1f2430", "#c9d1dc"


def mono(x, y, s, size, fill):
    return ('<text x="%d" y="%d" font-family="DejaVu Sans Mono, monospace" font-size="%d" fill="%s" '
            'xml:space="preserve">%s</text>' % (x, y, size, fill, s))


def box(x, y, w, h, fill, stroke=EDGE, rx=14, width=2.5, dash=""):
    return ('<rect x="%d" y="%d" width="%d" height="%d" rx="%d" fill="%s" stroke="%s" stroke-width="%s"%s/>'
            % (x, y, w, h, rx, fill, stroke, width, ' stroke-dasharray="%s"' % dash if dash else ""))


def pill(cx, y, s, fill):
    w = 40 + len(s) * 14
    return ('<rect x="%d" y="%d" width="%d" height="40" rx="20" fill="%s"/>' % (cx - w // 2, y, w, fill)
            + text(cx, y + 28, s, 22, "#ffffff", "bold", anchor="middle"))


def vm(o, cx, cy, w, h, u, label):
    """A virtual machine: a dashed box with the vDevice stack inside."""
    o.append(box(cx - w // 2, cy - h // 2, w, h, "#ffffff", PURPLE, dash="10 8"))
    o.append(text(cx, cy - h // 2 + 34, label, 20, PURPLE, "bold", anchor="middle"))
    out, _ = tower(cx - int(1.3 * u), cy + int(1.9 * u), u, WALLS)
    o += out


def hosts(path):
    o = list(HEAD)
    title(o, "Where vDevice runs",
          "It is a Linux box: connect to it, open a terminal, type commands. Only the host changes.")
    cols = (("A developer's x86-64 machine", "Today", GREEN, PALE, "The x86-64 packages",
             ("one virtual machine,", "on the developer's own machine")),
            ("A shared ARM server", "Planned", BLUE, LILAC, "The Arm packages a real device uses",
             ("each developer builds and runs", "a virtual machine of their own")),
            ("An Apple silicon machine", "Planned", BLUE, LILAC, "The same Arm packages",
             ("a local virtual machine;", "faster than a remote one")))
    for n, (x, (name, status, hue, fill, runs, lines)) in enumerate(zip(X3, cols)):
        cx = x + 300
        o.append(panel(x, 192, 600, 760, fill))
        o.append(text(cx, 254, name, 30, weight="bold", anchor="middle"))
        o.append(pill(cx, 276, status, hue))
        o.append(box(x + 50, 344, 500, 420, "#eef1f5", "#8a9099", rx=18, width=3))
        if n == 1:
            for k in range(3):
                vm(o, x + 142 + k * 158, 560, 144, 330, 12, "dev %d" % (k + 1))
        else:
            vm(o, cx, 560, 330, 350, 22, "virtual machine")
        caption(o, cx, 820, runs, *lines, col=INK)
    o.append(text(1000, 1030, "On an ARM host the code under test is the real code: "
                              "the packages that go into a product.", 26, INK, "bold", anchor="middle"))
    write(path, o)


def workbench(path):
    o = list(HEAD)
    title(o, "Working on vDevice",
          "A mock-up: VS Code, as with Android Studio. The set-top box is a pop-up panel, opened when you want it.")
    x, y, w, h = 60, 192, 1880, 760
    o.append(box(x, y, w, h, "#ffffff", "#8a9099", rx=20, width=3))
    o.append('<path d="M%d,%d h%d" stroke="%s" stroke-width="2"/>' % (x, y + 56, w, EDGE))
    for k, col in enumerate(("#e8566b", "#e0aa0e", "#2f9e5b")):
        o.append('<circle cx="%d" cy="%d" r="10" fill="%s"/>' % (x + 36 + k * 32, y + 28, col))
    o.append(text(x + w // 2, y + 37, "VS Code, connected to vDevice over SSH", 24, MUTED, "bold", anchor="middle"))
    split = x + 1090
    o.append('<path d="M%d,%d v%d" stroke="%s" stroke-width="2"/>' % (split, y + 56, h - 56, EDGE))

    o.append(text(x + 36, y + 100, "hdmi_cec.cpp", 24, BLUE, "bold"))
    code = ("ndk::ScopedAStatus HdmiCec::sendMessage(", "        const std::vector&lt;uint8_t&gt;&amp; message,",
            "        SendMessageStatus* status)", "{", "    if (!m_open) {",
            "        return ndk::ScopedAStatus::fromExceptionCode(", "                EX_ILLEGAL_STATE);", "    }",
            "    *status = m_bus.send(message);", "    return ndk::ScopedAStatus::ok();", "}")
    for k, line in enumerate(code):
        o.append(mono(x + 36, y + 146 + k * 30, "%2d  %s" % (k + 41, line), 21, "#3b4350"))

    ty = y + 490
    o.append('<path d="M%d,%d h%d v%d h%d a20,20 0 0 1 -20,-20 z" fill="%s"/>'
             % (x + 2, ty, split - x - 3, h - 490 - 2, -(split - x - 23), DARK))
    o.append(text(x + 36, ty + 38, "Terminal on the vDevice", 21, "#9aa5b5", "bold"))
    term = (("vdevice:~# opkg install hdmi-cec_1.4.1-r0.ipk", "#e6e9ee"),
            ("Installing hdmi-cec (1.4.1-r0) on root", "#9aa5b5"),
            ("vdevice:~# opkg install hdmi-cec-tests_1.4.1-r0.ipk", "#e6e9ee"),
            ("vdevice:~# hdmi-cec-tests", "#e6e9ee"),
            ("42 tests run, 42 passed", "#6cc891"))
    for k, (line, col) in enumerate(term):
        o.append(mono(x + 36, ty + 84 + k * 34, line, 21, col))

    px = split + 40
    o.append(text(px, y + 100, "Base kernel image", 24, PURPLE, "bold"))
    picks = (("vDevice, for RDK release", "", True),
             ("From my build folder", "your own build", False))
    for k, (name, note, on) in enumerate(picks):
        by = y + 120 + k * 66
        o.append(box(px, by, 710, 56, LILAC if on else "#ffffff", PURPLE if on else EDGE, rx=10))
        o.append('<circle cx="%d" cy="%d" r="11" fill="#ffffff" stroke="%s" stroke-width="3"/>'
                 % (px + 30, by + 28, PURPLE if on else "#8a9099"))
        if on:
            o.append('<circle cx="%d" cy="%d" r="5" fill="%s"/>' % (px + 30, by + 28, PURPLE))
        o.append(text(px + 56, by + 36, name, 22, INK, "bold" if on else "normal"))
        if on:
            o.append(box(px + 400, by + 9, 290, 38, "#ffffff", PURPLE, rx=8, width=2))
            o.append(text(px + 416, by + 35, "current (default)", 20, INK))
            o.append('<path d="M%d,%d l16,0 l-8,10 z" fill="%s"/>' % (px + 660, by + 23, PURPLE))
        else:
            o.append(text(px + 690, by + 36, note, 19, MUTED, anchor="end"))
    o.append(text(px, y + 290, "Walls", 23, MUTED))
    o.append(text(px + 130, y + 290, "vendor vDevice, middleware v7, app v5", 23, INK, "bold"))

    # The STB panel: a pop-up window floating over the editor.
    wx, wy, ww, wh = 1030, 520, 880, 410
    o.append('<rect x="%d" y="%d" width="%d" height="%d" rx="16" fill="#000000" opacity="0.18"/>'
             % (wx + 10, wy + 12, ww, wh))
    o.append(box(wx, wy, ww, wh, "#ffffff", PURPLE, rx=16, width=3))
    o.append('<path d="M%d,%d h%d" stroke="%s" stroke-width="2"/>' % (wx, wy + 50, ww, EDGE))
    o.append(text(wx + 24, wy + 34, "STB panel: vDevice", 23, PURPLE, "bold"))
    o.append(text(wx + ww - 24, wy + 34, "pop-up", 20, MUTED, anchor="end"))
    sx, sy = wx + 24, wy + 70
    o.append(box(sx, sy, 590, 316, DARK, "#11151d", rx=12))
    o.append(text(sx + 30, sy + 58, "Home", 32, "#ffffff", "bold"))
    for k, col in enumerate(("#4a8fe6", "#e8566b", "#4fb878", "#e0aa0e")):
        o.append('<rect x="%d" y="%d" width="118" height="110" rx="10" fill="%s"/>'
                 % (sx + 30 + k * 134, sy + 90, col))
    o.append(text(sx + 30, sy + 250, "what the customer would see", 20, "#9aa5b5"))
    o.append(text(sx + 30, sy + 280, "on the screen", 20, "#9aa5b5"))
    rx_, ry_ = wx + 650, wy + 70
    o.append(box(rx_, ry_, 206, 316, "#eef1f5", "#8a9099", rx=24))
    o.append(text(rx_ + 103, ry_ + 34, "remote", 19, MUTED, anchor="middle"))
    o.append('<circle cx="%d" cy="%d" r="18" fill="#e8566b"/>' % (rx_ + 103, ry_ + 70))
    o.append('<circle cx="%d" cy="%d" r="62" fill="#ffffff" stroke="#8a9099" stroke-width="2.5"/>'
             % (rx_ + 103, ry_ + 170))
    o.append('<circle cx="%d" cy="%d" r="24" fill="%s"/>' % (rx_ + 103, ry_ + 170, PURPLE))
    o.append(text(rx_ + 103, ry_ + 177, "OK", 18, "#ffffff", "bold", anchor="middle"))
    for k, lab in enumerate(("back", "home")):
        o.append(box(rx_ + 22 + k * 86, ry_ + 256, 76, 38, "#ffffff", "#8a9099", rx=19, width=2))
        o.append(text(rx_ + 60 + k * 86, ry_ + 282, lab, 18, INK, anchor="middle"))
    o.append(text(1000, 1030, "The same panel whether the vDevice is local or remote. "
                              "A local one is faster.", 26, INK, "bold", anchor="middle"))
    write(path, o)


def dev_feed(path):
    o = list(HEAD)
    title(o, "Your changed brick, on to the target",
          "You pull from the target, or push from the build host. Each arrow starts where the command is typed.")
    o.append(panel(60, 192, 760, 760, PALE))
    o.append(text(100, 254, "Build host", 32, weight="bold"))
    o.append(text(100, 292, "allocated to you: you edit and build here, by hand", 23, MUTED))
    hosts_ = (("A local machine", "the machine you work at"),
              ("A network machine", "a machine you log in to over the network"),
              ("A virtual machine", "a build machine of your own"))
    for k, (head_, sub) in enumerate(hosts_):
        y = 330 + k * 120
        o.append(box(100, y, 680, 96, "#ffffff"))
        o.append(text(128, y + 42, head_, 25, INK, "bold"))
        o.append(text(128, y + 74, sub, 21, MUTED))
    steps = ("1. Clone the code", "2. Local build: packages land in one folder", "3. Index the folder and serve it")
    for k, line in enumerate(steps):
        o.append(text(100, 740 + k * 44, line, 25, INK, "bold" if k == 2 else "normal"))
    o += one_brick(1000, 400, 24, "my brick", 19, col="yellow")
    for y, hue, head_, sub, left in ((540, BLUE, "Pull, from the target", "typed on the target: it fetches the brick", True),
                                     (700, PURPLE, "Push, from the host", "typed on the host: it copies and installs", False)):
        if left:
            o.append('<path d="M854,%d H1164" stroke="%s" stroke-width="6"/>' % (y, hue))
            o.append('<path d="M854,%d l-34,18 l34,18 z" fill="%s"/>' % (y - 18, hue))
        else:
            o.append('<path d="M840,%d H1150" stroke="%s" stroke-width="6"/>' % (y, hue))
            o.append('<path d="M1150,%d l34,18 l-34,18 z" fill="%s"/>' % (y - 18, hue))
        o.append(text(1000, y + 44, head_, 26, hue, "bold", anchor="middle"))
        o.append(text(1000, y + 76, sub, 17, MUTED, anchor="middle"))
    o.append(panel(1180, 192, 760, 760, PALE))
    o.append(text(1220, 254, "Target", 32, weight="bold"))
    o.append(text(1220, 292, "a real device or a vDevice; the steps are the same", 23, MUTED))
    out, _ = tower(1500, 520, 26, (("green", "v3"), ("blue", "v7"), ("red", "v5")))
    o += out
    o.append(box(1220, 700, 680, 210, DARK, "#11151d", rx=12))
    for k, (line, col) in enumerate((("target:~# opkg update", "#e6e9ee"),
                                     ("target:~# opkg install hdmi-cec", "#e6e9ee"),
                                     ("Installing hdmi-cec (1.4.1-r0) on root", "#9aa5b5"),
                                     ("4. Install, then restart what you changed", "#6cc891"))):
        o.append(mono(1250, 752 + k * 42, line, 22, col))
    o.append(text(1000, 1030, "Your changed brick carries no gate result: "
                              "it is for development, never for a wall.", 26, INK, "bold", anchor="middle"))
    write(path, o)


if __name__ == "__main__":
    out = sys.argv[1]
    hosts(os.path.join(out, "p42-vdevice-hosts.svg"))
    workbench(os.path.join(out, "p43-vdevice-workbench.svg"))
    dev_feed(os.path.join(out, "p44-developer-install.svg"))
