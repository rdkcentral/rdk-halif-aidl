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
 * @brief Digest algorithms.
 *
 * Aligned with W3C WebCrypto digest algorithms.
 *
 * Values are fixed and are not renumbered. Gaps between values are
 * reserved and must not be used. Values from 1000 up are RDK-specific.
 *
 * MD5 and SHA-1 are not offered: both are broken for new use.
 */
@VintfStability
@Backing(type="int")
enum Digest {
    /** Not configured. Must be explicitly set by the caller. */
    UNSET = -1,
    /** No digest (e.g. Ed25519, or signing a pre-hashed message). */
    NONE = 0,
    /** SHA-224 (FIPS 180-4). */
    SHA_2_224 = 3,
    /** SHA-256 (FIPS 180-4). */
    SHA_2_256 = 4,
    /** SHA-384 (FIPS 180-4). */
    SHA_2_384 = 5,
    /** SHA-512 (FIPS 180-4). */
    SHA_2_512 = 6,
    /** SHA3-256 (FIPS 202). RDK addition; optional per platform. */
    SHA_3_256 = 1000,
    /** SHA3-384 (FIPS 202). RDK addition; optional per platform. */
    SHA_3_384 = 1001,
    /** SHA3-512 (FIPS 202). RDK addition; optional per platform. */
    SHA_3_512 = 1002,
}
