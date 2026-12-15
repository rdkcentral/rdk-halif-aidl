---
theme: default
colorSchema: dark
title: Building and Packaging RDK HAL AIDL Interfaces
---

# Building and Packaging

## RDK HAL AIDL interfaces

<p class="lead">How interfaces are built and packaged, and how downstream projects consume the resulting artefacts.</p>

<div class="takeaway">
  <strong>In scope:</strong> build, packaging and consumption for external consumers.<br>
  <strong>Out of scope:</strong> developer-local workflows, such as working on <code>current</code> or releasing new versions.
</div>

---

# Build Process

CMake drives the build from a single YAML file listing every interface and the versions to build.

<div class="flow">
  <div class="box">
    <strong>Release YAML</strong>
    <span>Interfaces and versions; one interface may appear several times with different versions</span>
  </div>
  <div class="arrow">→</div>
  <div class="box-strong">
    <strong>CMake</strong>
    <span>Generates the build graph</span>
  </div>
  <div class="arrow">→</div>
  <div class="box">
    <strong>Single install directory</strong>
    <span>Version-tagged filenames or directories where needed</span>
  </div>
</div>

<div class="cards two">
  <div class="card">
    <h3>Local builds</h3>
    Use <code>build_binder.sh</code> and <code>build_modules.sh</code>. They install the built dependencies and set up the
    environment so the build can find them.
  </div>
  <div class="card">
    <h3>Meta build systems</h3>
    The build finds everything it needs automatically, provided well-known paths are in place.
  </div>
</div>

---

# What Gets Generated

For each interface **and** version, the install directory provides:

| Artefact | Example |
| --- | --- |
| CMake target | `RdkHalifAidl::Interfacename-v0.1.0.0` |
| CMake package | `find_package(RdkHalifAidlInterfacename 0.1.0.0 EXACT REQUIRED CONFIG)` |
| pkg-config file | `/usr/lib/pkgconfig/rdk-halif-aidl-interfacename-0.1.0.0.pc` |
| pkg-config name | `rdk-halif-aidl-interfacename-0.1.0.0` |

<div class="takeaway">
  <strong>Every version is addressable on its own,</strong> so several versions of the same interface can be installed
  side by side.
</div>

---

# Packaging with Yocto

