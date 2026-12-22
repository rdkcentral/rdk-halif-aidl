---
bibliography: middleware_interface_version_consumption.bib
link-citations: true
geometry:
  - top=25mm
  - left=25mm
  - right=20mm
  - bottom=30mm
papersize: a4
toc: true
include-before: |
  # Consuming Generated AIDL Interfaces in Middleware {-}

  Design note for middleware developers, vendor interface implementers and platform integrators.

  ## Document Information {-}

  | Field | Value |
  |---|---|
  | Status | Proposed consumption policy |
  | Version | 1.2 |
  | Evidence reviewed | 17 November 2026 |
  | Repository revision | `b706337ad625cc5128ed622265189ba4a27cdec8` |

header-includes:
  - \usepackage{microtype}
  - \microtypesetup{protrusion=true,expansion=true}
  - \usepackage{etoolbox}
  - \setcounter{secnumdepth}{2}
  - \pretocmd{\section}{\clearpage}{}{}
---

<!--
Render from this directory:
pandoc middleware_interface_version_consumption.md --pdf-engine=lualatex --citeproc \
  -o middleware_interface_version_consumption.pdf
-->

# Recommendation

This note considers the generated C++ bindings for Android Interface Definition Language ([AIDL](#term-aidl))
interfaces. Each middleware process should use one binding version per interface. Middleware *source* may retain
integrations for several versions, but each *build* should select one. This selection defines the contract
middleware expects; it does not identify or verify the version implemented by the vendor.

*Before v1*, increments to the major field `x` in `0.x.y.z` may introduce breaking changes. This note examines
the resulting code and runtime risks, rather than build, installation or dependency-resolution mechanisms.
The following are the core problems with respect to supporting multiple, *incompatible* versions in the same
middleware component *build*:

1. Versioned filenames do not isolate generated C++ types. Loading incompatible versions together can cause
   symbol collisions or runtime failures, even when linking succeeds.
2. Supporting several versions requires parallel code paths, conversions and ongoing maintenance. Loading
   multiple bindings also increases process memory use.
3. Neither Binder nor an adapter can reproduce behaviour that the vendor implementation does not provide.
4. Each supported integration requires qualification; runtime selection and coexistence expand the test matrix.
5. `halcompat.h` can compare a selected binding with the server's reported version, but cannot load another binding
   or make an incompatible pairing work.

These concerns apply to incompatible pre-v1 versions. From v1 onwards, Stable AIDL requires backward-compatible
interface changes [@android-stable-aidl]. Middleware can use one generated binding across compatible service
versions, gating newer features against the server's reported version instead of loading a separate binding for
each version. Servers will get compatibility for free through AIDL's versioning model.

# Why Multiple Versions Conflict in One Process Space

Versioned shared objects can coexist on disk while exposing identical C++ type names and Binder descriptors.
Consequently, incompatible versions are not safe to combine within one process.

## Generated C++ Types Keep the Same Names

The generated bootreason bindings illustrate the problem. Versions `0.1.0.0` and `0.2.0.0` both define
`com::rdk::hal::bootreason::IBootReason`, and use the same header path and Binder descriptor.

However, their C++ method signatures differ:

```cpp
// 0.1.0.0
setBootCause(BootCause, const android::String16&);
// 0.2.0.0
setBootCause(BootCause, const std::string&);
```

Although the method signature changes, the qualified class name remains the same. Both versions also define symbols
with identical names, including `IBootReason::serviceName()`.

This change affects the C++ interface, but not the [wire format](#term-wire): both versions encode the string as
UTF-16. A difference in generated C++ therefore does not, by itself, establish wire incompatibility.

The compiler cannot treat these definitions as distinct types. Including both headers causes conflicting
declarations. Compiling separate translation units against different headers avoids that immediate diagnostic, but
still defines the same C++ type differently within one program, contrary to the [One Definition Rule](#term-odr).

## Linking Both Versions Can Cause Runtime Errors

The library filenames include the interface version; generated C++ type names and many exported symbols do not.
The build neither places each version in a distinct C++ namespace nor assigns separate
[Executable and Linkable Format](#term-elf) (ELF) symbol versions.

Linking `libbootreason-v0.1.0.0-cpp.so` with `libbootreason-v0.2.0.0-cpp.so` therefore does not isolate their
symbols. Both provide definitions associated with `com::rdk::hal::bootreason::IBootReason`.

The linker does not necessarily reject shared objects that export symbols with the same names. Linking may
therefore succeed without demonstrating that runtime references will resolve to the intended definitions.

When both objects load into one process, the dynamic linker may bind a reference to an unintended definition.
The caller can then execute code that does not match the header against which it was compiled, causing runtime
failures that a successful build and link cannot reveal.

Distinct filenames and a successful link are therefore insufficient evidence of isolation. Android's Stable AIDL
build rules likewise prohibit a process from depending on multiple versions of one interface [@android-stable-aidl].
This is relevant precedent, although the Android build checks do not apply to this project.

## Loading Plugins Does Not Isolate Versions

Loading each version as a plugin does not, by itself, isolate its symbols: `dlopen()` uses the process's ordinary
symbol namespace. Some Linux loaders support separate namespaces, but these require deliberate configuration
[@linux-dlopen]. Middleware must also prevent generated C++ objects from crossing those boundaries. The current
build provides no such isolation.

## Binder Does Not Convert Between Versions

Incompatible versions may use different transaction identifiers, parcel layouts or operation semantics. Binder
does not negotiate between these contracts. The service descriptor identifies the interface, but not a compatible
version.

A client built against an incompatible version may invoke an unknown transaction, fail to decode a reply or
misinterpret valid data. Installing another generated library does not change the service implementation.
Middleware therefore needs an integration tested against the service it reaches.

# Costs of Supporting Several Versions

Resolving symbol collisions would not eliminate the other costs of supporting several interface contracts.

## Code Size and Runtime Overhead

Each generated library contains proxies, server stubs, parcelables and associated metadata. The current build does
not produce a client-only subset. Loading additional versions therefore adds the full generated binding to the
process. Where contracts differ, middleware also needs version-specific calls, data conversions and callback
handling. Higher-level logic may remain shared, but distinct interface behaviour requires corresponding integration
paths.

Each installed version consumes target storage. When middleware loads a library, its code and data also occupy
process memory. Shared libraries may share pages between processes using the same version, but separate versions
are not combined. The actual footprint depends on the product and should be measured on the target.

Build-time selection includes only the integration required by that middleware build. Other versions can remain
installed on the target without being loaded into the process.

## Adapters Require Explicit Behavioural Policies

An adapter can rename a method or convert a value, but cannot synthesise behaviour absent from the service.
Differences in event ordering, cancellation, resource ownership and error semantics require explicit policies.
Reducing every version to a common denominator may also prevent middleware from using newer features.

Middleware may also implement callback interfaces. Any adapter must account for both call directions, callback
types, service restarts and reconnections.

## Testing and Maintenance

Each supported version must be qualified against the vendor contract it claims to support. For bootreason,
supporting `0.1.0.0` and `0.2.0.0` requires testing both call paths, data conversions, error handling and service
restarts.

A universal binary additionally requires testing version selection and symbol isolation. Separate builds
still require qualification against each supported contract, but avoid runtime selection and the coexistence of
multiple bindings within one process.

Every retained integration increases maintenance effort and complicates failure diagnosis. A version remains
a product dependency until all consumers have migrated.

# Recommended Approach

Middleware must select a binding without knowing which version the vendor implements.

## Choose One Interface Version for Each Middleware Build

Keep common middleware logic and select one generated binding per build. This identifies the contract middleware
expects; it does not identify the version implemented by the vendor.

For bootreason, versions `0.1.0.0` and `0.2.0.0` expose different `setBootCause` signatures. Separate builds can
reuse the higher-level policy without loading both definitions of `IBootReason` into one process.

If the selected binding is incompatible with the vendor, the product must decide whether to reject the operation,
degrade the feature or accept the associated risk. Including additional bindings does not, in itself, identify a
compatible version.

## Use halcompat.h as a Guard

The existing [halcompat.h](../../common/0.3.0.0/halcompat.h) provides a compatibility guard. It compares the
selected binding with the server's reported version; it does not load another binding or adapt an incompatible
interface. The guard is needed only for pre-v1 components: once a component is frozen, middleware does not require
`halcompat.h` and uses the standard `getInterfaceVersion()` check instead.

# Example: Supporting Bootreason 0.1.0.0 and 0.2.0.0 in One Process

Assume one middleware process must work with either vendor version, and cannot determine the version at build time.
It must carry both integrations, identify which one matches the running service, and prevent their generated C++
types and symbols from colliding. The diagram shows one possible design using separate dynamic-linker namespaces
inside the same process.

```text
                 One middleware process / address space
+-------------------------------------------------------------------+
| Middleware core: neutral types, selector and C interface          |
|             |                                     |               |
|  +----------v-----------+             +-----------v----------+    |
|  | Linker namespace 0.1 |             | Linker namespace 0.2 |    |
|  | adapter + binding    |             | adapter + binding    |    |
|  | bootreason 0.1.0.0   |             | bootreason 0.2.0.0   |    |
|  +----------+-----------+             +-----------+----------+    |
+-------------|-------------------------------------|---------------+
              +--- selected adapter calls Binder ---+
                              |
                    Vendor service (one version)
```

Each adapter must be compiled against the headers and shared library for its Bootreason version. Load the adapters
into separate symbol namespaces, for example with `dlmopen()` where the target loader supports it
[@linux-dlopen]. `RTLD_LOCAL` alone is insufficient. Each namespace must also resolve its own dependencies; the
target's Binder runtime must work correctly when loaded this way.

If the target loader cannot isolate namespaces, the build must provide equivalent type and symbol isolation.
Changing only the shared-library filenames is not sufficient. Without that isolation, the two versions cannot safely
be loaded into one process.

The middleware core must not include either version's generated headers. Instead, it exposes one version-neutral C
interface between the core and adapters. That boundary uses middleware-owned data types, opaque handles and
explicit error results. Generated C++ objects, Binder smart pointers, parcelables, exceptions and C++ library
types must not cross it.

At start-up, the selector asks each adapter to query the service and run `halcompat::isCompatible()` for its own
binding. Under the pre-v1 rules, a released 0.1 service matches the 0.1 adapter, while a released 0.2 service
matches the 0.2 adapter. The selector must require exactly one match and route all operations through it. No match
requires an explicit failure, degraded-operation or risk-acceptance policy; multiple matches are ambiguous and must
be treated as an error. The selector must not silently call through an incompatible binding. An unfrozen service
cannot distinguish the adapters when both opt into unfrozen use. Repeat the compatibility check after service
reconnection.

Each adapter must translate the neutral data model to its generated interface and back. For example, the neutral
`setBootCause` operation could accept a UTF-8 string. The 0.1 adapter converts it to `android::String16`; the 0.2
adapter passes `std::string`. Both generated proxies encode the string as UTF-16 on the Binder wire. The adapters
must also translate enum and parcelable values, Binder errors, callbacks and service-death events.

This design requires two adapters, a selector, a C interface, isolated symbol namespaces and mappings for every
operation and callback. It also requires tests with both vendor versions, a mismatched or unavailable service,
service restarts, error paths and simultaneous loading of both adapters. Namespace isolation must be verified with
the target toolchain and Binder runtime. Separate namespaces isolate symbol lookup; they do not provide memory or
crash isolation. And this is only for *two* versions.

# Conclusion

Use one version of each interface per process. Retain support for other versions in shared source and select one
for each build. Supporting several incompatible versions of the same interface in one process would require
demonstrated type and symbol isolation, as well as qualification against every supported vendor. Distinct library
names alone provide no such guarantee.

# Appendix

This appendix defines technical terms and lists the repository sources used.

## Glossary

[AIDL]{#term-aidl}
: Android Interface Definition Language, used to generate Binder interface bindings.

[ELF]{#term-elf}
: Executable and Linkable Format, used for Linux executables and shared objects.

[ODR]{#term-odr}
: One Definition Rule: C++ rules governing definitions of types and other entities across a program.

[Wire Format]{#term-wire}
: The Binder transaction identifiers, encoded values and rules for messages exchanged between processes.

## Evidence Index {#evidence-index}

These links point to the implementation at revision `b706337ad625cc5128ed622265189ba4a27cdec8`.

- [HandleModules.cmake](../../CMakeModules/HandleModules.cmake): defines versioned library targets without placing
  generated types in version-specific namespaces or assigning ELF symbol versions.
- [Release script](../../scripts/release.sh): computes release versions and checks for breaking changes.
- [halcompat.h](../../common/0.3.0.0/halcompat.h): checks whether a selected binding is compatible with the
  server's reported version.
- [Bootreason 0.1 header](../../bootreason/0.1.0.0/include/com/rdk/hal/bootreason/IBootReason.h) and
  [0.2 header](../../bootreason/0.2.0.0/include/com/rdk/hal/bootreason/IBootReason.h): identical qualified type
  names, different string parameter types and version constants.
- [Bootreason 0.1 source](../../bootreason/0.1.0.0/src/com/rdk/hal/bootreason/IBootReason.cpp) and
  [0.2 source](../../bootreason/0.2.0.0/src/com/rdk/hal/bootreason/IBootReason.cpp): matching Binder descriptors,
  service names and the two string serialisation paths.

## Bibliography

The references provide background on Stable AIDL and Linux dynamic loading.
