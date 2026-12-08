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
 * @brief A DeviceInfo property's value, its type and the rule it matches.
 * Returned by IDeviceInfo.getProperty() for the key the caller asked for.
 *
 * `value` is a string. On the C++ side it is a std::string, so it is always
 * zero-terminated and carries its own length; the HAL never pads it and never
 * puts a zero byte inside it.
 *
 * `regex` lets any client, and VTS, check `value` without a table of rules:
 * `value` shall match `regex` in full. For every key in the HAL Feature
 * Profile (hfp-deviceinfo.yaml), `regex` shall equal that key's `pattern`
 * there, so a HAL cannot loosen its own rule; VTS checks both.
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
    /**
     * ECMAScript regular expression that `value` matches in full, giving its
     * format and its length (e.g. "^[0-9]{8}$" for WPS_PIN). It keeps to the
     * subset that std::regex and Python's re read alike: no named groups,
     * lookbehind, inline flags or possessive quantifiers
     * (scripts/validate_hfp.py checks this).
     */
    @utf8InCpp String regex;
}
