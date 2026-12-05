# AV Sync Failure Cases

```mermaid
stateDiagram-v2
    [*] --> Acquiring: start()
    Acquiring --> Prerolling: first anchor (onPrimed)
    Prerolling --> Locked: queues filled
    Locked --> Holdover: master reference lost
    Holdover --> Locked: reference returns within limit
    Holdover --> Reacquiring: limit exceeded
    Locked --> Discontinuity: signalled or unsignalled jump
    Discontinuity --> Reacquiring: old timeline flushed
    Locked --> Reacquiring: error beyond loss-of-sync band
    Reacquiring --> Locked: new mapping validated
    Locked --> Paused: setPlaybackRate(0.0)
    Paused --> Locked: setPlaybackRate(rate)
    Locked --> Draining: signalEndOfStream()
    Draining --> [*]: every sink reports onEndOfStream()
```

A synchroniser applies late-frame dropping only in `Locked`. Early frames are normal in `Acquiring` and `Prerolling`; in `Discontinuity` and `Reacquiring` the old timeline is discarded, not corrected.

| State | HAL equivalent |
|---|---|
| Acquiring | AV Clock `STARTED`, unprimed: `getCurrentClockTime()` returns `null` |
| Prerolling | AV Clock primed; sinks queueing to their start threshold |
| Locked | AV Clock `STARTED`, primed, rate not 0.0 |
| Holdover | PCR mode with PCR samples missing; see [PCR Clock Recovery](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/avclock/current/docs/av_clock.md#pcr-clock-recovery) |
| Discontinuity | From `signalDiscontinuity()` or `flush()` until the first frame of the new timeline |
| Reacquiring | First frames of the new timeline, before the error is inside the correctable band |
| Paused | Playback rate 0.0 |
| Draining | After `signalEndOfStream()`, until `onEndOfStream()` from each attached sink |

## Timing terms

STC is the AV Clock time, `ClockTime.clockTimeNs` from `getCurrentClockTime()`, in nanoseconds. For a stream `S`, the sync error is `E = PTS(S) − STC`: negative means late, positive means early.

The clock master is set by `ClockMode`:

| Mode | STC follows |
|---|---|
| `AUDIO_MASTER` | Audio as it becomes audible: `PTS_anchor + samples_rendered / sample_rate`, not the time audio is decoded, queued or copied to the DSP |
| `VIDEO_MASTER` | Video as it is displayed: the target VBlank or page-flip completion, not the time a frame is decoded or committed |
| `PCR` | Recovered PCR: `PCR_anchor + rate × (now − now_anchor)`, with `rate` from the vendor's clock-recovery filter |
| `AUTO` | `AUDIO_MASTER` when an audio source is attached, otherwise `VIDEO_MASTER` |

## Error bands

| Band | Default | Action |
|---|---|---|
| On time | \|E\| ≤ 20 ms | Present. Do not correct jitter. |
| Correctable | 20 ms < \|E\| ≤ 80 ms | Adjust smoothly: audio rate, video cadence or scheduling. |
| Late or early | 80 ms < \|E\| ≤ 250 ms | Drop late video, trim late audio, hold early frames. |
| Loss of sync | \|E\| > 250 ms | Stop correcting; flush and reacquire. |
| Discontinuity | Jump > 500 ms, or signalled | Start a new timeline at once. |

The defaults sit inside the detectability limits of [ITU-R BT.1359-1](https://www.itu.int/rec/R-REC-BT.1359/en): sound up to 45 ms early or 125 ms late is not detectable, and sound up to 90 ms early or 185 ms late is acceptable. Sound early is noticed sooner than sound late, so an implementation may set the early limits tighter than the late ones.

Video may be dropped more readily than audio. An early frame can wait; a late one cannot be recovered by waiting.

## Design rules

1. A discontinuity is never handled by repeatedly dropping frames.
2. Ordinary drift is never handled by resetting the timeline.
3. STC never moves backwards within a timeline.
4. Master time comes from actual presentation, never from decoder output or queue submission.
5. Recovery is bounded: when dropping, holding or rate correction has not brought the error inside the correctable band within the loss-of-sync limit, the synchroniser stops correcting and reacquires.

## Who handles what

The client (the media player, for example a GStreamer pipeline) owns the stream: demultiplexing, PCR PID selection, timestamp unwrapping and conversion to nanoseconds, discontinuity signalling, flush, seek, rate, track changes and the choice of `ClockMode`. The vendor HAL owns presentation: dropping and holding against STC, drift correction, PCR filtering and holdover, underflow concealment and reporting, and latency compensation.

In the tables below, **Owner** names the side that acts; requirements on the HAL carry an `HAL.AVSYNC` number.

## Normal timing error

| ID | Case | Owner | Required behaviour | Interface |
|---|---|---|---|---|
| HAL.AVSYNC.1 | Video frame late | HAL | Drop each frame later than the late band. Never display a late frame. | `METRIC_FRAMES_DROPPED_LATE` |
| HAL.AVSYNC.2 | Video frame early | HAL | Hold the frame until it is due. Never advance STC to it. | `queueVideoFrame()` |
| HAL.AVSYNC.3 | Audio late | HAL | Trim or drop the stale samples. In `AUDIO_MASTER`, late audio means the mapping is wrong: reacquire. | `queueAudioFrame()` |
| HAL.AVSYNC.4 | Audio early | HAL | Output silence until the audio is due. Never advance STC to it. | `queueAudioFrame()` |
| HAL.AVSYNC.5 | Video misses its VBlank | HAL | Treat the frame as late by the refresh periods missed. In `VIDEO_MASTER`, STC follows the VBlank the frame was actually shown on. | Video plane |
| HAL.AVSYNC.6 | Frame committed but not shown | HAL | Measure video position from page-flip completion or presentation feedback, not from commit. | Video plane |
| HAL.AVSYNC.7 | Output latency changes | HAL | Base STC and scheduling on audible or visible time, and update the compensation when latency changes. | `RENDER_LATENCY_NS`, `vsyncDisplayLatencyNs` |
| HAL.AVSYNC.8 | Master and slave clocks drift | HAL | `AUDIO_MASTER`: keep audio continuous; video absorbs drift by drop or repeat. `VIDEO_MASTER`: bounded audio resampling. `PCR`: resample audio slowly to STC; schedule video against STC. | — |
| HAL.AVSYNC.9 | Video cadence does not match display refresh | HAL | Schedule each frame from its own PTS, and repeat frames in a cadence that keeps audio continuous. | — |
| HAL.AVSYNC.10 | Error oscillates around a threshold | HAL | Filter the error and apply hysteresis, so jitter does not cause alternating corrections. | — |

## Starvation

| ID | Case | Owner | Required behaviour | Interface |
|---|---|---|---|---|
| HAL.AVSYNC.11 | Audio underflow | HAL | Report the underflow once. STC keeps advancing, with silence concealing the gap. Discard returning audio that is already late, then report the resume. | `onAudioUnderflow()`, `onAudioResumed()` |
| HAL.AVSYNC.12 | Video underflow | HAL | Report the underflow once and hold the last picture. STC keeps advancing. Drop returning frames that are already late, then report the resume. | `onVideoUnderflow()`, `onVideoResumed()` |
| HAL.AVSYNC.13 | Decoder drops or corrupts an access unit | HAL | STC keeps advancing across the missing interval: conceal audio, hold video. | — |
| HAL.AVSYNC.14 | PCR missing briefly | HAL | Hold over: keep advancing STC at the last recovered rate. | [PCR Clock Recovery](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/avclock/current/docs/av_clock.md#pcr-clock-recovery) |
| — | PCR missing for long | Client | Change the clock mode: `stop()`, `setClockMode()`, `start()`. | `setClockMode()` |

## Timestamp anomaly

| ID | Case | Owner | Required behaviour | Interface |
|---|---|---|---|---|
| HAL.AVSYNC.15 | PTS missing or invalid | HAL | The decoder extrapolates from the last valid PTS plus the decoded duration (audio sample count, or frame duration for video) for no longer than the loss-of-sync band, then drops output until a valid PTS arrives. | `InputBufferMetadata.nsPresentationTime` |
| HAL.AVSYNC.16 | Duplicate video PTS | HAL | Present the frame once. STC is not advanced twice for one PTS. | — |
| HAL.AVSYNC.17 | PTS moves backwards with no discontinuity signalled | HAL | Drop the frame. Decoded output is in presentation order, so a backward PTS is an anomaly, not reordering. | — |
| HAL.AVSYNC.18 | Every frame arrives late | HAL | After dropping for the loss-of-sync limit, stop dropping and reacquire. | — |
| HAL.AVSYNC.19 | Frames far in the future | HAL | Bound the queue in time. A lead beyond the discontinuity band is a discontinuity. | — |

## Timeline discontinuity

| ID | Case | Owner | Required behaviour | Interface |
|---|---|---|---|---|
| — | Seek | Client | Flush every decoder and sink, then queue from the new position. For an exact position, call `discardFramesUntil()` after `flush(true)`. | `flush()`, `discardFramesUntil()` |
| HAL.AVSYNC.20 | Frames survive a flush | HAL | Present no frame queued before a flush once the flush completes. | `onFlushComplete()` |
| — | Splice, retune or signalled jump | Client | Call `signalDiscontinuity()` on each decoder between the last buffer of the old timeline and the first of the new. | `signalDiscontinuity()` |
| HAL.AVSYNC.21 | Signalled discontinuity reaches the sink | HAL | Present the frame carrying `FrameMetadata.discontinuity` on a new timeline, without dropping it as late or holding it as early against the old one. | `FrameMetadata.discontinuity` |
| HAL.AVSYNC.22 | Unsignalled jump | HAL | Treat a PTS jump beyond the discontinuity band as a discontinuity. | — |
| HAL.AVSYNC.23 | Audio and video change timeline at different times | HAL | Hold the stream that changed first until the other reaches its discontinuity, or until the discontinuity band expires. | — |
| — | Audio and video in different epochs | Client | Map both to one timebase before queuing. | `nsPresentationTime` |
| — | PTS wrap | Client | Unwrap 33-bit PTS and pass monotonic 64-bit nanoseconds. PCR wrap is the HAL's (HAL.AVCLOCK.5). | `nsPresentationTime` |
| HAL.AVSYNC.24 | Audio track switch | HAL | Join the new track to the current STC by trimming or silence. STC does not move. | `flush()` on the audio path |
| HAL.AVSYNC.25 | Pause and resume | HAL | At rate 0.0, freeze media time. On resume, queued frames are not late because of the pause. | `setPlaybackRate(0.0)` |
| — | Rate change or trick play | Client | Set the rate; the HAL behaves as in [Playback Rate](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/avclock/current/docs/av_clock.md#playback-rate). | `setPlaybackRate()` |

## Clock failure

| ID | Case | Owner | Required behaviour | Interface |
|---|---|---|---|---|
| HAL.AVSYNC.26 | PCR jitter | HAL | Filter PCR samples; never set STC directly from one sample. | `notifyPCRSample()` |
| HAL.AVSYNC.27 | PCR corrupt, backwards or jumps forward | HAL | Reject a single outlier. Re-lock on a confirmed discontinuity, as in [PCR Clock Recovery](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/avclock/current/docs/av_clock.md#pcr-clock-recovery). | `notifyPCRSample()` |
| — | PCR from the wrong program | Client | Pass only PCR from the PCR PID of the selected program. | `notifyPCRSample()` |
| HAL.AVSYNC.28 | A correction would move STC backwards | HAL | Slew the rate instead. A backward step happens only at a new timeline. | `getCurrentClockTime()` |
| HAL.AVSYNC.29 | Master stream ends first | HAL | Keep STC advancing until every attached sink reports end of stream. | `onEndOfStream()` |

## Configuration error

| ID | Case | Owner | Required behaviour | Interface |
|---|---|---|---|---|
| HAL.AVSYNC.30 | Audio sample count disagrees with PTS | HAL | Base audio time on samples rendered. When the disagreement persists beyond the correctable band, reacquire. | — |
| — | Wrong audio sample rate | Client | Reconfigure the audio path. Rate correction does not fix a wrong rate. | Audio decoder configuration |

## Client mapping for GStreamer

| GStreamer | HAL call |
|---|---|
| `GST_EVENT_FLUSH_START` / `GST_EVENT_FLUSH_STOP` | `flush()` on each decoder and sink |
| `GST_EVENT_SEEK` then a new `GST_EVENT_SEGMENT` | `flush()`, then `discardFramesUntil()` |
| `GST_BUFFER_FLAG_DISCONT` | `signalDiscontinuity()` before the flagged buffer |
| `PAUSED` / `PLAYING` | `setPlaybackRate(0.0)` / `setPlaybackRate(rate)` |
| `GST_EVENT_QOS` upstream | [#743 How should gstreamer GST_EVENT_QOS be generated and handled up the pipeline](https://github.com/rdkcentral/rdk-halif-aidl/issues/743) |
