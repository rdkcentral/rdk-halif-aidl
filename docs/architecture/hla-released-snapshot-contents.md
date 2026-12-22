# HLA: What a Released HAL Snapshot Contains

## Document Information

| Field | Value |
|---|---|
| Status | 🔴 DRAFT |
| Version | Issue #1 |
| Author | RDK-E Architecture |
| Reviewers | Assigned on the pull request |
| Parent | [HAL Delivery & Versioning SOP](../governance/versioning-sop.md) |

---

## Summary

**What it is.** A released `rdk-halif-aidl` snapshot is the collection of frozen
interfaces, generated bindings, dependency metadata and documentation that are
bundled as part of a release of `rdk-halif-aidl` itself. It is not, however,
intended to be a complete build recipe for any consumer: these should define
their own set of versions to build against, as described in in [Baseline Release
Guide](../governance/baseline-releases.md).

**The shape.** Each `<component>/<version>/` holds the frozen AIDL, the C++
bindings generated from it at release, its contract hash, its documentation and
the metadata that declares its dependencies. The root CMake project compiles
the snapshot; legacy per-snapshot `CMakeLists.txt` files are not its entry point.
A snapshot is created when the programme cuts a release, and the release
tooling writes its bindings. Each consumer selects a `(component, version)`
pair, and several versions of one component build side by side in one
integration.

**Why this shape.** Both processes compile the same generated code, because each
side is a client of some interfaces in a component and a server of others.
Consumer build hosts carry no AIDL generator, and the generator is versioned
independently of the interfaces, so shipping the bindings is what gives every
integrator the same code.

**What it costs.** Committed bindings add generated source for every released
snapshot. A generator fix reaches them only through an explicit release-tooling
operation, not an ordinary consumer build.

**Current implementation.** The root build installs versioned CMake packages,
imported targets and pkg-config files, including dependency information.
Generation also injects AIDL documentation into the C++ headers. Release tooling
still rewrites dependency pins inside existing cohort snapshots when a
dependency advances, so a component version alone does not identify immutable
build inputs. A repository revision must accompany the selection.

