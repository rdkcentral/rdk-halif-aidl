# AudioMixer Use Cases

Each use case is a conformance scenario. Test plans refer to it by its `UC-AM-nn` heading. The architecture behind them is in [Audio System Architecture](audio_system_architecture.md), and the interface surface is in [AudioMixer HAL](audio_mixer.md).

## Conventions

- **Platform.** Values come from the reference `hfp-audiomixer.yaml`: `MIXER_SYSTEM` (secure-capable, inputs `0 main`, `1 assoc`, `2 pcm1`, `3 pcm2`), `MIX1` (non-secure, inputs `0 main`, `1 aux`), ports `0 HDMI`, `1 SPDIF`, `2 PCM_CAPTURE`. A use case that needs other ports states its profile fragment.
- **Routing.** `{AUDIO_SINK, 0, 1.0}` is `InputRouting{sourceType = AUDIO_SINK, sourceIndex = 0, weight = 1.0}`. The examples pass one entry per mixer input; each call is atomic. Every mixer input takes PCM. Repeated `{NONE, 0, 0.0}` entries never conflict, so one call can disconnect several inputs. The AIDL does not say what a shorter array does to the inputs it omits.
- **Property values.** `{intValue = 80}` is a `PropertyValue` whose `value` union holds `intValue = 80`; likewise `booleanValue`, `stringValue`, `intArrayValue`.
- **Resource ids.** `{value = 0}` is a resource id parcelable with `value = 0`. Each call takes its own id type: routing and `IAudioSinkManager` use `IAudioSink.Id`; `IAudioSinkController.setAudioDecoder()` takes `com.rdk.hal.audiosink.AudioDecoderId`; `IAudioSinkController.attachClock()` takes `com.rdk.hal.audiosink.AVClockId`. These are separate parcelables from `IAudioDecoder.Id` and `IAVClock.Id`, and the client copies the value across.
- **Actors.** The *audio presentation manager* is the middleware component that holds the mixer and port controllers and makes every mixer connection; players ask it to add or remove their audio. A *playback pipeline* holds the Audio Decoder, Audio Sink and AV Clock controllers for one stream.
- **State events.** "open events" means `onStateChanged(CLOSED, OPENING)` then `onStateChanged(OPENING, READY)`; "start events" `(READY, STARTING)` then `(STARTING, STARTED)`; "stop events" `(STARTED, STOPPING)` then `(STOPPING, READY)`; "close events" `(READY, CLOSING)` then `(CLOSING, CLOSED)`.

## UC-AM-01 Stream playback

**Scenario.** One non-secure OTT stream (AAC-LC) decoded by a HAL Audio Decoder in non-tunnelled mode, mixed on `MIXER_SYSTEM` input 0 and played on HDMI.

**Actors.**

1. Audio presentation manager: `IAudioMixerManager` → `IAudioMixer(MIXER_SYSTEM)` → `open()`; `IAudioOutputPort(0)` → `open()`.
2. Playback pipeline: `IAudioDecoder` 0, `IAudioSink` 0, `IAVClock` 0.
3. Audio presentation manager routes sink 0 and starts the mixer before the pipeline starts.