Packaging is the meta build system's responsibility. The `rdk-halif-aidl.bb` recipe in
[`rdkcentral/meta-binder`](https://github.com/rdkcentral/meta-binder/pull/24) handles it.

<div class="cards two">
  <div class="card">
    <h3>Build time</h3>
    <code>rdk-halif-aidl-dev</code> contains all <code>-dev</code> dependencies needed to build against the interfaces.
  </div>
  <div class="card">
    <h3>Runtime</h3>
    Split per interface and version, e.g. <code>rdk-halif-aidl-&lt;interface&gt;-v&lt;version&gt;</code>, so consumers
    only pull in what they need.
  </div>
</div>

```bash
DEPENDS = "libbinder rdk-halif-aidl"
# Drop the catch-all runtime package...
RDEPENDS:${PN} = " "
# ...and add back only the interfaces you need
RDEPENDS:${PN} += " rdk-halif-aidl-indicator-v0-1-0-0"
```

---

# Release Baselines

A set of baseline release files describes the available interfaces and their versions.

<div class="cards two">
  <div class="card">
    <h3>Vendor layer</h3>
    Exactly <strong>one</strong> version of each interface. The vendor is expected to deliver an implementation for every
    listed interface.
  </div>
  <div class="card">
    <h3>Middleware</h3>
    May list <strong>multiple</strong> versions of each interface, so the middleware can select the implementation it
    needs.
  </div>
</div>

<div class="takeaway">
  <strong>Need something extra?</strong> Append additional interface versions to a custom build by setting
  <code>HALIF_AIDL_INTERFACE_VERSION_APPENDS</code> in <code>local.conf</code>.
</div>

---

# Consumption

Three ways to link against a packaged interface, in order of preference.

<div class="cards three">
  <div class="card">
    <span class="rank">1 · preferred</span>
    <h3>CMake</h3>
    <code>find_package(...)</code> then
    <code>target_link_libraries(my_target PRIVATE RdkHalifAidl::Interfacename-v0.1.0.0)</code>
  </div>
  <div class="card">
    <span class="rank">2 · acceptable</span>
    <h3>pkg-config</h3>
    <code>pkg-config --cflags</code> and <code>--libs</code> return the correct include paths and link flags, with no
    hard-coded paths.
  </div>
  <div class="card muted">
    <span class="rank">3 · last resort</span>
    <h3>Build it yourself</h3>
    <code>RDK_HALIF_AIDL_&lt;NAME&gt;_SRC_FILES</code> and <code>_HEADERS_FILES</code>. Leads to unnecessary rebuilds and
    potential ABI mismatches.
  </div>
</div>

<div class="takeaway warning">
  <strong>Temporary:</strong> <code>FindBinder.cmake</code>, <code>FindAndroidUtils.cmake</code>, <code>binder.pc</code> and
  <code>utils.pc</code> ship with this project for now. They should eventually come from the components that provide
  Binder and Android Utils.
</div>

---

# Example: CMake

Simplified from
[`rdk-e/indicator-polarishal-soc-broadcom`](https://github.com/rdk-e/indicator-polarishal-soc-broadcom/compare/feature/SERXIONE-8671...feature/use-new-rdk-halif-aidl).

```cmake {6,10-11}
cmake_minimum_required(VERSION 3.16)
project(indicator-hal-bcm-soc LANGUAGES CXX)

# ...

find_package(RdkHalifAidlIndicator 0.1.0.0 EXACT REQUIRED CONFIG)

target_link_libraries(indicator-hal-service PRIVATE
    base                                # Android Base for logging
    # Polaris HAL interface library (pre-built from rdk-halif-aidl)
    RdkHalifAidl::Indicator-v0.1.0.0
    pthread
)
```

<div class="takeaway">
  <strong>No custom CMake settings required.</strong> The Yocto recipe only needs the <code>DEPENDS</code> and
  <code>RDEPENDS</code> lines shown earlier.
</div>

---

# Example: Make and Other Build Systems

**Make** — use `pkg-config`:

```make
CFLAGS  += $(shell pkg-config --cflags rdk-halif-aidl-indicator-0.1.0.0)
LDFLAGS += $(shell pkg-config --libs   rdk-halif-aidl-indicator-0.1.0.0)
```

**Other build systems** — tools that call `build_modules.sh` directly, such as
[`rdk-halif-aidl-unified-vts`](https://github.com/rdkcentral/rdk-halif-aidl-unified-vts), need no changes.

<div class="takeaway">
  <strong>Recommended:</strong> switch to a CMake-based (or at least <code>pkg-config</code>-based) build instead of
  relying on hard-coded paths.
</div>

---

# Adopting New Interfaces and Versions

<div class="cards three">
  <div class="card">
    <h3>New interface</h3>
    Add the entry to the release baseline YAML. It is a pure addition, so existing code still builds.
  </div>
  <div class="card">
    <h3>New version · middleware</h3>
    Append the new version to the baseline YAML and keep the old one. Consumers adopt the new version while the existing
    one stays supported.
  </div>
  <div class="card">
    <h3>New version · vendor layer</h3>
    Add the new version to <code>HALIF_AIDL_INTERFACE_VERSION_APPENDS</code> in <code>local.conf</code>, keeping the old
    one for compatibility.
  </div>
</div>

<div class="takeaway">
  <strong>Why the vendor layer differs:</strong> vendor layers move from one baseline to another atomically.
</div>

---

# Trying Interface Changes Before Committing

<div class="flow">
  <div class="box">
    <strong>1. Modify</strong>
    <span>Change the interface definition locally or on a branch</span>
  </div>
  <div class="arrow">→</div>
  <div class="box-strong">
    <strong>2. Append <code>current</code></strong>
    <span>Add it to <code>HALIF_AIDL_INTERFACE_VERSION_APPENDS</code> for your interface</span>
  </div>
  <div class="arrow">→</div>
  <div class="box">
    <strong>3. Consume <code>current</code></strong>
    <span>Use <code>current</code> as the version in CMake or pkg-config</span>
  </div>
</div>

<div class="takeaway">
  <strong>Test locally, safely.</strong> Mainline development and other consumers of the interface are unaffected.
</div>

---

# Notes and References

<div class="takeaway warning">
  <strong>Version matching:</strong> CMake's <code>SameMinorVersion</code> can replace <code>EXACT</code> to allow patch
  updates. However, because a leading <code>0</code> is prepended to version numbers, it currently behaves like
  <code>SameMajorVersion</code>.
</div>

<br>

- Full description: [`building-and-packaging.md`](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/building-and-packaging.md)
- Yocto packaging: [`meta-binder` PR #24](https://github.com/rdkcentral/meta-binder/pull/24)
- Yocto consumer example: [`rdk-e/meta-rdk-vendor-polaris-bcm`](https://github.com/rdk-e/meta-rdk-vendor-polaris-bcm/commit/4ddf72f2b0bfa7650dc3833a8c8ae4995b098f3c)
