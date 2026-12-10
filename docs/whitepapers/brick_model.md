# Whitepaper: The Brick Model

*How the RDK stack is built, versioned, tested and released.*

*This is the idea behind the RDK-E model of component release: every component is released on its own, with a version number, and a product is assembled only from released components.*

*A picture guide for product teams. Component names are real HAL modules; version numbers are examples.*

## Why this matters

- **One middleware for every product.** The same middleware and app layers run on every box and TV; only the vendor layer underneath differs. One thing to test, support and upgrade.
- **Something working always ships.** Every brick and every wall is tested and numbered before anyone may use it, and the last working version is always still there.
- **You choose which version you take.** A product can take a newer middleware and keep its vendor layer, or the other way round.
- **A date never forces a release.** Things go out when they pass, not because it is Monday or month end.

The rest of this guide shows how each of those is made true, one picture at a time.

## 1. The product: bricks, walls, one stack

![A product is three walls stacked on a baseplate](images/brick-model/p1-product.png)

Every software component is a **brick** with a name and a version number. Bricks are built into three **walls**: vendor, middleware and application. Each wall has a version number of its own: "middleware wall v7" always means the same exact set of bricks. The walls stand on the **base**: the kernel and the C library (glibc). The glibc is optimised for the SoC, and it arrives with the kernel as one kernel delivery.

The **gold section** is supplied by the vendor but used by every wall (the graphics and Bluetooth libraries, for example).

The base and the gold section follow the RDK release cycle: RDK10, RDK11, RDK12. One RDK release is one **generation**. Each release sets, for the kernel and for every part of the gold section, a minimum version, a maximum version and a build configuration, and a vendor delivers inside those limits. The limits change only at the next RDK release, never during the year. A new RDK release is the only point at which the walls above may have to be rebuilt.

![One middleware layer, one app layer, every product](images/brick-model/p8-reuse.png)

Only the vendor wall differs between products. Middleware and app are the same release on all of them. Where generic builds share an architecture and binary interface, they are the same binaries, down to the last byte. A 32-bit Arm, a 64-bit Arm and an x86-64 product each need their own build.

One binary for every platform is a choice with a cost: it is built for the least capable chip in the range. Which parts of the stack are built once, and which are built for the SoC, is set out with both cases in [One binary or one per SoC](brick_model_build_choice.md).

![One middleware finds what each vendor wall offers](images/brick-model/p34-discovery.png)

The middleware does not assume what is underneath it. When it starts, it asks each HAL interface for its version and for what it supports, and switches on only the features that vendor wall offers. A vendor can therefore add a feature in a newer wall: the middleware release already in the field uses it there, and leaves it off on every other wall.

## 2. Making bricks

![Development: teams make new bricks, on their own clock](images/brick-model/p2-development.png)

Teams work on their own clock and can be years ahead of what products ship. Their work in progress ("develop") is never used in a product. A brick exists only when the team stamps a version on it, tests it on its own, and puts it in the **store**. One version may bundle many changes. A brick stays in the store for as long as any wall uses it.

![A group: bricks at their own versions, released as one unit](images/brick-model/p7-group.png)

Some bricks only work at matching versions. Those are released as a **group** with one version of its own, and are always picked together. A group is a list, not a new binary: it names the exact version of each brick in it. Each brick is still built, versioned, tested and stored on its own.

![A brick is built once; after that it is only ever assembled](images/brick-model/p5-build-once.png)

A brick is made once, when its version is stamped. After that it is only ever copied. The brick that ships is the very same brick that was tested, which is what makes the test result worth anything.

## 3. Building walls

![Layer release: the LRM turns a pick list into a tested wall](images/brick-model/p3-consumption.png)

The **Layer Release Manager** (an engineering team) builds a wall from a **pick list**: the exact version of every brick and group that goes in. It takes finished bricks from the store, never makes new ones, and tests the wall as a whole and together with the wall below it. A wall that passes goes on the **shelf** with its own version number.

![Layer release: the loop runs until the wall passes](images/brick-model/p9-loop.png)

