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

import com.rdk.hal.audiomixer.InputRouting;
import com.rdk.hal.audiomixer.Property;
import com.rdk.hal.audiomixer.PropertyValue;

/**
 * @brief     Audio Mixer Controller HAL interface.
 * Provides stateful and runtime control over a specific platform audio mixer resource.
 *            This includes lifecycle management (start/stop), flushing, signalling end-of-stream,
 *            routing configuration, and property configuration. Intended for use by the
 *            middleware audio server and platform integrators.
 *
 *            <h3>Mix policy and clipping</h3>
 *            The mixer guarantees the output signal will not clip. When the sum of active
 *            input contributions (mix weight × input signal level) would exceed full
 *            scale, the HAL applies headroom management — typically a soft limiter on the
 *            master mix bus or master attenuation. The exact mechanism is a vendor
 *            implementation detail; what is guaranteed is that the output stays within
 *            full scale.
 *
 *            The mix weights set in InputRouting are the gains the client requests. The
 *            HAL handles the math to keep the output safe; clients do not compute their
 *            own normalisation budget.
 *
 *            <h3>Ramping</h3>
 *            The HAL ramps every gain change the client makes: a change of mix weight
 *            through setInputRouting(), and a change of OutputPortProperty.VOLUME or
 *            OutputPortProperty.MUTE on an output port. The ramp starts when the call
 *            returns and reaches the new gain within RAMP_TIME_MS. Its curve is the
 *            vendor's choice; it is monotonic and free of audible clicks.
 *
 *            <h3>Mixer inputs</h3>
 *            Mixer inputs take PCM only. Which sources feed which inputs is decided by
 *            one middleware audio presentation manager, which holds this controller and
 *            makes every routing change as one atomic setInputRouting() call.
 * @author    Luc Kennedy-Lamb
 * @author    Peter Stieglitz
 * @author    Douglas Adler
 * @author    Gerald Weatherup
 */
@VintfStability
interface IAudioMixerController {
    /**
     * @brief Time within which the HAL completes a gain ramp, in milliseconds.
     *
     * Applies to a change of InputRouting.weight and to a change of
     * OutputPortProperty.VOLUME or OutputPortProperty.MUTE. Measured from
     * the return of the call that made the change to the output reaching
     * the new gain.
     *
     * TODO: 250 ms is a placeholder for review; the value is not agreed.
     */
    const int RAMP_TIME_MS = 250;

    /**
     * @brief     Sets the audio source routing and mix weight of every input on this mixer instance.
     *            Configures all [source -> mixer input] mappings in one call. This enables
     *            operations such as switching between audio sinks, routing HDMI input audio,
     *            or connecting application audio to mixer inputs.
     *
     *            The target mixer input is defined by the array position:
     *            - routing[0] configures mixer input 0
     *            - routing[1] configures mixer input 1
     *            - etc.
     *
     *            Each InputRouting element specifies sourceType, sourceIndex and weight for
     *            that input. An element replaces whatever was routed to that input before.
     *            To disconnect a source from a mixer input, set `sourceType` to
     *            `AudioSourceType.NONE`.
     *
     *            <b>Atomic:</b> the call applies every element or none. When it returns
     *            false or throws, the routing and weights in place before the call are
     *            unchanged.
     *
     *            <b>Callable states:</b> any state in which the client holds this
     *            controller, including READY and STARTED.
     *
     *            <b>Drain rule:</b> after this method has returned, an input that has been
     *            unrouted delivers no more audio data into the mixer. Audio already in the
     *            mixer continues through the audio pipeline to the output ports; the HAL
     *            does not flush or mute it.
     *
     *            <b>Weights:</b> a change of weight on an input that keeps its source is
     *            ramped, completing within RAMP_TIME_MS. A newly routed input starts at the
     *            weight in its element.
     *
     *            Validation:
     *            - If a source type other than AudioSourceType.NONE appears more than once
     *              with the same source index in the routing array, the call returns false.
     *              Entries with AudioSourceType.NONE never conflict, so several inputs can
     *              be disconnected in one call.
     *
     * @param[in] routing   Array of audio source to mixer input routing configurations.
     * @returns   Success status.
     * @retval true     All routing mappings were applied.
     * @retval false    One or more routing configurations conflicted; nothing was applied.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if the routing array contains invalid
     *            values, including a weight outside [0.0, 1.0].
     * @see       IAudioMixer.getInputRouting()
     */
    boolean setInputRouting(in InputRouting[] routing);

    /**
     * @brief     Sets a property on the controlled mixer instance.
     *
     *            The property must be writable in the current mixer state.
     *            Property writability is documented per-key in Property.aidl.
     *
     * @param[in] property      The property key (from Property enum).
     * @param[in] propertyValue The value to set (PropertyValue union; active
     *                          union field must match the property type).
     *
     * @returns   true on successful write; false if the property is not
     *            supported on this mixer or the value is rejected (e.g.
     *            out of range for the property).
     *
     * @retval    true   The property was written and is now in effect.
     * @retval    false  The property is unsupported on this mixer instance
     *                   or the value was rejected; mixer state is unchanged.
     *
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if @c property is unknown
     *            or the PropertyValue union's active field does not match
     *            the property's declared type.
     * @exception binder::Status EX_ILLEGAL_STATE if the mixer is not in a
     *            state that permits writing this property.
     *
     * @see       IAudioMixer.getProperty()
     * @see       Property
     * @see       PropertyValue
     */
    boolean setProperty(in Property property, in PropertyValue propertyValue);

    /**
     * @brief     Starts audio mixing for this mixer instance.
     * The mixer transitions to the STARTED state and processes configured audio inputs and outputs.
     * @exception binder::Status EX_ILLEGAL_STATE if already started or not ready.
     * @pre       The mixer must be in READY state.
     * @see       stop(), flush()
     */
    void start();

    /**
     * @brief     Stops audio mixing for this mixer instance.
     * The mixer transitions through STOPPING to READY state, ceasing output and freeing any buffered resources.
     * @exception binder::Status EX_ILLEGAL_STATE if not started.
     * @pre       The mixer must be in STARTED state.
     * @see       start(), flush()
     */
    void stop();

    /**
     * @brief     Flushes the mixer, discarding all buffered audio data.
     * @param[in] reset   When true, resets internal state to READY; when false, retains configuration but flushes data.
     * @exception binder::Status EX_ILLEGAL_STATE if not started.
     * @pre       The mixer must be in STARTED state.
     */
    void flush(in boolean reset);

    /**
     * @brief     Signals a stream discontinuity in the mixer pipeline.
     * Used when a break or change in input PTS or format occurs, such as switching sources or seeking.
     * @exception binder::Status EX_ILLEGAL_STATE if not started.
     * @pre       The mixer must be in STARTED state.
     */
    void signalDiscontinuity();

    /**
     * @brief     Signals end-of-stream for all active mixer inputs.
     * After all buffered frames are processed, the mixer drains remaining data
     *            and transitions through STOPPING to READY state.
     *            Named `signalEndOfStream()` for consistency with the decoder
     *            and sink controllers.
     * @exception binder::Status EX_ILLEGAL_STATE if not started.
     * @pre       The mixer must be in STARTED state.
     */
    void signalEndOfStream();
}
