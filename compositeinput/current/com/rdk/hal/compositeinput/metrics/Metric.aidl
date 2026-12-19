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
package com.rdk.hal.compositeinput.metrics;

/**
 * @brief Metrics served by the composite input port.
 *
 * Read with ICompositeInputPort.getMetrics(). The signal counters count
 * changes of the port's SignalStatus, as reported by
 * ICompositeInputControllerListener.onSignalStatusChanged(): that callback
 * reports each change as it happens, and these counters say how often each
 * kind of change has happened. STARTED_DURATION_NS gives the time they were
 * counted over. The port raises no metric episodes.
 *
 * Values are append-only: a member is never renumbered or reused. Each
 * counter starts at zero when the service initialises, only rises, and is
 * kept per resource instance.
 */
@VintfStability
@Backing(type = "int")
enum Metric {
    /**
     * @brief Signal locks: changes into a stable signal.
     *
     * Measures: changes of SignalStatus to STABLE from any other status
     * while the port is STARTED, counted at the change.
     *
     * Excludes: the port opening or starting on a signal that is already
     * STABLE, which is not a change, and changes while the port is not
     * STARTED.
     *
     * Used for: judging how often the input has to find its signal.
     *
     * How to use: difference two snapshots. Compare with SIGNAL_DROPS:
     * each drop is normally followed by a lock once the signal returns.
     *
     * Unit: locks. Kind: counter. Support: mandatory.
     */
    SIGNAL_LOCKS = 0,

    /**
     * @brief Signal drops: changes away from a stable signal.
     *
     * Measures: changes of SignalStatus from STABLE to any other status
     * (NO_SIGNAL, UNSTABLE or NOT_SUPPORTED) while the port is STARTED,
     * counted at the change.
     *
     * Excludes: the signal released by stop() or close(), and changes
     * while the port is not STARTED.
     *
     * Used for: measuring the stability of the incoming signal.
     *
     * How to use: difference two snapshots, and divide by the difference
     * of STARTED_DURATION_NS for drops per unit of time in use.
     *
     * Unit: drops. Kind: counter. Support: mandatory.
     */
    SIGNAL_DROPS = 1,

    /**
     * @brief Unsupported signals: changes into a signal the port cannot
     * present.
     *
     * Measures: changes of SignalStatus to NOT_SUPPORTED from any other
     * status while the port is STARTED, counted at the change: a signal is
     * present but its type is not supported or its timing is out of range.
     *
     * Excludes: changes while the port is not STARTED.
     *
     * Used for: finding sources the product cannot show, as distinct from
     * signals that are missing or unstable.
     *
     * How to use: difference two snapshots.
     *
     * Unit: changes. Kind: counter. Support: mandatory.
     */
    UNSUPPORTED_SIGNALS = 2,

    /**
     * @brief Total time the port has been STARTED.
     *
     * Measures: time the port spent in the STARTED state, summed over
     * every session and including the elapsed part of a session still
     * running at the latch.
     *
     * Excludes: time in any other state.
     *
     * Used for: normalising locks, drops and unsupported signals to the
     * time the input was in use.
     *
     * How to use: difference two snapshots and use it as the
     * denominator of per-time rates.
     *
     * Unit: nanoseconds. Kind: counter. Support: mandatory.
     */
    STARTED_DURATION_NS = 3,
}
