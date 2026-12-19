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

/**
 * @brief    Audio Mixer properties used in property get/set functions.
 *           All properties can be read in any state unless otherwise noted.
 *
 *           Mute and volume are output port properties
 *           (OutputPortProperty.MUTE, OutputPortProperty.VOLUME), not mixer
 *           properties. The balance between inputs is the weight in each
 *           InputRouting entry.
 * @author   Luc Kennedy-Lamb
 * @author   Peter Stieglitz
 * @author   Douglas Adler
 */
@VintfStability
@Backing(type = "int")
enum Property {
    /**
     * Current latency of the mixer in milliseconds.
     *
     * Type: Integer
     * Access: Read-only.
     */
    LATENCY_MS = 0,

    /**
     * Enables or disables debug tap output for audio analysis.
     *
     * Type: Boolean
     * Access: Read-write.
     * Writeable in states: READY
     */
    DEBUG_TAP_ENABLED = 1
}
