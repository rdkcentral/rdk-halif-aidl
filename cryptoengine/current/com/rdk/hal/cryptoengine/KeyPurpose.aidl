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
 * KeyDescriptor.usages, DerivedKeySpec.usages) are a list of values, as
 * KeyMint's repeated Tag::PURPOSE is; the values are not bit flags.
 *
 * Values match Android KeyMint (android-14,
 * android.hardware.security.keymint.KeyPurpose) so a SoC vendor can reuse a
 * KeyMint TA's identifiers. Values from 1000 up are RDK additions with no
 * KeyMint equivalent; a KeyMint TA does not support them unless the
 * vendor adds them.
 *
 * KeyMint's reserved 4 (Keymaster's DERIVE_KEY) is not used, so a
 * KeyMint TA never reads a value it treats as reserved.
 *
 * KeyMint's ATTEST_KEY (7) is not defined: key attestation is owned by
 * the SoC vendor and is not part of this HAL.
 */
@VintfStability
@Backing(type="int")
enum KeyPurpose {
    /** Encrypt data. KeyMint ENCRYPT. */
    ENCRYPT = 0,
    /** Decrypt data. KeyMint DECRYPT. */
    DECRYPT = 1,
    /** Create a signature or MAC. KeyMint SIGN. */
    SIGN = 2,
    /** Verify a signature or MAC. KeyMint VERIFY. */
    VERIFY = 3,
    /**
     * Wrap a key for transport or storage (AES-KW, RSA-OAEP). KeyMint WRAP_KEY.
     * KeyMint uses WRAP_KEY on the key that unwraps an imported wrapped key;
     * this HAL splits wrap and unwrap into WRAP_KEY and UNWRAP_KEY.
     */
    WRAP_KEY = 5,
    /** Key agreement (ECDH, DH, NFLX-DH). KeyMint AGREE_KEY. */
    AGREE_KEY = 6,
    /** Unwrap a wrapped key. RDK addition. */
    UNWRAP_KEY = 1000,
    /**
     * Derive a new key from this key (HKDF, PBKDF2, CONCAT_KDF). RDK
     * addition. KeyMint has no derive purpose; 4, Keymaster's old
     * DERIVE_KEY, is reserved in KeyMint and left unused here.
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
