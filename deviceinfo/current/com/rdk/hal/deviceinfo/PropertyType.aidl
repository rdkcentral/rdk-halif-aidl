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

/**
 * @brief The format of a DeviceInfo property's value.
 *
 * Every value is a string. Each type gives the general rule for a non-empty
 * value as an ECMAScript regular expression. Each key's `pattern` in the
 * product's HAL Feature Profile narrows it, sets the key's length, and says
 * whether the value may be empty.
 */
@VintfStability
enum PropertyType {
    /**
     * Printable ASCII text, so one character is one byte.
     * Regex: ^[\x20-\x7E]+$
     * Examples: "RDK Inc.", "RDK-STB-200", "RDK123456789".
     */
    STRING,
    /**
     * IEEE MAC address: EUI-48 (six pairs, 17 characters; Ethernet, Wi-Fi,
     * Bluetooth) or EUI-64 (eight pairs, 23 characters; IEEE 802.15.4 such as
     * RF4CE). Uppercase hex digit pairs separated by colons.
     * Regex: ^([0-9A-F]{2}:){5}[0-9A-F]{2}(:[0-9A-F]{2}:[0-9A-F]{2})?$
     * Examples: "00:11:22:33:44:55", "00:12:4B:00:01:02:03:04".
     */
    MAC,
    /**
     * Decimal digits 0-9 only: no sign, no spaces, no separators. Leading
     * zeros are significant and kept.
     * Regex: ^[0-9]+$
     * Examples: "12345670", "01234567", "0042".
     */
    DECIMAL_DIGITS,
    /**
     * ISO 3166-1 alpha-2 country code, two uppercase letters.
     * https://www.iso.org/iso-3166-country-codes.html
     * Regex: ^[A-Z]{2}$
     * Examples: "GB", "US", "DE", "IT".
     */
    ISO3166,
    /**
     * ISO 639-1 language code, two lowercase letters.
     * https://www.iso.org/iso-639-language-code
     * Regex: ^[a-z]{2}$
     * Examples: "en", "de", "it", "es".
     */
    ISO639,
    /**
     * Uppercase hexadecimal: digits 0-9 and A-F, two digits per byte, no
     * "0x" prefix, no separators, so always an even number of characters.
     * Regex: ^([0-9A-F]{2})+$
     * Examples: "A0", "00D0F1", "0123456789ABCDEF".
     */
    UPPERCASE_HEX,
    /**
     * Semantic version, MAJOR.MINOR.PATCH with optional pre-release and
     * build parts, as Semantic Versioning 2.0.0 defines.
     * https://semver.org/spec/v2.0.0.html
     * The regex runs over three lines; join them with no spaces.
     * Regex: ^(0|[1-9][0-9]*)[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*)
     *        (-((0|[1-9][0-9]*|[0-9]*[a-zA-Z-][0-9a-zA-Z-]*)([.](0|[1-9][0-9]*|[0-9]*[a-zA-Z-][0-9a-zA-Z-]*))*))?
     *        ([+][0-9a-zA-Z-]+([.][0-9a-zA-Z-]+)*)?$
     * Examples: "1.0.0", "2.13.4", "1.0.0-rc.1", "3.2.0+build.57".
     */
    SEMANTIC_VERSION
}
