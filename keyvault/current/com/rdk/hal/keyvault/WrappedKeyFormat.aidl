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

/**
 * @brief Format of a wrapped key passed to IKeyVaultController.importWrappedKey().
 *
 * The caller names the format; the vault never guesses it from the bytes.
 * VaultCapabilities.wrappedKeyFormats lists the formats a vault accepts.
 */
@VintfStability
@Backing(type="int")
enum WrappedKeyFormat {
    /**
     * The key encrypted with the wrapping key alone: AES Key Wrap with an
     * AES key (RFC 3394, CryptoConfig.blockMode KW, or RFC 5649 with
     * padding, KWP), or RSA-OAEP with an RSA key. The caller names the
     * variant in config; the vault never tries one after the other.
     * The caller's KeyParameters are bound to the stored key.
     */
    RAW = 0,
    /**
     * A DER SecureKeyWrapper, for keys provisioned to a device by a server:
     *
     *   SecureKeyWrapper ::= SEQUENCE {
     *       version               INTEGER,       -- 0
     *       encryptedTransportKey OCTET STRING,  -- RSA-OAEP with the wrapping key
     *       initializationVector  OCTET STRING,  -- 12 bytes
     *       keyDescription        KeyDescription,
     *       encryptedKey          OCTET STRING,  -- AES-256-GCM
     *       tag                   OCTET STRING   -- GCM tag
     *   }
     *   KeyDescription ::= SEQUENCE {
     *       keyFormat INTEGER,                   -- 0 SubjectPublicKeyInfo, 1 PKCS#8, 3 raw
     *       keyParams AuthorizationList          -- the key's parameters
     *   }
     *
     * The transport key is the decrypted encryptedTransportKey XORed with
     * the 32-byte masking key. It decrypts encryptedKey, with the DER
     * keyDescription as the GCM additional data, so the key's parameters
     * are authenticated with it. Optional; a vault that does not list it
     * rejects it with EX_UNSUPPORTED_OPERATION.
     */
    SECURE_KEY_WRAPPER = 1,
}
