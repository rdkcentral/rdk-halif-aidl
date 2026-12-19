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

import com.rdk.hal.audiomixer.ContentType;

/**
 * @brief Audio Mixer Input Capability Definition.
 *
 * Describes one mixer input. Every mixer input takes PCM: decoding happens
 * upstream of the mixer, in the Audio Decoder, and mixing many PCM streams
 * into one is the job of a middleware PCM pre-mixer, not of the mixer.
 *
 * Usage workflow:
 * 1. Call IAudioMixer.getCapabilities() to retrieve Capabilities.inputs[] array
 * 2. Examine each inputs[i] to find a mixer input that supports your content type
 * 3. Use the array index i in InputRouting to connect your audio source to that mixer input
 *
 * @author    Luc Kennedy-Lamb
 * @author    Peter Stieglitz
 * @author    Douglas Adler
 * @author    Gerald Weatherup
 */
@VintfStability
parcelable MixerInput {
    /**
     * @brief List of content types this input supports.
     */
    ContentType[] supportedContentTypes;

    /**
     * @brief Human-readable name for this audio mixer input.
     * May be null if not set by the platform.
     *          Examples: "main", "assoc", "pcm1", "pcm2", "aux".
     *          Although optional, this field aids debugging, logging, and platform introspection.
     */
    @nullable @utf8InCpp String name;
}
