# AudioMixer HAL

## Overview

The AudioMixer HAL provides access to platform audio mixing resources, abstracting complex hardware and middleware audio routing logic into a unified interface. It supports secure and non-secure audio processing paths, input stream mixing, and output port control. The HAL exposes both static capabilities (e.g., supported content types and output formats) and dynamic control interfaces (e.g., property-based output configuration, mixing state transitions).

Multiple mixer instances can exist on a platform, each mixing several concurrent PCM inputs into one or more outputs. Mixer 0 (`MIXER_SYSTEM`) is the system mixer; each further mixer serves a separate output, such as associated audio on headphones. Output ports carry PCM or an encoded format (AC3, EAC3, MAT, DTS), with extensible AQ (Audio Quality) processor and parameter interfaces such as Dolby MS12.

---

!!! info "References"
    |||
    |-|-|
    |**Interface Definition**|[audiomixer/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/main/audiomixer/current)|
    |**Interface Version**|`current`|
    |**HAL Interface Type**|[AIDL and Binder](../introduction/aidl_and_binder.md)|

---

!!! tip "Related Pages"
    * [HAL Feature Profile](../key_concepts/hal/hal_feature_profiles.md)
    * [HAL Interface Overview](../key_concepts/hal/hal_interfaces.md)

---

## Functional Overview

The AudioMixer HAL enables platform-abstracted audio mixing across secure and non-secure paths. It manages PCM input stream types (e.g., TTS, STREAM, CLIP) and output routing. Each mixer resource may expose one or more output ports with configurable properties and format negotiation.

Mixer instances are accessed and controlled via `IAudioMixer`, with additional lifecycle and runtime control through `IAudioMixerController`. Output configuration is handled per-port using `IAudioOutputPort`, which supports listener registration for runtime changes.

---

## Implementation Requirements

| # | Requirement | Comments |
| - | ----------- | -------- |
| HAL.AUDIOMIXER.1 | The service shall expose all available mixers through `IAudioMixerManager`. | |
| HAL.AUDIOMIXER.2 | Each `IAudioMixer` shall expose at least one `IAudioOutputPort`. | |
| HAL.AUDIOMIXER.3 | The mixer shall support querying `Capabilities` via `getCapabilities()`. | |
| HAL.AUDIOMIXER.4 | The controller shall support `start`, `stop`, `flush`, and `signalEndOfStream`. | |
| HAL.AUDIOMIXER.5 | Output port properties shall be readable via `IAudioOutputPort.getProperty()` and writable via `IAudioOutputPortController.setProperty()` (controller acquired via `IAudioOutputPort.open()`). | |
| HAL.AUDIOMIXER.6 | Null values for `Capabilities.name` or `OutputPortCapabilities.portName` are allowed but discouraged. | For debugging support. |

---

## Interface Definitions

| AIDL File                     | Description                                            |
| ----------------------------- | ------------------------------------------------------ |
| IAudioMixer.aidl              | Main resource control interface                        |
| IDolbyMs12_2_6_Dap.aidl       | Dolby MS12 2.6 runtime command interface              |
| DolbyMs12_2_6_DapCapabilities.aidl | Supported Dolby MS12 2.6 runtime commands         |
| IAudioMixerManager.aidl       | Interface for mixer enumeration                        |
| IAudioMixerController.aidl    | Stateful runtime mixer control                         |
| IAudioMixerEventListener.aidl | Event callbacks (errors, state changes, codec updates) |
| IAudioOutputPort.aidl         | Output port control interface                          |
| IAudioOutputPortListener.aidl | Listener interface for port events                     |
| ActiveOutputFormat.aidl       | The audio an output port is emitting now               |
| ImmersiveFormat.aidl          | Immersive audio on an output (Dolby Atmos, DTS:X)      |
| IAudioCapture.aidl            | Output-port audio capture control interface            |
| IAudioCaptureListener.aidl    | Audio capture callbacks                                |
| AudioCaptureData.aidl         | Audio capture metadata payload                         |
| AudioCapturePcmInfo.aidl      | PCM capture format metadata                            |
| Channel.aidl                  | Channel position enum for `AudioCapturePcmInfo.channelMap` and `ActiveOutputFormat.channelMap` |
| AudioCaptureError.aidl        | Audio capture error codes                              |
| Capabilities.aidl             | Supported inputs, secure path flag and supported properties |
| MixerInput.aidl               | Per-input supported content type definitions           |
| OutputPortCapabilities.aidl   | Describes per-port format and property support         |
| OutputFormat.aidl             | Enumerates output encoding formats                     |
| Property.aidl                 | Mixer-level configurable properties                    |
| OutputPortProperty.aidl       | Output port-level configurable properties              |
| AQProcessor.aidl              | Supported audio post-processing processor types        |
| DolbyMs12_2_6_LevellerMode.aidl | MS12 volume leveller mode enum                      |
| DolbyMs12_2_6_VirtualizerMode.aidl | MS12 surround virtualizer mode enum               |
| DolbyMs12_2_6_IeqMode.aidl    | MS12 intelligent equalizer mode enum                   |
| DolbyMs12_2_6_GeqMode.aidl    | MS12 graphic equalizer mode enum                       |
| DolbyMs12_2_6_DrcMode.aidl    | MS12 dynamic range control mode enum                   |
| DolbyMs12_2_6_DownmixMode.aidl | MS12 downmix mode enum                                |
| ContentType.aidl              | Classifies audio input usage (STREAM, CLIP, TTS)       |
| AudioSourceType.aidl          | Audio source types for mixer input routing             |
| InputRouting.aidl             | Maps audio sources to mixer inputs, with a mix weight  |
| Codec.aidl                    | Imported from audiodecoder HAL                         |
| State.aidl                    | Lifecycle state machine (READY, STARTED, etc.)         |
| ConnectionState.aidl          | Physical or logical connection status for output ports |

