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
 * @brief Purposes of an operation, and the usages of a key.
 *
 * begin() takes one value. A key's usages (KeyParameters.usages,
 * KeyDescriptor.usages, DerivedKeySpec.usages) are a list of values;
 * the values are not bit flags.
 *
 * Values are fixed and are not renumbered. Gaps between values are
 * reserved and must not be used. Values from 1000 up are RDK-specific.
 *
 * Value 4 is reserved. Value 7 is reserved for key attestation, which is
 * owned by the SoC vendor and is not part of this HAL.
 */
@VintfStability
@Backing(type="int")
enum KeyPurpose {
    /** Encrypt data. */
    ENCRYPT = 0,
    /** Decrypt data. */
    DECRYPT = 1,
    /** Create a signature or MAC. */
    SIGN = 2,
    /** Verify a signature or MAC. */
    VERIFY = 3,
    /**
     * Wrap a key for transport or storage (AES-KW, RSA-OAEP). Unwrapping
     * is the separate UNWRAP_KEY.
     */
    WRAP_KEY = 5,
    /** Key agreement (ECDH, DH, NFLX-DH). */
    AGREE_KEY = 6,
    /** Unwrap a wrapped key. RDK addition. */
    UNWRAP_KEY = 1000,
    /**
     * Derive a new key from this key (HKDF, PBKDF2, CONCAT_KDF). RDK
     * addition.
     */
    DERIVE_KEY = 1001,
    /** Derive raw secret bits from a key. RDK addition. */
    DERIVE_BITS = 1002,
    /**
     * Keyless message digest. RDK addition. Passed to begin() only, never
     * a key usage: config.digest selects the algorithm, update() consumes
     * the message and returns empty, and finish() returns the digest.
     */
    DIGEST = 1003,
}
