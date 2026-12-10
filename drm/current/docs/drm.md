# DRM HAL

## Overview



The DRM (Digital Rights Management) HAL provides a platform-independent interface for managing content protection and secure media playback. It allows middleware and media services to interact with vendor-specific DRM implementations whilst maintaining a consistent interface across diverse hardware platforms. This abstraction enables secure content delivery, licence management, and cryptographic operations for protected media streams.

This DRM interface definition is almost identical to Android 16's DRM and Crypto Plugin interfaces. Usage of the Plugins and discovery by the RDK framework is identical.
This approach minimises SoC vendor (and DRM vendor) effort by using a model that is well known and understood, thereby reducing bring-up and maintenance issues.
See: https://source.android.com/docs/core/media/drm#drm-plugin-details
In principle the same Android VTS approach can be applied early in SoC bring up.

The significant differences:
- AVBuffer for the input and output buffers.
- No support for legacy "secure stop"
- No support required for "offline keys" - REQUIREMENT UNDER REVIEW

---

!!! info "References"
    |||
    |-|-|
    |**Interface Definition**|[drm/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/main/drm/current)|
    |**Interface Version**|`current`|
    |**HAL Interface Type**|[AIDL and Binder](../introduction/aidl_and_binder.md)|

!!! tip "Related Pages"
    - [HAL Interface Overview](../key_concepts/hal/hal_interfaces.md)
    - [HAL Feature Profile](../key_concepts/hal/hal_feature_profiles.md)

---

## Functional Overview

The DRM HAL is responsible for:

- Managing DRM sessions and secure media pipelines.
- Processing licence requests and responses.
- Providing cryptographic operations for content decryption.
- Supporting multiple DRM schemes (e.g., PlayReady, Widevine).
- Reporting DRM capabilities, security levels, and HDCP status.
- Handling device provisioning and certificate management.

The interface design follows a factory pattern: `IDrmFactory` is the entry point, creating `IDrmPlugin` instances (for key and session management) and `ICryptoPlugin` instances (for content decryption). A session ID created by `IDrmPlugin` is passed to `ICryptoPlugin` to cryptographically link the DRM session to the decryption context.

---

## Implementation Requirements

| #            | Requirement                                                                  | Comments                           |
|--------------|-------------------------------------------------------------------------------|------------------------------------|
| HAL.DRM.1    | Each DRM scheme shall register an `IDrmFactory` instance using the format `com.rdk.hal.drm.IDrmFactory/<instanceName>`. | The `<instanceName>` is vendor-defined (e.g. `clearkey`, `widevine`, `playready`). Multiple unique instanceNames may be registered simultaneously. |
| HAL.DRM.2    | The service shall support DRM capabilities as declared in the HFP.           | Validated via `IDrmFactory.getSupportedCryptoSchemes()`. |
| HAL.DRM.3    | The service shall maintain secure media pipelines for protected content.     | Security level enforcement via `SecurityLevel`. |
| HAL.DRM.4    | The service shall support licence acquisition and renewal.                   | Via `IDrmPlugin.getKeyRequest()` and `IDrmPlugin.provideKeyResponse()`. |
| HAL.DRM.5    | The service shall provide cryptographic operations for content decryption.   | Via `ICryptoPlugin.decrypt()`. Support for multiple DRM schemes via UUID. |

---

## Interface Definitions

### Interfaces

| AIDL File                  | Description                                                                 |
|----------------------------|-----------------------------------------------------------------------------|
| `IDrmFactory.aidl`         | Entry-point factory; creates `IDrmPlugin` and `ICryptoPlugin` instances     |
| `IDrmPlugin.aidl`          | DRM plugin; session lifecycle, key requests, provisioning, and properties   |
| `ICryptoPlugin.aidl`       | Crypto plugin; content decryption and secure decoder configuration          |
| `IDrmPluginListener.aidl`  | Callback interface for DRM events (key expiry, key status changes)          |

### Enumerations

| AIDL File              | Description                                           |
|------------------------|-------------------------------------------------------|
| `DrmErrors.aidl`       | DRM error codes used in implicit error reporting      |
| `EventType.aidl`       | DRM event types delivered via `IDrmPluginListener`    |
| `HdcpLevel.aidl`       | Individual HDCP level values                          |
| `KeyRequestType.aidl`  | Key request types: initial, renewal, or release       |
| `KeyStatusType.aidl`   | Key status types: usable, expired, output not allowed, etc. |
| `KeyType.aidl`         | Key types: streaming, offline, or release             |
| `Mode.aidl`            | Cipher modes: CBC or CTR                              |
| `SecurityLevel.aidl`   | DRM security levels (e.g. SW_SECURE_CRYPTO, HW_SECURE_ALL) |