---

## Initialization

The AudioMixer HAL service is initialized by systemd, registered with the Binder Service Manager, and made discoverable to the middleware through `IAudioMixerManager`. Mixer instances are statically defined in the platform configuration and reported through `getAudioMixerIds()`.

---

## Product Customization

* Mixers are uniquely identified via `IAudioMixer.Id` enum values.
* Capabilities are queried using `getCapabilities()` and may differ per instance.
* Mixer resources are declared in the HFP YAML including `supportsSecure`, input configurations, and multi-instance support.
* Output ports may vary in capability (formats, pass-through support, AQ processors such as Dolby MS12 2.6 DAP, and `supportsAudioCapture`).

---

## System Context

```mermaid
flowchart TD
  subgraph App
    A1[Client]
    A1 -->|getAudioMixerManager| B1
  end

  B1[IAudioMixerManager]
  B2[IAudioMixer]
  B3[IDs]
  B4[IAudioOutputPort]
  C1[Capabilities]
  C2[Codec array]
  C3[OutputPortProperty]
  C4[IAudioOutputPortListener]
  C5[IAudioMixerEventListener]
  D1[IAudioMixerController]
  E1[Lifecycle]
  E2[MixerProperty]

  B1 -->|getAudioMixer| B2
  B2 -->|getAudioOutputPortIds| B3
  B2 -->|getAudioOutputPort by id| B4
  B2 -->|getCapabilities| C1
  B2 -->|getCurrentSourceCodecs| C2
  B4 -->|get or set Property| C3
  B4 -->|registerEventListener| C4
  B2 -->|registerEventListener| C5
  B2 -->|control| D1
  D1 -->|start / stop / flush| E1
  D1 -->|setProperty| E2

  classDef background fill:#121212,stroke:none,color:#E0E0E0;
  classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#E0E0E0;
  classDef lightGrey fill:#616161,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
  classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
  classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
  classDef default fill:#1E1E1E,stroke:#E0E0E0,stroke-width:1px,color:#E0E0E0;

  A1:::blue
  B1:::wheat
  B2:::wheat
  B4:::wheat
  C4:::wheat
  C5:::wheat
  D1:::wheat

  B3:::green
  C1:::green
  C2:::green
  C3:::green
  E1:::green
  E2:::green
```

---

## Resource Management

* Mixers are acquired via `IAudioMixerManager.getAudioMixer()`.
* Output ports are accessed using `getAudioOutputPortIds()` and `getAudioOutputPort(id)`.
* Clients may register listeners for runtime changes.
* When clients exit, cleanup is expected at the middleware layer. HAL should handle dangling references safely.

---

## Operation and Data Flow

