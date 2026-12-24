"""Tests for scripts/upgrade_diff.sh, run on released snapshots."""

import shutil
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
OUT = REPO / "out/upgrade/audiomixer-0.2.0.0-to-0.3.0.0"


def run(*args):
    return subprocess.run(
        [str(REPO / "scripts/upgrade_diff.sh"), *args],
        capture_output=True, text=True, timeout=120, check=False,
    )


@pytest.fixture
def clean_out():
    shutil.rmtree(OUT, ignore_errors=True)
    yield
    shutil.rmtree(OUT, ignore_errors=True)


def test_lists_released_versions_only():
    result = run("audiomixer")
    assert result.returncode == 0
    listed = result.stdout.split()
    assert {"0.2.0.0", "0.3.0.0"} <= set(listed)
    assert "current" not in listed


def test_writes_the_three_files(clean_out):
    result = run("audiomixer", "0.2.0.0", "0.3.0.0")
    assert result.returncode == 0, result.stderr
    assert sorted(p.name for p in OUT.iterdir()) == [
        "contract.diff", "interface-changes.txt", "prompt.md"]
    changes = (OUT / "interface-changes.txt").read_text()
    assert changes.startswith("class: ")
    assert changes in result.stdout
    diff = (OUT / "contract.diff").read_text()
    assert ".aidl" in diff and "interface.yaml" in diff
    assert "/include/" not in diff and "/src/" not in diff
    prompt = (OUT / "prompt.md").read_text()
    assert "from audiomixer 0.2.0.0 to audiomixer 0.3.0.0" in prompt
    assert str(OUT / "interface-changes.txt") in prompt


@pytest.mark.parametrize("args, message", [
    (("nosuch",), "No such component"),
    (("audiomixer", "9.9.9.9", "0.3.0.0"), "no released version 9.9.9.9"),
    (("audiomixer", "0.3.0.0", "current"), "no released version current"),
    (("audiomixer", "0.3.0.0", "0.3.0.0"), "the same"),
    (("audiomixer", "0.3.0.0"), "Usage"),
    ((), "Usage"),
])
def test_rejects_bad_arguments(args, message):
    result = run(*args)
    assert result.returncode == 1
    assert message in result.stderr
