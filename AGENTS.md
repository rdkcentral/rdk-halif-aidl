# RDK HAL AIDL Agent Instructions

This codebase defines **RDK Hardware Abstraction Layer interfaces using Android AIDL** for embedded platforms. Each HAL module exposes hardware functionality via IPC using Android Binder for Linux.

## ⚠️ Critical Rules - Read First

**NEVER:**
- Run CMake directly in module subdirectories (always use root with `-DINTERFACE_TARGET=<module>`)
- Use `@return` in Doxygen comments (always use `@returns`)
- Introduce custom logging frameworks (only use syslog-ng macros)
- Edit a released version (`<module>/<version>/`), or a component's `version:` in `metadata.yaml`
- Commit generated C++ from `current/include/` or `current/src/` (`halcompat/current/include/halcompat.h` is written by hand and is committed)
- Omit `@VintfStability` annotation on AIDL interfaces
- Use development scripts (`build_binder.sh`, `build_interfaces.sh`) in production/Yocto builds
- Use British English alternatives to UK English spelling in documentation

**AI tool attribution:** do not allow it in a commit message or a PR, and do not add it to either. That means no "Generated with …" footer and no `Co-authored-by:` trailer naming an AI tool or an `anthropic.com` address. When reviewing a PR, flag any you find in its description or commits.

**ALWAYS:**
- Annotate all AIDL interfaces with `@VintfStability`
- Use UK English spelling in comments and documentation
- Validate and build before committing AIDL changes (`./scripts/validate_aidl.sh <module>`, `./build_modules.sh <module>`)
- Give every PR exactly one change class label; a breaking change is `Major Change`
- Include `serviceName` constant in main AIDL interfaces
- Use lowercase with dots for service names (`"boot"`, `"sensor.motion"`)

## Commands and Skill

`skills/halif/SKILL.md` says how to change an interface, add a component and build; read it before doing any of these. `COMMANDS.md` lists every script with the `xts halif` command that runs it; either way is fine.

```bash
# Script                                  # xts command
./scripts/setup.sh                        # xts halif setup (once per checkout)
./scripts/validate_aidl.sh bootreason     # xts halif interface validate bootreason
./build_modules.sh bootreason             # xts halif build modules bootreason
```

## Project Overview

- **RDK-HALIF-AIDL** standardizes hardware abstraction layers (HALs) using Android AIDL and Binder IPC for embedded platforms
- The codebase is organized by hardware domain (e.g., `audiodecoder`, `deviceinfo`, `hdmioutput`), each with a `current/` versioned subdirectory
- All HAL interfaces are defined in `.aidl` files and built into C++ code using the AIDL compiler
- **Client-Server Model**: Clients interact with HAL services via AIDL-generated proxies; services implement AIDL skeletons. Communication is via Binder IPC

## Architecture Overview

### Module Organization

- **HAL Modules**: Each directory (`boot/`, `videodecoder/`, `audiosink/`, etc.) contains one HAL component
- **Versioning**: `current/` holds the interface in development. Each release adds an immutable `<version>/` directory (e.g. `0.3.0.0/`)
- **Package Structure**: All AIDL interfaces use `com.rdk.hal.*` package namespace
- **Service Registration**: Each HAL registers with AIDL Service Manager using predefined `serviceName` constants
- **@VintfStability**: All AIDL interfaces MUST be annotated with `@VintfStability` for vendor interface stability

### Service Boundaries

Each hardware domain is a separate service/module. See `docs/introduction/aidl_and_binder.md` and `docs/introduction/the_software_stack.md` for diagrams and details.

## Module Structure Pattern

Every HAL module follows this exact structure:

```
{module}/
├── metadata.yaml              # Component identity, version, status
├── current/                   # Interface in development
│   ├── interface.yaml         # Module name, sources and imports (required)
│   ├── hfp-{module}.yaml      # HAL Feature Profile (capabilities)
│   ├── docs/                  # Specification
│   ├── com/rdk/hal/{module}/  # AIDL interface definitions
│   │   ├── I{Module}Manager.aidl  # Manager interface (complex modules)
│   │   ├── I{Module}.aidl         # Main interface (stateless for simple)
│   │   ├── Capabilities.aidl      # Runtime capability discovery
│   │   └── *.aidl                 # Supporting types/enums/listeners
│   └── include/  src/         # Generated C++ (gitignored)
└── {version}/                 # Released snapshot, with its generated C++ committed
```

