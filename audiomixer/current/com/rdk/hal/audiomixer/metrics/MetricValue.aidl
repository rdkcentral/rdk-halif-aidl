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
package com.rdk.hal.audiomixer.metrics;
import com.rdk.hal.audiomixer.metrics.Metric;

/**
 * @brief One metric and its value.
 *
 * The value carries its own identifier, so a caller matches entries by id and
 * never by position. Values read with IAudioMixer.getMetrics() repeat each id
 * once per mixer input, so the caller matches them by id and inputIndex
 * together.
 */
@VintfStability
parcelable MetricValue {
    /** The metric this value belongs to. */
    Metric id;

    /** The value, in the unit documented on the Metric member. */
    long value;

    /**
     * The mixer input this value belongs to, an index into
     * Capabilities.inputs, for an INPUT_* member read with
     * IAudioMixer.getMetrics(); -1 for a member read with
     * IAudioOutputPort.getMetrics().
     */
    int inputIndex;
}
