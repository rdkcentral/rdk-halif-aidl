# Whitepaper: Open source in the Brick Model

*One gate, two sets, our own clock.*

*An engineering deep dive. It uses the words of [The Brick Model](brick_model.md): brick, group, wall, gold section, store and pick list.*

## Summary

Open-source software is made of bricks like any other: each has a name and a fixed version. One thing differs: an open-source brick is approved as source, and built by the wall that picks it. The OSS Group patches, tests and tags that source, one component at a time, and builds and configures nothing. Four rules are added for it.

| Rule | What it fixes |
| --- | --- |
| **One gate.** The OSS Group signs every open-source brick in, against written acceptance criteria. | Who decides what ships |
| **Two sets.** Only the supported set ships. The open set is for building and trying. | What carries a promise of tests and security fixes |
| **Built once by each wall.** A wall that picks a brick configures it, builds it and stores the package. It is never built again. | Where the binary comes from |
| **Our own clock.** Each wall pins its own open-source versions in its pick list. The build tools do not choose them. | When a version changes, and why |

## Three sizes

![Open source is a set of towers, one per component](images/brick-model/p27-oss-towers.png)

Open source is not one thing with one version. It is a set of towers, one per component, and each brick in a tower is one version still in use. Components released together as a group stand on one plate and grow one level at a time. A dashed brick is the next version, due in the next baseline.

![Three sizes of open source](images/brick-model/p20-oss-scale.png)

Open source in a product runs to hundreds of bricks, so every picture on this page says which size it is about, in the strip at its top right.

| Size | What it is | What happens at this size |
| --- | --- | --- |
| One brick | One component at one version | Asked for, tested, signed in, picked by a wall |
| A group | Bricks released together, each at its own version | Tested and signed in as one unit |
| All open source | The supported set: every brick and group that has passed | Nothing. It is a catalogue, and grows one brick or group at a time |

## 1. One gate

![Open source comes in through one gate](images/brick-model/p13-oss-gate.png)

A request for a new open-source brick, or for a newer version of one, can come from three places.

| Who asks | Typical reason |
| --- | --- |
| The community | A newer upstream release, or a fix made upstream |
| A product | A requirement that needs a feature of a newer version |
| An engineering team | A feature under development depends on it |

The OSS Group consumes the brick, tests it and approves it against written acceptance criteria, which cover the features it is needed for and its security fixes. What it approves is the source at one fixed version, ready for a wall to use. Signing a brick in means recording that approval against a tagged version of its source; no package is built or cryptographically signed at the gate. Each component has its own repository and its own tags, so each moves on its own cadence. Nothing open-source reaches a product any other way.

The OSS Group keeps its own mirror of every open-source repository it approves, and the approved tags live on that mirror. A wall takes its source from the mirror, never from the internet: the internet is an unverified source, and malware can come in through it. A patch, a security fix included, is applied and tagged on the mirror.

## 2. Two sets

![Two sets of open source; only one ships](images/brick-model/p16-oss-tiers.png)

| | Supported set | Open set |
| --- | --- | --- |
| How a brick gets in | Signed in by the OSS Group | Anyone may add it |
| Owning team | Required | None |
| Tests | Compatibility-tested at every release | None promised |
| Security fixes | For as long as a product uses the version | None promised |
| May go into a product | Yes | Never |
| May depend on | Supported bricks only | Anything |

A supported brick may not depend on an open one. If it needs one, that brick goes through the gate too, so the whole set of bricks a product ships is owned and tested.

## 3. The life of a version

![The life of one version](images/brick-model/p17-oss-life.png)

The unit that moves is one version of one brick, not the brick as a whole. The supported set is a catalogue, not a release train, so it can hold several versions of the same brick at once. An older version stays in it, and keeps getting security fixes, for as long as a wall in a shipping product uses it. When no wall uses it any more, it goes back to the open set.

## 4. The gate is also a test

![The gate is also a test](images/brick-model/p18-oss-test.png)

At every release of an open-source brick or group, the OSS Group tests it for compatibility at two levels.

| Level | What is tested |
| --- | --- |
| Brick | The brick on its own, at its new version |
| Group | Each group the brick belongs to, at the versions released together |

A security fix to a supported version is a new release of that brick, so it passes the same test before a wall can pick it.

## 5. Built once by each wall

![Approved once; built once by each wall](images/brick-model/p21-oss-build-once.png)

Approval does not build the brick for a product. Each wall that picks an approved brick does that once, for itself.

| Step | Vendor wall | Middleware wall |
| --- | --- | --- |
| Configure | For the SoC ideally; for the platform at worst | For the middleware |
| Build | Once, for 32-bit and 64-bit as required, ideally with common compiler switches | The same |
| Store | In the opkg package repository | In the opkg package repository |
| Use | Taken into the vendor wall from the repository | Consumed into the middleware wall from the repository |

After that the brick is never built again. Every later release of the wall, and every product image, uses the stored package.

The build configuration belongs to the wall. A wall that needs a different configuration of the same version, an OpenSSL cipher switched on for example, builds the brick again as a new package revision, stores it, and passes its wall gate again before release. The approved source and its version stay as they are, and no other wall is affected.

![Each wall keeps its own copy](images/brick-model/p28-oss-copy-per-wall.png)