* Mixer inputs take PCM, each with a declared `ContentType`. Decoding happens upstream, in the Audio Decoder; mixing many PCM streams (application audio, system sounds) into one is the job of a middleware PCM pre-mixer, not of the mixer.
* One middleware audio presentation manager holds the mixer controller and makes every routing change. Players ask it to add or remove their audio; it issues the atomic `setInputRouting()` calls.
* Inputs are weighted and mixed into one or more outputs.
* Output formats can be negotiated and configured using `IAudioOutputPortController.setProperty(OUTPUT_FORMAT, ...)` (controller acquired via `IAudioOutputPort.open()`).
* For Dolby MS12 2.6 ports, `IAudioOutputPortController.getDolbyMs12_2_6_Dap()` returns the `IDolbyMs12_2_6_Dap` runtime command interface (bass enhancer, volume leveller, surround virtualizer, dialogue enhancer, EQ modes, DRC, Atmos lock, downmix, volume modeler, centre spreading, active downmix). Because the interface is acquired from the port controller, the port controller's ownership boundary gates all DAP access — reads as well as writes — for the lifetime of the controller. Port-level MS12 audio profile selection is exposed via `OutputPortProperty.DOLBY_MS12_AUDIO_PROFILE` against the profiles enumerated in `OutputPortCapabilities.dolbyMs12AudioProfiles`. `setAtmosLock()` is the only Atmos lock control in the HAL.
* Where `OutputPortCapabilities.supportsAudioCapture` is true, capture is created from `IAudioOutputPortController.getAudioCapture(listener)` — like DAP runtime control, capture acquisition is gated by holding the port controller acquired via `IAudioOutputPort.open()`.
* Audio capture uses a shared-memory ring buffer returned by `getSharedMemory(out long[] sharedMemorySizeBytes)` (length-1 array carries the buffer size; AIDL primitives cannot be `out` parameters), with `releaseData()` acknowledgements after `onDataAvailable()` callbacks.
* Output formats, including passthrough where supported, are dynamically switchable if capabilities permit.

---

## Mixing, Volume, and Ducking

This section explains how audio is combined inside the mixer, how gains are applied, and how the HAL prevents clipping when several sounds play at once. It is written for readers who have not worked with audio mixing before.

### Core concepts

**A mixer combines audio.** It takes several PCM input streams (one per source — for example, the main programme audio, descriptive narration, and a system notification beep), adds their samples together, and produces one or more outputs (for example, HDMI to a TV, S/PDIF to a soundbar).

**Full scale and clipping.** Digital audio has a maximum amplitude called *full scale* (`+1.0` on a normalised scale, or the largest signed integer in the chosen bit depth). If you naively add two full-scale signals together you get a result that is twice full scale — which the hardware cannot represent. The peaks get *clipped* (chopped flat), which sounds harsh and distorted.

**Gain controls.** Three controls set how loud audio leaves the device:

| Control | API | Purpose |
|---|---|---|
| Mix weight | `InputRouting.weight` in `IAudioMixerController.setInputRouting()` | How much *this one input* contributes to the mix: 0.0 silent to 1.0 unity |
| Output port volume | `IAudioOutputPortController.setProperty(VOLUME, ...)` | How loud the *combined mix* leaves the device on one port (controller acquired via `IAudioOutputPort.open()`) |
| Output port mute | `IAudioOutputPortController.setProperty(MUTE, ...)` | Silences the mix on one port; `VOLUME` keeps its value |

Mix weights set the relative balance between sources. Port volume is the master "speaker" volume. The mixer has no volume or mute of its own.

**The HAL prevents clipping.** The mixer guarantees the output signal will not clip. When the sum of weighted inputs would exceed full scale, the HAL applies headroom management — typically a soft limiter on the master mix bus. Mix weights are the gains the client requests; the HAL handles the math to keep the output safe. Clients do not normalise the weights.

### How sounds combine inside the mixer

```mermaid
flowchart LR
    subgraph Inputs["Mixer inputs (PCM)"]
        A["Main programme<br/>weight 1.0"]
        B["Descriptive audio<br/>weight 0.8"]
        C["System notification<br/>weight 0.7"]
    end

    subgraph Mix["Mix bus"]
        SUM["Sum<br/>(may exceed full scale)"]
        LIM["Headroom limiter<br/>(HAL prevents clipping)"]
    end

    subgraph Output["Output ports"]
        OUT["Per-port VOLUME, MUTE<br/>and OUTPUT_FORMAT"]
    end

    A --> SUM
    B --> SUM
    C --> SUM
    SUM --> LIM --> OUT

    classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;

    A:::blue
    B:::blue
    C:::blue
    SUM:::wheat
    LIM:::wheat
    OUT:::green
```

The client requests a weight per input. The HAL is responsible for the headroom — clients cannot cause the output to clip by setting high weights on several inputs.

### Ramping

Changing a gain instantly during playback causes audible *clicks* or *zipper noise*, so the HAL ramps every gain change a client makes:

