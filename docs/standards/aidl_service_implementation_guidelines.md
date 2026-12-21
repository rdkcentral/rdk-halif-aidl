# AIDL Service Implementation Guidelines

This page defines what a HAL **service implementation** has to do at runtime to honour the interface it implements:
how it behaves towards older and newer clients, how it calls objects that clients host, and how it recovers exclusive
resources when a client dies.

It is the implementation-time companion to the [AIDL Interface Specification Guidelines](aidl_interface_guidelines.md),
which define how the interface itself is written. Client-side obligations are in
[AIDL Client Implementation Guidelines](aidl_client_implementation_guidelines.md); version numbers, compatibility states and the release audit are in the
[AIDL Versioning Guide](versioning-guide.md).

Examples are taken from the [Broadcast HAL](https://github.com/rdkcentral/rdk-halif-aidl/tree/develop/broadcast/current)
and the [Ring Buffer HAL](https://github.com/rdkcentral/rdk-halif-aidl/tree/develop/ringbuffer/current).

---

## How to read this page

Requirements are numbered `HAL.SVC.n` and are intended to be checkable in review and by VTS. **Shall** is a
requirement; **should** is a strong recommendation that needs a recorded reason to deviate from.

The rules apply between any two releases that are compatible under the
[AIDL Versioning Guide](versioning-guide.md#compatibility-states): every frozen release of a component, and every
pre-`1.0.0.0` release that shares a major.

---

## Implementing the declared interface

Additive-only AIDL keeps the *wire* compatible. It guarantees nothing about behaviour, so a service carries the
obligations that keep an older client working against a newer implementation.

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.SVC.1** | A service shall implement every method of the interface version it is built against. A method it cannot support shall throw `EX_UNSUPPORTED_OPERATION`. | Never a silent success, and never a stub that returns default-initialised data as if it were real. |
| **HAL.SVC.2** | Adding support for a new method shall not change the behaviour of an existing one, and shall not make a previously valid call sequence invalid. | An older client's sequence keeps working unchanged. |
| **HAL.SVC.3** | A service shall reject an unrecognised enum value or union tag from a client with `EX_ILLEGAL_ARGUMENT`. | Never undefined behaviour, never a crash. Input arrives from another process and is untrusted. |
| **HAL.SVC.4** | When a parcelable received from a client contains a field appended in a later release, and that field holds its declared default, the service shall treat the field as not supplied and behave exactly as the release that preceded the field. | An older client was built before the field existed, so it never writes it: its parcel is shorter, and the service's reader fills the field with the declared default. The service cannot tell that from a newer client that left the field unset, and must not need to — both mean "not supplied". Example: a later release appends `int timeoutMs = UNDEFINED;` to a request parcelable; a request with `timeoutMs == UNDEFINED` gets the timeout behaviour the earlier release defined. The interface side of this rule is **HAL.AIDL.52** in the [AIDL Interface Specification Guidelines](aidl_interface_guidelines.md#part-2-valid-extension-of-a-released-interface). |
| **HAL.SVC.5** | A service shall not return an enum value or union tag that the client could not have asked for. | The runtime gate that keeps an older client from receiving a value it cannot decode. |
| **HAL.SVC.6** | `getInterfaceVersion()` and `getInterfaceHash()` shall report the truth. `"notfrozen"` shall appear only on development builds. | Stamped by `./scripts/release.sh` at freeze time. |
| **HAL.SVC.7** | Where a component exposes an implementation version, it shall be independent of the interface version, and its name shall be stable across releases of the same implementation. | `IBroadcastManager.getImplementationVersion()`. One implementation version may serve several interface versions and vice versa. |
| **HAL.SVC.8** | Resource IDs shall be stable for the lifetime of a service instance. | |
| **HAL.SVC.9** | After a service restart, every Binder object issued by the previous instance shall be rejected, and no claim from it shall be honoured. | Numeric IDs may legitimately repeat; the objects behind them are new. The provenance check on every release or close method does this work. |
| **HAL.SVC.10** | A deprecated method shall keep its documented behaviour — typically a logged no-op — for as long as the interface exists. | It shall not start throwing once the replacement lands. See [HAL API Deprecation Governance](../key_concepts/hal/hal_api_deprecation_governance.md). |

---

## Calling client-hosted objects

A token, listener or callback is implemented by the *client* and called by the *service*, so the compatibility
asymmetry reverses: a method appended to a client-hosted interface exists only if the **client** is new.

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.SVC.11** | A service shall treat `STATUS_UNKNOWN_TRANSACTION` from a client-hosted object as "this client predates the method", not as an error. | A service that calls an appended method on a token hosted by an older client receives exactly this status. |
| **HAL.SVC.12** | A service should gate a call to a method appended to a client-hosted interface on `getInterfaceVersion()` of the client-hosted proxy. | The same technique clients use on services, in the other direction. |

---

## Binder death handling

An exclusive resource granted to a client that then dies is lost until the service restarts, unless the service
recovers it. The interface supplies the means — every exclusive claim is bound to a client-hosted Binder object, see
[Designing for client death](aidl_interface_guidelines.md#part-3-designing-for-client-death) — and the service does
the recovery. Binder's `linkToDeath()` works only on a remote proxy, which is why the object has to be hosted by the
client.

| # | Requirement | Comments |
|---|-------------|----------|
| **HAL.SVC.20** | An acquiring call shall reject a null token, or a token that is not a remote Binder hosted by the caller, with `EX_ILLEGAL_ARGUMENT`. | A service-hosted or third-party-hosted token ties the claim to the wrong process lifetime — the exact bug the token exists to prevent. |
| **HAL.SVC.21** | The service shall link to the token's death at acquisition and hold a strong reference for the lifetime of the claim; on explicit release it shall unlink and drop the reference. | Otherwise the link can be collected while the claim is still live. |
| **HAL.SVC.22** | Death shall release **every** claim made with that token. | Not just the most recent one. A client normally uses one token for frontend, LNB and data provider together. |
| **HAL.SVC.23** | Release shall cascade downstream to upstream, so one death frees the whole pipeline the client held. | In Broadcast: filters before the demultiplexer, the provider before the frontend. |
| **HAL.SVC.24** | Teardown shall be idempotent. An explicit release racing a death notification shall release hardware exactly once. | One "already torn down" decision, taken under the same lock that serialises the resource's state changes. |
| **HAL.SVC.25** | After teardown the resource shall be immediately reacquirable, and `isOpen()` / `isConnected()` shall report it free. | No lingering reservation, no cooling-off period. |
| **HAL.SVC.26** | Cleanup shall require no call from any surviving peer. | The surviving side may not even know the resource existed. |
| **HAL.SVC.27** | Cleanup shall release non-Binder resources too: file descriptors, memory mappings, and the hardware itself. | A ring buffer's outstanding acquire is discarded on producer death and released on consumer death (`HAL.RINGBUF.38`, `HAL.RINGBUF.39`) — the direction changes what happens to the bytes. |
| **HAL.SVC.28** | Binder reference counting on the returned objects may be used as a backstop, but shall not be the primary mechanism. | A weak reference to the controller gets you cleanup when the last proxy goes; it does not tell you whose claim it was, and it does not cascade. |
| **HAL.SVC.29** | Timeouts, heartbeats and lease expiry shall not be used to detect client death. | They are slower, they invent unspecified constants, and they cannot distinguish a dead client from a busy one. |
| **HAL.SVC.30** | Where the interface permits a non-owner to hold a proxy, the service shall check the caller against the token that owns the claim. | The token gives the service an identity to check; provenance checking alone only proves where an object came from, not who is entitled to release it. |

Death-driven release is verified by VTS — see
[Binder Death Testing](testing-strategy.md#binder-death-testing).

### What death recovery looks like

```mermaid
sequenceDiagram
    participant C as Client process
    participant F as IFrontend
    participant D as IDemux and controller
    participant HW as Hardware

    C->>F: open(token)
    F-->>C: IFrontendController
    Note over F: linkToDeath(token), strong ref held
    C->>F: acquireDataProvider(token)
    F-->>C: IDemuxDataProvider
    C->>D: connect(token, provider)
    D-->>C: IDemuxController
    C->>D: openFilter(...) x N on the controller

    Note over C: SIGKILL - no client code runs
    C--xF: token dies

    Note over D,HW: filters closed
    Note over D,HW: demux disconnected
    Note over F,HW: provider released
    Note over F,HW: frontend closed, tuning stopped
    Note over F: isOpen() == false, immediately reacquirable
```

### Anti-patterns

| Anti-pattern | Why it fails |
|--------------|--------------|
| Identifying the owner by PID or UID from the Binder call | Not linkable, and PIDs are reused. A new process inheriting a PID would inherit a claim. |
| A keep-alive heartbeat or lease renewal | Invents a timeout constant, delays recovery, and confuses a slow client with a dead one (**HAL.SVC.29**). |
| Relying on the returned controller's refcount alone | Works by accident for the simple case; gives no owner identity and no cascade (**HAL.SVC.28**). |
| Releasing hardware in both the explicit path and the death path | Double release. Needs the single idempotent decision of **HAL.SVC.24**. |
| Releasing only the claim made last with a token | Leaves the rest of the pipeline held by a dead client (**HAL.SVC.22**). |

---

## Related Pages

!!! tip "Related Pages"
    - [AIDL Interface Specification Guidelines](aidl_interface_guidelines.md)
    - [AIDL Client Implementation Guidelines](aidl_client_implementation_guidelines.md)
    - [AIDL Versioning Guide](versioning-guide.md)
    - [AIDL Interface Testing Strategy](testing-strategy.md)
    - [HAL Resource Lifecycle](../key_concepts/hal/hal_resource_lifecycle.md)
    - [HAL API Deprecation Governance](../key_concepts/hal/hal_api_deprecation_governance.md)
