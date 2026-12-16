---
theme: default
colorSchema: dark
title: Consuming Generated AIDL Interfaces in Middleware
---

# One binding per process

## Consuming generated AIDL interfaces in middleware

<p class="lead">Why each middleware process should use one generated binding version per interface.</p>

<div class="takeaway">
  <strong>Middleware source may support several versions.</strong>
  Each build selects one, and that selection defines the contract middleware expects. It does not identify or verify
  the version the vendor implements.
</div>

<div class="meta">RDK HAL AIDL · Design note, version 1.2</div>

---

# The recommendation

<div class="cards three">
  <div class="card">
    <span class="step">01</span>
    <h3>Share the source</h3>
    Keep common middleware logic; retain integrations for several versions in source.
  </div>
  <div class="card">
    <span class="step">02</span>
    <h3>Select one per build</h3>
    Each middleware build uses one generated binding version per interface.
  </div>
  <div class="card">
    <span class="step">03</span>
    <h3>Define the mismatch policy</h3>
    If the vendor turns out to be incompatible: reject the operation, degrade the feature or accept the risk.
  </div>
</div>

<div class="takeaway warning">
  The build-time choice states what the middleware <strong>expects</strong>. It does not establish what the vendor
  <strong>provides</strong>.
</div>

---

# Before v1 and from v1

<div class="cards two">
  <div class="card warning-card">
    <h3>Before v1: <code>0.x.y.z</code></h3>
    An increment to the major field <code>x</code> may break the interface. This note concerns supporting several of
    these <em>incompatible</em> versions in one middleware build.
  </div>
  <div class="card">
    <h3>From v1: Stable AIDL</h3>
    Changes must be backward-compatible. Middleware uses <strong>one</strong> generated binding across compatible
    service versions and gates newer features on the server's reported version.
  </div>
</div>

<div class="takeaway">
  From v1, servers get compatibility for free through AIDL's versioning model; there is no need to load a separate
  binding for each version.
</div>

---

# Five core problems

Supporting several <em>incompatible</em> versions in one middleware build:

<div class="problems">
  <div><span>1</span><p>Versioned filenames do not isolate generated C++ types: symbol collisions or runtime failures, even when linking succeeds.</p></div>
  <div><span>2</span><p>Several versions need parallel code paths, conversions and maintenance, and loading them increases process memory.</p></div>
  <div><span>3</span><p>Neither Binder nor an adapter can reproduce behaviour the vendor implementation does not provide.</p></div>
  <div><span>4</span><p>Every integration needs qualification; runtime selection and coexistence expand the test matrix.</p></div>
  <div><span>5</span><p><code>halcompat.h</code> can compare a binding with the server's version, but cannot load another binding or make an incompatible pairing work.</p></div>
</div>

---

# Same names, different C++ contracts

Bootreason `0.1.0.0` and `0.2.0.0` share one generated identity:

<div class="identity">
  <code>com::rdk::hal::bootreason::IBootReason</code>
  <span>same header path · same Binder descriptor · same symbol names, such as <code>IBootReason::serviceName()</code></span>
</div>

<div class="cards two">
  <div class="card">
    <h3>0.1.0.0</h3>
    <pre><code>setBootCause(
  BootCause,
  const android::String16&amp;)</code></pre>
  </div>
  <div class="card">
    <h3>0.2.0.0</h3>
    <pre><code>setBootCause(
  BootCause,
  const std::string&amp;)</code></pre>
  </div>
</div>

<div class="caption">
  The C++ interface changed, but not the wire format: both encode the string as UTF-16. Including both headers
  conflicts; compiling separate units against each breaks the One Definition Rule.
</div>

---

# Linking can succeed and still be wrong

<div class="cards two">
  <div class="card">
    <h3>What the filenames version</h3>
    <code>libbootreason-v0.1.0.0-cpp.so</code><br>
    <code>libbootreason-v0.2.0.0-cpp.so</code>
  </div>
  <div class="card warning-card">
    <h3>What they do not</h3>
    Generated C++ type names and exported symbols. There are no per-version C++ namespaces and no ELF symbol
    versions.
  </div>
</div>

- The linker need not reject shared objects exporting the same symbol names.
- At runtime, the dynamic linker may bind a reference to the unintended definition.
- The caller then runs code that does not match the header it was compiled against.

<div class="takeaway">
  Distinct filenames and a successful link are <strong>not evidence of isolation</strong>. Android's Stable AIDL build
  likewise forbids a process from depending on several versions of one interface.
</div>

---

# Neither plugins nor Binder solve it

<div class="cards two">
  <div class="card">
    <h3>Plugins do not isolate versions</h3>
    <code>dlopen()</code> uses the process's ordinary symbol namespace. Separate loader namespaces need deliberate
    configuration, and generated C++ objects must not cross them. The current build provides no such isolation.
  </div>
  <div class="card">
    <h3>Binder does not convert versions</h3>
    Incompatible versions may differ in transaction IDs, parcel layouts or semantics. The descriptor identifies the
    interface, not a compatible version.
  </div>
</div>

A client built against an incompatible version may invoke an unknown transaction, fail to decode a reply or
misinterpret valid data.

<div class="takeaway warning">
  Installing another generated library does not change the service implementation.
</div>

---

# The costs of several versions

<div class="cards three">
  <div class="card">
    <h3>Code and memory</h3>
    Each binding brings proxies, stubs, parcelables and metadata; there is no client-only subset. Versions use target
    storage and process memory, and separate versions are not shared. Measure on the target.
  </div>
  <div class="card">
    <h3>Behavioural policies</h3>
    An adapter can rename or convert, not synthesise behaviour. Event ordering, cancellation, ownership and errors need
    explicit policies, in both call directions.
  </div>
  <div class="card">
    <h3>Testing and maintenance</h3>
    Each version needs qualification: call paths, conversions, errors and restarts. Every retained integration adds
    maintenance and complicates diagnosis.
  </div>
