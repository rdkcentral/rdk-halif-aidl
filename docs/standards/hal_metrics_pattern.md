# HAL Metrics Pattern

A HAL component that produces a figure worth measuring serves it itself, from its own interface, with its own types. This page is the pattern to copy when adding metrics to a component, by hand or with an AI assistant. How clients use the figures is in [HAL Metrics: Client Use](hal_metrics_client_use.md). The worked example is [Video Sink](../videosink/video_sink.md#metrics).

```mermaid
sequenceDiagram
    participant C as Client
    participant H as HAL component
    C->>H: getMetrics([FRAMES_RENDERED, FRAMES_DROPPED])
    Note over H: latch time and values together
    H-->>C: MetricSnapshot {timestampNs, values[]}
    Note over H: first late frame dropped
    H-)C: onMetricEpisodeStarted(FRAME_DROP)
    Note over H: more drops: counted, no event
    C->>H: getMetrics([FRAMES_DROPPED])
    H-->>C: MetricSnapshot {timestampNs, values[]}
    Note over H: 1 second with no drop
    H-)C: onMetricEpisodeResolved(FRAME_DROP)
    Note over C: carries episodeCount, durationNs, occurrences
```

## Rules

| # | Rule |
|---|---|
| M1 | The component that produces a figure serves it. No shared metrics module, no shared metric types and no generated identifiers: every type below lives in the component's own `metrics` sub-package, `com.rdk.hal.<component>.metrics`. |
| M2 | Metrics are a `Metric` enum, `@VintfStability`, `@Backing(type = "int")`, numbered from 0 and append-only. A member is never renumbered or reused. |
| M3 | A value is a `long` in the unit its member documents. Time is in nanoseconds and the member name ends `_NS`. |
| M4 | A metric is a counter or a gauge. A counter starts at zero when the service initialises and only rises; no call resets it. Each resource instance keeps its own figures, across every session opened on it. Counters are 64-bit (`long`), so they do not roll over in the life of a product. A session figure is the difference of two reads: the middleware decides what a session is and reads at its start and end, while a diagnostic tool or soak test on a vendor-layer-only build reads the service directly, as with driver and sysfs statistics. A gauge is the level at the instant of the read. |
| M5 | `getMetrics(in Metric[] metrics)` returns a `MetricSnapshot`. The service latches `timestampNs` (`CLOCK_MONOTONIC_RAW`, nanoseconds) and every value at one instant, at the start of the read, before copying any out. An empty array asks for every supported metric. |
| M6 | Each `MetricValue` carries its `Metric` id. A metric that is not supported, or has no value at present, has no entry in the snapshot; there is no sentinel value and no status field. |
| M7 | `getMetrics()` is the only accessor. There is no single-value accessor: it would return no latch time, and one method keeps the surface a vendor implements small. To read one metric, pass an array of one. |
| M8 | `getMetrics()` is callable in any state. |
| M9 | The metrics a product serves are listed under `metrics.supported`, and the episodes it raises under `metrics.supportedEpisodes`, in the component's HAL Feature Profile; both apply to every resource instance. The interface's `Capabilities` parcelable, from `getCapabilities()`, carries the same two lists at run time as `supportedMetrics` and `supportedEpisodes`. A component with no `Capabilities` adds one. Every member is mandatory, as its Doxygen states, and every product lists them all. A vendor that cannot serve one agrees an exception for that product: the product's HAL Feature Profile leaves the member out, with a comment giving the reason, and its `Capabilities` leaves it out too. The interface does not change, so the member stays mandatory for every other product. |
| M10 | Events are episodes only. An episode is something with a start and an end; it is a member of the component's `Episode` enum (`@VintfStability`, `@Backing(type = "int")`, numbered from 0, append-only) and is reported once when it starts, by `onMetricEpisodeStarted()`, and once when it ends, by `onMetricEpisodeResolved()`. Nothing is raised per frame or per occurrence: those figures are read with `getMetrics()`. A new episode is a new enum member, never a new callback. |
| M11 | `EpisodeStarted` carries the `Episode` id, `timestampNs` (the `CLOCK_MONOTONIC_RAW` time the service detected the event) and `episodeCount`: the episodes of that id started on the resource instance since the service initialised, this one included. `EpisodeResolved` carries the same three, with the `episodeCount` of its started event, and adds `durationNs` and `occurrences`. Each `Episode` member documents what its duration and occurrences measure; a member with nothing to count reports 0. A component whose data carries presentation time, such as a decoder or a sink, adds `presentationTimeNs` (`-1` where the frame carried none) to both; a component with none, such as the audio mixer or an input port, leaves it out. Events carry no metric values: a client that wants them calls `getMetrics()`, as for an episode raised by any other means, so there is one way to read a value. |
| M12 | An episode whose occurrences are separate in time, such as dropped frames or decode errors, starts at the first occurrence when none is open and ends when 1 second has passed without another. Its duration runs from the first occurrence to the last. An episode still open at `flush()` or `stop()` ends there. |
| M13 | A figure is counted where it is experienced. Where a decoder and a sink could both report something, the component whose figure describes what the audience saw or heard serves it, and the other does not duplicate it. |
| M14 | Deliberate behaviour is excluded: frames discarded by a flush, a seek, a reconfiguration, a stop, end of stream or pacing are not drops, and repeats made by frame rate conversion are not freezes. |
| M15 | Metrics from two components are two reads, latched separately. Document any pairing a client is likely to make as approximate. |
| M16 | A component that keeps the same figure for several sources inside one interface, such as the audio mixer's inputs, names the source. `MetricValue` and both episode parcelables add the source's index (for the mixer, `inputIndex`, the index into its `Capabilities.inputs`), and `getMetrics()` returns one entry per supported metric for each source. A source's figures are kept from the service initialising, whatever is attached to it. A component with one source per interface instance, such as an input port, needs no index. |

## Files

| File | Content |
|---|---|
| `metrics/Metric.aidl` | The enum. |
| `metrics/MetricValue.aidl` | `{ Metric id; long value; }`, with the source index of rule M16 where the component has several sources. |
| `metrics/MetricSnapshot.aidl` | `{ long timestampNs; MetricValue[] values; }` |
| `metrics/Episode.aidl` | The enum of episodes. Omitted, with the two files below, by a component that has none. |
| `metrics/EpisodeStarted.aidl` | `{ Episode id; long timestampNs; long episodeCount; long presentationTimeNs; }`, without `presentationTimeNs` where rule M11 leaves it out. |
| `metrics/EpisodeResolved.aidl` | `{ Episode id; long timestampNs; long episodeCount; long presentationTimeNs; long durationNs; long occurrences; }`, without `presentationTimeNs` where rule M11 leaves it out. |
| `I<Component>.aidl` | `getMetrics()`, appended after the existing methods. |
| `I<Component>EventListener.aidl` | `onMetricEpisodeStarted()` and `onMetricEpisodeResolved()`, appended after the existing methods. |
| `Capabilities.aidl` | `Metric[] supportedMetrics` and `Episode[] supportedEpisodes`, appended. |
| `hfp-<component>.yaml` | A `metrics:` section with `supported` and `supportedEpisodes`. |
| `docs/<component>.md` | A `Metrics` section, the requirement rows and the new files in the interface table. |

## Metric documentation

Every `Metric` member carries the same six paragraphs, in this order. A reader must be able to implement the metric, and use it, from the member's comment alone.

| Paragraph | Says |
|---|---|
| `@brief` | The figure in one line. |
| `Measures:` | What is counted, and the point in the component where it is counted. |
| `Excludes:` | What is deliberately left out, and which metric counts it instead. |
| `Used for:` | The question the figure answers. |
| `How to use:` | The calculation: what to difference, what to divide by, which episode reports it. |
| `Unit:` / `Kind:` / `Support:` | The unit, counter or gauge, and `mandatory` (rule M9). |

```aidl
    /**
     * @brief Frames discarded because they arrived too late.
     *
     * Measures: frames queued to the sink and discarded without being
     * presented because their presentation time had passed, counted at the
     * sink.
     *
     * Excludes: frames discarded on purpose by flush(), a seek, a stream
     * reconfiguration, stop() or end of stream, frames removed by frame rate
     * conversion or pacing, and frames the decoder never output
     * (com.rdk.hal.videodecoder.metrics.Metric::FRAMES_DROPPED).
     *
     * Used for: measuring stutter the viewer saw.
     *
     * How to use: rate = delta FRAMES_DROPPED / (delta FRAMES_RENDERED + delta
     * FRAMES_DROPPED), from one getMetrics() call per snapshot. A run of drops
     * is reported as an Episode::FRAME_DROP episode.
     *
     * Unit: frames. Kind: counter. Support: mandatory.
     */
    FRAMES_DROPPED = 1,
```

## Submission checklist

- [ ] Every type is in the component's own `metrics` sub-package; nothing is imported from another component for metrics.
- [ ] `Metric` is `@VintfStability`, `@Backing(type = "int")`, numbered from 0, with new members appended.
- [ ] Every member has the six paragraphs of [metric-documentation](#metric-documentation).
- [ ] Every `Metric` and `Episode` member states `Support: mandatory.`, and the component document's tables show the same.
- [ ] Every member names its unit; every time value is in nanoseconds and its name ends `_NS`.
- [ ] No member has a sentinel value, and `MetricValue` has no status field.
- [ ] `getMetrics()` is the last method of the main interface, and there is no `getMetric()`.
- [ ] Every event is a member of `Episode`, raised once at its start and once at its end; nothing is raised per occurrence.
- [ ] Every `Episode` member documents when it starts, when it ends and what `durationNs`, `occurrences` and, where present, `presentationTimeNs` hold.
- [ ] Both episode parcelables carry `episodeCount` and no metric values, and carry `presentationTimeNs` only if the component's data has presentation time.
- [ ] `interface.yaml` lists `com/rdk/hal/<component>/metrics/*.aidl` under `srcs`.
- [ ] `onMetricEpisodeStarted()` and `onMetricEpisodeResolved()` are appended to the event listener; no existing method or callback is changed or removed.
- [ ] `metrics.supported` and `metrics.supportedEpisodes` in `hfp-<component>.yaml` list members of the enums by name, each followed by `# mandatory`; a member left out has a comment giving the agreed exception.
- [ ] `Capabilities` carries `supportedMetrics` and `supportedEpisodes`, matching the HAL Feature Profile.
- [ ] The component document has a `Metrics` section, a requirement for the accessors and one for the episodes.
- [ ] Any property or callback the metrics replace is marked `@deprecated` under the [HAL API Deprecation Governance](../key_concepts/hal/hal_api_deprecation_governance.md) process.
- [ ] `./build_interfaces.sh <component>` passes, and the PR carries the `Minor Change` label.
