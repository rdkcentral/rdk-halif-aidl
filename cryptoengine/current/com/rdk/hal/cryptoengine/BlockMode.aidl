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
 * @brief Block cipher modes.
 *
 * Values are fixed and are not renumbered. Gaps between values are
 * reserved and must not be used. Values from 1000 up are RDK-specific.
 */
@VintfStability
@Backing(type="int")
enum BlockMode {
    /** Not configured. Must be explicitly set by the caller. */
    UNSET = -1,
    /** Electronic Codebook (not recommended for general use). */
    ECB = 1,
    /** Cipher Block Chaining. */
    CBC = 2,
    /** Counter mode. */
    CTR = 3,
    /** Galois/Counter Mode (authenticated encryption). */
    GCM = 32,
    /**
     * AES Key Wrap (RFC 3394). RDK addition. The wrapped input must be a
     * multiple of 8 bytes and at least 16 bytes; use KWP otherwise.
     */
    KW = 1000,
    /**
     * AES Key Wrap with Padding (RFC 5649). RDK addition. Takes input of
     * any length from 1 byte, such as a PKCS#8 private key.
     */
    KWP = 1001,
}
