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
package com.rdk.hal.keyvault;

import com.rdk.hal.cryptoengine.CryptoConfig;
import com.rdk.hal.cryptoengine.ICryptoEngineController;
import com.rdk.hal.cryptoengine.KeyType;
import com.rdk.hal.keyvault.DerivedKeySpec;
import com.rdk.hal.keyvault.IKeyVaultEventListener;
import com.rdk.hal.keyvault.KeyDescriptor;
import com.rdk.hal.keyvault.KeyParameters;
import com.rdk.hal.keyvault.VaultCapabilities;
import com.rdk.hal.keyvault.VaultState;
import com.rdk.hal.keyvault.WrappedKeyFormat;

/**
 * @brief Per-session controller for a KeyVault instance.
 * @author Gerald Weatherup
 *
 * Obtained via IKeyVault.open(). Provides key storage, lifecycle,
 * and access control scoped to a single vault instance.
 *
 * The vault is purely a key store — it holds key material, manages
 * key metadata, and controls access. To perform crypto operations on
 * vault-managed keys, attach an ICryptoEngineController to this vault
 * session, then name the key in CryptoConfig.keyAlias (and, optionally,
 * CryptoConfig.keyVersion) on the engine's begin(), encrypt() or
 * decrypt().
 *
 * <h3>Extractable keys</h3>
 * Each vault allows extractable keys or not, fixed when the vault is
 * provisioned or created and reported in VaultCapabilities.extractable.
 * In a vault that does not allow them, every call that creates a key
 * (generateKey(), generateKeyPair(), importKey(), deriveIntoVault(),
 * importWrappedKey()) rejects extractable = true with EX_SECURITY. The
 * per-key flag then decides, within a vault that allows them, which keys
 * exportKey() may return.
 *
 * <h3>Key encoding</h3>
 * Key material crossing this interface (importKey(), exportKey(), the
 * peerPublicKey of deriveIntoVault(), the unwrapped key of
 * importWrappedKey()) uses one encoding per key type:
 * - SECRET: the raw key bytes.
 * - PUBLIC: DER-encoded SubjectPublicKeyInfo (RFC 5280), for RSA, EC
 *   (including Ed25519 and X25519, per RFC 8410) and DH.
 * - PRIVATE: DER-encoded PKCS#8 PrivateKeyInfo (RFC 5208).
 * Any other encoding is rejected with EX_ILLEGAL_ARGUMENT.
 *
 * <h3>Exception Handling</h3>
 * Unless otherwise specified, this interface follows standard Android Binder semantics:
 * - <b>Success</b>: The method returns `binder::Status::Exception::EX_NONE` and all output parameters/return values are
 *   valid.
 * - <b>Failure (Exception)</b>: The method returns a service-specific exception (e.g., `EX_SERVICE_SPECIFIC`,
 *   `EX_ILLEGAL_ARGUMENT`).
 *   In this case, output parameters and return values contain undefined (garbage) memory and must not be used.
 */
@VintfStability
interface IKeyVaultController {

    // -------------------------------------------------------------------------
    // Crypto engine attachment
    // -------------------------------------------------------------------------

    /**
     * @brief Attach a crypto engine to this vault session.
     *
     * Once attached, operations on the engine whose CryptoConfig.keyAlias
     * is set use the key of that alias in this vault. The vault resolves
     * the alias and enforces the parameters bound to the key (usages,
     * algorithm, size, curve, digest); the operation's CryptoConfig
     * supplies the rest (mode, padding, IV, AAD). Operations that use
     * CryptoConfig.keyData are unaffected.
     *
     * An engine controller is attached to at most one vault session at a
     * time, so an alias always names one key.
     *
     * @param engine The ICryptoEngineController to attach.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if engine is null.
     * @exception binder::Status EX_ILLEGAL_STATE if an engine is already attached to this session, or engine is
     *   attached to another vault session.
     */
    void attachCryptoEngine(in ICryptoEngineController engine);

    /**
     * @brief Detach the currently attached crypto engine.
     *
     * Any in-flight operations using vault keys are aborted.
     *
     * @exception binder::Status EX_ILLEGAL_STATE if no engine is attached.
     */
    void detachCryptoEngine();

    // -------------------------------------------------------------------------
    // Vault introspection
    // -------------------------------------------------------------------------

    /**
     * @brief Get the capabilities of this vault instance.
     *
     * @returns VaultCapabilities describing key limits, security level,
     *          and persistence behaviour.
     */
    VaultCapabilities getCapabilities();

    /**
     * @brief Get the current state of this vault.
     *
     * Callers should check state after open() before attempting key operations.
     *
     * @returns VaultState (READY, ERROR).
     */
    VaultState getVaultState();

