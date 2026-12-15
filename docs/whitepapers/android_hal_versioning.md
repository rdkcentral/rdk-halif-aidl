# Version Compatibility and Lifecycle of Android Stable AIDL HALs

## Abstract

Android Stable AIDL changes how Hardware Abstraction Layer (HAL) interfaces evolve across device and platform generations.

A common misconception is that when a HAL reaches version 3, an SoC vendor must provide separate implementations of versions 1, 2, and 3, or that Android defines a fixed number of historical HAL versions that the system and vendor must support.

Neither is generally correct.

Stable AIDL uses **backward-compatible, in-place interface evolution**. A version 3 implementation contains the compatible API accumulated through versions 1, 2, and 3. Clients built against earlier versions can normally communicate with a newer implementation without the vendor maintaining separate HAL implementations.

The period for which an Android framework must remain compatible with older vendor implementations is a separate concern. It is governed by the **Vendor Interface (VINTF)**, the **Framework Compatibility Matrix (FCM)**, the device manifest, and the device's Target FCM Version. Android does define a fixed support window, but it is counted in FCM levels, not in AIDL interface versions.

### Key facts

- **One implementation serves all older clients.** A V3 vendor implementation contains the accumulated V1–V3 contract; separate V1, V2, and V3 implementations are not required.
- **One version per process.** Android allows only one version of an AIDL interface library in a linker namespace and rejects builds that mix versions.
- **Evolution is additive only.** Methods, parcelable fields (with defaults), constants, enumerators, and union fields may be added at the end; nothing else may change, and frozen versions are immutable.
- **Older clients must tolerate newer data.** New parcelable fields are dropped, unrecognised enumerators and constants must be handled, and a union set to a newer field cannot be decoded by an older client.
- **Newer clients must tolerate older servers.** Calling a method the server does not implement returns `UNKNOWN_TRANSACTION`; clients gate new functionality with `getInterfaceVersion()`.
- **Interface compatibility is not platform compatibility.** Stable AIDL decides whether two versions can communicate; VINTF and the FCM decide whether a system/vendor combination is valid.
- **The support window is counted in FCM levels.** From FCM `202404`, a system supports the current FCM level plus the six previous levels, regardless of how many AIDL versions a HAL has.
- **Versions are not hardware generations.** A HAL version describes an interface contract; capability APIs, not version numbers, show what a particular device can do.

---

## 1. Introduction

Android devices separate the Android framework from device-specific software supplied by the SoC vendor:

```text
+-------------------------------------+
| Android Framework / System          |
|                                     |
| HAL client                          |
+------------------+------------------+
                   |
              Stable AIDL
                   |
+------------------+------------------+
| Vendor / SoC                        |
|                                     |
| HAL implementation                  |
+-------------------------------------+
```

For AIDL HALs crossing the `system`/`vendor` boundary, Android requires Stable AIDL with VINTF stability. This allows clients and servers to be updated independently while preserving the defined compatibility contract.

This creates two different compatibility questions:

1. **AIDL interface compatibility:** Can a V1 client communicate with a V3 server?
2. **Platform/vendor lifecycle compatibility:** Must a new Android system release continue supporting a vendor image that implements an older generation of the HAL?

These mechanisms are related, but they are not the same.

---

## 2. Stable AIDL Interface Versioning

Stable AIDL supports controlled, backward-compatible evolution of an interface.

Consider an interface that develops over three generations:

### Version 1

```aidl
interface IFoo {
    void foo();
}
```

### Version 2

```aidl
interface IFoo {
    void foo();
    void bar();
}
```

### Version 3

```aidl
interface IFoo {
    void foo();
    void bar();
    void baz();
}
```

Conceptually:

```text
V1              V2                 V3
 |               |                  |
 foo()           foo()              foo()
                 bar()              bar()
                                    baz()
```

V2 is a backward-compatible evolution of V1. V3 is a backward-compatible evolution of V2.

Stable AIDL permits only the following compatible changes:

- Adding methods at the end of an interface.
- Adding fields at the end of a structured parcelable. Each new field requires a default value, which is used when a newer reader receives a parcelable from an older sender.
- Adding constants.
- Adding enumerators to an enum.
- Adding fields at the end of a union.

No other changes are permitted. Once an API version is frozen, its snapshot must not be modified.

---

## 3. What a V3 Vendor Implementation Means

If an SoC vendor supplies version 3 of a Stable AIDL HAL, the vendor does **not normally provide three separate service implementations**:

```text
IFoo V1 implementation
IFoo V2 implementation
IFoo V3 implementation
```

Instead, the vendor provides one V3 implementation containing the accumulated contract:

```text
                  IFoo V3
                     |
          +----------+----------+
          |          |          |
        V1 API     V2 API     V3 API
```

Expected compatibility is therefore:

| Client build version | Vendor V3 server | Expected result |
|---|---:|---|
| V1 | V3 | Compatible, subject to the data rules in Section 4 |
| V2 | V3 | Compatible, subject to the data rules in Section 4 |
| V3 | V3 | Compatible |

This is an important difference from treating each version as a separate service generation. Stable AIDL supports in-place interface evolution.

The same applies across any number of product generations. If a HAL reaches V4, an SoC vendor implementing V4 provides one service containing the accumulated V1–V4 contract, not four separately registered services merely because four frozen API snapshots exist.

### One version per process

Android goes further than not *requiring* multiple implementations: a linker namespace can contain only **one** version of a given AIDL interface library. The generated types of different versions share the same C++ names, so loading several versions together would violate the C++ One Definition Rule. The Android build reports an error when a module depends, directly or transitively, on different versions of the same `aidl_interface` library, and all dependencies must be aligned to the same version.

Supporting several versions inside one process is therefore not only unnecessary but explicitly prevented. Compatibility with older peers comes from Stable AIDL's evolution rules, not from linking older bindings alongside newer ones.

---

## 4. Older Client Talking to a Newer Server

Consider a V1 client communicating with a V3 server:

```text
System
V1 client
    |
    | Stable AIDL
    v
Vendor
V3 server
```

The V1 client knows only the V1 API. It calls `foo()` and does not attempt to invoke `bar()` or `baz()`.

The V3 implementation can therefore service the V1 client using the V1 subset of its interface.

However, data also flows from the V3 server back to the V1 client, so the client avoiding new methods is not sufficient on its own:

- **Parcelables:** fields added after V1 are silently dropped when a V1 client receives a parcelable. A V3 server receiving a parcelable from a V1 client sees the default values for those fields.
- **Enums and constants:** a V3 server may return enumerators or constant values that the V1 client does not recognise. The client must ignore or reject them, as appropriate, rather than abort.
- **Unions:** if a V3 server returns a union set to a field added after V1, the V1 client cannot decode it and the transaction fails with `BAD_VALUE`. The server must not send union fields that the client's version does not define.

> A newer Stable AIDL HAL implementation remains usable by clients built against older frozen versions, provided every interface revision followed Stable AIDL compatibility rules, the server does not send union fields the client cannot decode, and the client tolerates unrecognised enumerators and constants.

---

## 5. Newer Client Talking to an Older Server

The opposite direction requires explicit care:

```text
System
V3 client
    |
    | Stable AIDL
    v
Vendor
V1 server
```

The V3 client knows about `foo()`, `bar()`, and `baz()`, while the V1 server implements only `foo()`.

Calling a method introduced after the server's version can produce `UNKNOWN_TRANSACTION`. The client must handle older implementations gracefully when the product compatibility contract permits them.

A client can query the remote interface version and gate newer functionality:

```cpp
int32_t version = 0;
service->getInterfaceVersion(&version);

service->foo();

if (version >= 2) {
    service->bar();
}

if (version >= 3) {
    service->baz();
}
```

Version checks are especially important when a newer system image is expected to operate with an older vendor image.

---

## 6. Interface Compatibility Is Not Platform Lifecycle Compatibility

There are two compatibility layers:

```text
+----------------------------------------------------+
| PLATFORM COMPATIBILITY                             |
|                                                    |
| VINTF / FCM / Device Manifest / Target FCM Level   |
|                                                    |
|   +--------------------------------------------+   |
|   | AIDL INTERFACE COMPATIBILITY               |   |
|   |                                            |   |
|   | V1 -> V2 -> V3 -> V4                       |   |
|   +--------------------------------------------+   |
+----------------------------------------------------+
```

Stable AIDL answers:

> Can components built against different compatible versions of an interface communicate?

VINTF and FCM answer:

> Is this combination of system and vendor software an Android-compatible configuration?

These questions must not be conflated.

---

## 7. The Support Window Is Counted in FCM Levels, Not AIDL Versions

Stable AIDL does not require:

```text
The vendor must provide V1 + V2 + V3 service implementations.
```

As Section 3 shows, one current implementation serves clients built against every earlier frozen version.

Android does, however, define a fixed window for how long a new system must accept older vendor implementations. That window is counted in **FCM levels**, not in AIDL interface versions:

- When Project Treble was introduced, Android system images were built to be backward compatible with the previous three versions of vendor implementations (four in total).
- From FCM level `202404` (Android 15) onwards, the span is the current FCM version plus the six previous FCM versions (seven in total).

