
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

import com.rdk.hal.drm.DrmMetricGroup;
import com.rdk.hal.drm.HdcpLevels;
import com.rdk.hal.drm.IDrmPluginListener;
import com.rdk.hal.drm.KeyRequest;
import com.rdk.hal.drm.KeySetId;
import com.rdk.hal.drm.KeyStatus;
import com.rdk.hal.drm.KeyType;
import com.rdk.hal.drm.KeyValue;
import com.rdk.hal.drm.NumberOfSessions;
import com.rdk.hal.drm.ProvideProvisionResponseResult;
import com.rdk.hal.drm.ProvisionRequest;
import com.rdk.hal.drm.SecurityLevel;

/**
 * IDrmPlugin is used to interact with a specific DRM plugin created by
 * IDrmFactory::createDrmPlugin().
 *
 * A drm plugin provides methods for obtaining drm keys to be used by a codec
 * to decrypt protected video content.
 */
@VintfStability
interface IDrmPlugin {
    /**
     * Closes a session on the DrmPlugin object and releases its resources, including any loaded keys.
     *
     * @param[in] sessionId The session id the call applies to.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the sessionId is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open (including a second close).
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where the session cannot be closed.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     *
     * @see openSession()
     */
    void closeSession(in byte[] sessionId);

    /**
     * Decrypts the input buffer with the cipher algorithm set by setCipherAlgorithm() and the key selected by keyId.
     *
     * @param[in] sessionId The session id the call applies to.
     * @param[in] keyId The ID of the key to use for decryption.
     * @param[in] input The input data to decrypt.
     * @param[in] iv The initialisation vector to use for decryption.
     *
     * @returns The decrypted output buffer.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if any parameter is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the scheme does not support session crypto.
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where the decrypt operation cannot be performed.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     * @pre setCipherAlgorithm() must have been called for the session.
     *
     * @see setCipherAlgorithm()
     * @see encrypt()
     */
    byte[] decrypt(in byte[] sessionId, in byte[] keyId, in byte[] input, in byte[] iv);

    /**
     * Encrypts the input buffer with the cipher algorithm set by setCipherAlgorithm() and the key selected by keyId.
     *
     * @param[in] sessionId The session id the call applies to.
     * @param[in] keyId The ID of the key to use for encryption.
     * @param[in] input The input data to encrypt.
     * @param[in] iv The initialisation vector to use for encryption.
     *
     * @returns The encrypted output buffer.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if any parameter is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the scheme does not support session crypto.
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where the encrypt operation cannot be performed.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     * @pre setCipherAlgorithm() must have been called for the session.
     *
     * @see setCipherAlgorithm()
     * @see decrypt()
     */
    byte[] encrypt(in byte[] sessionId, in byte[] keyId, in byte[] input, in byte[] iv);

    /**
     * Returns the currently negotiated and maximum supported HDCP levels.
     *
     * For a HDMI source device:
     *
     * The current level is based on the display(s) the device is connected to.
     * If multiple HDCP-capable displays are simultaneously connected to
     * separate interfaces, this method returns the lowest negotiated HDCP level
     * of all interfaces.
     *
     * The maximum HDCP level is the highest level that can potentially be
     * negotiated. It is a constant for any device, i.e. it does not depend on
     * downstream receiving devices that could be connected. For example, if
     * the device has HDCP 1.x keys and is capable of negotiating HDCP 1.x, but
     * does not have HDCP 2.x keys, then the maximum HDCP capability would be
     * reported as 1.x. If multiple HDCP-capable interfaces are present, it
     * indicates the highest of the maximum HDCP levels of all interfaces.
     *
     * For a HDMI sink device:
     *
     * On a Smart TV where the SoC is wired directly to the internal panel,
     * the DRM stack typically reports the Maximum Security Level the hardware can
     * attest to.
     *
     * This method should only be used for informational purposes, not for
     * enforcing compliance with HDCP requirements. Trusted enforcement of HDCP
     * policies must be handled by the DRM system.
     *
     * Clients shall not poll this method; if polling is unavoidable it shall be at a rate with very low
     * performance impact on the system.
     *
     * @note The HDMI interface is the authoritative source of HDCP state. A plugin that does not support
     *     HDCP queries shall return ERROR_DRM_CANNOT_HANDLE (not supported), and the client shall then use
     *     the HDMI interface. @see getHDCPCurrentVersion(),getHDCPReceiverVersion()
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     ERROR_DRM_CANNOT_HANDLE if HDCP level queries are not supported by the plugin.
     *
     */
    HdcpLevels getHdcpLevels();

