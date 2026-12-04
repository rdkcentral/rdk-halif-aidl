# Tooling unit tests

Unit tests for the repository's scripts, run by hand by whoever changes them. [Which tests to run](../../.github/copilot-instructions.md#which-tests-to-run) says which group a change needs.

```bash
tests/scripts/run_tests.sh change-class   # needs ./build_binder.sh first
tests/scripts/run_tests.sh tools
```

| Group | Module | Tests |
| ----- | ------ | ----- |
| `change-class` | `test_aidl_compat` | `scripts/aidl_compat.py` gives known AIDL edits their class: Major, Minor or none |
| | `test_change_class_labels` | how change-class labels rank and are enforced: the PR check, the project sync and `release.sh sync-labels` |
| | `test_project_interface_effect` | the project 41 sync: a PR's class wins over a board edit, and the issue takes its strongest PR's class |
| `tools` | `test_changelog_entries` | `release.sh` lists merged PRs in `CHANGELOG.md` by title |
| | `test_docs_hooks` | the docs build's link resolution (`docs/scripts/docs_hooks.py`) |
| | `test_release_heatmap` | `scripts/release_heatmap.py`: classification, scoring, page rendering, priorities, backlog and release history |
| | `test_release_notes_table` | `release.sh`'s Component bumps table in the release notes |
| | `test_release_runbook_checks` | `release.sh --check-milestone`, the GitHub release step of `--complete`, version guarding and `clean` |
| | `test_setup_labels` | `scripts/setup_labels.sh` keeps a label still in use and deletes an unused one |

A test file not listed in `run_tests.sh` is not run by either group.
