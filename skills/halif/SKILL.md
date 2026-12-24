---
name: halif
description: Use when working in rdk-halif-aidl or on a HAL service that implements its interfaces - changing an interface, adding a component, building or validating AIDL, or upgrading a service to a later interface version.
---

# Working with the RDK HAL AIDL interfaces

The `xts halif` commands run the repository's scripts, and act on the checkout you are in. `xts halif --help` lists them. Without xts, run the script itself: `COMMANDS.md` gives the script behind each command.

```bash
uv tool install git+https://github.com/rdkcentral/xts_core.git@2.0.0
xts alias add halif.xts         # from the root of the checkout, once
xts halif setup                 # checks the tools and builds the Binder SDK, once per checkout
```

After `halif.xts` changes, run `xts alias refresh halif`.

## Layout

- `<component>/current/` is the interface in development. Edit here.
- `<component>/<version>/` is a released version. Never edit it.
- `<component>/metadata.yaml` describes the component. Never edit `version:`; the release sets it.
- `current/include/` and `current/src/` are generated and ignored by git. Never commit them. The one exception is `halcompat/current/include/halcompat.h`, which is written by hand: edit and commit it.

## Change an interface

1. Start from a GitHub issue. Branch `feature/<issue>-<synopsis>` from `develop`.
2. Edit the AIDL in `<component>/current/com/rdk/hal/<component>/`.
3. Change these with it, in the same PR:
   - `current/docs/`: the specification
   - `current/hfp-<component>.yaml`: when capabilities change
   - `current/interface.yaml`: when the component imports another one
4. Check it:
   ```bash
   xts halif interface format <component>
   xts halif interface validate <component>
   xts halif build interfaces <component>
   ```
   Validate and build every component that imports it as well.
5. If you changed documentation, run `xts halif docs build`.
6. Open the PR into `develop`, with the issue number in its title and exactly one change class label:

   | Label | When |
   | --- | --- |
   | `Major Change` | Anything removed, renamed, reordered or changed, or an arm added to a union |
   | `Minor Change` | Only additions: methods or fields at the end, enum values, types |
   | `New Interface` | A new component |
   | `documentation` | The interface itself is unchanged |

The full rules are in `docs/standards/versioning-guide.md`. Don't edit `RAG_STATUS_REPORT.md`, `CHANGELOG.md` or `versions_released.yaml`; the release writes them.

## Write AIDL

- Mark every interface, parcelable, union and enum `@VintfStability`.
- Add methods and fields at the end only. Their order is part of the binary interface.
- Define every type in the component's own package. Don't share types between components.
- Write `@utf8InCpp String`, never a plain `String`.
- Report errors as Binder exceptions, not return codes.
- Document every declaration, using `@returns`, never `@return`. Use UK English.

Copy the shape of an existing component. The document template is `docs/standards/interface_template.md`.

## Add a component

1. Copy the layout of a similar component: `metadata.yaml`, and in `current/` the AIDL, `docs/`, `mkdocs.yml`, `interface.yaml` and `hfp-<component>.yaml`. Don't add a `CMakeLists.txt`.
2. Add it to `versions_current.yaml`, to `ALL_DIRS` in `scripts/format_aidl.sh` and to the navigation in `mkdocs.yml`.
3. Continue from step 4 of [change-an-interface](#change-an-interface), with the label `New Interface`.

## Upgrade a HAL service to a later version

```bash
xts halif interface upgrade <component>                 # list the released versions
xts halif interface upgrade <component> <old> <new>
```

This writes `interface-changes.txt`, `contract.diff` and `prompt.md` to `out/upgrade/`. Follow `prompt.md`: list every change against the code and agree it before editing anything. The compiler does not find new parcelable fields, new listener methods, new enum values or behaviour described only in comments.

## Binder

The Binder SDK is libbinder, the service manager and the AIDL compiler, built from [linux_binder_idl](https://github.com/rdkcentral/linux_binder_idl) at the version in `binder_sdk.version`. Raise changes to it in that repository.

The `xts halif` build commands are for a development machine. Yocto and other cross builds call CMake directly: see `docs/standards/build_integration.md`.

## Release

Only release managers release, following `docs/governance/release-runbook.md`. `xts halif release plan`, `xts halif release check` and `xts halif release audit` change nothing and are safe to run.

Never run `./release.sh stage`, `--apply` or `--complete`, or the `xts halif pr` commands marked CHANGES GITHUB, unless you are asked to.

## If something fails

| Message | Do this |
| --- | --- |
| `aidl compiler not found`, `AIDL toolchain not found` | `xts halif setup` |
| A build refuses to run in a cross environment | Open a shell without the Yocto SDK environment |
| `line length`, `formatting` | `xts halif interface format <component>`, then wrap any long line by hand |
| `documentation: incomplete` | Add the comment it names |
