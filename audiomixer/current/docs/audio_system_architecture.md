# Audio System Architecture

!!! info "References"
    |||
    |-|-|
    |**AudioMixer Interface**|[audiomixer/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/develop/audiomixer/current/com/rdk/hal/audiomixer)|
    |**Platform profile**|[hfp-audiomixer.yaml](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/audiomixer/current/hfp-audiomixer.yaml)|
    |**Interface surface**|[AudioMixer HAL](audio_mixer.md)|
    |**Use cases**|[AudioMixer Use Cases](use_cases.md)|

## Summary

The RDK audio path is built from five HAL services. Audio Decoder decodes, Audio Sink paces PCM against an AV Clock, AV Buffer holds the data, and Audio Mixer weights and combines up to N PCM inputs per mixer instance and drives that instance's output ports. Mixer 0 (`MIXER_SYSTEM`) is the system mixer; each further mixer serves a separate output, such as associated audio on headphones.

Middleware owns every policy decision: which resource serves which stream, which source feeds which mixer input, the weight of each input, the format and AQ settings of each port, and what happens when a port disappears. One middleware audio presentation manager makes every mixer connection; players ask it to add or remove their audio. Mixing many PCM streams (application audio, system sounds) into one is done by a middleware PCM pre-mixer before the mixer, so the vendor layer delivers the minimum. The HAL executes the manager's decisions, ramps every gain change, and reports state through listeners.

The mixer exposes no buffers and no timestamps. Data reaches it through a routed source (an Audio Sink, an HDMI or Composite input, or application audio). It leaves through output ports, or through a shared-memory ring buffer for capture. Timing is owned upstream by Audio Sink and AV Clock.

Multi-playback is expressed as per-input routing and mix weights within the system mixer, and further `IAudioMixer` instances for separate outputs, each opened by one client with a fixed secure mode. The HAL defines no priority or pre-emption model, so contention is resolved by the audio presentation manager. Platform differences are declared in `hfp-audiomixer.yaml` and surfaced through `getCapabilities()`, never through divergent APIs.