### Parcelables

| AIDL File                          | Description                                                      |
|------------------------------------|------------------------------------------------------------------|
| `CryptoSchemes.aidl`               | List of supported crypto scheme UUIDs and content types          |
| `DecryptArgs.aidl`                 | Arguments bundle for `ICryptoPlugin.decrypt()`                   |
| `DrmMetric.aidl`                   | A single DRM diagnostic metric                                   |
| `DrmMetricGroup.aidl`              | A named group of DRM metrics                                     |
| `DrmMetricNamedValue.aidl`         | A named value within a DRM metric                                |
| `DrmMetricValue.aidl`              | Typed value (int, double, string) within a DRM metric            |
| `HdcpLevels.aidl`                  | Current and maximum negotiated HDCP levels                       |
| `KeyRequest.aidl`                  | Opaque key request blob returned by `getKeyRequest()`            |
| `KeySetId.aidl`                    | Identifies a set of keys for offline licence use                 |
| `KeyStatus.aidl`                   | Key identifier paired with its current `KeyStatusType`           |
| `KeyValue.aidl`                    | Key-value string pair for optional parameters                    |
| `NumberOfSessions.aidl`            | Current open session count and maximum supported sessions        |
| `Pattern.aidl`                     | Encryption pattern (skip and encrypt block counts for CBC-CTS)   |
| `ProvideProvisionResponseResult.aidl` | Result of `provideProvisionResponse()` (certificate, wrapped key) |
| `ProvisionRequest.aidl`            | Opaque provisioning request blob                                 |
| `Status.aidl`                      | DRM operation status code                                        |
| `SubSample.aidl`                   | Clear and encrypted byte counts for one subsample                |
| `SupportedContentType.aidl`        | Mime type and security level for a supported content type        |
| `Uuid.aidl`                        | 128-bit UUID identifying a DRM scheme                            |

---

## Initialization

The DRM HAL service is registered at system boot via a systemd unit, typically named `hal-drm.service`.

At startup:

1. The service process is launched by systemd.
2. Each `IDrmFactory` implementation registers itself with the AIDL Service Manager using the format:

    ```
    com.rdk.hal.drm.IDrmFactory/<instanceName>
    ```

    where `<instanceName>` is a vendor-defined identifier for the DRM scheme, for example:

    | InstanceName | DRM scheme |
    |---|---|
    | `clearkey` | ClearKey (built-in) |
    | `widevine` | Google Widevine |
    | `playready` | Microsoft PlayReady |
    | `default` | Platform default scheme |

    Multiple `IDrmFactory` instances may be registered simultaneously — one per supported DRM scheme. Clients discover available schemes by calling `getSupportedCryptoSchemes()` on each registered factory.

3. Implementation-specific initialisation may occur, such as:
   - Loading DRM scheme libraries (PlayReady, Widevine, etc.).
   - Initialising secure execution environments (TEE, TrustZone).
   - Establishing communication with hardware security modules.
   - Verifying platform security credentials.

Once registered, the service is expected to remain available for the lifetime of the system.

---

## Product Customisation

- Supported DRM schemes are declared via `IDrmFactory.getSupportedCryptoSchemes()`, which returns a `CryptoSchemes` parcelable containing supported UUIDs and content types.
- A platform may implement support for specific DRM systems depending on:
  - Hardware security capabilities (TEE, secure boot, hardware keys).
  - Licensing agreements with DRM vendors.
  - Security certification levels (e.g., Widevine L1/L3).
- Platform-specific policies are reflected in:
  - The `SecurityLevel` returned by `IDrmPlugin.getSecurityLevel()`, and
  - The HAL Feature Profile (HFP) YAML for static configuration.

---

## System Context

```mermaid
flowchart TD
    Client[Media Pipeline] -->|Scheme Discovery / Plugin Creation| DrmFactory[IDrmFactory]
    DrmFactory -->|createDrmPlugin| DrmPlugin[IDrmPlugin]
    DrmFactory -->|createCryptoPlugin| CryptoPlugin[ICryptoPlugin]
    DrmPlugin -->|Session ID| CryptoPlugin
    DrmPlugin -->|Licence Operations| Network[Network Stack]
    DrmPlugin -->|Secure Operations| TEE[Trusted Execution Environment]
    CryptoPlugin -->|Decrypt| TEE
    DrmPlugin -->|Key Storage| SecureStorage[Secure Storage]

    classDef background fill:#121212,stroke:none,color:#E0E0E0;
    classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#E0E0E0;
    classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
    classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
    classDef default fill:#1E1E1E,stroke:#E0E0E0,stroke-width:1px,color:#E0E0E0;

    Client:::blue
    DrmFactory:::wheat
    DrmPlugin:::wheat
    CryptoPlugin:::wheat
    TEE:::green
    Network:::green
    SecureStorage:::green
```