```mermaid
sequenceDiagram
    participant AM as Audio presentation manager
    participant MGR as IAudioMixerManager
    participant MIX as IAudioMixer
    participant MC as IAudioMixerController
    participant PORT as IAudioOutputPort 0
    participant PC as IAudioOutputPortController
    participant PP as Playback pipeline
    participant SNK as IAudioSinkController 0
    participant CLK as IAVClockController 0

    AM->>MGR: getAudioMixerIds()
    MGR-->>AM: [MIXER_SYSTEM, MIX1]
    AM->>MGR: getAudioMixer(MIXER_SYSTEM)
    AM->>MIX: getCapabilities()
    MIX-->>AM: Capabilities{supportsSecure=true, inputs[0].name="main"}
    AM->>MIX: open(false, mixerListener)
    MIX-->>AM: IAudioMixerController
    MIX-->>AM: onStateChanged(CLOSED, OPENING), (OPENING, READY)
    AM->>MIX: getAudioOutputPort(0)
    AM->>PORT: registerEventListener(portListener)
    AM->>PORT: open(portControllerListener)
    PORT-->>AM: IAudioOutputPortController
    AM->>PC: setProperty(OUTPUT_FORMAT, {intValue = AUTO})
    AM->>PC: setProperty(VOLUME, {intValue = 80})
    PP->>SNK: setAudioDecoder({value = 0}), attachClock({value = 0})
    AM->>MC: setInputRouting([{AUDIO_SINK,0,1.0}, {NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}])
    MC-->>AM: true
    AM->>MC: start()
    MIX-->>AM: onStateChanged(READY, STARTING), (STARTING, STARTED)
    PP->>SNK: start()
    PP->>CLK: start()
    loop each decoded frame
        Note right of PP: onFrameOutput() returns frameAVBufferHandle
        PP->>SNK: queueAudioFrame(nsPresentationTime, frameAVBufferHandle, metadata)
    end
    MIX-->>AM: onInputCodecChanged(0, codec, STREAM)
    PP->>PP: decoder signalEndOfStream()
    Note over PP: decoder drains: the last onFrameOutput() frames are queued,<br/>then decoder onEndOfStream()
    PP->>SNK: signalEndOfStream()
    SNK-->>PP: onEndOfStream(nsPresentationTime)
    AM->>MC: setInputRouting([{NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}])
    AM->>MC: signalEndOfStream()
    MIX-->>AM: onStateChanged(STARTED, STOPPING), (STOPPING, READY)
    AM->>MIX: close(controller)
    MIX-->>AM: onStateChanged(READY, CLOSING), (CLOSING, CLOSED)
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| `IAudioMixer.open()` | `IAudioMixerEventListener` | open events |
| `IAudioOutputPort.open()` | `IAudioOutputPortControllerListener` | open events |
| `setProperty(OUTPUT_FORMAT, …)` changes the value | `IAudioOutputPortListener` | `onPropertyChanged(OUTPUT_FORMAT, …)` |
| `start()` | `IAudioMixerEventListener` | start events |
| First audio on input 0 | `IAudioMixerEventListener` | `onInputCodecChanged(0, codec, STREAM)` |
| `signalEndOfStream()`, then `close()` once `READY` | `IAudioMixerEventListener` | stop events (the drain ends in `READY`), close events |

`queueAudioFrame()` needs metadata on every call. When `onFrameOutput()` carries null, its stream metadata is unchanged: the client passes the last non-null `FrameMetadata` with the per-frame fields cleared (`trimStartNs` and `trimEndNs` 0, `discontinuity` and `bitstreamEOS` false).

The pipeline drains the decoder before it signals the sink, because the sink rejects any frame queued after its own `signalEndOfStream()`.

The AIDL does not say whether `onInputCodecChanged()` reports `PCM` or the stream's source codec for a sink-fed input. `getProperty(OUTPUT_FORMAT)` returns the configured value (`AUTO` here); `IAudioOutputPort.getActiveOutputFormat()` returns the format it resolved to.

**Failure modes.**

| Trigger | Expected |
|---|---|
| `open()` on a mixer that another client holds | `EX_ILLEGAL_STATE` |
| `open(…, null)` | `EX_NULL_POINTER` |
| `start()` while `STARTED` | `EX_ILLEGAL_STATE` |
| `close()` while `STARTED` | `EX_ILLEGAL_STATE` |
| `setInputRouting()` with five entries on a 4-input mixer, or a weight of `1.5` | `EX_ILLEGAL_ARGUMENT`; routing unchanged |
| `setInputRouting()` while `READY` or `STARTED` | Applied; no state check |
| `getAudioMixer()` with an integer outside `IAudioMixer.Id` | `EX_ILLEGAL_ARGUMENT` |
| Audio presentation manager process dies while `STARTED` | HAL calls `stop()` and `close()`; an observer registered with `registerEventListener()` sees stop and close events; a new `open()` succeeds |

## UC-AM-02 Broadcast routing with audio description

**Scenario.** A secure broadcast service with main audio and an audio-description (AD) track, both Dolby AC-3, decoded in tunnelled mode, decoded to PCM and mixed on `MIXER_SYSTEM` inputs `main` and `assoc`, balanced by their weights. HDMI carries E-AC-3 and S/PDIF carries AC-3. The user then changes channel.

**Actors.**

1. Audio presentation manager: opens `MIXER_SYSTEM` with `secure = true`; opens ports 0 and 1.
2. Broadcast pipeline: Audio Decoders 0 (main) and 1 (AD), Audio Sinks 0 and 1, AV Clock 0 in `PCR` mode shared by both sinks.
3. Routing is set before `start()`; the pipeline starts after the mixer.

```mermaid
sequenceDiagram
    participant AM as Audio presentation manager
    participant MIX as IAudioMixer
    participant MC as IAudioMixerController
    participant PC0 as Port 0 controller (HDMI)
    participant PC1 as Port 1 controller (SPDIF)
    participant BP as Broadcast pipeline
    participant CLK as IAVClockController 0

    AM->>MIX: open(true, mixerListener)
    MIX-->>AM: IAudioMixerController
    AM->>PC0: setProperty(OUTPUT_FORMAT, {intValue = EAC3})
    AM->>PC1: setProperty(OUTPUT_FORMAT, {intValue = AC3})
    BP->>BP: IAudioDecoder 0 and 1 open(DOLBY_AC3, true, listener)
    BP->>BP: sink 0 setAudioDecoder({value = 0}), sink 1 setAudioDecoder({value = 1})
    BP->>BP: sinks 0 and 1 attachClock({value = 0})
    BP->>CLK: setClockMode(PCR)
    AM->>MC: setInputRouting([{AUDIO_SINK,0,1.0}, {AUDIO_SINK,1,0.5}, {NONE,0,0.0}, {NONE,0,0.0}])
    MC-->>AM: true
    AM->>MC: start()
    BP->>CLK: start()
    BP->>BP: decoders and sinks start()
    BP->>BP: decoders getCurrentOperationalMode() == TUNNELLED
    BP->>BP: assemble complete encoded frames from PES payloads
    BP->>BP: decodeBufferWithMetadata() per frame
    loop PCR arrivals
        BP->>CLK: notifyPCRSample(pcrTimeNs, sampleTimestampNs)
    end
    MIX-->>AM: onInputCodecChanged(0, DOLBY_AC3, STREAM)
    MIX-->>AM: onInputCodecChanged(1, DOLBY_AC3, STREAM)
    Note over AM: User raises AD level
    AM->>MC: setInputRouting([{AUDIO_SINK,0,1.0}, {AUDIO_SINK,1,0.7}, {NONE,0,0.0}, {NONE,0,0.0}])
    Note over AM,BP: Channel change to an E-AC-3 service with no AD
    BP->>BP: decoders flush(true), sinks flush()
    AM->>MC: setInputRouting([{AUDIO_SINK,0,1.0}, {NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}])
    AM->>MC: signalDiscontinuity()
    Note over BP: flush(true) leaves both decoders READY
    BP->>BP: decoder 0 close(), open(DOLBY_AC3_PLUS, true, listener)
    BP->>BP: decoder 0 start(), decodeBufferWithMetadata() per frame
    MIX-->>AM: onInputCodecChanged(0, DOLBY_AC3_PLUS, STREAM)
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| `open(true, …)` | `IAudioMixerEventListener` | open events |
| `start()` | `IAudioMixerEventListener` | start events |
| Main and AD audio arrive | `IAudioMixerEventListener` | `onInputCodecChanged(0, DOLBY_AC3, STREAM)`, `onInputCodecChanged(1, DOLBY_AC3, STREAM)` |
| New service decodes | `IAudioMixerEventListener` | `onInputCodecChanged(0, DOLBY_AC3_PLUS, STREAM)` |
| `signalDiscontinuity()` | — | No state change; the mixer stays `STARTED` |