Interface additions that multi-playback needs are tracked in [#982 Task: audiomixer behaviour and additions for multi-playback](https://github.com/rdkcentral/rdk-halif-aidl/issues/982).

## Context

```mermaid
flowchart LR
    subgraph Sources["Audio sources"]
        ES["Elementary streams<br/>(broadcast, OTT)"]
        PCM["Clear PCM<br/>(apps, TTS, system sounds)"]
        HDMIIN["HDMI input"]
        CVBS["Composite input"]
    end

    subgraph MW["RDK middleware"]
        AM["Audio presentation manager<br/>(owns mixer and port controllers,<br/>makes every mixer connection)"]
        PIPE["Playback pipelines<br/>(own decoder, sink, clock)"]
        PRE["PCM pre-mixer<br/>(many PCM streams into one)"]
        VOICE["Voice / analysis service<br/>(owns capture port)"]
        BTS["Bluetooth stack<br/>(owns pairing and A2DP)"]
    end

    subgraph HAL["HAL services"]
        DEC["Audio Decoder"]
        SINK["Audio Sink"]
        CLK["AV Clock"]
        BUF["AV Buffer"]
        MIX["Audio Mixer"]
    end

    subgraph Out["Physical outputs"]
        TV["HDMI / ARC / eARC sink"]
        AVR["S/PDIF / optical AVR"]
        SPK["Speakers / line out"]
        BT["Bluetooth device"]
    end

    ES --> PIPE
    PCM --> PRE
    PRE --> PIPE
    PIPE -.->|add / remove audio| AM
    PIPE --> DEC
    PIPE --> SINK
    PIPE --> CLK
    PIPE --> BUF
    AM --> MIX
    VOICE --> MIX
    HDMIIN --> MIX
    CVBS --> MIX
    MIX --> TV
    MIX --> AVR
    MIX --> SPK
    MIX -->|CAPTURE port| BTS
    BTS --> BT

    classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#E0E0E0;
    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    class AM,PIPE,PRE,VOICE,BTS blue
    class DEC,SINK,CLK,BUF,MIX wheat
    class TV,AVR,SPK,BT green
```

## Components

```mermaid
flowchart TD
    MGR["IAudioMixerManager<br/>serviceName = audiomixer"]
    MIXER["IAudioMixer<br/>(one per IAudioMixer.Id)"]
    MCTRL["IAudioMixerController<br/>(exclusive, from open)"]
    PORT["IAudioOutputPort<br/>(per mixer, by int id)"]
    PCTRL["IAudioOutputPortController<br/>(exclusive, from open)"]
    DAP["IDolbyMs12_2_6_Dap"]
    CAP["IAudioCapture"]
    MLIS["IAudioMixerEventListener"]
    PLIS["IAudioOutputPortListener"]
    PCLIS["IAudioOutputPortControllerListener"]
    CLIS["IAudioCaptureListener"]

    MGR -->|getAudioMixer| MIXER
    MIXER -->|"open(secure, listener)"| MCTRL
    MIXER -->|getAudioOutputPort| PORT
    PORT -->|"open(listener)"| PCTRL
    PCTRL -->|getDolbyMs12_2_6_Dap| DAP
    PCTRL -->|"getAudioCapture(listener)"| CAP
    MIXER -.->|events| MLIS
    PORT -.->|onPropertyChanged| PLIS
    PCTRL -.->|onStateChanged| PCLIS
    CAP -.->|data and state| CLIS

    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    class MGR,MIXER,MCTRL,PORT,PCTRL,DAP,CAP wheat
    class MLIS,PLIS,PCLIS,CLIS green
```

| Component | Responsibility |
|---|---|
| `IAudioMixerManager` | Lists the mounted mixers (`getAudioMixerIds()`), stable for the life of the process. |
| `IAudioMixer` | Read side of one mixer: capabilities, properties, current routing and codecs, output port enumeration, listener registration. |
| `IAudioMixerController` | Write side of one mixer: atomic routing with a mix weight per input, mixer properties, start/stop/flush/discontinuity/end-of-stream. |
| `IAudioOutputPort` | Read side of one output port: capabilities, state, properties, listener registration. |
| `IAudioOutputPortController` | Write side of one port: port properties, and the only way to reach DAP and capture for that port. |
| `IDolbyMs12_2_6_Dap` | MS12 2.6 DAP runtime commands for the port it was obtained from. |
| `IAudioCapture` | Streams a copy of the port's output through a shared-memory ring buffer. |

The interface-by-interface surface, the mixer state machine and the capture lifecycle are in [AudioMixer HAL](audio_mixer.md).

## Assumptions and Constraints

- **One writer per mixer.** `IAudioMixer.open()` throws `EX_ILLEGAL_STATE` unless the mixer is `CLOSED`, so a single client (the audio presentation manager) holds each `IAudioMixerController`. Any number of observers may attach with `registerEventListener()`.
- **One writer per port.** `IAudioOutputPort.open()` throws `EX_ILLEGAL_STATE` while another client holds the controller. DAP and capture are reachable only through that controller, so the port owner also owns that port's AQ settings and capture.
- **Secure mode is fixed per session.** It is chosen in `IAudioMixer.open(secure, …)`. Changing it means `stop()`, `close()` and `open()` again. The AIDL does not say whether a mixer opened with `secure = true` accepts non-secure sources.
- **Mixer-to-port topology is fixed.** Each mixer reports its own ports through `getAudioOutputPortIds()`, and no call connects a mixer to a different port. "Rerouting" an output means changing port properties (`ENABLED`, `MUTE`, `VOLUME`) on ports that the mixer already drives.
- **Mixer inputs take PCM only.** Decoding happens in the Audio Decoder, and many PCM streams are combined by the middleware PCM pre-mixer before they reach a mixer input.
- **Priority between inputs is a mix weight.** The audio presentation manager expresses it with `InputRouting.weight`; the HAL ramps each change within `IAudioMixerController.RAMP_TIME_MS`.
- **Crash cleanup is implicit.** If a controller's client dies, the HAL performs `stop()` and `close()` on a mixer, and `close()` on a port.

## End-to-End Data Flow

```mermaid
flowchart LR
    subgraph SRC["Source"]
        DECT["Audio Decoder<br/>(tunnelled)"]
        DECN["Audio Decoder<br/>(non-tunnelled)"]
        CLEAR["Clear PCM<br/>(PCM pre-mixer output)"]
        HIN["HDMI input"]
        CIN["Composite input"]
        APP["Application audio"]
    end

    subgraph SNK["Audio Sink"]
        S0["IAudioSinkController<br/>queue, pace, sink volume"]
    end

    subgraph MIXI["Mixer instance"]
        IN["Mixer input i (PCM)<br/>InputRouting{sourceType, sourceIndex, weight}"]
        VOL["Mix weight<br/>(ramped by the HAL)"]
        SUM["Mix bus + headroom limiter"]
    end

    subgraph PORTS["Output port p"]
        AQ["AQ: DOLBY_MS12_AUDIO_PROFILE<br/>IDolbyMs12_2_6_Dap"]
        FMT["OUTPUT_FORMAT"]
        PV["VOLUME / MUTE / DELAY_MS / ENABLED"]
        CAPT["Capture tap<br/>IAudioCapture"]
    end

    PHY["Physical output"]

    DECT -->|"vendor-internal<br/>(setAudioDecoder)"| S0
    DECN -->|"onFrameOutput → queueAudioFrame"| S0
    CLEAR -->|"queueAudioFrame<br/>(Id.EXTERNAL)"| S0
    S0 -->|AUDIO_SINK| IN
    HIN -->|HDMI_INPUT| IN
    CIN -->|COMPOSITE_INPUT| IN
    APP -->|APPLICATION_AUDIO| IN
    IN --> VOL --> SUM
    SUM --> AQ --> FMT --> PV --> PHY
    PV -.-> CAPT

    classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#E0E0E0;
    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    class DECT,DECN,CLEAR,HIN,CIN,APP blue
    class S0,IN,VOL,SUM wheat
    class AQ,FMT,PV,CAPT,PHY green
```

### Source to mixer input

A mixer input is selected by array position in `IAudioMixerController.setInputRouting(InputRouting[])`: `routing[i]` configures input `i`, and input `i` is described by `Capabilities.inputs[i]` (`supportedContentTypes`, `name`). Every input takes PCM. Each entry carries the input's mix weight. `AudioSourceType.NONE` disconnects an input. The call is atomic, and an entry replaces the input's previous source, so a switch between sources is one call. The drain rule is in [AudioMixer HAL — Routing changes](audio_mixer.md#routing-changes).

| Path | Source side | Mixer routing |
|---|---|---|
| Tunnelled decode | `IAudioDecoder.open(codec, secure, …)` with `getCurrentOperationalMode() == TUNNELLED`; the sink is bound with `IAudioSinkController.setAudioDecoder(decoderId)` and decoded audio moves decoder → sink inside the vendor layer. | `{AUDIO_SINK, sinkIndex}` |
| Non-tunnelled decode | Decoder returns PCM handles in `onFrameOutput()`; middleware queues them with `IAudioSinkController.queueAudioFrame()`. | `{AUDIO_SINK, sinkIndex}` |
| Clear PCM | Middleware fills an AV Buffer and queues it on a sink bound to `IAudioDecoder.Id.EXTERNAL`. | `{AUDIO_SINK, sinkIndex}` |
| HDMI input | No decoder or sink. | `{HDMI_INPUT, hdmiPort}` |
| Composite input | No decoder or sink. | `{COMPOSITE_INPUT, port}` |
| Application audio | No decoder or sink; the PCM pre-mixer's output. | `{APPLICATION_AUDIO, index}` |

The AIDL does not define what produces `APPLICATION_AUDIO` or how its `sourceIndex` is allocated. The sink side of each path is specified in [Audio Sink](../audiosink/audio_sink.md) and [Audio Decoder](../audiodecoder/audio_decoder.md).

### Mixing

Mix weights, ramping, the headroom guarantee and mute are specified in [AudioMixer HAL — Mixing, Volume, and Ducking](audio_mixer.md#mixing-volume-and-ducking). The mix weight works on every source type, including HDMI and Composite inputs that bypass the Audio Sink. Mute and master volume are output port properties.

### Output port to physical output

Every port of a mixer receives that mixer's mix. Per port, middleware sets `OUTPUT_FORMAT` (`PCM_STEREO`, `PCM_MULTICHANNEL`, `AC3`, `EAC3`, `MAT`, `TRUEHD`, `DTS`, `DTS_HD`, `PASSTHROUGH` or `AUTO`), AQ processing, `VOLUME`, `MUTE`, `DELAY_MS` and `ENABLED`, each only if listed in `OutputPortCapabilities.supportedProperties` and `supportedOutputFormats`. Encoding to AC3 or EAC3 is selected through `OUTPUT_FORMAT`; there is no separate transcode property. The AIDL does not define the order in which a port applies AQ, encoding, volume and delay.

`OutputFormat.PASSTHROUGH` carries a compressed bitstream to the port unchanged. Mixer inputs carry PCM, so the bitstream does not pass through a mixer input; the AIDL does not say which source supplies it, nor how the mix is treated on that port.

## Timing and Buffer Ownership

```mermaid
sequenceDiagram
    participant MW as Playback pipeline
    participant BUF as IAVBuffer
    participant DEC as IAudioDecoderController
    participant SNK as IAudioSinkController
    participant MIX as Mixer input (vendor)
    participant CAP as IAudioCapture
    participant VS as Capture client

    MW->>BUF: alloc(pool, size)
    BUF-->>MW: bufferHandle
    MW->>DEC: decodeBufferWithMetadata(bufferHandle, metadata)
    Note right of DEC: true → decoder owns and frees the input
    DEC-->>MW: onFrameOutput(nsPresentationTime, frameAVBufferHandle, metadata)
    Note right of MW: non-tunnelled only, middleware owns frame
    MW->>SNK: queueAudioFrame(nsPresentationTime, frameAVBufferHandle, metadata)
    Note right of SNK: true → sink owns the frame
    SNK->>MIX: samples at presentation time (AV Clock paced)
    SNK->>BUF: free(frameAVBufferHandle) once consumed
    Note over MIX: Mixer holds no handles and no PTS
    MIX-->>CAP: copy of port output into ring buffer
    CAP-->>VS: onDataAvailable(offsetBytes, lengthBytes, metadata)
    VS->>CAP: releaseData(offsetBytes, lengthBytes)
    Note right of VS: region returns to the HAL
```

| Stage | Owner | Rule |
|---|---|---|
| Compressed input buffer | Middleware until `decodeBufferWithMetadata()` returns `true`, then the decoder | [Audio Decoder](../audiodecoder/audio_decoder.md) |
| Decoded frame (non-tunnelled) | Middleware from `onFrameOutput()` until `queueAudioFrame()` returns `true`, then the sink | [Audio Sink — Audio Buffers](../audiosink/audio_sink.md#audio-buffers) |
| Decoded audio (tunnelled) | Vendor layer throughout; `frameAVBufferHandle` is `-1` | [Audio Decoder](../audiodecoder/audio_decoder.md) |
| Mixer inputs, mix bus, port output | Vendor layer; no handle crosses the AIDL | — |
| Capture ring buffer | HAL owns the ring from `getSharedMemory()` to `releaseSharedMemory()`; each region signalled by `onDataAvailable()` is lent to the client until `releaseData()` with the same tuple | [AudioMixer HAL — Shared-Memory Offset/Length Usage](audio_mixer.md#shared-memoryoffsetlength-usage) |

`queueAudioFrame()` needs metadata on every call. When `onFrameOutput()` carries null, its stream metadata is unchanged: the client passes the last non-null `FrameMetadata` with the per-frame fields cleared (`trimStartNs` and `trimEndNs` 0, `discontinuity` and `bitstreamEOS` false).

Presentation timing exists only upstream of the mixer. Audio Sink consumes frames at `nsPresentationTime` against the AV Clock bound with `attachClock()`, and the clock's `ClockMode` (`AUTO`, `PCR`, `AUDIO_MASTER`, `VIDEO_MASTER`) selects the timebase; see [AV Clock](../avclock/av_clock.md). Downstream of the sink the AIDL exposes these timing values:

| Value | Where | Meaning |
|---|---|---|
| `Property.LATENCY_MS` | `IAudioMixer.getProperty()` | Current mixer latency, ms, read-only. |
| `OutputPortProperty.DELAY_MS` | port | Added output delay, ms, range implementation-defined. |
| `OutputPortProperty.METRIC_UNDERFLOWS` / `METRIC_OVERFLOWS` | port | Starvation and overrun counts since the port was enabled. |
| `AudioCaptureData.timestampUs` | capture | Monotonic system clock, µs, per captured frame. |

The AIDL does not say whether AV Clock compensates for `LATENCY_MS` or `DELAY_MS` when aligning audio with video. `IAudioMixerController.signalDiscontinuity()` tells the mixer that input PTS or format has broken (source switch, seek); `flush(reset)` discards buffered mixer data; `signalEndOfStream()` drains all inputs and returns the mixer to `READY`.

## Middleware / HAL Responsibility Split

```mermaid
flowchart TD
    subgraph MW["Middleware (policy)"]
        DISC["Discovery and allocation"]
        ROUTE["Audio presentation manager:<br/>routing, weights, priority"]
        PRE2["PCM pre-mixer"]
        PORTPOL["Port policy (format, AQ, volume, failover)"]
    end
    subgraph AIDL["AIDL boundary"]
        CTRL["Controllers (writes)"]
        LIS["Listeners (notifications)"]
    end
    subgraph VEN["Vendor HAL (execution)"]
        EXEC["Injection, mixing, ramping, headroom,<br/>AQ, encoding, port I/O, capture"]
    end
    DISC --> CTRL
    ROUTE --> CTRL
    PORTPOL --> CTRL
    CTRL --> EXEC
    EXEC --> LIS
    LIS --> ROUTE
    LIS --> PORTPOL

    classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#E0E0E0;
    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    PRE2 --> ROUTE
    class DISC,ROUTE,PRE2,PORTPOL blue
    class CTRL,LIS wheat
    class EXEC green
```

| Responsibility | Owner | Mechanism |
|---|---|---|
| Resource discovery | Middleware | `IAudioMixerManager.getAudioMixerIds()`, `IAudioMixer.getAudioOutputPortIds()`, `getCapabilities()` on mixer and port |
| Mixer selection and secure mode | Middleware | `IAudioMixer.open(secure, listener)` |
| Source → mixer input | Audio presentation manager | `IAudioMixerController.setInputRouting()` |
| Source priority, ducking, main / associated balance | Audio presentation manager | `InputRouting.weight` in `setInputRouting()` |
| Mixing many PCM streams into one | Middleware PCM pre-mixer | Feeds one sink or `APPLICATION_AUDIO` input |
| Per-stream volume (sink-fed sources) | Middleware | `IAudioSinkController.setVolume()`, `setVolumeRamp()` |
| Output format per port | Middleware | `IAudioOutputPortController.setProperty(OUTPUT_FORMAT, …)` |
| AQ profile and DAP settings per port | Middleware | `setProperty(DOLBY_MS12_AUDIO_PROFILE, …)`, `IDolbyMs12_2_6_Dap` |
| Master volume, mute, delay, enable per port | Middleware | `setProperty(VOLUME / MUTE / DELAY_MS / ENABLED, …)` |
| Failover when a port disconnects | Middleware | Reacts to `onPropertyChanged(CONNECTION_STATE, …)` |
| Stream injection and pacing | HAL | Audio Sink and AV Clock |
| Mixing, gain ramps and clipping prevention | HAL | Vendor implementation; ramps complete within `RAMP_TIME_MS` |
| AQ processing, encoding, port output | HAL | Vendor implementation |
| Capture | HAL produces, client consumes | `IAudioCapture`, `IAudioCaptureListener` |
| Client-crash cleanup | HAL | Implicit `stop()` / `close()` on binder death |

Players never call the mixer. Each asks the audio presentation manager to add or remove its audio, and the manager turns every request into one atomic `setInputRouting()` call that states the source and weight of every input:

```mermaid
sequenceDiagram
    participant PA as Player A (sink 0)
    participant PB as Player B (sink 1)
    participant PM as Audio presentation manager
    participant MC as IAudioMixerController (MIXER_SYSTEM)

    PA->>PM: add audio (sink 0)
    PM->>MC: setInputRouting([{AUDIO_SINK,0,1.0}, {NONE,0,0.0}, ...])
    MC-->>PM: true
    PB->>PM: add audio (sink 1), in front
    PM->>MC: setInputRouting([{AUDIO_SINK,0,0.3}, {NONE,0,0.0}, {AUDIO_SINK,1,1.0}, ...])
    MC-->>PM: true
    Note over MC: Input 0 ramps to 0.3 and input 2 starts at 1.0,<br/>both in one call
    PA->>PM: remove audio (sink 0)
    PM->>MC: setInputRouting([{NONE,0,0.0}, {NONE,0,0.0}, {AUDIO_SINK,1,1.0}, ...])
    Note over MC: Sink 0 delivers no more data.<br/>Its audio already in the mixer plays out
```

Notifications from HAL to middleware:

| Event | Listener | Fires when |
|---|---|---|
| `onStateChanged(oldState, newState)` | `IAudioMixerEventListener` | Mixer lifecycle transition |
| `onInputCodecChanged(inputIndex, codec, contentType)` | `IAudioMixerEventListener` | Codec or content type on an input changes |
| `onError(errorCode, message)` | `IAudioMixerEventListener` | Mixer runtime error |
| `onPropertyChanged(property, newValue)` | `IAudioOutputPortListener` | Any port property changes, including `CONNECTION_STATE`, `OUTPUT_FORMAT`, `SUPPORTED_AUDIO_FORMATS`, `DOLBY_ATMOS_SUPPORT` |
| `onStateChanged(oldState, newState)` | `IAudioOutputPortControllerListener` | Port open / close transition |
| `onStarted()`, `onStopped()`, `onDataAvailable()`, `onError(AudioCaptureError, message)` | `IAudioCaptureListener` | Capture session events |

No event reports a routing change, a resource becoming free, or the end of a mixer drain other than the `READY` state transition. `errorCode` in `IAudioMixerEventListener.onError()` has no defined enumeration.

## Multi-Playback and Multi-View

### Reference topology

The reference profile in `hfp-audiomixer.yaml` declares two mixers and three ports:

```mermaid
flowchart LR
    subgraph M0["MIXER_SYSTEM (id 0), supportsSecure = true"]
        I00["0 main<br/>STREAM"]
        I01["1 assoc<br/>STREAM"]
        I02["2 pcm1<br/>STREAM, CLIP, TTS"]
        I03["3 pcm2<br/>STREAM, CLIP, TTS"]
    end
    subgraph M1["MIX1 (id 1), supportsSecure = false"]
        I10["0 main<br/>STREAM"]
        I11["1 aux<br/>CLIP, TTS"]
    end
    subgraph P["Output ports"]
        P0["0 HDMI (HDMI)<br/>AUTO, PCM_STEREO, AC3, EAC3<br/>DOLBY_MS12_2_6"]
        P1["1 SPDIF (SPDIF)<br/>PCM_STEREO, AC3"]
        P2["2 PCM_CAPTURE (CAPTURE)<br/>PCM_STEREO, PCM_MULTICHANNEL<br/>supportsAudioCapture"]
    end
    M0 --> P0
    M0 --> P1
    M0 --> P2
    M1 -.-> P0
    M1 -.-> P1

    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    class I00,I01,I02,I03,I10,I11 wheat
    class P0,P1,P2 green
```

The profile declares `outputPorts` once, not per mixer. The AIDL does not say whether two mixers that report the same port id share one `IAudioOutputPort` (and so one controller), nor how two mixers' outputs combine on one physical port; the dashed links show that assumption is unresolved.

### Scenarios

| Scenario | Mixers | Inputs used | Use case |
|---|---|---|---|
| Single OTT stream | `MIXER_SYSTEM`, non-secure | main | [UC-AM-01 Stream playback](use_cases.md#uc-am-01-stream-playback) |
| Broadcast with audio description | `MIXER_SYSTEM`, secure | main + assoc, balanced by weight | [UC-AM-02 Broadcast routing with audio description](use_cases.md#uc-am-02-broadcast-routing-with-audio-description) |
| Stream plus system tone or TTS | `MIXER_SYSTEM` | main + pcm1, ducking | [UC-AM-05 Multi-source mix](use_cases.md#uc-am-05-multi-source-mix) |
| HDMI input to outputs | `MIXER_SYSTEM` | main from `HDMI_INPUT` | [UC-AM-07 HDMI input routing](use_cases.md#uc-am-07-hdmi-input-routing) |
| Multi-view audio follow | `MIXER_SYSTEM` | main swapped between two sinks, or main + pcm1 | [UC-AM-08 Multi-view audio switch](use_cases.md#uc-am-08-multi-view-audio-switch) |
| Secure broadcast plus a separate output | `MIXER_SYSTEM` secure and `MIX1` non-secure | one per mixer | [UC-AM-09 Concurrent mixers and contention](use_cases.md#uc-am-09-concurrent-mixers-and-contention) |
| Capture during playback | `MIXER_SYSTEM` | port 2 capture | [UC-AM-03 Capture of the output mix](use_cases.md#uc-am-03-capture-of-the-output-mix) |

### Coordinating mixer instances

Each mixer is an independent session with its own controller, secure mode, routing, properties and ports. `MIXER_SYSTEM` mixes what the device presents on its main outputs; a further mixer serves a separate output, such as associated audio on headphones (`MIX1` with `secure = false` in the reference profile). A platform without the processing for a second pipeline declares only `MIXER_SYSTEM`. The AIDL does not say whether one source (for example sink 0) may be routed to inputs on two mixers at once.

### Multi-view

Multi-view runs one decoder → sink chain per view against a shared AV Clock and routes the chain whose audio is wanted. Because an unrouted sink keeps consuming at clock rate ([Audio Sink — Audio Mixer Input Routing](../audiosink/audio_sink.md#audio-mixer-input-routing)), switching the audible view is one atomic routing change that replaces the old sink with the new one on the same input. Hearing two views at once uses two inputs of one mixer, balanced with their weights.

### Contention, priority and pre-emption

| Request | HAL response |
|---|---|
| Second `IAudioMixer.open()` on a mixer already open | `EX_ILLEGAL_STATE` |
| `open(secure = true)` on a mixer with `supportsSecure = false` | `null` |
| Second `IAudioOutputPort.open()` on a held port | `EX_ILLEGAL_STATE` |
| `setInputRouting()` naming the same source twice | `false`; nothing applied |
| `setInputRouting()` with a weight outside [0.0, 1.0] | `EX_ILLEGAL_ARGUMENT`; nothing applied |
| `getAudioMixer()` on a defined `IAudioMixer.Id` that is not mounted | `null` |

The HAL arbitrates nothing beyond these rejections. Which stream wins, when a stream is pre-empted, and how much a background input is attenuated are decisions of the audio presentation manager, carried out with routing and mix weights.

## Platform Consistency

`hfp-audiomixer.yaml` declares each platform's mixers and ports. Runtime queries must return what the profile declares:

| HFP key | Runtime query |
|---|---|
| `resources[].id` | `IAudioMixerManager.getAudioMixerIds()` |
| `resources[].supportsSecure` | `Capabilities.supportsSecure` |
| `resources[].supportedProperties` | `Capabilities.supportedProperties` |
| `resources[].inputs[]` (order, `name`, content types) | `Capabilities.inputs[]` |
| `outputPorts[].id` | `IAudioMixer.getAudioOutputPortIds()` |
| `outputPorts[].portName`, `portType` | `OutputPortCapabilities.portName`, `portType` |
| `outputPorts[].supportedProperties`, `supportedOutputFormats` | `OutputPortCapabilities.supportedProperties`, `supportedOutputFormats` |
| `outputPorts[].supportedAQProcessors[].id` | `OutputPortCapabilities.supportedAQProcessors` |
| `outputPorts[].supportedAQProcessors[].setFunctions.*.supports*` | `IDolbyMs12_2_6_Dap.getCapabilities()` |
| `outputPorts[].dolbyMs12AudioProfiles` | `OutputPortCapabilities.dolbyMs12AudioProfiles` |
| `outputPorts[].supportsAudioCapture` | `OutputPortCapabilities.supportsAudioCapture` |
| `outputPorts[].defaults` | `IAudioOutputPort.getProperty()` before any write since the HAL service started |

Three profile keys have no runtime query: `resources[].supportedSourceTypes`, `outputPorts[].supportedChannelLayouts` and the `range` / `default` values under `setFunctions`. Conformance tests read these from the profile.

Rules that hold on every SoC:

- Middleware branches on `OutputPortType`, never on `portName`.
- An operation on a property, format, AQ processor or DAP function the profile does not declare fails the way the AIDL specifies (`false`, `EX_ILLEGAL_ARGUMENT` or `EX_UNSUPPORTED_OPERATION`); it is never silently ignored.
- Vendor differences are expressed in the profile, or in `OutputPortProperty.VENDOR_EXTENSION`, never in a different call sequence.
- Each scenario in [AudioMixer Use Cases](use_cases.md) is a conformance scenario, run against the platform's own profile.