```text
                     New System
                         |
                Supported FCM levels
                         |
             +-----------+-----------+
             |           |           |
        Vendor at     Vendor at   Vendor at
        older FCM     older FCM   current FCM
```

An FCM level is tied to a framework release, not to a HAL version. During one FCM level a HAL may gain several AIDL versions, or none. The number of frozen AIDL versions of a HAL therefore says nothing about which vendor images a system must support.

---

## 8. Framework Compatibility Matrix

The Framework Compatibility Matrix describes requirements that the framework places on the device implementation. Those requirements are checked against the device manifest.

An AIDL HAL requirement can include a version or version range. Conceptually:

```xml
<hal format="aidl">
    <name>android.hardware.foo</name>
    <version>1-3</version>
    <interface>
        <name>IFoo</name>
        <instance>default</instance>
    </interface>
</hal>
```

This expresses which HAL versions satisfy that matrix requirement. It does not require the vendor to register separate implementations for every version in the range.

The exact matrix and manifest declarations are part of the product compatibility contract and should be validated using Android's VINTF tooling and VTS.

---

## 9. Target FCM Version

A vendor implementation declares a Target FCM Version in its device manifest:

```text
Device Manifest
      |
      +---- target-level = X
                 |
                 v
          Framework FCM X
```

A framework release supports multiple FCM levels. For example, the levels supported by Android 16 are:

| FCM level | Android version |
|---|---|
| 6 | Android 12 |
| 7 | Android 13 |
| 8 | Android 14 |
| 202404 | Android 15 |
| 202504 | Android 16 |

Since Android 15, FCM levels use a `YYYYMM` format rather than a sequential number.

This allows the framework to run with vendor implementations targeting any of its supported FCM levels.

The Target FCM Version is therefore a platform lifecycle mechanism. It is not a count of Stable AIDL versions.

---

## 10. Framework Upgrade Scenario

Consider a device originally shipped with:

```text
System N
Vendor N
HAL V1
```

The framework is later upgraded while the vendor image remains unchanged:

```text
System N+3
Vendor N
HAL V1
```

The relevant question is not simply whether current AIDL sources contain V1, V2, and V3.

The relevant question is:

> Does System N+3 support the Target FCM level against which Vendor N was built, and does its compatibility matrix accept the vendor's declared HAL version?

Conceptually:

```text
System N+3
    |
    +-- FCM N-1      supported?
    +-- FCM N        supported?  <--- Vendor N
    +-- FCM N+1
    +-- FCM N+2
    +-- FCM N+3
```

Section 7 describes Android's published window: from FCM level `202404` onwards, a system supports the current FCM level plus the six previous levels. A vendor image built against a level inside that window remains supported, however many AIDL versions its HALs have gained or not gained in the meantime.

The lifetime of the old vendor image is therefore governed by the FCM lifecycle and VINTF declarations, not by a "last N AIDL versions" policy.

---

## 11. Vendor and System Responsibilities

### 11.1 SoC vendor

For a Stable AIDL HAL, the SoC vendor should:

- Implement the HAL version declared by the vendor/device configuration.
- Implement the complete accumulated API contract through that version.
- Preserve the behavior of earlier API portions.
- Avoid incompatible semantic changes to previously frozen methods and types.
- Pass applicable VINTF and VTS checks.

As described in Section 3, a V3 vendor provides one implementation of the accumulated contract, not separate V1, V2, and V3 implementations.

### 11.2 System/framework

The system side should:

- Support vendor configurations covered by the framework release's supported FCM levels.
- Express required HAL versions through the Framework Compatibility Matrix.
- Query interface versions or handle unsupported transactions when newer clients may encounter older servers.
- Avoid using new functionality unconditionally when an older permitted vendor implementation might not provide it.
- Validate the system/vendor combination using VINTF and VTS.

In short:

```text
System compatibility
       =
supported FCM levels
       +
VINTF declarations
       +
Stable AIDL compatibility
```

---

## 12. Recommended Product Contract

An OEM or platform owner should avoid a requirement such as:

> Every system and vendor shall support the latest three AIDL HAL versions.

That wording mixes interface evolution with platform lifecycle policy.

A clearer contract is:

> **Each new Stable AIDL HAL version shall remain backward compatible with all previously frozen versions of the same interface unless an incompatible redesign is introduced under a new interface identity.**

For vendor implementations:

> **A vendor implementation shall implement the HAL version declared by its device manifest. A newer implementation shall satisfy the compatible API contract represented by earlier frozen versions of the same Stable AIDL interface.**

For system implementations:

> **The system shall support vendor implementations that satisfy the Target FCM Versions and HAL requirements supported by that system release. New clients shall tolerate older HAL implementations where those implementations remain valid under the applicable VINTF contract.**

