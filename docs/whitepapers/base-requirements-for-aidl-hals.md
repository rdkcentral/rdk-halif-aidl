---
bibliography: ./bibliography.bib
geometry:
  - top=25mm
  - left=25mm
  - right=20mm
  - bottom=37mm
include-before: |
    # Development Environment for AIDL-Based HALs —&nbsp;Requirements {-}

    This document specifies the requirements for a development environment that enables several different stakeholders
    to consume and to implement a number of Hardware Abstraction Layers (HALs) defined in the Android Interface
    Definition Language (AIDL).

    ## Version Info {-}

    +-----------+------------------------------------------------------------------------------------------------------+
    | Version   | Comment                                                                                              |
    +==========:+======================================================================================================+
    | 1.0-pre   | Initial version                                                                                      |
    +-----------+------------------------------------------------------------------------------------------------------+

    This PDF was created from the source from the following commit:

    ###VERSION_INFORMATION###
papersize: a4
toc: true
header-includes:
  - \usepackage{microtype}
  - \microtypesetup{protrusion=true,expansion=true}
  - \usepackage{etoolbox}
  - \setcounter{secnumdepth}{2}
  - \pretocmd{\section}{\clearpage}{}{}
---

<!--
To convert this document to PDF, use pandoc with citeproc enabled (for the bibliography and [@...] citations) and a
LaTeX PDF engine:

    pandoc requirements.md --pdf-engine=lualatex --citeproc -o requirements.pdf

This requires pandoc and a LaTeX distribution (e.g. TeX Live) providing a PDF engine such as lualatex. The bibliography
path (bibliography.bib) and all layout options are taken from the YAML front matter above.
-->

# Scope and Purpose

