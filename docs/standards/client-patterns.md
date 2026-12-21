# RDK HAL AIDL Client Patterns

## Overview

This guide shows worked code for client applications that consume RDK HAL AIDL interfaces: connecting, checking
compatibility, gating methods added in later releases, handling errors and capabilities, and recovering from Binder
death.

Each pattern implements requirements from the
[AIDL Client Implementation Guidelines](aidl_client_implementation_guidelines.md); the requirement numbers
(`HAL.CLIENT.n`) are given with each pattern. Where this page and the guidelines differ, the guidelines are correct.

The examples use the **cpp backend**, which is what this repository generates: `android::sp<I>`,
`android::binder::Status`, and `I::serviceName()` as a function.

!!! note "Which version check applies"
    - **Before the freeze** (`0.x.y.z`, every component today), a service reports its release packed into an integer
      (`0.2.1.0` reports `2010`). Use `halcompat.h`: `isCompatible()` at connection and `atLeast()` for gates.
    - **After the freeze** (`1.0.<minor>.0`), a service reports the Android ordinal `minor + 1` (`1.0.2.0` reports
      `3`). `halcompat.h` is not required; gate on `getInterfaceVersion()` directly.

    Never compare a pre-freeze service's version with small numbers such as `>= 2`: every packed value is `1000` or
    more, so the gate is always open. See [Version Encoding](versioning-guide.md#version-encoding).

## Basic Client Setup

### Linking Against an Interface

A production client links a pinned snapshot library (`HAL.CLIENT.9`):

```cmake
# CMakeLists.txt
target_link_interfaces_libraries(myclient bootreason-v0.2.0.0-cpp)
```

`bootreason-vcurrent-cpp` is the development build of `current/`. Use it only on development images: it reports the
hash `"notfrozen"`, which a production client refuses (`HAL.CLIENT.2`).

### Getting a Service Connection

```cpp
#include <binder/IServiceManager.h>
#include <com/rdk/hal/bootreason/IBootReason.h>

using com::rdk::hal::bootreason::IBootReason;

android::sp<IBootReason> getBootService() {
    return android::interface_cast<IBootReason>(
        android::defaultServiceManager()->checkService(
            android::String16(IBootReason::serviceName().c_str())));
}
```

`halcompat::getService<IBootReason>()` does the same in one call.

## Version Discovery Patterns

### Pattern 1: Check Compatibility at Connection (before the freeze)

`HAL.CLIENT.1`, `HAL.CLIENT.2`, `HAL.CLIENT.7`. Read the version once, before the first functional call, and refuse
a service that is absent, a development build, or from a different major:

```cpp
#include <halcompat.h>
#include <com/rdk/hal/bootreason/IBootReason.h>

using com::rdk::hal::bootreason::IBootReason;
namespace hc = com::rdk::hal::halcompat;

class BootClient {
public:
    bool connect() {
        mService = hc::getService<IBootReason>();
        if (!hc::isCompatible(mService)) {
            // Absent, "notfrozen", a different major, or a mislabelled build: refuse.
            ALOGE("bootreason: no compatible service (client built against %d)", IBootReason::VERSION);
            mService = nullptr;
            return false;
        }
        ALOGI("bootreason: connected to v%d (hash %s)",
              mService->getInterfaceVersion(), mService->getInterfaceHash().c_str());
        return true;
    }

private:
    android::sp<IBootReason> mService;
};
```

An older service of the same major is compatible; gate what it lacks with Pattern 3.

### Pattern 2: Read the Version at Connection (after the freeze)

`HAL.CLIENT.1`, `HAL.CLIENT.2`, `HAL.CLIENT.7`. Once the component is frozen, the standard Stable AIDL check is
enough:

```cpp
bool BootClient::connect() {
    mService = getBootService();
    if (mService == nullptr) {
        return false;
    }
    const std::string hash = mService->getInterfaceHash();
    if (hash == "-1" || hash == "notfrozen") {
        ALOGE("bootreason: interface hash RPC failed or development build in production");
        mService = nullptr;
        return false;
    }
    mServerVersion = mService->getInterfaceVersion();   // e.g. 3 for 1.0.2.0
    if (mServerVersion < 1) {                           // the version RPC failed
        mService = nullptr;
        return false;
    }
    return true;
}
```

The version is per-connection state: keep it in the client object, and read it again after every reconnection
(Pattern 7). Never assume a version when the read fails.

## Gating and Graceful Degradation

### Pattern 3: Gate Methods Added Later

`HAL.CLIENT.3`. Decide once per connection which later additions the service has, from the release that added each
one, and keep that decision in one place. The methods below are hypothetical additions to illustrate the pattern.

```cpp
struct BootFeatures {
    bool bootCauseHistory = false;   // added in 0.2.1.0 (before the freeze)
};

BootFeatures discoverFeatures(const android::sp<IBootReason>& service) {
    BootFeatures f;
    f.bootCauseHistory = hc::atLeast(service, 0, 2, 1);
    return f;
}
```

After the freeze the same gate is a plain comparison with the Android ordinal, or `atLeast()` if the client keeps
`halcompat.h`:

```cpp
f.bootCauseHistory = (serverVersion >= 3);          // added in 1.0.2.0 (V3)
// equivalent: hc::atLeast(service, 1, 0, 2)
```

Call a gated method only when its flag is set, and fall back explicitly otherwise:

```cpp
std::vector<BootCause> BootClient::bootCauseHistory() {
    if (!mFeatures.bootCauseHistory) {
        BootCause cause;
        if (mService->getBootCause(&cause).isOk()) {
            return {cause};                         // older service: latest cause only
        }
        return {};
    }
    std::vector<BootCause> history;
    callChecked(mService->getBootCauseHistory(&history), "getBootCauseHistory");
    return history;
}
```

Do not call a newer method first and fall back on failure: gate it in advance. A gate never crosses a major.

## Error Handling

### Pattern 4: Distinguish Missing Methods from Unsupported Features

`HAL.CLIENT.4`. A Binder call can fail in three different ways, and each means something different:

| Status | Meaning | Client response |
|---|---|---|
| C++: `exceptionCode() == EX_TRANSACTION_FAILED` and `transactionError() == UNKNOWN_TRANSACTION`; NDK: `getStatus() == STATUS_UNKNOWN_TRANSACTION` | The method does not exist on this service: it is older than the client or a transaction was missed. | A missed gate (Pattern 3). Treat the feature as absent. |
| `exceptionCode() == EX_UNSUPPORTED_OPERATION` | The method exists, but this platform does not offer it. | Treat as not available here; do not change the version assumption. |
| Anything else | A real error: `EX_ILLEGAL_ARGUMENT`, `EX_ILLEGAL_STATE`, a dead service, … | Report and handle as an error. |

```cpp
enum class CallResult { Ok, MethodMissing, Unsupported, Failed };

CallResult callChecked(const android::binder::Status& status, const char* op) {
    if (status.isOk()) {
        return CallResult::Ok;
    }
    if (status.exceptionCode() == android::binder::Status::EX_TRANSACTION_FAILED
            && status.transactionError() == android::UNKNOWN_TRANSACTION) {
        ALOGW("%s: method not present on this service", op);
        return CallResult::MethodMissing;
    }
    if (status.exceptionCode() == android::binder::Status::EX_UNSUPPORTED_OPERATION) {
        ALOGI("%s: not supported on this platform", op);
        return CallResult::Unsupported;
    }
    ALOGE("%s: %s", op, status.toString8().c_str());
    return CallResult::Failed;
}
```

Binder reports failures through `Status`; it does not throw, so `try`/`catch` around a Binder call catches nothing.

## Optional Feature Usage

### Pattern 5: Capability Query

`HAL.CLIENT.6`. Version and capability are separate questions: a method can exist while the hardware cannot do it.
Ask `getCapabilities()` once per connection and request only what it advertises.

```cpp
bool BootClient::supportsResetType(ResetType type) {
    Capabilities caps;
    if (!mService->getCapabilities(&caps).isOk()) {
        return false;
    }
    return std::find(caps.supportedResetTypes.begin(), caps.supportedResetTypes.end(), type)
        != caps.supportedResetTypes.end();
}
```

An `EX_UNSUPPORTED_OPERATION` from a method the capabilities advertised is a service defect, not a version change.

### Pattern 6: Tolerate Unknown Enum Values and Union Tags

`HAL.CLIENT.5`. A newer service may return an enum value or union member the client was not built with. Ignore it or
fall back; never assert.

```cpp
std::string describe(BootCause cause) {
    switch (cause) {
        case BootCause::WATCHDOG:           return "watchdog";
        case BootCause::MAINTENANCE_REBOOT: return "maintenance";
        // ... values known to this client ...
        default:
            return "unknown (" + std::to_string(static_cast<int32_t>(cause)) + ")";
    }
}
```

## Lifecycle

### Pattern 7: Service Death and Reconnection

`HAL.CLIENT.7`, `HAL.CLIENT.13`. Link to the service's death. When it dies, everything obtained from it is invalid:
IDs, controllers and the version read at connection. Reconnect and rediscover from scratch.

```cpp
class BootClient : public android::IBinder::DeathRecipient {
public:
    bool connect() {
        if (!connectAndCheck()) {                   // Pattern 1 or 2
            return false;
        }
        mFeatures = discoverFeatures(mService);     // Pattern 3
        android::IInterface::asBinder(mService)->linkToDeath(this);
        return true;
    }

    void binderDied(const android::wp<android::IBinder>&) override {
        mService = nullptr;
        mFeatures = {};                             // never reuse the old answer
        scheduleReconnect();                        // calls connect() again
    }
    // ...
};
```

### Pattern 8: Exclusive Claims with a Client Token

`HAL.CLIENT.11`, `HAL.CLIENT.12`. Where an interface binds exclusive claims to a client token, create one token per
process, pass the same instance to every acquiring call, and keep it alive while any claim is held. Illustrative, using
Broadcast:

```cpp
class ClientToken : public BnBroadcastClientToken {
public:
    android::binder::Status getWhoAmI(std::string* _aidl_return) override {
        *_aidl_return = "epg-service";               // diagnostics only (HAL.CLIENT.8)
        return android::binder::Status::ok();
    }
};

// One token for the whole process, held for as long as any claim is.
const android::sp<ClientToken> gToken = android::sp<ClientToken>::make();

android::sp<IFrontendController> controller;
frontend->open(gToken, &controller);                 // null: claimed by another client
```

Do not host the token in a helper process or shared daemon: the claim then outlives the client that uses it.

## Testing Client Code

### Unit Test Example

Test each gate against a service older than the client, and against an unsupported feature:

```cpp
TEST(BootClientTest, OlderServiceUsesFallback) {
    auto service = android::sp<MockBootReason>::make();
    ON_CALL(*service, getInterfaceHash()).WillByDefault(Return(std::string("hash-0.2.0.0")));
    ON_CALL(*service, getInterfaceVersion()).WillByDefault(Return(2000));   // 0.2.0.0
    EXPECT_CALL(*service, getBootCauseHistory(_)).Times(0);                 // gate closed
    EXPECT_CALL(*service, getBootCause(_)).WillOnce(Return(Status::ok()));

    BootClient client(service);
    client.bootCauseHistory();
}

TEST(BootClientTest, OtherMajorIsRefused) {
    auto service = android::sp<MockBootReason>::make();
    ON_CALL(*service, getInterfaceHash()).WillByDefault(Return(std::string("hash-0.3.0.0")));
    ON_CALL(*service, getInterfaceVersion()).WillByDefault(Return(3000));   // 0.3.0.0

    BootClient client(service);
    EXPECT_FALSE(client.connect());
}
```

Version-adaptive VTS tests are covered in the [AIDL Interface Testing Strategy](testing-strategy.md).

## Best Practices

### DO:
- ✅ Check compatibility once at connection, before the first functional call — `halcompat::isCompatible()` before
  the freeze, `getInterfaceVersion()` after it
- ✅ Refuse a service from a different major, or one reporting `"notfrozen"`, in production
- ✅ Gate every method added after your baseline on the release that added it, in one place
- ✅ Keep version and features per connection, and rediscover them after every reconnection
- ✅ Tell `UNKNOWN_TRANSACTION`, `EX_UNSUPPORTED_OPERATION` and real errors apart
- ✅ Ask `getCapabilities()` before using optional functionality
- ✅ Tolerate unknown enum values and union tags
- ✅ Link a pinned snapshot library, and test against older services of the same major

### DON'T:
- ❌ Compare a pre-freeze version with small numbers such as `>= 2`
- ❌ Call a newer method first and fall back on failure
- ❌ Assume a version when the version read fails
- ❌ Treat `EX_UNSUPPORTED_OPERATION` as "older service", or lower your version assumption because of it
- ❌ Gate across a major, or keep running against a service from a different major
- ❌ Wrap Binder calls in `try`/`catch` instead of checking `Status`
- ❌ Reuse IDs, proxies or the version after service death

## Quick Reference

```cpp
namespace hc = com::rdk::hal::halcompat;

// Connect and check (before the freeze)
auto service = hc::getService<IBootReason>();
if (!hc::isCompatible(service)) { /* refuse */ }
bool hasHistory = hc::atLeast(service, 0, 2, 1);      // added in 0.2.1.0

// Connect and check (after the freeze)
int32_t version = service->getInterfaceVersion();      // Android ordinal
bool hasNewMethod = version >= 3;                      // added in 1.0.2.0

// Handle errors
auto status = service->someMethod();
if (!status.isOk()) {
    if (status.exceptionCode() == android::binder::Status::EX_TRANSACTION_FAILED
            && status.transactionError() == android::UNKNOWN_TRANSACTION) {
        // method missing: a gate was missed
    } else if (status.exceptionCode() == android::binder::Status::EX_UNSUPPORTED_OPERATION) {
        // not offered on this platform
    } else {
        // real error
    }
}
```

## References

- **Client Implementation Guidelines:** [aidl_client_implementation_guidelines.md](aidl_client_implementation_guidelines.md)
- **Versioning Guide:** [versioning-guide.md](versioning-guide.md)
- **HAL Compatibility Helper:** [halcompat.md](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/halcompat/current/docs/halcompat.md)
- **Migration Guide:** [migration-guide.md](migration-guide.md)
- **Example Clients:** [examples/aidl_versioning/client/](https://github.com/rdkcentral/rdk-halif-aidl/tree/develop/examples/aidl_versioning/client)
- **Android Binder:** [Android Binder Overview](https://source.android.com/docs/core/architecture/aidl)
