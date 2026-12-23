/*
 * If not stated otherwise in this file or this component's LICENSE file the
 * following copyright and licenses apply:
 *
 * Copyright 2025 RDK Management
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
 *
 * -------------------------------------------------------------------
 * This file is derived from Android 16 drm interface definitions:
 *
 * https://android.googlesource.com/platform/hardware/interfaces/+/refs/tags/android-16.0.0_r4/drm/aidl/android/hardware/drm
 *
 * Copyright (C) 2021 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0.
 * -------------------------------------------------------------------
 */

package com.rdk.hal.drm;

import com.rdk.hal.drm.CryptoSchemes;
import com.rdk.hal.drm.Uuid;

/**
 * IDrmFactory is the main entry point for interacting with a vendor's
 * drm HAL to create drm plugin instances. A drm plugin instance
 * creates drm sessions which are used to obtain keys for a crypto
 * session so it can decrypt protected video content.
 */
@VintfStability
interface IDrmFactory {
    /**
     * Creates a drm plugin instance for the specified uuid.
     *
     * @param[in] uuid Uniquely identifies the drm scheme. Must be one of the uuids returned by
     *     getSupportedCryptoSchemes(). See http://dashif.org/identifiers/protection for uuid assignments.
     * @param[in] appPackageName Identifies the package name of the calling application.
     *
     * @returns A DRM plugin instance if successful, or null if not created.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the uuid is not supported by this factory.
     *     ERROR_DRM_CANNOT_HANDLE if the plugin cannot be created.
     *
     * @see getSupportedCryptoSchemes()
     */
    @nullable com.rdk.hal.drm.IDrmPlugin createDrmPlugin(in Uuid uuid, in @utf8InCpp String appPackageName);

    /**
     * Creates a crypto plugin for the specified uuid and scheme-specific initialisation data.
     *
     * If initData is empty, no session is linked; one can be linked later with ICryptoPlugin::setMediaDrmSession().
     *
     * @param[in] uuid Uniquely identifies the drm scheme. Must be one of the uuids returned by
     *     getSupportedCryptoSchemes(). See http://dashif.org/identifiers/protection for uuid assignments.
     * @param[in] initData Scheme-specific init data. It can (if known) contain the SessionId created by
     *     IDrmPlugin::openSession(), otherwise a byte array of zero length.
     *
     * @returns A crypto plugin instance if successful, or null if not created.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the uuid is not supported by this factory.
     *     ERROR_DRM_SESSION_NOT_OPENED if initData contains a SessionId that is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the plugin cannot be created.
     *
     * @pre If initData is not empty, the session it identifies must be open (see IDrmPlugin::openSession()).
     *
     * @see createDrmPlugin(), getSupportedCryptoSchemes(), IDrmPlugin::openSession(),
     *     ICryptoPlugin::setMediaDrmSession()
     */
    @nullable com.rdk.hal.drm.ICryptoPlugin createCryptoPlugin(in Uuid uuid, in byte[] initData);

    /**
     * Returns the crypto schemes supported by this HAL.
     *
     * @returns The uuids (as listed for the scheme in the HAL Feature Profile) and supported content types. Each
     *     uuid can be used as input to createDrmPlugin() and createCryptoPlugin(). An empty list is valid and means no
     *     scheme is supported.
     *
     * This call does not fail with EX_SERVICE_SPECIFIC. If the Binder status is not OK (for example
     * EX_TRANSACTION_FAILED or STATUS_DEAD_OBJECT) the returned value is not valid and shall be ignored by the client.
     */
    CryptoSchemes getSupportedCryptoSchemes();
}
