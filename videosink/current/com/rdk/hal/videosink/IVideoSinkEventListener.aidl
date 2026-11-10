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
package com.rdk.hal.videosink;
import com.rdk.hal.videosink.FrameDropEvent;
import com.rdk.hal.videosink.FrameRepeatResolvedEvent;
import com.rdk.hal.videosink.FrameRepeatStartedEvent;
import com.rdk.hal.videosink.State;
import com.rdk.hal.videosink.UnderflowResolvedEvent;
import com.rdk.hal.videosink.UnderflowStartedEvent;

/**
 *  @brief     Callbacks event listener interface for Video Sink.
 *  @author    Luc Kennedy-Lamb
 *  @author    Peter Stieglitz
 *  @author    Douglas Adler
 */

@VintfStability
oneway interface IVideoSinkEventListener {
    /**
     * Callback when the first video frame has been rendered.
     *
     * The behaviour is the same for tunnelled and non-tunnelled video operating modes.
     * This occurs on the first frame rendered after an `open()` or `flush()` call.
     * The frame may not immediately be visible due to video pipeline and compositor functions.
     * The associated plane `Capabilities.vsyncDisplayLatency` indicates the expected time between
     * this callback and actual display.
     *
     * Rendering requires a mapped video plane, so for a sink running with no
     * plane mapped this reports the first frame rendered once a plane becomes
     * mapped.
     *
     * @param[in] nsPresentationTime    The presentation time of the frame.
     */
    void onFirstFrameRendered(in long nsPresentationTime);

    /**
     * Callback when the presentation time of the session's final queued frame
     * has passed on the attached clock.
     *
     * The behaviour is the same for tunnelled and non-tunnelled video operating modes.
     * This occurs once the presentation time of the last queued frame in the
     * session has passed on the attached clock. It is keyed on that
     * presentation time rather than on rendering, so it fires whether or not a
     * video plane is mapped.
     * The frame may not immediately be visible due to video pipeline and compositor functions.
     * With a plane mapped, the associated plane `Capabilities.vsyncDisplayLatency`
     * indicates the expected time between this callback and actual display.
     *
     * @param[in] nsPresentationTime    The presentation time of the final video frame,
     *                                  or `IVideoSinkController.UNDEFINED_TIME` if no frames were queued.
     */
    void onEndOfStream(in long nsPresentationTime);

    /**
     * Callback to indicate a video frame buffer underflow condition.
     *
     * This occurs if the frame queue is empty at the next expected AV Clock based
     * presentation time for a video frame.
     * The callback occurs only once when the queue becomes empty.
     * The `onVideoResumed()` callback informs the client when video playback restarts,
     * which allows the `onVideoUnderflow()` to occur again.
     *
     * Underflow detection follows frame consumption, which the attached clock
     * gates, so this pair of callbacks applies whether or not a video plane is
     * mapped.
     *
     * @see onVideoResumed()
     */
    void onVideoUnderflow();

    /**
     * Callback to indicate that video has resumed presentation after a video underflow event.
     *
     * The `onVideoUnderflow()` can occur again after `onVideoResumed()` has been called.
     *
     * @see onVideoUnderflow()
     */
    void onVideoResumed();

    /**
     * Callback when a requested `flush()` operation has completed.
     *
     * @see IVideoSinkController.flush()
     */
    void onFlushComplete();

    /**
     * Callback when the Video Sink has transitioned to a new state.
     *
     * @param[in] oldState	The state that the sink has transitioned from.
     * @param[in] newState  The new state that the sink has transitioned to.
     */
    void onStateChanged(in State oldState, in State newState);

    /**
     * Raised once per frame counted by Metric::FRAMES_DROPPED.
     *
     * @param[in] event    What happened and when.
     *
     * @see FrameDropEvent
     */
    void onFrameDropEvent(in FrameDropEvent event);

    /**
     * Raised once when a run of repeated frames starts; onFrameRepeatResolved()
     * follows when a new frame is presented.
     *
     * @param[in] event    What happened and when.
     *
     * @see FrameRepeatStartedEvent
     */
    void onFrameRepeatStarted(in FrameRepeatStartedEvent event);

    /**
     * Raised once when the run reported by onFrameRepeatStarted() ends.
     *
     * @param[in] event    What happened and when.
     *
     * @see FrameRepeatResolvedEvent
     */
    void onFrameRepeatResolved(in FrameRepeatResolvedEvent event);

    /**
     * Raised once when an underflow starts, with onVideoUnderflow();
     * onUnderflowResolved() follows when presentation resumes.
     *
     * @param[in] event    What happened and when.
     *
     * @see UnderflowStartedEvent
     */
    void onUnderflowStarted(in UnderflowStartedEvent event);

    /**
     * Raised once when the underflow reported by onUnderflowStarted() ends,
     * with onVideoResumed().
     *
     * @param[in] event    What happened and when.
     *
     * @see UnderflowResolvedEvent
     */
    void onUnderflowResolved(in UnderflowResolvedEvent event);
}