---

## 13. Do Not Equate Interface Version with SoC Generation

Avoid defining:

```text
HAL V1 = SoC generation 1
HAL V2 = SoC generation 2
HAL V3 = SoC generation 3
```

API evolution and hardware generation are separate concerns:

```text
                    HAL V3
                       |
          +------------+------------+
          |            |            |
        SoC A        SoC B        SoC C
```

Multiple SoCs can implement the same HAL version even if their internal architectures differ completely.

The HAL version describes an **interface contract**, not a hardware generation.

---

## 14. Practical Design Rules

### Rule 1: Use Stable AIDL across `system` and `vendor`

AIDL HAL interfaces crossing the partition boundary should use VINTF stability and the supported vendor-side AIDL backend, normally the NDK backend for native vendor code.

### Rule 2: Evolve interfaces compatibly

Use permitted Stable AIDL additions. Do not redefine existing frozen methods, fields, or semantics simply to produce a new version number.

### Rule 3: Treat frozen versions as immutable contracts

```text
V1   immutable
V2   immutable
V3   current, then immutable when frozen
```

### Rule 4: Do not require multiple vendor services unnecessarily

Avoid this when versions are compatible evolutions of one interface:

```text
foo-service-v1
foo-service-v2
foo-service-v3
```

Prefer one service implementing the current required interface.

### Rule 5: Make newer clients tolerant when older servers remain valid

Use `getInterfaceVersion()` and graceful fallbacks. Do not call a newly introduced method unconditionally when the applicable product contract permits an older implementation.

### Rule 6: Express platform requirements through VINTF

Requirements such as "System release X requires at least IFoo V2" belong in the relevant compatibility matrix rather than as undocumented assumptions in client code.

### Rule 7: Define support windows through FCM policy

Define which Target FCM Versions each system release supports. Do not derive the vendor-support window from the number of AIDL API snapshots.

### Rule 8: Separate semantic capability discovery from interface versioning

An interface version indicates when an API element became available. It does not necessarily prove that optional hardware functionality exists. Use explicit capability APIs for features that can vary between implementations of the same HAL version.

For example, the Android vibrator HAL (`android.hardware.vibrator.IVibrator`) declares capability flags as constants and exposes them through a method:

```aidl
@VintfStability
interface IVibrator {
    const int CAP_ON_CALLBACK = 1 << 0;
    const int CAP_PERFORM_CALLBACK = 1 << 1;
    const int CAP_AMPLITUDE_CONTROL = 1 << 2;
    // ...
    int getCapabilities();
    void setAmplitude(in float amplitude);
    // ...
}
```

Every implementation of the interface exposes `setAmplitude()`, but only hardware with amplitude control supports it. The client checks the capability, not the interface version:

```cpp
int32_t capabilities = 0;
vibrator->getCapabilities(&capabilities);

if (capabilities & IVibrator::CAP_AMPLITUDE_CONTROL) {
    vibrator->setAmplitude(0.5f);
}
```

Version checks answer "does this server know about the method?"; capability checks answer "can this device do it?". Clients often need both.

---

## 15. Summary

The central principle is:

> **Stable AIDL versioning determines interface compatibility. VINTF and FCM determine system/vendor lifecycle compatibility.**

A single V3 vendor implementation serves V1, V2, and V3 clients; it does not imply three separately maintained HAL services, and Android permits only one version of an AIDL interface library per process.

The number of historical vendor generations supported by a newer Android system is not defined by the number of Stable AIDL versions. Android publishes that window in FCM levels (currently the current level plus six previous levels), and it is determined by:

- Stable AIDL compatibility rules.
- VINTF manifests and compatibility matrices.
- Target FCM Versions.
- The framework release's supported FCM levels.
- Android's FCM lifecycle policy.
- Applicable VTS compatibility tests.

This separation allows a HAL interface to evolve without coupling every API revision to a specific SoC generation or to the platform-support window.

---

## References

1. [Stable AIDL](https://source.android.com/docs/core/architecture/aidl/stable-aidl), Android Open Source Project.
2. [AIDL for HALs](https://source.android.com/docs/core/architecture/aidl/aidl-hals), Android Open Source Project.
3. [AIDL API guidelines](https://source.android.com/docs/core/architecture/aidl/stable-aidl-apis), Android Open Source Project.
4. [VINTF objects](https://source.android.com/docs/core/architecture/vintf/objects), Android Open Source Project.
5. [FCM lifecycle](https://source.android.com/docs/core/architecture/vintf/fcm), Android Open Source Project.
6. [Compatibility matrices](https://source.android.com/docs/core/architecture/vintf/comp-matrices), Android Open Source Project.
