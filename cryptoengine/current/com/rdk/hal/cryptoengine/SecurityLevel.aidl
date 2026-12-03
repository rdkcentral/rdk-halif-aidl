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
package com.rdk.hal.cryptoengine;

/**
 * @brief Security level of the crypto environment.
 *
 * Values are fixed and are not renumbered. Value 2 is reserved for a
 * discrete secure element, an optional, vendor-owned choice not defined
 * here.
 */
@VintfStability
@Backing(type="int")
enum SecurityLevel {
    /** Software-only crypto implementation (OpenSSL). */
    SOFTWARE = 0,
    /** Trusted Execution Environment (ARM TrustZone, OP-TEE). */
    TEE = 1,
}