**Failure modes.**

| Trigger | Expected |
|---|---|
| `MIX1.open(true, …)` (`supportsSecure = false`) | `null` |
| `setInputRouting()` with the AD weight at `-0.1` | `EX_ILLEGAL_ARGUMENT`; routing and weights unchanged |
| AD weight raised from `0.5` to `0.7` | AD level reaches the new gain within `RAMP_TIME_MS`, without clicks |
| `setInputRouting([{AUDIO_SINK,0,1.0}, {AUDIO_SINK,0,1.0}, …])` | `false`; nothing applied |
| `signalDiscontinuity()` while `READY` | `EX_ILLEGAL_STATE` |
| `setProperty(OUTPUT_FORMAT, {intValue = MAT})` on SPDIF (not in `supportedOutputFormats`) | `false` |
| AD stream removed mid-programme; input 1 set to `NONE` | Main continues uninterrupted on input 0; AD audio already in the mixer plays out |

## UC-AM-03 Capture of the output mix

**Scenario.** A voice service captures the stereo mix from the dedicated capture port while UC-AM-01 is playing, as the echo-cancellation reference for hot-word detection. The microphone path is outside the Audio Mixer HAL.

**Actors.**

1. Audio presentation manager: holds `MIXER_SYSTEM` in `STARTED` (UC-AM-01).
2. Voice service: `IAudioMixer(MIXER_SYSTEM)` (read side, observer) → `IAudioOutputPort(2)` → `open()` → `getAudioCapture()`.

