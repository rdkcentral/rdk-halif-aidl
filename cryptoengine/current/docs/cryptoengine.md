# CryptoEngine HAL

The CryptoEngine HAL provides standalone cryptographic operations independent of key storage. It abstracts platform-specific crypto acceleration (TEE) or software fallback (OpenSSL) behind a uniform AIDL interface.

The engine operates on caller-provided key material and configuration. It has no concept of key storage or ownership — it receives keys, performs operations, and returns results.

Excluded: key storage, key lifecycle, and access policy.

---

## References

!!! info "References"
    |||
    |-|-|
    |**Interface Definition**|[cryptoengine/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/main/cryptoengine/current)|
    |**Interface Version**|`current`|
    |**HAL Interface Type**|[AIDL and Binder](../../introduction/aidl_and_binder.md)|
    |**HAL Feature Profile**|[hfp-cryptoengine.yaml](../hfp-cryptoengine.yaml)|

---

## Related Pages

!!! tip "Related Pages"
    - [KeyVault HAL](../../keyvault/current/docs/keyvault.md) — key storage and lifecycle; attaches a CryptoEngine for operations on vault-managed keys
    - [HAL Interface Overview](../../key_concepts/hal/hal_interfaces.md)
    - [HAL Feature Profile](../../key_concepts/hal/hal_feature_profiles.md)

---

## Functional Overview

The CryptoEngine HAL has three layers:

| Interface | Role |
|-----------|------|
| `ICryptoEngine` | Top-level manager. Enumerates capabilities and opens sessions. |
| `ICryptoEngineController` | Per-session controller. Provides streaming (`begin`/`update`/`finish`) and one-shot crypto operations. |
| `ICryptoOperation` | Handle for an in-progress streaming operation. |

The engine supports:

- **Symmetric encryption/decryption** — AES-CBC, AES-CTR, AES-GCM, AES-ECB, ChaCha20-Poly1305
- **Asymmetric encryption/decryption** — RSA-OAEP
- **Signing/verification** — HMAC, ECDSA, Ed25519, RSA-PSS, RSA-PKCS1-v1_5, AES-CMAC (optional)
- **Key agreement** — ECDH (P-256, P-384, X25519)
- **Key wrapping** — AES-KW, RSA-OAEP
- **Key derivation** — HKDF, PBKDF2, DH, Concat KDF; NFLX-DH and CMAC KDF (optional, vendor-owned)
- **Digest** — SHA-2-224, SHA-2-256, SHA-2-384, SHA-2-512; SHA-3-256, SHA-3-384, SHA-3-512 (optional); one-shot or streaming, no key needed
- **Random number generation** — hardware RNG when available

---

## Implementation Requirements