    /**
     * Obtains an opaque key request blob to deliver to the licence server. A key request/response
     * exchange occurs between the app and a licence server to obtain the keys required to decrypt the content.
     *
     * @param[in] scope Either a sessionId or a keySetId, depending on the keyType. When the keyType is
     *     OFFLINE or STREAMING, scope must be the sessionId the keys will be provided to. When the keyType
     *     is RELEASE, scope must be the keySetId of the keys being released.
     *
     * @param[in] initData Container-specific data, interpreted according to mimeType. It could contain, for
     *     example, the content ID, key ID or other data from the content metadata required to generate the
     *     key request. Must be empty when keyType is RELEASE.
     * @param[in] mimeType The mime type of the content.
     * @param[in] keyType Whether the keys are for streaming, offline use or a release.
     * @param[in] optionalParameters Additional message parameters passed to the licence server.
     *
     * @returns The KeyRequest containing the opaque request, its type and the default licence server URL.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if scope is empty or any parameter is invalid (including an unrecognised keyType).
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open (STREAMING/OFFLINE).
     *     ERROR_DRM_NOT_PROVISIONED if the device requires provisioning first.
     *     ERROR_DRM_CANNOT_HANDLE if getKeyRequest is not supported at the time of the call.
     *     ERROR_DRM_RESOURCE_CONTENTION if crypto resources are temporarily exceeded and a retry is likely to succeed.
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where a key request cannot be generated.
     *
     * @pre For STREAMING and OFFLINE, the session identified by scope must be open (see openSession()).
     * @pre The device must be provisioned if the scheme requires it.
     *
     * @see provideKeyResponse()
     */
    KeyRequest getKeyRequest(in byte[] scope, in byte[] initData, in @utf8InCpp String mimeType, in KeyType keyType,
        in KeyValue[] optionalParameters);

    /**
     * Returns the plugin-specific metrics. Multiple metric groups may be returned in one call.
     * The scope and definition of the metrics is defined by the plugin.
     *
     * @returns The collection of metric groups provided by the plugin.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     ERROR_DRM_INVALID_STATE if the plugin does not provide metrics.
     *
     */
    List<DrmMetricGroup> getMetrics();

    /**
     * Returns the current number of open sessions and the maximum number of sessions that may be
     * opened simultaneously among all DRM instances for the active DRM scheme.
     *
     * @returns The NumberOfSessions parcelable.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     ERROR_DRM_INVALID_STATE if the plugin is uninitialised or the count cannot be queried.
     *
     */
    NumberOfSessions getNumberOfSessions();

    /**
     * Reads a byte array property value given the property name.
     *
     * A drm scheme can have properties that are settable and readable by an app. The forms of
     * property access depend on the data type of the property.
     *
     * Standard properties:
     *   "vendor" [string] identifies the maker of the drm scheme.
     *   "version" [string] identifies the version of the drm scheme.
     *   "description" [string] describes the drm scheme.
     *   "deviceUniqueId" [byte array] the device unique identifier established during device
     *   provisioning, which uniquely identifies each device.
     *
     * Additional property names are vendor-defined; refer to the DRM provider documentation.
     *
     * @param[in] propertyName The name of the property (case sensitive).
     *
     * @returns The property value.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the property name is unknown or invalid.
     *     ERROR_DRM_CANNOT_HANDLE if the property is not supported.
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where the property cannot be obtained.
     *
     * @see getPropertyString()
     * @see setPropertyByteArray()
     */
    byte[] getPropertyByteArray(in @utf8InCpp String propertyName);

    /**
     * Reads a string property value given the property name.
     *
     * A drm scheme can have properties that are settable and readable by an app. The forms of
     * property access depend on the data type of the property.
     *
     * Standard properties:
     *   "vendor" [string] identifies the maker of the drm scheme.
     *   "version" [string] identifies the version of the drm scheme.
     *   "description" [string] describes the drm scheme.
     *   "deviceUniqueId" [byte array] the device unique identifier established during device
     *   provisioning, which uniquely identifies each device.
     *
     * Additional property names are vendor-defined; refer to the DRM provider documentation.
     *
     * @param[in] propertyName The name of the property (case sensitive).
     *
     * @returns The property value.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     ERROR_DRM_CANNOT_HANDLE if the property is unknown or not supported.
     *     BAD_VALUE if the property name is invalid.
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where the property cannot be obtained.
     *
     * @see getPropertyByteArray()
     * @see setPropertyString()
     */
    @utf8InCpp String getPropertyString(in @utf8InCpp String propertyName);

