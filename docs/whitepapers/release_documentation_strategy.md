# **White Paper: Release Documentation Strategy**

## **Executive Summary**

AIDL (Android Interface Definition Language) source files in this project contain rich Doxygen-style documentation: method descriptions, parameter annotations, return value specifications, and cross-references. However, Google's AIDL compiler **completely strips all comments** when generating C++ code. The generated headers that engineers actually include and call contain zero documentation.

This creates a fundamental problem: running Doxygen on the AIDL source files would document function signatures that nobody calls (AIDL signatures differ significantly from generated C++), and running Doxygen on the generated C++ headers produces empty references with no useful content.

This white paper proposes a **comment injection tool** (`aidl_comment_inject.py`) that, as part of the release workflow, re-injects AIDL Doxygen comments into the generated C++ headers. This enables:

- Engineers to see documentation in the headers they actually use.
- Doxygen to generate accurate API reference documentation from annotated C++ headers.
- Build-time validation to catch documentation drift before release.

---

## **1. The Documentation Gap**

### **1.1 AIDL Source: Rich Documentation**

The AIDL source files follow the project's Doxygen governance guidelines (see [Doxygen Code Documentation](doxygen_code_documentation.md)). For example, `bootreason/current/com/rdk/hal/bootreason/IBootReason.aidl`:

```java
/**
 *  @brief     Boot HAL interface.
 *  @author    Luc Kennedy-Lamb
 *  @author    Peter Stieglitz
 *  @author    Douglas Adler
 */
@VintfStability
interface IBootReason
{
    /**
     * Performs a shutdown and warm reboot of the device.
     *
     * A number of reset types can be applied as part of the reboot process.
     * On success this function does not return.
     *
     * @param[in] resetType     ResetType value
     * @param[in] reasonString  Free-form reset reason string (64 bytes)
     */
    void reboot(in ResetType resetType, in String reasonString);
}
```

Enum types are similarly documented. From `bootreason/current/com/rdk/hal/bootreason/BootCause.aidl`:

```java
/**
 *  @brief     Boot reasons.
 */
@VintfStability
@Backing(type="int")
enum BootCause
{
    /** Boot Reason is unknown. */
    ERROR_UNKNOWN = -1,

    /** Boot Reason is due to Watchdog Timer. */
    WATCHDOG = 0,

    /** Boot Reason is due to Cold Boot. */
    COLD_BOOT = 4,
}
```

### **1.2 Generated C++: Zero Documentation**

The AIDL compiler (`aidl --lang=cpp`) generates C++ headers with no comments whatsoever. The generated `stable/generated/bootreason/current/include/com/rdk/hal/bootreason/IBootReason.h`:

```cpp
class IBootReason : public ::android::IInterface {
public:
  DECLARE_META_INTERFACE(Boot)
  static const int32_t VERSION = 1;
  const std::string HASH = "80e31b1e4037b6988846f183be9c68c2f7427a3f";
  virtual ::android::binder::Status reboot(
      ::com::rdk::hal::bootreason::ResetType resetType,
      const ::android::String16& reasonString) = 0;
  virtual int32_t getInterfaceVersion() = 0;
  virtual std::string getInterfaceHash() = 0;
};
```

The generated `BootCause.h`:

```cpp
enum class BootCause : int32_t {
  ERROR_UNKNOWN = -1,
  WATCHDOG = 0,
  COLD_BOOT = 4,
};
```

All documentation is lost. Every method, every enum value, every field -- bare declarations only.

### **1.3 Signature Transformations**

The AIDL compiler also transforms signatures during code generation. Running Doxygen on the AIDL source would document signatures that don't match what engineers actually call:

| AIDL Source | Generated C++ |
|---|---|
| `Capabilities getCapabilities()` | `::android::binder::Status getCapabilities(::com::rdk::hal::bootreason::Capabilities* _aidl_return)` |
| `void setBootCause(in BootCause reason, in String reasonString)` | `::android::binder::Status setBootCause(::com::rdk::hal::bootreason::BootCause reason, const ::android::String16& reasonString)` |
| `BootCause getBootCause()` | `::android::binder::Status getBootCause(::com::rdk::hal::bootreason::BootCause* _aidl_return)` |

Key transformations:

- **Return types**: All methods return `::android::binder::Status`. Original return values become output pointer parameters.
- **String types**: AIDL `String` becomes `const ::android::String16&`.
- **Array types**: AIDL `BootCause[]` becomes `::std::vector<::com::rdk::hal::bootreason::BootCause>`.
- **Fully qualified names**: All types are fully namespace-qualified in generated code.

This means Doxygen output from AIDL source files would describe an API surface that does not exist in the actual C++ code engineers consume.

---

## **2. Comment Injection Tool**

### **2.1 Overview**

A standalone Python tool, `scripts/aidl_comment_inject.py`, lives in this repository rather than in the toolchain clone under `build-tools/`, which is build-time output and not tracked — a copy placed there is lost on the next `./build_binder.sh clean` or `./build_interfaces.sh cleanall`. It performs two operations:

1. **Parse** AIDL source files to extract Doxygen comment blocks and associate them with their target declarations.
2. **Inject** those comments into the corresponding generated C++ header files, matching by declaration name.

### **2.2 AIDL Comment Parsing**

The parser extracts `/** ... */` Doxygen-style comment blocks (distinguished from `/* ... */` license headers by the double-asterisk opening). Declarations are accumulated across lines rather than read one line at a time, because the two do not line up: `interface I` opens its body on the following line, and a method's parameters may be wrapped over several. A statement ends at `;`, at `{`/`}`, or - inside an enum - at a `,`.

Three comment positions are recognised:

- **Preceding block** - the common case. Blank lines and AIDL annotations (`@VintfStability`, `@Backing`, etc.) between the block and the declaration are skipped, and where a type carries blocks both before and after its annotations the nearer one wins, as it does in Doxygen.
- **Trailing comment** - `int intValue; /**< 32-bit signed integer value. */` and `BRIGHTNESS = 0, //!< Picture parameter is Brightness`. Both spellings document the declaration they follow.
- **File block** - a block before the `package` statement documents the file, not the first type in it (the `sensor` interfaces use `@file` blocks). It is injected at the top of the generated header, with its `@file` tag retargeted from `State.aidl` to `State.h`.

Supported declaration types:

| AIDL Declaration | Example |
|---|---|
| Interface | `interface IBootReason` |
| Parcelable | `parcelable Capabilities` |
| Enum | `enum BootCause` |
| Method | `void reboot(in ResetType resetType, in String reasonString)` |
| Parcelable field | `BootCause[] supportedBootCauses;` |
| Enum value | `WATCHDOG = 0,` |
| Constant | `const @utf8InCpp String serviceName = "BootReason"` |

### **2.3 C++ Header Matching**

Names are identical between AIDL source and generated C++. The tool matches by **identifier name only** -- no type matching is required.

For each module, the tool processes generated headers in `{module}/{version}/include/` (the module-local layout that replaced `stable/generated/`). It **skips**:

- `Bp*.h` files (binder proxy implementation)
- `Bn*.h` files (binder stub implementation)

These are internal binder machinery and not part of the public API surface. The tool targets:

- `I*.h` files (abstract interface declarations)
- Enum headers (e.g., `BootCause.h`)
- Parcelable headers (e.g., `Capabilities.h`)

### **2.4 Signature Mapping**

The tags that describe the call itself cannot be copied verbatim, because §1.3's signature transformation moved the return value into an out parameter and made every method return `::android::binder::Status`. For methods, the tool rewrites them:

| AIDL | Generated C++ |
|---|---|
| `@returns <text>` | `@param[out] _aidl_return <text>` |
| `@retval <value> <text>` | a list item under that out parameter |
| `@exception <any spelling of>EX_FOO <text>` | `@retval ::android::binder::Status::EX_FOO <text>` |

A `@returns` describing the returned `Status` is added, since that is what the C++ method now returns. The AIDL sources spell the exception several ways (`binder::Status EX_ILLEGAL_STATE`, `binder::Status::Exception::EX_NONE`, `::android::binder::Status::EX_NULL_POINTER`), so the mapping keys off the `EX_` value and normalises the rest. A `void` AIDL method that documents a return value has nothing to map onto; the tool leaves the tags alone and reports them under `--verbose`.

Type, field and enum-value comments are copied through unchanged.

### **2.5 Idempotency**

Injected comments are preceded by a `// @aidl-doc` marker line:

```cpp
// @aidl-doc
/**
 * Performs a shutdown and warm reboot of the device.
 * ...
 */
```

On subsequent runs, the tool removes marked blocks before writing new ones, so it can run on every build without accumulating duplicates. The marker is a plain `//` comment rather than a tag inside the block: as `/** @aidl-doc`, Doxygen reads it as the unknown command `@aidl` and warns once per injected comment.

### **2.6 CLI Interface**

```
scripts/aidl_comment_inject.py [<module> ...]  \  # Components, or omit for all
    [--repo-root <path>]                       \  # Checkout to work on
    [--version <ver>]                          \  # Version directory (default: current)
    [--aidl-dir <d> --include-dir <d>]         \  # Explicit trees, bypassing discovery
    [--validate]                               \  # Check coverage; writes nothing
    [--strip]                                  \  # Remove injected blocks again
    [--dry-run]                                \  # Preview changes without modifying files
    [--verbose]                                   # Detailed logging, plus unmatched docs
```

### **2.7 Validation**

`--validate` writes nothing. It reports, with file and line, where the documentation does not cover the AIDL:

| Category | Finding |
|---|---|
| `coverage` | a type, method, field or constant carries no documentation |
| `params` | a parameter is not documented, or a `@param` names a parameter that does not exist |
| `returns` | a value-returning method does not document its return, or a `void` method documents one |
| `headers` | a documented member has no matching declaration in the generated C++ (drift) |

`coverage` applies to every declaration, enum values and union fields included — an undocumented member of either is an error like any other.

| Status | Meaning |
|---|---|
| `0` | nothing to report |
| `1` | one or more findings |

The `headers` check needs generated bindings to compare against and is skipped when a component has none; everything else runs on the AIDL alone, so validation works on a fresh clone.

The parameter check is worth the run on its own - `IBootReason.setBootCause` and `IBootReason.reboot` both document a `causeString` parameter that is actually named `reasonString`, and nine methods across `drm` and `panel` document a return value while being declared `void`.

Validation is deliberately not wired into `build_modules.sh`: injection there is a comment-only step that must not fail a build. Run it in CI or before a release:

```bash
./scripts/validate_aidl.sh <component>                 # runs it as check 5
scripts/aidl_comment_inject.py --validate              # whole cohort
scripts/aidl_comment_inject.py --validate broadcast    # one component
```

---

## **3. Release Workflow Integration**

### **3.1 The Release Pipeline**

Injection is not release-only: `build_modules.sh` runs it on every build, immediately after the CMake configure step that regenerates the bindings and before compilation, so `<module>/current/include/` and the headers staged into `out/build/include/` are always documented (set `HALIF_SKIP_DOC_INJECT=1` to skip). Because `release.sh` regenerates a snapshot's bindings through `build_modules.sh`, frozen snapshots pick the documentation up as well.

Comment injection is designed as one step in the broader release pipeline. The full workflow:

```
1. Freeze Interface
   └── freeze_interface.sh <module>
   └── AIDL compiler freezes interface as integer version (v1, v2, ...)
   └── Frozen AIDL files stored in stable/aidl/{module}/{version}/

2. Generate C++ Code
   └── AIDL compiler generates C++ stubs/proxies/headers
   └── Output in stable/generated/{module}/{version}/

3. Inject Documentation                          <-- NEW STEP
   └── aidl_comment_inject.py
   └── AIDL Doxygen comments injected into generated C++ headers
   └── Headers now contain full API documentation

4. Generate API Reference
   └── Doxygen processes annotated C++ headers
   └── Produces HTML/PDF API reference documentation

5. Commit Release
   └── Frozen AIDL, generated C++, annotated headers, and docs all committed
   └── Both pre-AIDL (source) and post-AIDL (generated) directories versioned
```

### **3.2 Pre-AIDL and Post-AIDL Directory Structures**

The release produces two parallel directory structures, both versioned:

**Pre-AIDL (source)**:
```
bootreason/current/
  com/rdk/hal/bootreason/
    IBootReason.aidl           # Source with Doxygen comments
    BootCause.aidl      # Source with Doxygen comments
    Capabilities.aidl    # Source with Doxygen comments
    interface.yaml       # Interface metadata
```

