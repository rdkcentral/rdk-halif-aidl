# RDK HAL AIDL - Command Reference

There are two ways to run each task: run the script, or run its `xts halif`
command, which runs the same script. Use whichever you prefer.

## Set up xts (optional)

```bash
uv tool install git+https://github.com/rdkcentral/xts_core.git@2.0.0
xts alias add halif.xts    # from the root of the checkout, once
```

`xts halif --help` lists the commands, and `xts halif <group> --help` describes
each one. Run them from any folder of the checkout. After `halif.xts` changes,
run `xts alias refresh halif`.

## Commands

| xts command | What it does | Script |
| --- | --- | --- |
| `xts halif setup` | Check the tools and build the Binder SDK. Run once per checkout | `./scripts/setup.sh`, which runs `./build_binder.sh` |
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

To release, follow the [Release Runbook](docs/governance/release-runbook.md),
which runs `./release.sh` directly.

For maintainers. These change GitHub or `metadata.yaml`:

| xts command | What it does | Script |
| --- | --- | --- |
| `xts halif pr configure <number>` | Set a pull request's labels and change class | `./scripts/configure_pr.sh` |
| `xts halif pr reviews <number>` | Request reviews from the owning teams | `./scripts/request_reviews.sh` |
| `xts halif pr merge <number>` | Merge a pull request | `./scripts/merge_pr.sh` |
| `xts halif pr cycle <component>` | Start or stop a component's review dates | `./scripts/pr_cycle.sh` |

`xts` answers `--help` itself. For all of a script's options, run the script with
`--help`. xts 2.0.0 splits an option that contains spaces, such as a quoted
reason or path: run the script directly for those.

## Change an interface

```bash
# Edit audiomixer/current/com/rdk/hal/audiomixer/*.aidl, then:
./scripts/format_aidl.sh audiomixer
./scripts/validate_aidl.sh audiomixer
./build_modules.sh audiomixer
```

or, with xts:

```bash
xts halif interface format audiomixer
xts halif interface validate audiomixer
xts halif build modules audiomixer
```

Commit the AIDL, documentation and feature profile. The generated C++ in
`current/include/` and `current/src/` is ignored by git.

## Choose the compiler

```bash
CC="gcc -g" CXX="g++ -g" ./build_modules.sh audiomixer             # debug build
CC="gcc -g" CXX="g++ -g" xts halif build modules audiomixer        # the same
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
