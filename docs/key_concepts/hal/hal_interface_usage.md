# HAL Interface Usage

How a HAL component is used by the two processes either side of it: which code
each one compiles, which direction the calls run, and how each selects the
version it builds against.

## Two processes, one contract

A HAL component is a contract between two processes built and delivered by
different organisations:

- the **vendor HAL** implements it and registers it with the service manager — the **server**;
- the **middleware** binds to that service and calls it — the **client**.

The generated C++ gives each side its half: the implementer derives from a `Bn`
stub, the caller holds a `Bp` proxy. Neither side writes it by hand.

```mermaid
flowchart LR
    SM(["service manager"])

    subgraph MW["Middleware process — client"]
        direction TB
        MWA["application code"]
        MWP["BpAudioDecoder<br/>proxy — calls out"]
        MWS["BnAudioDecoderEventListener<br/>stub — receives callbacks"]
        MWA --- MWP
        MWA --- MWS
    end

    subgraph HAL["Vendor HAL process — server"]
        direction TB
        HALI["hardware implementation"]
        HALS["BnAudioDecoder<br/>stub — serves calls"]
        HALP["BpAudioDecoderEventListener<br/>proxy — calls back"]
        HALI --- HALS
        HALI --- HALP
    end

    HALS -. registers .-> SM
    SM -. discovers .-> MWP
    MWP ==>|"open · getState · getCapabilities"| HALS
    HALP ==>|"onEvent"| MWS
```

In every component that defines a listener, both processes contain a `Bp` proxy
*and* a `Bn` stub. That is 15 of the 21 components in `versions_released.yaml`;
`bootreason`, `common`, `deepsleep`, `deviceinfo`, `indicator` and `panel`
define none.

## The roles invert inside a single component

The interfaces are not one-directional. Listeners run the other way:

```aidl
// IAudioDecoderManager
IAudioDecoder.Id[] getAudioDecoderIds();                        // client calls
@nullable IAudioDecoder getAudioDecoder(
    in IAudioDecoder.Id decoderResourceId);                     // client calls

// IAudioDecoder
@nullable IAudioDecoderController open(
    in Codec codec, in boolean secure,
    in IAudioDecoderControllerListener audioDecoderControllerListener);  // client SUPPLIES an implementation
boolean registerEventListener(
    in IAudioDecoderEventListener audioDecoderEventListener);   // client SUPPLIES an implementation
```

A listener is passed *into* the HAL, so the **middleware implements `Bn`** for
it and the **vendor HAL calls it through `Bp`**. 56 of the 152 interfaces in the
released tree are `*Listener` callbacks.

```mermaid
sequenceDiagram
    autonumber
    participant MW as Middleware — client
    participant SM as Service manager
    participant HAL as Vendor HAL — server

    HAL->>SM: register audiodecoder service
    MW->>SM: getService IAudioDecoderManager
    SM-->>MW: proxy
    MW->>HAL: getAudioDecoderIds()
    HAL-->>MW: Id list
    MW->>HAL: getAudioDecoder(id)
    HAL-->>MW: IAudioDecoder proxy
    MW->>HAL: registerEventListener(listener)
    Note over MW,HAL: the listener is implemented BY the middleware
    MW->>HAL: open(codec, secure, controllerListener)
    HAL-->>MW: IAudioDecoderController proxy
    HAL->>MW: onEvent(...)
    Note over MW,HAL: the HAL is now the caller — the roles have inverted
```

So neither process is purely a client or purely a server. Each is a client of
some interfaces in a component and a server of others, and the two are mirrors
of one another.

## What each process builds

Both compile the same generated code, for every component and version they use.
The client/server split runs *per interface*, not per process, so neither side
can drop a half.

**The unit a consumer selects is (component, version), never (component, role).**

## Version selection

Each layer pins its own set of versions and builds against it. Middleware and
vendor are built and delivered separately, and each pin is a deliberate choice:
moving up to a later revision means deciding what to implement against it and
when to move.

Layer owners approve independently versioned baselines; Release Management
validates and publishes them. A vendor baseline selects one version per
included interface, while a middleware baseline may offer several versions
from which consumers select. The [Baseline Release Guide](../../governance/baseline-releases.md)
defines that hand-off and the required qualification of supported pairings.

**What a side builds against and what it runs against are not the same thing.**
Both matter, and they have different rules:

| Pin | What it means |
| --- | ------------- |
| **Builds against** | One chosen version, per component. The code is written to that interface, so the choice is fixed at build time and changing it is a decision someone makes. |
| **Runs against** | That version, or a later minor or patch within the same era and major. For example, a `0.2.3.0` server serves a client built against `0.2.0.0`. |

A build pinned to `0.2.0.0` does not require an exact `0.2.0.0` server.

**How far the two pins may differ depends on the era.** While a component is
`0.x`, a major bump is a breaking change, so middleware and vendor must be
**aligned on the major** — which couples their release cadences to each other.
Within the same major, the era-0 guard also requires the service not to be
older than the client's selected binding. After a component adopts frozen-AIDL
discipline the interface is additive-only, and the vendor can hold a major while
the middleware versions independently.

Compatibility is checked at runtime rather than assumed. While a component is
in era `0`, [`halcompat::isCompatible()`](../../../halcompat/current/include/halcompat.h)
is the required guard that refuses a mismatched pairing. Once a component is
frozen, `halcompat.h` is optional: the client may keep using it or read
`getInterfaceVersion()` and gate later additions on it, as on Android. The rules are documented in
[Client Usage of Stable AIDL](../../whitepapers/client_usage_of_stable_aidl.md)
and the [Versioning Guide](../../standards/versioning-guide.md).

```mermaid
flowchart LR
    subgraph SNAP["Released snapshots — keyed by component and version"]
        direction TB
        S1["audiodecoder/0.2.0.0"]
        S2["audiodecoder/0.1.0.0"]
        S3["common/0.2.0.0"]
    end

    MWM["middleware manifest<br/>audiodecoder: 0.2.0.0"] -->|selects| S1
    VM["vendor manifest<br/>audiodecoder: 0.2.0.0"] -->|selects| S1

    S1 --> MWB["middleware build<br/>Bp for IAudioDecoder<br/>Bn for its listeners"]
    S1 --> VB["vendor build<br/>Bn for IAudioDecoder<br/>Bp for its listeners"]
```

The two layers select their own rows, subject to the era rule above: while a
component is `0.x` they must land on the same major, and each may sit at a
different minor or patch within it. That is what makes the snapshot tree the
shared artefact and the version choice a per-consumer one.

A manifest pins the components a layer names; every dependency is then built at
the exact version its dependent links, because the build closure is keyed by
`(component, version)`. Where two consumers need different versions of the same
component, both are built side by side — `common@0.1.0.0` and `common@0.2.0.0`
coexist in one build, each serving the dependent that asked for it. Once
installed, the version in the library name and in the staged header path keeps
them apart; the layout is in
[Third-Party Build Integration](../../standards/build_integration.md).
This is build/install coexistence, not symbol isolation within a process.
The [image requirements](../../standards/yocto_integration.md#production-image-requirements)
restrict device contents to the selected consumers' runtime dependencies.
