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

"""validate_hfp.py - check a platform's HAL Feature Profile against its schema.

The HFPs in this repository are reference defaults. A platform team copies
one, fills in its own values, and runs this to check the result:

    python3 scripts/validate_hfp.py my-platform/hfp-deviceinfo.yaml

The component is read from the file's top-level key, and its schema is
<component>/current/hfp-<component>.schema.json in this repository unless
--schema names another. For deviceinfo, each value must also match its own
pattern and the general regex its PropertyType gives in PropertyType.aidl.

Exit status: 0 valid, 1 invalid, 2 the file or its schema cannot be read.
Needs PyYAML and jsonschema (apt: python3-yaml python3-jsonschema).
"""
import argparse
import json
import os
import re
import sys

import jsonschema
import yaml

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


def property_type_regexes(root=ROOT):
    """PropertyType name -> its general regex, read from PropertyType.aidl."""
    path = os.path.join(root, "deviceinfo", "current", "com", "rdk", "hal",
                        "deviceinfo", "PropertyType.aidl")
    with open(path, encoding="utf-8") as f:
        text = f.read()
    found = re.findall(r"\* Regex: (\S+)\n(?:\s*\*[^\n]*\n)*?\s*\*/\s*\n\s*([A-Z0-9_]+)", text)
    return {name: rx for rx, name in found}


def schema_for(component, root=ROOT):
    return os.path.join(root, component, "current", "hfp-%s.schema.json" % component)


def problems(hfp, schema, root=ROOT):
    """Every problem with `hfp` (parsed YAML) against `schema`, as text."""
    out = []
    validator = jsonschema.Draft202012Validator(schema, format_checker=jsonschema.FormatChecker())
    for e in sorted(validator.iter_errors(hfp), key=lambda e: list(e.absolute_path)):
        where = "/".join(str(p) for p in e.absolute_path) or "(top)"
        out.append("%s: %s" % (where, e.message))
    if out or "deviceinfo" not in hfp:
        return out
    types = property_type_regexes(root)
    seen = set()
    for i, p in enumerate(hfp["deviceinfo"]["properties"]):
        where = "deviceinfo/properties/%d (%s)" % (i, p["name"])
        if p["name"] in seen:
            out.append("%s: name used more than once" % where)
        seen.add(p["name"])
        if not re.fullmatch(p["pattern"], p["value"]):
            out.append("%s: value %r does not match its pattern %s" % (where, p["value"], p["pattern"]))
        if not re.fullmatch(types[p["format"]], p["value"]):
            out.append("%s: value %r is not a valid %s" % (where, p["value"], p["format"]))
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("hfp", nargs="+", help="HAL Feature Profile YAML file(s)")
    ap.add_argument("--schema", help="schema to use instead of the component's own")
    args = ap.parse_args(argv)
    status = 0
    for path in args.hfp:
        try:
            with open(path, encoding="utf-8") as f:
                hfp = yaml.safe_load(f)
            component = next(iter(hfp))
            with open(args.schema or schema_for(component), encoding="utf-8") as f:
                schema = json.load(f)
        except (OSError, ValueError, yaml.YAMLError, StopIteration, TypeError) as e:
            print("%s: cannot read: %s" % (path, e), file=sys.stderr)
            status = max(status, 2)
            continue
        found = problems(hfp, schema)
        for p in found:
            print("%s: %s" % (path, p))
        if found:
            status = max(status, 1)
        else:
            print("%s: valid (%s schema %s)" % (path, component, hfp[component].get("schema_version", "?")))
    return status


if __name__ == "__main__":
    sys.exit(main())
