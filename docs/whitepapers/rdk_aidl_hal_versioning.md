# Version Compatibility and Lifecycle of RDK AIDL HALs

## Abstract

This paper provides the compatibility rationale. For the operational
requirements, use the [build contract](../standards/build_integration.md#consumption-requirements),
[device packaging requirements](../standards/yocto_integration.md#production-image-requirements)
and [Baseline Release Guide](../governance/baseline-releases.md).

RDK HAL interfaces are defined in Stable AIDL and carried over Binder for Linux, following the same model as Android
HALs. The principles described in [Version Compatibility and Lifecycle of Android Stable AIDL HALs](android_hal_versioning.md)
therefore apply, with three RDK-specific differences:

- **RDK has a specification phase.** Until a component freezes `1.0.0.0`, its releases (`0.x.y.z`) are
  backwards-compatible within a major version only, and a breaking change bumps the major. The freeze makes the
  promise permanent by removing the major bump.
- **RDK uses VINTF stability, but not VINTF manifests or compatibility matrices.** Interfaces are built with VINTF
  stability, but there are no device manifests, Framework Compatibility Matrix or Target FCM Version, and none are
  planned. Platform compatibility is expressed through release baselines instead.
- **`halcompat.h` is required before the freeze and not required after it.** Before a component freezes,
  `halcompat.h` guards against pairing middleware and vendor code from different majors. Once the component is frozen,
  clients use the standard `getInterfaceVersion()` check, exactly as on Android; keeping `halcompat.h` is allowed but
  never required.

Once a component is frozen, the Android rules apply unchanged: a newer vendor implementation serves older middleware
clients, one implementation carries the accumulated contract, and interface compatibility remains separate from
platform lifecycle compatibility.

### Key facts

- **Before `1.0.0.0` the promise is per major.** A `0.1.1.0` service serves a `0.1.0.0` client; a `0.2.*.*` service
  does not. Middleware and vendor code must be built against the same major, and the pairing verified at connection.
- **The freeze is the promise.** From `1.0.0.0`, every change is additive and a breaking change is rejected by the
  release audit. An incompatible redesign requires a new interface or component.
- **One implementation serves all older clients.** After freezing, a vendor implementation at `1.0.2.0` serves
  middleware built against `1.0.0.0`, `1.0.1.0` and `1.0.2.0`; separate implementations are not required.
- **One version per process.** Multiple snapshot libraries can be installed on one image, but a process must link
  only one version of each interface. Versioned library filenames do not isolate the generated C++ types.
- **Both directions carry obligations.** Older clients must tolerate unrecognised enum values and union tags; newer
  clients must gate additions with `getInterfaceVersion()`; services must not volunteer values a client could not have
  requested.
- **Interface compatibility is not platform compatibility.** AIDL rules decide whether two versions can communicate;
  release baselines decide which combination of middleware and vendor layer is supported.
- **The support window is a programme decision.** Without an FCM, how long new middleware must accept an older vendor
  layer has to be defined in RDK baseline policy; it does not follow from the number of interface versions.
- **Versions are not hardware generations.** A HAL version describes an interface contract; the HAL Feature Profile
  and `getCapabilities()` describe what a particular platform can do.

---

## 1. Introduction

An RDK device separates the RDK middleware from the vendor layer, which contains the SoC- and OEM-specific HAL
implementations:

```text
+-------------------------------------+
| RDK Middleware                      |
|                                     |
| HAL client                          |
+------------------+------------------+
                   |
        Stable AIDL over Binder
                   |
+------------------+------------------+
| Vendor Layer (SoC / OEM)            |
|                                     |
| HAL service                         |
+-------------------------------------+
```

Each HAL service registers with the Service Manager under the `serviceName` constant declared in its main interface.
Every declared type carries `@VintfStability`, and interfaces are compiled with `--stability=vintf`, which marks them as
stable across the middleware/vendor boundary. Middleware and the vendor layer can therefore be built and delivered
separately, provided the compatibility contract between them is respected.

As on Android, this raises two separate questions:

1. **Interface compatibility:** can middleware built against one release of a HAL communicate with a vendor
   implementation of another release?
2. **Platform lifecycle compatibility:** which vendor layers must a new middleware release continue to support?

In RDK, the answer to the first question depends on whether the component has been frozen.

---

## 2. The Two Phases of an RDK Interface

Every RDK HAL component is developed in `<component>/current/` and released as immutable, versioned snapshots
(`<component>/<X.Y.Z.W>/`). The version number determines which compatibility rules apply:

| State | Versions | Compatibility promise |
|---|---|---|
| **Unfrozen** | `current/` | **None.** Reports the hash `"notfrozen"`. |
| **Specification** | `0.x.y.z` | **Backwards-compatible within a major.** A client built against `0.m.a.b` works with any server at `0.m.a.b` or later in the same major. A breaking change bumps the major. |
| **Frozen** | `1.0.<minor>.0` | **Permanent and additive-only.** Only `minor` moves. A client built against `1.0.a.0` works with any server at `1.0.a.0` or later. |

The Android document describes the frozen state. In RDK, the same rules already apply within each major of the
specification phase; what the freeze adds is that the major can no longer bump.

### What a minor release promises in the specification phase

In the specification phase, a `0.1.1.0` release is backwards-compatible with a `0.1.0.0` client. That promise covers
behaviour as well as the declared surface:

- Semantics shall not change within a major. A change the structural audit cannot detect — a redefined meaning behind
  an unchanged signature — still bumps the major.
- When review re-shapes a design, the release that carries it bumps the major.
- The service and client obligations of Sections 5 to 7 apply between releases of the same major.

The `major`, `minor` and `bugfix` fields therefore carry the same contract in era `0` as in era `1`, except that after
the freeze only `minor` moves: `major` can no longer bump, and a documentation-only respin bumps `minor` instead of
`bugfix`.

---

## 3. RDK Version Numbers and AIDL Versions

An RDK release version has four fields:

```text
<era> . <major> . <minor> . <bugfix>
```

| Field | Meaning |
|---|---|
| `era` | `0` = specification phase; `1` = frozen under strict AIDL rules. |
| `major` | Bumped for a breaking change. Only ever bumps in era `0`. |
| `minor` | Bumped for a backward-compatible addition. |
| `bugfix` | Bumped for documentation-only or other surface-neutral respins before the freeze. After it, such a respin bumps `minor`. |

After freezing, `major` stays `0` and `minor` becomes the version counter; every release bumps it, including a
documentation-only respin, because the contract hash covers comments. RDK's frozen releases therefore correspond to
Android's frozen AIDL version integers, and the service reports exactly those integers:

| Android Stable AIDL | RDK release | `getInterfaceVersion()` |
|---|---|---|
| V1 | `1.0.0.0` | `1` |
| V2 | `1.0.1.0` | `2` |
| V3 | `1.0.2.0` | `3` |

Before the freeze there is no Android equivalent, and `getInterfaceVersion()` reports the release packed into an
integer (`major × 1000 + minor × 10 + bugfix`), so `0.2.0.0` reports `2000`. Packed values start at `1000` and ordinals
stay below it, so the value alone tells the eras apart; the version starts again at `1` at the freeze, as on Android.
`getInterfaceHash()` reports the contract hash of the frozen snapshot, or `"notfrozen"` for a development build, which
reports `1` before the freeze and the last frozen version + 1 after it. In the specification phase the version
ordering is meaningful within a major; across a major it is not.

---

## 4. Permitted Interface Changes

RDK uses the strict Stable AIDL rule set. After `1.0.0.0`, only additions are permitted, and each must be appended:

- Adding methods at the end of an interface.
- Adding fields at the end of a parcelable. Each new field requires a default value that means "not supplied", so
  that an older peer that never writes it remains correct.
- Adding constants.
- Adding enum values at the end of an enum.
- Adding members at the end of a union, provided an older peer can never receive the new member (see Section 6).
- Adding new parcelable, union, enum or interface types.

Every other change is breaking, including inserting or reordering declarations, renaming anything, changing a
signature, direction, type, default or constant value, removing anything, and changing `serviceName`.

!!! note "Union additions"
    An older reader cannot skip an unknown union tag. The
    [AIDL Versioning Guide](../standards/versioning-guide.md#why-an-added-union-arm-is-breaking)
    therefore treats an appended member as structurally breaking. Its negotiated
    exception requires establishing that the receiver understands the member
    before sending it, and recording that capability in the change request.

Before `1.0.0.0`, every change is permitted, but the release must still record its class: a breaking change requires a
`major` bump, which `./scripts/release.sh --audit` enforces. Interfaces should be written to the additive rules from
the start, because the freeze locks in whatever shape the interface has.

An incompatible redesign of a frozen component is introduced as a new interface or component alongside the old one
(for example, `IBootReason` alongside a new `IBootNew`), which keeps working while clients migrate.

---

## 5. What a Frozen Vendor Implementation Means

Once a component is frozen, an SoC or OEM implementation at `1.0.2.0` does **not** provide separate implementations of
`1.0.0.0`, `1.0.1.0` and `1.0.2.0`. It provides one service implementing the accumulated contract:

```text
                Vendor service 1.0.2.0
                          |
          +---------------+---------------+
          |               |               |
     1.0.0.0 API     1.0.1.0 API     1.0.2.0 API
```

| Middleware built against | Vendor service | Expected result |
|---|---|---|
| `1.0.0.0` | `1.0.2.0` | Compatible, subject to the data rules in Section 6 |
| `1.0.1.0` | `1.0.2.0` | Compatible, subject to the data rules in Section 6 |
| `1.0.2.0` | `1.0.2.0` | Compatible |

In the specification phase the same promise holds only within a major:
a `0.2.1.0` service serves a `0.2.0.0` client, but a `0.2.0.0` service
does not satisfy a client built against `0.1.0.0` or `0.2.1.0`.

### One version per process

Each snapshot builds a distinctly named library, such as `libbootreason-v0.1.0.0-cpp.so` and
`libbootreason-v0.2.0.0-cpp.so`, so several versions can be installed on one image. However, the generated types of
every version share the same C++ names and Binder descriptor, and the build does not isolate them. Loading two versions
of the same interface into one process risks symbol collisions and incorrect runtime behaviour, even when linking
succeeds.

Android prevents this in its build system; RDK does not enforce it, so it is a rule that each consumer must follow:
**a process shall link exactly one version of each interface.** Middleware that must support several vendor
generations selects one binding per build, as described in
[Consuming Generated AIDL Interfaces in Middleware](middleware_interface_version_consumption.md).

---

## 6. Older Middleware Talking to a Newer Vendor Service

For a frozen component, middleware built against `1.0.0.0` calls only the `1.0.0.0` methods, which the `1.0.2.0`
service still implements. Data returned by the service also needs care:

- **Parcelables:** fields added after `1.0.0.0` are dropped when the older client reads the parcelable. The service
  receives the default for those fields from an older client and shall treat it as "not supplied".
- **Enums and unions:** the service shall not return an enum value or union tag that the client could not have asked
  for. The client shall still tolerate an unrecognised enum value or union tag by ignoring the entry
  or falling back, and never assert.
- **Behaviour:** adding a new method shall not change the behaviour of an existing one or invalidate a previously valid
  call sequence.

Interfaces should be designed so that new values are reachable only on request. In the Broadcast HAL, for example,
`getSignalInfo()` returns one entry per requested property, so an older client never receives a union member it did
not ask for.

---

## 7. Newer Middleware Talking to an Older Vendor Service

For a frozen component, middleware built against `1.0.2.0` may meet a vendor service at `1.0.0.0`, which does not
implement the later methods. Calling such a method returns `UNKNOWN_TRANSACTION`.

As on Android, middleware queries the remote version and calls a method only when the server's reported version
includes it. The version is Android's frozen-version integer described in Section 3, so `1.0.1.0` is `2` and
`1.0.2.0` is `3`:

```cpp
#include <binder/IServiceManager.h>
#include <com/rdk/hal/bootreason/IBootReason.h>

using com::rdk::hal::bootreason::IBootReason;

android::sp<IBootReason> service = android::interface_cast<IBootReason>(
    android::defaultServiceManager()->checkService(
        android::String16(IBootReason::serviceName().c_str())));

if (service == nullptr) {
    return false;
}

const int32_t version = service->getInterfaceVersion();

service->existingMethod();             // present since 1.0.0.0

if (version >= 3) {                    // added in release 1.0.2.0 (V3)
    service->newMethod();
}
```

The version shall be read once per connection and re-read after a reconnection or service restart.
`halcompat.h` is not required here: once both sides are frozen, the additive rules make version ordering sufficient.
Clients may still choose to use it after the freeze, in which case `halcompat::atLeast(service, 1, 0, 2)` expresses the same gate.
`halcompat::isCompatible()` accepts every frozen server, older or newer than the client's binding, so it can guard the
connection while `halcompat::atLeast()` gates the additions.

Middleware shall also distinguish `UNKNOWN_TRANSACTION` (the method does not exist) from `EX_UNSUPPORTED_OPERATION`
(the method exists but the platform does not offer the feature) and from any other failure.

### Callbacks reverse the direction

Listeners, tokens and callbacks are implemented by the middleware and called by the vendor service. For these
interfaces the service is the client, so a method appended to a callback interface is present only if the middleware
is new. A vendor service shall treat `UNKNOWN_TRANSACTION` from a middleware-hosted object as "this client predates the
method", and may gate the call with `getInterfaceVersion()` on the callback proxy.

---

## 8. Specification-Phase Pairing

While a component is at `0.x.y.z`, the rules of Sections 5 to 7 apply between releases that share a major. In addition:

| Rule | Requirement |
|---|---|
| Same major | Middleware and the vendor service shall be built against the same major, and middleware shall verify at connection that the service's major matches. An older release of the major is served by gating the later additions. |
| No cross-major gates | Middleware shall not gate across a major of a `0.x.y.z` component; within the major it gates later additions as for a frozen component. |
| Semantic changes bump the major | A change to documented behaviour, even with no declaration change, shall bump the major. |
| Pinned libraries | A production client shall link a pinned snapshot library, never `current`. |
| No development builds | A production client shall treat `"notfrozen"` as a deployment error. |

### `halcompat.h`

`halcompat.h` (installed by the `halcompat` component) exists for this phase. It lets middleware detect, at
connection, that the vendor service is absent, is a development build reporting `"notfrozen"`, belongs to a different
major, or reports a hash that contradicts its release, and then refuse rather than degrade:

```cpp
#include <halcompat.h>
#include <com/rdk/hal/bootreason/IBootReason.h>

using com::rdk::hal::bootreason::IBootReason;
namespace hc = com::rdk::hal::halcompat;

auto service = hc::getService<IBootReason>();

if (!hc::isCompatible(service)) {
    // Absent, unfrozen, a different major or a mislabelled build: refuse.
    return false;
}
```

`halcompat.h` is required in this phase. Once a component has frozen a proper Stable AIDL interface it is no longer
required: clients use the standard version check described in Section 7, and may keep `halcompat.h` only by choice.

---

## 9. Interface Compatibility Is Not Platform Lifecycle Compatibility

The distinction from Android applies equally in RDK:

```text
+----------------------------------------------------+
| PLATFORM COMPATIBILITY                             |
|                                                    |
| Release baselines / meta-binder                    |
|                                                    |
|   +--------------------------------------------+   |
|   | AIDL INTERFACE COMPATIBILITY               |   |
|   |                                            |   |
|   | 1.0.0.0 -> 1.0.1.0 -> 1.0.2.0              |   |
|   +--------------------------------------------+   |
+----------------------------------------------------+
```

RDK uses VINTF **stability**: every type carries `@VintfStability` and is compiled with `--stability=vintf`, so the
Binder runtime treats it as a stable interface between middleware and the vendor layer. RDK does **not** use the rest of
VINTF: there are no device manifests, Framework Compatibility Matrix or Target FCM Version, and none are planned. The
Linux Service Manager does not check manifest declarations when a service registers.

Platform compatibility is expressed instead through release baselines:

| Android mechanism | RDK equivalent |
|---|---|
| Framework release | Repository release (for example `0.23.0`) and its release notes |
| Device manifest: HAL versions the vendor provides | Vendor-layer baseline: exactly one version of each interface, each of which the vendor implements |
| Framework Compatibility Matrix: HAL versions the framework accepts | Middleware baseline: may list several versions of an interface, from which the middleware selects one per build |
| Target FCM Version and FCM lifecycle | No equivalent, and none planned; vendor layers move from one baseline to another atomically |
| VINTF stability | VINTF stability (`@VintfStability`, `--stability=vintf`), used as on Android |
| VINTF manifest checks and VTS | `release.sh --audit`, `validate_aidl.sh`, contract hashes and RDK VTS |

At an identified repository revision, `versions_released.yaml` pins each listed component to its latest released
snapshot and identifies that repository release's cohort. The release baselines are separate from it: vendor and
middleware baselines are independently versioned and adopted, and delivered through
[`meta-binder`](https://github.com/rdkcentral/meta-binder). A baseline normally follows a repository release, but it
**may differ** from any single `rdk-halif-aidl` release when a platform needs it to — for example, pinning one
component to an earlier snapshot while the rest move forward. The baseline, not the repository release, is therefore
what vendor layers and middleware declare and are qualified against.

### Support Is Declared Per Baseline

Android publishes how long a new system accepts older vendor implementations: the current FCM level plus six previous
levels. RDK has no FCM and imposes no equivalent fixed historical window here.
Instead, layer owners approve explicit supported vendor/middleware baseline
pairings and their qualification evidence; RM validates and publishes them.
The [Baseline Release Guide](../governance/baseline-releases.md) defines that
release gate. The number of available interface versions does not establish
which baseline pairings are supported.

---

## 10. Middleware Upgrade Scenario

Consider a device shipped with:

```text
Middleware M
Vendor layer at baseline B
bootreason 1.0.0.0
```

The middleware is later upgraded while the vendor layer remains unchanged:

```text
Middleware M+2
Vendor layer at baseline B
bootreason 1.0.0.0
```

The relevant question is not whether `bootreason` has since gained `1.0.1.0` and `1.0.2.0`. It is:

> Does Middleware M+2 support baseline B, and does it handle every interface version that baseline B declares?

For a frozen component, middleware built against `1.0.2.0` can serve this vendor layer if every post-`1.0.0.0` call is
gated with `getInterfaceVersion()` or `halcompat::atLeast()`. `halcompat::isCompatible()` accepts that older service:
it is in the same family as the compiled `1.0.2.0` binding.

For a specification-phase component the same holds within a major. Middleware built against `0.1.2.0` passes the
required `halcompat::isCompatible()` guard against a `0.1.0.0` vendor service, and gates the calls added by `0.1.1.0`
and `0.1.2.0`. Cross-major pairings remain incompatible.

---

## 11. Vendor and Middleware Responsibilities

### 11.1 Vendor layer (SoC and OEM)

Each component is designated `SOC` or `OEM` in its `metadata.yaml`, which identifies who implements it. The
implementer shall:

- Implement exactly the interface version declared by the vendor-layer baseline.
- Implement every method of that version; a method it cannot support shall throw `EX_UNSUPPORTED_OPERATION`.
- Preserve the behaviour of earlier frozen releases and reject unrecognised enum values or union tags with
  `EX_ILLEGAL_ARGUMENT`.
- Report the true version and hash; `"notfrozen"` shall appear only on development builds.
- Pass the applicable RDK VTS tests.

As described in Section 5, a frozen implementation provides one service for the accumulated contract, not one service
per earlier release.

### 11.2 Middleware

The middleware shall:

- Link exactly one version of each interface per process.
- For specification-phase components, build against the major declared in the vendor-layer baseline, and check the
  pairing at connection with `halcompat::isCompatible()`, refusing rather than degrading when it fails.
- For any component, gate every addition after the middleware's baseline with `getInterfaceVersion()` or, optionally,
  `halcompat::atLeast()`, and tolerate unrecognised enum values and union tags.
- Treat version and hash as per-connection state, re-checking after a reconnection or service restart.

In short:

```text
Platform compatibility
        =
supported release baselines
        +
one binding per process
        +
Stable AIDL compatibility (within a major before the freeze; permanent after it)
```

---

## 12. Recommended Product Contract

Avoid a requirement such as:

> Middleware and vendor layers shall support the latest three versions of every HAL.

That wording mixes interface evolution with platform lifecycle policy, and for specification-phase components it
ignores the major boundary, beyond which no two versions are compatible.

A clearer contract is:

> **Each RDK HAL release shall remain backward compatible with every earlier release of the same interface that shares
> its major version. Before `1.0.0.0`, an incompatible change shall bump the major; after it, an incompatible redesign
> shall be introduced as a new interface or component.**

For vendor layers:

> **A vendor layer shall implement exactly the interface version declared by its baseline. A newer implementation
> shall satisfy the contract of every earlier release in the same major.**

For middleware:

> **A middleware release shall state which vendor-layer baselines it supports, and shall tolerate older
> implementations within the same major as those baselines declare.**

---

## 13. Do Not Equate Interface Version with SoC Generation

An interface version describes a contract, not a hardware generation. Several SoCs can implement the same release
while their internal architectures differ completely:

```text
                 bootreason 1.0.2.0
                          |
          +---------------+---------------+
          |               |               |
        SoC A           SoC B           SoC C
```

What a particular platform can do is described separately:

- The **HAL Feature Profile** (`hfp-<component>.yaml`) declares the maximum capabilities that the interface defines,
  later tailored per platform.
- **`getCapabilities()`** reports at runtime what the connected implementation supports.

A client shall consult `getCapabilities()` before using optional functionality and request only what is advertised.
Version checks answer "does this service know about the method?"; capability checks answer "can this platform do
it?". Clients often need both.

---

## 14. Practical Design Rules

### Rule 1: Write to the strict AIDL rules from the start

Use only appended, additive changes within a major, so that every release keeps the major's promise and the freeze
locks in an interface that can grow.

### Rule 2: Freeze only when ready

Declaring `1.0.0.0` is permanent. A component is ready when it is GREEN, has been through at least one full design
cycle, and has VTS, RTAB and Architecture sign-off.

### Rule 3: Treat released snapshots as immutable

Never edit a released `<component>/<version>/` directory. Fixes go into `current/` and ship in the next snapshot.

### Rule 4: Pair specification-phase components by major

Build middleware and vendor code against the same major of a `0.x.y.z` component, and verify at connection that the
vendor service is in that major. Gate every method added after the oldest release the middleware supports, and never
write fallbacks across a major.

### Rule 5: Link one version per process

Several snapshot libraries may be installed on an image, but each process links exactly one version of an interface.

### Rule 6: Use the right check for the phase

Before the freeze, use `halcompat.h` to refuse any pairing from a different major, and gate additions within the
major with `halcompat::atLeast()`. After the freeze, gate additions with `getInterfaceVersion()`
or, optionally, `halcompat::atLeast()`. In both phases keep those checks in one place in the client rather than
scattered through the code.

### Rule 7: Express platform requirements through release baselines

Requirements such as "middleware release M requires at least `bootreason` `1.0.1.0`" belong in the release baselines,
not in undocumented assumptions in client code.

### Rule 8: Separate capability discovery from interface versioning

Use the HAL Feature Profile and `getCapabilities()` for features that vary between implementations of the same
interface version.

---

## 15. Summary

The central principle is unchanged from Android:

> **Stable AIDL versioning determines interface compatibility. Release baselines determine middleware/vendor lifecycle
> compatibility.**

RDK adds one condition: **before `1.0.0.0`, Stable AIDL compatibility holds within a major, and a breaking change bumps
the major.** After the freeze the major cannot bump, so one vendor implementation serves middleware built against any
earlier frozen release, and each process links only one version of each interface.

---

## References

1. [Version Compatibility and Lifecycle of Android Stable AIDL HALs](android_hal_versioning.md)
2. [AIDL Versioning Guide](../standards/versioning-guide.md)
3. [Union Extension Constraints](../standards/versioning-guide.md#why-an-added-union-arm-is-breaking)
4. [HAL Delivery & Versioning Standard Operating Procedure](../governance/versioning-sop.md)
5. [Client Usage of Stable AIDL](client_usage_of_stable_aidl.md)
6. [Consuming Generated AIDL Interfaces in Middleware](middleware_interface_version_consumption.md)
7. [HAL Feature Profiles](../key_concepts/hal/hal_feature_profiles.md)
8. [`halcompat.h`](../../halcompat/current/include/halcompat.h)
9. [Build and Packaging Requirements](../standards/build_integration.md#consumption-requirements)
10. [Stable AIDL](https://source.android.com/docs/core/architecture/aidl/stable-aidl), Android Open Source Project.
