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
     * The key encrypted with the wrapping key alone: AES Key Wrap
     * (RFC 3394, RFC 5649) with an AES key, or RSA-OAEP with an RSA key.
     * The caller's KeyParameters are bound to the stored key.
     */
    RAW = 0,
    /**
     * Android KeyMint's DER SecureKeyWrapper (android-14,
     * IKeyMintDevice.importWrappedKey()): an AES-256-GCM transport key,
     * encrypted with RSA-OAEP and XORed with a 32-byte masking key, that
     * encrypts the key and authenticates its KeyDescription.
     * Optional; a vault that does not list it rejects it with
     * EX_UNSUPPORTED_OPERATION.
     */
    KEYMINT_SECURE_KEY_WRAPPER = 1,
}