## Key Development Patterns

### AIDL Interface Design

- **Main Interface**: `I{Module}.aidl` with `serviceName` constant for binder registration
- **Manager Pattern**: Complex modules may use `I{Module}Manager.aidl` to manage multiple resource instances
- **Stateless**: Simple interfaces have no open/close lifecycle - each call is independent
- **Capabilities Pattern**: `getCapabilities()` method returns supported features at runtime
- **Error Handling**: Use AIDL exceptions, not return codes
- **@VintfStability**: MUST be present on all AIDL interfaces

### Service Names & Packages

**Service Naming Convention:**
- Format: `{module}` or `{category}.{module}` (typically lowercase with dot separators)
- Simple modules: `"boot"`, `"cec"`, `"panel"` (some modules may use `"Boot"` - check existing implementation)
- Categorized modules: `"sensor.motion"`, `"sensor.thermal"`, `"broadcast.tuner"`
- Use the module directory path with dots instead of slashes
- **Important**: Match the existing convention in the module you're working with

```aidl
// Standard pattern in main interfaces
package com.rdk.hal.bootreason;

@VintfStability
interface IBootReason {
    const @utf8InCpp String serviceName = "BootReason";  // Note: Check module's existing convention
    // ...
}

// Categorized module example
package com.rdk.hal.sensor.motion;

@VintfStability
interface IMotionSensorManager {
    const @utf8InCpp String serviceName = "sensor.motion";
    // ...
}
```

### HAL Feature Profile (HFP)

Each `hfp-{module}.yaml` declares static capabilities:

```yaml
{Module}:
  interfaceVersion: current
  supported{Features}:    # Maps to runtime Capabilities
    - FEATURE_ONE
    - FEATURE_TWO
```

**Notes**:
- HFP defines the maximum capabilities of the module from the API definition
- Capabilities will be tailored per platform later
- HFP Service naming `{Module}` is preferred across all HAL Feature Profiles
- HFP Validation Schema will be added beside the best case HFP files

## Build System

### Two-Stage Architecture

**Stage 1 (Development Only)**: Binder SDK setup
- Run `./build_binder.sh` to build Android Binder SDK (libbinder, AIDL compiler)
- Installs to `out/target/` with `.sdk_ready` marker
- Only needed for interface authors modifying AIDL files
- **NOT used in production builds** (Yocto provides SDK via `linux-binder` recipe)

**Stage 2 (Development & Production)**: HAL module compilation
- Development: `./build_interfaces.sh <module>` - generates C++ from AIDL + compiles
- Production: CMake directly - compiles the C++ committed in each released `{module}/{version}/`

### Production Workflow (Yocto/BitBake)

**Prerequisites:**
- Binder SDK from Yocto recipe: `DEPENDS = "linux-binder"`
- The generated C++ committed in each released `{module}/{version}/`

**Build Pattern:**
```bash
# Compiler and flags MUST be passed via environment variables
CC="${CC}" CXX="${CXX}" \
CFLAGS="${CFLAGS}" CXXFLAGS="${CXXFLAGS}" LDFLAGS="${LDFLAGS}" \
cmake -S . -B build \
      -DINTERFACE_RELEASE_FILE=versions_released.yaml \
      -DCMAKE_PREFIX_PATH=${STAGING_DIR}/usr

cmake --build build
cmake --install build
```

**Output:** `out/target/lib/rdk-halif-aidl/*.so` and `out/build/include/*`

**Key Difference:** Production NEVER runs AIDL compiler - only compiles pre-generated C++

**Compiler Configuration:**

The build system **requires** compiler and flags to be specified via environment variables for cross-compilation:

- **`CC`** - C compiler (mandatory for cross-compilation)
- **`CXX`** - C++ compiler (mandatory for cross-compilation)
- **`CFLAGS`** - C compiler flags (e.g., `-O2 -march=armv7-a`)
- **`CXXFLAGS`** - C++ compiler flags (e.g., `-O2 -std=c++17`)
- **`LDFLAGS`** - Linker flags (e.g., `-Wl,--hash-style=gnu`)

