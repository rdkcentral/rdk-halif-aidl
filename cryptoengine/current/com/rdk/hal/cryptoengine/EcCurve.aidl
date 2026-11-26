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
 * @brief Elliptic curve identifiers.
 *
 * Aligned with W3C WebCrypto named curves.
 *
 * Values match Android KeyMint (android-14,
 * android.hardware.security.keymint.EcCurve) so a SoC vendor can reuse a
 * KeyMint TA's identifiers. Values from 1000 up are RDK additions with no
 * KeyMint equivalent; a KeyMint TA does not support them unless the
 * vendor adds them.
 *
 * KeyMint has one CURVE_25519 (4) and tells Ed25519 from X25519 by the
 * key's purpose (SIGN or AGREE_KEY). This HAL names them apart: ED25519
 * takes KeyMint's value, X25519 is an RDK addition. KeyMint's P_224 (0)
 * is left out.
 */
@VintfStability
@Backing(type="int")
enum EcCurve {
    /** Not configured. Must be explicitly set by the caller. */
    UNSET = -1,
    /** NIST P-256 (secp256r1). Used by ECDSA and ECDH. KeyMint P_256. */
    P_256 = 1,
    /** NIST P-384 (secp384r1). KeyMint P_384. */
    P_384 = 2,
    /** NIST P-521 (secp521r1). KeyMint P_521. */
    P_521 = 3,
    /** Curve25519 for Ed25519 signing. KeyMint CURVE_25519 with purpose SIGN. */
    ED25519 = 4,
    /** Curve25519 for X25519 key agreement. RDK addition (KeyMint CURVE_25519 with purpose AGREE_KEY). */
    X25519 = 1000,
}
