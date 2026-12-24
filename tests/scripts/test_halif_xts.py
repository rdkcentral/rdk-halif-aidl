"""halif.xts runs scripts that exist, and the documents name real commands."""

import re
import unittest
from pathlib import Path

import yaml

REPO = Path(__file__).resolve().parents[2]
DOCUMENTS = ("skills/halif/SKILL.md", "COMMANDS.md", "AGENTS.md", "README.md")
# The central stable/ tree and the script that filled it. README.md lists the
# script as legacy.
RETIRED = ("git add stable/", "stable/generated", "stable/aidl", "./freeze_interface.sh")


def commands():
    """Map "command" or "group command" to its entry in halif.xts."""
    found = {}
    for name, body in yaml.safe_load((REPO / "halif.xts").read_text()).items():
        if not isinstance(body, dict):
            continue
        if "command" in body:
            found[name] = body
            continue
        for command, entry in body.items():
            if isinstance(entry, dict):
                found[f"{name} {command}"] = entry
    return found


class HalifXts(unittest.TestCase):
    def test_every_command_runs_a_script_that_exists(self):
        self.assertTrue(commands())
        for name, entry in commands().items():
            with self.subTest(command=name):
                self.assertTrue(entry["description"])
                script = entry["command"].split(' && ')[-1].split()[0]
                script = script.strip('"').replace("$root/", "")
                if script == "python3":
                    self.assertIn("-s tests/scripts", entry["command"])
                    continue
                path = REPO / script
                self.assertTrue(path.is_file(), f"{script} does not exist")
                self.assertTrue(path.stat().st_mode & 0o100, f"{script} is not executable")

    def test_command_names_are_unique(self):
        # xts 2.0.0 runs the first command with a given name, whatever its group.
        names = [name.split()[-1] for name in commands()]
        self.assertEqual(sorted(set(names)), sorted(names))

    def test_options_are_passed_unquoted(self):
        # xts joins a quoted "$@" into one argument.
        for name, entry in commands().items():
            with self.subTest(command=name):
                self.assertNotIn('"$@"', entry["command"])
                passes = entry.get("params", {}).get("passthrough", False)
                self.assertEqual(passes, entry["command"].endswith(" $@"))

    def test_documents_name_only_real_commands(self):
        known = commands()
        groups = {name.split()[0] for name in known}
        for document in DOCUMENTS:
            text = (REPO / document).read_text()
            for group, name in re.findall(r"xts halif ([a-z]+)(?: ([a-z]+))?", text):
                with self.subTest(document=document, command=f"{group} {name}"):
                    self.assertIn(group, groups)
                    if name and group not in known:
                        self.assertIn(f"{group} {name}", known)

    def test_command_reference_is_complete(self):
        text = (REPO / "COMMANDS.md").read_text()
        for name in commands():
            with self.subTest(command=name):
                self.assertIn(f"`xts halif {name}", text)

    def test_documents_do_not_describe_the_retired_workflow(self):
        for document in DOCUMENTS:
            text = (REPO / document).read_text()
            for phrase in RETIRED:
                with self.subTest(document=document, phrase=phrase):
                    self.assertNotIn(phrase, text)


if __name__ == "__main__":
    unittest.main()
