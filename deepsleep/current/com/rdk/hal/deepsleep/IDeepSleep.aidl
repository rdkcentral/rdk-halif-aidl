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
package com.rdk.hal.deepsleep;
import com.rdk.hal.deepsleep.Capabilities;
import com.rdk.hal.deepsleep.KeyCode;
import com.rdk.hal.deepsleep.WakeUpTrigger;
import com.rdk.hal.deepsleep.metrics.Metric;
import com.rdk.hal.deepsleep.metrics.MetricSnapshot;

/**
 *  @brief     Deep Sleep HAL interface.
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
interface IDeepSleep {
    /** The service name to publish. To be returned by getServiceName() in the derived class. */
    const @utf8InCpp String serviceName = "DeepSleep";

    /**
     * Gets the capabilities of the deep sleep service.
     *
     * @returns Capabilities parcelable.
     *
     */
    Capabilities getCapabilities();

    /**
     * Places the device into deep sleep which is configured to wake on a set of trigger types.
     *
     * The function will block until it resumes from standby and then returns the triggers that occured to wake up the
     * device. Upon return, the system clock has been adjusted to closely represent the actual elapsed time spent in
     * deep sleep.
     *
     * The `preconfiguredTriggers[]` reported in the `Capabilities` are always enabled as trigger sources.
     * If they are not explicitly specified in the `triggersToWakeUpon[]` array then they are implicitly added.
     *
     * `WakeUpTrigger.TIMER` is armed only when `setWakeUpTimer()` has set a period greater than 0.
     * With a period of 0 the HAL does not program the timer, even if `WakeUpTrigger.TIMER` is in
     * `preconfiguredTriggers[]` or `triggersToWakeUpon[]`.
     *
     * If the timer expires before the device has entered deep sleep, the HAL abandons deep sleep and
     * returns true with `WakeUpTrigger.TIMER` in `wokeUpByTriggers[]`.
     *
     * After the device exits deep sleep, whichever trigger woke it, the HAL resets the timer period to 0.
     *
     * @param[in] triggersToWakeUpon    Array of wake up trigger events to wake upon after entering deep sleep.
     * @param[out] wokeUpByTriggers     Array of wake up trigger events that occurred when waking the device from deep
     * sleep.
     * @param[out] keyCode              If one of the `wokeUpByTriggers[]` is an RCU based trigger, then keyCode
     * contains the Linux key code. `null` if not applicable.
     *
     * @returns boolean - true on success or false if any of the triggers are not supported on the device.
     * @retval true - the deep sleep was successful and woke up on one of the explicit or implicit triggers.
     * @retval false - deep sleep could not be entered.
     *
     *
     * @see setWakeUpTimer()
     */
    boolean enterDeepSleep(
        in WakeUpTrigger[] triggersToWakeUpon, out WakeUpTrigger[] wokeUpByTriggers, out @nullable KeyCode keyCode);

    /**
     * Sets the timer period to wake the device from deep sleep.
     *
     * The timer starts when `enterDeepSleep()` is called and `WakeUpTrigger.TIMER` is listed in the
     * `triggersToWakeUpon[]` array. The timer must support at least 7 days.
     *
     * The period is 0 until this is called, and is reset to 0 after every wake, so the middleware sets it
     * before each `enterDeepSleep()`. The middleware calculates the period from real time, for example the
     * seconds until the product's scheduled wake time. The HAL programs the period exactly as requested: a
     * period shorter than the time the device takes to enter deep sleep wakes it straight away.
     *
     * The platform is expected to wake the device within ±/- 5 seconds of the programmed period.
     * The actual wake time could be adjusted for clock drift and resume latency where applicable.
     *
     * @param[in] seconds   The timer period in seconds which must be >= 0. Negative values are invalid.
     *                      0 disables the timer: the HAL does not program the timer and `WakeUpTrigger.TIMER`
     *                      is not armed, even if it is in `Capabilities.preconfiguredTriggers[]`.
     *
     * @returns boolean
     * @retval true - if the wake up timer period was valid.
     * @retval false - the period was invalid.
     *
     *
     * @pre The WakeUpTrigger.TIMER must be listed in the Capabilities.supportedTriggers array.
     *
     * @see getWakeUpTimer(), enterDeepSleep()
     */
    boolean setWakeUpTimer(in int seconds);

    /**
     * Gets the timer period set by `setWakeUpTimer()`.
     *
     * If no period has been set since the last wake, 0 is returned, meaning no timer.
     *
     * @returns int     The period of the wake up timer in seconds.
     *
     *
     * @pre The WakeUpTrigger.TIMER must be listed in the Capabilities.supportedTriggers array.
     *
     * @see setWakeUpTimer()
     */
    int getWakeUpTimer();

    /**
     * Reads metrics, latched at one instant.
     *
     * Callable at any time, including from another thread while
     * enterDeepSleep() is blocked. The values returned are those of the
     * service since it initialised.
     *
     * Counters only rise and no call resets them. A figure for an interval
     * is the difference of two snapshots. A counter lower than in an
     * earlier snapshot means the service restarted; the later snapshot is
     * then the new baseline.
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
     * @see Metric
     */
    MetricSnapshot getMetrics(in Metric[] metrics);
}
