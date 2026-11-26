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
 * @brief Cryptographic algorithms.
 *
 * Based on PRD Firebolt Cryptography Capabilities requirements and
 * W3C WebCrypto algorithm registry.
 *
 * Values match Android KeyMint (android-14,
 * android.hardware.security.keymint.Algorithm) so a SoC vendor can reuse a
 * KeyMint TA's identifiers. Values from 1000 up are RDK additions with no
 * KeyMint equivalent; a KeyMint TA does not support them unless the
 * vendor adds them.
 */
@VintfStability
@Backing(type="int")
enum Algorithm {
    /** Not configured. Must be explicitly set by the caller. */
    UNSET = -1,
    /** RSA asymmetric cipher (RSA-OAEP, RSA-PSS, RSASSA-PKCS1-v1_5). KeyMint RSA. */
    RSA = 1,
    /** Elliptic Curve (ECDSA sign/verify, ECDH key agreement, Ed25519). KeyMint EC. */
    EC = 3,
    /** AES symmetric cipher (128, 192, 256-bit). KeyMint AES. */
    AES = 32,
    /** HMAC message authentication code. KeyMint HMAC. */
    HMAC = 128,
    /** ChaCha20-Poly1305 authenticated encryption (RFC 8439). RDK addition. */
    CHACHA20_POLY1305 = 1000,
    /**
     * CMAC message authentication code (AES-128, NIST SP 800-38B). RDK addition.
     * Optional and vendor-owned: DRM key ladders usually run CMAC inside the
     * vendor's DRM TA, not through this HAL.
     */
    CMAC = 1001,
    /** Finite-field Diffie-Hellman key agreement (RFC 7919 groups). Used by DH and NFLX-DH derivation. RDK addition. */
    DH = 1002,
}
