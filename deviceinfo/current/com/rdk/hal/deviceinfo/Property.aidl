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
package com.rdk.hal.deviceinfo;
import com.rdk.hal.deviceinfo.PropertyType;

/**
 * @brief A DeviceInfo property's value and its type.
 * Returned by IDeviceInfo.getProperty() for the key the caller asked for.
 *
 * `value` is a string. On the C++ side it is a std::string, so it is always
 * zero-terminated and carries its own length; the HAL never pads it and never
 * puts a zero byte inside it.
 *
 * The rule a key's value matches is not carried here: it is the key's
 * `pattern` in the product's HAL Feature Profile (hfp-deviceinfo.yaml),
 * which VTS reads to check `value`.
 */
@VintfStability
parcelable Property {
    /**
     * The property's value, formatted as `type` defines
     * (e.g. "RDK Inc." for MANUFACTURER, "A0B1C2" for MANUFACTURER_OUI).
     */
    @utf8InCpp String value;
    /** Format of `value` (see PropertyType.aidl). */
    PropertyType type;
}
