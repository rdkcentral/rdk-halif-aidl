# RDK HAL AIDL - Command Reference

Quick reference for the scripts in this repository. Each script also has an
[xts](https://github.com/rdkcentral/xts_core) command that runs it, so use
whichever you prefer.

## Setup

### Check the Tools and Build the Toolchain
```bash
./scripts/setup.sh
```

Checks the tools you need, says how to install any that are missing, then runs
`./build_binder.sh`.

### Build Toolchain
```bash
./build_binder.sh
# or
source ./build_binder.sh  # Updates PATH in current shell
```

Builds Android Binder AIDL toolchain (aidl compiler, binder libraries).
Run `./build_binder.sh --help` for details.

### Set Up the xts Commands (Optional)
```bash
uv tool install git+https://github.com/rdkcentral/xts_core.git@2.0.0
xts alias add halif.xts    # from the root of the checkout, once
xts halif setup            # the same as ./scripts/setup.sh
```

`xts halif --help` lists the commands, and `xts halif <group> --help` describes
each one. Run them from any folder of the checkout. After `halif.xts` changes,
run `xts alias refresh halif`.

---

## Development Workflow

### 1. Build Interface
```bash
./build_interfaces.sh <module>
```

Examples:
```bash
./build_interfaces.sh bootreason
./build_interfaces.sh videodecoder
./build_interfaces.sh all
```

This generates the C++ code into `<module>/current/include/` and
`<module>/current/src/`, and builds the library.

### 2. Build with Debug Symbols
```bash
CC="gcc -g" CXX="g++ -g" ./build_interfaces.sh <module>
```

Use CC/CXX environment variables to control compiler flags.

### 3. Cross-Compile for Target
```bash
CC=arm-linux-gnueabihf-gcc CXX=arm-linux-gnueabihf-g++ \
cmake -S . -B build -DCMAKE_PREFIX_PATH=<binder-sdk-prefix>
cmake --build build
```

The build scripts are for a development machine, so a cross build calls CMake
directly. See [Build Integration](docs/standards/build_integration.md).

### 4. Release an Interface (Create Version)
```bash
./release.sh plan             # what the next release would contain
./release.sh stage <module>   # write the release files
```

A release copies `<module>/current/` to `<module>/<version>/`, with its generated
C++. Release managers follow the
[Release Runbook](docs/governance/release-runbook.md).

---

## All Available Commands

| Script | Purpose | Example | xts command |
|--------|---------|---------|-------------|
| `./scripts/setup.sh` | Check the tools and build the toolchain | `./scripts/setup.sh` | `xts halif setup` |
| `./build_binder.sh` | Build AIDL toolchain | `source ./build_binder.sh` | |
| `./build_interfaces.sh` | Build interfaces | `./build_interfaces.sh bootreason` | `xts halif build interfaces` |
| `./build_modules.sh` | Build libraries with more control | `./build_modules.sh all --jobs 8` | `xts halif build modules` |
| `./build_modules.sh manifest` | Build the released version of every component | `./build_modules.sh manifest` | `xts halif build released` |
| `./build_interfaces.sh clean` | Delete `out/`, including the Binder SDK | `./build_interfaces.sh clean` | `xts halif build clean` |
| `./scripts/validate_aidl.sh` | Check AIDL you have changed, in seconds | `./scripts/validate_aidl.sh bootreason` | `xts halif interface validate` |
| `./scripts/format_aidl.sh` | Format AIDL files | `./scripts/format_aidl.sh bootreason` | `xts halif interface format` |
| `./build_interfaces.sh test` | Test the scripts | `./build_interfaces.sh test` | `xts halif test scripts` |
| `./scripts/upgrade_diff.sh` | Show what changed between two released versions | `./scripts/upgrade_diff.sh audiomixer 0.3.0.0 0.4.1.0` | `xts halif interface upgrade` |
| `./tests/test.sh` | Test the build system | `./tests/test.sh --list` | `xts halif test system` |
| `./docs/build_docs.sh build` | Build the documentation site | | `xts halif docs build` |
| `./docs/build_docs.sh serve` | Serve the documentation on this machine | | `xts halif docs serve` |
| `./release.sh plan` | Show the next version of each staged component | | `xts halif release plan` |
| `./release.sh check` | Show the changes found in each component | `./release.sh check bootreason` | `xts halif release check` |
| `./release.sh --audit` | Check declared change classes against the AIDL | | `xts halif release audit` |

For maintainers. These change GitHub or `metadata.yaml`:

| Script | Purpose | Example | xts command |
|--------|---------|---------|-------------|
| `./scripts/configure_pr.sh` | Set a pull request's labels and change class | `./scripts/configure_pr.sh 1051` | `xts halif pr configure` |
| `./scripts/request_reviews.sh` | Request reviews from the owning teams | `./scripts/request_reviews.sh 1051` | `xts halif pr reviews` |
| `./scripts/merge_pr.sh` | Merge a pull request | `./scripts/merge_pr.sh 1051 --dry-run` | `xts halif pr merge` |
| `./scripts/pr_cycle.sh` | Start or stop a component's review dates | `./scripts/pr_cycle.sh bootreason --start` | `xts halif pr cycle` |

---

## Common Workflows

### Edit and Test Interface
```bash
# 1. Edit source files
vim bootreason/current/com/rdk/hal/bootreason/IBootReason.aidl

# 2. Format and check the AIDL you changed (the build does not do this)
./scripts/format_aidl.sh bootreason      # xts halif interface format bootreason
./scripts/validate_aidl.sh bootreason    # xts halif interface validate bootreason

# 3. Build
./build_interfaces.sh bootreason         # xts halif build interfaces bootreason

# 4. Repeat until satisfied
```

Commit the AIDL, documentation and feature profile. The generated C++ in
`current/` is ignored by git.

### Upgrade a HAL Service to a Later Version
```bash
# 1. List the released versions
./scripts/upgrade_diff.sh audiomixer

# 2. Compare the version you implement with the one you are moving to
./scripts/upgrade_diff.sh audiomixer 0.3.0.0 0.4.1.0
```

See [Upgrading a HAL Implementation](docs/standards/upgrading_an_implementation.md).

### Create Stable Release
```bash
# 1. Ensure current version is working
./build_interfaces.sh <module>

# 2. See what would be released
./release.sh check <module>

# 3. Create the released version
./release.sh stage <module>

# 4. Build the released version
./build_modules.sh <module> --version <version>
```

Then follow the [Release Runbook](docs/governance/release-runbook.md) to commit,
tag and publish.

### Build All Modules
```bash
./build_interfaces.sh all
```

### Debug Build
```bash
CC="gcc -g -O0" CXX="g++ -g -O0" ./build_interfaces.sh <module>
```

---

## Output Directory Structure

After build, everything needed for deployment is in `out/target/`:

```
out/
├── target/
│   ├── bin/                    # servicemanager
│   └── lib/
│       ├── binder/             # Binder runtime libraries (.so)
│       └── rdk-halif-aidl/     # HAL interface libraries (.so)
├── build/
│   └── include/                # Header files (.h), for building only
└── upgrade/                    # Version comparisons
```

**Deploy to target:**
```bash
# Copy to target device
scp -r out/target/bin/* root@target:/usr/bin/
scp -r out/target/lib/* root@target:/usr/lib/
```

---

## Source Directory Structure

```
<module>/
  metadata.yaml                 # Component identity, version and status
  current/                      # Working source files (edit here)
    com/rdk/hal/<module>/       # AIDL
    docs/                       # Specification
    hfp-<module>.yaml           # HAL Feature Profile
    interface.yaml              # Module name, sources and imports
    include/  src/              # Generated C++ (ignored by git)
  <version>/                    # Released version, e.g. 0.3.0.0 (never edit)
    include/  src/              # Generated C++ (committed)
build/                          # CMake build artifacts
out/                            # Libraries and headers, as above
```

---

## Help Text

These scripts support `--help`:
```bash
./build_binder.sh --help
./build_interfaces.sh --help
./build_modules.sh --help
./scripts/validate_aidl.sh --help
./release.sh --help
```

`xts` answers `--help` itself, so run the script for its full options. xts 2.0.0
also splits an option that contains spaces, such as a quoted reason or path: run
the script directly for those.

---

## Tips

- Use `CC` and `CXX` environment variables to control compiler and flags
- The `out/target/` directory contains everything needed for target deployment
- Never edit a released `<module>/<version>/` directory
- Always build and test thoroughly before releasing
- Use `./build_modules.sh <module> --version <version>` to build a released version
- For an AI agent, copy or link `skills/halif` into its skills folder, for example
  `~/.claude/skills/` or `~/.copilot/skills/`