    /**
     * Obtains an opaque provisioning request blob to deliver to the provisioning server. A provision
     * request/response exchange occurs between the app and a provisioning server to retrieve a device certificate.
     *
     * @param[in] certificateType The type of certificate requested, e.g. "X.509".
     * @param[in] certificateAuthority Identifies the certificate authority, an entity which issues digital
     *     certificates for use by other parties.
     *
     * @returns The ProvisionRequest parcelable.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     ERROR_DRM_CANNOT_HANDLE if the drm scheme does not require provisioning.
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where the provision request cannot be generated.
     *     ERROR_DRM_RESOURCE_CONTENTION if crypto resources are temporarily exceeded and a retry is likely to succeed.
     *
     * @see provideProvisionResponse()
     */
    ProvisionRequest getProvisionRequest(
        in @utf8InCpp String certificateType, in @utf8InCpp String certificateAuthority);

    /**
     * Returns the current security level of a session. A session has an initial security level
     * determined by the robustness of the DRM system's implementation on the device.
     *
     * @param[in] sessionId The session id the call applies to.
     *
     * @returns The current security level for the session.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the sessionId is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_INVALID_STATE if the security level cannot be queried.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     *
     * @see openSession()
     */
    SecurityLevel getSecurityLevel(in byte[] sessionId);

    /**
     * Opens a new session at a requested security level and returns its session ID. The security level
     * represents the robustness of the device's DRM implementation. By default, sessions are opened at the
     * native security level of the device, which is the maximum level that can be supported. Overriding the
     * security level is necessary when the decrypted frames need to be manipulated, such as for image
     * compositing. The requested level must be equal to or lower than the native level. If the requested level
     * is not supported, the next lower supported security level is used. The level can be queried using
     * getSecurityLevel().
     *
     * @param[in] securityLevel The requested security level.
     *
     * @returns The opaque, non-empty session ID.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     ERROR_DRM_RESOURCE_BUSY if the maximum number of sessions is already open.
     *     ERROR_DRM_NOT_PROVISIONED if the device requires provisioning before a session can be opened.
     *     ERROR_DRM_INVALID_STATE if the plugin cannot open a session.
     *
     * @pre The number of open sessions must be below the maximum reported by getNumberOfSessions().
     *
     * @see closeSession()
     * @see getSecurityLevel()
     */
    byte[] openSession(in SecurityLevel securityLevel);

    /**
     * Provides the licence server's key response to the Drm plugin and loads the keys.
     *
     * @param[in] scope A sessionId or a keySetId depending on the type of the response. Set to the sessionId
     *     when the response is for a streaming or offline key request, and to the keySetId when the response is
     *     for a release request.
     * @param[in] response The response from the key server being provided to the drm HAL.
     *
     * @returns A KeySetId that can be used to later restore the keys to a new session when the response is for
     *     an offline key request.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if scope or response is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_NOT_PROVISIONED if the device requires provisioning before it can handle the key response.
     *     ERROR_DRM_DEVICE_REVOKED if the device has been disabled by the licence policy.
     *     ERROR_DRM_CANNOT_HANDLE if provideKeyResponse is not supported at the time of the call.
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where a key response cannot be handled.
     *
     * @pre For streaming and offline responses, the session identified by scope must be open and getKeyRequest() must have been called for it.
     *
     * @see getKeyRequest()
     */
    KeySetId provideKeyResponse(in byte[] scope, in byte[] response);

