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
package com.rdk.hal.hdmicec;
import com.rdk.hal.PropertyValue;
import com.rdk.hal.hdmicec.Capabilities;
import com.rdk.hal.hdmicec.IHdmiCecController;
import com.rdk.hal.hdmicec.IHdmiCecEventListener;
import com.rdk.hal.hdmicec.Property;
import com.rdk.hal.hdmicec.PropertyValue;
import com.rdk.hal.hdmicec.State;
import com.rdk.hal.hdmicec.metrics.Metric;
import com.rdk.hal.hdmicec.metrics.MetricSnapshot;

/**
 *  @brief     HDMI CEC HAL interface.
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
interface IHdmiCec {
    /** The service name to publish. To be returned by getServiceName() in the derived class. */
    const @utf8InCpp String serviceName = "HdmiCec";

    /**
     * @brief Gets the current state of the HDMI CEC interface.
     *
     * The HDMI CEC follows the standard HAL-E AV Session State Management.
     * Only CLOSED and STARTED are reported.
     *
     * @returns State enum value.
     *
     *
     * @see IHdmiCecEventListener.onStateChanged().
     */
    State getState();

    /**
     * @brief Gets a property.
     *
     * @param[in] property              The key of a property from the Property enum.
     *
     * @returns PropertyValue or null if the property key is unknown.
     *
     *
     * @see setProperty()
     */
    @nullable PropertyValue getProperty(in Property property);

    /**
     * @brief Gets the logical addresses currently added for filtering.
     *
     * Returns every address added with IHdmiCecController.addLogicalAddresses() and not since removed.
     * Any client can call it, with or without the controller. The broadcast address 0xF is always
     * implied as being filtered as a logical address and not returned in this array.
     *
     * @returns int[] - an array of addresses. The size of the array will be zero if no additional addresses have been
     *     added.
     *
     *
     * @see IHdmiCecController.addLogicalAddresses(), IHdmiCecController.removeLogicalAddresses(),
     *      Property::MAX_LOGICAL_ADDRESSES
     */
    int[] getLogicalAddresses();

    /**
     * @brief Opens the HDMI CEC interface for control.
     *
     * If successful the HDMI CEC interface transitions directly to the STARTED state.
     * Before logical addresses are added all broadcast messages will be processed and callbacks generated.
     * The returned IHdmiCecController interface is used by the client to set a logical addresses and
     * send CEC message buffers over the CEC bus.
     * An IHdmiCecEventListener must be provided to receive incoming CEC message and state change events.
     *
     * Only a single instance can be opened. Attempts to open again, by this or another process will fail with
     * `binder::Status EX_ILLEGAL_STATE`. On opening all necessary logical addresses will be required to be added by the
     * client.
     *
     * For a source HDMI device; on detecting the de-assertion of HPD, the Controller Client must close an opened
     * IHdmiCecController interface, or remove all previously added logical addresses.
     * It is not considered an error for a client to open the HDMI device while HPD is not asserted.
     *
     * If the client that opened the `IHdmiCecController` crashes,
     * then close() is implicitly called to perform clean up.
     *
     * @param[in] cecControllerListener         A IHdmiCecEventListener for the Controller Client to receive callbacks
     * through.
     *
     * @exception binder::Status EX_ILLEGAL_STATE
     *
     * @returns IHdmiCecController or null on error.
     *
     *
     * @pre The resource must be in State::CLOSED.
     *
     * @see close()
     */
    @nullable IHdmiCecController open(in IHdmiCecEventListener cecControllerListener);

    /**
     * @brief Closes the HDMI CEC interface.
     *
     * The HDMI CEC interface must be in a STARTED state before it can be closed.
     * If successful the HDMI CEC interface transition to the CLOSED state.
     * The IHdmiCecController instance must not be used after it has been closed.
     * On closing the HDMI CEC interface, all added logical addresses are removed.
     * On the return of close() no more callbacks will occur to the IHdmiCecEventListener
     * passed in the open() call.
     *
     * @param[in] hdmiCecController     Instance of IHdmiCecController.
     *
     * @return boolean
     * @retval true     Successfully closed.
     * @retval false    Invalid state or unrecognised parameter.
     *
     *
     * @pre The resource must be in State::STARTED.
     *
     * @see open()
     */
    boolean close(in IHdmiCecController hdmiCecController);

    /**
     * Registers a CEC event listener.
     *
     * This allows a client, other than the Controlling client, to receive messages and monitor the state for diagnostic
     * purposes.
     *
     * @param[in] cecEventListener    Listener object for event callbacks.
     *
     * @return boolean
     * @retval true     The event listener was registered.
     * @retval false    The event listener is already registered.
     *
     *
     * @see unregisterEventListener()
     */
    boolean registerEventListener(in IHdmiCecEventListener cecEventListener);

    /**
     * Unregisters a CEC event listener.
     *
     * @param[in] cecEventListener    Listener object for event callbacks.
     *
     * @return boolean
     * @retval true     The event listener was unregistered.
     * @retval false    The event listener was not found registered.
     *
     *
     * @see registerEventListener()
     */
    boolean unregisterEventListener(in IHdmiCecEventListener cecEventListener);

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

    /**
     * Gets the capabilities of the service.
     *
     * Callable in any state. The returned value does not change between calls.
     *
     * @returns The capabilities.
     *
     * @exception binder::Status::Exception::EX_NONE for success.
     */
    Capabilities getCapabilities();
}