| Change | Made with |
|---|---|
| Mix weight of an input that keeps its source | `setInputRouting()` |
| Port volume | `setProperty(VOLUME, ...)` |
| Port mute and unmute | `setProperty(MUTE, ...)` |

The ramp starts when the call returns and reaches the new gain within `IAudioMixerController.RAMP_TIME_MS`. The curve is the vendor's choice; it is monotonic and free of clicks. A conformance test checks a change of weight on a capture port: after the call, the captured level reaches the new gain within `RAMP_TIME_MS` and never moves away from it on the way. `VOLUME` and `MUTE` act on one port only, so their ramps are measured at the output of the port that was changed, not on another port's capture.

!!! warning "Ramp time under review"
    `RAMP_TIME_MS` is 250 ms as a placeholder. The value is a question for the audiomixer review and is not agreed.

### Routing changes

`setInputRouting()` sets the source and weight of every input in one atomic call: every entry is applied, or none is. An entry replaces whatever was routed to that input, so switching an input from one source to another is one call. The call is valid in every state in which the client holds the `IAudioMixerController`, including `READY` and `STARTED`.

After `setInputRouting()` has returned, an input that has been unrouted delivers no more audio data into the mixer. Audio already in the mixer continues through the pipeline to the output ports; the HAL does not flush or mute it. A client that wants silence across a switch mutes the affected output ports and waits `RAMP_TIME_MS` before it changes the routing: `setProperty(MUTE, ...)` returns when the ramp starts, not when the port is silent.

```mermaid
sequenceDiagram
    participant PM as Audio presentation manager
    participant Mix as IAudioMixerController
    Note over Mix: Input 0 = sink 0 at weight 1.0
    PM->>Mix: setInputRouting([{AUDIO_SINK, 1, 0.0}])
    Mix-->>PM: true
    Note over Mix: Sink 0 delivers no more data.<br/>Its audio already in the mixer plays out.
    PM->>Mix: setInputRouting([{AUDIO_SINK, 1, 1.0}])
    Note over Mix: Sink 1 ramps up within RAMP_TIME_MS
```

### Use case 1 — Single-source playback

Main programme audio plays alone. One input is active, no special handling required.

```mermaid
sequenceDiagram
    participant PM as Audio presentation manager
    participant Mix as IAudioMixerController
    PM->>Mix: setInputRouting([{AUDIO_SINK, 0, 1.0}])
    PM->>Mix: start()
    Note over Mix: Main audio plays at unity gain
```

### Use case 2 — Ducking a system sound over main audio

The user is watching a film. A notification beep needs to play. Without ducking, the beep adds to the film and the HAL limiter kicks in — the film gets noticeably quieter for the duration of the beep, which feels glitchy. With ducking, the audio presentation manager lowers the main input's weight for the duration of the beep, giving the beep room without the limiter doing the work.

```mermaid
sequenceDiagram
    participant PM as Audio presentation manager
    participant Mix as IAudioMixerController
    Note over PM,Mix: Main at weight 1.0, system input at weight 0.0

    PM->>PM: System notification triggered
    PM->>Mix: setInputRouting([{MAIN, 0.4}, {SYSTEM, 0.9}])
    Note over Mix: Main ramps 1.0 → 0.4, system 0.0 → 0.9
    Note over PM: Notification beep plays (~1 second)
    PM->>Mix: setInputRouting([{MAIN, 1.0}, {SYSTEM, 0.0}])
    Note over Mix: Main ramps back to 1.0, system to 0.0
```

`{MAIN, 0.4}` stands for the main input's entry with its unchanged source and weight 0.4. Each ramp completes within `RAMP_TIME_MS`.

### Use case 3 — Main + associated audio

For accessibility content (descriptive video, descriptive audio), broadcast streams carry a *main* audio track and an *associated* audio track, decoded to PCM and routed to two mixer inputs. The balance between the two is the ratio of their weights:

| Main weight | Associated weight | Effect |
|---|---|---|
| `1.0` | `0.0` | Main audio only |
| `1.0` | `1.0` | Balanced mix |
| `0.0` | `1.0` | Associated audio only |

### Use case 4 — Multi-stream mix without clipping

Several sources are active at once: main film audio, an in-app voiceover, and a UI beep, all at high weights. The naive sum exceeds full scale.

