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
 * @brief Handle for an in-progress cryptographic operation.
 * @author Gerald Weatherup
 *
 * Returned by ICryptoEngineController.begin().
 * Callers stream data through update() and complete with finish().
 *
 * Each operation maps to a crypto engine instance internally.
 *
 * <h3>Exception Handling</h3>
 * Unless otherwise specified, this interface follows standard Android Binder semantics:
 * - <b>Success</b>: The method returns `binder::Status::Exception::EX_NONE` and all output parameters/return values are
 *   valid.
 * - <b>Failure (Exception)</b>: The method returns a service-specific exception.
 *   In this case, output parameters and return values contain undefined memory and must not be used.
 */
@VintfStability
interface ICryptoOperation {

    /**
     * @brief Feed data into the operation.
     *
     * For encryption and unauthenticated decryption, returns processed output bytes.
     * For authenticated decryption (AES-GCM, ChaCha20-Poly1305), returns
     * empty: the engine holds the ciphertext and releases no plaintext
     * until finish() has verified the tag.
     * For signing and digests, returns empty until finish().
     * May be called multiple times for streaming.
     *
     * @param input Data to process.
     * @returns Processed output bytes (empty for authenticated decryption, signing and digests).
     * @exception binder::Status EX_ILLEGAL_STATE if the operation has been finalised or aborted.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if an authenticated decryption exceeds
     *   EngineCapabilities.maxAeadDecryptBytes.
     */
    byte[] update(in byte[] input);

    /**
     * @brief Complete the operation and return final output.
     *
     * For encryption: returns remaining ciphertext + GCM auth tag (if applicable).
     * For unauthenticated decryption: returns remaining plaintext.
     * For authenticated decryption: verifies the tag, then returns the whole
     * plaintext; on tag failure returns no plaintext.
     * For signing: returns the signature.
     * For verification: input is the signature to verify; returns empty on success.
     * For a digest: returns the digest.
     * For key agreement: input is the peer's public key; returns the shared
     *   secret (see ICryptoEngineController.begin(), AGREE_KEY).
     *
     * <h4>Signature encoding</h4>
     * The signature returned on signing, and the one accepted on
     * verification, is encoded as:
     * - ECDSA: DER Ecdsa-Sig-Value SEQUENCE { r INTEGER, s INTEGER }
     *   (RFC 3279 section 2.2.3), on every curve. The fixed-width
     *   IEEE P1363 r || s form is not accepted.
     * - Ed25519: the 64-byte signature of RFC 8032 section 5.1.6.
     * - RSA (PSS and PKCS#1 v1.5): the octet string of RFC 8017, as long
     *   as the modulus.
     * - HMAC and AES-CMAC: the MAC, full length unless config.macLengthBits
     *   truncates it.
     * Verification of a signature in any other form fails.
     *
     * After finish(), this operation handle is invalidated.
     *
     * @param input Optional final data to process (may be null).
     * @returns Final output bytes.
     * @exception binder::Status EX_ILLEGAL_STATE if the operation has already been finalised.
     * @exception binder::Status EX_SERVICE_SPECIFIC if tag verification fails during authenticated decryption.
     */
    byte[] finish(in @nullable byte[] input);

    /**
     * @brief Abort the operation, releasing all resources.
     *
     * After abort(), this operation handle is invalidated.
     * Calling abort() on an already-finalised operation is a no-op.
     */
    void abort();
}
