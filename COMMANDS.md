# RDK HAL AIDL - Command Reference

Every task in this repository has an `xts halif` command. Each one runs a script
from the checkout, which you can also run directly.

## Set up

```bash
uv tool install git+https://github.com/rdkcentral/xts_core.git@2.0.0
xts alias add ./halif.xts --name halif    # from the root of the checkout, once
xts halif setup binder                    # builds the Binder SDK, once per checkout
```

`xts halif --help` lists the commands, and `xts halif <group> --help` describes
each one. Run them from any folder of the checkout. After `halif.xts` changes,
run `xts alias refresh halif`.

## Commands

| Command | What it does | Script |
| --- | --- | --- |
| `xts halif setup binder` | Build the Binder SDK and AIDL compiler | `./build_binder.sh` |
| `xts halif build interfaces <component>` | Generate the C++ and build a component, or `all` | `./build_interfaces.sh` |
| `xts halif build modules <component>` | Build with more control: `--version`, `--jobs`, `--clean` | `./build_modules.sh` |
| `xts halif build released` | Build the released version of every component | `./build_modules.sh manifest` |
| `xts halif build clean` | Delete the build output, including the Binder SDK | `./build_interfaces.sh clean` |
| `xts halif interface validate <component>` | Check the AIDL in seconds | `./scripts/validate_aidl.sh` |
| `xts halif interface format <component>` | Format the AIDL files | `./scripts/format_aidl.sh` |
| `xts halif test system` | Test the build system; `--list` shows the tests | `./tests/test.sh` |
| `xts halif test scripts` | Test the scripts | `python3 -m unittest discover -s tests/scripts` |
| `xts halif docs build` | Build the documentation site | `./docs/build_docs.sh build` |
| `xts halif docs serve` | Serve the site on this machine | `./docs/build_docs.sh serve` |
| `xts halif release plan` | Show the next version of each staged component | `./release.sh plan` |
| `xts halif release check` | Show the changes found in each component | `./release.sh check` |
| `xts halif release audit` | Check declared change classes against the AIDL | `./release.sh --audit` |

For release managers and maintainers. These write release files or change GitHub:

| Command | What it does | Script |
| --- | --- | --- |
| `xts halif release run` | Release, following the [Release Runbook](docs/governance/release-runbook.md) | `./release.sh` |
| `xts halif pr configure <number>` | Set a pull request's labels and change class | `./scripts/configure_pr.sh` |
| `xts halif pr reviews <number>` | Request reviews from the owning teams | `./scripts/request_reviews.sh` |
| `xts halif pr merge <number>` | Merge a pull request | `./scripts/merge_pr.sh` |
| `xts halif pr cycle <component>` | Start or stop a component's review dates | `./scripts/pr_cycle.sh` |

`xts` answers `--help` itself. For all of a script's options, run the script with
`--help`.

## Change an interface

```bash
# Edit audiomixer/current/com/rdk/hal/audiomixer/*.aidl, then:
xts halif interface format audiomixer
xts halif interface validate audiomixer
xts halif build interfaces audiomixer
```

Commit the AIDL, documentation and feature profile. The generated C++ in
`current/include/` and `current/src/` is ignored by git.

## Choose the compiler

```bash
CC="gcc -g" CXX="g++ -g" xts halif build interfaces audiomixer    # debug build
```

These commands build for the machine you are on. To cross-compile, call CMake
directly: see [Build Integration](docs/standards/build_integration.md).

## Build output

```text
out/target/        Binder SDK and HAL libraries
out/build/include/ Headers
```

## Use with an AI agent

`skills/halif/SKILL.md` teaches an agent these commands and the rules for changing
an interface. Copy or link the `skills/halif` folder into your agent's skills
folder, for example `~/.claude/skills/` or `~/.copilot/skills/`.