    /**
     * Provides the provisioning server's response to the Drm HAL. The HAL implementation must process the
     * response and store the provisioned credentials.
     *
     * @param[in] response The opaque provisioning response received by the app from a provisioning server.
     *
     * @returns The ProvideProvisionResponseResult parcelable, which contains the public certificate and
     *     encrypted private key that can be used by signRSA() to compute an RSA signature on a message.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the response is empty or invalid, or is stale, repeated or unsolicited.
     *     ERROR_DRM_DEVICE_REVOKED if the device has been disabled by the licence policy.
     *     ERROR_DRM_CANNOT_HANDLE if the drm scheme does not require provisioning.
     *     ERROR_DRM_INVALID_STATE if the HAL is in a state where the provision response cannot be handled.
     *
     * @pre The response must correspond to a previous getProvisionRequest() on this plugin.
     *
     * @see getProvisionRequest()
     */
    ProvideProvisionResponseResult provideProvisionResponse(in byte[] response);

    /**
     * Requests an informative description of the licence for the session as {name, value} pairs. Since DRM
     * licence policies vary by vendor, the field names are determined by each DRM vendor. Refer to the DRM
     * provider documentation for the field names of a particular drm scheme.
     *
     * @param[in] sessionId The session id the call applies to.
     *
     * @returns A list of name value pairs describing the licence.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the sessionId is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_INVALID_STATE if the key status cannot be queried.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     */
    List<KeyValue> queryKeyStatus(in byte[] sessionId);

    /**
     * Removes the current keys from a session.
     *
     * @param[in] sessionId The session id the call applies to.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the sessionId is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the scheme does not support removing keys.
     *     ERROR_DRM_INVALID_STATE if the keys cannot be removed.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     *
     * @see provideKeyResponse()
     */
    void removeKeys(in byte[] sessionId);

    /**
     * Checks whether the specified mime type and security level require a secure decoder component.
     * Query this after a session is created, using its security level. If required, the decoder and its
     * AVBuffer pool must be initialised in secure mode, otherwise decryption and content access will fail.
     *
     * @param[in] mime The content mime type.
     * @param[in] level The requested security level.
     *
     * @returns true if and only if a secure decoder is required for the mime type and security level.
     *     An unknown mime type or unsupported level returns false.
     *
     * This call does not fail with EX_SERVICE_SPECIFIC.
     *
     */
    boolean requiresSecureDecoder(in @utf8InCpp String mime, in SecurityLevel level);

    /**
     * Sets the cipher algorithm to be used for the specified session by encrypt() and decrypt().
     *
     * @param[in] sessionId The session id the call applies to.
     * @param[in] algorithm The algorithm to use. The string conforms to JCA Standard Names for Cipher
     *     Transforms and is case insensitive, for example "AES/CBC/PKCS5Padding" or "AES/CTR/NoPadding".
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if sessionId or algorithm is empty, invalid or not a supported algorithm.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the scheme does not support session crypto.
     *     ERROR_DRM_INVALID_STATE if the algorithm cannot be set.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     *
     * @see encrypt()
     * @see decrypt()
     */
    void setCipherAlgorithm(in byte[] sessionId, in @utf8InCpp String algorithm);

    /**
     * Sets the listener for the drm plugin. This allows the drm HAL to make asynchronous calls back to the client.
     *
     * Only one listener is active; a new listener replaces the previous one, which receives no further
     * callbacks. A null listener unregisters the current listener. There is no separate unregister API:
     * the listener is released automatically when the plugin is closed, after which no callbacks are made.
     *
     * @param[in] listener The IDrmPluginListener instance to receive the events, or null to unregister.
     *
     * This call does not fail with EX_SERVICE_SPECIFIC.
     *
     * The listener applies to the plugin instance and does not require an open session.
     */
    void setListener(in IDrmPluginListener listener);

    /**
     * Sets the MAC algorithm to be used for computing hashes in a session by sign() and verify().
     *
     * @param[in] sessionId The session id the call applies to.
     * @param[in] algorithm The algorithm to use. The string conforms to JCA Standard Names for Mac Algorithms
     *     and is case insensitive, for example "HmacSHA256".
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if sessionId or algorithm is empty, invalid or not a supported algorithm.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the scheme does not support session crypto.
     *     ERROR_DRM_INVALID_STATE if the algorithm cannot be set.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     *
     * @see sign()
     * @see verify()
     */
    void setMacAlgorithm(in byte[] sessionId, in @utf8InCpp String algorithm);

