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

"""Tests for vsi/filesystem/current/include/halif_log.h (#1091).

Builds small C and C++ programs against the header with a stand-in
sd_journal_send() that prints each entry's fields, so no libsystemd is
needed. Needs gcc and g++.

Run: python3 -m unittest discover -s tests/scripts
"""

import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
INCLUDE = os.path.join(ROOT, "vsi", "filesystem", "current", "include")

# Stand-in for <systemd/sd-journal.h>, declared as the real one is.
FAKE_HEADER = """
#ifndef FAKE_SD_JOURNAL_H
#define FAKE_SD_JOURNAL_H
#ifdef __cplusplus
extern "C" {
#endif
int sd_journal_send(const char *format, ...) __attribute__((sentinel));
#ifdef __cplusplus
}
#endif
#endif
"""

# Prints one line per entry: the fields joined by '|'. Handles the
# conversions the tests use (%d %s %x).
STUB = r"""
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
int sd_journal_send(const char *format, ...)
{
    va_list ap;
    const char *f = format;
    va_start(ap, format);
    while (f) {
        for (const char *p = f; *p; p++) {
            if (*p != '%') { putchar(*p); continue; }
            p++;
            if (*p == 'd') printf("%d", va_arg(ap, int));
            else if (*p == 'x') printf("%x", va_arg(ap, unsigned));
            else if (*p == 's') fputs(va_arg(ap, const char *), stdout);
            else putchar(*p);
        }
        f = va_arg(ap, const char *);
        if (f) putchar('|');
    }
    va_end(ap);
    putchar('\n');
    return 0;
}
"""

PROGRAM = r"""
#define HALIF_LOG_TAG "TUNER_HAL"
#include "halif_log.h"
static int calls;
static int touch(void) { return ++calls; }
int main(void)
{
    const char *name = "dsp";
    HALIF_LOG_CRIT("crit %d", 1);
    HALIF_LOG_ERR("err");
    HALIF_LOG_WARNING("warn %s", name);
    HALIF_LOG_NOTICE("notice");
    HALIF_LOG_INFO("info %d", touch());
    HALIF_LOG_DEBUG("debug 0x%x", (unsigned)touch());
    printf("calls=%d\n", calls);
    return 0;
}
"""


class HalifLog(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.tmp, "systemd"))
        with open(os.path.join(self.tmp, "systemd", "sd-journal.h"), "w") as f:
            f.write(FAKE_HEADER)
        with open(os.path.join(self.tmp, "stub.c"), "w") as f:
            f.write(STUB)

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def build(self, compiler, source, ext, defines=()):
        src = os.path.join(self.tmp, "main" + ext)
        with open(src, "w") as f:
            f.write(source)
        stub_obj = os.path.join(self.tmp, "stub.o")
        subprocess.run(["gcc", "-c", "-o", stub_obj, os.path.join(self.tmp, "stub.c")], check=True)
        exe = os.path.join(self.tmp, "main")
        cmd = [compiler, "-Wall", "-Wextra", "-Werror", "-I", self.tmp, "-I", INCLUDE]
        cmd += ["-D" + d for d in defines] + ["-o", exe, src, stub_obj]
        return subprocess.run(cmd, capture_output=True, text=True), exe

    def run_program(self, compiler, ext, defines=()):
        if compiler == "g++":
            source = "#include <cstdio>\n" + PROGRAM
        else:
            source = "#include <stdio.h>\n" + PROGRAM
        result, exe = self.build(compiler, source, ext, defines)
        self.assertEqual(result.returncode, 0, result.stderr)
        return subprocess.run([exe], capture_output=True, text=True, check=True).stdout.splitlines()

    def check_production(self, compiler, ext):
        lines = self.run_program(compiler, ext)
        self.assertEqual(lines, [
            "PRIORITY=2|SYSLOG_IDENTIFIER=TUNER_HAL|MESSAGE=crit 1",
            "PRIORITY=3|SYSLOG_IDENTIFIER=TUNER_HAL|MESSAGE=err",
            "PRIORITY=4|SYSLOG_IDENTIFIER=TUNER_HAL|MESSAGE=warn dsp",
            "PRIORITY=5|SYSLOG_IDENTIFIER=TUNER_HAL|MESSAGE=notice",
            "calls=0",
        ])

    def check_engineering(self, compiler, ext):
        lines = self.run_program(compiler, ext, ("ENABLE_LOG_INFO", "ENABLE_LOG_DEBUG"))
        self.assertEqual(lines[4], "PRIORITY=6|SYSLOG_IDENTIFIER=TUNER_HAL|MESSAGE=info 1")
        self.assertRegex(lines[5], r"^PRIORITY=7\|SYSLOG_IDENTIFIER=TUNER_HAL\|MESSAGE=\[main:\d+\] debug 0x2$")
        self.assertEqual(lines[6], "calls=2")

    def test_c_production_logs_notice_and_above_and_skips_info_debug(self):
        self.check_production("gcc", ".c")

    def test_cpp_production_logs_notice_and_above_and_skips_info_debug(self):
        self.check_production("g++", ".cpp")

    def test_c_engineering_adds_info_and_debug_with_function_and_line(self):
        self.check_engineering("gcc", ".c")

    def test_cpp_engineering_adds_info_and_debug_with_function_and_line(self):
        self.check_engineering("g++", ".cpp")

    def test_info_alone_does_not_enable_debug(self):
        lines = self.run_program("gcc", ".c", ("ENABLE_LOG_INFO",))
        self.assertEqual(lines[4], "PRIORITY=6|SYSLOG_IDENTIFIER=TUNER_HAL|MESSAGE=info 1")
        self.assertEqual(lines[5], "calls=1")

    def test_missing_tag_is_a_build_error(self):
        result, _ = self.build("gcc", '#include "halif_log.h"\nint main(void) { return 0; }\n', ".c")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Define HALIF_LOG_TAG", result.stderr)


if __name__ == "__main__":
    unittest.main()
