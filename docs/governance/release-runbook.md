# Release Runbook

The steps to cut release `X.Y.Z`, in order. Every step is a `scripts/release.sh` command, and each stops with an error when something is wrong. The rules the tool applies (change classes, version bumps, the structural audit) are in the [HAL Delivery & Versioning SOP](versioning-sop.md).

This runbook releases the repository and its component snapshots. Selecting,
qualifying and publishing a vendor or middleware baseline from those snapshots
is a separate step, described in the [Baseline Release Guide](baseline-releases.md).

```mermaid
flowchart TD
    A[1. --check-milestone] --> B[2. --audit: decide the doubts]
    B --> C[3. stage all, with every --confirm]
    C --> D{Exit 0 and Release scan completed successfully?}
    D -- no --> R[clean, fix, back to 3]
    D -- yes --> E[4. --apply: verify, create release/X.Y.Z]
    E --> F[5. Review and write the release notes]
    F --> G[6. --commit: commit, push branch, deploy docs]
    G --> H[7. --complete: tag on main, back-merge, publish]
```

Run every command from the repository root, in a clean worktree on an up-to-date `develop`. Pass `--release-version X.Y.Z` to every command: the writing commands refuse to run without it, rather than guess the version from the last tag.

## 1. Milestone

```bash
./scripts/release.sh --check-milestone --release-version X.Y.Z
```

Read-only. It asks GitHub for every PR merged into `develop` since the last tag, and fails, listing them, if any is not on milestone `X.Y.Z`, or if GitHub cannot be reached. Set the milestone on each PR it lists and run it again. Run it before step 4; PRs merged into `develop` after the release branch is cut belong to the next release.

The milestone itself should have no open issues or PRs, and its due date should be the release date.

## 2. Decide the doubts

```bash
./scripts/release.sh --audit --release-version X.Y.Z
```

Read-only. On a clean clone it first stages the AIDL toolchain and Binder SDK, which takes several minutes. It prints the structural audit for every component, then the **Doubts** table: components where the PR labels and the compiler disagree.

The tool releases each doubted component at the compiler's class unless you confirm a higher one. The compiler sees only the interface surface, so decide from what the change does to existing implementations and clients, as the SOP defines in [What "Major" Means](versioning-sop.md#what-major-means):

- **`minor`**: behaviour is added or defined behind an unchanged interface, and existing clients keep working.
- **`major`**: the semantics of an existing call change so that existing clients or HALs can break, even though no signature changed.
- **Neither**: accept the compiler's class.

Write down the class and a one-line reason for each; step 3 needs them.

## 3. Stage everything, with every decision, in one run

```bash
./scripts/release.sh stage all \
  <component> --confirm <minor|major> "<what changed for implementers>" \
  <component> --confirm <minor|major> "<what changed for implementers>" \
  --release-version X.Y.Z
```

Give every `--confirm` (and every `--version` pin) from step 2 in this one command, and leave out a component whose compiler class stands. `--release-version` goes last: the component decisions are read up to the first option. Staging writes each component's snapshot with imports pinned to the versions of the components it depends on, so re-staging one component later, by `drop` and `stage`, leaves its dependants importing the old version and their builds fail with `Unresolved versioned-import target`.

Staging regenerates the bindings, builds each snapshot and the documentation site, and writes the snapshot directories, each `metadata.yaml`, `versions_released.yaml`, `mkdocs.yml`, `RAG_STATUS_REPORT.md`, a `CHANGELOG.md` section and `docs/releases/X.Y.Z.md`. A failed snapshot build names its log, `out/release-snapshot-<component>.log`.

Go on only when the command exits 0 and its last line is `Release scan completed successfully.` `✅ Audit clean` is printed before the writes and builds, so it appears even when a build fails afterwards. Otherwise run `clean` (below), fix the cause, and repeat this step.

## 4. Apply

```bash
./scripts/release.sh --apply --release-version X.Y.Z
```

Re-runs the audit, verifies that the released cohort builds from `versions_released.yaml`, creates `release/X.Y.Z` and stages everything on it. Nothing is committed. A verification failure is logged in `out/release-build-released.log`.

## 5. Review and write the release notes

Review the staged release with `git diff --cached --stat`: the versions in each `metadata.yaml`, the same versions in `RAG_STATUS_REPORT.md`, and a `CHANGELOG.md` section that lists every merged PR.

Then write the release notes in `docs/releases/X.Y.Z.md` and `git add` it. The tool fills in the component bumps table; write the three sections it leaves as comments, following the previous release's notes:

- **Headline**: one paragraph on what the release changes.
- **Highlights**: the interface changes as a table (component, change, PR), then behaviour, specification and tooling changes.
- **Upgrade Guide**: numbered steps for HAL and client implementers.

`CHANGELOG.md` lists every merged change; the release notes are what readers act on, and `--complete` publishes them as the GitHub release.

## 6. Commit and push the release branch

```bash
./scripts/release.sh --commit --release-version X.Y.Z
./scripts/release.sh --check-metadata
```

`--commit` commits the staged release, pushes `release/X.Y.Z` and deploys the versioned documentation as the default version, so the documentation for `X.Y.Z` is live from here, before the tag: go straight on to step 7.

`--check-metadata` compares `RAG_STATUS_REPORT.md` with the snapshots in `HEAD`, so it is run after the commit, never before. If it fails, run `./scripts/release.sh --refresh-metadata`, commit the result to `release/X.Y.Z` and push it before step 7.

## 7. Complete

```bash
./scripts/release.sh --complete --release-version X.Y.Z
```

Runs `git flow release finish X.Y.Z` (merges to `main`, tags `X.Y.Z`, merges back to `develop`), pushes `main`, `develop` and the tag, publishes the documentation, and creates the GitHub release from `docs/releases/X.Y.Z.md`. It fails unless the GitHub release exists at the end. Run the same command again after any failure: it resumes from the first step not yet done.

## Starting again

```bash
./scripts/release.sh clean
```

Before step 6's commit, `clean` reverts every release artefact, including the release notes file staging created, and forgets the pins and confirmations. It cannot undo a commit, a push or a published version.
