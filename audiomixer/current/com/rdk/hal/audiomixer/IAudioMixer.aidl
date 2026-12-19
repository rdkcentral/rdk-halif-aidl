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

import com.rdk.hal.audiomixer.Capabilities;
import com.rdk.hal.audiomixer.Codec;
import com.rdk.hal.audiomixer.IAudioMixerController;
import com.rdk.hal.audiomixer.IAudioMixerEventListener;
import com.rdk.hal.audiomixer.IAudioOutputPort;
import com.rdk.hal.audiomixer.InputRouting;
import com.rdk.hal.audiomixer.Property;
import com.rdk.hal.audiomixer.PropertyValue;
import com.rdk.hal.audiomixer.metrics.Metric;
import com.rdk.hal.audiomixer.metrics.MetricSnapshot;

/**
 * @brief Audio Mixer HAL interface.
 *
 * Exposes all mixer functions for the identified resource,
 * including audio routing, output port enumeration, and audio
 * quality (AQ) processor management. Supports both secure and
 * non-secure audio paths. Each instance represents a single mixer.
 *
 * @author    Luc Kennedy-Lamb
 * @author    Peter Stieglitz
 * @author    Douglas Adler
 * @author    Gerald Weatherup
 */
@VintfStability
interface IAudioMixer {
    /**
     * @brief Mixer resource IDs.
     *
     * MIXER_SYSTEM is always present; additional IDs are vendor/platform defined.
     */
    @Backing(type = "int")
    enum Id {
        /** The system mixer. Always present. */
        MIXER_SYSTEM = 0,
        /** Mixer 1. Vendor/platform defined. */
        MIX1 = 1,
        /** Mixer 2. Vendor/platform defined. */
        MIX2 = 2,
        /** Mixer 3. Vendor/platform defined. */
        MIX3 = 3,
        /** Mixer 4. Vendor/platform defined. */
        MIX4 = 4,
        /** Mixer 5. Vendor/platform defined. */
        MIX5 = 5
    }

    /**
     * @brief Returns the list of audio output port IDs on this mixer.
     *
     * @returns Array of int values representing port IDs.
     */
    int[] getAudioOutputPortIds();

    /**
     * @brief Gets an audio output port interface by ID.
     *
     * Callers should discover valid port identifiers via
     * `getAudioOutputPortIds()` rather than probe-by-ID. Negative or
     * otherwise structurally invalid identifiers raise
     * `EX_ILLEGAL_ARGUMENT`; an identifier that is plausible but not
     * currently mounted on this mixer instance returns `null`.
     *
     * @param[in] id Output port identifier (as int).
     * @returns      IAudioOutputPort interface, or null if no port with the
     *               given ID is mounted on this mixer instance.
     *
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if @c id is negative or
     *            structurally invalid for this platform.
     *
     * @see getAudioOutputPortIds()
     */
    @nullable IAudioOutputPort getAudioOutputPort(in int id);

    /**
     * @brief Gets the capabilities of this mixer instance.
     *
     * Capabilities include secure path, number/types of supported inputs,
     * and supported content types/codecs per input.
     *
     * @returns Capabilities description for the mixer.
     */
    Capabilities getCapabilities();

    /**
     * @brief     Gets a property value from the mixer instance.
     * @param[in] property      The property key (from Property enum).
     * @returns   The current property value.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if property not supported.
     */
    PropertyValue getProperty(in Property property);

    /**
     * @brief Opens this mixer instance for runtime control.
     *
     * If successful, the mixer transitions from CLOSED to OPENING and then READY.
     * The returned controller is used to start/stop/flush and manage mixer runtime behaviour.
     *
     * If `secure` is requested (true) and `Capabilities.supportsSecure` is false, open fails
     * with a null return.
     *
     * If the client that opened the controller crashes, `stop()` and `close()` are implicitly
     * called to perform cleanup.
     *
     * @param[in] secure                  The mixer secure audio path mode.
     * @param[in] audioMixerEventListener Listener for state/error/runtime mixer callbacks.
     * @returns IAudioMixerController interface, or null on internal/open failure.
     * @exception binder::Status EX_ILLEGAL_STATE if mixer is not in CLOSED state.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if parameters are invalid.
     * @exception binder::Status EX_NULL_POINTER if listener is null.
     * @see close()
     */
    @nullable IAudioMixerController open(in boolean secure, in IAudioMixerEventListener audioMixerEventListener);