```mermaid
flowchart LR
    A["Main: weight 1.0<br/>(at 0 dBFS source)"]
    B["Voiceover: weight 0.9"]
    C["UI beep: weight 1.0"]
    SUM["Sum: 290%<br/>WOULD CLIP"]
    LIM["HAL limiter<br/>scales to ≤100%"]
    OUT["Safe output"]

    A --> SUM
    B --> SUM
    C --> SUM
    SUM --> LIM --> OUT

    classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    classDef red fill:#D32F2F,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    A:::blue
    B:::blue
    C:::blue
    SUM:::red
    LIM:::wheat
    OUT:::green
```

The HAL ensures the output stays within full scale. The exact mechanism (master attenuation, soft-knee limiter, per-input scaling) is a vendor implementation detail — what is guaranteed is that the output will not clip. For predictable mixes, the audio presentation manager ducks (use case 2) rather than relying on the limiter.

### Mute behaviour

* **One input:** weight `0.0` in its `InputRouting` entry — that input stops contributing. Remaining inputs keep their weights (no auto-scale-up).
* **One output port:** `OutputPortProperty.MUTE` — silences the mix on that port. The mixer keeps processing its inputs.

### Volume control summary

| API | Scope | Ramped by the HAL | Use for |
|---|---|---|---|
| `IAudioSinkController.setVolume()` / `setVolumeRamp()` | Per stream (sink output) | Per the Audio Sink HAL | Per-stream level; fade-out before stop |
| `InputRouting.weight` via `IAudioMixerController.setInputRouting()` | Per mixer input | Yes, within `RAMP_TIME_MS` | Cross-source balance; ducking; main/associated balance |
| `IAudioOutputPortController.setProperty(VOLUME, ...)` | Per output port | Yes, within `RAMP_TIME_MS` | Master/speaker volume |
| `IAudioOutputPortController.setProperty(MUTE, ...)` | Per output port | Yes, within `RAMP_TIME_MS` | Mute of one output |

---

## Output Ports

This section explains how output ports are typed, how middleware should branch on port type, what combinations are allowed simultaneously, and what happens when a connection is lost or restored at runtime.

### Port types

Each output port declares both a human-readable `portName` (for logs / diagnostics) and a programmatic `portType` from the `OutputPortType` enum. **Branch on `portType`, never on `portName`** — names are HFP-declared and may vary across platforms.

| `OutputPortType` | Typical capabilities | Notes |
|---|---|---|
| `HDMI` | PCM, AC3, EAC3, MAT, TrueHD passthrough | Hot-plug detected via `CONNECTION_STATE` |
| `SPDIF` | PCM, AC3, DTS passthrough | No hot-plug detection on most platforms |
| `OPTICAL` | Same as SPDIF (TOSLINK) | Electrically distinct, same protocol |
| `SPEAKERS` | PCM only | Always connected; no `CONNECTION_STATE` events |
| `BLUETOOTH` | — | Deprecated: declared by no platform. Bluetooth audio leaves through a `CAPTURE` port |
| `ARC` | PCM, AC3 (typical capability subset) | Logically an output despite the cable being HDMI input; format negotiation via CEC |
| `EARC` | Full HDMI audio set incl. MAT / TrueHD / Atmos | Higher bandwidth than ARC; uses Audio Return Data Channel on TMDS |
| `COMPOSITE` | PCM only | Bundled with composite video |
| `LINE_OUTPUT` | PCM only | Analogue line-level output, including the headphone jack |
| `CAPTURE` | PCM (`PCM_STEREO`, `PCM_MULTICHANNEL`) | Copy of the mix read with `IAudioOutputPortController.getAudioCapture()`, consumed off the HAL, e.g. by the Bluetooth stack, which owns pairing and A2DP |
| `INTERNAL` | Vendor-specific | Use `portName` for differentiation |

### Property defaults

A read-write port property's default is the value `getProperty()` returns before any client has written it since the HAL service started. Some defaults are fixed for every product; the rest are declared per port in the HFP under `outputPorts[].defaults`.

| `OutputPortProperty` | Default | Where set |
|---|---|---|
| `VOLUME` | Product-specific | HFP `defaults.VOLUME` |
| `MUTE` | `false` | Every product |
| `DELAY_MS` | `0`: no delay added beyond the platform's own latency | Every product |
| `ENABLED` | Product-specific | HFP `defaults.ENABLED` |
| `OUTPUT_FORMAT` | `AUTO` if the port lists it in `supportedOutputFormats`, else the first entry | Every product |
| `DOLBY_MS12_AUDIO_PROFILE` | First entry of `dolbyMs12AudioProfiles` | HFP |
| `VENDOR_EXTENSION` | Vendor-defined | Vendor |

