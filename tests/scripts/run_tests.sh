#!/usr/bin/env bash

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

# Unit tests for the repository's tooling, run by hand by whoever changes
# that tooling, like tests/test.sh for the build. CI does not run them: it
# runs the tools themselves on their own triggers (#1118).
#   change-class  aidl_compat.py, pr_change_class.py and the project sync;
#                 needs the aidl compiler (./build_binder.sh)
#   tools         release.sh, the release heatmap, the docs hooks and
#                 setup_labels.sh; needs nothing built
# The table of what to run for each change is in
# .github/copilot-instructions.md, "Which tests to run".

set -euo pipefail
cd "$(dirname "$0")"

case "${1:-}" in
    change-class)
        tests=(
            test_aidl_compat
            test_change_class_labels
            test_project_interface_effect
        )
        ;;
    tools)
        tests=(
            test_changelog_entries
            test_docs_hooks
            test_release_heatmap
            test_release_notes_table
            test_release_runbook_checks
            test_setup_labels
        )
        ;;
    *)
        echo "usage: $0 change-class|tools" >&2
        exit 2
        ;;
esac

python3 -m unittest -v "${tests[@]}"