* **Media Pipeline**: RDK media framework or streaming client.
* **IDrmFactory**: Entry-point binder service; instantiates DRM and crypto plugins.
* **IDrmPlugin**: Manages DRM sessions, key requests, provisioning, and properties.
* **ICryptoPlugin**: Performs content decryption within the secure execution environment.
* **Trusted Execution Environment**: Secure execution context for cryptographic operations.
* **Network Stack**: For licence server communication.
* **Secure Storage**: Persistent storage for keys and credentials.

---

## Resource Management

- Multiple `IDrmFactory` instances are registered — one per supported DRM scheme — each under `com.rdk.hal.drm.IDrmFactory/<instanceName>`. They create per-scheme plugin instances on demand.
- `IDrmFactory.createDrmPlugin(uuid, appPackageName)` returns an `IDrmPlugin` for the specified DRM scheme.
- `IDrmFactory.createCryptoPlugin(uuid, initData)` returns an `ICryptoPlugin` for content decryption.
- `IDrmPlugin` manages one or more sessions identified by opaque `byte[] sessionId` values.
- `ICryptoPlugin` is linked to a DRM session via `setMediaDrmSession(sessionId)`, establishing the secure binding between key management and decryption.
- Error conditions are reported via AIDL exceptions using codes from `DrmErrors`.

---

## Operation and Data Flow

General call flow for protected content playback:

1. **Scheme Discovery**
   Client calls `IDrmFactory.getSupportedCryptoSchemes()` to enumerate supported DRM scheme UUIDs and content types.

2. **Plugin Creation**
   Client calls `IDrmFactory.createDrmPlugin(uuid, appPackageName)` to obtain an `IDrmPlugin` for the selected scheme. It can create an `ICryptoPlugin` with empty `initData` before opening a session, or create one after opening a session with `initData` containing the session ID.

3. **Provisioning** *(if required)*
   - `IDrmPlugin.getProvisionRequest(certificateType, certificateAuthority)` obtains an opaque request blob.
   - Client sends the blob to the provisioning server.
   - `IDrmPlugin.provideProvisionResponse(response)` delivers the response and returns a `ProvideProvisionResponseResult` containing the certificate and wrapped key.

4. **Session Creation**
   Client calls `IDrmPlugin.openSession(securityLevel)` to obtain a `byte[] sessionId`. The security level is the native device level by default; a lower level shall be requested when decrypted frames must be manipulated (for example image compositing).

5. **Bind Crypto to Session**
   If the crypto plugin was created without a session association, Client calls `ICryptoPlugin.setMediaDrmSession(sessionId)` to link it to the DRM session.

6. **Secure Decoder Selection**
   After the session is created, the pipeline calls `IDrmPlugin.getSecurityLevel(sessionId)` and passes the returned session security level to `IDrmPlugin.requiresSecureDecoder(mime, level)` (and/or calls `ICryptoPlugin.requiresSecureDecoderComponent(mime)`). If a secure decoder is required, the decoder and its AVBuffer pool must be initialised in secure mode, otherwise decryption and access to the content will fail.

7. **Licence Acquisition**
   - `IDrmPlugin.getKeyRequest(scope, initData, mimeType, keyType, optionalParameters)` generates an opaque licence request.
   - Client sends the request to the licence server.
   - `IDrmPlugin.provideKeyResponse(scope, response)` delivers the licence response and loads keys.

8. **Content Decryption**
   Encrypted media buffers are passed to `ICryptoPlugin.decrypt(DecryptArgs)`, which performs decryption within the secure context using the loaded keys.

9. **Session Termination**
   `IDrmPlugin.closeSession(sessionId)` releases session resources when playback completes or stops.

### Sequence Diagram

The sequence below shows a generic client flow. Provisioning and secure decoding are conditional; licence-server communication takes place outside the DRM HAL. Vendor DRM and TEE interactions are internal to the HAL implementation, and the exact call paths vary by provider.