Read-only properties report state and have no default.

### Allowed output combinations

Multiple output ports may be active simultaneously, subject to platform constraints. The HAL declares supported combinations indirectly via the per-port HFP entries; the runtime enforces them by rejecting incompatible `IAudioOutputPortController.setProperty()` calls (controller acquired via `IAudioOutputPort.open()`) — typically returning `false`.

Common constraints across platforms:

* **Only one passthrough source at a time** — a compressed bitstream (AC3, DTS, MAT, etc.) can leave one output port in `OutputFormat.PASSTHROUGH`. A second port simultaneously requesting passthrough on the same source is generally rejected. Other ports must use decoded PCM or transcode.
* **Encoding is per-port** — each port independently chooses its `OUTPUT_FORMAT`. SPDIF can carry `AC3` while HDMI delivers `MAT`.
* **Internal speakers are PCM only** — they receive the decoded mix; passthrough does not apply.
* **ARC / eARC are mutually exclusive** — a port operates as one or the other based on the connected sink's capability negotiation, not both at once.

There is no API to query the full allowed-combination matrix at runtime — applications should attempt the configuration via `IAudioOutputPortController.setProperty()` and react to a `false` return. The HFP declares per-port capabilities; the cross-port matrix is platform-specific implementation detail.

### Hot-plug and hot-unplug

Output ports whose `supportedProperties` (declared in `OutputPortCapabilities`) include `CONNECTION_STATE` expose that property (`UNKNOWN` / `DISCONNECTED` / `CONNECTED` / `PENDING` / `FAULT`). This typically applies to hotplug-capable ports such as HDMI / ARC / EARC, and to `LINE_OUTPUT` where the platform detects a headphone plug. A `CAPTURE` port has no connection of its own: the Bluetooth link behind it is managed outside the HAL. Changes are signalled via `IAudioOutputPortListener.onPropertyChanged(CONNECTION_STATE, newValue)` — clients should check the port's declared supported properties and register the listener rather than poll.

```mermaid
sequenceDiagram
    participant App as Middleware
    participant Port as IAudioOutputPort
    participant Listener as IAudioOutputPortListener
    Note over App,Listener: HDMI port open and active

    App->>Port: registerEventListener(listener)
    Note over Port: User unplugs HDMI cable
    Port-->>Listener: onPropertyChanged(CONNECTION_STATE, DISCONNECTED)
    Note over App: Decide policy:<br/>• re-route to internal speakers?<br/>• pause playback?<br/>• wait for re-plug?

    Note over Port: User re-plugs HDMI cable
    Port-->>Listener: onPropertyChanged(CONNECTION_STATE, PENDING)
    Note over Port: EDID/CEC/HDCP handshake
    Port-->>Listener: onPropertyChanged(CONNECTION_STATE, CONNECTED)
    Port-->>Listener: onPropertyChanged(SUPPORTED_AUDIO_FORMATS, [PCM, AC3, EAC3, MAT])
    Note over App: Capability set may differ<br/>from previous sink
```

**HAL behaviour on disconnect:**

* In-flight audio routed to the disconnected port is silently dropped.
* The port remains **open** from the controller's perspective — the HAL does **not** implicitly close it.
* `setProperty()` calls continue to succeed (state is recorded); they take effect when the port reconnects.
* Routing decisions are middleware policy, not HAL policy. The HAL does not auto-reroute to another port.

**HAL behaviour on reconnect:**

* `CONNECTION_STATE` transitions through `PENDING` (during EDID / CEC / HDCP / pairing handshake) before `CONNECTED`.
* `SUPPORTED_AUDIO_FORMATS` and `DOLBY_ATMOS_SUPPORT` may change on reconnect — the new sink could have a different capability set than the previous one. The HAL fires `onPropertyChanged` for any capability that actually changes.
* The previously configured `OUTPUT_FORMAT` is re-applied. If the new sink does not support it (e.g. previous sink was MAT-capable, new one is not), `OUTPUT_FORMAT` falls back to `AUTO`, as in 0.3.0.0: the HAL fires `onPropertyChanged(OUTPUT_FORMAT, ...)` with the resolved format, and `onActiveOutputFormatChanged()` with the new active format.
* Immersive content given to a port that can no longer carry it is not an error: the HAL emits the channel bed or a downmix and reports `ActiveOutputFormat.immersive = NONE`.

### Active output format

