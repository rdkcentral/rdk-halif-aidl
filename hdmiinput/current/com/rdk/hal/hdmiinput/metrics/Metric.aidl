/*
 * If not stated otherwise in this file or this component's LICENSE file the
 * following copyright and licenses apply:
 *
 * Copyright 2026 RDK Management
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
package com.rdk.hal.hdmiinput.metrics;

/**
 * @brief Metrics served by the HDMI input port.
 *
 * Read with IHDMIInput.getMetrics(). Values are append-only: a member is never
 * renumbered or reused. Each counter starts at zero when the service
 * initialises, only rises, and is kept per resource instance.
 */
@VintfStability
@Backing(type = "int")
enum Metric {
    /**
     * @brief HDMI packet errors detected.
     *
     * Measures: packets received on the port in which the receiver
     * detected an error it could not correct, counted at the receiver
     * while the port is STARTED.
     *
     * Excludes: errors corrected by the receiver, and packets received
     * before the signal is stable after a hotplug or a mode change.
     *
     * Used for: judging the quality of the HDMI link and its cable.
     *
     * How to use: difference two snapshots and divide by the
     * difference in timestampNs for an error rate. A run of errors is
     * reported as an Episode::PACKET_ERROR episode.
     *
     * Unit: packets. Kind: counter. Support: optional.
     */
    PACKET_ERRORS = 0,

    /**
     * @brief HDMI source devices connected to the port.
     *
     * Measures: changes of the debounced connection state from
     * disconnected to connected, as reported by
     * IHDMIInputControllerListener.onConnectionStateChanged(true), while
     * the port is open.
     *
     * Excludes: the report raised during OPENING, which gives the current
     * state rather than a change, and bounces the HAL debounces away.
     *
     * Used for: spotting loose cables, connectors and sources that
     * hotplug repeatedly, and pairing with DISCONNECTS.
     *
     * How to use: difference two snapshots for the connections in an
     * interval.
     *
     * Unit: connections. Kind: counter. Support: mandatory.
     */
    CONNECTS = 1,

    /**
     * @brief HDMI source devices disconnected from the port.
     *
     * Measures: changes of the debounced connection state from connected
     * to disconnected, as reported by
     * IHDMIInputControllerListener.onConnectionStateChanged(false), while
     * the port is open.
     *
     * Excludes: the report raised during OPENING, which gives the current
     * state rather than a change, and bounces the HAL debounces away.
     *
     * Used for: spotting loose cables, connectors and sources that
     * hotplug repeatedly.
     *
     * How to use: difference two snapshots for the disconnections in an
     * interval.
     *
     * Unit: disconnections. Kind: counter. Support: mandatory.
     */
    DISCONNECTS = 2,

    /**
     * @brief Entries into an unstable signal.
     *
     * Measures: changes of the signal state into SignalState::UNSTABLE,
     * as reported by IHDMIInputControllerListener.onSignalStateChanged(),
     * while the port is STARTED. Includes unstable periods around a mode
     * change by the source.
     *
     * Excludes: the unstable signal between a connection, or the start
     * of STARTED, and the first SignalState::LOCKED that follows it.
     *
     * Used for: diagnosing a marginal link. An unstable signal with the
     * source still connected points at the cable, its connection or the
     * port.
     *
     * How to use: difference two snapshots for the entries in an
     * interval; compare with onVIChanged() to set mode changes aside.
     *
     * Unit: entries. Kind: counter. Support: mandatory.
     */
    UNSTABLE_SIGNALS = 3,
}