| # | Requirement | Comments |
|---|-------------|---------|
| HAL.CE.1 | The service shall register with Binder Service Manager using the service name `CryptoEngine`. | Defined as `ICryptoEngine.serviceName`. |
| HAL.CE.2 | The service shall support at least 32 concurrent streaming operations. | Per HFP `maxConcurrentOperations`. |
| HAL.CE.3 | `begin()` shall return `EX_ILLEGAL_STATE` when the concurrent operation limit is reached. | Callers must `finish()` or `abort()` existing operations. |
| HAL.CE.4 | One-shot methods (`encrypt`, `decrypt`, `computeDigest`, `computeHmac`) shall be stateless and thread-safe. | No streaming operation handle (`ICryptoOperation`) is needed. The methods are on `ICryptoEngineController`, so a controller obtained from `open()` is still required. |
| HAL.CE.5 | `generateRandom()` shall use the platform hardware RNG when available. | Fallback to software CSPRNG is acceptable. |
| HAL.CE.6 | GCM authentication tag verification failure shall return `EX_SERVICE_SPECIFIC`. | Must not return partial plaintext on tag failure. |
| HAL.CE.7 | After `finish()` or `abort()`, the `ICryptoOperation` handle shall be invalidated. | Further calls to `update()`/`finish()` return `EX_ILLEGAL_STATE`. |
| HAL.CE.8 | Streaming authenticated decryption (AES-GCM, ChaCha20-Poly1305) shall release no plaintext before the tag verifies: `update()` returns empty, `finish()` returns the whole plaintext. | Messages above `maxAeadDecryptBytes` are rejected with `EX_ILLEGAL_ARGUMENT`. The limit shall keep the `finish()` reply within the Binder transaction buffer (under 1 MiB by default in libbinder); the reference value is 262144 (256 KiB). |
| HAL.CE.9 | An algorithm, digest, curve or key derivation that the platform does not advertise in its HFP shall be rejected with `EX_UNSUPPORTED_OPERATION`. | Vendor-owned items (NFLX-DH, CMAC, CMAC KDF) and SHA-3 are optional; see [Vendor-owned and optional](#vendor-owned-and-optional). |

---

## Interface Definitions

| AIDL File | Description |
|-----------|-------------|
| `ICryptoEngine.aidl` | Top-level manager: capabilities query, session open/close |
| `ICryptoEngineController.aidl` | Per-session controller: streaming and one-shot crypto operations |
| `ICryptoOperation.aidl` | In-progress operation handle: update/finish/abort |
| `CryptoConfig.aidl` | Parcelable: full configuration for a crypto operation |
| `EngineCapabilities.aidl` | Parcelable: advertised algorithms, block modes, padding modes, digests, EC curves, key derivation functions, key sizes and limits |
| `Algorithm.aidl` | Enum: RSA, EC, AES, HMAC, CHACHA20_POLY1305, CMAC, DH |
| `BlockMode.aidl` | Enum: ECB, CBC, CTR, GCM, KW |
| `PaddingMode.aidl` | Enum: NONE, RSA_OAEP, RSA_PSS, RSA_PKCS1_V1_5, PKCS7 |
| `Digest.aidl` | Enum: NONE, SHA-2 family (224, 256, 384, 512), SHA-3 family (256, 384, 512) |
| `EcCurve.aidl` | Enum: P-256, P-384, P-521, Ed25519, X25519 |
| `KeyDerivation.aidl` | Enum: HKDF, PBKDF2, NFLX_DH, DH, CONCAT_KDF, CMAC_KDF |
| `KeyPurpose.aidl` | Enum: ENCRYPT, DECRYPT, SIGN, VERIFY, DERIVE_KEY, WRAP_KEY, AGREE_KEY, UNWRAP_KEY, DERIVE_BITS, DIGEST |
| `KeyType.aidl` | Enum: SECRET, PUBLIC, PRIVATE |
| `SecurityLevel.aidl` | Enum: SOFTWARE, TEE |

### Enum values and Android KeyMint

`Algorithm`, `BlockMode`, `Digest`, `EcCurve`, `KeyPurpose`, `PaddingMode` and `SecurityLevel` use the values of the same enums in Android KeyMint (android-14, `android.hardware.security.keymint`), so a SoC vendor with a KeyMint TA can pass identifiers through without a translation table. Values from 1000 up are RDK additions that KeyMint does not have. `UNSET = -1` is ours; KeyMint has no unset value. `KeyDerivation` and `KeyType` have no KeyMint counterpart.

| Enum | This HAL | KeyMint |
|------|----------|---------|
| `Algorithm` | RSA 1, EC 3, AES 32, HMAC 128 | same |
| | CHACHA20_POLY1305 1000, CMAC 1001, DH 1002 | none |
| | (not offered) | TRIPLE_DES 33 |
| `BlockMode` | ECB 1, CBC 2, CTR 3, GCM 32 | same |
| | KW 1000 | none |
| `Digest` | NONE 0, SHA_2_224 3, SHA_2_256 4, SHA_2_384 5, SHA_2_512 6 | same |
| | SHA_3_256 1000, SHA_3_384 1001, SHA_3_512 1002 | none |
| | (not offered) | MD5 1, SHA1 2 |
| `EcCurve` | P_256 1, P_384 2, P_521 3 | same |
| | ED25519 4 | CURVE_25519 4 (purpose SIGN) |
| | X25519 1000 | CURVE_25519 4 (purpose AGREE_KEY) |
| | (not offered) | P_224 0 |
| `PaddingMode` | NONE 1, RSA_OAEP 2, RSA_PSS 3, PKCS7 64 | same |
| | RSA_PKCS1_V1_5 5 | RSA_PKCS1_1_5_SIGN 5 |
| | (not offered) | RSA_PKCS1_1_5_ENCRYPT 4 |
| `KeyPurpose` | ENCRYPT 0, DECRYPT 1, SIGN 2, VERIFY 3, WRAP_KEY 5, AGREE_KEY 6 | same |
| | UNWRAP_KEY 1000, DERIVE_KEY 1001, DERIVE_BITS 1002, DIGEST 1003 | none |
| | (not used) | 4 reserved (Keymaster's DERIVE_KEY) |
| | (vendor-owned) | ATTEST_KEY 7 |
| `SecurityLevel` | SOFTWARE 0, TEE 1 | SOFTWARE 0, TRUSTED_ENVIRONMENT 1 |
| | (vendor-owned) | STRONGBOX 2 |

A key's usages are a list of `KeyPurpose` values, as KeyMint's repeated `Tag::PURPOSE` is, not a bitmask; `begin()` takes one purpose.


### Beyond KeyMint

These are supported by this HAL but have no KeyMint equivalent, so a vendor building on a KeyMint TA adds them to the TA or runs them in the REE engine:

| Item | Where in the HAL | Status |
|------|------------------|--------|
| ChaCha20-Poly1305 | `Algorithm.CHACHA20_POLY1305` | Supported |
| AES-CMAC | `Algorithm.CMAC`, `begin(SIGN/VERIFY)` | Optional; see vendor-owned items |
| SHA-3 (256, 384, 512) | `Digest.SHA_3_*` | Optional per platform |
| Keyless digest | `computeDigest()`, `begin(DIGEST)` | Supported. KeyMint only applies a digest inside a keyed operation. |
| HKDF | `KeyDerivation.HKDF` | Supported |
| PBKDF2 | `KeyDerivation.PBKDF2` | Supported |
| Finite-field DH | `Algorithm.DH`, `KeyDerivation.DH` | Supported (RFC 7919 groups) |
| AES Key Wrap, separate unwrap, raw derived bits | `BlockMode.KW`, `KeyPurpose.UNWRAP_KEY`, `KeyPurpose.DERIVE_BITS` | Supported |
| Unwrap AES-KW / RSA-OAEP into a vault | `IKeyVaultController.importWrappedKey()` with `WrappedKeyFormat.RAW` | Supported. KeyMint imports only its `SecureKeyWrapper`, which the vault also takes as `KEYMINT_SECURE_KEY_WRAPPER` (optional). |
| Derive purpose | `KeyPurpose.DERIVE_KEY` (1001) | Supported. KeyMint has none; key agreement uses `AGREE_KEY` as in KeyMint. |

### Vendor-owned and optional

These belong to the SoC vendor. This HAL does not require them; a platform that offers them through this HAL advertises them in its HFP and `EngineCapabilities`, and one that does not rejects them with `EX_UNSUPPORTED_OPERATION`.

| Item | Why it is the vendor's | In this HAL |
|------|------------------------|-------------|
| NFLX-DH | Usually runs inside the vendor's DRM or Netflix TA. | `KeyDerivation.NFLX_DH`, optional |
| AES-CMAC and CMAC KDF | Usually run inside the DRM TA (e.g. the Widevine OEMCrypto key ladder). | `Algorithm.CMAC`, `KeyDerivation.CMAC_KDF`, optional |
| Key attestation | Needs the vendor's provisioned attestation keys and certificate chain. | Not defined (KeyMint `ATTEST_KEY`) |
| User-authentication binding | Needs a vendor trusted path for authentication tokens. | Not defined (KeyMint `USER_SECURE_ID`, `AUTH_TIMEOUT`) |
| Rollback resistance | Needs vendor secure storage that survives a storage rollback. | Not defined (KeyMint `ROLLBACK_RESISTANCE`) |
| StrongBox | Needs a discrete secure element. | Not defined; `SecurityLevel` value 2 is kept free for it |

---

## Initialization

1. The platform starts the CryptoEngine HAL service process.
2. The service registers `ICryptoEngine` with Binder Service Manager under the name `CryptoEngine`.
3. Clients obtain the `ICryptoEngine` proxy via Service Manager lookup.
4. Clients call `getCapabilities()` to discover supported algorithms and limits.
5. Clients call `open()` to obtain an `ICryptoEngineController` session.

The CryptoEngine operates standalone with no dependencies on other HAL services.

---

## Product Customization

Platform vendors customize the engine via the HAL Feature Profile ([hfp-cryptoengine.yaml](../hfp-cryptoengine.yaml)):

- **Security level** — `TEE` or `SOFTWARE`
- **Supported algorithms, block modes, padding modes, digests, EC curves, KDFs**
- **Supported key sizes** per algorithm
- **Maximum concurrent operations**
- **Hardware acceleration** availability

The `EngineCapabilities` parcelable returned by `getCapabilities()` reflects these settings at runtime.

---

## System Context

The CryptoEngine HAL runs as an REE process. For TEE-backed engines (`securityLevel: TEE`), all crypto operations are delegated to the Trusted Application via the TEE client API. For software engines, operations use a software backend (e.g. OpenSSL).

```mermaid
flowchart TD
    subgraph REE [Rich Execution Environment]
        App[Application] -->|Binder IPC| CE[ICryptoEngine]
        CE -->|open| Ctrl[ICryptoEngineController]
        Ctrl -->|begin| Op[ICryptoOperation]
    end

    subgraph TEE [Trusted Execution Environment]
        TA[Trusted Application]
    end

    Ctrl -->|"TEE client API"| TA

    style REE fill:#f8f8f8,stroke:#ccc
    style TEE fill:#e8f5e9,stroke:#4a4
    style CE fill:#4a9eff,color:#fff
    style Ctrl fill:#4a9eff,color:#fff
    style Op fill:#4a9eff,color:#fff
    style TA fill:#2ecc71,color:#fff
```

- The CryptoEngine is the **only REE component that talks to the TA**. All crypto operations (encrypt, decrypt, sign, derive, etc.) are forwarded to the TA when the engine's security level is TEE.
- The engine receives key material, configuration, and data. It does not know or care where the key material came from.
- For `securityLevel: SOFTWARE`, the engine uses a software backend (e.g. OpenSSL) and does not communicate with the TA.

---

## Session Model

The CryptoEngine is not a singleton. `ICryptoEngine` is a manager that creates independent sessions. Each session is an `ICryptoEngineController` that can run multiple concurrent operations.

```text
ICryptoEngine (one service, registered with Binder)
  ├── open() → ICryptoEngineController (session 1)
  │     ├── begin() → ICryptoOperation (operation A)
  │     └── begin() → ICryptoOperation (operation B)
  ├── open() → ICryptoEngineController (session 2)
  │     └── begin() → ICryptoOperation (operation C)
  └── close(session)
```

### Three interface levels

| Interface | Lifecycle | What it does |
|-----------|-----------|--------------|
| `ICryptoEngine` | One per service | Service lookup, capability query, session open/close. |
| `ICryptoEngineController` | One per `open()` call | Streaming operations (`begin`), one-shot operations (`encrypt`, `decrypt`, `computeHmac`, `computeDigest`, `generateRandom`). Each controller is an independent session. |
| `ICryptoOperation` | One per `begin()` call | Feed data (`update`), complete (`finish`), or cancel (`abort`). Handle is invalidated after `finish()` or `abort()`. |

### Full session lifecycle

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngine
    participant Ctrl as ICryptoEngineController
    participant Op as ICryptoOperation

    App->>CE: getCapabilities()
    CE-->>App: EngineCapabilities

    App->>CE: open()
    CE-->>App: ICryptoEngineController

    Note over Ctrl: One-shot operation (no ICryptoOperation needed)
    App->>Ctrl: computeHmac(SHA_2_256, keyBytes, data)
    Ctrl-->>App: hmacBytes

    Note over Ctrl: Streaming operation
    App->>Ctrl: begin(ENCRYPT, config)
    Ctrl-->>App: ICryptoOperation

    App->>Op: update(chunk1)
    Op-->>App: ciphertext1
    App->>Op: update(chunk2)
    Op-->>App: ciphertext2
    App->>Op: finish(null)
    Op-->>App: final ciphertext + tag
    Note over Op: Handle invalidated

    App->>CE: close(controller)
    Note over Ctrl: Session ended, all resources freed
```

### Resource management

- Multiple controllers can be open concurrently (each is an independent session).
- Each controller can have multiple concurrent operations up to `maxConcurrentOperations`.
- One-shot methods (`encrypt`, `computeHmac`, etc.) do not consume an operation slot.
- If a client process dies, Binder death notification triggers cleanup of all its sessions and operations.

---

## Use Cases

The CryptoEngine operates standalone with caller-provided key material, or on keys held in a KeyVault it is attached to.

### HMAC Signing

**If you need to** sign requests or data for integrity verification using a key the caller holds:

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngineController

    App->>CE: computeHmac(SHA_2_256, keyBytes, data)
    CE-->>App: signatureBytes
```

For larger payloads, use the streaming model:

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngineController
    participant Op as ICryptoOperation

    App->>CE: begin(SIGN, config{algorithm=HMAC, digest=SHA_2_256, keyData=keyBytes})
    CE-->>App: ICryptoOperation
    App->>Op: update(chunk1)
    App->>Op: update(chunk2)
    App->>Op: finish(null)
    Op-->>App: signatureBytes
```

### Hashing (Digest)

**If you need to** compute a hash of data for integrity checking:

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngineController

    App->>CE: computeDigest(SHA_2_256, data)
    CE-->>App: digestBytes
```

No key required. Stateless one-shot operation.

### Standalone Encryption / Decryption

**If you need to** encrypt or decrypt data with a caller-provided key:

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngineController

    Note over App: iv=null — engine auto-generates and prepends
    App->>CE: encrypt(config{algorithm=AES, blockMode=CBC, keyData=keyBytes, iv=null}, plaintext)
    CE-->>App: [random IV] + [ciphertext]

    Note over App: Pass the whole blob back to decrypt
    App->>CE: decrypt(config{algorithm=AES, blockMode=CBC, keyData=keyBytes, iv=null}, ivAndCiphertext)
    CE-->>App: plaintext
```

### Keys held in a KeyVault

An operation takes its key from `CryptoConfig.keyData` (caller-provided material) or `CryptoConfig.keyAlias` (a key in the vault session this controller is attached to with `IKeyVaultController.attachCryptoEngine()`), never both. With `keyAlias`, `keyVersion` picks the key version and the vault enforces the usages and parameters bound to the key. See [KeyVault HAL](../../keyvault/current/docs/keyvault.md#naming-a-vault-key-in-an-operation).

```mermaid
sequenceDiagram
    participant App as Application
    participant KV as IKeyVaultController
    participant CE as ICryptoEngineController

    App->>KV: attachCryptoEngine(engine)
    App->>CE: encrypt(config{keyAlias="storage-key", algorithm=AES, blockMode=GCM, iv=null}, plaintext)
    CE-->>App: [nonce] + [ciphertext] + [tag]
```

### IV Handling Convention

When `config.iv` is **null**, the engine auto-generates a cryptographically random IV and prepends it to the ciphertext output. On decrypt, the engine reads the IV from the first bytes of the input. The caller stores the entire blob as-is — no separate IV management needed.

| Mode | IV size | Encrypt output (iv=null) | Decrypt input |
|------|---------|--------------------------|---------------|
| AES-CBC | 16 bytes | `[16-byte IV] + [ciphertext]` | same blob |
| AES-CTR | 16 bytes | `[16-byte IV] + [ciphertext]` | same blob |
| AES-GCM | 12 bytes | `[12-byte nonce] + [ciphertext] + [16-byte tag]` | same blob |
| ChaCha20-Poly1305 | 12 bytes | `[12-byte nonce] + [ciphertext] + [16-byte tag]` | same blob |

When `config.iv` is **provided**, the engine uses it as-is and does NOT prepend it to the output. The caller is responsible for storing and providing the IV on decrypt. This mode is for callers that need explicit IV control (e.g. protocols with their own IV management).

### HMAC / Signature Verification

**If you need to** verify a signature or HMAC against received data:

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngineController
    participant Op as ICryptoOperation

    App->>CE: begin(VERIFY, config{algorithm=HMAC, digest=SHA_2_256, keyData=keyBytes})
    CE-->>App: ICryptoOperation
    App->>Op: update(data)
    App->>Op: finish(signatureBytes)
    Op-->>App: success or EX_SERVICE_SPECIFIC on mismatch
```

Works the same way for ECDSA, RSA-PSS, and RSA-PKCS1-v1_5 verification — change the algorithm and provide the public key.

### Key Wrapping / Unwrapping

**If you need to** wrap a key for secure transport or unwrap a received wrapped key:

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngineController
    participant Op as ICryptoOperation

    Note over App,CE: Wrap a key for transport
    App->>CE: begin(WRAP_KEY, config{algorithm=AES, blockMode=KW, keyData=wrappingKey})
    CE-->>App: ICryptoOperation
    App->>Op: finish(keyToWrap)
    Op-->>App: wrappedKeyBytes

    Note over App,CE: Unwrap a received key
    App->>CE: begin(UNWRAP_KEY, config{algorithm=AES, blockMode=KW, keyData=wrappingKey})
    CE-->>App: ICryptoOperation
    App->>Op: finish(wrappedKeyBytes)
    Op-->>App: unwrappedKeyBytes
```

`begin(UNWRAP_KEY)` returns the unwrapped key to the caller. To keep it in the secure environment, unwrap it into a vault with `IKeyVaultController.importWrappedKey()` instead.

### Key Derivation (standalone)

**If you need to** derive raw key bytes (e.g. for use as a session token or to pass to another system):

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngineController
    participant Op as ICryptoOperation

    App->>CE: begin(DERIVE_BITS, config{kdf=HKDF, digest=SHA_2_256, keyData=baseKey, salt=..., info=...})
    CE-->>App: ICryptoOperation
    App->>Op: finish(null)
    Op-->>App: derivedBytes
```

### Random Number Generation

**If you need** cryptographically secure random bytes:

```mermaid
sequenceDiagram
    participant App as Application
    participant CE as ICryptoEngineController

    App->>CE: generateRandom(32)
    CE-->>App: 32 random bytes
```

Uses the platform hardware RNG when available.

---

## Operation and Data Flow

### Streaming operations (begin / update / finish)

```mermaid
sequenceDiagram
    participant C as Client
    participant Ctrl as ICryptoEngineController
    participant Op as ICryptoOperation

    C->>Ctrl: begin(ENCRYPT, config)
    Ctrl-->>C: ICryptoOperation

    loop For each data chunk
        C->>Op: update(chunk)
        Op-->>C: processed bytes
    end

    C->>Op: finish(finalChunk)
    Op-->>C: final bytes + auth tag
    Note over Op: Handle invalidated
```

### One-shot operations

For small payloads, clients can skip the streaming model:

- `encrypt(config, plaintext)` — equivalent to `begin(ENCRYPT) + finish(plaintext)`
- `decrypt(config, ciphertext)` — equivalent to `begin(DECRYPT) + finish(ciphertext)`
- `computeDigest(digest, data)` — stateless hash, no session required
- `computeHmac(digest, key, data)` — stateless HMAC

---

## Event Handling

The CryptoEngine HAL does not emit asynchronous events. All operations are synchronous request/response over Binder.

For asynchronous lifecycle events (deep sleep, key invalidation), see the [KeyVault HAL](../../keyvault/current/docs/keyvault.md) and its `IKeyVaultEventListener`.

---

## State Machine / Lifecycle

### Operation lifecycle

```mermaid
stateDiagram-v2
    [*] --> ACTIVE : begin()
    ACTIVE --> ACTIVE : update()
    ACTIVE --> FINALISED : finish()
    ACTIVE --> ABORTED : abort()
    FINALISED --> [*]
    ABORTED --> [*]
```

- `begin()` creates an `ACTIVE` operation.
- `update()` can be called zero or more times while `ACTIVE`.
- `finish()` completes the operation and returns final output.
- `abort()` discards all state without producing output.
- After `finish()` or `abort()`, the `ICryptoOperation` handle is invalidated.

---

## Error Handling

| Exception | Meaning |
|-----------|---------|
| `EX_ILLEGAL_ARGUMENT` | Invalid configuration, unsupported key size, empty input. |
| `EX_ILLEGAL_STATE` | Operation on an invalidated handle, max sessions/operations reached. |
| `EX_UNSUPPORTED_OPERATION` | Algorithm or mode not supported by this engine. |
| `EX_SERVICE_SPECIFIC` | GCM/Poly1305 authentication tag verification failure, or internal engine error. |

On any exception, output parameters contain undefined memory and must not be used.
