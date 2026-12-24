# RDK HAL Aidl Interface

**RDK-HALIF-AIDL** is an open-source framework that standardizes hardware
abstraction layers using Android AIDL. It provides a structured, IPC-driven
interface for seamless communication between system components and hardware
devices.

Designed for embedded platforms, **RDK-HALIF-AIDL** ensures efficient hardware
interaction, modular development, and interoperability with Android-based
ecosystems.

Complete documentation: [https://rdkcentral.github.io/rdk-halif-aidl/](https://rdkcentral.github.io/rdk-halif-aidl/)

## Architecture

```mermaid
graph TB
    subgraph "Stage 1: Binder SDK"
        A[linux_binder_idl] -->|cmake install| B[out/target/]
        B --> C[libbinder.so<br/>libutils.so<br/>AIDL compiler]
    end

    subgraph "Stage 2: HAL Modules (module-local)"
        D["&lt;module&gt;/current/<br/>AIDL"] -->|cmake build| F[Module Libraries]
        C -->|links against| F
        F --> G[out/target/lib/rdk-halif-aidl/]
    end

    B -.->|SDK dependency| F

    style B fill:#e1f5e1
    style G fill:#e1f5e1
```

**Stage 1 (Binder SDK)**: The `linux_binder_idl` project in `build-tools/` is an independent Android Binder port built as a separate Yocto recipe (linux-binder). See the [linux_binder_idl BUILD guide](https://github.com/rdkcentral/linux_binder_idl/blob/develop/BUILD.md) for Yocto recipe integration and runtime setup.

### Directory Structure

Each component is **self-contained**: its AIDL, generated C++, docs and build
configuration all live within the component directory. A component has a
`current/` (in-development) directory and one directory per **released
version**. There is no central `stable/` tree.

```text
rdk-halif-aidl/
├── build-tools/
│   └── linux_binder_idl/     # Android Binder SDK (independent project)
├── out/
│   └── target/               # Complete deployment SDK
│       ├── lib/
│       │   ├── binder/       # Binder runtime libraries
│       │   └── halif/        # HAL interface libraries (lib<module>-vcurrent-cpp.so)
│       ├── bin/              # AIDL compiler
│       └── .sdk_ready        # Completion marker
├── versions.yaml             # Which version of each component to build
└── <module>/                 # HAL component directory (boot, videodecoder, ...)
    ├── metadata.yaml         # Component identity, version, RAG status
    ├── current/              # In-development version
    │   ├── interface.yaml    # AIDL interface definition (layout: module-local)
    │   ├── hfp-*.yaml        # HAL Feature Profile
    │   ├── com/rdk/hal/      # AIDL source files
    │   ├── include/ src/     # Generated C++ (ignored by git)
    │   └── docs/             # Component documentation
    └── <version>/            # A released snapshot (e.g. 0.1.0.0), generated C++ committed
        └── .hash             # Integrity hash of the released AIDL contract
```

A **release** is a plain copy of `current/` into a `<version>/` directory
(`./release.sh`), where `<version>` is the component's `metadata.yaml`
`version:`. Released directories are controlled, immutable snapshots.

## Quick Start

### Development workflow (interface authors)

**Purpose**: modify AIDL interfaces, regenerate C++, build the libraries.

```bash
# 1. Check the tools and build the Binder SDK (once)
./scripts/setup.sh

# 2. Edit AIDL in a component's current/ directory
vim bootreason/current/com/rdk/hal/bootreason/IBootReason.aidl

# 3. Check the AIDL you changed
./scripts/validate_aidl.sh bootreason

# 4. Build: regenerates the C++ and compiles the library
./build_modules.sh bootreason          # one component
./build_modules.sh all                 # every component

# 5. Commit the AIDL, documentation and feature profile
git add bootreason/current/
git commit
```

The same steps are available as [xts](https://github.com/rdkcentral/xts_core)
commands, which run these scripts:

```bash
xts alias add halif.xts     # register the commands (once)
xts halif setup
xts halif interface validate bootreason
xts halif build modules bootreason
```

[COMMANDS.md](COMMANDS.md) lists each script with its xts command.

The generated C++ in `current/{include,src}/` is ignored by git. A release commits
it with each `<version>/`, so a production build needs no Python or AIDL
toolchain.

### Releasing

A release `X.Y.Z` carries the components staged for it; each staged
component is bumped by its change class and snapshotted under
`<module>/<version>/`. Components not staged keep their released version.

Follow the [Release Runbook](docs/governance/release-runbook.md) step by step: each step is one `scripts/release.sh` command.

### Consuming the interfaces (build with CMake directly)

Integrators and production build systems (Yocto/BitBake, buildroot, a CMake
superbuild) **invoke CMake directly** and select what to build through `-D`
switches. The `build_*.sh` wrapper scripts are developer/architecture-team tools
that require a native host toolchain and refuse to run in a cross/OpenEmbedded
environment. See [Third-Party Build Integration](docs/standards/build_integration.md)
for the full contract and reference recipes.

libbinder is built and staged by the separate **`linux-binder`** recipe
(`DEPENDS = "linux-binder"`). The HAL libraries are then built from the
top-level `CMakeLists.txt` and the version manifest, using the committed C++
(**no linux_binder_idl toolchain source needed**):

```bash
cmake -S . -B build \
      -DCMAKE_PREFIX_PATH=${STAGING_DIR}/usr \
      -DINTERFACE_RELEASE_FILE=versions_released.yaml
cmake --build build
cmake --install build
```

Compiles the committed C++ of every released version in the manifest into
`lib<module>-v<version>-cpp`. Requires only CMake, a C++ compiler and the staged
linux_binder SDK — no Python, no AIDL compiler (only `current` versions need
it), and no linux_binder_idl source.

> **Note (#635):** the root build (`cmake -S . -B build`) builds the components
> selected by a version manifest. It does not need the linux_binder_idl source
> tree, but it does need a staged Binder SDK and, for `current` components, the
> `aidl` executable (`AIDL_EXECUTABLE`, or `aidl` in `PATH`). A standalone Yocto
> recipe only builds released snapshots, so the per-component build above
> is the simplest fit.

### Version manifests

`versions_released.yaml` selects the released component cohort by default, while
`versions_current.yaml` selects the in-development cohort. An alternate file can
select `current` or a released `<version>/` snapshot for each component.
`./build_modules.sh manifest` builds the selected set:

```bash
./build_modules.sh manifest                              # versions_released.yaml
./build_modules.sh manifest --file versions_current.yaml # current cohort
./build_modules.sh manifest --file alt.yaml              # alternate manifest
```

A root CMake build uses the same selection model. Leave `INTERFACE_TARGET`
unset to build every component in `INTERFACE_RELEASE_FILE`. For a single
component, set `INTERFACE_TARGET`; its version defaults to `current`, and its
dependency versions come from that version's `interface.yaml` imports. Set
`INTERFACE_VERSION` to select a released snapshot explicitly.

## Scripts

These are developer and architecture-team tools: they require a native host
toolchain and refuse to run in a cross/OpenEmbedded environment. Integrators
build with CMake directly — see [Consuming the interfaces](#consuming-the-interfaces-build-with-cmake-directly).

| Script | Role |
| ------ | ---- |
| `scripts/setup.sh` | Get a checkout ready: check the tools, then run `build_binder.sh`. |
| `build_binder.sh` | **Stage 1** — clone, build and install the Binder SDK into `out/target/`. |
| `build_modules.sh` | **Stage 3** — compile the HAL libraries (`.so`) from each component's generated C++. The build regenerates the sources whenever an AIDL file changes. `build_modules.sh manifest` builds the set in `versions_released.yaml` (or the file passed with `--file`). |
| `build_interfaces.sh` | **Admin / orchestration** — stages the Binder SDK then delegates the build to `build_modules.sh`; also test/clean helpers. |
| `release.sh` | Snapshot a component's `current/` into a versioned, controlled release directory (`<module>/<version>/`). |
| `check_aidl_changes.sh` | Hash-based detection of AIDL source changes. |
| `docs/build_docs.sh` | Build or serve the documentation site (mkdocs). |
| `freeze_interface.sh` | Legacy AIDL-freeze tooling — retained for reference, not used by the module-local release model. |

---

### Yocto Recipe Pattern

```bitbake
# Yocto dependency: linux-binder recipe provides SDK automatically
DEPENDS = "linux-binder"

do_configure() {
    # Compiler and flags are passed via environment variables
    # CMake will automatically use CC, CXX, CFLAGS, CXXFLAGS, LDFLAGS
    CC="${CC}" CXX="${CXX}" \
    CFLAGS="${CFLAGS}" CXXFLAGS="${CXXFLAGS}" LDFLAGS="${LDFLAGS}" \
    cmake -S ${S} -B ${B} \
          -DCMAKE_INSTALL_PREFIX=${prefix} \
          -DINTERFACE_RELEASE_FILE=${S}/versions_released.yaml
}

do_compile() {
    cmake --build ${B} -j ${PARALLEL_MAKE}
}

do_install() {
    # Installs the libraries to ${libdir}, plus sources, headers and pkg-config files
    # that belong in the -dev package.
    DESTDIR=${D} cmake --install ${B}
}
```

**Compiler Configuration**:

The build system respects externally-defined compiler and flags through environment variables:

- **`CC`** - C compiler (e.g., `arm-linux-gnueabihf-gcc`)
- **`CXX`** - C++ compiler (e.g., `arm-linux-gnueabihf-g++`)
- **`CFLAGS`** - C compiler flags (e.g., `-O2 -march=armv7-a`)
- **`CXXFLAGS`** - C++ compiler flags (e.g., `-O2 -march=armv7-a -std=c++17`)
- **`LDFLAGS`** - Linker flags (e.g., `-Wl,--hash-style=gnu`)

These variables are automatically detected and applied by CMake when set in the environment.
Yocto's build system automatically provides these variables with appropriate cross-compilation settings.

## Configuration

### Production Build Variables (CMake)

Used when building HAL libraries for deployment:

| Variable                 | Purpose                                      | Default                  | Required |
|--------------------------|----------------------------------------------|--------------------------|----------|
| `INTERFACE_TARGET`       | Single module to build; unset builds manifest | Unset                    | No       |
| `INTERFACE_VERSION`      | Version of `INTERFACE_TARGET`                | `current`                | No       |
| `INTERFACE_RELEASE_FILE` | Component version manifest                   | `versions_released.yaml` | No       |
| `CMAKE_PREFIX_PATH`      | Prefix of the staged linux_binder SDK        | CMake default            | No       |
| `CMAKE_INSTALL_PREFIX`   | Install prefix                               | CMake default            | No       |
| `BUILD_SHARED_LIBS`      | Build shared instead of static libraries     | `OFF`                    | No       |

The SDK is found through `pkg-config` and the standard CMake search paths, so
a Yocto-staged SDK needs no extra variables.

**Example**:

```bash
cmake -B build \
      -DINTERFACE_TARGET=bootreason \
      -DCMAKE_PREFIX_PATH=/usr
```

### Development Build Variables (Scripts)

Used by `build_binder.sh` and `build_interfaces.sh` only:

| Variable            | Purpose                     | Default                 |
|---------------------|-----------------------------|-------------------------|
| `BINDER_SDK_DIR`    | Where to install SDK        | `out/target`            |
| `BINDER_SOURCE_DIR` | Existing binder source      | `build-tools/linux_...` |

**Not used in production Yocto builds**.

The full two-stage dev and production build workflows are covered in the
[Quick Start](#quick-start) section above. See
[Third-Party Build Integration](docs/standards/build_integration.md) for the
full consumer/integrator build contract.

## Additional Documentation

- **[linux_binder_idl BUILD guide](https://github.com/rdkcentral/linux_binder_idl/blob/develop/BUILD.md)** - Binder SDK recipe build guide
  - Yocto/BitBake recipe examples for linux-binder SDK
  - Cross-compilation configuration for ARM targets (aarch64, armhf)
  - Kernel configuration and runtime setup
  - Systemd service configuration
  - 32-bit userspace on 64-bit kernel support

- **[docs/standards/build_integration.md](docs/standards/build_integration.md)** - Consumer/integrator build contract: direct-CMake switches, required variables, packaging and consumption (CMake, pkg-config)
- **[docs/standards/yocto_integration.md](docs/standards/yocto_integration.md)** - Yocto recipe, package split and developer workflows

- **[tests/README.md](tests/README.md)** - On-demand build verification
  - `tests/smoke/smoke_test.sh` - exercises the `all`, `manifest` and per-version build paths

## Copyright and License

**RDK-HALIF-AIDL** is Copyright 2024 RDK Management and licensed under the
Apache License, Version 2.0. See the LICENSE and NOTICE files in the top-level
directory for further details.
