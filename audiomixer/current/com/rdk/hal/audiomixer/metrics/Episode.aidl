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
 * @brief Episodes the audio mixer reports.
 *
 * An episode is something with a start and an end. Each is reported once
 * when it starts and once when it ends; nothing is raised per occurrence.
 * Per-occurrence figures are read with getMetrics().
 *
 * - INPUT_UNDERFLOW and INPUT_OVERFLOW concern one mixer input. They are
 *   raised by IAudioMixerEventListener.onMetricEpisodeStarted() and
 *   onMetricEpisodeResolved(), and name the input in inputIndex. An input
 *   episode still open ends when the input's routing changes and when the
 *   mixer is stopped or flushed (IAudioMixerController.stop() and
 *   flush()).
 * - UNDERFLOW and OVERFLOW concern one output port. They are raised by
 *   IAudioOutputPortListener.onMetricEpisodeStarted() and
 *   onMetricEpisodeResolved(), with inputIndex -1. An output-port episode
 *   still open ends when the port is disabled (OutputPortProperty::ENABLED
 *   set false) and when the mixer is stopped or flushed. Closing the port's
 *   controller alone does not end it.
 *
 * The mixer carries no presentation time, so the episode parcelables have
 * no presentationTimeNs. A product raises an episode where it supports the
 * metric named on the member. Values are append-only: a member is never
 * renumbered or reused.
 */
@VintfStability
@Backing(type = "int")
enum Episode {
    /**
     * @brief An underflow: an output port's consumer starved.
     *
     * Starts when the consumer of the output port needs audio and finds
     * none, under the conditions of Metric::UNDERFLOW_EPISODES, and ends
     * when audio flows to it again, or earlier when no input is playing,
     * the port is disabled, or the mixer is stopped or flushed. Each
     * episode adds one to Metric::UNDERFLOW_EPISODES.
     *
     * durationNs runs from the started event to the resolved event;
     * occurrences is not used and is 0.
     *
     * Support: mandatory.
     */
    UNDERFLOW = 0,

    /**
     * @brief A run of writes to an output port refused for lack of
     * buffer space.
     *
     * Covers overflows counted by Metric::OVERFLOWS. The episode starts
     * at the first overflow when no such episode is open and ends when 1
     * second has passed without another. Each episode adds one to
     * Metric::OVERFLOW_EPISODES.
     *
     * durationNs runs from the first overflow to the last; occurrences
     * is the overflows.
     *
     * Support: mandatory.
     */
    OVERFLOW = 1,

    /**
     * @brief An underflow at a mixer input: its source did not keep up.
     *
     * Starts when the mixer needs audio from the input and finds none,
     * under the conditions of Metric::INPUT_UNDERFLOW_EPISODES, and ends
     * when audio is queued on the input again, or earlier when the source
     * pauses, reaches end of stream, its routing changes, or the mixer is
     * stopped or flushed. Starvation after playback resumes is a new
     * episode. Each episode adds one to Metric::INPUT_UNDERFLOW_EPISODES
     * for that input.
     *
     * durationNs runs from the started event to the resolved event;
     * occurrences is not used and is 0.
     *
     * Support: mandatory.
     */
    INPUT_UNDERFLOW = 2,

    /**
     * @brief A run of writes to a mixer input refused for lack of buffer
     * space.
     *
     * Covers overflows counted by Metric::INPUT_OVERFLOWS for that input.
     * The episode starts at the first overflow when no such episode is
     * open and ends when 1 second has passed without another. Each
     * episode adds one to Metric::INPUT_OVERFLOW_EPISODES for that input.
     *
     * durationNs runs from the first overflow to the last; occurrences
     * is the overflows.
     *
     * Support: mandatory.
     */
    INPUT_OVERFLOW = 3,
}
