# DeviceInfo HAL

## Overview

The `DeviceInfo` HAL provides platform-independent access to key persistent provisioned identity and configuration properties of the device, such as manufacturer, model name, serial number, MAC addresses. It abstracts device-specific storage mechanisms (e.g., NVM, EEPROM, secure flash) and exposes a read interface to the caller.

The HAL is primarily used for reading the provisioning data. All returned values are exposed as strings, with strict formatting requirements defined by from the interface.

---

!!! info "References"
    |                              |                                                                                                  |
    | ---------------------------- | ------------------------------------------------------------------------------------------------ |
    |**Interface Definition**|[deviceinfo/current](https://github.com/rdkcentral/rdk-halif-aidl/tree/main/deviceinfo/current)|
    |**Interface Version**|`current`|
    | **HAL Interface Type**       | [AIDL and Binder](../introduction/aidl_and_binder.md)                                      |

---

!!! tip "Related Pages"
    * [HAL Feature Profile](../key_concepts/hal/hal_feature_profiles.md)
    * [HAL Interface Overview](../key_concepts/hal/hal_interfaces.md)
    * [Other HALs or Framework Components](../key_concepts/hal/hal_interfaces.md)

---

## Functional Overview

This HAL provides an interface for reading the persistent device properties. It is typically used by:

* Boot-time services for provisioning and validation
* Configuration of the upper layers based on language, country / factory serialized data.

All property accesses are string-based, and property keys are pre-defined by the specific platform configuration. The data is read-only.

---

## Implementation Requirements

| #                | Requirement                                                              | Comments                           |
| ---------------- | ------------------------------------------------------------------------ | ---------------------------------- |
| **HAL.DeviceInfo.1** | The service shall expose a binder interface named `"DeviceInfo"`         | Defined via `serviceName` constant |
| **HAL.DeviceInfo.2** | The service shall support the properties listed in `supportedProperties` | Validated via `getCapabilities()`  |
| **HAL.DeviceInfo.3** | All properties are read-only; formatting is enforced according to PropertyType and Property definitions. | Enforced via [`PropertyType`](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/deviceinfo/current/com/rdk/hal/deviceinfo/PropertyType.aidl) and [`Property`](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/deviceinfo/current/com/rdk/hal/deviceinfo/Property.aidl) |
| **HAL.DeviceInfo.4** | Every key marked `mandatory` in the HAL Feature Profile shall be in `supportedProperties` and `getProperty()` shall never return null for it | See [Mandatory properties](#mandatory-properties) |
| **HAL.DeviceInfo.5** | Each `value` shall match, in full, the key's `pattern` in the product's HAL Feature Profile, and its `type` shall equal the key's `format` | Tested by VTS; see [Validation](#validation) |
| **HAL.DeviceInfo.6** | Property types are defined in the HAL as `PropertyType` enum             | See [PropertyType.aidl](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/deviceinfo/current/com/rdk/hal/deviceinfo/PropertyType.aidl)|
| **HAL.DeviceInfo.7** | Keys marked `conditional` shall be supported when the device has the hardware named | e.g. `WIFI_MAC` on a device with Wi-Fi |

---

## Interface Definitions

| AIDL File                | Description                                         |
| ------------------------ | --------------------------------------------------- |
| `IDeviceInfo.aidl`       | Main HAL Binder interface for property access |
| `Capabilities.aidl`      | Defines the list of supported property keys for the platform (used by getCapabilities) |
| `Property.aidl`          | Parcelable holding a property's value and its type |
| `PropertyType.aidl`      | Enum of supported property types (STRING, MAC, DECIMAL_DIGITS, ISO3166, ISO639, UPPERCASE_HEX, SEMANTIC_VERSION) |

---

## Initialization

The HAL service is registered at system boot via a systemd unit. It must register with the AIDL Service Manager under the name `"DeviceInfo"`. Initialization may involve reading from NVM, flash, or platform-specific storage.

---

## Product Customization

* Property support is declared via `Capabilities.supportedProperties`
* Platform-specific fields (e.g., Wi-Fi MAC, WPS PIN) are optional
* Additional vendor fields may be added via OEM-specific keys or future extensions of `Property.aidl`
* Default values and access modes are described in the HAL Feature Profile

---

## System Context

```mermaid
flowchart TD
  Client -->|getProperty| DeviceInfoHAL
  DeviceInfoHAL -->|backed by| NVM[Flash/NVM]

  classDef background fill:#121212,stroke:none,color:#E0E0E0;
  classDef blue fill:#1565C0,stroke:#E0E0E0,stroke-width:2px,color:#E0E0E0;
  classDef lightGrey fill:#616161,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
  classDef wheat fill:#FFB74D,stroke:#424242,stroke-width:2px,color:#000000;
  classDef green fill:#4CAF50,stroke:#E0E0E0,stroke-width:2px,color:#FFFFFF;
  classDef default fill:#1E1E1E,stroke:#E0E0E0,stroke-width:1px,color:#E0E0E0;

  Client:::blue
  DeviceInfoHAL:::wheat
  NVM:::green
```

---

## Resource Management

No resource handles are needed. The HAL is stateless between calls. The interface does not require explicit resource acquisition or release methods. Each method call is independent.

---

## Operation and Data Flow

* `getCapabilities()`
    Returns a `Capabilities` parcelable listing all supported property keys for the platform.
* `getProperty(String propertyKey)`  
    Retrieves a persisted device property by key. Returns a `Property` parcelable with the value and its type, or `null` if the key is not supported.

---

## Modes of Operation

No distinct modes are defined. Implementations may choose to restrict write access depending on build variants (e.g., factory vs. production).

---

## Event Handling

This HAL is synchronous and does not emit events or use listeners.

---

## State Machine / Lifecycle

This HAL does not manage internal state or resource handles. Each method call is independent and stateless. The interface is always available after service registration, and there is no explicit lifecycle management required.

---

## Data Format / Protocol Support

Every value is a string. On the C++ side it is a `std::string`, so it is always zero-terminated and carries its own length; the HAL never pads it and never puts a zero byte inside it. The type gives the general rule for a non-empty value. Each key's `pattern` in the product's HAL Feature Profile narrows it, sets the key's length, and says whether the value may be empty. All regexes are ECMAScript, the default for `std::regex`, and match the whole value.

| PropertyType     | Format | Regex | Examples | Standard |
|------------------|--------|-------|----------|----------|
| STRING           | Printable ASCII, so one character is one byte | `^[\x20-\x7E]+$` | `"RDK Inc."`, `"RDK-STB-200"` | — |
| MAC              | Uppercase hex pairs separated by colons: EUI-48 (17 characters) or EUI-64 (23 characters, IEEE 802.15.4) | `^([0-9A-F]{2}:){5}[0-9A-F]{2}(:[0-9A-F]{2}:[0-9A-F]{2})?$` | `"00:11:22:33:44:55"`, `"00:12:4B:00:01:02:03:04"` | [IEEE EUI-48 / EUI-64](https://standards.ieee.org/faqs/regauth/) |
| DECIMAL_DIGITS   | Digits `0-9` only, no sign or separators; leading zeros kept | `^[0-9]+$` | `"12345670"`, `"01234567"`, `"0042"` | — |
| ISO3166          | Country code, two uppercase letters | `^[A-Z]{2}$` | `"GB"`, `"US"`, `"DE"`, `"IT"` | [ISO 3166-1 alpha-2](https://www.iso.org/iso-3166-country-codes.html) |
| ISO639           | Language code, two lowercase letters | `^[a-z]{2}$` | `"en"`, `"de"`, `"it"`, `"es"` | [ISO 639-1](https://www.iso.org/iso-639-language-code) |
| UPPERCASE_HEX    | Digits `0-9` and `A-F`, two per byte, no `0x` prefix, no separators | `^([0-9A-F]{2})+$` | `"A0"`, `"00D0F1"`, `"0123456789ABCDEF"` | — |
| SEMANTIC_VERSION | `MAJOR.MINOR.PATCH`, optional pre-release and build parts | see below | `"1.0.0"`, `"2.13.4"`, `"1.0.0-rc.1"`, `"3.2.0+build.57"` | [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html) |

SEMANTIC_VERSION regex, from semver.org with `[0-9]` for `\d`:

```
^(0|[1-9][0-9]*)[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*)(-((0|[1-9][0-9]*|[0-9]*[a-zA-Z-][0-9a-zA-Z-]*)([.](0|[1-9][0-9]*|[0-9]*[a-zA-Z-][0-9a-zA-Z-]*))*))?([+][0-9a-zA-Z-]+([.][0-9a-zA-Z-]+)*)?$
```

A regex checks a value's shape, not its meaning: `^[A-Z]{2}$` accepts `"ZZ"`, which is not an ISO 3166 country.

See `PropertyType.aidl` for the authoritative list of supported property types and their definitions.

## Mandatory properties

The middleware needs these keys on every device; a device is not provisioned until it holds a value for each `mandatory` key that matches its `pattern`.

| Key | Type | Requirement | Example |
|-----|------|-------------|---------|
| `MANUFACTURER` | STRING | mandatory | `"RDK Inc."` |
| `MANUFACTURER_OUI` | UPPERCASE_HEX | mandatory | `"A0B1C2"` |
| `MODEL_NAME` | STRING | mandatory | `"RDK-STB-200"` |
| `PRODUCT_CLASS` | STRING | mandatory | `"STB"` |
| `SERIAL_NUMBER` | STRING | mandatory | `"RDK123456789"` |
| `DEVICE_TYPE` | STRING | mandatory | `"STB"` |
| `CHIPSET_ID` | STRING | mandatory | `"SAMPLE_CHIPSET_ID"` |
| `COUNTRY_CODE` | ISO3166 | mandatory | `"GB"` |
| `LANGUAGE_CODE` | ISO639 | mandatory | `"en"` |
| `ETHERNET_MAC` | MAC | conditional: has Ethernet | `"AA:BB:CC:DD:EE:FF"` |
| `WIFI_MAC` | MAC | conditional: has Wi-Fi | `"00:11:22:33:44:55"` |
| `BLUETOOTH_MAC` | MAC | conditional: has Bluetooth | `"11:22:33:44:55:66"` |
| `RF4CE_MAC` | MAC | optional | `"00:12:4B:00:01:02:03:04"` |
| `WPS_PIN` | DECIMAL_DIGITS | optional | `"01234565"` |

### The HAL Feature Profile holds the patterns

Each key's `pattern`, its length included, lives in the HAL Feature Profile, not in this page, because it varies by product: a `MODEL_NAME` may follow an operator's own syntax and length, while a MAC always has the same format. The profile in this repository, [`hfp-deviceinfo.yaml`](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/deviceinfo/current/hfp-deviceinfo.yaml), is the reference default. A product copies it and sets its own values and patterns. A pattern that matches the empty string, such as `^([\x20-\x7E]{1,64})?$`, lets that key be empty on that product; a mandatory key still returns a `Property`, never null.

The profile's structure is defined by [`hfp-deviceinfo.schema.yaml`](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/deviceinfo/current/hfp-deviceinfo.schema.yaml), a YAML file using the JSON Schema 2020-12 rules. The profile names the schema version it follows in `schema_version`, which follows [semantic versioning](https://semver.org/spec/v2.0.0.html) as the [HAL Feature Profile](../key_concepts/hal/hal_feature_profiles.md) page sets out. The schema requires every mandatory key above, so a product profile that leaves one out fails validation. Check a product's profile with:

```bash
python3 scripts/validate_hfp.py my-platform/hfp-deviceinfo.yaml
```

It reports every problem with the file: a missing mandatory key, an unknown field, a `schema_version` this schema does not support, or a value that does not match its pattern or its type. It exits 0 when the profile is valid. It needs PyYAML and jsonschema (`apt install python3-yaml python3-jsonschema`).

## Validation

VTS checks every key against the product's HAL Feature Profile with one loop and no code per property. `profile` is the parsed `hfp-deviceinfo.yaml` for the product under test, and `typeRegex()` returns the general regex `PropertyType.aidl` gives for a type:

```cpp
Capabilities caps;
ASSERT_TRUE(hal->getCapabilities(&caps).isOk());

for (const auto& key : caps.supportedProperties) {
    std::optional<Property> p;
    ASSERT_TRUE(hal->getProperty(key, &p).isOk());
    ASSERT_TRUE(p.has_value()) << key << " is listed as supported but returned null";

    // A non-empty value always meets its type's general rule, whatever the
    // product's pattern allows; only the pattern can allow an empty value.
    if (!p->value.empty()) {
        EXPECT_TRUE(std::regex_match(p->value, typeRegex(p->type))) << key;
    }

    // A key in the profile must match its pattern and format there.
    if (auto hfp = profile.find(key); hfp != profile.end()) {
        EXPECT_EQ(p->type, hfp->format) << key;
        EXPECT_TRUE(std::regex_match(p->value, std::regex(hfp->pattern))) << key;
    }
}

// Every mandatory key is listed, so the loop above has checked its value
// and type; a key left out of the list would have skipped them.
const auto& listed = caps.supportedProperties;
for (const auto& key : profile.mandatoryKeys()) {
    EXPECT_NE(std::find(listed.begin(), listed.end(), key), listed.end())
        << key << " is mandatory but not in supportedProperties";
}
```