**Post-AIDL (generated + annotated)**:
```
stable/generated/bootreason/current/
  include/com/rdk/hal/bootreason/
    IBootReason.h              # Generated C++ with injected Doxygen comments
    BpBoot.h             # Proxy (no comments injected)
    BnBoot.h             # Stub (no comments injected)
    BootCause.h         # Generated enum with injected comments
    Capabilities.h       # Generated parcelable with injected comments
  com/rdk/hal/bootreason/
    IBootReason.cpp            # Generated implementation
    ...
```

### **3.3 Existing Precedent**

The build system already performs post-processing on generated C++ headers. In `build_interfaces.sh`, a step injects missing `#include <mutex>` directives into generated proxy headers that reference `std::mutex`. The comment injection tool follows the same pattern -- a post-generation fixup that addresses a gap in the AIDL compiler's output.

---

## **4. Versioning Scheme**

### **4.1 AIDL Integer Versions vs. Display Versions**

Google's AIDL compiler enforces integer-only versions. The generated C++ code exposes this via:

```cpp
static const int32_t VERSION = 1;          // Compile-time constant
virtual int32_t getInterfaceVersion() = 0; // Runtime query
```

The `getInterfaceVersion()` method returns `int32_t` -- it cannot represent sub-versions like `1.2`. This is a hard constraint of the binder protocol.

### **4.2 Composite Version Model**

To support documentation-only revisions without requiring a full interface freeze, the project adopts a composite version model:

```
0.MAJOR.MINOR.BUGFIX
```

Where:

- **0** -- Prefix indicating pre-1.0 development phase
- **MAJOR** -- Corresponds to the latest AIDL frozen version (0 if never frozen)
- **MINOR** -- Backward-compatible functional enhancements
- **BUGFIX** -- Bug fixes and documentation-only changes

### **4.3 Version Lifecycle**

| State | AIDL Frozen Version | Display Version |
|---|---|---|
| Initial development (unfrozen) | (none) | 0.0.0.0 |
| Documentation update | (none) | 0.0.0.1 |
| First interface freeze | 1 | 0.1.0.0 |
| Documentation update to v1 | 1 | 0.1.0.1 |
| Minor enhancement | 1 | 0.1.1.0 |
| Second interface freeze | 2 | 0.2.0.0 |

The AIDL compiler continues to use integer versions internally. The composite version is a **metadata layer** stored in `interface.yaml` and displayed in documentation and generated header comments.

For the full versioning philosophy, see [Interface Version Alignment](interface_version_alignment.md).

---

## **5. Before and After Examples**

### **5.1 Interface Header (IBootReason.h)**

**Before injection:**

```cpp
class IBootReason : public ::android::IInterface {
public:
  DECLARE_META_INTERFACE(Boot)
  static const int32_t VERSION = 1;
  static const ::std::string& serviceName();
  virtual ::android::binder::Status getCapabilities(
      ::com::rdk::hal::bootreason::Capabilities* _aidl_return) = 0;
  virtual ::android::binder::Status reboot(
      ::com::rdk::hal::bootreason::ResetType resetType,
      const ::android::String16& reasonString) = 0;
};
```

**After injection:**

```cpp
// @aidl-doc
/**
 *  @brief     Boot HAL interface.
 *  @author    Luc Kennedy-Lamb
 *  @author    Peter Stieglitz
 *  @author    Douglas Adler
 */
class IBootReason : public ::android::IInterface {
public:
  DECLARE_META_INTERFACE(Boot)
  static const int32_t VERSION = 1;
  // @aidl-doc
  /** The service name to publish. */
  static const ::std::string& serviceName();
  // @aidl-doc
  /**
   * Gets the capabilities of the boot service.
   *
   * @param[out] _aidl_return Capabilities parcelable.
   *
   * @returns ::android::binder::Status - ::android::binder::Status::EX_NONE on success.
   */
  virtual ::android::binder::Status getCapabilities(
      ::com::rdk::hal::bootreason::Capabilities* _aidl_return) = 0;
  // @aidl-doc
  /**
   * Performs a shutdown and warm reboot of the device.
   *
   * A number of reset types can be applied as part of the reboot process.
   * On success this function does not return.
   *
   * @param[in] resetType     ResetType value
   * @param[in] reasonString  Free-form reset reason string (64 bytes)
   *
   * @returns ::android::binder::Status - ::android::binder::Status::EX_NONE on success.
   */
  virtual ::android::binder::Status reboot(
      ::com::rdk::hal::bootreason::ResetType resetType,
      const ::android::String16& reasonString) = 0;
};
```

