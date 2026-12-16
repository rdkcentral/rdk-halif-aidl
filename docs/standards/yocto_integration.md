# Yocto Integration

How the RDK HAL AIDL interface libraries are built, packaged and consumed in a
Yocto build. For the underlying CMake build and the non-Yocto consumption
options, see [Build Integration](build_integration.md).

**Named `-aidl` throughout** (recipe, packages, install paths) so nothing here is
confused with the legacy C HAL (`rdk-halif-*`) it coexists with during
migration.

## Build Inputs and Packages

| Item | Purpose |
| ---- | ------- |
| `rdk-halif-aidl.bb` in [`rdkcentral/meta-binder`](https://github.com/rdkcentral/meta-binder) | Builds this repository's root CMake project and packages the result ([PR 24](https://github.com/rdkcentral/meta-binder/pull/24)) |
| Baseline release files | Approved interface/version selections, supplied as build manifests; see the [Baseline Release Guide](../governance/baseline-releases.md) |
| `HALIF_AIDL_INTERFACE_VERSION_APPENDS` | `local.conf` variable that adds extra interface versions to a build |

## Build and Packaging

CMake reads a manifest of interfaces and versions, builds each of them and
installs everything into a single install directory. The recipe splits that
directory into packages:

- `rdk-halif-aidl-<interface>-v<version>` — the runtime package of one interface
  version, for example `rdk-halif-aidl-indicator-v0-1-0-0`;
- `rdk-halif-aidl-dev` — depends on all the `-dev` packages, so a consumer only
  needs this aggregate development package when assembling an SDK. A recipe's
  `DEPENDS` names the producing recipe, as shown below.

Vendor and middleware baselines are independently versioned and adopted. A
vendor baseline selects one version of each included interface; a middleware
baseline may make several versions available to its consumers. Availability in
the build sysroot does not require installation on a device.

## Production Image Requirements

The meta build must separate development artefacts from runtime dependencies.
These requirements apply to Yocto and other packaging systems alike; the
package names above are the Yocto integration's current convention.

| Destination | Required contents |
| --- | --- |
| Development sysroot | Headers, CMake packages, pkg-config metadata and libraries needed to build the selected consumers. Installed sources and static archives are development artefacts, not runtime requirements. |
| Device image | The complete runtime dependency closure of the selected consumers, including their interface shared libraries and required Binder and C++ runtime dependencies. Unused interface versions must not be installed. |

Development-only headers, sources, static archives and build metadata belong
in the sysroot or SDK, not the production device image.

An image must contain the architecture variant each consuming process needs.
Two processes may require different versions or different ELF classes; packaging
must preserve both when required, without overwriting either. Each process must
still use only one version of a given interface, including transitive
dependencies. Header-only components and statically linked bindings do not
require separate interface runtime libraries.

Installation paths are configurable, not fixed across products. The build
exports their configured locations through CMake and pkg-config; packaging must
preserve version separation and ensure that the target loader resolves the
intended libraries and their dependencies. Build-host and sysroot paths must
not become runtime lookup paths on the device.

The install tree is therefore not an image manifest. Package and image
dependency resolution must install everything needed at runtime and exclude
unused interface versions, even when the baseline makes more versions available.
This keeps image contents tied to actual consumers rather than to the full SDK.

## Consuming the Interfaces

Add the build dependency and declare the interface runtime packages the
component uses. Preserve its other runtime dependencies and the dependencies
inferred from linked shared libraries; do not clear `RDEPENDS:${PN}` to remove
an unwanted umbrella-package dependency.

```bitbake
DEPENDS += "libbinder rdk-halif-aidl"

RDEPENDS:${PN} += "rdk-halif-aidl-indicator-v0-1-0-0"
```

The component's own build then links with CMake or pkg-config; see
[Consuming the interfaces](build_integration.md#consuming-the-interfaces).
An explicit dependency is particularly important for libraries loaded
dynamically, which automatic shared-library dependency scanning may not find.
Do not install an aggregate runtime package that pulls in unused versions.

## Adopting a Baseline

The layer owner selects and approves a baseline; Release Management validates
and publishes it under the [Baseline Release Guide](../governance/baseline-releases.md).
The integration must pin that baseline and its identified source revisions,
feed its selected versions into the root CMake build, and select runtime
packages from the actual consumers. Building every available version does not
justify shipping every version.

For middleware, retaining an older version in the baseline keeps it available
to consumers still built against it. For the vendor layer, adopting another
version replaces that interface's selection. Neither change is a published
baseline until it passes the release gate.

## Development Overrides

`HALIF_AIDL_INTERFACE_VERSION_APPENDS` in `local.conf` adds versions for local
experiments. An override is not an approved baseline change and must not
silently alter a production release's inputs. Trying `current` also requires
the AIDL compiler; published production baselines contain released snapshots
only.