1. Each wall builds and keeps its own copy of every open-source brick it uses. Outside the gold section, walls do not share a built package.
2. A wall holds one version of a component at a time.
3. A product image may therefore carry one copy of a component per wall, at the same version or at different ones. That is the accepted cost of walls moving independently, and the footprint of every copy counts against the product.
4. Every version in the supported set has a recorded list of the walls and products that use it. A version with no users is retired.

## 6. Each wall, its own copies, its own clock

![Each wall picks its open source on its own clock](images/brick-model/p15-oss-clock.png)

Each wall carries its own copies of the open-source libraries it uses, and its pick list names their versions. A version in a wall changes only for one of two reasons.

| Reason | Example |
| --- | --- |
| A product requirement for that wall | A feature needs a newer version of a library |
| A security fix serious enough to need it | A vulnerability in the version the wall ships |

The walls therefore move separately. A vendor wall may keep the versions it picked years ago while the middleware wall picks newer ones.

![Each brick is consumed on its own cadence](images/brick-model/p22-oss-cadence.png)

Inside a wall, each brick is consumed on its own cadence too. A wall release changes only the bricks its pick list changes, each for its own reason, and a newer version of one brick never brings newer versions of the others with it.

The exception is the gold section. Only libraries that the walls share live there, and they take a major change only at a new generation.

## 7. Independent of the build system

![The pick list decides; the build tools only pack](images/brick-model/p19-oss-build.png)

The build tools (Yocto and OpenEmbedded) have releases of their own, and each release offers newer open-source versions. Those versions never enter a product because the tools moved.

| | Decides the version | Does the work |
| --- | --- | --- |
| Pick list | Yes: it names every open-source version in the wall | |
| Build tools | No | Build the named version once for the wall, and pack what the pick list names |

A wall can move to a newer release of the build tools and keep every open-source version it had. It can also take one newer library without moving the tools.

## 8. A security fix after approval

![A security fix after approval](images/brick-model/p23-oss-security-fix.png)

A fix to an approved brick is not taken automatically. The OSS Group checks it and tells the teams; the business then decides, wall by wall, whether to take it.

| Step | Who | What happens |
| --- | --- | --- |
| 1 | OSS Group | Checks the patch is valid, assesses the risk, tests the brick and its groups, and consumes the fixed version into the supported set. The fix can be rejected at any of these steps |
| 2 | OSS Group | Sends a security note to the teams |
| 3 | The business | Decides the risk to each product, against its release schedule |
| 4 | Each wall | Is asked to upgrade, or is not |

A wall that is asked names the fixed version in its pick list, builds it once, and is tested and released as usual. A wall is not asked when it is frozen, or when the vulnerability has no effect on it: a fix with no effect is not taken.

## How Ubuntu does the same thing

![Ubuntu runs the same two sets](images/brick-model/p24-ubuntu-sets.png)

![Ubuntu does not take every fix either](images/brick-model/p25-ubuntu-cve.png)

Ubuntu governs its open source with the same two sets, and decides on each security fix by risk. The table gives the matching rule and where Ubuntu states it.

| Brick Model | Ubuntu | Source |
| --- | --- | --- |
| Supported set | `main`: supported by Canonical | [Package archive](https://ubuntu.com/project/docs/how-ubuntu-is-made/concepts/package-archive) |
| Open set | `universe`: maintained by the community | [Package archive](https://ubuntu.com/project/docs/how-ubuntu-is-made/concepts/package-archive) |
| The gate | Main Inclusion Review (MIR), carried out by the MIR team | [Main Inclusion Review](https://ubuntu.com/project/docs/MIR/main-inclusion-review/) |
| Owning team required | An owning team is mandatory for a package in `main` | [MIR reporter's template](https://ubuntu.com/project/docs/MIR/mir-reporters-template/) |
| Tests required | A non-trivial test suite is required | [MIR reporter's template](https://ubuntu.com/project/docs/MIR/mir-reporters-template/) |
| Supported may not depend on open | Code and runtime dependencies must be in `main`; build-only dependencies may be in `universe` | [Main Inclusion Review](https://ubuntu.com/project/docs/MIR/main-inclusion-review/) |
| A fix to a released version is tested before use | A stable release update waits at least 7 days in `proposed` | [Stable release updates](https://documentation.ubuntu.com/project/SRU/stable-release-updates) |
| The fix is checked and its risk assessed | The Ubuntu Security team reviews each vulnerability and assigns a priority, from critical to negligible | [About CVEs](https://ubuntu.com/security/cves/about) |
| A fix with no effect is not taken | Each release gets a status, including "not affected", "ignored" and "fix deferred" | [About CVEs](https://ubuntu.com/security/cves/about) |
| Security note to the teams | An Ubuntu Security Notice is issued when the issue is fixed | [Security notices](https://ubuntu.com/security/notices) |

## The words

| Word | Meaning |
| --- | --- |
| OSS Group | The group that tests open-source bricks and groups for compatibility at every release, signs them into the supported set against acceptance criteria, and keeps the catalogue of supported versions |
| Mirror | The OSS Group's own copy of an upstream open-source repository. The only place a wall takes open-source source from |
| Supported set | Open-source bricks the OSS Group has signed in: owned, tested and security-fixed. The only open source a product may use. Like Ubuntu's `main` |
| Open set | Open-source bricks engineers may build with and try, with no promise. Never ships. Like Ubuntu's `universe` |
| Open-source gate | The OSS Group's sign-in of a brick or group; if it fails, the brick stays out of the supported set |
