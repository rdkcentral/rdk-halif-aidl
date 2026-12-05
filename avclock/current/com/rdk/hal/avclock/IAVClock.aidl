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
package com.rdk.hal.avclock;
import com.rdk.hal.avclock.Capabilities;
import com.rdk.hal.avclock.IAVClockController;
import com.rdk.hal.avclock.IAVClockControllerListener;
import com.rdk.hal.avclock.IAVClockEventListener;
import com.rdk.hal.avclock.Property;
import com.rdk.hal.avclock.PropertyValue;
import com.rdk.hal.avclock.State;
import com.rdk.hal.avclock.metrics.Metric;
import com.rdk.hal.avclock.metrics.MetricSnapshot;

/**
 *  @brief     AV Clock HAL interface.
 *  @author    Luc Kennedy-Lamb
 *  @author    Peter Stieglitz
 *  @author    Douglas Adler
 *
 *  <h3>Exception Handling</h3>
 *  Unless otherwise specified, this interface follows standard Android Binder semantics:
 *  - <b>Success</b>: The method returns `binder::Status::Exception::EX_NONE` and all output parameters/return values
 * are valid.
 *  - <b>Failure (Exception)</b>: The method returns a service-specific exception (e.g., `EX_SERVICE_SPECIFIC`,
 * `EX_ILLEGAL_ARGUMENT`). In this case, output parameters and return values contain undefined (garbage) memory and must
 * not be used. The caller must ignore any output variables.
 */

@VintfStability
interface IAVClock {
    /** Used to indicate that a clock value is invalid and should not be used **/
    const long UNDEFINED_TIME = -1L;

    /** AV Clock resource ID type */
    @VintfStability
    parcelable Id {
        /** The undefined ID value. */
        const int UNDEFINED = -1;

        /** The actual resource ID */
        int value;
    }

    /**
     * Gets the capabilities for this AV Clock.
     *
     * This function can be called at any time and is not dependant on any AV Clock state.
     * The returned value is not allowed to change between calls.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     * @returns Capabilities parcelable.
     *
     */
    Capabilities getCapabilities();

    /**
     * Gets the current AV Clock state.
     *
     * @returns State enum value.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     *
     * @see IAVClockEventListener.onStateChanged(),  IAVClockControllerListener.onStateChanged().
     */
    State getState();

    /**
     * Gets a property.
     *
     * Read-only property accessor. Stays on `IAVClock` (not the controller)
     * so callers can discover identity properties such as `RESOURCE_ID`
     * before opening the clock — read access does not mutate state and
     * does not require holding the single-writer controller handle.
     *
     * @param[in] property              The key of a property from the Property enum.
     *
     * @returns PropertyValue holding the current value, or null if the
     *          property key is not supported by this AV Clock instance.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     *
     * @see IAVClockController.setProperty()
     */
    @nullable PropertyValue getProperty(in Property property);

    /**
     * Opens the AV Clock.
     *
     * While the AV Clock is in the `OPENING` state, these defaults are set on the AV Clock:
     *  - Mode is set to `ClockMode::AUTO`
     *  - Playback rate is set to 1.0
     *
     * Sink association is owned by the sinks, not the AV Clock: clients call
     * `attachClock()` / `detachClock()` / `getClock()` on the audio and video
     * sink controllers (`IAudioSinkController`, `IVideoSinkController`),
     * passing this clock's `IAVClock.Id`. The AV Clock holds no sink state.
     *
     * If successful the AV Clock transitions to the `OPENING` state and then to the `READY` state.
     * If an internal error occurs, the AV Clock transitions to the `OPENING` state and then back to the `CLOSED` state
     * with a null interface returned.
     *
     * If the client that opened the `IAVClockController` crashes,
     * then the `IAVClockController` has `stop()` and `close()` implicitly called to perform clean up.
     *
     * @param[in] avClockControllerListener		    Listener object for controller callbacks.
     *
     * @returns IAVClockController interface or null on internal error.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE If the resource is not in the CLOSED state.
     * @exception binder::Status::Exception::EX_ILLEGAL_ARGUMENT for invalid parameters.
     * @exception binder::Status::Exception::EX_NULL_POINTER for Null object.
     *
     *
     * @pre AV Clock is in State::CLOSED state.
     *
     * @see close(), IAVClockController
     */
    @nullable IAVClockController open(in IAVClockControllerListener avClockControllerListener);

    /**
     * Closes the AV Clock.
     *
     * The AV Clock must be in a `READY` state before it can be closed.
     * If successful the AV Clock transitions to the `CLOSING` state and then to the `CLOSED` state.
     * `onStateChanged(CLOSING, CLOSED)` will be the last notification received on the `IAVClockControllerListener`.
     *
     * @param[in] avClockController     Instance of IAVClockController.
     *
     * @return boolean
     * @retval true     Successfully closed.
     * @retval false    Invalid state or unrecognised parameter.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE If instance is not in OPENED State.
     * @exception binder::Status::Exception::EX_NULL_POINTER for Null object.
     *
     *
     * @pre AV Clock has been successfully opened and is in the State::READY state.
     *
     * @see open(), IAVClockController
     */
    boolean close(in IAVClockController avClockController);

    /**
     * Registers an AV Clock event listener.
     *
     * An `IAVClockEventListener` can only be registered once and will fail on subsequent
     * registration attempts.
     *
     * @param[in] avClockEventListener	    Listener object for event callbacks.
     *
     * @return boolean
     * @retval true     The event listener was registered.
     * @retval false    The event listener is already registered.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_NULL_POINTER for Null object.
     *
     *
     * @see unregisterEventListener()
     */
    boolean registerEventListener(in IAVClockEventListener avClockEventListener);

    /**
     * Unregisters an AV Clock event listener.
     *
     * @param[in] avClockEventListener	    Listener object for event callbacks.
     *
     * @return boolean
     * @retval true     The event listener was unregistered.
     * @retval false    The event listener was not found registered.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_NULL_POINTER for Null object.
     *
     *
     * @see registerEventListener()
     */
    boolean unregisterEventListener(in IAVClockEventListener avClockEventListener);

    /**
     * Reads metrics, latched at one instant.
     *
     * Callable in any state. The values returned are those of this resource
     * instance since the service initialised.
     *
     * Counters only rise and no call resets them. A figure for a session or an
     * interval is the difference of two snapshots, and a rate is that
     * difference divided by the difference of their timestampNs. A counter
     * lower than in an earlier snapshot means the service restarted; the later
     * snapshot is then the new baseline.
     *
     * @param[in] metrics    The metrics wanted. An empty array asks for every
     * metric the product supports.
     *
     * @returns The latch time and one entry per requested metric that is
     * supported and has a value. A metric that is not supported, or has no
     * value at present, is left out; it is not an error.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     * @see Metric, getMetric()
     */
    MetricSnapshot getMetrics(in Metric[] metrics);

    /**
     * Reads one metric.
     *
     * Callable in any state. Use getMetrics() where two figures are to be
     * compared, or a rate taken, since this call returns no latch time.
     *
     * @param[in] metric    The metric wanted.
     *
     * @returns The value, in the unit documented on the Metric member.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     * @exception binder::Status::Exception::EX_UNSUPPORTED_OPERATION if the
     * product does not support the metric.
     *
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE if the metric is
     * supported but has no value at present.
     *
     * @see Metric, getMetrics()
     */
    long getMetric(in Metric metric);
}
