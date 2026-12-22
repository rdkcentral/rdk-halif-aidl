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

"""Mirror documents from docs/ to the repository's wiki.

The repository holds the source of each document in PAGES; the wiki page is a
copy. A link from one mirrored document to another becomes a link to its wiki
page, and the folders in FOLDERS are copied beside the pages.

    scripts/wiki_mirror.py -o DIR     write the wiki files into DIR
    scripts/wiki_mirror.py --publish  commit them to the wiki and push

--publish needs push access to the wiki: WIKI_TOKEN when set (CI), else the
caller's gh login.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.environ.get("GITHUB_REPOSITORY", "rdkcentral/rdk-halif-aidl")

# source document, relative to the repository root -> wiki page name
PAGES = {
    "docs/whitepapers/brick_model.md":
        "Whitepaper:-The-Brick-Model-—-how-the-RDK-stack-is-built,-versioned,-tested-and-released",
    "docs/whitepapers/brick_model_open_source.md":
        "Whitepaper:-Open-source-in-the-Brick-Model-—-one-gate,-two-sets,-our-own-clock",
    "docs/whitepapers/brick_model_test_strategy.md":
        "Whitepaper:-Test-strategy-in-the-Brick-Model-—-a-failure-becomes-a-brick-test",
    "docs/whitepapers/brick_model_build_choice.md":
        "Whitepaper:-One-binary-or-one-per-SoC-—-the-build-choice-in-the-Brick-Model",
    "docs/whitepapers/brick_model_vdevice.md":
        "Whitepaper:-vDevice-in-the-Brick-Model-—-a-vendor-wall-on-virtual-hardware",
    "docs/whitepapers/brick_model_developer_guide.md":
        "Developer-guide:-working-with-bricks",
}

# source folder, relative to the repository root -> folder in the wiki
FOLDERS = {
    "docs/whitepapers/images/brick-model": "images/brick-model",
    "scripts/brick-model": "scripts/brick-model",
}

LINK = re.compile(r"\]\(([^)\s#]+\.md)(#[^)\s]*)?\)")


def wiki_url(page, repo=REPO):
    return "https://github.com/%s/wiki/%s" % (repo, urllib.parse.quote(page, safe=":,-"))


def notice(source):
    return "<!-- Mirrored from %s. Edit it there; this page is overwritten. -->\n" % source


def to_wiki(source, text, pages=PAGES, repo=REPO):
    """The wiki copy of one document: links to other mirrored documents point at the wiki."""
    here = os.path.dirname(source)

    def link(match):
        target = os.path.normpath(os.path.join(here, match.group(1))).replace(os.sep, "/")
        if target not in pages:
            return match.group(0)
        return "](%s%s)" % (wiki_url(pages[target], repo), match.group(2) or "")

    return notice(source) + LINK.sub(link, text)


def build(out, root=ROOT, pages=PAGES, folders=FOLDERS, repo=REPO):
    """Write every mirrored page and folder into out; a folder is replaced whole."""
    sources = [os.path.realpath(os.path.join(root, source)) for source in folders]
    for folder in folders.values():
        there = os.path.realpath(os.path.join(out, folder))
        for here in sources:
            if os.path.commonpath([here, there]) in (here, there):
                raise SystemExit("wiki_mirror: %s would overwrite the source %s" % (there, here))
    for source, page in pages.items():
        with open(os.path.join(root, source), encoding="utf-8") as fh:
            text = fh.read()
        with open(os.path.join(out, page + ".md"), "w", encoding="utf-8") as fh:
            fh.write(to_wiki(source, text, pages, repo))
    for source, folder in folders.items():
        target = os.path.join(out, folder)
        shutil.rmtree(target, ignore_errors=True)
        shutil.copytree(os.path.join(root, source), target,
                        ignore=shutil.ignore_patterns("__pycache__"))


def wiki_git():
    """git with one credential helper: WIKI_TOKEN when set (CI), else the caller's gh login."""
    helper = ("!f(){ echo username=x-access-token; echo password=$WIKI_TOKEN; }; f"
              if os.environ.get("WIKI_TOKEN") else "!gh auth git-credential")
    return ["git", "-c", "credential.helper=", "-c", "credential.helper=" + helper]


def push(git, wiki, tries=3):
    """Push the wiki clone; when another publisher pushed first, rebase on it and try again."""
    for attempt in range(tries):
        if subprocess.run(git + ["-C", wiki, "push", "-q"]).returncode == 0:
            return
        if attempt + 1 < tries:
            subprocess.run(git + ["-C", wiki, "pull", "-q", "--rebase"], check=True)
    raise SystemExit("wiki: push rejected %d times" % tries)


def publish():
    """Commit the mirrored files to the wiki repo; a no-op when nothing changed."""
    git = wiki_git()
    with tempfile.TemporaryDirectory() as tmp:
        wiki = os.path.join(tmp, "wiki")
        subprocess.run(git + ["clone", "-q", "--depth", "1",
                        "https://github.com/%s.wiki.git" % REPO, wiki], check=True)
        build(wiki)
        subprocess.run(["git", "-C", wiki, "add", "-A"], check=True)
        if subprocess.run(["git", "-C", wiki, "diff", "--cached", "--quiet"]).returncode == 0:
            print("wiki: mirrored documents unchanged")
            return
        subprocess.run(["git", "-C", wiki, "commit", "-q", "-m", "Update mirrored documents"],
                       check=True)
        push(git, wiki)
        for page in PAGES.values():
            print("wiki: %s" % wiki_url(page))


def parse_args(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    how = ap.add_mutually_exclusive_group(required=True)
    how.add_argument("-o", "--output", metavar="DIR")
    how.add_argument("--publish", action="store_true")
    return ap.parse_args(argv)


def main(argv):
    args = parse_args(argv)
    if args.publish:
        publish()
    else:
        os.makedirs(args.output, exist_ok=True)
        build(args.output)


if __name__ == "__main__":
    main(sys.argv[1:])
