# Video Sink

The `Video Sink` HAL service manages the video frame queue and ensures timely delivery of video frames to a video plane, synchronized with the vendor’s AV timing.

In non-tunneled video modes, it facilitates the transfer of decoded video frame buffers to the video frame queue for processing.

The RDK middleware’s GStreamer pipeline includes a dedicated RDK Video Sink element, specifically designed to integrate seamlessly with the Video Sink HAL interface.

## References

!!! info References
    |||
    |-|-|
    |**Interface Definition**|[videosink/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/main/videosink/current)|
    |**Interface Version**|`current`|
    | **API Documentation** | *TBD - Doxygen* |
    |**HAL Interface Type**|[AIDL and Binder](../introduction/aidl_and_binder.md)|
    |**VTS Tests**| TBC |
    |**Reference Implementation - vComponent**|[https://github.com/rdkcentral/rdk-halif-aidl/tree/main/videosink/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/main/videosink/current)|

## Related Pages

!!! tip "Related Pages"
    - [Video Decoder](../videodecoder/video_decoder.md)
    - [Plane Control](../planecontrol/plane_control.md)
    - [AV Buffer](../avbuffer/av_buffer.md)
    - [AV Clock](../avclock/av_clock.md)
    - [Session State Management](../key_concepts/hal/hal_session_state_management.md)

## Implementation Requirements

|#| Requirement | Comments |
|-|---|---|
| **HAL.VIDEOSINK.1** | Shall manage a queue of video frames delivered from the client and held ready for presentation, often requiring AV lip sync. ||
| **HAL.VIDEOSINK.2** | Shall support flushing of the internal queue of video frames and notify the client when a flush operation has completed. ||
| **HAL.VIDEOSINK.3** | Shall internally manage the release of video frame handles back to the internal pool after they have been consumed at their presentation time on the attached clock or during a flush. ||
| **HAL.VIDEOSINK.4** | Shall notify the client when the first frame is presented in the session once opened or after a flush operation. ||
| **HAL.VIDEOSINK.5** | Shall notify the client when a video underflow occurs.| A video underflow condition is met if an expected frame is not queued in time for its presentation time on the attached clock. |
| **HAL.VIDEOSINK.6** | Shall provide an API to expose the video sink resources for the client to discover. ||
| **HAL.VIDEOSINK.7** | Shall run a session with no video plane mapped, consuming queued frames and freeing their buffers against the attached AV Clock while displaying nothing. | The plane mapping is owned by Plane Control and may be set or cleared at any point in the session, including while the sink is `STARTED`. |
| **HAL.VIDEOSINK.8** | Video frames decoupled from video planes (destination plane -1) shall continue to be delivered and remain in sync with audio.  When coupled to a video plane they shall immediately become visible and be in lip sync. |To ensure if/when a video sink source is assigned to a video plane it appears in sync with audio. |
| **HAL.VIDEOSINK.9** | If a client process exits, the Video Sink server shall automatically stop and close any `IVideoSink` instance controlled by that client. ||
| **HAL.VIDEOSINK.10** | Shall serve every metric listed under `metrics.supported` in the HAL Feature Profile through `getMetrics()`, in any state, counting from service initialisation. The list includes every metric marked mandatory. | See [metrics](#metrics). |
| **HAL.VIDEOSINK.11** | Shall raise `onMetricEpisodeStarted()` when an episode of a supported metric starts and `onMetricEpisodeResolved()` when it ends, for every episode listed under `metrics.supportedEpisodes`, which includes every episode marked mandatory. | See [metrics](#metrics). |
| **HAL.VIDEOSINK.12** | Shall raise `onVideoUnderflow()` once when an underflow starts and `onVideoResumed()` once when presentation restarts; `onVideoUnderflow()` is not raised again until `onVideoResumed()` has been called. | Edge-triggered, one pair per `UNDERFLOW` episode, whether or not a video plane is mapped. |

## Interface Definition

| Interface Definition File | Description |
|---|---|
| `IVideoSinkManager.aidl` | Video Sink Manager HAL which provides access to `IVideoSink` resource instances. |
| `IVideoSink.aidl` | `IVideoSink` interface for a single video sink resource instance. |
| `IVideoSinkController.aidl` | Controller interface for an `IVideoSink` resource instance. |
| `IVideoSinkControllerListener.aidl` | Listener callbacks interface to clients from an `IVideoSinkController`. |
| `IVideoSinkEventListener.aidl` | Listener callbacks interface to clients from an `IVideoSink`. |
| `Capabilities.aidl` | Parcelable describing the capabilities of an `IVideoSink` resource instance. |
| `Property.aidl` | Enum list of video sink properties. |
| `metrics/Metric.aidl` | Enum list of the metrics the video sink serves. |
| `metrics/MetricValue.aidl` | Parcelable pairing a `Metric` with its value. |
| `metrics/MetricSnapshot.aidl` | Parcelable holding metric values latched at one instant. |
| `metrics/Episode.aidl` | Enum list of the episodes the component reports. |
| `metrics/EpisodeStarted.aidl` | Parcelable carried by `onMetricEpisodeStarted()`. |
| `metrics/EpisodeResolved.aidl` | Parcelable carried by `onMetricEpisodeResolved()`. |

## Initialization

The [systemd](../vsi/systemd/current/systemd.md) `hal-video_sink_manager.service` unit file is provided by the vendor layer to start the service and should include Wants or Requires directives to start any platform driver services it depends upon.

The Video Sink Manager service depends on the Service Manager to register itself as a service.

Upon starting, the service shall register the `IVideoSinkManager` interface with the Service Manager using the String `IVideoSinkManager.serviceName` and immediately become operational.

## Product Customization

The `IVideoSinkManager.getVideoSinkIds()` should return an array of `IVideoSink.Id` parcelables to uniquely represent all of the video sink resources supported by the vendor layer.  Typically, the ID value starts at 0 for the first video sink and increments by 1 for each additional video sink.

The `Capabilities` parcelable returned by the `IVideoSink.getCapabilities()` function lists all capabilities supported by this video sink instance.

A video sink instance can only operate on one video stream in an open session.  Concurrent video streams requires multiple video sink instances to be opened.

## System Context

The Video Sink HAL can provide functionality to multiple clients.

Typically an RDK middleware GStreamer video sink element will work with a single `IVideoSink` instance and pass it video frame buffers with associated metadata for display.

The RDK middleware resource management system will examine the number of video sink resources and their capabilities, so they can be allocated to streaming sessions.

```mermaid
flowchart TD
    RDKClientComponent("RDKClientComponent")
    subgraph Listeners["Listeners"]
        IVideoSinkEventListener("IVideoSinkEventListener")
        IVideoSinkControllerListener("IVideoSinkControllerListener")
    end
    subgraph IVideoSinkHAL["Video Sink HAL"]
        IVideoSinkManager("IVideoSinkManager <br>(Service)")
        IVideoSink("IVideoSink <br>(Instance)")
        IVideoSinkController("IVideoSinkController <br>(Instance)")
    end
    subgraph OutputComponents["Output"]
        VideoPresentation["Video Presentation"]
    end
    VideoFramePool("Video Frame Pool")
    RDKClientComponent -- createVideoPool() <br> alloc() <br> free() <br> destroyPool() --> IAVBuffer
    RDKClientComponent -- getVideoSinkIds() <br> getVideoSink() getSupportedOperationModes()--> IVideoSinkManager
    RDKClientComponent -- getCapabilities() <br> getProperty() <br> getState() <br> open() <br> close() <br> registerEventListener() <br> unregisterEventListener()--> IVideoSink
    RDKClientComponent -- registerEventListener() <br> unregisterEventListener() --> IVideoSink
    RDKClientComponent -- setVideoDecoder() <br> getVideoDecoder() <br> start() <br> stop() <br> queueVideoFrame() <br> flush() <br> discardFramesUntil() --> IVideoSinkController
    IVideoSinkManager --> IVideoSink --> IVideoSinkController
    IVideoSink -- onStateChanged() <br> onFistFrameRendered() <br> onEndOfStream() <br> onVideoUnderflow() <br> onVideoResumed() <br> onFlushComplete() --> IVideoSinkEventListener
    IVideoSinkEventListener --> RDKClientComponent
    IVideoSinkControllerListener --> RDKClientComponent
    IVideoSinkController -- onFrameOutput() --> IVideoSinkControllerListener
    IVideoSinkController -- onUserDataOutput() --> IVideoSinkControllerListener
    IVideoSinkController -- free() --> VideoFramePool
    IAVBuffer -- free() --> VideoFramePool
    IVideoSinkManager -- free() --> IAVBuffer
    IVideoSinkController -- tunneled Video --> VideoPresentation

    classDef background fill:#121212,stroke:none,color:#E0E0E0;
    classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#E0E0E0;
    classDef lightGrey fill:#616161,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    classDef default fill:#1E1E1E,stroke:#E0E0E0,stroke-width:1px,color:#E0E0E0;

    RDKClientComponent:::blue
    IVideoSinkManager:::wheat
    IVideoSinkController:::wheat
    IVideoSink:::wheat
    IAVBuffer:::green
    IVideoSinkControllerListener:::wheat
    IVideoSinkEventListener:::wheat
    VideoPresentation:::green
    VideoFramePool:::green
```

## Resource Management

The `IVideoSinkManager` provides access to one or more `IVideoSink` sub-interfaces which each represent a video sink resource instance offered by the platform.

Each `IVideoSink` resource instance is assigned a unique integer ID, which is used in the `IVideoSink.Id.value` and can be read from `RESOURCE_ID` using the `IVideoSink.getProperty()` function.

To use an `IVideoSink` resource instance it must be opened by a client, which returns an `IVideoSinkController` sub-interface to access buffer queuing and additional state controls.

Any number of clients can access the `IVideoSinkManager` service and get access to the `IVideoSink` sub-interfaces, but only 1 client can `open()` an `IVideoSink` and access its `IVideoSinkController` sub-interface.

The diagram below shows the relationship between the interfaces and resource instances.

```mermaid
graph LR

    %% --- Encapsulating Everything Inside "Audio Decoder HAL" ---
    IVideoSinkManager("IVideoSinkManager")

    %% --- Audio Decoder Manager Service Spawns Instances ---
    IVideoSinkManager --> ADI1("IVideoSink <br> ID = 0")
    IVideoSinkManager --> ADI2("IVideoSink <br> ID = 1")
    IVideoSinkManager --> ADI3("IVideoSink <br> ID = 2")

    %% --- Each Instance Has a Controller ---
    ADI1 --> ADIC1("IVideoSinkController")
    ADI2 --> ADIC2("IVideoSinkController")
    ADI3 --> ADIC3("IVideoSinkController")

    %% --- High Contrast Styling (Rounded Box Simulation) ---
    classDef background fill:#121212,stroke:none,color:#E0E0E0;
    classDef manager fill:#388E3C,stroke:#1B5E20,stroke-width:2px,color:#FFFFFF;
    classDef instance1 fill:#FFC107,stroke:#FF8F00,stroke-width:2px,color:#000000;
    classDef instance2 fill:#FF9800,stroke:#E65100,stroke-width:2px,color:#000000;
    classDef instance3 fill:#F44336,stroke:#B71C1C,stroke-width:2px,color:#FFFFFF;
    classDef controller fill:#00ACC1,stroke:#006064,stroke-width:2px,color:#000000;


    %% --- Apply Colors ---
    class IVideoSinkManager manager;
    class ADI1 instance1;
    class ADI2 instance2;
    class ADI3 instance3;
    class ADIC1 instance1;
    class ADIC2 instance2;
    class ADIC3 instance3;

    %% --- Consistent Link Colors Per Instance ---
    %% Yellow for Instance 0
    linkStyle 0,3 stroke:#AA8800,stroke-width:2px;
    %% Orange for Instance 1
    linkStyle 1,4 stroke:#CC5500,stroke-width:2px;
    %% Red for Instance 2
    linkStyle 2,5 stroke:#CC2200,stroke-width:2px;
```

## Video Buffers

Video frame buffers only pass through the Video Sink while a video decoder is operating in non-tunnelled mode.

Video frame buffers entering the Video Sink shall be delivered as AV Buffer handles with a presentation timestamp and metadata describing the video frame through the `IVideoSinkController.queueVideoFrame()` function.

The video frame data in the buffer is vendor specific and is not decoded or understood by the RDK middleware.

Once the data in a video frame buffer has been consumed at its presentation time on the attached clock — displayed on the mapped plane when a plane is mapped, or nothing displayed when no plane is mapped — or upon a flush request, the Video Sink shall free handles by calling `IAVBuffer.free()`.

## Input Buffer Back-Pressure

`IVideoSinkController.queueVideoFrame()` returns `false` when the internal frame buffer queue is full. Buffer ownership remains with the caller and the frame must be retained for re-submission.

To avoid wasted binder transactions, the client SHOULD wait for `IVideoSinkControllerListener.onFrameBufferAvailable()` before calling `queueVideoFrame()` again. The callback fires exactly once per back-pressure episode: when the internal queue transitions from full to has-space. If the client continues to call `queueVideoFrame()` during back-pressure (receiving `false` repeatedly), only one callback is delivered per transition. It is not fired in steady-state operation.

Continuing to call `queueVideoFrame()` while the queue is full is permitted but will return `false` repeatedly until space is available.

## Secure Video Processing

Secure video processing (SVP) is a requirement for RDK-E.

If any video decoder supports SVP in non-tunnelled mode then the Video Sink HAL must also support SVP to be able to process secure AV buffers of decoded video frames.

## End of Stream Signalling

EOS is a discrete signal. After queuing its final frame, the RDK middleware client calls `IVideoSinkController.signalEndOfStream()` to assert that no further frames will be queued. `queueVideoFrame()` only submits a frame and carries no EOS information. The sink must be in `State::STARTED`, otherwise the call throws `EX_ILLEGAL_STATE`. A second call is a no-op, and any subsequent `queueVideoFrame()` throws `EX_ILLEGAL_STATE` until the sink is flushed or stopped and restarted.

All video frame buffers already queued continue to be consumed — and, with a plane mapped, displayed — in the usual way. Once the presentation time of the final queued frame has passed on the attached clock, the sink fires `IVideoSinkControllerListener.onEndOfStream(nsPresentationTime)` exactly once, carrying the presentation time of that final frame. If no frames were queued when `signalEndOfStream()` was called, `nsPresentationTime` is the undefined-time sentinel (`IVideoSinkController.UNDEFINED_TIME`) so the client sees the same callback in all cases.

For non-tunnelled video, the middleware forwards each decoded frame to the Video Sink via `queueVideoFrame()`; once the Video Decoder has fired its own `onEndOfStream()` and the final frame has been queued, the middleware calls `signalEndOfStream()` on the sink.

The middleware calls `signalEndOfStream()` the same way in tunnelled and non-tunnelled modes. In tunnelled mode the decoder→sink data flow is vendor-internal, so no frames pass through `queueVideoFrame()`; the vendor propagates the EOS signal from decoder to sink internally, and the sink still fires `onEndOfStream(nsPresentationTime)` once presentation completes.

## Video Plane Mapping

The display of decoded video frames are made on the video plane that has been mapped by a `SourceType::VIDEO_SINK` and index matching the Video Sink resource instance ID which was specified in the ID when `IVideoSinkManager.getVideoSink()` was called and can also be read back in the `RESOURCE_ID` property of the Video Sink.

Setting and changing the mapping requires a call to `IPlaneControl.setVideoSourceDestinationPlaneMapping()`.

Full details are covered in the [Plane Control HAL](../planecontrol/plane_control.md).

`start()` requires either a valid Video Decoder association or `VideoDecoderId.EXTERNAL` — the latter indicating the sink data source is not a HAL decoder — and nothing else. Starting while the decoder ID is `VideoDecoderId.UNDEFINED` is an error. The mapping may be set or cleared at any point in the session, including while the sink is `STARTED`: a successful mapping change leaves the sink's state unchanged and does not flush the queue; mapping validation or state errors are reported by Plane Control. This is what allows main and PIP sources to be swapped between planes, or unmapped, while playing.

### No Plane Mapped

A `destinationPlaneIndex` of `-1` means the Video Sink has no plane. The attached AV Clock gates frame consumption and the plane gates visibility, so the two are independent:

| | Plane mapped | No plane mapped |
| --- | --- | --- |
| Queued frames | Consumed at their presentation time on the attached clock | Consumed at their presentation time on the attached clock |
| Frame buffers | Freed with `IAVBuffer.free()` once consumed on the clock | Freed with `IAVBuffer.free()` at the same point |
| Display | Rendered on the mapped plane | Nothing displayed |
| `onFirstFrameRendered()` | Fires on the first frame rendered | Fires on the first frame rendered once a plane becomes mapped |
| `onVideoUnderflow()` / `onVideoResumed()` | Armed | Armed |
| `onEndOfStream()` | Fires once the final queued frame's presentation time passes | Fires once the final queued frame's presentation time passes |

Because the queue drains at clock rate in both cases, `queueVideoFrame()` applies back-pressure only for the reason described in [Input Buffer Back-Pressure](#input-buffer-back-pressure), and an unmapped sink stays in sync with any Audio Sink presenting against the same clock. Underflow and resume detection follow frame consumption on the attached clock, not display, so `onVideoUnderflow()` / `onVideoResumed()` apply identically whether or not a plane is mapped.

On becoming mapped, the sink renders from the first queued frame whose presentation time is at or after the current clock time, which satisfies **HAL.VIDEOSINK.8**. Queued frames whose presentation time has already passed are discarded rather than displayed late.

**Starting with no plane mapped** — the sink runs normally from `start()`; the plane only adds visibility when it arrives:

```mermaid
sequenceDiagram
    participant MW as RDK Middleware
    participant VS as Video Sink
    participant PC as Plane Control
    Note over VS: No plane mapped (destinationPlaneIndex -1)
    MW->>VS: start()
    Note over VS: STARTED
    MW->>VS: queueVideoFrame(...)
    loop Each presentation time on the attached AV Clock
        VS->>VS: consume frame, IAVBuffer.free()
        Note right of VS: nothing displayed, queue drains at clock rate
    end
    MW->>PC: setVideoSourceDestinationPlaneMapping(sink, plane)
    Note over VS: renders from the first queued frame whose<br/>presentation time is at or after the clock time
    VS-->>MW: onFirstFrameRendered(nsPresentationTime)
```

**Unmapping while running** — the mapping change is invisible to the sink's state machine; consumption never stops, so re-mapping needs no resync:

```mermaid
sequenceDiagram
    participant MW as RDK Middleware
    participant VS as Video Sink
    participant PC as Plane Control
    Note over VS: STARTED, plane mapped, rendering at presentation times
    MW->>PC: setVideoSourceDestinationPlaneMapping(sink, -1)
    Note over VS: state unchanged, no flush, no exception<br/>consumption continues on the clock, nothing displayed
    MW->>PC: setVideoSourceDestinationPlaneMapping(sink, plane)
    Note over VS: rendering resumes at the current clock position<br/>frames whose presentation time has passed are discarded
```

This is what makes dual-decode session switching seamless. Two decoder → sink chains run concurrently against the same AV Clock (or an explicitly synchronised pair of clocks), with exactly one mapped to the plane at a time. Switching between them is a mapping swap with no stop, flush or resync on either chain: the newly mapped sink was already consuming at the shared clock's correct presentation times, so video is rendered from the switch point onwards. Paired with the equivalent mixer-input routing swap on the [Audio Sink](../audiosink/audio_sink.md), a full A/V session switch is one mapping change plus one routing change while both sessions keep running.

## Metrics

`IVideoSink.getMetrics()` returns the metrics asked for, latched at one instant with a `CLOCK_MONOTONIC_RAW` timestamp, and is callable in any state. Counters count from service initialisation and are never reset, so a session or interval figure is the difference of two snapshots. The rules common to every component are in the [HAL Metrics Pattern](../standards/hal_metrics_pattern.md); what each metric measures, excludes and is used for is in the Doxygen of `Metric.aidl`. The product lists what it supports under `metrics.supported` and `metrics.supportedEpisodes` in the HAL Feature Profile, and `getCapabilities()` reports the same lists at run time in `Capabilities`.

| Metric | Unit | Kind | Support | Meaning |
|---|---|---|---|---|
| `FRAMES_RENDERED` | frames | counter | mandatory | Frames presented at their time. |
| `FRAMES_DROPPED` | frames | counter | mandatory | Frames discarded because they arrived too late. |
| `FRAMES_REPEATED` | frames | counter | mandatory | Extra display periods spent on a frame already shown. |
| `FRAME_REPEAT_EPISODES` | episodes | counter | mandatory | Freezes started. |
| `UNDERFLOW_EPISODES` | episodes | counter | mandatory | Underflows started. |
| `UNDERFLOW_DURATION_NS` | nanoseconds | counter | mandatory | Total time spent in underflow. |

Events are episodes only: nothing is raised per frame. `IVideoSinkEventListener.onMetricEpisodeStarted()` is raised once when an episode starts and `onMetricEpisodeResolved()` once when it ends, each naming the `Episode`. Both events carry `episodeCount`, the number of episodes of that id started since the service initialised, so a client can pair a resolved event with its started event and see how often the episode recurs. The resolved event adds the episode's `durationNs` and `occurrences`. The events carry no metric values; a client that wants them calls `getMetrics()`. A product raises an episode where it supports the metric shown.

| Episode | Support | Starts and ends | Metric |
|---|---|---|---|
| `FRAME_DROP` | mandatory | Covers frames counted by FRAMES_DROPPED. The episode starts at the first dropped frame when no such episode is open and ends when 1 second has passed without another. | `FRAMES_DROPPED` |
| `FRAME_REPEAT` | mandatory | Starts when the sink shows a frame again because the frame due was missing or late, and ends when a new frame is presented. | `FRAME_REPEAT_EPISODES` |
| `UNDERFLOW` | mandatory | Starts when the frame queue is empty at the presentation time of the next frame, and ends when a frame is presented. | `UNDERFLOW_EPISODES` |

Frames lost or damaged before they reach the sink are counted by the [Video Decoder](../videodecoder/video_decoder.md). The two components latch separately, so figures read from both are not one atomic read.

The `METRIC_*` properties that these metrics replace are deprecated and remain readable.

## Video Sink States

The Video Sink HAL follows the standard Session State Management paradigm.

When an Video Sink session enters a `FLUSHING` or `STOPPING` transitory state it shall free any AV buffers it is holding.

The sequence diagram below shows the behavior of the callbacks.

```mermaid
sequenceDiagram
    box rgb(30,136,229) RDK Video Sink
        participant Client as RDK Client
        participant IVideoSinkEventListener
        participant IVideoSinkControllerListener
    end

    box rgb(249,168,37) Video Sink Server
        participant ADC as IVideoSink
        participant Controller as IVideoSinkController
    end

    box rgb(67,160,71) Video AV Buffer
        participant IAVBuffer as IAVBuffer
    end

    Client->>ADC: registerEventListener(IVideoSinkEventListener)

    Note over Client,ADC: open() transitions<br/>from CLOSED -> OPENING -> READY

    Client->>ADC: open(IVideoSinkControllerListener)
    ADC-->>IVideoSinkEventListener: onStateChanged(CLOSED -> OPENING)
    ADC->>Controller: new
    ADC-->>IVideoSinkEventListener: onStateChanged(OPENING -> READY)
    ADC-->>Client: IVideoSinkController
    Client->>Controller: setVideoDecoder(0)

    Note over Client,ADC: start() transitions<br/>from READY -> STARTING -> STARTED

    Client->>Controller: start()
    ADC-->>IVideoSinkEventListener: onStateChanged(READY -> STARTING)
    ADC-->>IVideoSinkEventListener: onStateChanged(STARTING -> STARTED)

    Note over Client: Client can now queue<br/>Video frame buffers

    Client->>Controller: queueVideoFrame(pts, bufferHandle=1000, metadata)
    Client->>Controller: queueVideoFrame(pts, bufferHandle=1001, metadata)
    Controller->>IAVBuffer: free(bufferHandle=1000)

    Note over Client,ADC: flush() transitions<br/>from STARTED -> FLUSHING -> STARTED

    Client->>Controller: flush()
    ADC-->>IVideoSinkEventListener: onStateChanged(STARTED -> FLUSHING)
    Controller->>IAVBuffer: free(bufferHandle=1001)
    ADC-->>IVideoSinkEventListener: onStateChanged(FLUSHING -> STARTED)
 
    Client->>Controller: queueVideoFrame(pts, bufferHandle=1002, metadata)

    Note over Client,ADC: stop() transitions<br/>from STARTED -> STOPPING -> READY

    Client->>Controller: stop()
    ADC-->>IVideoSinkEventListener: onStateChanged(STARTED -> STOPPING)
    Controller->>IAVBuffer: free(bufferHandle=1002)
    ADC-->>IVideoSinkEventListener: onStateChanged(STOPPING -> READY)

    Note over Client,ADC: close() transitions<br/>from READY -> CLOSING -> CLOSED

    Client->>ADC: close()
    ADC-->>IVideoSinkEventListener: onStateChanged(READY -> CLOSING)
    ADC->>Controller: delete
    ADC-->>IVideoSinkEventListener: onStateChanged(CLOSING -> CLOSED)

    Client->>ADC: unregisterEventListener(IVideoSinkEventListener)
```