`OUTPUT_FORMAT` is what the client configured (the HAL changes it only in the reconnect fallback to `AUTO` above); `ActiveOutputFormat` is what the port is emitting now. Read it with `IAudioOutputPort.getActiveOutputFormat()`; every change arrives whole in one `IAudioOutputPortListener.onActiveOutputFormatChanged()`, so format, channel layout and Atmos are never seen out of step. It is null while the port emits nothing: the port is disabled, the mixer is not `STARTED`, or `CONNECTION_STATE` is not `CONNECTED` on a port with connection detection (a non-hotplug port that declares `CONNECTION_STATE` and stays `UNKNOWN` is always connected). A `CAPTURE` port reports the PCM format it delivers; a codec applied after capture, such as A2DP's, is not an `OutputFormat`.

| Field | Meaning |
|---|---|
| `format` | `OutputFormat` on the wire; never `AUTO` or `PASSTHROUGH` |
| `isPassthrough` | Source bitstream sent unchanged |
| `sampleRateHz` | Sample rate in Hz |
| `channelMap` | `Channel` positions in frame order; length is the channel count. For a bitstream, the coded bed |
| `immersive` | `ImmersiveFormat`: `NONE`, `DOLBY_ATMOS`, `DTS_X` |

Each port reports independently. One Atmos source can leave three ports at once:

| Port | `format` | `isPassthrough` | `channelMap` | `immersive` |
|---|---|---|---|---|
| EARC to an AVR | `MAT` | false | 7.1 bed | `DOLBY_ATMOS` |
| SPDIF | `AC3` | false | 5.1 | `NONE` |
| SPEAKERS (rendered on the TV) | `PCM_MULTICHANNEL` | false | 3.1.2 | `DOLBY_ATMOS` |

A bitstream format with `DOLBY_ATMOS` means an external decoder renders the objects; a PCM format with `DOLBY_ATMOS` means the HAL rendered them.

`DOLBY_ATMOS_SUPPORT` answers whether Atmos is possible with the device connected now; `OutputPortCapabilities.supportsDolbyAtmos` whether the port can ever carry it; `ActiveOutputFormat.immersive` whether it is being output.

For ports without hot-plug detection (`SPDIF`, `SPEAKERS`, `COMPOSITE`, `CAPTURE`), the HFP typically omits `CONNECTION_STATE` from `supportedProperties` — the port is treated as always connected and no events are fired. If a platform does declare `CONNECTION_STATE` for a non-hotplug port, it stays at `UNKNOWN`.

---

## Modes of Operation

Mixers can operate in secure and non-secure paths. Mixer properties such as `DEBUG_TAP_ENABLED` are written via `IAudioMixerController.setProperty()` (controller acquired via `IAudioMixer.open()`). Output-port properties such as `DOLBY_MS12_AUDIO_PROFILE` are written via `IAudioOutputPortController.setProperty()` (controller acquired via `IAudioOutputPort.open()`). Reads on both go through the read-side handle's `getProperty()`.

---

## Dolby MS12 Runtime Commands

The `IDolbyMs12_2_6_Dap` interface exposes one method per MS12 IDK 2.6 runtime command. It is obtained from `IAudioOutputPortController.getDolbyMs12_2_6_Dap()`, so DAP access is gated by holding the exclusive port controller acquired via `IAudioOutputPort.open()`. Because the interface is acquired from the controller, the ownership boundary applies to all DAP access — reads as well as writes — for the controller's lifetime. No separate DAP-level open()/close() is required.

Non-boolean argument constraints are declared per output port in `audiomixer/current/hfp-audiomixer.yaml` under `outputPorts[].supportedAQProcessors[].setFunctions`.

| Method | Non-boolean constraints |
| ------ | ----------------------- |
| `setBassEnhancer(boost)` | `boost` 0..100 |
| `setVolumeLeveller(mode, level)` | `mode` in {OFF, MANUAL, AUTO}, `level` 0..10 |
| `setSurroundVirtualizer(mode, boost)` | `mode` in {OFF, MANUAL, AUTO}, `boost` 0..96 |
| `setDialogueEnhancer(level)` | `level` 0..12 |
| `setIntelligentEqualizerMode(mode)` | `mode` in {OFF, OPEN, RICH, FOCUSED, BALANCED, WARM, DETAILED} |
| `setGraphicEqualizerMode(mode)` | `mode` in {OFF, OPEN, RICH, FOCUSED} |
| `setDynamicRangeControlMode(mode)` | `mode` in {LINE, RF} |
| `setPostGain(gain)` | `gain` -2080..480 |
| `setDownmixMode(mode)` | `mode` in {LT_RT, LO_RO} |

