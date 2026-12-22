# AIDL Interface Specification Guidelines

This page defines how an RDK HAL AIDL interface is **authored**: what a good interface looks like, which changes may
be made to it without breaking compatibility, and how its signature has to plan for a client that dies while holding
an exclusive resource. Every rule here is a decision taken while writing the `.aidl` files and their documentation.

What happens around the interface is covered elsewhere:

| Topic | Page |
|---|---|
| Version numbers, compatibility states, the release audit | [AIDL Versioning Guide](versioning-guide.md) |
| What a service implementation does at runtime, including death recovery | [AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md) |
| What a client does at runtime: version checks, gating, error handling | [AIDL Client Implementation Guidelines](aidl_client_implementation_guidelines.md#client-obligations) |
| VTS coverage, including death-driven release | [AIDL Interface Testing Strategy](testing-strategy.md) |
| Withdrawing a method | [HAL API Deprecation Governance](../key_concepts/hal/hal_api_deprecation_governance.md) |
| The component design document | [Interface Template](interface_template.md) |

Examples throughout are taken from the [Broadcast HAL](https://github.com/rdkcentral/rdk-halif-aidl/tree/develop/broadcast/current),
which exercises every pattern discussed here: a discovery root, non-exclusive and exclusive surfaces, typed value
parcelables, carrier-specific unions, capability advertisement, and an explicit client token for death detection.

---

## How to read this page

Requirements are numbered `HAL.AIDL.n` and are intended to be checkable against a pull request. **Shall** is a
requirement; **should** is a strong recommendation that needs a recorded reason to deviate from. Where a requirement is
enforced mechanically, the Comments column names the tool. Requirements are numbered by part — Part 1 from `.10`,
Part 2 from `.50`, Part 3 from `.60` — and a gap marks a requirement that has moved to another page. Most are checked
by:

```bash
./scripts/validate_aidl.sh broadcast  # compiles, formats and documentation-checks one component
```

!!! info References
    |||
    |-|-|
    |**Worked example component**|[Broadcast HAL design document](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/broadcast/current/docs/broadcast.md)|
    |**Naming**|[HAL Naming Conventions](../key_concepts/hal/hal_naming_conventions.md)|
    |**Document skeleton**|[Interface Template](interface_template.md)|

---

## Part 1 — What makes a good AIDL interface

### Structure and identity

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.AIDL.10** | Every top-level declared vendor type — interface, parcelable, union or enum — shall carry `@VintfStability`. Types nested inside an annotated stable declaration inherit VINTF stability and need not repeat the annotation. | `--stability=vintf` rejects an unannotated top-level parcelable or other stable type. Explicitly annotating a nested type remains acceptable and may improve clarity, but it is not required. |
| **HAL.AIDL.11** | One top-level declaration per file, and the file shall be named after it (`IFrontend.aidl`, `FrontendCapabilities.aidl`). | See [Naming Conventions](../key_concepts/hal/hal_naming_conventions.md). |
| **HAL.AIDL.12** | The package shall mirror the directory path: `com.rdk.hal.<component>[.<subsystem>]`. | `com.rdk.hal.broadcast.frontend` lives in `broadcast/current/com/rdk/hal/broadcast/frontend/`. |
| **HAL.AIDL.13** | A service-published interface shall declare `const @utf8InCpp String serviceName`, and that value shall never change once released. | Clients hard-link against the string; changing it is an unrecoverable break with no version signal. |
| **HAL.AIDL.14** | Only the discovery root shall be registered with the Service Manager. Resource instances shall be reached through it. | `IBroadcastManager` registers; `IFrontend`, `IDemux` and `ICaSlot` are reached via `getFrontend(id)` etc. |
| **HAL.AIDL.15** | Resource enumeration shall be a paired `getXxxIds()` / `getXxx(id)`, where `getXxx(id)` is a lookup and never a factory. | See [HAL Resource Lifecycle](../key_concepts/hal/hal_resource_lifecycle.md). |
| **HAL.AIDL.16** | A resource ID shall be a named type nested in the resource interface, carrying an `UNDEFINED` value — never a bare `int`. | `IFrontend.Id`, `IDemux.Id`. A bare `int` cannot be extended and cannot be type-checked. |
| **HAL.AIDL.17** | IDs shall be documented as opaque. Clients shall not infer meaning, order or contiguity from their values. | |
| **HAL.AIDL.18** | The non-exclusive query surface shall be a separate interface from the exclusive control surface. | `IFrontend` (query, shared) hands out `IFrontendController` (tune, exclusive) from `open()`. |
| **HAL.AIDL.19** | Every interface shall document its threading contract and whether calls may block. | `IFrontendController` states that the service side serialises concurrent calls and that calls may block for the hardware operation. |

The two-interface split in **HAL.AIDL.18** is worth stating plainly, because it is what makes the rest of the design
tractable: holding an interface for a physical resource is not the same as controlling it.

```aidl
@VintfStability
interface IFrontend {
    /** Shared: any number of clients may call these. */
    Id getId();
    boolean isOpen();
    FrontendType[] getFrontendTypes();
    FrontendCapabilities getCapabilities(in FrontendType frontendType);

    /** Exclusive: at most one client holds the controller at a time. */
    @nullable IFrontendController open(in IBroadcastClientToken token);
    void close(in IFrontendController controller);
}
```

### Types

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.AIDL.20** | A physical quantity shall be wrapped in a named parcelable that carries its unit in the type, not passed as a bare scalar. | `Frequency.hertz`, `RfLevel.dBm`, `Ber.errorBitsPerBillion`. A `long frequency` parameter cannot be told apart from a symbol rate. |
| **HAL.AIDL.21** | Every enum shall explicitly declare a backing type and shall include an explicitly valued `UNDEFINED` member. `int` and `UNDEFINED = 0` are the preferred defaults. A smaller backing type or a non-zero `UNDEFINED` value may be used only for an existing-wire or performance reason, documented in the component design and retained for the life of the enum. | Explicit backing prevents the default from changing silently. A non-zero `UNDEFINED` or smaller backing type is appropriate where existing ABI compatibility or high-volume/performance encoding requires it; it shall not be changed later because a client could interpret it differently. |
| **HAL.AIDL.22** | Mutually exclusive alternatives shall be a `union`, not a parcelable with optional fields plus a discriminator. | `FrontendCapabilities.SpecificCapabilities` selects `atsc`/`dvbC`/`dvbS`/`dvbT`. |
| **HAL.AIDL.23** | Where a union's active member is determined by a request argument, the documentation shall state the mapping and the service shall honour it. | The active member always matches the requested `FrontendType`, so the client does not need to inspect the tag. |
| **HAL.AIDL.24** | A field whose zero value is not meaningful shall declare an explicit default. | `long hertz = UNDEFINED;`. This also defines what a client sees when an older service never wrote the field — see **HAL.AIDL.52**. |
| **HAL.AIDL.25** | Every capabilities and parameters parcelable should end with `ParcelableHolder extension`. | Fourteen broadcast parcelables carry one. It is the vendor-data escape hatch, not a place for standard fields — see **HAL.AIDL.53**. |
| **HAL.AIDL.26** | A widely used value type should have no imports, so its generated header is a leaf. | `Frequency` is used by the four tune-parameter parcelables, `FrontendCapabilities` and `SignalInfoValue`. Keeping it import-free means using it can never drag a caller into the circular include that `./scripts/validate_aidl.sh` catches. |
| **HAL.AIDL.28** | Every `String` — field, parameter, return value or constant — shall carry `@utf8InCpp`. | Only the C++ backend is generated, and there a bare `String` is `android::String16` (UTF-16) while `@utf8InCpp String` is `std::string` (UTF-8). Mixing both across one interface makes every caller convert. Checked by `./scripts/validate_aidl.sh`. |

### Behaviour and error signalling

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.AIDL.30** | Failures shall be reported as Binder exceptions. Interfaces shall not define return codes or status out-parameters. | The `Status` object already carries the failure; a second channel only creates disagreement. |
| **HAL.AIDL.31** | "Already claimed by another client" shall be a `null` return on an `@nullable` method, not an exception. | Contention is an expected outcome of a race, not a caller error. |
| **HAL.AIDL.32** | A caller error shall be `EX_ILLEGAL_ARGUMENT`; a wrong-state call shall be `EX_ILLEGAL_STATE`; an operation the platform does not implement shall be `EX_UNSUPPORTED_OPERATION`. | Used consistently across `IFrontend`, `IDemux` and `IRingBuffer`. |
| **HAL.AIDL.33** | Every exception a method can throw shall be documented with its `@exception` tag and the condition that raises it. | Checked for consistency by `./scripts/validate_aidl.sh`. |
| **HAL.AIDL.34** | A release or close method shall check the provenance of the object handed back and throw `EX_ILLEGAL_ARGUMENT` if it did not originate from that same resource instance. | In Broadcast: `close()`, `closeLnb()`, `disconnect()`, `releaseDataProvider()`, `releaseSoftwareInput()`. |
| **HAL.AIDL.35** | Optional behaviour shall be discoverable through `getCapabilities()` and the HAL Feature Profile, never by making a trial call and catching the failure. | An `AUTO` value shall only be advertised where the hardware genuinely auto-detects. |
| **HAL.AIDL.36** | An asynchronous method shall document what its return means and how completion is observed. | `tune()` returns on *acceptance*; progress is observed by polling `getTuneStatus()`. `IFrontendController` states explicitly that no listener exists. |
| **HAL.AIDL.37** | A query method shall not change resource state. | `isOpen()`, `getTuneStatus()` and `getSignalInfo()` are callable at any time. Document the TOCTOU consequence, as `isOpen()` does. |
| **HAL.AIDL.38** | The documentation of a resource ID shall state its lifetime: stable for the lifetime of a service instance, and invalid after a service restart. | The service honours it at runtime — see the [AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md#implementing-the-declared-interface). |
| **HAL.AIDL.39** | Where a component exposes an implementation version, it shall be a separate method from the interface version, documented as carrying no compatibility meaning. | `IBroadcastManager.getImplementationVersion()`. Interface compatibility is reported by `getInterfaceVersion()` alone. |

### Documentation

The AIDL compiler strips every comment, so what ships is whatever the toolchain can map back onto the generated
headers. Documentation is therefore checked as part of the interface, not as a courtesy.

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.AIDL.40** | Every declaration shall carry Doxygen documentation: interfaces, methods, parcelables, unions, enums, nested types, every field and every enum value. | `./scripts/validate_aidl.sh` reports each undocumented declaration by line. Every one fails the check, including an undocumented enum value or union field. |
| **HAL.AIDL.41** | Doc tags shall match the signature: every `@param[in]` shall name a real parameter, and a `void` method shall not document a `@returns`. | Drift in either direction is a check failure, not a warning. |
| **HAL.AIDL.42** | Documentation shall state the contract — ranges, ordering, ownership, lifetime, units, what the service guarantees — rather than restate the identifier. | Compare `IBroadcastClientToken.getWhoAmI()`, which spends most of its comment saying what callers must *not* infer from the result. |
| **HAL.AIDL.44** | AIDL shall be within 120 columns, `clang-format` clean, and every file shall end with a newline. A comment line that consists only of a URL is exempt from the column limit. | `./scripts/validate_aidl.sh` checks both; `./scripts/format_aidl.sh` fixes the formatting. A URL cannot be wrapped without breaking it, and `clang-format` does not try. A URL with other text on the same line is not exempt: move it to its own line. |
| **HAL.AIDL.45** | A deprecated method's documentation shall define the behaviour it keeps — typically a logged no-op — and name its replacement. | Implementations honour that behaviour for as long as the interface exists. |

Comments document each declaration; the requirements that span declarations belong in the component's design
document, built from the [Interface Template](interface_template.md).

---

## Part 2 — Valid extension of a released interface

A released snapshot is immutable. Compatibility is decided by what an *addition* does to the wire contract, because
declaration order **is** the ABI: method position determines the Binder transaction ID, field position determines
parcel layout, and union member position determines the tag value.

### The classification

| Change | Class | Why |
|--------|-------|-----|
| Append a method at the **end** of an interface | **Additive** | Takes the next unused transaction ID. |
| Append a field at the **very end** of a parcelable | **Additive** | Older readers stop early; newer readers see the declared default. |
| Append a value at the **end** of an enum | **Additive** | Existing backing integers are untouched. |
| Append a member at the **end** of a union | **Breaking**, unless gated | A union has no size header, so an older reader cannot skip a tag it does not know. Safe only where the interface guarantees that an older peer never receives the member (**HAL.AIDL.54**). |
| Add a new parcelable, union, enum or interface type | **Additive** | Nothing existing is touched. |
| Add a new `const` to an existing type | **Additive** | Constants are resolved at compile time. |
| Add `@deprecated` documentation | **Bugfix** | Documentation only; the declaration is unchanged. |
| Insert or reorder a method, field, enum value or union member | **Breaking** | Renumbers everything after it. |
| Rename anything | **Breaking** | Source and, for fields, wire mapping. |
| Change a parameter list, a parameter type, a return type or a field type | **Breaking** | Different parcel content under the same transaction ID. |
| Change `in` / `out` / `inout`, `oneway`, or `@nullable` | **Breaking** | Changes the generated signature and the wire direction. |
| Change an enum value's backing integer, or a `const` value | **Breaking** | Old binaries carry the old number. |
| Change a field's declared default | **Breaking** | Silently changes what every short parcel means. |
| Move, re-parent or un-nest a type | **Breaking** | Changes its fully qualified name. |
| Remove anything, including `@VintfStability` | **Breaking** | Deprecate instead (**HAL.AIDL.56**). |
| Change `serviceName` | **Breaking** | And undetectable by version checks — the client simply finds nothing. |

This is the **strict AIDL** rule set. What each class means for the version number, and when a breaking change stops
being possible at all, is defined in the [AIDL Versioning Guide](versioning-guide.md#allowed-and-prohibited-changes).
For the author the consequence is the same in every phase: write to the additive rules from the first release, because
they already bind within a major, and a surface that was never designed to grow cannot start growing after the freeze.

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.AIDL.50** | An addition shall be appended, never inserted. | Applies identically to methods, fields, enum values and union members. |
| **HAL.AIDL.51** | A new parcelable field shall be appended after the current final field — **including after an existing `ParcelableHolder extension`** — and shall declare a default. | The holder is an ordinary field with no special position. Moving it to stay last is itself a breaking change. |
| **HAL.AIDL.52** | A new parcelable field shall be semantically optional in both directions: its default shall mean "not supplied", and an older peer that never writes it shall remain correct. | A required field cannot be added to a released parcelable at all — add a method that takes a new parcelable instead. |
| **HAL.AIDL.53** | `ParcelableHolder extension` shall carry vendor-specific data only. A field that belongs in the standard contract shall be appended as a real field. | Data smuggled through the holder is invisible to the audit, to VTS and to every other vendor. |
| **HAL.AIDL.54** | A new enum value or union member shall be safe for an older peer to receive, or it shall be gated by a mechanism that prevents the older peer from ever receiving it. | See the worked example below. |
| **HAL.AIDL.55** | Extending a **client-hosted** interface — a token, listener or callback — shall be treated as extending a *client*, not a service. | The service becomes the caller, so the new method is only present if the *client* is new. See [Direction matters](#direction-matters-extending-a-client-hosted-interface). |
| **HAL.AIDL.56** | Nothing shall be removed. A withdrawn method shall stay in the interface, marked `@deprecated` with date, reason and replacement. | Its documented behaviour is defined by **HAL.AIDL.45**. The wider process is in [HAL API Deprecation Governance](../key_concepts/hal/hal_api_deprecation_governance.md). |
| **HAL.AIDL.57** | An incompatible redesign shall be introduced as a new type or interface alongside the old one, which keeps working while clients migrate. | `IBootReason` → `IBootNew`, not a breaking edit. |

### Worked example: extending the signal-info surface

Suppose a new signal metric — Modulation Error Ratio — has to be reported by `getSignalInfo()`. Two declarations are
extended, each by appending. Advertising it needs no AIDL change at all: a frontend that supports it simply lists the
new property in `FrontendCapabilities.signalInfoProperties`.

```aidl
// SignalInfoProperty.aidl — appended after the current final value
enum SignalInfoProperty {
    UNDEFINED = 0,
    // ... existing values, positions unchanged ...
    /** DVB-S2/S2X input stream identifier. */
    DVB_S_INPUT_STREAM_ID,
    /** Modulation error ratio in dB. */
    MER,                          // additive: next implicit value
}

// SignalInfoValue.aidl — appended after the current final member
union SignalInfoValue {
    /** A modulation error ratio, carrying its unit in the type. */
    @VintfStability
    parcelable Mer {
        /** The modulation error ratio in dB. */
        float dB;
    }

    // ... existing members, tag values unchanged ...
    /** DVB-S2/S2X input stream identifier. */
    DvbSInputStreamId dvbSInputStreamId;
    /** Modulation error ratio. */
    Mer mer;                      // next tag value: safe only because it is gated
}
```

The enum value is additive. The union member is not, by itself — an older reader cannot skip a tag it does not know —
so the design has to guarantee that no older peer ever receives it. Here it does, in both directions:

- **New client, old service.** The client asks for `MER`. The old service does not know the value. It must not fall
  over: it returns `Readiness.UNSUPPORTED` for that entry, which is exactly what a client asking
  for an unsupported property gets anyway.
- **Old client, new service.** The old client never asks for `MER`, and `getSignalInfo()` returns one entry per
  requested property in the requested order. The new tag is therefore unreachable for that client. A service that
  volunteered `mer` unrequested would hand an old client a tag it cannot decode — that is the failure **HAL.AIDL.54**
  exists to prevent.

The request-list design is what makes the union extensible at all. An interface that returned "everything the
frontend knows" as a union array would have no such gate. The structural audit cannot see the gate either, so it still
reports the union change as breaking; the
[AIDL Versioning Guide](versioning-guide.md#why-an-added-union-arm-is-breaking) explains how the gate is recorded.

The same cannot be said for two changes that were made to broadcast at `0.1.0.0`:

```aidl
// Breaking, even though it looks like a small edit.
@nullable IFrontendController open();                                  // was
@nullable IFrontendController open(in IBroadcastClientToken token);    // now
```

Adding the token parameter changed the parcel content of an existing transaction, so the edit is breaking and every
existing consumer has to rebuild. Designed additively, the same capability arrives as a **new** method —
`openWithToken()` — leaving `open()` in place and documented. The `SignalInfoValue` member reordering that accompanied
it falls in the same category: tags moved, so every old binary decodes the wrong member.

### Direction matters: extending a client-hosted interface

`IBroadcastClientToken` is implemented by the *client* and called by the *service*. The compatibility asymmetry
reverses with it: the party that must be new is the callee.

```aidl
@VintfStability
interface IBroadcastClientToken {
    @utf8InCpp String getWhoAmI();
    // Appending a method here does NOT make it safe for the service to call.
}
```

A service that calls an appended method on a token hosted by an older client receives
`STATUS_UNKNOWN_TRANSACTION`; how the service handles that is in the
[AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md#calling-client-hosted-objects). For
the author, the consequence is that a client-hosted interface should be kept as small as it can be. The token's
single method exists only to label a log line, and its documentation says so.

---

## Part 3 — Designing for client death

### Why the interface has to plan for it

An exclusive resource granted to a client that then dies is a resource lost until the service process restarts. No
amount of client-side discipline fixes this, because the failure mode being defended against is precisely the one in
which the client runs no more code: `SIGKILL`, an OOM kill, a segfault, a container teardown.

Four properties are needed, and none of them can be retrofitted by an implementation if the interface did not plan
for them:

1. **A resource must survive its client.** A crashed client shall not be able to hold the only frontend on the box.
2. **Recovery must not need the dead client.** An `unregister()`-style handshake cannot help: the only party able to
   pass the matching object is the one that died.
3. **Recovery must be immediate.** A timeout or lease expiry makes the resource unavailable for the length of the
   timeout, and makes the interface's behaviour depend on a number nobody specified.
4. **Cleanup must be provable.** "Kill a client holding a claim and confirm another can acquire it" has to be a test
   a VTS suite can run.

The mechanism Binder provides is `linkToDeath()`, and it has one hard constraint that shapes the interface:
**`linkToDeath()` works only on a remote proxy.** A service cannot link to death on an object it hosts itself. So
something the *client* hosts has to cross the boundary, and it has to be visible in the AIDL signature. This is an
interface design decision, not an implementation detail.

There are two legitimate shapes for it, both already in the repository:

| Shape | Used by | When |
|-------|---------|------|
| A **client-hosted listener** already required by the design | `IRingBuffer.registerProducer()` / `registerConsumer()` — the listener is the client's object, so the implementation links to its death and needs nothing extra. | The interface is event-driven and already passes a callback across the boundary. |
| An **explicit client token** | `IBroadcastClientToken`, passed as the first argument to `IFrontend.open()`, `openLnb()`, `acquireDataProvider()`, `IDemux.connect()` and `acquireSoftwareInput()`. | The interface is polling-based, so no callback object exists to borrow. |

Broadcast is the second case by deliberate choice: it has no listeners anywhere, tune status is polled, and so
ownership had to be given a type of its own.

```aidl
/**
 * @brief Opaque token identifying the client that owns an exclusive claim.
 *
 * The token is implemented and hosted by the client, not by the service, which is what makes it useful: the service
 * receives a remote Binder proxy and can therefore link to its death.
 */
@VintfStability
interface IBroadcastClientToken {
    @utf8InCpp String getWhoAmI();
}
```

### Requirements

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.AIDL.60** | Every exclusive claim shall be bound to the lifetime of a client-hosted Binder object — an existing client-hosted listener, or an explicit client token. | Without one, the interface has no way to be made crash-safe later. |
| **HAL.AIDL.61** | The binding shall be explicit in the signature. Ownership shall not be inferred from the calling PID or UID. | A PID is not a Binder and cannot be linked to; it is also reused. Broadcast passes the token as the first argument to every acquiring call, so the obligation is visible at the call site. |
| **HAL.AIDL.62** | Every acquiring call shall document `@exception EX_ILLEGAL_ARGUMENT` for a null token, and for a token that is not hosted by the caller. | The token parameter is not `@nullable`. |
| **HAL.AIDL.63** | A component that issues a client token shall be designed for one token per client, shared by every acquiring call, and its documentation shall say so. | `IBroadcastClientToken`. A token per claim loses the property that one death frees the whole pipeline. |
| **HAL.AIDL.64** | The component's documentation shall state what a client's death releases and in which order, so every implementation tears down the same way. | In Broadcast: filters before the demultiplexer, the provider before the frontend. |

How a service recovers the claim — linking to death, cascading release, idempotent teardown — is defined in the
[AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md#binder-death-handling). How a client
hosts its token and reacts to service death is in
[AIDL Client Implementation Guidelines](aidl_client_implementation_guidelines.md#client-obligations), and the VTS test that proves it
is in [Binder Death Testing](testing-strategy.md#binder-death-testing).

### Anti-patterns

| Anti-pattern | Why it fails |
|--------------|--------------|
| A token hosted by the service and handed to the client | The service cannot `linkToDeath()` its own object. The claim then follows the service's lifetime, which is never the question being asked. |
| Identifying the owner by PID or UID from the Binder call | Not linkable, and PIDs are reused. A new process inheriting a PID would inherit a claim (**HAL.AIDL.61**). |
| Requiring `unregister()` before the resource frees | The only party that can call it is the one that died. |
| A keep-alive or lease-renewal method in the interface | Invents a timeout constant, delays recovery, and confuses a slow client with a dead one. |
| A token parameter per claim instead of per client | Loses the property that one death frees the whole pipeline (**HAL.AIDL.63**). |

---

## Related Pages

!!! tip "Related Pages"
    - [AIDL Versioning Guide](versioning-guide.md)
    - [AIDL Service Implementation Guidelines](aidl_service_implementation_guidelines.md)
    - [AIDL Client Implementation Guidelines](aidl_client_implementation_guidelines.md)
    - [AIDL Interface Testing Strategy](testing-strategy.md)
    - [HAL Resource Lifecycle](../key_concepts/hal/hal_resource_lifecycle.md)
    - [HAL Session State Management](../key_concepts/hal/hal_session_state_management.md)
    - [HAL Feature Profiles](../key_concepts/hal/hal_feature_profiles.md)
    - [HAL API Deprecation Governance](../key_concepts/hal/hal_api_deprecation_governance.md)
    - [HAL Naming Conventions](../key_concepts/hal/hal_naming_conventions.md)
    - [Client Usage of Stable AIDL](../whitepapers/client_usage_of_stable_aidl.md)
    - [Interface Template](interface_template.md)
    - [Android AIDL Versioning](https://source.android.com/docs/core/architecture/aidl/aidl-versioning)
