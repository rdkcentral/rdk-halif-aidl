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
 * @brief Padding modes for cipher and signature operations.
 *
 * Values match Android KeyMint (android-14,
 * android.hardware.security.keymint.PaddingMode) so a SoC vendor can reuse a
 * KeyMint TA's identifiers. Values from 1000 up are RDK additions with no
 * KeyMint equivalent; a KeyMint TA does not support them unless the
 * vendor adds them.
 *
 * KeyMint's RSA_PKCS1_1_5_ENCRYPT (4) is left out: PKCS#1 v1.5
 * encryption is not offered.
 */
@VintfStability
@Backing(type="int")
enum PaddingMode {
    /** Not configured. Must be explicitly set by the caller. */
    UNSET = -1,
    /** No padding. Caller must ensure data is block-aligned. KeyMint NONE. */
    NONE = 1,
    /** RSA Optimal Asymmetric Encryption Padding. KeyMint RSA_OAEP. */
    RSA_OAEP = 2,
    /** RSA Probabilistic Signature Scheme. KeyMint RSA_PSS. */
    RSA_PSS = 3,
    /** RSA PKCS#1 v1.5 signature. KeyMint RSA_PKCS1_1_5_SIGN. */
    RSA_PKCS1_V1_5 = 5,
    /** PKCS#7 padding for AES block ciphers. KeyMint PKCS7. */
    PKCS7 = 64,
}