```mermaid
sequenceDiagram
    autonumber
    actor Client
    participant Factory as IDrmFactory
    participant DRM as IDrmPlugin
    participant Crypto as ICryptoPlugin
    participant Vendor as Vendor DRM / TEE
    participant Provisioning as Provisioning Server
    participant Licence as Licence Server
    participant Decoder as Video Decoder
    participant Display as Protected Display

    Client->>Factory: getSupportedCryptoSchemes()
    Factory-->>Client: Supported schemes
    Client->>Factory: createDrmPlugin(uuid, appPackageName)
    Factory-->>Client: IDrmPlugin

    opt Scheme requires provisioning
        Client->>DRM: getProvisionRequest(...)
        DRM-->>Client: ProvisionRequest
        Client->>Provisioning: Submit provision request
        Provisioning-->>Client: Provision response
        Client->>DRM: provideProvisionResponse(response)
        DRM-->>Client: Provisioning result
    end

    Client->>DRM: openSession(securityLevel)
    DRM->>Vendor: Open session (provider-specific)
    Vendor-->>DRM: Session state
    DRM-->>Client: sessionId
    Client->>DRM: getSecurityLevel(sessionId)
    DRM-->>Client: actualSecurityLevel
    opt Client registers for DRM events
        Client->>DRM: setListener(listener)
    end

    alt Crypto plugin created with session association
        Client->>Factory: createCryptoPlugin(uuid, initData containing sessionId)
        Factory-->>Client: ICryptoPlugin
    else Crypto plugin created without session association
        Client->>Factory: createCryptoPlugin(uuid, empty initData)
        Factory-->>Client: ICryptoPlugin
        Client->>Crypto: setMediaDrmSession(sessionId)
    end

    Client->>DRM: requiresSecureDecoder(mime, actualSecurityLevel)
    DRM-->>Client: secure decoder required?
    opt Crypto plugin secure-decoder query is used
        Client->>Crypto: requiresSecureDecoderComponent(mime)
        Crypto-->>Client: secure decoder required?
    end
    alt Secure decoder required
        Client->>Decoder: Initialise secure decoder and AVBuffer pool
    else Secure decoder not required
        Client->>Decoder: Initialise decoder and AVBuffer pool
    end

    Client->>DRM: getKeyRequest(sessionId, initData, mimeType, STREAMING, optionalParameters)
    DRM->>Vendor: Prepare key request (if delegated)
    Vendor-->>DRM: Key request data
    DRM-->>Client: KeyRequest
    Client->>Licence: Submit key request
    Licence-->>Client: Key response
    Client->>DRM: provideKeyResponse(sessionId, response)
    DRM->>Vendor: Process response and install keys (if delegated)
    Vendor-->>DRM: Key installation status
    DRM-->>Client: Key installation result

    opt Display resolution changes
        Client->>Crypto: notifyResolution(width, height)
    end
    loop Each encrypted AVBuffer
        Client->>Crypto: decrypt(DecryptArgs)
        Crypto->>Vendor: Decrypt using the session keys (provider/TEE path)
        Vendor-->>Crypto: Decryption result
        Crypto-->>Client: Decrypted byte count (output written to destination AVBuffer)
        Client->>Decoder: Queue output AVBuffer
        Decoder-->>Client: Decoded frame
        opt Protected output is required
            Client->>Display: Present protected frame
            Display-->>Client: Presentation result
        end
    end

    opt DRM event occurs
        DRM-->>Client: IDrmPluginListener callback
    end
    Client->>DRM: closeSession(sessionId)
    DRM->>Vendor: Close provider session (if delegated)
    Vendor-->>DRM: Session released
    DRM-->>Client: Session closed
```

---

## Platform Capabilities

Session and bitrate limits in the HFP: `maxSessions` is the total across all schemes on the platform; `maxSchemeSessions` is the limit for one scheme (the plugin supplies it, as `IDrmFactory` is only the entry point). Likewise `maxTotalBitrate` is the platform total and `maxBitrate` is per session of a scheme. At runtime `IDrmPlugin.getNumberOfSessions()` reports the active scheme's counts.

Runtime capability information is obtained via:

- `IDrmFactory.getSupportedCryptoSchemes()` — supported scheme UUIDs and associated content types (`SupportedContentType`).
- `IDrmPlugin.getSecurityLevel(sessionId)` — current security level for a session (`SecurityLevel`).
- `IDrmPlugin.getHdcpLevels()` — current and maximum negotiated HDCP levels (`HdcpLevels`).
- `IDrmPlugin.getNumberOfSessions()` — current open session count and platform maximum (`NumberOfSessions`).
- `IDrmPlugin.getPropertyString("vendor")` / `"version"` / `"description"` — scheme metadata.

---

## Decryption Buffer Life Cycle

There is a departure from the RDK AIDL model where the consuming component releases `AVBuffers` back to the `Pool`. The `ICryptoPlugin::decrypt` function is blocking for the decryption. On return, the input `AVBuffer` must  be released/recycled by the calling component. Similarly the output `AVBuffer` is passed to the decoder for the decoding.

- **Non-secure Input and Output**: No restrictions apply (under review).