CMake automatically detects and applies these variables. Yocto provides them automatically.

### Required CMake Variables

- `INTERFACE_TARGET`: Optional single module to build (e.g., "bootreason", "videodecoder"); leave unset to build the release manifest
- `INTERFACE_VERSION`: Version of `INTERFACE_TARGET` (default: "current")
- `INTERFACE_RELEASE_FILE`: Component version manifest (default: `versions_released.yaml`)
- `AIDL_EXECUTABLE`: Optional path to the `aidl` executable; required only when building `current` interfaces

Each selected module version declares its dependency versions in
`<module>/<version>/interface.yaml`.

### Default AIDL Compiler Flags

Set in `CMakeModules/CompileAidl.cmake`:
- `--min_sdk_version=33`
- `--structured`
- `--stability=vintf`

### Building One Module

Modules have no `CMakeLists.txt` in `current/`. The root CMake build creates each module's library target and reads its dependencies from `interface.yaml`. Run it from the repository root:

```bash
cmake -S . -B build -DINTERFACE_TARGET=<module>
cmake --build build
```

### Production Build (Yocto/BitBake)

**Purpose**: Build HAL interface libraries for deployment on embedded devices.

**Key Differences from Development Build**:
- **NO interface generation**: Uses the C++ committed in each released `{module}/{version}/`
- **NO AIDL compiler needed**: Only requires C++ compiler and CMake
- **Binder SDK dependency**: `DEPENDS = "linux-binder"` in Yocto recipe

**Binder SDK Dependency**:
- The `linux-binder` Yocto recipe builds `build-tools/linux_binder_idl/`
- Provides: `libbinder.so`, `libutils.so`, `liblog.so`, headers
- Automatically staged to `${STAGING_DIR}/usr` by Yocto dependency system
- See `build-tools/linux_binder_idl/BUILD.md` for complete recipe documentation

**Production Build Example**:
```bitbake
DEPENDS = "linux-binder"

do_configure() {
    cmake -S ${S} -B ${B} \
          -DINTERFACE_RELEASE_FILE=${S}/versions_released.yaml \
          -DCMAKE_PREFIX_PATH=${STAGING_DIR}${prefix}
}
```

**Important**: Development scripts (`build_binder.sh`, wrapper scripts) are NOT used in production. Production uses direct CMake with Yocto dependency management.

**Binder SDK Production Build Requirements**:
- When building `linux-binder` (Binder SDK) with `BUILD_HOST_AIDL=OFF` (production mode):
  - Pre-generated binder AIDL stubs exist in `binder_aidl_gen/` (already committed)
  - CMakeLists.txt automatically uses pre-generated code when `BUILD_HOST_AIDL=OFF`
  - **No AIDL compiler needed** - build uses committed C++ code
- For cross-compilation: Use standard Yocto toolchain variables (`CC`, `CXX`, `CFLAGS`, etc.)

## Cross-Module Dependencies

### Module-Local Types

Every type a module uses is defined in that module's own package (`com.rdk.hal.<module>`), including `State`, `PropertyValue` and `AVSource`. No module imports a shared base package; where two modules need the same shape, each defines its own copy.

### Module Interdependencies

A module that uses another module's types lists it under `imports` in its `interface.yaml`:

```yaml
# Example from audiosink/current/interface.yaml
imports:
  - audiodecoder@current
```

## Logging & Diagnostics

### Logging Policy

- All interface and wrapper layers **MUST** use the platform's `syslog-ng` via the standard POSIX `syslog()` API
- Use macros from a shared logging header for consistent log levels (see `vsi/filesystem/current/docs/logging_system.md`):
  - `LOG_CRIT`, `LOG_ERR`, `LOG_WARNING`, `LOG_NOTICE` (always enabled)
  - `LOG_INFO`, `LOG_DEBUG` (controlled by `ENABLE_LOG_INFO`, `ENABLE_LOG_DEBUG` build flags)
- Log verbosity is controlled by build flags. Production builds log NOTICE and above; debug builds enable INFO/DEBUG
- **NO custom logging frameworks**: Do not introduce new logging systems; use syslog-ng macros only
- Vendor implementations may use their own internal logging, but wrapper layers **MUST** use syslog-ng