For these constrained arguments, out-of-range values shall raise `EX_ILLEGAL_ARGUMENT`.

---

## Event Handling

| Event                 | Interface                | Description                                         |
| --------------------- | ------------------------ | --------------------------------------------------- |
| `onInputCodecChanged` | IAudioMixerEventListener | Codec/content type change on an input stream        |
| `onError`             | IAudioMixerEventListener | Platform or HAL runtime error                       |
| `onStateChanged`      | IAudioMixerEventListener | Mixer state transition notification                 |
| `onPropertyChanged`   | IAudioOutputPortListener | Property change on output port (e.g., format, mute) |
| `onDataAvailable`     | IAudioCaptureListener    | Audio capture frame available in shared ring buffer |
| `onStarted`           | IAudioCaptureListener    | Capture stream entered started state                |
| `onStopped`           | IAudioCaptureListener    | Capture stream entered stopped state                |
| `onError`             | IAudioCaptureListener    | Capture error notification                          |

---

## Audio Mixer State Machine / Lifecycle

Mixer sessions follow this typical state progression:

```mermaid
stateDiagram-v2
    [*] --> CLOSED
    CLOSED --> OPENING
    OPENING --> READY
    READY --> STARTING
    STARTING --> STARTED
    STARTED --> FLUSHING : flush()
    STARTED --> STOPPING : stop()
    FLUSHING --> STARTED
    STOPPING --> READY
    READY --> CLOSING
    CLOSING --> CLOSED
```

Methods like `start()`, `stop()`, `flush(reset)`, and `signalEndOfStream()` are valid only in specific states. Calling one out of sequence throws `binder::Status EX_ILLEGAL_STATE`.

---

## Audio Capture Interface Lifecycle

Audio capture on an output port follows a dedicated interface lifecycle:

```mermaid
stateDiagram-v2
  [*] --> CREATED
  CREATED --> SHM_READY : getSharedMemory(out sharedMemorySizeBytes)
  SHM_READY --> STOPPED
  STOPPED --> STARTED : start()
  STARTED --> STOPPED : stop()
  STARTED --> STARTED : onDataAvailable()/releaseData()/onError(error,message)
  STOPPED --> [*] : releaseSharedMemory()
```

Capture data arrives through callbacks that reference shared-memory offsets and lengths, and clients must call `releaseData()` for consumed regions; calling `start()` or `stop()` out of sequence raises illegal-state errors.

---

## Shared-Memory Offset/Length Usage

Use `getSharedMemory(out sharedMemorySizeBytes)` once before `start()` to obtain both the ring-buffer descriptor and the total buffer size.

For each `onDataAvailable(offsetBytes, lengthBytes, metadata)` callback:

1. Validate the region against `sharedMemorySizeBytes`.
    - `offsetBytes` must be in `[0, sharedMemorySizeBytes)`.
    - `lengthBytes` must be `> 0` and `<= sharedMemorySizeBytes`.
2. Determine whether the region is contiguous or wrapped.
    - Contiguous: `offsetBytes + lengthBytes <= sharedMemorySizeBytes`.
    - Wrapped: `offsetBytes + lengthBytes > sharedMemorySizeBytes`.
3. Read data accordingly.
    - Contiguous read uses one segment: `[offsetBytes, offsetBytes + lengthBytes)`.
    - Wrapped read uses two segments:
      - Segment 1: `[offsetBytes, sharedMemorySizeBytes)`
      - Segment 2: `[0, (offsetBytes + lengthBytes) - sharedMemorySizeBytes)`
4. Acknowledge consumption with the exact callback tuple.
    - Call `releaseData(offsetBytes, lengthBytes)` only after consuming the complete region.
    - Do not alter or split the tuple when acknowledging.

Clients should process callbacks in order.

## Platform Capabilities

Declared in the HFP YAML:

* `resources`: Mixer instances, supported source types, and input content types
* `outputPorts`: Output port properties, product-specific property `defaults`, formats, AQ processors, and `supportsAudioCapture`
* `outputPorts[].supportedAQProcessors[].setFunctions`: Non-boolean argument constraints and defaults for `IDolbyMs12_2_6_Dap` methods

---

## End-of-Stream and Error Handling

* `signalEndOfStream()` triggers end-of-stream processing for all inputs.
* `onError()` provides error propagation.
* `flush(reset=true)` resets internal state, `flush(false)` discards buffered data only.
* `signalDiscontinuity()` informs the HAL of PTS jumps or source switches.