- **Secure Output**: For secure `AVBuffers` the pool must be created after the consuming secure Decoder has been initialized.

## Security Considerations

- **Secure Path**: DRM HAL must maintain secure data paths from encrypted input to decrypted output.
- **Key Protection**: Cryptographic keys must be protected in hardware-backed storage where available.
- **Attestation**: Platform may require security attestation for high-security content; use `IDrmPlugin.getPropertyByteArray("deviceUniqueId")` for device identity.
- **HDCP Enforcement**: Output protection must be enforced per content policy; use `IDrmPlugin.getHdcpLevels()` for informational queries only — trusted enforcement is the responsibility of the DRM system.

---

## API Preconditions and Valid States

| API | Precondition |
|-----|--------------|
| `openSession()` | None. The returned session ID is non-empty and opaque. Opening fails with `ERROR_DRM_RESOURCE_BUSY` when `NumberOfSessions.maxSessions` is reached. |
| `closeSession()`, `getSecurityLevel()`, `removeKeys()`, `queryKeyStatus()`, `setCipherAlgorithm()`, `setMacAlgorithm()`, `encrypt()`, `decrypt()`, `sign()`, `verify()`, `signRSA()` | `sessionId` shall be non-empty and refer to a session that is currently open. |
| `getKeyRequest()`, `provideKeyResponse()` | For `STREAMING`/`OFFLINE` key types `scope` shall be an open session ID. For `RELEASE`, `scope` is a `keySetId`. `scope` shall be non-empty. |
| `getKeyRequest()`, `provideKeyResponse()` | The device shall be provisioned where the scheme requires it (see HFP `requiresProvisioning`). |
| `setPlaybackId()` | `sessionId` shall be non-empty and refer to an open session. |
| `setListener()`, `getHdcpLevels()`, `getMetrics()`, `getNumberOfSessions()`, `getPropertyString()`, `getPropertyByteArray()`, `setPropertyString()`, `setPropertyByteArray()`, `requiresSecureDecoder()`, `getProvisionRequest()`, `provideProvisionResponse()` | No open session is required. |
| `ICryptoPlugin.setMediaDrmSession()` | A non-empty `sessionId` shall refer to an open `IDrmPlugin` session. An empty ID clears the session association. |
| `ICryptoPlugin.decrypt()` | Encrypted data requires an associated open session and the key for the key ID loaded via `provideKeyResponse()`. Unencrypted data does not require a session or key. |

A session is usable until it is closed or the plugin is released, unless the resource manager reclaims it (`EventType.SESSION_RECLAIMED`) or the crypto hardware state is lost (`onSessionLostState()`). Treat a reclaimed session as invalid. After `onSessionLostState()`, close the session and open a new one before resuming use; session-scoped calls after hardware-state loss must fail with `ERROR_DRM_SESSION_LOST_STATE`. Calls using a closed or unknown session ID fail with `ERROR_DRM_SESSION_NOT_OPENED`.

---

## Error Handling

### Service-specific error mapping

Errors are reported as a Binder `EX_SERVICE_SPECIFIC` exception. The service-specific error code is the integer value of the `Status` enum (`Status.aidl`) for the condition, exactly as the Android ClearKey plugin does (`toNdkScopedAStatus(Status)`). `Status::OK` is reported as a successful call. The `DrmErrors` enum (`DrmErrors.aidl`) holds the equivalent Android `MediaErrors.h` values and is provided for clients and plug-ins to translate into framework errors; it is not the value carried in `EX_SERVICE_SPECIFIC`.

Vendor-specific failures carried by `EX_SERVICE_SPECIFIC` must use an applicable `Status` value, such as `GENERAL_OEM_ERROR` or `GENERAL_PLUGIN_ERROR`. The `ERROR_DRM_VENDOR_MIN` – `ERROR_DRM_VENDOR_MAX` range belongs to `DrmErrors` and is for framework error mapping; those values must not be sent as Binder `Status` codes.

| Binder exception | Meaning |
|------------------|---------|
| `EX_SERVICE_SPECIFIC` (`Status` value) | DRM-specific failure; see tables below. |

### Common errors