If a brick fails, its team fixes it and stamps a new version, or the pick list goes back to the last version that worked. Either way the wall is tested again. The loop has no clock.

## 4. Choosing walls for a product, and getting it to customers

![Image assembly: the RM chooses one release per layer](images/brick-model/p10-image-assembly.png)

The **Release Manager** (a product role) builds a product from whole walls on the shelf, choosing the previous, current or next version of each. It never touches bricks and can never choose a wall that has not passed.

![Walls of different ages build one product](images/brick-model/p12-mixed-ages.png)

The walls in a product do not have to be the same age. A vendor wall built last year, with an older release of the build tools (Yocto), can sit under a middleware wall built this week. Image assembly only packs finished walls into an image and never remakes a brick, so when a wall was built, and with which release of the tools, makes no difference. Assembly is the same job for every product and every release: it is given the version of each wall and nothing else.

This holds within one generation. An old wall fits until a new RDK release changes the limits of the base or the gold section it was built against.

A newer middleware wall on an older vendor wall meets an older version of the HAL. How the middleware handles that is specified in [Client usage of stable AIDL](https://github.com/rdkcentral/rdk-halif-aidl/blob/develop/docs/whitepapers/client_usage_of_stable_aidl.md).

![Before a product takes a new layer, we compare test results](images/brick-model/p6-comparison.png)

Before a product takes a new wall, the same tests are run against the old wall and the new one. The difference between the two result sheets is what the upgrade changes. Anything that used to work and now doesn't is judged on its risk and signed off, or the product stays where it is.

![A new image reaches customers in stages](images/brick-model/p11-rollout.png)

A new wall reaches customers in stages: first on real hardware in the lab, then a small group of trial homes, then everyone. Every new wall gets at least one full pass through those stages. A failure at any stage goes back to the owning team, and the previous version stays available the whole time.

## 5. Testing: what each gate proves

![Four tests, one stack](images/brick-model/p14-suites.png)

A test is a plate that clips on to the stack, proves one thing, and comes off before shipping. A feature is tested on its own, then inside the middleware, then the way a customer would use it. Every vendor's wall, whichever chip is underneath, passes the same test, which is what lets one middleware sit on all of them.

| Gate | Who | If it fails |
| --- | --- | --- |
| Brick gate | The brick's engineering team | No version stamped; it never reaches the store |
| Wall gate | Layer Release Manager (engineering team) | Wall not released; the brick is fixed or backed out, and the wall tested again |
| Product gate | Release Manager (product) | New wall rejected; the previous wall is used |

There is always a known-good fallback, so a failure never means choosing between broken and nothing, only which working version to ship.

A failure found at the wall gate or the product gate goes back to the brick's own tests before it is fixed: [Test strategy in the Brick Model](brick_model_test_strategy.md).

The test suites themselves are proved on a vendor wall that runs on virtual hardware: [vDevice in the Brick Model](brick_model_vdevice.md).

What a developer does day to day is in the [developer guide](brick_model_developer_guide.md).

## 6. Swapping one feature

![Transforming a legacy feature into a vertical](images/brick-model/p4-verticals.png)

The goal is to replace one feature, say HDMI-CEC, without a whole new release: its bricks across the walls swapped as one column. That is only safe when the feature has its own test that runs from the top down through every brick it owns. Much of today's stack is older than this model, so features are being turned into swappable columns one at a time.

## 7. Bricks all the way up

![Bricks all the way up: an image, a wall and a group are lists](images/brick-model/p46-bricks-all-the-way-up.png)

A group, a wall and an image are each a list. None of them is a new binary. The only binaries in a product are its bricks, and every list above them names the same brick binaries at fixed versions.

| Thing | What it is | What it names |
| --- | --- | --- |
| Brick | A component binary: built once, tested, versioned | Nothing. It is the binary |
| Group | A versioned list | Bricks, each at an exact version |
| Wall | A versioned list: the pick list | Groups and bricks, each at an exact version |
| Image | A versioned list | One wall for each layer, on a base |

Read from the top, an image names its walls, each wall names its groups and bricks, and each group names its bricks. Followed to the bottom, an image is a set of brick binaries at fixed versions and nothing else.

So bricks still matter at every level. A fault in an image is a fault in a named brick at a named version. Two images differ only where their lists differ. A change to a product is always a change to which brick versions its lists name, never a change to a binary.

## What this means for product

| You ask | The model answers |
| --- | --- |
| Is it ready? | Only bricks that passed their test have a version and reach the store. |
| Will it work together? | Every wall passes its test before release; the product passes its test before it ships. |
| One build for many devices? | Yes, for generic builds that share an architecture and binary interface: one middleware wall and one app wall, reused on those products. Only the vendor wall differs. Each architecture needs its own build, and a brick may be built per SoC where a measured gain justifies it ([One binary or one per SoC](brick_model_build_choice.md)). |
| Must we take the latest? | No. You can choose the previous, current or next version of each wall. |
| What if the latest fails? | Fall back to the last working version. Something working always ships. |
| Can we release on a fixed date? | A date is a target. The release goes when it passes, not because the date arrived. |
| How fast can a new wall reach customers? | Never faster than one full pass: lab, then trial homes, then everyone. A failure adds a fix-and-retest loop. |
| What will an upgrade change? | The same tests are run on old and new; the difference is the answer. |
| Does assembly rebuild anything? | No. The brick that ships is the brick that was tested. |
| What is an image, exactly? | A list of walls, which are lists of bricks. In the end it is a set of brick binaries at fixed versions. |
| Can we replace one feature only? | Where that feature has its own top-down test, yes. |
| Must every wall be rebuilt when the build tools are upgraded? | No. A wall built with an older release of the tools still fits, within one generation. |
| Who decides which open-source versions we ship? | One group, the OSS Group; anyone can ask. Engineering detail is in [Open source in the Brick Model](brick_model_open_source.md). |
| Where does our open-source code come from? | From the OSS Group's own mirrors, where it is checked, patched and tagged. Never straight from the internet, which is an unverified source. |
| Why can a product carry the same open-source component twice? | Each wall keeps its own copy, so that walls can move independently. |
| When is a big rebuild needed? | Only at a new RDK release (RDK10 to RDK11), when the limits of the kernel or the gold section change. |
| Can the kernel or the gold section be upgraded during the year? | No. They follow the RDK release cycle and change only at the next RDK release. |

## Appendix: the words

| Term | Plain meaning |
| --- | --- |
| Brick | A software component with a name and a version |
| Group | A versioned list of bricks that must be used at matching versions. It holds no binary of its own; each brick stays a separate binary |
| Wall | A layer: vendor, middleware or application, with its own version number. It is a list of groups and bricks at exact versions, not a binary |
| Image | What goes on a product: a list of one wall for each layer, on a base. In the end, a set of brick binaries at fixed versions |
| Base | The kernel and the glibc optimised for the SoC, delivered together |
| Gold section (VSI) | Vendor-supplied libraries used by every wall. Vendor System Interface, like Android's VNDK |
| Generation | One RDK release: RDK10, RDK11, RDK12. It sets a minimum version, a maximum version and a build configuration for the kernel and each part of the gold section |
| HAL | The join between the middleware wall and the vendor wall; a vendor can add to it without breaking the wall above |
| Store | Where finished, versioned bricks live, for as long as any wall uses them |
| Shelf | Where tested, versioned walls live |
| Pick list | The exact version of every brick (or wall) that goes into a build |
| Layer Release Manager (LRM) | Engineering team that builds and tests walls from a pick list |
| Release Manager (RM) | Product role that chooses which version of each wall goes into a product |
| Comparison test | The same tests run on the old and new release; the difference is what the upgrade changes |
| Column (vertical) | One feature's bricks across the walls, swapped as a unit, with its own top-down test |
| Test suites | MTS: one feature on its own. TTS (Thunder, the middleware framework): inside the middleware. FTS (Firebolt, the app platform): as the customer sees it. VTS: the vendor wall, same test on every chip |
| Gate | A test that must pass before anything is versioned, released or used |
