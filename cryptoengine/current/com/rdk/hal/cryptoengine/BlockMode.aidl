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
 * Values match Android KeyMint (android-14,
 * android.hardware.security.keymint.BlockMode) so a SoC vendor can reuse a
 * KeyMint TA's identifiers. Values from 1000 up are RDK additions with no
 * KeyMint equivalent; a KeyMint TA does not support them unless the
 * vendor adds them.
 */
@VintfStability
@Backing(type="int")
enum BlockMode {
    /** Not configured. Must be explicitly set by the caller. */
    UNSET = -1,
    /** Electronic Codebook (not recommended for general use). KeyMint ECB. */
    ECB = 1,
    /** Cipher Block Chaining. KeyMint CBC. */
    CBC = 2,
    /** Counter mode. KeyMint CTR. */
    CTR = 3,
    /** Galois/Counter Mode (authenticated encryption). KeyMint GCM. */
    GCM = 32,
    /** AES Key Wrap (RFC 3394). RDK addition. */
    KW = 1000,
}
