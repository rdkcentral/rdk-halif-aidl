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

import com.rdk.hal.cryptoengine.ICryptoOperation;
import com.rdk.hal.cryptoengine.CryptoConfig;
import com.rdk.hal.cryptoengine.Digest;
import com.rdk.hal.cryptoengine.KeyPurpose;

/**
 * @brief Per-session controller for a crypto engine instance.
 * @author Gerald Weatherup
 *
 * Obtained via ICryptoEngine.open(). Provides raw cryptographic operations
 * independent of key storage. The engine operates on either:
 * - Caller-provided key material (via CryptoConfig.keyData)
 * - A vault-managed key named by CryptoConfig.keyAlias, once this
 *   controller is attached to a vault session with
 *   IKeyVaultController.attachCryptoEngine()
 *
 * This separation ensures the crypto engine is composable — it can be
 * used standalone or attached to a vault as needed. The engine treats an
 * alias as an opaque name; the vault resolves it and enforces the
 * parameters bound to the key.
 *
 * <h3>Exception Handling</h3>
 * Unless otherwise specified, this interface follows standard Android Binder semantics:
 * - <b>Success</b>: The method returns `binder::Status::Exception::EX_NONE` and all output parameters/return values are
 *   valid.
 * - <b>Failure (Exception)</b>: The method returns a service-specific exception.
 *   In this case, output parameters and return values contain undefined memory and must not be used.
 */
@VintfStability
interface ICryptoEngineController {

    // -------------------------------------------------------------------------
    // Streaming crypto operations (begin / update / finish)
    // -------------------------------------------------------------------------

    /**
     * @brief Begin a crypto operation.
     *
     * Supports all algorithm/mode combinations advertised by the engine's
     * EngineCapabilities. The key (config.keyData, or config.keyAlias for a
     * key in the attached vault) and the operation parameters are provided
     * in the CryptoConfig. Returns an operation handle for streaming.
     *
     * Supported operation types:
     * - ENCRYPT / DECRYPT: AES-CBC, AES-CTR, AES-GCM, AES-ECB, ChaCha20-Poly1305, RSA-OAEP
     * - SIGN / VERIFY: HMAC, ECDSA, Ed25519, RSA-PSS, RSA-PKCS1-v1_5, AES-CMAC (optional)
     * - AGREE_KEY: ECDH (P-256, P-384, P-521, X25519)
     * - WRAP_KEY / UNWRAP_KEY: AES-KW (RFC 3394), AES-KWP (RFC 5649), RSA-OAEP
     * - DERIVE_KEY / DERIVE_BITS: HKDF, PBKDF2, DH, CONCAT_KDF; NFLX-DH and CMAC_KDF (optional)
     * - DIGEST: keyless streaming hash; config.digest selects the algorithm
     *
     * <h4>AGREE_KEY</h4>
     * The key named by config.keyData or config.keyAlias is the local EC
     * private key; config.algorithm is EC and config.ecCurve its curve.
     * The peer's public key is the input to finish(), as DER
     * SubjectPublicKeyInfo (RFC 5280, RFC 8410) on the same curve;
     * update() is not used and rejects any call with EX_ILLEGAL_STATE.
     * finish() returns the raw shared secret:
     * - P-256, P-384, P-521: the x-coordinate of the shared point,
     *   big-endian, padded to the field size (32, 48 or 66 bytes),
     *   as in SEC 1 section 3.3.1;
     * - X25519: the 32-byte output of RFC 7748 section 6.1.
     * A peer key on another curve, or not a valid point, is rejected with
     * EX_ILLEGAL_ARGUMENT. No KDF is applied; to derive keys from the
     * secret without it leaving the secure environment, use
     * IKeyVaultController.deriveIntoVault().
     *
     * <h4>IV handling</h4>
     * If config.iv is null, the engine auto-generates a random IV and prepends
     * it to the first non-empty output of the operation, which is the return
     * value of the first update() call that yields output, or of finish() if
     * no update() call did. The caller concatenates update() and finish()
     * outputs in order, so the IV is always the leading bytes of the stream.
     * On decrypt with iv=null, the engine reads the IV from the first bytes
     * of the concatenated input; update() returns empty until the whole IV
     * has been supplied.
     * If config.iv is provided, it is used as-is and NOT prepended to the output.
     *
     * @param purpose The operation type.
     * @param config Crypto configuration including algorithm, mode, key data or key alias, IV, AAD.
     * @returns ICryptoOperation handle for update/finish/abort.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if config is invalid or algorithm not supported, both keyData and
     *   keyAlias are set, or keyAlias is not in the attached vault.
     * @exception binder::Status EX_ILLEGAL_STATE if max concurrent operations reached, or keyAlias is set and this
     *   controller is not attached to a vault.
     * @exception binder::Status EX_SECURITY if purpose is not one of the usages of the key named by keyAlias.
     * @exception binder::Status EX_UNSUPPORTED_OPERATION if the algorithm/mode combination is not supported by this
     *   engine.
     */
    ICryptoOperation begin(in KeyPurpose purpose, in CryptoConfig config);