    /**
     * Sets the playback id of a drm session. The playback id can be used to join drm session metrics
     * with metrics from other low level media components, e.g. codecs, or from the high level player.
     *
     * @param[in] sessionId The drm session id.
     * @param[in] playbackId The high level playback id. An opaque UTF-8 string provided by the caller and
     *     unique per playback (for example a UUID). The HAL does not enforce uniqueness; the caller is
     *     responsible for it.
     *     A repeated call for the same session replaces the previous value.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the sessionId is empty.
     *     ERROR_DRM_SESSION_NOT_OPENED if the drm session cannot be found.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     *
     * @see getMetrics()
     */
    void setPlaybackId(in byte[] sessionId, in @utf8InCpp String playbackId);

    /**
     * Writes a byte array property value given the property name. Writable properties are provider-specific.
     *
     * @param[in] propertyName The name of the property (case sensitive).
     * @param[in] value The value to write.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the property name is invalid or the property is immutable (e.g. "deviceUniqueId").
     *     ERROR_DRM_CANNOT_HANDLE if the property is not supported.
     *     ERROR_DRM_INVALID_STATE if the property cannot be set.
     *
     * @see getPropertyByteArray()
     */
    void setPropertyByteArray(in @utf8InCpp String propertyName, in byte[] value);

    /**
     * Writes a string property value given the property name. Writable properties are provider-specific.
     *
     * @param[in] propertyName The name of the property (case sensitive).
     * @param[in] value The value to write.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if the property name is unknown or the property is immutable (e.g. "vendor", "version", "description").
     *     ERROR_DRM_CANNOT_HANDLE if the property is not supported.
     *     ERROR_DRM_INVALID_STATE if the property cannot be set.
     *
     * @see getPropertyString()
     */
    void setPropertyString(in @utf8InCpp String propertyName, in @utf8InCpp String value);

    /**
     * Computes a signature over the message using the mac algorithm set by setMacAlgorithm() and the key selected by keyId.
     *
     * @param[in] sessionId The session id the call applies to.
     * @param[in] keyId The ID of the key to use for signing.
     * @param[in] message The message to compute a signature over.
     *
     * @returns The signature computed over the message.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if any parameter is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the scheme does not support session crypto.
     *     ERROR_DRM_INVALID_STATE if the sign operation cannot be performed.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     * @pre setMacAlgorithm() must have been called for the session.
     *
     * @see setMacAlgorithm()
     * @see verify()
     */
    byte[] sign(in byte[] sessionId, in byte[] keyId, in byte[] message);

    /**
     * Computes an RSA signature on the message using the specified algorithm.
     *
     * @param[in] sessionId The session id the call applies to.
     * @param[in] algorithm The signing algorithm, such as "RSASSA-PSS-SHA1" or "PKCS1-BlockType1".
     * @param[in] message The message to compute the signature on.
     * @param[in] wrappedKey The private key returned by provideProvisionResponse().
     *
     * @returns The signature computed over the message.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if any parameter is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the scheme does not support RSA signing.
     *     ERROR_DRM_INVALID_STATE if the signRSA operation cannot be performed.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     * @pre The device must have been provisioned (see provideProvisionResponse()).
     *
     * @see provideProvisionResponse()
     */
    byte[] signRSA(in byte[] sessionId, in @utf8InCpp String algorithm, in byte[] message, in byte[] wrappedKey);

    /**
     * Computes a hash of the message using the mac algorithm set by setMacAlgorithm() and the key selected by
     * keyId, and compares it with the expected signature.
     *
     * @param[in] sessionId The session id the call applies to.
     * @param[in] keyId The ID of the key to use for verification.
     * @param[in] message The message to compute a hash of.
     * @param[in] signature The signature to verify.
     *
     * @returns true if the signature is verified positively, false otherwise.
     *
     * @exception binder::Status::Exception::EX_SERVICE_SPECIFIC Carries a `Status` value:
     *     BAD_VALUE if any parameter is empty or invalid.
     *     ERROR_DRM_SESSION_NOT_OPENED if the session is not open.
     *     ERROR_DRM_CANNOT_HANDLE if the scheme does not support session crypto.
     *     ERROR_DRM_INVALID_STATE if the verify operation cannot be performed.
     *
     * @pre The session identified by sessionId must be open (see openSession()).
     * @pre setMacAlgorithm() must have been called for the session.
     *
     * @see setMacAlgorithm()
     * @see sign()
     */
    boolean verify(in byte[] sessionId, in byte[] keyId, in byte[] message, in byte[] signature);
}