```mermaid
sequenceDiagram
    participant VS as Voice service
    participant MIX as IAudioMixer
    participant PORT as IAudioOutputPort 2
    participant PC as IAudioOutputPortController
    participant CAP as IAudioCapture

    VS->>MIX: registerEventListener(observer)
    VS->>MIX: getAudioOutputPortIds()
    MIX-->>VS: [0, 1, 2]
    VS->>MIX: getAudioOutputPort(2)
    VS->>PORT: getCapabilities()
    PORT-->>VS: {portName="PCM_CAPTURE", portType=CAPTURE, supportsAudioCapture=true}
    VS->>PORT: open(portControllerListener)
    PORT-->>VS: IAudioOutputPortController
    PORT-->>VS: onStateChanged(CLOSED, OPENING), (OPENING, READY)
    VS->>PC: setProperty(OUTPUT_FORMAT, {intValue = PCM_STEREO})
    PC-->>VS: true
    VS->>PC: getAudioCapture(captureListener)
    PC-->>VS: IAudioCapture
    VS->>CAP: getSharedMemory(sharedMemorySizeBytes)
    CAP-->>VS: ParcelFileDescriptor, sharedMemorySizeBytes[0] = ring size
    VS->>CAP: start()
    CAP-->>VS: onStarted()
    loop while listening
        CAP-->>VS: onDataAvailable(offsetBytes, lengthBytes, AudioCaptureData)
        Note right of VS: channels=2, sampleRateHz=48000, timestampUs,<br/>format=PCM_STEREO, codecName=null,<br/>pcmInfo{bitsPerSample=16, containerBitsPerSample=16,<br/>isSigned=true, isLittleEndian=true, channelMap=[CH_FL, CH_FR]}
        VS->>CAP: releaseData(offsetBytes, lengthBytes)
    end
    VS->>CAP: stop()
    CAP-->>VS: onStopped()
    VS->>CAP: releaseSharedMemory()
    VS->>PORT: close(controller)
    PORT-->>VS: onStateChanged(READY, CLOSING), (CLOSING, CLOSED)
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| `IAudioOutputPort.open()` | `IAudioOutputPortControllerListener` | open events |
| `start()` | `IAudioCaptureListener` | `onStarted()`, then repeated `onDataAvailable()` |
| Each captured frame | `IAudioCaptureListener` | `onDataAvailable(offsetBytes, lengthBytes, metadata)` with `metadata.format = PCM_STEREO` and `pcmInfo.channelMap = [CH_FL, CH_FR]` |
| `stop()` | `IAudioCaptureListener` | `onStopped()`; no further `onDataAvailable()` |
| `close()` | `IAudioOutputPortControllerListener` | close events |

**Failure modes.**

| Trigger | Expected |
|---|---|
| `getAudioCapture()` on port 0 (`supportsAudioCapture = false`) | `EX_UNSUPPORTED_OPERATION` |
| `getAudioCapture(null)` | `EX_NULL_POINTER` |
| `IAudioOutputPort.open()` on port 2 while another client holds it | `EX_ILLEGAL_STATE` |
| `start()` before `getSharedMemory()` | `EX_ILLEGAL_STATE` |
| `getSharedMemory()` or `releaseSharedMemory()` while started | `EX_ILLEGAL_STATE` |
| `releaseData()` with an offset or length that does not match a callback | `EX_ILLEGAL_ARGUMENT` |
| Client stops calling `releaseData()` until the ring fills | `onError(ERROR_OVERFLOW, message)`; new data is dropped |
| `setProperty(OUTPUT_FORMAT, {intValue = AC3})` on port 2 | `false` |
| `onDataAvailable()` region wraps past `sharedMemorySizeBytes` | Client reads two segments as in [Shared-Memory Offset/Length Usage](audio_mixer.md#shared-memoryoffsetlength-usage) |

The AIDL does not say what capture delivers while the mixer is not `STARTED`, which of the profile's `supportedChannelLayouts` a `PCM_MULTICHANNEL` capture uses, or what happens to an `IAudioCapture` when its port controller is closed.

## UC-AM-04 AQ processor reconfiguration at runtime

**Scenario.** While UC-AM-01 plays on HDMI, the user changes the sound mode from Movie to Music and then adjusts dialogue enhancement, volume levelling and graphic EQ through Dolby MS12 2.6 DAP.

**Actors.**

1. Audio presentation manager: holds the port 0 controller from UC-AM-01; obtains `IDolbyMs12_2_6_Dap` from it.

```mermaid
sequenceDiagram
    participant AM as Audio presentation manager
    participant PORT as IAudioOutputPort 0
    participant PC as IAudioOutputPortController
    participant DAP as IDolbyMs12_2_6_Dap

    AM->>PORT: getCapabilities()
    PORT-->>AM: {supportedAQProcessors=[DOLBY_MS12_2_6],<br/>dolbyMs12AudioProfiles=["Music", "Movie", "Sports"]}
    AM->>PC: setProperty(DOLBY_MS12_AUDIO_PROFILE, {stringValue = "Movie"})
    PC-->>AM: true
    PORT-->>AM: onPropertyChanged(DOLBY_MS12_AUDIO_PROFILE, {stringValue = "Movie"})
    Note over AM: User selects Music
    AM->>PC: setProperty(DOLBY_MS12_AUDIO_PROFILE, {stringValue = "Music"})
    PC-->>AM: true
    PORT-->>AM: onPropertyChanged(DOLBY_MS12_AUDIO_PROFILE, {stringValue = "Music"})
    AM->>PC: getDolbyMs12_2_6_Dap()
    PC-->>AM: IDolbyMs12_2_6_Dap
    AM->>DAP: getCapabilities()
    DAP-->>AM: {supportsDialogueEnhancer=true, supportsVolumeLeveller=true,<br/>supportsGraphicEqualizerMode=true, ...}
    AM->>DAP: setDialogueEnhancer(8)
    AM->>DAP: setVolumeLeveller(AUTO, 5)
    AM->>DAP: setGraphicEqualizerMode(RICH)
    AM->>DAP: getVolumeLeveller()
    DAP-->>AM: DolbyMs12_2_6_LevellerSettings{mode=AUTO, level=5}
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| Profile write changes the value | `IAudioOutputPortListener` | `onPropertyChanged(DOLBY_MS12_AUDIO_PROFILE, {stringValue = …})` |
| DAP setters | — | None; read back with the matching getter |
| Throughout | `IAudioMixerEventListener` | No state change; the mixer stays `STARTED` |

