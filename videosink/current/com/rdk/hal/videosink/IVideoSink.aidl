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
import com.rdk.hal.videosink.Capabilities;
import com.rdk.hal.videosink.IVideoSinkController;
import com.rdk.hal.videosink.IVideoSinkControllerListener;
import com.rdk.hal.videosink.IVideoSinkEventListener;
import com.rdk.hal.videosink.Property;
import com.rdk.hal.videosink.PropertyValue;
import com.rdk.hal.videosink.State;
import com.rdk.hal.videosink.metrics.Metric;
import com.rdk.hal.videosink.metrics.MetricSnapshot;

/**
 *  @brief     Video Sink HAL interface.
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
interface IVideoSink {
    /** Video Sink resource ID type */
    @VintfStability
    parcelable Id {
        /** The undefined ID value. */
        const int UNDEFINED = -1;

        /** The actual resource ID */
        int value;
    }

    /**
     * Gets the capabilities for this Video Sink.
     *
     * This function can be called at any time and is not dependant on any Video Sink state.
     * The returned value is not allowed to change between calls.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     * @returns Capabilities parcelable.
     *
     */
    Capabilities getCapabilities();

    /**
     * Gets a property.
     *
     * @param[in] property              The key of a property from the Property enum.
     *
     * @returns PropertyValue or null if the property key is unknown.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_ILLEGAL_ARGUMENT for invalid property value.
     *
     *
     * @see setProperty()
     */
    @nullable PropertyValue getProperty(in Property property);

    /**
     * Gets the current Video Sink state.
     *
     * @returns State enum value.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     *
     *
     * @see IVideoSinkListener.onStateChanged().
     */
    State getState();

    /**
     * Opens the Video Sink.
     *
     * If successful the Video Sink transitions to an OPENING state and then a READY state.
     *
     * If the client that opened the `IVideoSinkController` crashes,
     * then the `IVideoSinkController` has `stop()` and `close()` implicitly called to perform clean up.
     *
     * @param[in] videoSinkControllerListener       Callback listener for controller events.
     *
     * @returns IVideoSinkController or null on error.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     * @exception binder::Status::Exception::EX_ILLEGAL_STATE If the resource is not in the CLOSED state.
     * @exception binder::Status::Exception::EX_NULL_POINTER for Null object.
     *
     * @pre The resource must be in State::CLOSED.
     *
     * @see close(), IVideoSinkController.start()
     */
    @nullable IVideoSinkController open(in IVideoSinkControllerListener videoSinkControllerListener);

    /**
     * Closes the Video Sink.
     *
     * The Video Sink must be in a `READY` state before it can be closed.
     * If successful the Video Sink transitions to a `CLOSING` state and then a `CLOSED` state.
     *
     * @param[in] videoSinkController     Instance of the IVideoSinkController.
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
     * @see open()
     */
    boolean close(in IVideoSinkController videoSinkController);

    /**
     * Registers a Video Sink event listener.
     *
     * An `IVideoSinkEventListener` can only be registered once and will fail on subsequent
     * registration attempts.
     *
     * @param[in] videoSinkEventListener	    Listener object for callbacks.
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
    boolean registerEventListener(in IVideoSinkEventListener videoSinkEventListener);

    /**
     * Unregisters a Video Sink event listener.
     *
     * @param[in] videoSinkEventListener	    Listener object for callbacks.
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
    boolean unregisterEventListener(in IVideoSinkEventListener videoSinkEventListener);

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