| `Status` | Condition |
|----------|-----------|
| `BAD_VALUE` | A parameter is invalid: empty session ID (except an empty `ICryptoPlugin.setMediaDrmSession()` ID, which clears the association), empty key ID, input or IV, unknown or immutable property name, unrecognised UUID, key type not `STREAMING`, `OFFLINE` or `RELEASE`. |
| `ERROR_DRM_SESSION_NOT_OPENED` | The session ID is well formed but does not refer to an open session (including after `closeSession()`). |
| `ERROR_DRM_INVALID_STATE` | The plugin is in a state where the operation cannot be performed. |
| `ERROR_DRM_NOT_PROVISIONED` | The device requires provisioning before the operation can complete. |
| `ERROR_DRM_CANNOT_HANDLE` | The operation, property or algorithm is not supported by the scheme or at the time of the call. |
| `ERROR_DRM_NO_LICENSE` | No keys have been loaded for the key ID or session. |
| `ERROR_DRM_LICENSE_EXPIRED` | The keys have expired. |
| `ERROR_DRM_INSUFFICIENT_SECURITY` | The security level is insufficient for the content policy. |
| `ERROR_DRM_INSUFFICIENT_OUTPUT_PROTECTION` | HDCP or other output protection is not active. |
| `ERROR_DRM_RESOURCE_BUSY` | Resources, such as sessions or secure buffers, are in use. |
| `ERROR_DRM_RESOURCE_CONTENTION` | Crypto resources temporarily exceeded; a retry is likely to succeed. |
| `ERROR_DRM_SESSION_LOST_STATE` | The session was used after the crypto hardware state was invalidated. |
| `ERROR_DRM_FRAME_TOO_LARGE` | The frame exceeds the secure output buffer. |
| `ERROR_DRM_UNKNOWN` | Fatal failure with no better code. |

### Per-API errors (ClearKey behaviour)

| API | Errors |
|-----|--------|
| `closeSession` | `BAD_VALUE` (empty ID), `ERROR_DRM_SESSION_NOT_OPENED` (unknown or already closed), `ERROR_DRM_INVALID_STATE` |
| `getKeyRequest` | `BAD_VALUE` (empty scope or invalid key type), `ERROR_DRM_SESSION_NOT_OPENED`, `ERROR_DRM_NOT_PROVISIONED`, `ERROR_DRM_CANNOT_HANDLE`, `ERROR_DRM_RESOURCE_CONTENTION` |
| `provideKeyResponse` | `BAD_VALUE` (empty scope or response), `ERROR_DRM_SESSION_NOT_OPENED`, `ERROR_DRM_CANNOT_HANDLE`, `ERROR_DRM_DEVICE_REVOKED`, `ERROR_DRM_NOT_PROVISIONED` |
| `getSecurityLevel` | `BAD_VALUE` (empty ID), `ERROR_DRM_SESSION_NOT_OPENED`, `ERROR_DRM_INVALID_STATE` |
| `queryKeyStatus` | `BAD_VALUE` (empty ID), `ERROR_DRM_SESSION_NOT_OPENED` |
| `removeKeys` | `BAD_VALUE` (empty ID), `ERROR_DRM_SESSION_NOT_OPENED` |
| `getProvisionRequest`, `provideProvisionResponse` | `ERROR_DRM_CANNOT_HANDLE` when the scheme does not require provisioning (ClearKey). |
| `setCipherAlgorithm`, `setMacAlgorithm`, `encrypt`, `decrypt`, `sign`, `signRSA`, `verify` | `ERROR_DRM_CANNOT_HANDLE` when the scheme does not support session crypto (ClearKey). Otherwise `BAD_VALUE` for empty or invalid parameters or an unrecognised algorithm, `ERROR_DRM_SESSION_NOT_OPENED`. |
| `getPropertyString` | `ERROR_DRM_CANNOT_HANDLE` for an unknown property. |
| `getPropertyByteArray` | `BAD_VALUE` for an unknown property. |
| `setPropertyString`, `setPropertyByteArray` | `BAD_VALUE` for an immutable or undefined property (`setPropertyString`) or immutable property (`setPropertyByteArray`); `ERROR_DRM_CANNOT_HANDLE` for an undefined byte array property. |
| `setPlaybackId` | `BAD_VALUE` (empty ID), `ERROR_DRM_SESSION_NOT_OPENED` |
| `ICryptoPlugin.setMediaDrmSession` | Empty ID clears the session association successfully; an unknown non-empty ID returns `ERROR_DRM_SESSION_NOT_OPENED`. |
| `ICryptoPlugin.notifyResolution` | ClearKey ignores the dimensions and returns successfully. |

### Binder exception contract for all APIs

For every method in `IDrmFactory`, `IDrmPlugin` and `ICryptoPlugin`, an "implicit error code" in the AIDL comments is an `EX_SERVICE_SPECIFIC` exception carrying the `Status` value, as described above. Methods that list no errors cannot fail for application-level reasons, other than transport failures (for example `EX_TRANSACTION_FAILED`), except as follows:

| API | Behaviour |
|-----|-----------|
| `IDrmFactory.getSupportedCryptoSchemes()` | Never raises `EX_SERVICE_SPECIFIC`. An empty `CryptoSchemes` (no UUIDs) with an OK status is valid and means no scheme is supported. A non-OK Binder status (for example `EX_TRANSACTION_FAILED`, `STATUS_DEAD_OBJECT`) means the factory is unreachable and the returned value shall be ignored. |
| `IDrmFactory.createDrmPlugin()`, `createCryptoPlugin()` | Unsupported UUID: `BAD_VALUE`. `createCryptoPlugin()` with `initData` containing a SessionId that is not open: `ERROR_DRM_SESSION_NOT_OPENED` (empty `initData` is valid and links no session). A scheme that cannot be created at the time of the call: `ERROR_DRM_CANNOT_HANDLE`. |
| `IDrmPlugin.openSession()` | The requested level must be at or below the native level. An unsupported request within that range uses the next lower supported level; an above-native request violates this contract and is not covered by the fallback. Session capacity exhausted: `ERROR_DRM_RESOURCE_BUSY`. Provisioning required before sessions can be opened: `ERROR_DRM_NOT_PROVISIONED`. Plugin unusable: `ERROR_DRM_INVALID_STATE`. |
| `IDrmPlugin.requiresSecureDecoder()` | Does not fail. An unknown mime type or unsupported level returns `false`. |
| `IDrmPlugin.setListener()` | Does not fail (see Listener Behaviour). |
| `ICryptoPlugin.requiresSecureDecoderComponent()` | Does not fail; returns `false` for an unknown mime type. |
| `ICryptoPlugin.notifyResolution()` | Does not fail for application-level reasons; ClearKey ignores the supplied dimensions. |

### Additional behaviour clarifications

- **Metrics:** `getMetrics()` is valid at any time after plugin creation and needs no open session. It returns `ERROR_DRM_INVALID_STATE` only if the plugin does not provide metrics.
- **Session count:** `getNumberOfSessions()` is valid immediately after plugin creation and needs no open session. It returns `ERROR_DRM_INVALID_STATE` only if the plugin is uninitialised or has failed.
- **HDCP:** see the HDCP section. a plugin that does not support HDCP queries shall return `ERROR_DRM_CANNOT_HANDLE` from `getHdcpLevels()`; the HDMI interface is the source of HDCP state.
- **Provisioning:** `provideProvisionResponse()` should correspond to a previous `getProvisionRequest()` on the same plugin. A stale, repeated or unsolicited response is rejected with `BAD_VALUE`, or an applicable `Status` value such as `PROVISIONING_PARSE_ERROR` or `PROVISIONING_CONFIGURATION_ERROR` where the vendor distinguishes them. The framework-style `ERROR_DRM_PROVISIONING_*` values from `DrmErrors` are not Binder `Status` codes. Schemes that do not require provisioning return `ERROR_DRM_CANNOT_HANDLE`.
- **Writable properties:** no property is required to be writable across all schemes. Writable properties are provider-specific (ClearKey writes only `clientId`); clients shall handle `BAD_VALUE` and `ERROR_DRM_CANNOT_HANDLE`.

!!! note
    The ClearKey plugin does not itself return `ERROR_DRM_SESSION_NOT_OPENED` from `setPlaybackId()` for an unknown session; it only rejects an empty ID. This interface requires `ERROR_DRM_SESSION_NOT_OPENED` for an unknown session as documented in `IDrmPlugin.aidl`.

---

## Cipher and MAC Algorithm Names

Algorithm strings passed to `setCipherAlgorithm()` and `setMacAlgorithm()` follow the Java Cryptography Architecture (JCA) Standard Names, are case insensitive and use the `algorithm/mode/padding` transformation form for ciphers.

- Cipher examples: `AES/CBC/PKCS5Padding`, `AES/CBC/NoPadding`, `AES/CTR/NoPadding`.
- MAC examples: `HmacSHA256`.

Supported algorithms are declared per scheme in the HFP (`supportedCipherAlgorithms`, `supportedMacAlgorithms`). An unsupported or malformed algorithm string fails with `BAD_VALUE`; a scheme that does not support session crypto at all (ClearKey) fails with `ERROR_DRM_CANNOT_HANDLE`.

---

## Listener Behaviour

- `setListener()` does not require a session and applies to the plugin instance, not to a single session.
- Only one listener is active. Registering a listener again replaces the previous one; events are delivered only to the most recently registered listener. The previous listener receives no further callbacks.
- Events (`onEvent`, `onExpirationUpdate`, `onKeysChange`, `onSessionLostState`) are delivered asynchronously. If no listener is registered the event is dropped.
- There is no separate unregister API. The listener is released automatically when the plugin is closed or released, after which no further callbacks are made. Callbacks for a session stop once that session is closed.