    // -------------------------------------------------------------------------
    // One-shot digest operations
    // -------------------------------------------------------------------------

    /**
     * @brief Compute a message digest.
     *
     * Stateless, one-shot operation. Does not require a key. The whole
     * message travels in one Binder transaction; for larger messages use
     * begin(KeyPurpose.DIGEST, config).
     *
     * @param digest The digest algorithm to use (e.g. SHA_2_256, SHA_3_256).
     * @param data The data to hash.
     * @returns Digest bytes (length depends on algorithm: SHA-256=32, SHA-384=48, SHA-512=64).
     * @exception binder::Status EX_UNSUPPORTED_OPERATION if the digest algorithm is not supported.
     */
    byte[] computeDigest(in Digest digest, in byte[] data);

    /**
     * @brief Compute HMAC over data using a caller-provided key.
     *
     * @param digest The digest algorithm for the HMAC (e.g. SHA_2_256).
     * @param key The HMAC key.
     * @param data The data to authenticate.
     * @returns HMAC value (length matches digest output size).
     * @exception binder::Status EX_UNSUPPORTED_OPERATION if the digest algorithm is not supported.
     */
    byte[] computeHmac(in Digest digest, in byte[] key, in byte[] data);

    // -------------------------------------------------------------------------
    // One-shot encrypt / decrypt
    // -------------------------------------------------------------------------

    /**
     * @brief One-shot encrypt for small payloads.
     *
     * Convenience method equivalent to begin(ENCRYPT) + finish(data).
     *
     * <h4>IV handling</h4>
     * If config.iv is null, the engine auto-generates a random IV and
     * prepends it to the returned ciphertext:
     *   output = [IV] + [ciphertext] + [auth tag if GCM/Poly1305]
     * If config.iv is provided, the output is ciphertext only (no prepended IV).
     *
     * @param config Crypto configuration (algorithm, mode, keyData or keyAlias, IV, AAD). Key selection, and its
     *   exceptions, are as for begin().
     * @param plaintext Data to encrypt.
     * @returns Ciphertext. If IV was auto-generated, it is prepended.
     *          Auth tag is appended for GCM/Poly1305.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if config is invalid.
     */
    byte[] encrypt(in CryptoConfig config, in byte[] plaintext);

    /**
     * @brief One-shot decrypt for small payloads.
     *
     * Convenience method equivalent to begin(DECRYPT) + finish(data).
     *
     * <h4>IV handling</h4>
     * If config.iv is null, the engine reads the IV from the first bytes
     * of the ciphertext input (as produced by encrypt with iv=null):
     *   input = [IV] + [ciphertext] + [auth tag if GCM/Poly1305]
     * If config.iv is provided, the input is treated as ciphertext only.
     *
     * @param config Crypto configuration (algorithm, mode, keyData or keyAlias, IV, AAD). Key selection, and its
     *   exceptions, are as for begin().
     * @param ciphertext Data to decrypt. If IV was auto-generated on encrypt,
     *        it must be prepended to the ciphertext.
     * @returns Plaintext.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if config is invalid.
     * @exception binder::Status EX_SERVICE_SPECIFIC if auth tag verification fails.
     */
    byte[] decrypt(in CryptoConfig config, in byte[] ciphertext);

    // -------------------------------------------------------------------------
    // Random number generation
    // -------------------------------------------------------------------------

    /**
     * @brief Generate cryptographically secure random bytes.
     *
     * Uses the platform's hardware RNG when available.
     *
     * @param length Number of random bytes to generate.
     * @returns Random byte array of the requested length.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if length is zero or exceeds 4096.
     */
    byte[] generateRandom(in int length);
}