### Logging Best Practices

- Log at appropriate levels (CRIT for critical failures, ERR for errors, WARNING for warnings, etc.)
- Include module/component context in log messages
- Avoid excessive DEBUG logging in hot paths
- See `vsi/filesystem/current/docs/logging_system.md` for detailed patterns

## Documentation Structure

- **Interface Docs**: `{module}/current/docs/` contains detailed HAL specifications
- **Generated Docs**: MkDocs site at `https://rdkcentral.github.io/rdk-halif-aidl/`
- **Requirements**: Each HAL doc includes numbered requirements (e.g., `HAL.{Module}.1`)
- **Architecture**: `docs/introduction/aidl_and_binder.md` – IPC and AIDL architecture
- **Build Workflow**: `docs/introduction/interface_generation.md` – Build/generation workflow
- **Software Stack**: `docs/introduction/the_software_stack.md` – Software stack overview
- **Naming Standards**: `docs/key_concepts/hal/hal_naming_conventions.md`

## Doxygen Documentation Standards

### Comment Tags

- **@brief**: One-line summary of the function/type
- **@param**: Document each parameter (use `@param[in]` or `@param[out]` for clarity)
- **@returns**: Overview description of what is returned (general statement). **ALWAYS use @returns, NEVER @return** (a function "returns" not "return")
- **@retval**: Document each specific return value (e.g., `@retval true Success`, `@retval false Failure`)
- **@exception**: Document exceptions that may be thrown

**Note:** Never use `@details` - any text after `@brief` is automatically considered detailed description.

### Return Value Documentation Pattern

For boolean returns or enums with multiple possible values:

```aidl
/**
 * @brief Enable feature X.
 * @param enabled True to enable, false to disable.
 * @returns Success flag indicating configuration status.
 * @retval true Feature enabled successfully.
 * @retval false Feature not supported or invalid state.
 * @exception binder::Status EX_ILLEGAL_STATE if not in valid state.
 */
boolean enableFeature(in boolean enabled);
```

For simple returns:

```aidl
/**
 * @brief Get the current state.
 * @returns Current state (e.g. STARTED, STOPPED, ERROR).
 */
State getState();
```

### General Guidelines

- **ALWAYS use @returns** (never @return): Functions "returns" values, not "return" values
- Use **@returns** for overview + **@retval** for each specific value when multiple outcomes exist
- Use **@returns** alone for simple single-value returns (no @retval needed)
- Always document exceptions with **@exception**
- Keep descriptions concise but complete
- Avoid redundant type names in @returns descriptions (e.g., avoid "@returns State Current state" - just "@returns Current state")

## Development Workflow

1. **Create New HAL**: Copy existing module structure, update package names
2. **Design AIDL**: Start with main interface, add supporting types
3. **Add @VintfStability**: Ensure all interfaces have `@VintfStability` annotation
4. **Update HFP**: Define static capabilities in `hfp-{module}.yaml` (this is the max capabilities of the module from the API definition, and will be tailored per platform later)
5. **Build**: `./build_modules.sh <module>`
6. **Document**: Follow established documentation patterns in each component's `current/docs/`
7. **Add Logging**: Use syslog-ng macros for all logging

## Testing & Validation

### Testing Levels (L1-L4)

- **Level 1 (L1)**: Component Function Testing - API function testing of individual components
- **Level 2 (L2)**: Component Unit Testing - Focused testing of individual modules in a component
- **Level 3 (L3)**: Component Stimulus Testing - Pre-commit testing using external stimuli
- **Level 4 (L4)**: System Interface Testing (VSI) - Validate interactions with external interfaces and devices

### Implementation Requirements

- HAL implementations must support capabilities declared in HFP
- Use `getCapabilities()` to validate runtime vs. static capability alignment
- Each interface should handle invalid inputs gracefully via AIDL exceptions
- VTS Testing for all modules L1-L4 is defined through documentation and external to this workspace
- HFP Validation Schema: validate against HFP - HFP Schema will be added beside the best case HFP files

## Project Conventions