</div>

<div class="takeaway">
  Build-time selection includes only the integration a build needs. Other versions can stay installed without being
  loaded into the process.
</div>

---

# Recommended approach

<div class="flow">
  <div class="box">
    <strong>Middleware build</strong>
    <span>Select one generated binding per interface</span>
  </div>
  <div class="arrow">→</div>
  <div class="box-strong">
    <strong>Version-specific integration</strong>
    <span>For bootreason: the String16 or the std::string signature</span>
  </div>
  <div class="arrow">→</div>
  <div class="box">
    <strong>Shared middleware logic</strong>
    <span>Reused by every build</span>
  </div>
</div>

<div class="cards two">
  <div class="card">
    <h3><code>halcompat.h</code> is a guard</h3>
    Compares the selected binding with the server's reported version.
  </div>
  <div class="card warning-card">
    <h3>It is not an adapter</h3>
    It does not load another binding or adapt an incompatible interface.
  </div>
</div>

---

# Example: both versions in one process

<p class="lead small">What it would take to support bootreason <code>0.1.0.0</code> and <code>0.2.0.0</code> when the
vendor version is unknown at build time.</p>

<div class="process">
  <div class="process-label">One middleware process / address space</div>
  <div class="core">Middleware core: neutral types, selector and C interface</div>
  <div class="namespaces">
    <div class="ns">
      <strong>Linker namespace 0.1</strong>
      <span>adapter + binding bootreason 0.1.0.0</span>
    </div>
    <div class="ns">
      <strong>Linker namespace 0.2</strong>
      <span>adapter + binding bootreason 0.2.0.0</span>
    </div>
  </div>
</div>
<div class="arrow center">↓ selected adapter calls Binder ↓</div>
<div class="vendor">Vendor service (one version)</div>

---

# What the example requires

<div class="cards three">
  <div class="card">
    <h3>Symbol isolation</h3>
    Load adapters into separate namespaces, e.g. <code>dlmopen()</code>; <code>RTLD_LOCAL</code> alone is
    insufficient. Each namespace resolves its own dependencies, and Binder must work when loaded this way.
  </div>
  <div class="card">
    <h3>Neutral C interface</h3>
    The core includes no generated headers. Only middleware-owned types, opaque handles and explicit errors cross the
    boundary—no generated objects, Binder pointers, parcelables or exceptions.
  </div>
  <div class="card">
    <h3>Translation</h3>
    Each adapter maps the neutral model to its interface: UTF-8 to <code>String16</code> for 0.1,
    <code>std::string</code> for 0.2. Plus enums, parcelables, errors, callbacks and service death.
  </div>
</div>

<div class="caption">Without equivalent type and symbol isolation, the two versions cannot safely share one process.</div>

---

# Selecting the adapter

At start-up, each adapter queries the service and runs `halcompat::isCompatible()` for its own binding.

<div class="cards three">
  <div class="card">
    <h3>Exactly one match</h3>
    Route all operations through it.
  </div>
  <div class="card warning-card">
    <h3>No match</h3>
    Apply an explicit failure, degraded-operation or risk-acceptance policy.
  </div>
  <div class="card warning-card">
    <h3>Several matches</h3>
    Ambiguous: treat as an error. An unfrozen service cannot distinguish adapters that both opt in.
  </div>
</div>

<div class="takeaway">
  Never silently call through an incompatible binding, and repeat the check after every service reconnection.
</div>

---

# And this is only for two versions

<div class="cost-list">
  <span>Two adapters</span>
  <span>A selector</span>
  <span>A version-neutral C interface</span>
  <span>Isolated symbol namespaces</span>
  <span>Mappings for every operation and callback</span>
</div>

Tests are needed for both vendor versions, a mismatched or unavailable service, restarts, error paths and both
adapters loaded together. Namespace isolation must be verified with the target toolchain and Binder runtime.

<div class="takeaway warning">
  Separate namespaces isolate <strong>symbol lookup</strong>. They do not provide memory or crash isolation.
</div>

---

# Conclusion

<div class="decision">
  <div>
    <span class="label">Do</span>
    <strong>One version of each interface per process; retain other versions in shared source and select one per
    build</strong>
  </div>
  <div class="decision-mark">vs</div>
  <div>
    <span class="label">Avoid</span>
    <strong>Several incompatible versions of one interface in the same process</strong>
  </div>
</div>

<div class="takeaway">
  Doing so would require demonstrated type and symbol isolation and qualification against every supported vendor.
  Distinct library names alone provide no such guarantee.
</div>

---

# Further reading

- [Design note: Consuming generated AIDL interfaces in middleware](../../whitepapers/middleware_interface_version_consumption.md)
- [BootReason 0.1.0.0 header](../../../bootreason/0.1.0.0/include/com/rdk/hal/bootreason/IBootReason.h) ·
  [0.2.0.0 header](../../../bootreason/0.2.0.0/include/com/rdk/hal/bootreason/IBootReason.h)
- [halcompat.h](../../../common/0.3.0.0/halcompat.h) ·
  [HandleModules.cmake](../../../CMakeModules/HandleModules.cmake)
- [Android Stable AIDL](https://source.android.com/docs/core/architecture/aidl/stable-aidl)
- [Linux <code>dlopen(3)</code> manual](https://man7.org/linux/man-pages/man3/dlopen.3.html)

<div class="caption">Evidence reviewed 17 November 2026 · RDK HAL AIDL design note, version 1.2</div>
