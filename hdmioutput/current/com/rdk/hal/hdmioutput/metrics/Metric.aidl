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
package com.rdk.hal.hdmioutput.metrics;

/**
 * @brief Metrics served by the HDMI output port.
 *
 * Read with IHDMIOutput.getMetrics(). Each member counts changes reported
 * by IHDMIOutputControllerListener: that listener reports each change as it
 * happens, and these counters say how often each kind of change has
 * happened. The port raises no metric episodes.
 *
 * Values are append-only: a member is never renumbered or reused. Each
 * counter starts at zero when the service initialises, only rises, and is
 * kept per resource instance.
 */
@VintfStability
@Backing(type = "int")
enum Metric {
    /**
     * @brief Sinks connected to the port.
     *
     * Measures: changes of the debounced hot plug detect line from
     * deasserted to asserted, as reported by
     * IHDMIOutputControllerListener.onHotPlugDetectStateChanged(true),
     * while the port is open.
     *
     * Excludes: the report raised during OPENING, which gives the current
     * state rather than a change, and bounces the HAL debounces away.
     *
     * Used for: spotting loose cables and sinks that drop hot plug detect
     * repeatedly, for example on power saving, and pairing with
     * DISCONNECTS.
     *
     * How to use: difference two snapshots for the connections in an
     * interval.
     *
     * Unit: connections. Kind: counter. Support: mandatory.
     */
    CONNECTS = 0,

    /**
     * @brief Sinks disconnected from the port.
     *
     * Measures: changes of the debounced hot plug detect line from
     * asserted to deasserted, as reported by
     * IHDMIOutputControllerListener.onHotPlugDetectStateChanged(false),
     * while the port is open.
     *
     * Excludes: the report raised during OPENING, which gives the current
     * state rather than a change, and bounces the HAL debounces away.
     *
     * Used for: spotting loose cables and sinks that drop hot plug detect
     * repeatedly.
     *
     * How to use: difference two snapshots for the disconnections in an
     * interval.
     *
     * Unit: disconnections. Kind: counter. Support: mandatory.
     */
    DISCONNECTS = 1,

    /**
     * @brief Successful HDCP authentications.
     *
     * Measures: changes of HDCPStatus to AUTHENTICATED, as reported by
     * IHDMIOutputControllerListener.onHDCPStatusChanged(), while the port
     * is open.
     *
     * Excludes: reports that repeat AUTHENTICATED without a change.
     *
     * Used for: the denominator for HDCP_AUTHENTICATION_FAILURES, and
     * counting re-authentications after hot plug or a sink power cycle.
     *
     * How to use: difference two snapshots.
     *
     * Unit: authentications. Kind: counter. Support: mandatory.
     */
    HDCP_AUTHENTICATIONS = 2,

    /**
     * @brief Failed HDCP authentications.
     *
     * Measures: changes of HDCPStatus to AUTHENTICATION_FAILURE, as
     * reported by IHDMIOutputControllerListener.onHDCPStatusChanged(),
     * while the port is open. The status changes once the automatic
     * retries have all failed, so one failed sequence counts once.
     *
     * Excludes: a failed attempt that a retry recovers, and authentication
     * ended by stop() or by a disconnect, which reports UNAUTHENTICATED.
     *
     * Used for: finding sinks, cables or revoked keys that stop protected
     * content from playing.
     *
     * How to use: difference two snapshots; compare with
     * HDCP_AUTHENTICATIONS for a failure ratio.
     *
     * Unit: failures. Kind: counter. Support: mandatory.
     */
    HDCP_AUTHENTICATION_FAILURES = 3,
}