    // -------------------------------------------------------------------------
    // Key lifecycle
    // -------------------------------------------------------------------------

    /**
     * @brief Generate a new symmetric key within this vault.
     *
     * The key material is created inside the secure environment. It leaves
     * it only through exportKey(), and only if params.extractable is true.
     * Algorithm and usages are bound to the key at creation time and
     * enforced on all subsequent operations.
     *
     * @param alias Unique name for the key within this vault.
     * @param params Key parameters: algorithm (AES, HMAC, CMAC, CHACHA20_POLY1305),
     *               size, usages, extractability, and the digest for an HMAC key.
     * @returns KeyDescriptor for the newly created key.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if alias already exists, algorithm/size is invalid, an HMAC key has
     *   no digest, or usages are incompatible with algorithm.
     * @exception binder::Status EX_SERVICE_SPECIFIC if the vault has reached its key limit.
     * @exception binder::Status EX_SECURITY if extractable is requested and the vault does not allow
     *   extractable keys (VaultCapabilities.extractable).
     */
    KeyDescriptor generateKey(in @utf8InCpp String alias, in KeyParameters params);

    /**
     * @brief Generate an asymmetric keypair within this vault.
     *
     * Both the public and private key are stored in the vault under
     * separate aliases. Only key descriptors are returned from this call;
     * callers must use exportKey(publicAlias) to obtain the public key.
     *
     * <h4>Extractability semantics</h4>
     * The `extractable` flag applies only to the private key. Public keys
     * are inherently public material and are always exportable via
     * exportKey(publicAlias) regardless of this flag. The flag is recorded
     * on the private-key KeyDescriptor; the public-key descriptor always
     * reports extractable = true.
     *
     * @param publicAlias Alias for the public key in the vault.
     * @param privateAlias Alias for the private key in the vault.
     * An RSA keypair always uses the public exponent 65537 (F4); no other
     * exponent is offered.
     *
     * @param params Key parameters: algorithm (EC, RSA, DH), the curve for EC,
     *               the size for RSA and DH, the private key's usages and
     *               extractability, and optionally a digest for signing keys.
     * @returns KeyDescriptor[] — two descriptors: [0] = public, [1] = private.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if aliases already exist, an EC keypair has no curve, or params are
     *   invalid.
     * @exception binder::Status EX_SERVICE_SPECIFIC if the vault has reached its key limit.
     * @exception binder::Status EX_SECURITY if extractable is requested and the vault does not allow
     *   extractable keys (VaultCapabilities.extractable).
     */
    KeyDescriptor[] generateKeyPair(
            in @utf8InCpp String publicAlias,
            in @utf8InCpp String privateAlias,
            in KeyParameters params);

    /**
     * @brief Import key material into this vault.
     *
     * The key data is encrypted at rest using the vault's root-derived key
     * and persisted. The key parameters are bound at import time.
     *
     * @param alias Unique name for the key within this vault.
     * @param keyType Key type (SECRET, PUBLIC, or PRIVATE).
     * @param keyData Key material, in the encoding for keyType (see Key encoding).
     * @param params Key parameters; keySizeBits 0 takes the size from keyData.
     * @returns KeyDescriptor for the imported key.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if alias already exists, keyData is empty or not in the required
     *   encoding, or params do not match keyData.
     * @exception binder::Status EX_SECURITY if extractable is requested and the vault does not allow
     *   extractable keys (VaultCapabilities.extractable).
     */
    KeyDescriptor importKey(in @utf8InCpp String alias, in KeyType keyType, in byte[] keyData, in KeyParameters params);

    /**
     * @brief Export key material from the vault.
     *
     * Only permitted for keys created with extractable = true, and for
     * public keys. Exporting a secret or private key returns it in
     * plaintext to the caller, outside the secure environment; this is
     * the one route by which vault key material leaves it.
     *
     * @param alias The alias of the key to export.
     * @returns Key material, in the encoding for its key type (see Key encoding).
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if alias does not exist.
     * @exception binder::Status EX_SECURITY if the key is not extractable.
     */
    byte[] exportKey(in @utf8InCpp String alias);

    /**
     * @brief Delete a key from this vault.
     *
     * The key material is securely erased and the keystore is re-persisted.
     *
     * @param alias The alias of the key to delete.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if alias does not exist.
     */
    void deleteKey(in @utf8InCpp String alias);

    /**
     * @brief Delete all keys from this vault.
     *
     * @post The vault is empty. All key material is securely erased.
     */
    void deleteAllKeys();

