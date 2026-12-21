# AIDL Client Implementation Guidelines

## Overview

This page defines what a client of an RDK HAL AIDL service has to do at runtime: how it checks the service's version,
gates methods added in later releases, handles errors, and behaves when it holds an exclusive resource.

Worked code — compatibility checks, gating, error handling, capability queries, unknown enum values, service death,
client tokens and testing — is in [AIDL Client Patterns](client-patterns.md). Where the two pages differ, this page is
correct.

## Client Obligations

Requirements are numbered `HAL.CLIENT.n` and are intended to be checkable in
review. **Shall** is a requirement; **should** is a strong recommendation that needs a recorded reason to deviate from.
The service-side counterparts are in the
[AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md).

`halcompat.h` is required only against a component that has not frozen (`0.x.y.z`) or a development build of
`current/`. Against a frozen component a client does not need it: the standard `getInterfaceVersion()` checks in this page
are sufficient, exactly as on Android.

### Version and compatibility

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.CLIENT.1** | A client shall read the service's interface version once at connection, before its first functional call. | `getInterfaceVersion()`, as on Android, or optionally `halcompat.h`. `halcompat::isCompatible()` accepts any server of the client's family — the same major before the freeze, any frozen release after it — including an older one; gate what was added later (**HAL.CLIENT.3**). In the repository C++ backend, a version value less than `1` means the RPC failed and the connection shall be refused. |
| **HAL.CLIENT.2** | A production client shall treat `"notfrozen"` from a service as a deployment error, not as a newest-possible version. | `getInterfaceHash()` returns `"notfrozen"` only from a development build of `current/`. |
| **HAL.CLIENT.3** | A client shall gate every call to a method added after its own baseline on the release that added it, and shall never gate across a major. | Compare `getInterfaceVersion()` with the Android ordinal: `>= 3` for `1.0.2.0`, or use `halcompat::atLeast(service, 1, 0, 2)`. See [Version Encoding](versioning-guide.md#version-encoding). |
| **HAL.CLIENT.4** | A client shall distinguish a missing transaction (the method does not exist) from `EX_UNSUPPORTED_OPERATION` (it exists but the platform does not offer it) and from any other failure, which is a real error. | Android NDK exposes this as `STATUS_UNKNOWN_TRANSACTION`; the repository C++ backend exposes it as `Status::EX_TRANSACTION_FAILED` with `transactionError() == UNKNOWN_TRANSACTION`. See [Client Usage of Stable AIDL](../whitepapers/client_usage_of_stable_aidl.md). |
| **HAL.CLIENT.5** | A client shall tolerate an unrecognised enum value or union tag from a newer service: ignore the entry, or fall back. Never assert. | This is the price of enum and union extensibility. |
| **HAL.CLIENT.6** | A client shall consult `getCapabilities()` before using optional functionality, and shall request only what is advertised. | Version and capability are different questions: the method may exist while the hardware cannot do it. |
| **HAL.CLIENT.7** | A client shall treat version and hash as per-connection state: probe on connect, log once, never cache across a reconnection or a process restart. | |
| **HAL.CLIENT.8** | A client shall not key behaviour on anything documented as having no semantics. | The implementation name, and `IBroadcastClientToken.getWhoAmI()`, are diagnostics. |
| **HAL.CLIENT.9** | A production client shall link a pinned snapshot library, not `current`. | `libbroadcast-v0.1.0.0-cpp.so`, not `libbroadcast-vcurrent-cpp.so`. |
| **HAL.CLIENT.10** | A client shall not depend on behaviour the interface does not specify — undocumented ordering, timing, or the previous implementation's quirks. | Unspecified behaviour is the next release's freedom. |

The following example is illustrative: it assumes Broadcast has frozen, which it has not yet done.

```cpp
#include <binder/IServiceManager.h>
#include <com/rdk/hal/broadcast/IBroadcastManager.h>

using com::rdk::hal::broadcast::IBroadcastManager;
using com::rdk::hal::broadcast::frontend::IFrontend;

android::sp<IBroadcastManager> manager = android::interface_cast<IBroadcastManager>(
    android::defaultServiceManager()->checkService(
        android::String16(IBroadcastManager::serviceName().c_str())));
if (manager == nullptr) {
    return false;
}

// Read once per connection (HAL.CLIENT.1, HAL.CLIENT.7).
// Generated C++ returns -1 if this RPC fails.
const int32_t version = manager->getInterfaceVersion();
if (version < 1) {
    return false;
}
const std::string hash = manager->getInterfaceHash();
if (hash == "-1" || hash == "notfrozen") {
    return false; // failed hash RPC or production deployment error (HAL.CLIENT.2)
}

// In the baseline this client supports: always safe.
std::vector<IFrontend::Id> frontendIds;
if (!manager->getFrontendIds(&frontendIds).isOk()) {
    return false;
}

// Added by a later additive release: gated on the release that added it (HAL.CLIENT.3).
if (version >= 3) {        // 1.0.2.0 (V3)
    manager->methodAddedIn_1_0_2_0(/* ... */);
}
```

### Exclusive claims and Binder death

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.CLIENT.11** | A client shall create exactly one client token, pass the same instance to every acquiring call, and keep it alive for as long as it holds any claim. | Dropping the token releases the claims. |
| **HAL.CLIENT.12** | The token shall be hosted in the process whose lifetime the claim should follow. | Hosting it elsewhere — a helper process, a shared daemon — makes the claim outlive the client that uses it. |
| **HAL.CLIENT.13** | A client shall link to the service's death, and shall treat service death as invalidating the entire object graph obtained from it. | Rediscover IDs, reacquire every controller and provider, rebuild. Never reuse an old ID or proxy, even if the numbers look unchanged. |

## Related Pages

!!! tip "Related Pages"
    - [AIDL Client Patterns](client-patterns.md)
    - [AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md)
    - [AIDL Interface Specification Guidelines](aidl_interface_guidelines.md)
    - [AIDL Versioning Guide](versioning-guide.md)
    - [Client Usage of Stable AIDL](../whitepapers/client_usage_of_stable_aidl.md)
