/*
 * If not stated otherwise in this file or this component's LICENSE file the
 * following copyright and licenses apply:
 *
 * Copyright 2025 RDK Management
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
package com.rdk.hal.hdmiinput;
import com.rdk.hal.hdmiinput.Capabilities;
import com.rdk.hal.hdmiinput.HDCPProtocolVersion;
import com.rdk.hal.hdmiinput.HDCPStatus;
import com.rdk.hal.hdmiinput.HDMIVersion;
import com.rdk.hal.hdmiinput.IHDMIInputController;
import com.rdk.hal.hdmiinput.IHDMIInputControllerListener;
import com.rdk.hal.hdmiinput.IHDMIInputEventListener;
import com.rdk.hal.hdmiinput.Property;
import com.rdk.hal.hdmiinput.PropertyKVPair;
import com.rdk.hal.hdmiinput.PropertyValue;
import com.rdk.hal.hdmiinput.State;
import com.rdk.hal.hdmiinput.metrics.Metric;
import com.rdk.hal.hdmiinput.metrics.MetricSnapshot;

/**
 *  @brief     HDMI Input HAL interface for a single port.
 *  @see com.rdk.hal.hdmiinput.State - for state transitions
 *  @author    Luc Kennedy-Lamb
 *  @author    Peter Stieglitz
 *  @author    Douglas Adler
 *  @author    Gerald Weatherup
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
interface IHDMIInput {
    /** HDMI input resource ID type */
    @VintfStability
    parcelable Id {
        /** The undefined ID value. */
        const int UNDEFINED = -1;

        /** The actual resource ID */
        int value;
    }

    /**
     * Gets the capabilities for this HDMI input port.
     *
     * This function can be called at any time and is not dependant on any HDMI input state.
     * The returned value is not allowed to change between calls.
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
     * @returns PropertyValue or null if the property key is unknown or unavailable for this port.
     *
     *
     * @see Property
     */
    @nullable PropertyValue getProperty(in Property property);

    /**
     * Gets the current HDMI input state.
     *
     * @returns State enum value.
     *
     *
     * @see IHDMIInputEventListener.onStateChanged().
     */
    State getState();

    /**
     * Gets the current EDID set for the HDMI input port.
     *
     * If no EDID has been explicitly set via setEDID(), a default EDID is returned.
     * When multiple default EDID versions are supported (as listed in Capabilities.supportedVersions[]),
     * the latest supported default EDID version is returned.
     *
     * Spec Info : CTA 861 standards
     *
     * The EDID returned in `edid` is set for the HDMI input port.
     *
     * @param[out] edid     The EDID data.
     *
     * @return boolean
     * @retval true     The EDID was retrieved successfully.
     * @retval false    Indicates an error condition (e.g., resource not available, invalid state, or parameter
     * validation failure).
     *
     *
     * @see setEDID(), getDefaultEDID()
     */
    boolean getEDID(out byte[] edid);

    /**
     * Gets the default EDID for the HDMI input port for a given HDMI version.
     *
     * Spec Info : CTA 861 standards
     *
     * A default EDID is defined for each HDMIVersion listed as as supported in the
     * `Capabilities.supportedVersions[]`.
     *
     * The RDK middleware is expected to set an EDID based on the defined default
     * EDID for a port/version after feature modification.
     *
     * @param[in] version   The HDMI version to retrieve.
     * @param[out] edid     The EDID data.
     *
     * @return boolean
     * @retval true         The EDID was retrieved successfully.
     * @retval false        The EDID was not available.
     *
     *
     * @see setEDID(), getCapabilities()
     */
    boolean getDefaultEDID(in HDMIVersion version, out byte[] edid);

    /**
     * Gets the current authenticated HDCP version which was negotiated with the HDMI source device (HDCP transmitter).
     *
     * If HDCP has not yet been authenticated then `HDCPProtocolVersion.UNDEFINED` is returned.
     *
     * @returns HDCPProtocolVersion
     *
     *
     * @see getHDCPStatus(), IHDMIInputControllerListener.onHDCPStatusChanged()
     */
    HDCPProtocolVersion getHDCPCurrentVersion();

    /**
     * Gets the HDCP status.
     *
     * If HDCP is not in use, then `HDCPStatus.UNKNOWN` is returned.
     *
     * In case of persistent error (e.g., repeated authentication failure), client should close and re-open the session
     * to reset the state.
     *
     * @returns HDCPStatus
     *
     *
     * @see getHDCPCurrentVersion(), IHDMIInputControllerListener.onHDCPStatusChanged()
     */
    HDCPStatus getHDCPStatus();

    /**
     * Gets the last received source product description (SPD) InfoFrame.
     *
     * For InfoFrame payload, starting with the InfoFrame type code. See HDMI Specification 2.0, Section 8.x for layout.
     *
     * @returns InfoFrame data byte array, or empty array if no InfoFrame has been received since last device connection
     *     or start.
     *
     *
     * @see IHDMIInputControllerListener.onSPDInfoFrame()
     */
    byte[] getSPDInfoFrame();

    /**
     * Opens the HDMI input port instance.
     *
     * If successful the HDMI input transitions to an `OPENING` state and then a `READY` state
     * which is notified to any registered `IHDMIInputEventListener` interfaces.
     *
     * Controller related callbacks are made through the `IHDMIInputControllerListener`
     * passed into the call.
     *
     * The `IHDMIInputControllerListener.onConnectionStateChanged()` callback is always fired during
     * the `OPENING` state to indicate the current connected/disconnected state.
     *
     * The returned `IHDMIInputController` interface is used to control the HDMI input port interface
     * including starting and stopping the port for display.
     *
     * The HAL holds the controller session for the lifetime of the owning client's
     * binder connection. On loss of that connection the HAL releases the session:
     * the port stops, the controller closes, and the resource returns to
     * `State::CLOSED`, where `open()` succeeds again.
     *
     * Once opened to a `READY` state the HDMI input port HPD line is unasserted and CEC remains inactive.
     *
     * @param[in] hdmiInputControllerListener    Listener object for controller callbacks.
     *
     * @returns IHDMIInputController, or null if the port cannot be opened (e.g. invalid state).
     *
     * @exception binder::Status EX_ILLEGAL_STATE
     *
     *
     * @pre The resource must be in State::CLOSED.
     *
     * @see IHDMIInputController, close(), registerEventListener()
     */
    @nullable IHDMIInputController open(in IHDMIInputControllerListener hdmiInputControllerListener);

    /**
     * Closes the HDMI input.
     *
     * The HDMI input must be in a `READY` state before it can be closed.
     * If successful the HDMI input transitions to a `CLOSING` state and then a `CLOSED` state.
     * Then `onStateChanged(CLOSING, CLOSED)` will be notified on any registered event listener interfaces.
     *
     * The `hdmiInputController` parameter must be the same instance returned from the `open()` function
     * otherwise `false` is returned.
     *
     * @param[in] hdmiInputController     Instance of the IHDMIInputController.
     *
     * @return boolean
     * @retval true     Successfully closed.
     * @retval false    Invalid state or unrecognised parameter.
     *
     *
     * @pre The resource must be in State::READY.
     *
     * @see open()
     */
    boolean close(in IHDMIInputController hdmiInputController);

    /**
     * Registers a HDMI input event listener.
     *
     * Only one event listener may be registered per port at a time. Attempting to register a second listener will
     * return false.
     *
     * Registration delivers an initial `onStateChanged()` carrying the port's current
     * state in both `oldState` and `newState`. Before `open()` that state is `CLOSED`.
     *
     * @param[in] hdmiInputEventListener    Listener object for event callbacks.
     *
     * @returns boolean
     * @retval true     The event listener was registered.
     * @retval false    The event listener is already registered.
     *
     *
     * @see unregisterEventListener()
     */
    boolean registerEventListener(in IHDMIInputEventListener hdmiInputEventListener);

    /**
     * Unregisters a HDMI input event listener.
     *
     * @param[in] hdmiInputEventListener    Listener object for event callbacks.
     *
     * @return boolean
     * @retval true     The event listener was unregistered.
     * @retval false    The event listener was not found registered.
     *
     *
     * @see registerEventListener()
     */
    boolean unregisterEventListener(in IHDMIInputEventListener hdmiInputEventListener);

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
