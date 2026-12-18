# HAL Compatibility Helper

`halcompat.h` is the header-only client adapter for RDK HAL AIDL services. A
client resolves a service and decides compatibility through it.

!!! important "Required only before the freeze"
    `halcompat.h` is required while a component is in the specification phase
    (`0.x.y.z`) or a client is built against an unfrozen `current/`. Once the
    component is frozen at `1.0.0.0`, it is **not required**: clients use the
    standard Stable AIDL `getInterfaceVersion()` check, exactly as on Android.
    A client may keep using `halcompat.h` after the freeze, but nothing may
    require it.
 The compatibility rules
it applies are defined in the
[AIDL Versioning Guide](../standards/versioning-guide.md#client-compatibility-checks);
the adapter pattern it implements is the
[Client Usage of Stable AIDL](../whitepapers/client_usage_of_stable_aidl.md)
whitepaper.

```mermaid
sequenceDiagram
    participant Client
    participant halcompat as halcompat.h
    participant SM as servicemanager
    participant HAL as HAL service

    Client->>halcompat: getService<I>()
    halcompat->>SM: checkService(I::serviceName())
    SM-->>halcompat: binder or null
    halcompat-->>Client: sp<I>

    Client->>halcompat: isCompatible(service)
    halcompat->>HAL: getInterfaceHash()
    HAL-->>halcompat: hash
    halcompat->>HAL: getInterfaceVersion()
    HAL-->>halcompat: version
    halcompat-->>Client: same family as I::VERSION, or not

    Client->>halcompat: atLeast(service, era, major, minor)
    halcompat-->>Client: server release >= feature release, or not
```

## Files

| Path | Role |
|---|---|
| `halcompat/current/include/halcompat.h` | Maintained in-development header. Staged by `./build_modules.sh all` at `out/build/include/halcompat/current/include/halcompat.h`. |
| `halcompat/<version>/include/halcompat.h` | Released copy, cut by `scripts/release.sh` with the rest of the cohort. Staged at `out/build/include/halcompat/<version>/include/halcompat.h`. |

The standard CMake installation places the header at
`<prefix>/include/halcompat/<version>/halcompat.h`. Both single-component and
manifest builds support `current` and released versions. The existing
`./release.sh stage halcompat` workflow copies the include tree into a versioned
snapshot; it does not generate bindings or build a library.

Clients can use the installed CMake target:

```cmake
find_package(RdkHalifAidlHalcompat CONFIG REQUIRED)
target_link_libraries(client PRIVATE RdkHalifAidl::Halcompat-vcurrent)
```

For `current`, select the installed
`<libdir>/cmake/RdkHalifAidlHalcompat-current` directory with
`RdkHalifAidlHalcompat_DIR`. For a released snapshot, supply its four-part
version and `EXACT` to `find_package()` and use the matching target suffix
instead of `vcurrent`. Add both the HAL installation and Binder SDK to
`CMAKE_PREFIX_PATH`.

The equivalent pkg-config package is
`rdk-halif-aidl-halcompat-<version>`, for example:

```sh
pkg-config --cflags --libs rdk-halif-aidl-halcompat-current
```

Add the installation's `<libdir>/pkgconfig` directory to `PKG_CONFIG_PATH`.
Both package formats provide the include path and Binder dependencies
(`libbinder`, `libutils`); neither requires a halcompat library.

## API

All functions live in `namespace com::rdk::hal::halcompat` and take the
generated interface type `I` as their template parameter.

| Function | Returns | Behaviour |
|---|---|---|
| `getService<I>()` | `android::sp<I>` | Resolves `I::serviceName()` through `checkService()`. Null when the service is not registered; it does not wait. |
| `isCompatible(service, allowUnfrozen = false)` | `bool` | `false` for a null service or a failed hash or version RPC. A `"notfrozen"` hash returns `allowUnfrozen`. Otherwise `true` when the server is in the same family as the client's compiled `I::VERSION` — both frozen ordinals (`1`–`999`), or pre-freeze values (`1000` and up) with the same major — whether its release is older or newer. A server at exactly `I::VERSION` must also report `I::HASHVALUE`. A client compiled against unfrozen headers (`I::HASHVALUE` is `"notfrozen"`) also returns `allowUnfrozen`. |
| `atLeast(service, era, major, minor = 0, bugfix = 0, allowUnfrozen = false)` | `bool` | `true` when the server's release is the named release or newer, within that release's family. Name the release, not the number the service reports: `atLeast(service, 1, 0, 3)` opens for Android ordinal `4` and above, `atLeast(service, 0, 2, 1)` for packed `2010` within major `2`. Gate every method added after the oldest release the client supports. A cross-major gate in era 0 is never reached because `isCompatible()` fails first. |

```cpp
#include <halcompat.h>
#include <com/rdk/hal/bootreason/IBootReason.h>

using com::rdk::hal::bootreason::IBootReason;
namespace hc = com::rdk::hal::halcompat;

auto service = hc::getService<IBootReason>();
if (!hc::isCompatible(service)) {
    return;                              // absent, unfrozen, or another family
}
if (hc::atLeast(service, 0, 2, 1)) {     // release 0.2.1.0 added newMethod()
    service->newMethod();
}
```
