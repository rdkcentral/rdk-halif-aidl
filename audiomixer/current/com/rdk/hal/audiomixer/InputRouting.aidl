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
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package com.rdk.hal.audiomixer;
import com.rdk.hal.audiomixer.AudioSourceType;

/**
 * @brief     Audio source to mixer input routing definition.
 * Specifies which audio source is connected to a mixer input.
 *            The target mixer input is determined by the position in the
 *            InputRouting[] array passed to setInputRouting()/returned by
 *            getInputRouting():
 *            - routing[0] maps mixer input 0
 *            - routing[1] maps mixer input 1
 *            - etc.
 *
 *            This parcelable therefore describes the source side of
 *            the mapping for one mixer input entry, and the weight that
 *            input takes in the mix.
 *            Follows the pattern established by planecontrol::SourcePlaneMapping.
 * @author    Luc Kennedy-Lamb
 * @author    Peter Stieglitz
 * @author    Douglas Adler
 * @author    Gerald Weatherup
 */
@VintfStability
parcelable InputRouting {
    /**
     * The audio source type to route to this mixer input.
     */
    AudioSourceType sourceType;

    /**
     * The instance index of the specified audio source type.
     *
     * For example:
     * - If sourceType is AUDIO_SINK, sourceIndex specifies which sink instance (0, 1, 2...).
     * - If sourceType is HDMI_INPUT, sourceIndex specifies which HDMI input port (0, 1, 2...).
     *
     * Ignored if `sourceType` is `AudioSourceType.NONE`.
     */
    int sourceIndex;

    /**
     * Mix weight of this input: the gain applied to it in the mix.
     *
     * Range: 0.0 to 1.0. 0.0 is silent, 1.0 is unity gain. An input can be
     * routed at 0.0 and raised by a later setInputRouting() call.
     *
     * The mixer keeps the sum of the weighted inputs within full scale
     * (see IAudioMixerController "Mix policy and clipping"); the client
     * does not normalise the weights.
     *
     * A change of weight on an input that stays routed is ramped by the
     * HAL from the current gain to the new one, completing within
     * IAudioMixerController.RAMP_TIME_MS of setInputRouting() returning.
     *
     * Ignored if `sourceType` is `AudioSourceType.NONE`.
     */
    float weight;
}