An interface that documents exceptions and specific return values, `IFrontend::getCapabilities()`, comes out as:

```cpp
// @aidl-doc
/**
 * @brief Get the supported capabilities for the given frontend type.
 *
 * @param[in] frontendType A type obtained from getFrontendTypes().
 *
 * @param[out] _aidl_return The capabilities of this frontend for the given frontend type.
 *
 * @returns ::android::binder::Status - ::android::binder::Status::EX_NONE on success, or one of the values below.
 * @retval ::android::binder::Status::EX_ILLEGAL_ARGUMENT The frontendType is not supported by this frontend.
 */
virtual ::android::binder::Status getCapabilities(
    ::com::rdk::hal::broadcast::frontend::FrontendType frontendType,
    ::com::rdk::hal::broadcast::frontend::FrontendCapabilities* _aidl_return) = 0;
```

and `IFrontend::isOpen()`, whose AIDL documents `@retval true` / `@retval false`, becomes:

```cpp
// @aidl-doc
/**
 * @brief Check whether the frontend is already opened.
 *
 * @param[out] _aidl_return Open state of the frontend.
 *   - true: The frontend is opened by a client.
 *   - false: The frontend is not opened.
 *
 * @returns ::android::binder::Status - ::android::binder::Status::EX_NONE on success.
 */
virtual ::android::binder::Status isOpen(bool* _aidl_return) = 0;
```

### **5.2 Enum Header (BootCause.h)**

**Before injection:**

```cpp
enum class BootCause : int32_t {
  ERROR_UNKNOWN = -1,
  WATCHDOG = 0,
  MAINTENANCE_REBOOT = 1,
  COLD_BOOT = 4,
};
```

**After injection:**

```cpp
// @aidl-doc
/**
 *  @brief     Boot reasons.
 */
enum class BootCause : int32_t {
  // @aidl-doc
  /** Boot Reason is unknown. */
  ERROR_UNKNOWN = -1,
  // @aidl-doc
  /** Boot Reason is due to Watchdog Timer. */
  WATCHDOG = 0,
  // @aidl-doc
  /** Boot Reason is due to Maintenance Reboot. */
  MAINTENANCE_REBOOT = 1,
  // @aidl-doc
  /** Boot Reason is due to Cold Boot. */
  COLD_BOOT = 4,
};
```

### **5.3 Parcelable Header (Capabilities.h)**

**Before injection:**

```cpp
class Capabilities : public ::android::Parcelable {
public:
  ::std::vector<::com::rdk::hal::bootreason::BootCause> supportedBootCauses;
  ::std::vector<::com::rdk::hal::bootreason::ResetType> supportedResetTypes;
};
```

**After injection:**

```cpp
// @aidl-doc
/**
 *  @brief     Boot service capabilities definition.
 */
class Capabilities : public ::android::Parcelable {
public:
  // @aidl-doc
  /** Array of boot causes supported by the boot service. */
  ::std::vector<::com::rdk::hal::bootreason::BootCause> supportedBootCauses;
  // @aidl-doc
  /** Array of reset types supported by the boot service. */
  ::std::vector<::com::rdk::hal::bootreason::ResetType> supportedResetTypes;
};
```

---

## **6. Conclusion**

The comment injection approach solves the documentation gap created by Google's AIDL compiler without modifying the compiler itself or diverging from the standard AIDL toolchain. By operating as a post-processing step in the release pipeline, it:

- Preserves the existing AIDL build workflow unchanged.
- Produces C++ headers that are both functionally correct and fully documented.
- Enables Doxygen to generate API references that match the actual C++ interface engineers consume.
- Provides build-time validation to prevent documentation from drifting out of sync with the interface.

The tool, the release workflow, and the composite versioning scheme together form a complete documentation strategy that scales across all HAL interface modules.

---

## **Version History**

| **Version** | **Date** | **Author** | **Comments** |
|---|---|---|---|
| Draft | 6th March 2026 | Gerald Weatherup | Initial whitepaper outlining release documentation strategy for AIDL-generated C++ interfaces. |
