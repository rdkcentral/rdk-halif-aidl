# RDK HAL AIDL Versioning Guide

## Overview

Every HAL component is released as versioned snapshots (`<component>/<X.Y.Z.W>/`)
frozen from its development tree (`<component>/current/`). This guide defines
what the version number means, what a running service reports through
`getInterfaceVersion()` / `getInterfaceHash()`, and how clients check
compatibility.

There is **one** versioning discipline: **strict AIDL stable versioning**, as
defined by [Android AIDL versioning](https://source.android.com/docs/core/architecture/aidl/aidl-versioning) —
additive-only, hash-verified, never broken. It applies permanently once a
component freezes `1.0.0.0`.

Before that is the **specification phase**. The same additive-only rules
apply **within a major generation**: backwards compatibility is promised
between releases that share a major version, and a breaking change is made by
bumping the major.

## Compatibility States

| State | Versions | Compatibility promise |
| --- | --- | --- |
| **Unfrozen** | `current/` | **None.** Reports hash `"notfrozen"`. Changes land continuously; nothing is pinned. |
| **Specification** | `0.x.y.z` | **Backwards-compatible within a major.** A client built against `0.m.a.b` works against any server at `0.m.a.b` or later with the same major `m`. A breaking change bumps the major, and different majors do not interoperate. |
| **Frozen (strict AIDL)** | `1.0.<minor>.0` | **Permanent and additive-only.** Only `minor` ever moves. A client built against `1.0.a.0` works against any server at `1.0.a.0` or later, forever. A breaking change is not expressible. |

Everything else in this guide follows from that table. A component never
breaks a client within a major; the freeze makes that promise permanent by
removing the major bump.

## Release Version Format

A release version has four fields:

```text
<era> . <major> . <minor> . <bugfix>
```

| Field | Meaning |
| --- | --- |
| `era` | `0` = **specification phase**: backwards-compatible within a major; breaking changes bump the major. `1` = the component has frozen under strict AIDL discipline: **breaking changes are no longer possible, ever**. |
| `major` | Bumped for a **breaking** change. Only ever bumps in era `0` — see [The Freeze Is the Promise](#the-freeze-is-the-promise). |
| `minor` | Bumped for a **backwards-compatible addition** (new methods/fields/enum values, appended). |
| `bugfix` | Bumped for respins that leave the interface surface untouched — documentation/comment edits and other trivial non-interface fixes (the `documentation` label tier). Era `0` only: after the freeze such a respin bumps `minor`, see [The Freeze Is the Promise](#the-freeze-is-the-promise). |

## The Specification Phase Promises Compatibility Within a Major

While a component is at `0.x.y.z`:

- `0.1.1.0` **is** backwards-compatible with a `0.1.0.0` client. Within a
  major, every release obeys the strict AIDL additive rules, so a client built
  against an earlier release of that major works against every later one.
- `0.2.*.*` promises nothing to a `0.1.*.*` client. A breaking change is an
  expected outcome of review, and it is made by bumping the major.

The promise covers behaviour, not only the declared surface, so the release
that bumps `minor` or `bugfix` carries the same obligations as a frozen
release:

- **Semantics shall not change within a major.** A method that keeps its
  exact signature while what it guarantees is redefined — an asynchronous call
  becoming synchronous, a range being reinterpreted, an error condition moving
  from one exception to another — is a breaking change and bumps the major.
  The structural audit cannot see this, so the change request has to declare
  it.
- **Re-cutting a design is a major bump.** A component under review can be
  re-shaped several times in a release window. Broadcast added a client token
  to five acquiring calls and reordered a union in a single cycle; that was a
  major bump, not a minor one.
- **The service and client obligations apply.** The rules in
  [Allowed and Prohibited Changes](#allowed-and-prohibited-changes) and the
  service and client obligations in the
  [RDK compatibility paper](../whitepapers/rdk_aidl_hal_versioning.md#6-older-middleware-talking-to-a-newer-vendor-service)
  hold within a major exactly as they do after the freeze.

Therefore:

| # | Rule |
| --- | --- |
| **1** | Within a major, a server at the same or a later release serves a client built against an earlier release of that major. A server at an earlier release serves a later client that gates what was added after it. |
| **2** | A breaking change — structural or semantic — shall bump the major. |
| **3** | A client and a service shall be built against the **same major**. A client verifies at connection that the service's major matches, and gates every method added after the oldest release it supports. |
| **4** | What the freeze adds is permanence: a specification-phase component may still bump its major, and a frozen one never can. |

## The Freeze Is the Promise

Freezing `1.0.0.0` is the moment a component signs up to never break again.
The within-a-major promise of the specification phase becomes permanent.
From then on **only `minor` changes**: every release is `1.0.<minor>.0`, with
`major` and `bugfix` fixed at `0`.

- Every change is additive, exactly as
  [Android AIDL versioning](https://source.android.com/docs/core/architecture/aidl/aidl-versioning)
  requires, and every release bumps `minor` — a documentation-only respin
  too, because the contract hash covers comments and a frozen version can
  never carry two hashes. `bugfix` stays `0`.
- **`major` never bumps again** — it stays `0` for the rest of the component's
  life, so frozen releases run `1.0.0.0` → `1.0.1.0` → `1.0.2.0`, and the
  service reports exactly Android's frozen-version integers: `1`, `2`, `3`
  (see [Version Encoding](#version-encoding)). In
  era 1 a breaking change is not a bump, it is a refusal: the release audit
  rejects it. A genuinely incompatible redesign requires a **new interface
  component** (e.g. `IBootReason` → `IBootNew`); the old one keeps working and
  clients migrate at their own pace.
- A client built against any `1.0.a.0` works against every later `1.0.x.0`
  server. Ordering alone is sufficient, which is the entire benefit of strict
  AIDL.

Declare era 1 only when the component is ready for that. There is no way back.

## Compatibility Matrix

For any two frozen releases of the same component, or any two pre-`1.0.0.0`
releases that share a major:

| | Older service | Same version | Newer service |
|---|---|---|---|
| **Older client** | Works. | Works. | Works — the client cannot reach the additions, provided the service never volunteers them. |
| **Newer client** | Works **only if** the client gates every post-baseline call and tolerates `STATUS_UNKNOWN_TRANSACTION`. | Works. | Works. |

Two boundaries fall outside the matrix. A **major** bump before the freeze
ends any pairing, so a `0.1.*` client and a `0.2.*` server are incompatible.
And the **era** transition at the freeze is a boundary too: a client built
against `0.x` headers must be rebuilt against the `1.x` headers. In both cases
`halcompat::isCompatible()` fails and the client must refuse rather than
degrade.

The obligations that make the matrix hold are in the
[AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md)
and [AIDL Client Implementation Guidelines](aidl_client_implementation_guidelines.md#client-obligations).

## What a Service Reports

Generated interface code carries two identity values, baked in when the
snapshot is frozen by the release flow:

| State | `getInterfaceVersion()` | `getInterfaceHash()` |
| --- | --- | --- |
| Frozen snapshot | the release, encoded as an int (below) | the toolchain contract hash of the snapshot's AIDL (the committed `<version>/.hash`) |
| Development build (`current/`), before the freeze | `1` | `"notfrozen"` |
| Development build (`current/`), after the freeze | the last frozen ordinal + 1, as on Android | `"notfrozen"` |

The **hash is the contract identity** — it identifies exactly one frozen
surface. The version is an ordering, and in both eras the ordering is what a
client acts on: within a major in era `0`, and across the whole of era `1`.

`getInterfaceHash() == "notfrozen"` is the **pre-freeze marker**: the build
comes from an unfrozen tree and makes no compatibility promise at all.

These values are baked in by `scripts/release.sh` at freeze time. A snapshot
frozen before that stamping existed reports the development defaults
(`VERSION = 1` / `"notfrozen"`) until it is next re-frozen.

### Version Encoding

What `getInterfaceVersion()` returns depends on the era, and the value range
alone tells the two apart:

| Era | Releases | `getInterfaceVersion()` | Range |
| --- | --- | --- | --- |
| `1` (frozen) | `1.0.<minor>.0` | the **Android ordinal** `minor + 1` | `1`–`999` |
| `0` (specification) | `0.<major>.<minor>.<bugfix>` | the release packed with field widths **2-2-1** | `1000`–`99999` |

| Release | `getInterfaceVersion()` |
| --- | --- |
| 1.0.0.0 | `1` (Android V1) |
| 1.0.1.0 | `2` |
| 1.0.3.0 | `4` |
| 0.1.0.0 | `1000` |
| 0.1.0.1 | `1001` |
| 0.2.1.0 | `2010` |
| 0.99.99.9 | `99999` (era-0 maximum) |

To decode an era-0 value: `major = (v / 1000) % 100`,
`minor = (v / 10) % 100`, `bugfix = v % 10`. An era-1 value is the frozen
version number itself; the release is `1.0.<v - 1>.0`.

The version starts again at `1` when a component freezes, exactly as on
Android. Nothing orders across the freeze, because the freeze is already a
compatibility boundary: a client built against era-0 headers is rebuilt
against era-1 headers. Field limits are era-0 `major`/`minor` ≤ 99 and
`bugfix` ≤ 9 (a tenth doc-only respin of the same minor forces a minor bump),
`major` ≥ 1 in era 0, and `minor` ≤ 998 in era 1. A release outside them is
not encodable, and `scripts/release.sh` leaves it unfrozen.

## Client Compatibility Checks

A runtime compatibility check is **mandatory** in two situations:

1. while a component is still being specified (`0.x.y.z`), and
2. while the next version is being designed against an unfrozen `current/`.

`halcompat.h` (`halcompat/current/include/halcompat.h`, installed by the
`halcompat` component) is **required** in those two situations, and only in
them.

!!! important "`halcompat.h` is not required once a component is frozen"
    From `1.0.0.0` onward a client does **not** need `halcompat.h`. It uses the
    standard Stable AIDL check — read `getInterfaceVersion()` once and gate
    later additions on it — exactly as on Android. A client may keep using
    `halcompat.h` after the freeze, but no rule, review or test may require it.

### Before the freeze: `halcompat.h`

Against a `0.x.y.z` component, or a development build of `current/`, the client
checks once at connection that the service exists, is frozen, and shares the
client's major. It refuses rather than degrades when it does not. An older
release of the same major is compatible; the client gates what was added after
it:

```cpp
#include <halcompat.h>
#include <com/rdk/hal/bootreason/IBootReason.h>

using com::rdk::hal::bootreason::IBootReason;
namespace hc = com::rdk::hal::halcompat;

auto service = hc::getService<IBootReason>();

if (!hc::isCompatible(service)) {
    // Absent, unfrozen, a different major, or a mislabelled build.
    // hc::isCompatible(service, /*allowUnfrozen=*/true) on dev images.
    return false;
}

if (hc::atLeast(service, 0, 2, 1)) {   // release 0.2.1.0 added the API
    service->newMethod();
}
```

Feature gates are valid within a major, because the major carries the
backwards-compatibility promise. `halcompat::atLeast()` names the additive
release that introduced a method; a gate never crosses a major, and
`isCompatible()` has already refused a service from a different one.

| Server | Rule |
| --- | --- |
| Era 0 (`0.x.y.z`) | **Same major.** The server's major must equal the client's. Its release may be older or newer; methods added after the server's release are gated with `atLeast()`. |
| Era 1 (`1.0.x.0`) | **Any frozen release.** The major never bumps, so every era-1 server is compatible; gating handles the additions. |
| Same release as the client | The server's `getInterfaceHash()` must equal the client's compiled-in hash. A mismatch is a modified or mislabelled build. |
| Cross-era | Never compatible. A client built against era-0 headers must be rebuilt against the era-1 headers. |
| `getInterfaceHash() == "notfrozen"` | A development build with no compatibility promise. A production client treats it as a mismatch; a development image may opt in. |

### After the freeze: `getInterfaceVersion()`

Once both sides are frozen the major can no longer change, so the
additive-only rules make every frozen server compatible by construction. The remaining question is "is the method I want present",
which the client answers with the standard Stable AIDL version check. The
version is reported as the Android ordinal, so release `1.0.2.0` is `3`:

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

if (version >= 3) {                    // release 1.0.2.0 (V3) added the API
    service->newMethod();
}
```

A newer client may meet an older frozen service. It gates every method added
after the oldest release it supports, and treats `UNKNOWN_TRANSACTION` as "the
method does not exist" (see
[Client Usage of Stable AIDL](../whitepapers/client_usage_of_stable_aidl.md)).

Clients that prefer to keep `halcompat.h` after the freeze may do so:
`halcompat::atLeast(service, 1, 0, 2)` expresses the same gate as
`version >= 3`, and `halcompat::isCompatible()` accepts every frozen
server, older or newer, refusing only an absent, unfrozen or pre-freeze one, or
one whose hash contradicts its release.

## Allowed and Prohibited Changes

This is the strict AIDL rule set. It governs **every release within a major**
in the specification phase, and **every release from `1.0.0.0` onward**, when
the major can no longer bump.

Backwards-compatible (bump **minor**):

- ADD new methods at the END of an interface
- ADD new fields at the END of a parcelable
- ADD new enum values (clients handle unknown values)
- ADD a new parcelable, union, enum or interface type

Breaking (bump **major**; era `0` only — impossible once era `1` is declared):

- Remove or rename methods, fields or enum values
- Change method signatures, return types or field types
- Reorder methods or fields (declaration order is ABI: it defines binder
  transaction ids and parcel layout)
- Change an enum value's backing integer
- **ADD a new arm to an existing union** — see below
- Remove `@VintfStability` or change wire-affecting annotations
- Change the documented behaviour of an existing method, field or enum value
  while leaving its declaration identical (the audit cannot detect this; the
  change request shall declare it)

Surface-untouched (bump **bugfix** in era `0`, **minor** in era `1`):
documentation and comment changes plus trivial non-interface fixes — anything
that leaves the declared interface surface identical. After the freeze the
contract hash still changes, so the release takes the next ordinal.

### Why an added union arm is breaking

A parcelable and a union are appended to differently, and the difference is in
the wire format rather than the language.

A **parcelable** carries a 4-byte size header. A reader that knows fewer fields
than the writer sent seeks to `start + size` and keeps its declared defaults for
the rest, so a field appended at the end is genuinely compatible.

A **union** carries no size header. It is written as an `int32` tag followed by
exactly one value, and the generated reader is a `switch` on that tag whose
fallthrough is `BAD_VALUE`. A receiver handed a tag it does not know cannot skip
the value, because nothing on the wire tells it how long that value is — the
transaction fails.

The failure surfaces at runtime, on the receiving side, as a failed transaction.
It does not appear at compile time on either side.

**An added arm is safe only behind capability negotiation** — where the sender
establishes that the receiver understands the new arm before ever transmitting
it. Where a component does that, record the negotiated capability in the change
request; the structural audit cannot observe it and will classify the change as
breaking.

### Naming another HAL's instance

An interface that takes or returns another HAL's instance ID declares its own
parcelable for it, in its own package, with the producer's shape:
`parcelable AudioDecoderId { const int UNDEFINED = -1; int value; }`. It does
not import the producing HAL's `Id`, and it does not pass a bare `int`.

A bare `int` is not wire-equivalent. A parcelable argument is written as a
non-null marker, a size header and its fields (12 bytes for `{ int value; }`);
an `int` is 4 bytes. Changing one to the other breaks the wire silently: a
receiver reading an `int` where a parcelable was sent gets the marker, `1`, as
the ID. The module-local parcelable also lets the compiler reject an
`AVClockId` passed where an `AudioDecoderId` is expected.

### Moving a type to another package

Parcelable, union and enum names are not written to the wire, so moving a type
to another package with identical declarations leaves every byte unchanged:
binaries built against either package interoperate. The generated C++ type
moves namespace, so code rebuilt against the new package must change. The
structural audit reports the move as a type change, `breaking`; record in the
change request that it is wire-compatible.

### Mechanical Classification

The binder toolchain classifies interface changes structurally
(`linux_binder_idl`'s `aidl_ops dump-surface` / `diff-surface`): it dumps the
declared surface of two trees and reports `breaking`, `major` (additive) or
`none`. The release flow enforces this as the pre-tag structural audit:

```bash
./scripts/release.sh --audit
```

For every component, the audit classifies the last-frozen → `current/` diff
and fails the release when the declared change class or `metadata.yaml`
version disagrees with what the AIDL actually changed (see the
[versioning SOP](../governance/versioning-sop.md) for the full audit
procedure):

| `diff-surface` class | Era `0.x.y.z` requires | Era `1.0.x.0` requires |
| --- | --- | --- |
| `breaking` | **major** bump — permitted, and expected. | **release fails** — not allowed |
| `major` (additive) | **minor** bump | **minor** bump |
| `none`, sources differ | **bugfix** bump | **minor** bump (the next ordinal: the hash changed) |
| `none`, sources identical | no snapshot | no snapshot |

## Development and Release Workflow

```bash
# 1. Develop freely in current/ — builds report HASH = "notfrozen"
vim bootreason/current/com/rdk/hal/bootreason/IBootReason.aidl
./build_interfaces.sh bootreason

# 2. Choose the bump from the change class (table above) and release.
#    scripts/release.sh freezes current/ into <component>/<X.Y.Z.W>/:
#    it stamps the version + contract hash, regenerates so the snapshot's
#    C++ carries the real getInterfaceVersion()/getInterfaceHash() values,
#    and restores current/ to its unfrozen state.
```

A frozen snapshot is **immutable**: its AIDL, generated C++, `interface.yaml`
version and `.hash` are committed and never edited. Fixes go into `current/`
and ship in the next snapshot. This holds in both phases — a `0.x.y.z`
snapshot is a fixed, hashed artifact that clients of its major are relying on.

## Library Naming and Linking

Each snapshot builds a distinctly named library, so multiple versions coexist
on one image:

```text
libbootreason-vcurrent-cpp.so     # development build of current/
libbootreason-v0.2.0.0-cpp.so     # frozen 0.2.0.0 snapshot
```

```cmake
target_link_interfaces_libraries(myapp bootreason-v0.2.0.0-cpp)  # pinned
# OR
target_link_interfaces_libraries(myapp bootreason-vcurrent-cpp)  # development
```

Pin the snapshot a client was built against. A pinned `0.m.a.b` client keeps
working as the service moves forward within major `m`; a consumer that
follows `current/` has no promise at all and re-integrates on every change.

## Deprecating Features

Once a component is frozen, methods cannot be removed. The same holds within a
major before the freeze. Either keep the method as a documented no-op:

```cpp
Status BootReason::oldDeprecatedMethod() {
    LOG_WARNING("oldDeprecatedMethod is deprecated, use newMethod instead");
    return Status::ok();
}
```

or, for a genuine redesign, introduce a new interface component and let both
coexist while clients migrate.

Before `1.0.0.0` a method can also be removed by bumping the major, which ends
compatibility with every client of the previous major. Deprecation within a
major keeps those clients working; removal across a major does not. See
[HAL API Deprecation Governance](../key_concepts/hal/hal_api_deprecation_governance.md).

## Best Practices

- Get the interface right before freezing. The specification phase exists to
  be used, and a breaking change is still possible there by bumping the major —
  after `1.0.0.0` the same mistake is carried forever.
- Write to the strict AIDL rules from the first commit. Within a major they
  are already binding, and the freeze locks in a shape that can grow.
- Against a `0.x` component, build client and service against the same major
  and check it at connection. Gate methods added after the client's baseline,
  but never across a major.
- Declare era `1` only when the component is ready to never break again.
- Use `halcompat.h` before the freeze. After it, `halcompat.h` is not required:
  use `getInterfaceVersion()`, as on Android.
  Gate methods added after the client's baseline on `getInterfaceVersion()` or
  `halcompat::atLeast()`, never on probing calls.
- Treat `"notfrozen"` from a production service as a deployment error.
- Never edit a released `<version>/` directory.

## References

- **Interface design and extension rules:** [Permitted Interface Changes](../whitepapers/rdk_aidl_hal_versioning.md#4-permitted-interface-changes)
  and the [AIDL Interface Specification Guidelines](aidl_interface_guidelines.md)
- **Service and client runtime obligations:** [AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md)
  and [AIDL Client Implementation Guidelines](aidl_client_implementation_guidelines.md#client-obligations)
- **Semantic versioning primer:** [semantic_versioning.md](semantic_versioning.md)
- **Worked client example:** [`examples/aidl_versioning/client/`](https://github.com/rdkcentral/rdk-halif-aidl/tree/develop/examples/aidl_versioning/client) — version/hash discovery with the cpp backend
- **Stable-AIDL client usage:** [client_usage_of_stable_aidl.md](../whitepapers/client_usage_of_stable_aidl.md)
- **Android AIDL Docs:** [Android AIDL Versioning](https://source.android.com/docs/core/architecture/aidl/aidl-versioning)
- **Surface classification tool:** [linux_binder_idl `dump-surface` / `diff-surface`](https://github.com/rdkcentral/linux_binder_idl/blob/develop/README.md)
