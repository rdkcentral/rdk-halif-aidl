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

import com.rdk.hal.cryptoengine.Algorithm;
import com.rdk.hal.cryptoengine.BlockMode;
import com.rdk.hal.cryptoengine.Digest;
import com.rdk.hal.cryptoengine.EcCurve;
import com.rdk.hal.cryptoengine.KeyDerivation;
import com.rdk.hal.cryptoengine.PaddingMode;
import com.rdk.hal.cryptoengine.SecurityLevel;

/**
 * @brief Capabilities of a crypto engine instance.
 *
 * Returned by ICryptoEngine.getCapabilities() to allow callers to
 * introspect what the engine supports on this platform.
 */
@VintfStability
parcelable EngineCapabilities {
    /** HAL version string. */
    @utf8InCpp String halVersion;
    /** Security level of this engine (SOFTWARE or TEE). */
    SecurityLevel securityLevel = SecurityLevel.SOFTWARE;
    /** Supported algorithms. */
    Algorithm[] algorithms = {};
    /** Supported block modes. */
    BlockMode[] blockModes = {};
    /** Supported digests. */
    Digest[] digests = {};
    /** Supported key sizes in bits. */
    int[] keySizes = {};
    /** Maximum concurrent operations. */
    int maxConcurrentOperations = 0;
    /** Whether hardware crypto acceleration is available. */
    boolean hardwareAccelerated = false;
    /**
     * Largest ciphertext, in bytes, one streaming authenticated decryption
     * (AES-GCM, ChaCha20-Poly1305) accepts. The engine holds the whole
     * message until the tag verifies; see ICryptoOperation.update().
     * finish() returns the whole plaintext in one Binder reply, so an
     * implementation shall set this limit so that reply stays within the
     * Binder transaction buffer (under 1 MiB by default in libbinder).
     * The reference value is 262144 (256 KiB).
     */
    int maxAeadDecryptBytes = 0;
    /** Supported padding modes. */
    PaddingMode[] paddingModes = {};
    /** Supported EC curves. */
    EcCurve[] ecCurves = {};
    /**
     * Supported key derivation functions. Optional ones (NFLX_DH, CMAC_KDF)
     * are listed only when the platform offers them; see the HFP.
     */
    KeyDerivation[] keyDerivations = {};
}
