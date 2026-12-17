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
package com.rdk.hal.deepsleep.metrics;

/**
 * @brief Metrics served by the deep sleep service.
 *
 * Read with IDeepSleep.getMetrics(). The counters say how often
 * enterDeepSleep() was called and how each call ended, so a client can
 * check that every request to sleep came back: ENTRY_REQUESTS equals
 * RESUMES + ENTRIES_REFUSED + ENTRIES_ABANDONED, plus one while a call is
 * in progress. The service raises no metric episodes.
 *
 * Values are append-only: a member is never renumbered or reused. Each
 * counter starts at zero when the service initialises and only rises. The
 * service keeps its counters in memory that deep sleep preserves, so they
 * carry across every deep sleep and resume.
 */
@VintfStability
@Backing(type = "int")
enum Metric {
    /**
     * @brief Requests to enter deep sleep.
     *
     * Measures: calls to IDeepSleep.enterDeepSleep(), counted when the
     * call is received.
     *
     * Excludes: nothing.
     *
     * Used for: the number of deep sleeps the middleware asked for, to
     * compare with RESUMES.
     *
     * How to use: difference two snapshots.
     *
     * Unit: calls. Kind: counter. Support: mandatory.
     */
    ENTRY_REQUESTS = 0,

    /**
     * @brief Requests that could not enter deep sleep.
     *
     * Measures: calls to enterDeepSleep() that returned false, counted
     * when the call returns.
     *
     * Excludes: calls abandoned because the wake-up timer expired before
     * entry, which return true and are counted by ENTRIES_ABANDONED.
     *
     * Used for: finding platforms that refuse or fail to enter deep
     * sleep.
     *
     * How to use: difference two snapshots; compare with
     * ENTRY_REQUESTS.
     *
     * Unit: calls. Kind: counter. Support: mandatory.
     */
    ENTRIES_REFUSED = 1,

    /**
     * @brief Requests abandoned before the device entered deep sleep.
     *
     * Measures: calls to enterDeepSleep() in which the wake-up timer
     * expired before the device entered deep sleep, so the HAL abandoned
     * it and returned true with WakeUpTrigger.TIMER, counted when the call
     * returns.
     *
     * Excludes: calls that entered deep sleep and resumed, counted by
     * RESUMES.
     *
     * Used for: separating a timer set too short from a failure to sleep.
     *
     * How to use: difference two snapshots.
     *
     * Unit: calls. Kind: counter. Support: mandatory.
     */
    ENTRIES_ABANDONED = 2,

    /**
     * @brief Successful deep sleeps: entered and resumed.
     *
     * Measures: calls to enterDeepSleep() in which the device entered
     * deep sleep and then resumed, counted when the call returns true.
     *
     * Excludes: calls counted by ENTRIES_REFUSED or ENTRIES_ABANDONED.
     *
     * Used for: checking that each deep sleep asked for worked. A gap
     * between ENTRY_REQUESTS and the sum of RESUMES, ENTRIES_REFUSED and
     * ENTRIES_ABANDONED that persists after the calls have returned
     * means deep sleep went wrong.
     *
     * How to use: difference two snapshots.
     *
     * Unit: resumes. Kind: counter. Support: mandatory.
     */
    RESUMES = 3,

    /**
     * @brief Total time spent in deep sleep.
     *
     * Measures: time from the device entering deep sleep to its resume,
     * summed over every deep sleep counted by RESUMES, as measured by the
     * platform across the sleep.
     *
     * Excludes: time spent entering and leaving deep sleep, and calls
     * that did not enter it.
     *
     * Used for: normalising wake-up and failure counts to the time the
     * device was asleep, and checking wake-up timer accuracy.
     *
     * How to use: difference two snapshots, and divide by the
     * difference of RESUMES for the mean time asleep.
     *
     * Unit: nanoseconds. Kind: counter. Support: mandatory.
     */
    DEEP_SLEEP_DURATION_NS = 4,
}