**Failure modes.**

| Trigger | Expected |
|---|---|
| `setProperty(DOLBY_MS12_AUDIO_PROFILE, {stringValue = "Cinema"})` (not in `dolbyMs12AudioProfiles`) | `false`, profile unchanged |
| `setProperty(DOLBY_MS12_AUDIO_PROFILE, {intValue = 1})` | `EX_ILLEGAL_ARGUMENT` |
| `getDolbyMs12_2_6_Dap()` on port 1 (`supportedAQProcessors = [UNDEFINED]`) | `EX_UNSUPPORTED_OPERATION` |
| `setDialogueEnhancer(13)`, `setSurroundVirtualizer(MANUAL, 97)`, `setPostGain(500.0)` | `EX_ILLEGAL_ARGUMENT` |
| A setter whose `supports*` capability is `false` | `EX_UNSUPPORTED_OPERATION` |
| `setAtmosLock(true)`, then port `close()` and `open()` | `getAtmosLock()` still returns `true` |

`OutputPortCapabilities.supportedAQProcessors` names a default processor (the first entry) but no property or method selects another, so swapping processors (for example `DOLBY_MS12_2_6` to `DTS_ULTRA`) at runtime is not expressible, and `DTS_ULTRA` has no runtime command interface ([#448 Task: audiomixer - add DTS AQ Processor Settings](https://github.com/rdkcentral/rdk-halif-aidl/issues/448)). How processors are selected, and whether each keeps a typed interface like `IDolbyMs12_2_6_Dap` or all share one generic parameter model, is decided by [#840 Trade study: typed per-processor AQ interfaces vs a generic AQ parameter model](https://github.com/rdkcentral/rdk-halif-aidl/issues/840); this use case shows the typed MS12 interface the AIDL has today. The AIDL does not say whether a profile change resets DAP settings. An `IDolbyMs12_2_6_Dap` is usable only for the lifetime of the port controller it came from: after the port is closed and reopened, the client acquires it again from the new controller.

## UC-AM-05 Multi-source mix

**Scenario.** A system tone plays over the UC-AM-01 stream. The tone is clear PCM on its own sink, routed to `pcm1` at weight 0.0, and the main input is ducked for its duration by a change of weights.

**Actors.**

1. Audio presentation manager: holds `MIXER_SYSTEM` in `STARTED` with sink 0 on input 0.
2. UI sound service: `IAudioSink` 1 bound to `IAudioDecoder.Id.EXTERNAL`, `IAVClock` 1 in `AUTO`.
3. The tone sink is routed silent at setup, so triggering a tone changes weights only.

```mermaid
sequenceDiagram
    participant AM as Audio presentation manager
    participant MC as IAudioMixerController
    participant MIX as IAudioMixer
    participant UI as UI sound service
    participant SNK1 as IAudioSinkController 1
    participant CLK1 as IAVClockController 1

    UI->>SNK1: setAudioDecoder({value = EXTERNAL})
    UI->>SNK1: attachClock({value = 1})
    UI->>SNK1: start()
    UI->>CLK1: start()
    AM->>MC: setInputRouting([{AUDIO_SINK,0,1.0}, {NONE,0,0.0}, {AUDIO_SINK,1,0.0}, {NONE,0,0.0}])
    MC-->>AM: true
    Note over UI: Tone requested
    UI->>AM: tone starting
    AM->>MC: setInputRouting([{AUDIO_SINK,0,0.4}, {NONE,0,0.0}, {AUDIO_SINK,1,0.9}, {NONE,0,0.0}])
    UI->>SNK1: queueAudioFrame(nsPresentationTime, bufferHandle, metadata)
    MIX-->>AM: onInputCodecChanged(2, PCM, contentType)
    UI->>SNK1: signalEndOfStream()
    SNK1-->>UI: onEndOfStream(nsPresentationTime)
    UI->>SNK1: flush()
    Note over SNK1: Ready for the next tone
    UI->>AM: tone finished
    AM->>MC: setInputRouting([{AUDIO_SINK,0,1.0}, {NONE,0,0.0}, {AUDIO_SINK,1,0.0}, {NONE,0,0.0}])
    AM->>MIX: getInputRouting()
    MIX-->>AM: target weights 1.0 and 0.0
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| Tone audio reaches input 2 | `IAudioMixerEventListener` | `onInputCodecChanged(2, PCM, contentType)` |
| Tone queue drained | `IAudioSinkControllerListener` (sink 1) | `onEndOfStream(nsPresentationTime)` |
| Throughout | `IAudioMixerEventListener` | No state change |

The AIDL does not define how an Audio Sink `ContentType` (`SONIFICATION`, `SPEECH`, …) maps to the mixer `ContentType` (`CLIP`, `TTS`, `STREAM`) that `onInputCodecChanged()` reports. Mixing and ducking semantics are in [AudioMixer HAL — Mixing, Volume, and Ducking](audio_mixer.md#mixing-volume-and-ducking).

**Failure modes.**

| Trigger | Expected |
|---|---|
| Weight change on input 0 | Captured level on port 2 reaches the new gain within `RAMP_TIME_MS`, moving monotonically |
| Second weight change on input 0 before the first ramp completes | The ramp continues from the current gain to the new weight, completing within `RAMP_TIME_MS` of the second call |
| Inputs 0 and 2 both at 1.0 with full-scale content | Output on capture port 2 stays within full scale |
| Input 2 set to weight 0.0 | Input 0 keeps its level (no auto-scale-up) |
| `setInputRouting([{AUDIO_SINK,1,1.0}, {NONE,0,0.0}, {AUDIO_SINK,1,1.0}, {NONE,0,0.0}])` | `false` |

## UC-AM-06 Output reroute on port disconnect

**Scenario.** A TV plays through an ARC soundbar with the built-in speakers disabled. The ARC cable is unplugged, so the speakers take over; when it is re-plugged, ARC is restored with the new sink's formats.

The profile fragment this use case assumes:

| Port | `portType` | `supportedProperties` | `supportedOutputFormats` |
|---|---|---|---|
| 0 `Speakers` | `SPEAKERS` | `VOLUME`, `MUTE`, `ENABLED` | `PCM_STEREO` |
| 1 `ARC` | `ARC` | `VOLUME`, `MUTE`, `ENABLED`, `OUTPUT_FORMAT`, `CONNECTION_STATE`, `SUPPORTED_AUDIO_FORMATS` | `AUTO`, `PCM_STEREO`, `AC3`, `EAC3` |

**Actors.**

1. Audio presentation manager: holds `MIXER_SYSTEM` in `STARTED`, both port controllers, and an `IAudioOutputPortListener` on port 1.

```mermaid
sequenceDiagram
    participant AM as Audio presentation manager
    participant P1 as IAudioOutputPort 1 (ARC)
    participant PC1 as Port 1 controller
    participant PC0 as Port 0 controller (Speakers)

    Note over AM,PC0: ARC CONNECTED, Speakers ENABLED=false
    Note over P1: Cable unplugged
    P1-->>AM: onPropertyChanged(CONNECTION_STATE, {intValue = DISCONNECTED})
    AM->>PC0: setProperty(ENABLED, {booleanValue = true})
    PC0-->>AM: true
    Note over AM: Audio now on Speakers, port 1 stays READY
    Note over P1: Cable re-plugged
    P1-->>AM: onPropertyChanged(CONNECTION_STATE, {intValue = PENDING})
    P1-->>AM: onPropertyChanged(CONNECTION_STATE, {intValue = CONNECTED})
    P1-->>AM: onPropertyChanged(SUPPORTED_AUDIO_FORMATS, {intArrayValue = [PCM_STEREO, AC3]})
    AM->>PC1: setProperty(OUTPUT_FORMAT, {intValue = AC3})
    PC1-->>AM: true
    AM->>PC0: setProperty(ENABLED, {booleanValue = false})
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| Unplug | `IAudioOutputPortListener` | `onPropertyChanged(CONNECTION_STATE, {intValue = DISCONNECTED})` |
| Re-plug | `IAudioOutputPortListener` | `CONNECTION_STATE` `PENDING` then `CONNECTED`; `SUPPORTED_AUDIO_FORMATS` if the set changed |
| New sink lacks the configured format | `IAudioOutputPortListener` | `onPropertyChanged(OUTPUT_FORMAT, …)` after fallback to `AUTO` |
| Throughout | `IAudioMixerEventListener`, `IAudioOutputPortControllerListener` | None; neither mixer nor port changes state |

**Failure modes.**

| Trigger | Expected |
|---|---|
| Unplug | Audio to port 1 is dropped; port 1 stays `READY` and its controller stays valid |
| `setProperty(VOLUME, …)` on port 1 while disconnected | `true`; applied on reconnect |
| `setProperty(MUTE, {booleanValue = true})` on port 0 during playback | Port 0 reaches silence within `RAMP_TIME_MS`, without clicks; `VOLUME` unchanged |
| `CONNECTION_STATE` becomes `FAULT` (e.g. HDCP failure) | Audio presentation manager applies the same failover as `DISCONNECTED` |
| `setProperty(ENABLED, …)` on a port without `ENABLED` in `supportedProperties` | `false`; audio presentation manager falls back to `MUTE` |
| Unplug and re-plug within one handshake | Events arrive in order; the final `CONNECTION_STATE` matches `getProperty(CONNECTION_STATE)` |

No port sleep state exists; `ENABLED = false` is the nearest equivalent.

## UC-AM-07 HDMI input routing

**Scenario.** Audio from HDMI input 0 is mixed on `MIXER_SYSTEM` input 0 and played on HDMI and S/PDIF; the user then switches to HDMI input 1.

**Actors.**

1. Audio presentation manager: holds `MIXER_SYSTEM` and the port controllers. HDMI input selection belongs to the [HDMI Input](../hdmiinput/hdmi_input.md) HAL.

```mermaid
sequenceDiagram
    participant AM as Audio presentation manager
    participant MC as IAudioMixerController
    participant MIX as IAudioMixer

    AM->>MC: setInputRouting([{HDMI_INPUT,0,1.0}, {NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}])
    MC-->>AM: true
    AM->>MC: start()
    MIX-->>AM: onStateChanged(READY, STARTING), (STARTING, STARTED)
    MIX-->>AM: onInputCodecChanged(0, PCM, STREAM)
    Note over MIX: Source switches to Dolby Digital Plus
    MIX-->>AM: onInputCodecChanged(0, DOLBY_AC3_PLUS, STREAM)
    Note over AM: User selects HDMI input 1
    AM->>MC: setInputRouting([{HDMI_INPUT,1,1.0}, {NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}])
    MC-->>AM: true
    Note over MIX: HDMI input 0 delivers no more data.<br/>Its audio already in the mixer plays out
    AM->>MC: signalDiscontinuity()
    AM->>MIX: getInputRouting()
    MIX-->>AM: [{HDMI_INPUT,1,1.0}, {NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}]
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| Source format changes | `IAudioMixerEventListener` | `onInputCodecChanged(0, codec, STREAM)` |
| Input switch | `IAudioMixerEventListener` | `onInputCodecChanged(0, …)` if the new source's codec differs; no state change |

**Failure modes.**

| Trigger | Expected |
|---|---|
| `setInputRouting([{HDMI_INPUT,1,1.0}, …])` while input 0 is mapped to `{HDMI_INPUT,0,1.0}` | `true`; input 0 switches source in one call |
| `setInputRouting([{HDMI_INPUT,0,1.0}, {HDMI_INPUT,0,1.0}, …])` | `false` |
| Weight change on the HDMI-fed input | Ramped within `RAMP_TIME_MS`; ducking works without an Audio Sink |
| `getInputRouting()` length | Equals `Capabilities.inputs.length` |

The AIDL does not report loss of an HDMI input source to the mixer client, does not say where a compressed HDMI input is decoded to PCM before the mixer, and has no runtime query for `supportedSourceTypes`.

## UC-AM-08 Multi-view audio switch

**Scenario.** Two views play at once, each with its own decoder → sink chain on a shared AV Clock. Only view A is heard; the user moves focus to view B, then asks to hear both.

**Actors.**

1. Playback pipelines A and B: sinks 0 and 1, both attached to AV Clock 0 and `STARTED`.
2. Audio presentation manager: holds `MIXER_SYSTEM` in `STARTED`.

```mermaid
sequenceDiagram
    participant AM as Audio presentation manager
    participant MC as IAudioMixerController

    Note over AM,MC: Sinks 0 and 1 STARTED on AV Clock 0
    AM->>MC: setInputRouting([{AUDIO_SINK,0,1.0}, {NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}])
    Note over AM: Focus moves to view B
    AM->>MC: setInputRouting([{AUDIO_SINK,1,1.0}, {NONE,0,0.0}, {NONE,0,0.0}, {NONE,0,0.0}])
    MC-->>AM: true
    Note over AM: User asks to hear both, B in front
    AM->>MC: setInputRouting([{AUDIO_SINK,1,1.0}, {NONE,0,0.0}, {AUDIO_SINK,0,0.3}, {NONE,0,0.0}])
    MC-->>AM: true
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| Routing changes | `IAudioMixerEventListener` | `onInputCodecChanged()` on an input whose codec or content type changes; no state change |
| Sink unrouted | `IAudioSinkControllerListener` | None; the sink keeps consuming at clock rate |

**Failure modes.**

| Trigger | Expected |
|---|---|
| `setInputRouting([{AUDIO_SINK,1,1.0}, …])` while input 0 is mapped to sink 0 | `true`; sink 0's audio already in the mixer plays out, then sink 1 is heard |
| Both sinks routed and B unrouted again | A continues without a gap; B's queue keeps draining |
| View A's sink routed to `pcm1` (input 2) | Accepted; every input takes PCM |

Each routing entry carries its own weight, so a switch needs no separate fade: the new source starts at the weight in its entry. A client that wants silence across the switch mutes the output ports, waits `RAMP_TIME_MS` for the mute to complete, then changes the routing.

## UC-AM-09 Concurrent mixers and contention

**Scenario.** Secure broadcast plays on `MIXER_SYSTEM` while `MIX1` serves a separate output: associated audio for a headphone listener. A second client tries to take `MIXER_SYSTEM`, then the audio presentation manager crashes.

**Actors.**

1. Audio presentation manager: opens `MIXER_SYSTEM` with `secure = true` (UC-AM-02) and `MIX1` with `secure = false`, sink 2 on `MIX1` input 0.
2. Diagnostics client: observer only.

```mermaid
sequenceDiagram
    participant AM as Audio presentation manager
    participant DIAG as Diagnostics client
    participant M0 as IAudioMixer MIXER_SYSTEM
    participant M1 as IAudioMixer MIX1
    participant MC1 as MIX1 controller

    AM->>M0: open(true, listener)
    M0-->>AM: IAudioMixerController
    AM->>M1: open(false, listener)
    M1-->>AM: IAudioMixerController
    AM->>MC1: setInputRouting([{AUDIO_SINK,2,1.0}, {NONE,0,0.0}])
    AM->>MC1: start()
    DIAG->>M0: open(false, listener)
    M0-->>DIAG: EX_ILLEGAL_STATE
    DIAG->>M0: registerEventListener(observer)
    M0-->>DIAG: true
    DIAG->>M1: registerEventListener(observer)
    M1-->>DIAG: true
    DIAG->>M0: getInputRouting(), getCurrentSourceCodecs()
    Note over AM: Audio presentation manager process dies
    M0-->>DIAG: onStateChanged(STARTED, STOPPING), (STOPPING, READY)
    M0-->>DIAG: onStateChanged(READY, CLOSING), (CLOSING, CLOSED)
    M1-->>DIAG: onStateChanged(STARTED, STOPPING), (STOPPING, READY)
    M1-->>DIAG: onStateChanged(READY, CLOSING), (CLOSING, CLOSED)
    AM->>M0: open(true, listener) from restarted process
    M0-->>AM: IAudioMixerController
```

**Expected events.**

| When | Listener | Event |
|---|---|---|
| Each `open()` | That mixer's `IAudioMixerEventListener` | open events |
| Audio presentation manager crash | Observers on `MIXER_SYSTEM` and `MIX1` | stop events, close events on each mixer |

**Failure modes.**

| Trigger | Expected |
|---|---|
| `open()` on a mixer that is not `CLOSED` | `EX_ILLEGAL_STATE` |
| `registerEventListener()` twice with the same listener | `false` |
| `unregisterEventListener()` with an unregistered listener | `false` |
| `close()` with a controller from another mixer | `false` |
| Port controller holder dies | Port returns to `CLOSED`; another client's `open()` succeeds |

The AIDL does not say whether ports reported by both mixers are one shared `IAudioOutputPort`, how both mixes combine on one physical port, or whether one source may feed inputs on two mixers.
