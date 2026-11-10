/*
 * If not stated otherwise in this file or this component's LICENSE file the
 * following copyright and licenses apply:
 *
 * Copyright 2024 RDK Management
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
package com.rdk.hal.audiosink;
import com.rdk.hal.audiosink.ErrorCode;
import com.rdk.hal.audiosink.FrameDropEvent;
import com.rdk.hal.audiosink.GapResolvedEvent;
import com.rdk.hal.audiosink.GapStartedEvent;
import com.rdk.hal.audiosink.State;
import com.rdk.hal.audiosink.UnderflowResolvedEvent;
import com.rdk.hal.audiosink.UnderflowStartedEvent;

/**
 *  @brief     Callbacks listener interface from audio sink.
 *  @author    Luc Kennedy-Lamb
 *  @author    Peter Stieglitz
 *  @author    Douglas Adler
 */

@VintfStability
oneway interface IAudioSinkEventListener {
    /**
     * Callback when the sink has transitioned to a new state.
     *
     * @param[in] oldState	            The state transitioned from.
     * @param[in] newState              The new state transitioned to.
     */
    void onStateChanged(in State oldState, in State newState);

    /**
     * Callback when the first audio frame has started to be mixed.
     *
     * The behaviour is the same for tunnelled and non-tunnelled audio.
     * This occurs on the first audio frame in the session or after a flush() call.
     * Mixing requires a routed mixer input, so for a sink running with no
     * mixer input routed this reports the first frame mixed once a mixer
     * input becomes routed.
     * The frame may not immediately be heard due to the audio pipeline output latency.
     *
     * @param[in] nsPresentationTime	The presentation time of the audio frame in nanoseconds.
     */
    void onFirstFrameRendered(in long nsPresentationTime);

    /**
     * Callback when consumption of the session's final queued audio frame
     * has completed on the attached clock.
     *
     * The behaviour is the same for tunnelled and non-tunnelled audio.
     * This occurs once consumption of the last queued frame in the session
     * completes on the attached clock, whether or not a mixer input is
     * routed. With a mixer input routed, the audio may not immediately be
     * heard due to audio mixer and output latencies.
     *
     * @param[in] nsPresentationTime	The presentation time of the final audio frame in nanoseconds, or
     * `IAudioSinkController.UNDEFINED_TIME` if no frames were queued.
     */
    void onEndOfStream(in long nsPresentationTime);

    /**
     * Callback to indicate a audio frame buffer underflow condition.
     *
     * This occurs if the frame queue is empty at the AV sync clock based presentation time.
     * The callback occurs only once when the queue becomes empty.
     * The onAudioResumed() callback informs the client when video playback restarts,
     * which allows the onAudioUnderflow() to occur again.
     */
    void onAudioUnderflow();

    /**
     * Callback to indicate that audio has resumed after an audio underflow event.
     *
     * The onAudioUnderflow() can occur again after onAudioResumed() has been called.
     *
     * @param[in] nsPresentationTime	The presentation time of the audio frame in nanoseconds.
     */
    void onAudioResumed(in long nsPresentationTime);

    /**
     * Callback when a requested flush() operation has completed.
     */
    void onFlushComplete();

    /**
     * Raised once per frame counted by Metric::FRAMES_DROPPED.
     *
     * @param[in] event    What happened and when.
     *
     * @see FrameDropEvent
     */
    void onFrameDropEvent(in FrameDropEvent event);

    /**
     * Raised once when an audio gap starts; onGapResolved() follows when audio
     * plays again.
     *
     * @param[in] event    What happened and when.
     *
     * @see GapStartedEvent
     */
    void onGapStarted(in GapStartedEvent event);

    /**
     * Raised once when the gap reported by onGapStarted() ends.
     *
     * @param[in] event    What happened and when.
     *
     * @see GapResolvedEvent
     */
    void onGapResolved(in GapResolvedEvent event);

    /**
     * Raised once when an underflow starts, with onAudioUnderflow();
     * onUnderflowResolved() follows when playback resumes.
     *
     * @param[in] event    What happened and when.
     *
     * @see UnderflowStartedEvent
     */
    void onUnderflowStarted(in UnderflowStartedEvent event);

    /**
     * Raised once when the underflow reported by onUnderflowStarted() ends,
     * with onAudioResumed().
     *
     * @param[in] event    What happened and when.
     *
     * @see UnderflowResolvedEvent
     */
    void onUnderflowResolved(in UnderflowResolvedEvent event);
}