- **No direct module CMake**: Never run CMake in a module subdir; always use the root
- **No custom logging**: Do not introduce new logging frameworks; use syslog-ng macros only
- **Versioning**: The release creates each `<version>/` directory from `current/`
- **Naming**:
  - Use lowercase with underscores for docs/files (`audio_decoder`)
  - PascalCase for AIDL interfaces (`IAudioDecoder`)
  - Lowercase with dots for service names (`"boot"`, `"sensor.motion"`)
  - Systemd services follow `hal-{module}.service` pattern
- **Documentation**: All build and interface docs are in `docs/` and linked from the main `README.md`
- **UK English**: Use British English spelling in all documentation and comments
- **@VintfStability**: Always annotate AIDL interfaces with `@VintfStability`

## Common Pitfalls

- **Service Names**: Must match exactly between `serviceName` constant and registration (check existing module convention - some use lowercase, some use PascalCase)
- **Package Paths**: AIDL package must align with file directory structure
- **Dependencies**: List every imported module, with its version, under `imports` in `interface.yaml`
- **Versioning**: Always use "current" for active development until interface stabilizes
- **Missing @VintfStability**: All AIDL interfaces MUST have `@VintfStability` annotation
- **Custom Logging**: Never introduce custom logging - always use syslog-ng macros

## Key References

- `docs/introduction/aidl_and_binder.md` – IPC and AIDL architecture
- `docs/introduction/interface_generation.md` – Build/generation workflow
- `docs/introduction/the_software_stack.md` – Software stack overview
- `vsi/filesystem/current/docs/logging_system.md` – Logging policy
- `docs/key_concepts/hal/hal_naming_conventions.md` – Naming standards
- `CMakeModules/CompileAidl.cmake` – AIDL build integration
- `build-tools/linux_binder_idl/BUILD.md` – Binder SDK production build guide (Yocto recipes, cross-compilation, runtime setup)
- Example modules: `audiodecoder/current/`, `deviceinfo/current/`, `bootreason/current/`

## Versioning & Compatibility

- A component's version is `<era>.<major>.<minor>.<bugfix>`. The release sets it from the change class of the merged PRs.
- In era `0`, a breaking change is allowed and bumps the major. From era `1`, only additions are allowed.
- Additions go at the end: methods of an interface, fields of a parcelable. Enum values and new types can also be added.
- Removing, renaming, changing or reordering anything is breaking, and so is adding an arm to a union.

### Client Version Discovery

Clients should check server version and adapt behavior:

```cpp
if (halcompat::atLeast(bootService, 0, 3, 0)) {  // release 0.3.0.0 added it
    bootService->newMethod();
} else {
    bootService->oldMethod();
}
```

### Documentation

- **Versioning Guide**: [docs/standards/versioning-guide.md](docs/standards/versioning-guide.md) - Complete versioning strategy and workflow
- **Client Patterns**: [docs/standards/client-patterns.md](docs/standards/client-patterns.md) - Version discovery and graceful degradation patterns
- **Examples**: [examples/aidl_versioning/](examples/aidl_versioning/) - Working multi-version examples

## Common Error Messages

| Error | Cause | Solution |
|-------|-------|----------|
| `aidl compiler not found` or `AIDL toolchain not found` | Binder SDK not built | `./scripts/setup.sh` |
| `Package path mismatch` | AIDL package doesn't match directory | Ensure `package com.rdk.hal.X` matches `com/rdk/hal/X/` path |
| `serviceName not found` | Missing service name constant | Add `const @utf8InCpp String serviceName = "module"` to main interface |
| `@VintfStability missing` | Annotation missing | Add `@VintfStability` above interface declaration |
| Binder SDK ARM build: "uses VFP register arguments" linker error | Yocto toolchain file conflicts with CFLAGS | Ensure CMAKE_TOOLCHAIN_FILE is unset or compatible with manual CFLAGS/LDFLAGS |
| Binder SDK build: "No shared libraries found" | CMake configure or build failed | Check CMake output for compilation/linking errors; script now fails loudly |

## Contribution Guidelines

- **English Dictionary**: Use UK English spelling in comments and documentation
- **Code Style**: Follow existing code patterns for consistency
- **Pull Requests**: Target `develop` branch with descriptive titles and linked issues
- **Reviews**: Ensure at least one approval from a core maintainer before merging
- **Testing**: VTS Testing for all modules L1-L4 is defined through documentation and external to this workspace