This document defines the requirements for the development environment around a set of
[Hardware Abstraction Layers](#hal) that are specified in the [Android Interface Definition Language](#aidl). The
development environment covers everything that is needed to define, version, distribute, implement, and consume these
interfaces, from the first draft of a definition up to its use in a product image.

Several groups of stakeholders work with this environment. The owners of a HAL definition specify and evolve the
interface itself. The owners of a service implementation provide the functionality behind such a definition, and the
owners of a client implementation use that functionality. Product integration assembles the resulting components into
images. Each group has to be able to work at its own pace, and the results still have to fit together.

The requirements that follow address four concerns that arise from this setup. The first is the lifecycle of a HAL
definition, which separates the pre-V1 phase, in which a definition can still change incompatibly by bumping its major
version, from the
[frozen](#frozen) versions from V1 onwards, which are bound by the Android compatibility rules. The second is the
identification of interface versions, so that stakeholders can state precisely what they develop against, including
the pinning of a [baseline](#baseline) that fixes one version per definition. The third is component development,
which has to be possible in isolation and has to be followed by integration into a common build. The fourth is the
protection of product images against interface versions that are not yet stable.

The requirements describe properties of the development environment, not of any individual product. Each requirement
is stated in a single, testable form, so that an implementation of the development environment can be checked against
it. The choice of concrete tooling, the internal design of the individual HAL definitions, and the functional content
of the client and service implementations are out of scope.

# Requirements

This section translates the scope described above into numbered, testable requirements, grouped by concern. The
keywords used to express the strength of each requirement are defined first.

## Requirement Keywords

The key words **MUST**, **MUST NOT**, **REQUIRED**, **SHALL**, **SHALL NOT**, **SHOULD**, **SHOULD NOT**,
**RECOMMENDED**, **MAY**, and **OPTIONAL** in this document are to be interpreted as described in RFC 2119 [@rfc2119]
and RFC 8174 [@rfc8174] when, and only when, they appear in all capitals, as shown here.

## HAL Definition Lifecycle

The requirements in this group describe how the individual [HAL](#hal) definitions evolve over time and how their
lifecycles relate to each other.

### REQ-LIF-1

Each [HAL](#hal) definition **MUST** be developed, versioned, and released independently of every other HAL definition.
Progressing one HAL definition **MUST NOT** require that unrelated HAL definitions are modified, re-released, or held at
a common version. Consequently, the individual HAL definitions **MUST** be able to advance at different speeds and to
reach different maturity levels at any point in time.

### REQ-LIF-2

Every pre-V1 revision of a [HAL](#hal) definition, meaning every revision published before its first [frozen](#frozen)
version, **MUST** carry an explicit version identifier. That identifier **MUST** be short, unambiguous, and directly
quotable, so that it can be communicated to stakeholders in plain text, for example in release notes, issue trackers, or
e-mail. Referring to such a revision only by a source-control commit identifier or only by the unfrozen [AIDL](#aidl)
version `current` does not satisfy this requirement.

### REQ-LIF-3

Pre-V1 revisions of a [HAL](#hal) definition that share a major version **MUST** stay backward compatible with each
other, following the same rules as frozen versions ([REQ-LIF-4](#req-lif-4)). A change that cannot be made backward
compatibly, including a change to the documented behaviour of an existing method, type, or constant, **MUST** increment
the major version. Pre-V1 revisions with different major versions **MAY** be incompatible, so existing methods, types,
and constants **MAY** be changed or removed across a major version. Consumers of a pre-V1 revision therefore have to
expect that they need to adapt their code when they move to a later major version, but not within a major version.

### REQ-LIF-4 {#req-lif-4}

From the first [frozen](#frozen) version, that is from V1 onwards, a [HAL](#hal) definition **MUST** follow the backward
compatibility rules that Android defines for stable [AIDL](#aidl) interfaces [@android-stable-aidl]. A version that has
been frozen **MUST NOT** be modified afterwards. Every subsequent version **MUST** stay backward compatible with all
preceding versions, which restricts changes to those that AIDL permits, such as appending new methods with new
transaction identifiers or appending new fields to existing parcelables. A change that cannot be expressed in a backward
compatible way **MUST** be introduced as a separate, newly named interface instead of by altering an existing one.

### REQ-LIF-5

As long as [HAL](#hal) definitions are still pre-V1, the development environment **MUST** provide a mechanism that pins
a set of HAL definitions to a fixed combination of their versions, called a [baseline](#baseline). A baseline **MUST**
be identifiable and reproducible, so that every stakeholder who refers to the same baseline obtains exactly the same HAL
definitions. Client and service implementations **MUST** be able to declare the baseline they are built against. This
allows compatible client and service implementations to be developed and integrated while the definitions themselves are
still changing.

## Component Development

The requirements in this group describe how the owner of a client or service implementation works with the [HAL](#hal)
definitions that the component depends on.

### REQ-CMP-1 {#req-cmp-isolation}

The owner of a client or service implementation of a [HAL](#hal) definition **MUST** be able to develop that component
in isolation against one selected version of that definition. Building, running, and testing the component **MUST** be
possible without a full product build and without the presence of the components on the other side of the interface or
of components belonging to unrelated HAL definitions. The selected version **MUST** be chosen by the component owner
and **MUST** remain in effect until the component owner selects a different one.

### REQ-CMP-2

Component owners **MUST** integrate their work into a common build that is based on a [baseline](#baseline). The
development environment **MUST** provide such a common build, in which the client and service implementations of the
involved [HAL](#hal) definitions are built together against the definition versions that the baseline pins. The
integration **MUST** take place at a defined point in the development of a component and **MUST NOT** be deferred
until the end of the development, so that the interaction between client and service implementations can be tested.
Developing in isolation as described in [REQ-CMP-1](#req-cmp-isolation) is the preparatory step for this integration;
both complement each other.

## Product Builds

The requirements in this group describe which versions of the [HAL](#hal) definitions may enter the builds that produce
product images.

### REQ-PRD-1

Image builds that are triggered automatically, for example by a continuous integration system, **MUST NOT** include any
pre-V1 version of a [HAL](#hal) definition. Such builds **MUST** use [frozen](#frozen) versions only, that is V1 or
later. An image that contains a pre-V1 version **MUST** be produced by a manually triggered build that pins a fixed
[baseline](#baseline), and such an image **MUST** be used for component development purposes only. This prevents pre-V1
versions, which can still change incompatibly with a major version increment, from reaching a wider and possibly
unrelated audience.

# Appendix

## Glossary

[AIDL (Android Interface Definition Language)]{#aidl}
: The interface definition language used by Android to declare the programming interface that a client and a service
  agree upon in order to communicate with each other via inter-process communication.

[HAL (Hardware Abstraction Layer)]{#hal}
: A layer that defines a standard interface between hardware-specific implementations and the software that uses them,
  so that the software does not depend on the details of a particular hardware implementation.

[Frozen Version]{#frozen}
: A released, immutable revision of an [AIDL](#aidl) interface. Once frozen, the interface of that version can no
  longer be changed; further changes have to go into a new version. Unfrozen work in progress is addressed by the AIDL
  version `current`.

[Baseline]{#baseline}
: A named, reproducible combination that pins one specific version of each [HAL](#hal) definition. Stakeholders refer
  to a baseline in order to develop against an identical set of interface definitions.

## Open Questions

- _None so far._

## Bibliography
