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

# The tests CI runs, and only these, in two groups:
#   change-class  the classifier and label rules; needs the aidl compiler
#                 (.github/workflows/pr-change-class.yml)
#   tools         release.sh, the heatmap, docs hooks and label setup; needs
#                 nothing built (.github/workflows/scripts-tests.yml)
# A test placed in this folder is not run by CI until it is listed here.
# Build tests belong in tests/test.sh, run by hand on pull requests that
# change the build (#1118).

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