    /**
     * @brief Rotate a key, creating a new version under the same alias.
     *
     * The previous versions are retained for decryption of existing data.
     * Operations use the latest version unless CryptoConfig.keyVersion
     * selects an older one, so a caller that may need to decrypt across a
     * rotation reads KeyDescriptor.keyVersion, pins CryptoConfig.keyVersion
     * to that version when it encrypts, and records the same version with
     * the data to pin again on decrypt. Encrypting with keyVersion = -1
     * could use a newer version than the one recorded if another caller
     * rotates in between. The key version counter in the
     * KeyDescriptor is incremented.
     *
     * @param alias The alias of the key to rotate.
     * @returns Updated KeyDescriptor with the new version number.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if alias does not exist.
     */
    KeyDescriptor rotateKey(in @utf8InCpp String alias);

    /**
     * @brief List all keys in this vault.
     *
     * @returns Array of KeyDescriptor for every key in the vault.
     */
    KeyDescriptor[] listKeys();

    /**
     * @brief Get the descriptor for a specific key by alias.
     *
     * @param alias The alias of the key to look up.
     * @returns KeyDescriptor, or null if not found.
     */
    @nullable KeyDescriptor getKeyInfo(in @utf8InCpp String alias);

    // -------------------------------------------------------------------------
    // Key derivation into vault
    // -------------------------------------------------------------------------

    /**
     * @brief Derive one or more keys and store them directly in this vault.
     *
     * Performs key derivation using the attached crypto engine and stores
     * the resulting key(s) in the vault without exposing raw material.
     * Each output key is described by a DerivedKeySpec (alias, algorithm,
     * type, size, usages).
     *
     * Supports all derivation functions: HKDF, PBKDF2, DH, NFLX-DH, and
     * ECDH followed by a KDF.
     * For NFLX-DH, three output specs are expected (encryption, hmac, wrapping).
     * For HKDF/PBKDF2, typically one output spec.
     *
     * <h4>Splitting the output</h4>
     * The KDF runs once, with config.salt and config.info, for an output
     * as long as the sum of outputKeys[i].keySizeBits; each keySizeBits is
     * a multiple of 8. The output is cut in order: outputKeys[0] takes the
     * first keySizeBits / 8 bytes, outputKeys[1] the next, and so on, so
     * no two output keys share material. config.derivedKeyLengthBits is
     * 0 or that sum; any other value is rejected with EX_ILLEGAL_ARGUMENT.
     * A remote peer derives the same keys by running the same KDF for the
     * same total length and cutting it the same way. NFLX-DH is the
     * exception: it derives its three keys as its own specification
     * defines, in the order encryption, HMAC, wrapping.
     *
     * <h4>ECDH</h4>
     * The source key is an EC private key (P-256, P-384, P-521 or X25519)
     * and peerPublicKey the peer's EC public key on the same curve. Set
     * config.algorithm to EC and config.kdf to HKDF or CONCAT_KDF, with its
     * digest, salt and info; the engine computes the shared secret, feeds
     * it to that KDF and stores only the output keys. The shared secret
     * never leaves the secure environment. To read the shared secret
     * itself, use begin(AGREE_KEY) on the engine instead.
     *
     * The source key must already exist in this vault (referenced by the
     * sourceKeyAlias parameter). A key-agreement source (ECDH, DH, NFLX-DH)
     * needs AGREE_KEY usage; any other source needs
     * DERIVE_KEY usage.
     *
     * @param config Crypto configuration for the derivation (kdf, digest, salt, info, etc.).
     *               config.keyData and config.keyAlias are ignored — the source key is taken from the vault via
     *               sourceKeyAlias, and config.keyVersion selects its version.
     * @param sourceKeyAlias Alias of the source key in this vault.
     * @param peerPublicKey Peer's public key for ECDH/DH/NFLX-DH, as SubjectPublicKeyInfo (see Key encoding). Null for
     *   HKDF/PBKDF2.
     * @param outputKeys Specifications for each derived key to store.
     * @returns KeyDescriptor[] for each derived key, in the same order as outputKeys.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if sourceKeyAlias doesn't exist, config is invalid, or output specs
     *   are invalid.
     * @exception binder::Status EX_SECURITY if the source key doesn't have AGREE_KEY or DERIVE_KEY usage, as above.
     * @exception binder::Status EX_ILLEGAL_STATE if no crypto engine is attached.
     * @exception binder::Status EX_SECURITY if an output spec requests extractable and the vault does not allow
     *   extractable keys (VaultCapabilities.extractable).
     */
    KeyDescriptor[] deriveIntoVault(
            in CryptoConfig config,
            in @utf8InCpp String sourceKeyAlias,
            in @nullable byte[] peerPublicKey,
            in DerivedKeySpec[] outputKeys);

    // -------------------------------------------------------------------------
    // Unwrap into vault
    // -------------------------------------------------------------------------

