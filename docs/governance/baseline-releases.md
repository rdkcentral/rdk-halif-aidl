# Baseline Release Guide

This guide defines how layer owners and Release Management (RM) turn available
HAL interface snapshots into a published baseline. It covers selection,
validation and adoption without prescribing a manifest schema or release tool.
For creating interface snapshots, use the separate
[repository Release Runbook](release-runbook.md).

## Release Artefacts

A repository release makes snapshots available; a layer baseline chooses which
of them that layer uses or offers to its consumers. The two are not
interchangeable.

| Artefact | Meaning |
| --- | --- |
| Released snapshot | One `<component>/<version>/` contract and its committed bindings, identified together with its source revision. |
| Repository release | A tagged `rdk-halif-aidl` revision. Its `versions_released.yaml` pins the latest released snapshot of each listed component, not every historical version available in the repository. |
| Vendor baseline | An approved selection containing exactly one released version of each included interface, which the vendor implements. |
| Middleware baseline | An approved selection that may offer several released versions of an interface. Each consumer build selects one, and each process uses one version including its transitive dependencies. |

Vendor and middleware baselines are independently versioned and adopted.
Matching baseline numbers do not establish compatibility; each published
baseline must identify the counterpart baselines with which it is qualified.
Baseline selections are delivered through
[`meta-binder`](https://github.com/rdkcentral/meta-binder), separately from the
repository's default release manifest.

## Responsibilities

Layer owners choose and approve the versions. RM validates that approved
selection and publishes it; RM does not replace a layer owner's decision with
the latest available versions.

| Owner | Responsibility |
| --- | --- |
| Vendor-layer owner | Approve the implemented version of each interface and the evidence qualifying the vendor baseline against supported middleware baselines. |
| Middleware-layer owner | Approve available versions, consumer build selections and supported vendor baselines, with qualification evidence. |
| RM | Validate the approved selection, its dependencies, source identity and qualification evidence; publish an immutable baseline and its release information. |

## Selection to Publication

RM must be able to reproduce the approved selection and trace it to its
qualification evidence. The following steps describe the required hand-offs,
not commands that an existing script is assumed to enforce.

1. **Identify the available snapshots.** Start from identified repository
   releases and their released component directories. Older snapshots may be
   selected deliberately; neither `current` nor a floating branch is a
   production baseline input.
2. **Obtain the layer owner's approved selection.** Record the included
   components and exact versions. A vendor selection has one version per
   interface; a middleware selection may retain older versions alongside new
   ones for consumers that have not migrated.
3. **Resolve and validate dependencies.** Include every transitive dependency at
   its declared version. Reject missing versions, silent substitutions and
   selections that violate the layer's constraints or put two versions of an
   interface into one process. Request a revised approval if the selection
   needs to change.
4. **Verify the supported pairings.** Record which vendor/middleware baseline
   combinations the layer owners approve and the qualification evidence for
   each. A version comparison or successful build alone is not qualification
   of a layer pairing.
5. **Publish the baseline.** Give it a unique identity and publish its approved
   selection, exact source revisions, build inputs, approvals, supported
   pairings and qualification references. Changes after publication require a
   new baseline release, not replacement of the published selection.

## Publication Gate

RM must reject publication when any requirement below is unmet. Existing
repository release checks do not replace these baseline checks: they validate
the repository cohort, not a separately approved layer selection.

| Check | Required evidence |
| --- | --- |
| Released inputs | Every selected version resolves to an identified released snapshot; no development or floating references remain. |
| Dependency closure | All declared transitive versions are available, with no silent substitution, and the selection satisfies the vendor/middleware and per-process constraints. |
| Reproducibility | Immutable source revisions, dependencies, toolchain and configuration identify the build inputs under the [build contract](../standards/build_integration.md#consumption-requirements). A component version alone is insufficient. |
| Approval and qualification | Layer-owner approval, explicit supported counterpart baselines and traceable qualification evidence cover the published selection. |
| Publication identity | The baseline has a unique, immutable identity and its selection and release information remain retrievable. |

## Adoption and Device Contents

Each layer decides when to adopt a newer baseline. Retaining an older vendor
baseline while upgrading middleware is valid only when that pairing is
explicitly supported and qualified; independent release cadences do not imply
arbitrary compatibility.

The meta build consumes the adopted baseline through the
[supported build entry points](../standards/build_integration.md#consumption-requirements).
The baseline defines build-time availability, not image contents:
[device packaging](../standards/yocto_integration.md#production-image-requirements)
must install the selected consumers' runtime dependency closure and exclude
unused interface versions. Keeping an old binding available for another
consumer does not require shipping it in an image that does not use it.

The published supported-pairing list states the support scope of each release;
there is no implied fixed number of historical baselines to support.
The [RDK versioning paper](../whitepapers/rdk_aidl_hal_versioning.md)
explains why interface compatibility and baseline support are separate.
