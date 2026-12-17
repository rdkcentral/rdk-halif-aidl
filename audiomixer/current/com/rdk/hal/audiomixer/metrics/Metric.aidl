/*
 * If not stated otherwise in this file or this component's LICENSE file the
 * following copyright and licenses apply:
 *
 * Copyright 2026 RDK Management
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package com.rdk.hal.audiomixer.metrics;

/**
 * @brief Metrics served by the audio mixer.
 *
 * The mixer keeps figures in two places, as Android does for its mixer
 * (per track) and its outputs (per output stream):
 *
 * - Per mixer input, read with IAudioMixer.getMetrics(): the members
 *   named INPUT_*. A value carries the input's index into
 *   Capabilities.inputs in MetricValue.inputIndex. An input underflow is
 *   the stream from one application failing to keep up, and is the figure
 *   that names the source of a dropout.
 * - Per output port, read with IAudioOutputPort.getMetrics(): the other
 *   members. MetricValue.inputIndex is -1.
 *
 * Values are append-only: a member is never renumbered or reused. Each
 * counter starts at zero when the service initialises, only rises, and is
 * kept per resource instance, and per input for the INPUT_* members.
 */
@VintfStability
@Backing(type = "int")
enum Metric {
    /**
     * @brief Underflows started at the output port.
     *
     * Measures: occasions on which the consumer of the output port
     * needed audio and found none while the port was enabled and at
     * least one mixer input was playing, counted when the starvation is
     * detected; one per Episode::UNDERFLOW episode.
     *
     * Excludes: silence the mixer outputs because no input is playing,
     * the port being enabled or disabled, any period in which the port
     * is disabled or the mixer is not STARTED, and starvation of an
     * input (INPUT_UNDERFLOW_EPISODES).
     *
     * Used for: counting audible dropouts at an output that the inputs
     * did not cause.
     *
     * How to use: difference two snapshots; pair with
     * UNDERFLOW_DURATION_NS for the mean dropout length.
     *
     * Unit: episodes. Kind: counter. Served by: IAudioOutputPort.
     * Support: mandatory.
     */
    UNDERFLOW_EPISODES = 0,

    /**
     * @brief Total time spent in underflow at the output port.
     *
     * Measures: time from each output-port underflow starting to audio
     * flowing to the consumer again, summed over all episodes and
     * including the elapsed part of an episode still open at the latch.
     *
     * Excludes: as UNDERFLOW_EPISODES.
     *
     * Used for: measuring how long the listener heard nothing at an
     * output.
     *
     * How to use: dropout ratio = delta UNDERFLOW_DURATION_NS / delta
     * timestampNs between two snapshots.
     *
     * Unit: nanoseconds. Kind: counter. Served by: IAudioOutputPort.
     * Support: mandatory.
     */
    UNDERFLOW_DURATION_NS = 1,

    /**
     * @brief Writes refused for lack of buffer space at the output
     * port.
     *
     * Measures: occasions on which the mixer had audio to write to the
     * output port and no buffer space to write it into, counted at each
     * refused write while the port was enabled.
     *
     * Excludes: waits for buffer space that are part of normal pacing,
     * and any period in which the port is disabled.
     *
     * Used for: detecting an output whose consumer is not draining at
     * the rate audio is produced.
     *
     * How to use: difference two snapshots. A run of overflows is
     * reported as an Episode::OVERFLOW episode and counted by
     * OVERFLOW_EPISODES.
     *
     * Unit: overflows. Kind: counter. Served by: IAudioOutputPort.
     * Support: mandatory.
     */
    OVERFLOWS = 2,

    /**
     * @brief Overflow episodes started at the output port.
     *
     * Measures: Episode::OVERFLOW episodes, one per run of OVERFLOWS,
     * counted when the episode starts.
     *
     * Excludes: as OVERFLOWS.
     *
     * Used for: counting separate occasions on which an output fell
     * behind, where OVERFLOWS counts every refused write.
     *
     * How to use: difference two snapshots; delta OVERFLOWS / delta
     * OVERFLOW_EPISODES is the mean run length.
     *
     * Unit: episodes. Kind: counter. Served by: IAudioOutputPort.
     * Support: mandatory.
     */
    OVERFLOW_EPISODES = 3,

    /**
     * @brief Underflows started at a mixer input.
     *
     * Measures: occasions on which the mixer needed audio from an input
     * that was playing and found none queued, counted when the
     * starvation is detected; one per Episode::INPUT_UNDERFLOW episode.
     *
     * Excludes: an input with no source routed (AudioSourceType.NONE in
     * getInputRouting()), before the first audio is queued after routing,
     * a flush or a start, while the source is paused, and after end of
     * stream.
     *
     * Used for: finding the application whose stream could not keep up.
     *
     * How to use: difference two snapshots for one inputIndex; pair with
     * INPUT_UNDERFLOW_DURATION_NS for the mean dropout length.
     *
     * Unit: episodes. Kind: counter. Served by: IAudioMixer, per input.
     * Support: mandatory.
     */
    INPUT_UNDERFLOW_EPISODES = 4,

    /**
     * @brief Total time spent in underflow at a mixer input.
     *
     * Measures: time from each input underflow starting to audio being
     * queued on that input again, summed over all episodes and including
     * the elapsed part of an episode still open at the latch.
     *
     * Excludes: as INPUT_UNDERFLOW_EPISODES.
     *
     * Used for: measuring how long a stream was missing from the mix.
     *
     * How to use: delta INPUT_UNDERFLOW_DURATION_NS / delta timestampNs
     * for one inputIndex.
     *
     * Unit: nanoseconds. Kind: counter. Served by: IAudioMixer, per
     * input. Support: mandatory.
     */
    INPUT_UNDERFLOW_DURATION_NS = 5,

    /**
     * @brief Writes refused for lack of buffer space at a mixer input.
     *
     * Measures: occasions on which the source routed to an input had
     * audio to write and the input had no buffer space for it, counted at
     * each refused write.
     *
     * Excludes: waits for buffer space that are part of normal pacing.
     *
     * Used for: detecting a source that writes faster than the mixer
     * consumes.
     *
     * How to use: difference two snapshots for one inputIndex. A run of
     * overflows is reported as an Episode::INPUT_OVERFLOW episode and
     * counted by INPUT_OVERFLOW_EPISODES.
     *
     * Unit: overflows. Kind: counter. Served by: IAudioMixer, per input.
     * Support: mandatory.
     */
    INPUT_OVERFLOWS = 6,

    /**
     * @brief Overflow episodes started at a mixer input.
     *
     * Measures: Episode::INPUT_OVERFLOW episodes, one per run of
     * INPUT_OVERFLOWS, counted when the episode starts.
     *
     * Excludes: as INPUT_OVERFLOWS.
     *
     * Used for: counting separate occasions on which a source overran
     * its input.
     *
     * How to use: difference two snapshots for one inputIndex.
     *
     * Unit: episodes. Kind: counter. Served by: IAudioMixer, per input.
     * Support: mandatory.
     */
    INPUT_OVERFLOW_EPISODES = 7,
}
