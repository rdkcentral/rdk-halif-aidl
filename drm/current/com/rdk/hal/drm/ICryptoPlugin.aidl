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
import com.rdk.hal.drm.DecryptArgs;

/**
 * ICryptoPlugin is the HAL for vendor-provided crypto plugins.
 *
 * It allows crypto sessions to be opened and operated on, to
 * load crypto keys for a codec to decrypt protected video content.
 */
@VintfStability
interface ICryptoPlugin {
    /**
     * Decrypts an array of subsamples from the source memory buffer to the destination memory buffer.
     *
     * Decrypt is a synchronous call. After decryption the source AVBuffer must be recycled/freed by the caller.
     * This approach is the same as Android and is unlike other RDK-E AIDL HALs where the HAL component consumes
     * and frees buffers.
     *
     * @param[in] args The decrypt arguments: key, initialisation vector, crypto mode and pattern, subsamples, and
     *     the source and destination AVBuffer handles.
     *
     * @returns The number of decrypted bytes.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     ERROR_DRM_SESSION_NOT_OPENED if the decrypt session is not open.
     *     ERROR_DRM_NO_LICENSE if no licence keys have been loaded.
     *     ERROR_DRM_LICENSE_EXPIRED if the licence keys have expired.
     *     ERROR_DRM_INSUFFICIENT_SECURITY if the security level of the device is not sufficient for the licence policy.
     *     ERROR_DRM_INSUFFICIENT_OUTPUT_PROTECTION if required output protections are not active.
     *     ERROR_DRM_FRAME_TOO_LARGE if the frame exceeds the size of the secure output buffer.
     *     ERROR_DRM_RESOURCE_BUSY if the resources required to perform the decryption are not available.
     *     ERROR_DRM_INVALID_STATE if the device cannot perform decryption.
     *     ERROR_DRM_DECRYPT if the decrypt operation fails.
     *     ERROR_DRM_CANNOT_HANDLE in other failure cases.
     *
     * @pre For encrypted data, an open session must be associated with this crypto plugin, either at creation or by
     *     calling setMediaDrmSession().
     * @pre For encrypted data, the key for the key ID must have been loaded with IDrmPlugin::provideKeyResponse().
     *
     * @see setMediaDrmSession()
     */
    int decrypt(in DecryptArgs args);

    /**
     * Notifies a plugin of the currently configured resolution.
     *
     * @param[in] width The display resolution's width.
     * @param[in] height The display resolution's height.
     */
    void notifyResolution(in int width, in int height);

    /**
     * Checks whether the specified mime type requires a secure decoder component.
     *
     * Video: video/avc (H.264), video/hevc (H.265), video/x-vnd.on2.vp9, video/av1, video/mp4v-es
     * Audio: audio/mp4a-latm (AAC), audio/ac3, audio/eac3, audio/vnd.dts, audio/opus
     *
     * @param[in] mime The content mime type.
     *
     * @returns true only if a secure decoder is required for the mime type. An unknown mime type returns false.
     *
     * This call does not fail with EX_SERVICE_SPECIFIC.
     */
    boolean requiresSecureDecoderComponent(in @utf8InCpp String mime);

    /**
     * Associates a mediadrm session with this crypto session.
     *
     * The session (if known) can be passed in at creation, or this call can be used. The sessionId can change if
     * there is a key change.
     *
     * An empty sessionId clears the session association.
     *
     * @param[in] sessionId The MediaDrm session ID to associate with this crypto session.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the operation is not supported by the drm scheme.
     *
     * @pre If sessionId is not empty, it must identify an open session on the IDrmPlugin of the same scheme.
     *
     * @see decrypt()
     */
    void setMediaDrmSession(in byte[] sessionId);
}