The [build contract](../standards/build_integration.md#consumption-requirements),
[device packaging requirements](../standards/yocto_integration.md#production-image-requirements)
and [baseline release gate](../governance/baseline-releases.md) state the
cross-layer requirements. This assessment distinguishes implemented mechanisms
from guarantees that remain unproven.

```mermaid
flowchart LR
    Owner["Component owner<br/>authors the AIDL"]
    Gen["linux_binder_idl<br/>AIDL generator"]
    subgraph REPO["rdk-halif-aidl"]
        Snap["Released snapshots<br/>keyed by component and version"]
    end
    Vendor["Vendor HAL build"]
    MW["Middleware build"]

    Owner -->|"AIDL, frozen at release"| Snap
    Gen -->|"C++ bindings, at freeze"| Snap
    Snap -->|"the component and version it chose"| Vendor
    Snap -->|"the component and version it chose"| MW
```

---

## Overview

### Purpose

Integrating teams have written bespoke recipes to unpick a release, and changes
to the build have been made by editing released snapshots. Both come from the
same gap: no stated rule for what a released snapshot is. This document states
that rule as requirements, compares the assessed implementation against them,
and records the options considered.

### Scope

- **In scope:** what a `<component>/<version>/` directory holds; how a consumer discovers and selects a version; where build infrastructure lives relative to a frozen snapshot; how generated bindings are produced and committed; when a snapshot is created, and how a change that breaks the ABI reaches one.
- **Out of scope:** the AIDL contract of any individual component (each component's own docs); the runtime compatibility check a client applies ([Ref 3](#references)); the Yocto recipes an integrator writes, which are theirs to own ([Ref 2](#references)).

### Success Criteria

- **Technical:** two consumers in one integration build against different versions of the same component, each resolving headers, libraries and dependencies without hardcoded paths, on a build host carrying no AIDL generator.
- **Product:** an integrator adopts a released snapshot without writing a bespoke recipe to unpick it.

---

## Assumptions

These bound the assessment. Header-only components, such as `halcompat`, ship
maintained headers rather than generated bindings.

1. **The interface is used symmetrically.** Each side is a client of some interfaces in a component and a server of others, so neither side can be shipped half a binding set ([Ref 1](#references)).
2. **C++ is the only binding backend.** Committing generated code is tractable for one backend; a second multiplies the generated volume and the review load.
3. **Consumers cross-compile in build environments this repository does not set.** Released snapshots must build without a consumer-side AIDL generator, as required by the build contract.
4. **The generator is versioned independently of the interfaces.** `linux_binder_idl` releases on its own cadence, so which generator produced a binding varies between snapshots.

---

## Terminology

- **Snapshot** — a released `<component>/<version>/` directory.
- **Binding** — C++ generated from AIDL: the `Bp` proxy the caller holds and the `Bn` stub the implementer derives from.
- **Cohort** — the set of component versions an integration pins and builds together.
- **Layer baseline** — an independently approved and published vendor or middleware selection; it need not match the repository release cohort ([Baseline Release Guide](../governance/baseline-releases.md)).
- **Era** — the compatibility generation of a component's version scheme; crossing an era is a compatibility boundary ([Ref 6](#references)).

---

## Context and Drivers

- **Drivers:** integrators wrote bespoke recipes because a release carried no standard way to resolve a component's headers, libraries and dependencies. Build changes were made by editing released snapshots, with no rule to assess them against.
- **Version pins:** each side builds against a version it chose and runs against that version or a later minor of it ([Ref 1](#references)). In era `0` vendor and middleware must align on the major, which couples their release cadences; after the AIDL freeze the vendor can hold a major while the middleware moves on. Discovery must therefore resolve the version a consumer states, not whichever version is installed.
- **Strategic alignment:** standard Linux packaging for consumption, and AOSP's separation of contract from build recipe ([Ref 4](#references)), without AOSP's regenerate-at-build model.

---

## Requirements

The tables assess mechanisms in the revision identified above. They do not
claim that a successful build proves runtime compatibility or reproducibility.

### Functional

The root build provides discovery and dependency metadata. Snapshot immutability
and release discipline have separate constraints.

| Requirement | The architecture must | Current implementation |
|---|---|---|
| **Chosen version** | Let a consumer build against a `(component, version)` pair it chose, independently of what any other consumer selects. | Met — the cohort manifest selects, and the build closure builds the version each dependent links. |
| **No hardcoded paths** | Let a consumer resolve headers, libraries and transitive dependencies without hardcoded paths. | Implemented — `HandleModules.cmake` installs per-version CMake packages, imported targets and pkg-config files. Legacy source/header variables exist but are outside the supported compatibility contract. |
| **Side-by-side versions** | Let two consumers in one integration build against different versions of the same component. | Implemented — targets, library filenames, installed header directories and package metadata distinguish versions. A process must still use one version per interface, including transitive dependencies. |
| **Immutable snapshot** | Keep a released `<component>/<version>/` directory unchanged after release. | Not met — the release tooling rewrites dependency pins in `CMakeLists.txt` and `interface.yaml` inside released cohort snapshots when a dependency advances. |
| **Tooling-only writes** | Commit generated bindings only through the release tooling, and only into a frozen snapshot. | Met. |
| **Programme-controlled release** | Create a snapshot only when the programme cuts a release: a milestone, or a patch release on demand, cut from `develop` to `main` and tagged ([Ref 8](#references)). | Met — feature PRs touch `current/` only, and `release.sh` materialises every pending snapshot at release. |
| **Change classification and review** | Classify changes and apply the review and release rules in the SOP, including wider sign-off and scheduling for a `CR` ([Ref 8](#references)). | The release audit checks change classes. An ordinary pre-freeze breaking change is `Major Change`; an interface rewrite or redirection additionally carries `CR`, which is a review responsibility rather than a universal requirement for every major bump. |
| **Documented implementation surface** | Document the surface an engineer implements, per released version. | Implemented through post-generation injection — `add_current()` runs `scripts/aidl_comment_inject.py`; frozen headers carry the injected documentation. Validation tools check coverage and header freshness. |

### Non-Functional

Shipping the same committed bindings fixes the consumer's source inputs. It
does not, by itself, prove regeneration or compiled-output reproducibility.

| Requirement | Target | Evidence or remaining gap |
|---|---|---|
| **No generator on the build host** | Released snapshots need the cross-toolchain, build tools and dependency SDK, but no AIDL compiler | Implemented — the root build consumes committed bindings and only requires AIDL generation for `current` interfaces. |
| **Deterministic bindings** | Identical AIDL, generator and generation inputs reproduce the committed bindings | Consumers share committed bindings. No end-to-end byte comparison for every released snapshot is established by this assessment; documentation freshness and structural compatibility checks are narrower checks. |
| **Reproducible build outputs** | Identical source revisions, dependencies, toolchain and configuration produce identical outputs | Required by the build contract, not demonstrated here. Release-time dependency normalisation makes the repository revision essential even when component version numbers are unchanged. |
| **Integration cost** | Consumers discover exact versions through supported metadata rather than bespoke include/link paths | Implemented — the installed CMake and pkg-config interfaces publish dependency information; the build guide provides consumer examples. |

---

## Architecture Options Considered

| Option | Description | Pros | Cons | Decision |
|---|---|---|---|---|
| **A: Commit AIDL and generated bindings** | A snapshot carries the frozen AIDL and the C++ produced from it | Meets *No generator on the build host* and fixes the binding source consumed by integrators; gives *Documented implementation surface* something to document | Generated volume; regeneration reproducibility still needs evidence | **Accepted** — the supported consumption model |
| **B: Commit AIDL only, consumers regenerate** | AOSP's model ([Ref 4](#references)) | Smallest repository; a generator fix reaches every consumer on its next build | Needs a generator on every build host; output varies with the generator each integrator holds; nothing to document the implementation surface from | **Rejected** — fails *No generator on the build host* and *Deterministic bindings* while generators vary by integrator |
| **C: Ship both, state which path is supported** | The AIDL is already in the snapshot, so an integrator may regenerate | Costs nothing; an integrator who prefers B takes it knowingly | A snapshot does not record which generator froze it, so an integrator who regenerates cannot match it | **Accepted as an addition to A** |
| **D: Document the AIDL, treat bindings as disposable** | Pairs B with a Doxygen mapping of the AIDL | Cheapest route to contract documentation; works today | Documents the contract, not the surface engineers implement | **Rejected as a substitute; adopted as a complement** |

---

## Current Architecture

A released snapshot contains the contract, committed bindings, hash and module
metadata, addressed by `(component, version)` at an identified repository
revision. The root build reads dependency pins from `interface.yaml`; legacy
snapshot CMake files are not the supported consumer entry point.

```mermaid
flowchart LR
    subgraph SNAP["component/version — the released snapshot"]
        direction TB
        A["com/ — frozen AIDL"]
        H[".hash — contract fingerprint"]
        B["include/ and src/ — generated bindings"]
        D["docs/, interface.yaml, hfp yaml"]
        C["interface.yaml — dependency pins"]
    end

    Rel["Release tooling"]
    M["Cohort manifest"]
    Build["Root CMake project"]

    Rel -->|"writes"| SNAP
    A --> B
    M -->|"selects versions"| Build
    Build -->|"reads metadata and compiles committed bindings"| SNAP
```

### Components

| Component | Owner | Owns |
|---|---|---|
| **`<component>/<version>/`** | rdk-halif-aidl maintainers | The released AIDL, bindings, hash, documentation and dependency metadata; older snapshots also carry legacy CMake files |
| **`<component>/current/`** | Component owners | The AIDL under development; generated bindings are gitignored and regenerated when their build inputs change. Header-only components instead track maintained headers. |
| **Release tooling** | rdk-halif-aidl maintainers | [`release.sh`](../../scripts/release.sh) creates a snapshot and writes contract and bindings in one operation; [`refreeze_snapshots.sh`](../../scripts/refreeze_snapshots.sh) regenerates a snapshot's bindings in place for identity constants only |
| **Repository cohort manifest** | rdk-halif-aidl maintainers | `versions_released.yaml` pins the repository release's latest snapshots. The root build adds their declared dependencies; it does not define independently published layer baselines. |
| **Layer baseline** | Layer owners and RM | Layer owners approve the selection; RM validates and publishes it under the [Baseline Release Guide](../governance/baseline-releases.md). |
| **Installed development tree** | rdk-halif-aidl build | Versioned libraries under `${CMAKE_INSTALL_LIBDIR}`, headers under `${CMAKE_INSTALL_INCLUDEDIR}/<component>/<version>/`, and CMake/pkg-config metadata. Development-script staging paths are not the production contract. |
| **Device packages** | Meta build and image owners | The selected consumers' runtime dependency closure, with no unused interface versions; paths are configurable subject to version separation and runtime resolution ([Ref 5](#references)). |

---

## High-Level Design

The release tooling creates bindings and dependency pins together. Subsequent
normalisation of those pins is an exception to the immutability requirement.

[`release.sh`](../../scripts/release.sh) regenerates from the authored AIDL and
writes contract and bindings together, avoiding a separate manual copy step.
When a dependency advances, the same tooling rewrites the
dependency pins inside the other cohort snapshots.

```mermaid
sequenceDiagram
    autonumber
    participant Dev as Component owner
    participant Arch as Architecture reviewers
    participant Cur as component/current
    participant Prog as Programme
    participant Rel as Release tooling
    participant Snap as component/version
    participant Other as Other cohort snapshots

    Dev->>Cur: PR edits AIDL only, labelled with its change class
    Note over Cur: include/ and src/ are gitignored here
    opt Interface rewrite or redirection, labelled Major Change and CR
        Arch->>Cur: team architecture sign-off
        Prog->>Prog: schedule the change into a named release
    end
    Prog->>Rel: cut a release at a milestone, or a patch release
    Rel->>Cur: audit surface against last snapshot, classify change
    Rel->>Cur: regenerate bindings
    Rel->>Snap: write AIDL, bindings, hash and module metadata
    Rel->>Other: rewrite dependency pins in CMakeLists.txt and interface.yaml
    Note over Other: released snapshots edited after release
```

Committing bindings under `current/` would reintroduce drift: a binding that
depends on a contributor remembering to commit it goes stale, and a toolchain
that rewrites it at build time hides the staleness until an incremental build
trips over it.

---

## Key Architecture Decisions

> **Decision:** A released AIDL snapshot carries both the AIDL and its generated bindings; generated bindings under `current/` are not committed.
>
> - **Rationale:** consumers compile the released bindings (assumption 1); development builds regenerate `current/` from its authored inputs, avoiding committed copies that can drift.
> - **Consequence:** the repository carries the generated C++ for every released version, permanently.
> - **Risk:** a generator defect is baked into every released snapshot. The signal is a generator fix that consumers cannot obtain without a re-release.

> **Decision:** The release tooling is the only writer of committed bindings.
>
> - **Rationale:** it makes *Tooling-only writes* checkable rather than a matter of discipline.
> - **Consequence:** any process that needs to touch a snapshot is added to that tooling rather than performed by hand.
> - **Risk:** a hand-edited snapshot carries none of these guarantees, and nothing detects one.

---

## Risks

| Risk | Impact | Mitigation |
|---|---|---|
| A generator defect is baked into released snapshots | Every consumer of that release compiles the defect; the fix needs a refreeze and a re-release | A deliberate refreeze and re-release of the affected snapshots |
| A snapshot's bindings drift from its AIDL | The release ships bindings that do not match its own contract | The release tooling writes contract and bindings in one operation, and only the tooling writes them |
| Dependency pins change without a component version change | The same version selection can resolve differently at another repository revision | Pin source revisions and publish a new baseline identity for changed inputs; do not silently replace an existing baseline |

---

## Dependencies

| Dependency | On whom | Needed for |
|---|---|---|
| **BINDER-F-001** — the generator carries documentation comments from the AIDL into the generated headers | `linux_binder_idl` | *Documented implementation surface* |
| **BINDER-F-002** — the generator produces byte-identical output for identical AIDL at a given generator version | `linux_binder_idl` | *Deterministic bindings* |
| **BINDER-F-003** — generated output identifies the generator version that produced it | `linux_binder_idl` | Recording the generator version per snapshot |
| **BINDER-F-004** — binder helper headers are emitted only for interfaces, not for parcelables or enums | `linux_binder_idl` | Generated volume |
| **BINDER-F-005** — generated code compiles without diagnostics under `-Werror` at C++17 | `linux_binder_idl` | *Integration cost* |

The generator's own contract tracks each `BINDER-F` identifier and whether it
is met ([Ref 7](#references)). These are generator-level dependencies, not all
unmet requirements of this repository: comment injection currently supplies
the documented-header surface independently of generator support.

---

## Security Implications

All No except:

| Does this feature… | Answer |
|---|---|
| Add, use or change open-source packages? | Yes — the snapshot ships generated C++ under the repository licence, which licence scanning inspects directly. |
| Introduce new C, C++ or bash components? | Yes — the generated bindings, produced by the generator and reviewed as part of the release. |

---

## References

| # | Title | Link |
|---|---|---|
| 1 | How each side uses a component, which code it compiles, and how it selects a version | [HAL Interface Usage](../key_concepts/hal/hal_interface_usage.md) |
| 2 | The build, packaging and consumption contract for integrators | [Third-Party Build Integration](../standards/build_integration.md) |
| 3 | Client-side version discovery, capability gating and fallback | [Client Usage of Stable AIDL](../whitepapers/client_usage_of_stable_aidl.md) |
| 4 | AOSP stable AIDL: freeze mechanics and `versions_with_info` | <https://source.android.com/docs/core/architecture/aidl/stable-aidl> |
| 5 | The layout in force: version selection and packaging in the Yocto recipe | [Yocto Integration](../standards/yocto_integration.md) |
| 6 | The version scheme and the era rules | [Versioning Guide](../standards/versioning-guide.md) |
| 7 | What the generator guarantees: determinism, interface identity, known deviations | <https://github.com/rdkcentral/linux_binder_idl/blob/develop/CODEGEN.md> |
| 8 | Release cadence, when a snapshot is created, and the `CR` label | [HAL Delivery & Versioning SOP](../governance/versioning-sop.md) |

---

## Version History

| Version | Date | Change |
|---|---|---|
| Issue #1 | 2026-09-24 | Initial. |
| Issue #1 (updated) | 2026-12-16 | Assess the current root build, package metadata and comment injection; link the build, image and baseline requirements. |