---

## Properties

`getPropertyString()`, `getPropertyByteArray()`, `setPropertyString()` and `setPropertyByteArray()` operate on the plugin instance and need no session. Names are case sensitive.

| Property | Type | Access | Notes |
|----------|------|--------|-------|
| `vendor` | string | read-only | Maker of the DRM scheme (ClearKey: `Google`). |
| `version` | string | read-only | Scheme version (ClearKey: `aidl-1`). |
| `description` | string | read-only | Scheme description (ClearKey: `ClearKey CDM`). |
| `algorithms` | string | read-only | Supported algorithms (ClearKey: empty). |
| `deviceUniqueId` | byte array | read-only | Unique device identifier. Writing returns `BAD_VALUE`. |

Any other property is vendor-defined; refer to the DRM vendor documentation. The per-scheme list of supported string and byte array property names is still being researched and will be added to the HFP or this document.

Rules:

- Reading an unknown string property returns `ERROR_DRM_CANNOT_HANDLE`; reading an unknown byte array property returns `BAD_VALUE`.
- Writing an immutable property returns `BAD_VALUE`. Writing an undefined property returns `BAD_VALUE` (string) or `ERROR_DRM_CANNOT_HANDLE` (byte array). ClearKey additionally accepts writes to a `clientId` byte array property.
- Vendor properties shall be documented by the vendor and shall not reuse a standard name with a different type.

---

## Playback ID

`setPlaybackId(sessionId, playbackId)` associates a high-level, client-chosen playback identifier with an open DRM session so that DRM metrics can be joined with metrics from codecs and the player.

- Format: an opaque UTF-8 string provided by the caller. It shall be unique per playback (for example a UUID) so metrics can be joined unambiguously. The HAL does not enforce uniqueness; the caller is responsible for it. The HAL does not interpret or validate it beyond rejecting calls with invalid session IDs.
- Precondition: the session shall be open. An empty session ID returns `BAD_VALUE`; an unknown or closed session returns `ERROR_DRM_SESSION_NOT_OPENED`.
- Calling it again for the same session replaces the previous value.
- The playback ID is reported against the session ID in `getMetrics()` (`set_playback_id`).

---

## Metrics

`IDrmPlugin.getMetrics()` returns one or more `DrmMetricGroup` values. The ClearKey plugin exposes these metrics, which form the baseline set to publish through the existing metrics framework:

| Metric | Attributes | Values |
|--------|------------|--------|
| `open_session` | `status` | `count` |
| `close_session` | `status` (`OK`, `ERROR_DRM_SESSION_NOT_OPENED`) | `count` |
| `set_playback_id` | `sid` | `playbackId` |

Vendors may add scheme-specific metrics. DRM metrics use metric IDs and attributes that differ from the project's usual metric model. How they are exposed through the metrics framework, and whether the middleware wrapper owns that mapping, is an open design item; the DRM implementation shall not change until that is decided. `getMetrics()` returns `ERROR_DRM_INVALID_STATE` if the plugin does not provide metrics.

---

## HDCP

The HDMI output interface is the authoritative source of HDCP state. `IDrmPlugin.getHdcpLevels()` is under review and is informational only; trusted HDCP enforcement belongs to the DRM system.

- A plugin that does not support HDCP queries shall return `ERROR_DRM_CANNOT_HANDLE` (not supported) from `getHdcpLevels()`. Clients shall handle this and obtain HDCP state from the HDMI interface.
- A plugin that supports it shall report `connectedLevel = HDCP_NONE` and succeed when no HDCP-capable display is connected. The Android ClearKey plugin returns `connectedLevel = HDCP_NONE` and `maxLevel = HDCP_NO_OUTPUT` because it does no output protection.
- Plugins shall not be required to query HDMI internally, nor to receive HDCP callbacks from it. Polling shall be avoided; an internal HDCP query from a high-priority caller risks priority inversion.

!!! warning "Open item"
    The final disposition (remove from the DRM interface, or keep returning not supported) is undecided because some consumers may still expect the method. Tracked in [issue #1058](https://github.com/rdkcentral/rdk-halif-aidl/issues/1058).

---

## Testing

DRM HAL implementations must pass:

- **L1 Tests**: Basic DRM operations (session creation, licence processing).
- **L2 Tests**: DRM scheme-specific validation.
- **L3 Tests**: Integration with secure media pipeline.
- **L4 Tests**: End-to-end protected content playback and throughput performance
---

## References

- AIDL interface definitions in `drm/current/com/rdk/hal/drm/`
- HAL Feature Profile: `drm/current/hfp-drm.yaml`
- Build configuration: `drm/current/CMakeLists.txt`