    /**
     * @brief Unwrap a wrapped key and store it directly in this vault.
     *
     * Unwraps wrappedKeyData with the vault key wrappingKeyAlias, using the
     * attached crypto engine, and stores the result under alias. The
     * unwrapped key material never leaves the secure environment: the
     * caller gets only the KeyDescriptor. This is the vault counterpart of
     * begin(UNWRAP_KEY) on the engine, which returns the unwrapped bytes to
     * the caller.
     *
     * The caller names the format; the vault does not detect it. The
     * wrapping key must have UNWRAP_KEY usage in either format.
     *
     * <h4>WrappedKeyFormat.RAW</h4>
     * config selects the unwrap: AES with BlockMode.KW (RFC 3394) or
     * BlockMode.KWP (RFC 5649), or RSA with PaddingMode.RSA_OAEP and its
     * digest. A secret key whose length is a multiple of 8 bytes may use
     * either AES variant; a PKCS#8 private key needs KWP. The unwrapped bytes must be in
     * the encoding for keyType (see Key encoding). params is bound to the
     * stored key. maskingKey must be null.
     *
     * <h4>WrappedKeyFormat.SECURE_KEY_WRAPPER</h4>
     * wrappedKeyData is a DER SecureKeyWrapper (see WrappedKeyFormat). The wrapping key
     * must be RSA; config gives its OAEP digest. maskingKey is the 32-byte
     * masking key. The parameters in the wrapper's KeyDescription are
     * bound to the stored key; a field set in params that disagrees with
     * them is rejected with EX_ILLEGAL_ARGUMENT, and fields left UNSET or
     * 0 take the wrapper's value. keyType must match the wrapper's key
     * format.
     *
     * In both formats config.keyData, config.keyAlias and
     * config.wrappedKeyData are ignored. config.keyVersion selects the
     * version of the wrapping key, so a key wrapped before a rotation of
     * wrappingKeyAlias is imported with the version it was wrapped under.
     *
     * @param alias Unique name for the unwrapped key within this vault.
     * @param format Format of wrappedKeyData.
     * @param keyType Key type of the unwrapped key (SECRET or PRIVATE).
     * @param wrappedKeyData The wrapped key.
     * @param wrappingKeyAlias Alias of the unwrapping key in this vault.
     * @param maskingKey 32-byte masking key for SECURE_KEY_WRAPPER; null for RAW.
     * @param config Unwrap configuration (algorithm, block mode or padding, digest).
     * @param params Parameters bound to the unwrapped key; keySizeBits 0 takes the size from the unwrapped key.
     * @returns KeyDescriptor for the stored key.
     * @exception binder::Status EX_ILLEGAL_ARGUMENT if alias already exists, wrappingKeyAlias does not exist, config
     *   is invalid, maskingKey is missing or present against the format, unwrapping or authentication fails, or the
     *   unwrapped key does not match keyType or params.
     * @exception binder::Status EX_SECURITY if the wrapping key doesn't have UNWRAP_KEY usage.
     * @exception binder::Status EX_UNSUPPORTED_OPERATION if format is not in VaultCapabilities.wrappedKeyFormats.
     * @exception binder::Status EX_ILLEGAL_STATE if no crypto engine is attached.
     * @exception binder::Status EX_SERVICE_SPECIFIC if the vault has reached its key limit.
     * @exception binder::Status EX_SECURITY if extractable is requested and the vault does not allow
     *   extractable keys (VaultCapabilities.extractable).
     */
    KeyDescriptor importWrappedKey(
            in @utf8InCpp String alias,
            in WrappedKeyFormat format,
            in KeyType keyType,
            in byte[] wrappedKeyData,
            in @utf8InCpp String wrappingKeyAlias,
            in @nullable byte[] maskingKey,
            in CryptoConfig config,
            in KeyParameters params);

    // -------------------------------------------------------------------------
    // Flush / persistence
    // -------------------------------------------------------------------------

    /**
     * @brief Flush any pending changes to persistent storage.
     *
     * Ensures all key additions, deletions, and metadata changes are
     * written to the underlying keystore partition and re-authenticated
     * (e.g. HMAC re-signed).
     *
     * @exception binder::Status EX_SERVICE_SPECIFIC if the write fails.
     */
    void flush();

    // -------------------------------------------------------------------------
    // Event listeners
    // -------------------------------------------------------------------------

    /**
     * @brief Register for vault lifecycle events.
     *
     * @param listener The event listener to register.
     * @post listener receives onVaultStateChanged, onKeyExpired, onKeyInvalidated, and onKeyRotated callbacks.
     */
    void registerEventListener(in IKeyVaultEventListener listener);

    /**
     * @brief Unregister a previously registered event listener.
     *
     * @param listener The event listener to unregister.
     */
    void unregisterEventListener(in IKeyVaultEventListener listener);
}