    /**
     * @brief Closes this mixer instance.
     *
     * The mixer must be in READY state before it can be closed. On success it transitions
     * to CLOSING and then CLOSED.
     *
     * @param[in] audioMixerController Instance returned by open().
     * @returns true on successful close, false for invalid state or unknown controller.
     * @exception binder::Status EX_ILLEGAL_STATE if mixer is not in READY state.
     * @exception binder::Status EX_NULL_POINTER if controller is null.
     * @see open()
     */
    boolean close(in IAudioMixerController audioMixerController);

    /**
     * Registers an audio mixer event listener.
     *
     * An `IAudioMixerEventListener` can only be registered once and will
     * fail on subsequent registration attempts with the same instance.
     * Registration does not require ownership of the mixer controller —
     * observers can attach without holding the IAudioMixerController.
     *
     * @param[in] audioMixerEventListener Listener object for callbacks.
     *
     * @returns boolean
     * @retval true  The event listener was registered.
     * @retval false The event listener is already registered.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_NULL_POINTER for Null object.
     *
     * @see unregisterEventListener()
     * @see IAudioMixerEventListener
     */
    boolean registerEventListener(in IAudioMixerEventListener audioMixerEventListener);

    /**
     * Unregisters an audio mixer event listener.
     *
     * @param[in] audioMixerEventListener Listener object for callbacks.
     *
     * @returns boolean
     * @retval true  The event listener was unregistered.
     * @retval false The event listener was not found registered.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_NULL_POINTER for Null object.
     *
     * @see registerEventListener()
     */
    boolean unregisterEventListener(in IAudioMixerEventListener audioMixerEventListener);

    /**
     * @brief Gets the list of currently active source codecs being mixed.
     *
     * Useful for clients to discover what input formats are currently processed
     * by the mixer for debugging, display, or selection logic.
     *
     * The length and order of the returned array correspond to the current
     * active mixer inputs; each entry matches the input at the same index
     * as returned by capability or enumeration APIs.
     *
     * Callable independent of open()/close(), like `getCapabilities()` —
     * does not require holding the IAudioMixerController and does not gate
     * on the mixer lifecycle state.
     *
     * @returns List of codecs for active sources.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     * @see IAudioMixer.getCapabilities()
     * @see Codec
     */
    Codec[] getCurrentSourceCodecs();

    /**
     * @brief     Gets the current audio source routing for all mixer inputs.
     *
     *            Returns an array with one element for each mixer input (as
     *            declared in `Capabilities.inputs`). If a mixer input has no
     *            source connected, `AudioSourceType.NONE` is indicated.
     *
     *            Callable independent of open()/close(), like
     *            `getCapabilities()` — does not require holding the
     *            IAudioMixerController and does not gate on the mixer
     *            lifecycle state.
     *
     * @returns   Array of audio source to mixer tree input routing
     *            configurations.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     * @see       IAudioMixer.getCapabilities()
     * @see       IAudioMixerController.setInputRouting()
     */
    InputRouting[] getInputRouting();

    /**
     * Reads the per-input metrics, latched at one instant.
     *
     * Serves the INPUT_* members of Metric, one entry per member for each
     * mixer input, with MetricValue.inputIndex naming the input. The output
     * port members are read from each port with IAudioOutputPort.getMetrics().
     *
     * Callable in any state, without holding the IAudioMixerController. Each
     * input's figures are kept from the service initialising, whatever source
     * is routed to it. Counters only rise and no call resets them. A figure for
     * a session or an interval is the difference of two snapshots for the same
     * inputIndex, and a rate is that difference divided by the difference of
     * their timestampNs. A counter lower than in an earlier snapshot means the
     * service restarted; the later snapshot is then the new baseline.
     *
     * @param[in] metrics    The metrics wanted. An empty array asks for every
     * per-input metric the product supports.
     *
     * @returns The latch time and, for each mixer input, one entry per
     * requested metric that is supported and has a value. A metric that is
     * not supported, is not a per-input member, or has no value at present, is
     * left out; it is not an error.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     * @see Metric, Capabilities.supportedMetrics
     */
    MetricSnapshot getMetrics(in Metric[] metrics);
}
