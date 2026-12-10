# Whitepaper: One binary or one per SoC

*The build choice in the Brick Model: what is built once for every platform, and what is built for the chip.*

*A trade study. It uses the words of [The Brick Model](brick_model.md): brick, wall, base, gold section, gate and store. It sets out both cases; the measurements that decide between them are listed and not yet taken.*

**Decision required.** For each wall, whether a brick is built once and the same binary used on every platform, or built again for each SoC with switches chosen for that chip.

"One binary" here means one binary for each component: each brick is built once and that package is used on every platform. It does not mean one binary for a wall or for a group. A group is a list of brick versions, and a wall is assembled from brick packages; neither is a binary of its own.

This is a business decision before it is a technical one. The question is what each case costs the business, and what risk it carries, across every product it has.

## The two cases

![One binary, or one per SoC](images/brick-model/p35-build-two-cases.png)

| | The case for one binary | The case for a build per SoC |
| --- | --- | --- |
| The argument | Test once, use many. A brick is developed, built, tested and deployed once, and every product uses it. The cost is paid once, however many products there are | A build tuned to a chip may run faster and use less memory on that chip |
| What it protects | The cost of each release, and the confidence that a result on one product holds on the next | Speed and memory on each product, and headroom on the lowest-cost chips |
| What it costs | Every platform runs code built for the least capable chip in the set | Development, testing, builds, infrastructure and deployment, each repeated for every SoC and so growing with every product added |
| Its risk to the business | A product is slower than it could be, and nobody measured by how much | A different binary can behave differently: a fault reaches customers on one product that the tested product never showed |

Both cases are right about something. The choice is where each one applies.

## What each case costs the business

A business with many products pays the cost of a build per SoC many times over, on every release, for the life of each product.

| Cost | One binary | A build per SoC |
| --- | --- | --- |
| Development teams | A fault is found, fixed and proved once | A fault may exist in one build and not another. It is reproduced, fixed and proved on each |
| Testing | Component and group tests run once. Each product runs only the layer and system tests | Component and group tests run again for every SoC, on every release, as new testing for every product |
| Builds and infrastructure | One build and one stored package for each architecture | Build machines, storage and test rigs sized for every SoC |
| Deployment | One package goes to every product | A package for each SoC to track, deploy and roll back |
| Support | One binary in the field to reason about | A fault report must first be matched to the build it came from |
| Adding a product | The existing binaries are used. Only the vendor wall and the layer and system tests are new | Every brick is built and tested again for the new SoC |

The gain a build per SoC offers is performance. It has to be worth more to the business than every row above, multiplied by the number of products.

## Options

**A. Generic: one binary per architecture.** Every brick in the middleware and application walls is built once for each architecture (32-bit Arm, 64-bit Arm, and x86-64 for [vDevice](brick_model_vdevice.md)) with common switches set to the least capable chip the RDK release supports. The same package is used on every platform.

**B. Bespoke: a build per SoC.** Every brick is built for each SoC with switches chosen for that chip. Each platform has its own packages and its own test results.

**C. Generic by default, bespoke where measured.** Bricks are generic unless they are on a short, named list. The base and the vendor wall are bespoke. A generic brick moves to the list only when a measured gain passes an agreed threshold.

## What is tested again

Testing has five levels. A test is run again only when what it tests has been rebuilt.

| Level | What it tests | One binary | A build per SoC |
| --- | --- | --- | --- |
| L1 to L3 | One component on its own, with an external stimulus at L3 where needed | Once, when the brick is built. The result holds on every platform, provided the tests cover every version of any routine the brick selects at run time | Again for each SoC, because each build is a different binary |
| L4, group | The components of one group working together, before they go into a layer | Once, when the group is released | Again for each SoC |
| L4, layer | One complete layer: interoperation, performance, memory and the worst case | On each platform | On each platform |
| L5 | The user experience: the product as the customer uses it | On each product | On each product |

The layer test and the system test run on every platform under both cases. The difference between the cases is the component tests and the group tests: one run, or one run per SoC.

## Generic and bespoke today

![Generic and bespoke: what is built for the chip today](images/brick-model/p36-generic-bespoke.png)

| Part of the stack | Configuration | Reason |
| --- | --- | --- |
| Kernel | Bespoke, per SoC | It drives the chip |
| glibc | Bespoke, per SoC | Its memory and string routines are used by everything above, so tuning it once benefits every brick without rebuilding them |
| Vendor wall and gold section | Bespoke, per SoC | Video, audio and graphics work is done here, on the chip's own hardware |
| Middleware wall | The subject of this study | |
| Application wall | The subject of this study | |
| Open source in a wall | Built once by the wall that picks it ([Open source in the Brick Model](brick_model_open_source.md)) | |

## What a build per SoC can gain

Cortex-A55, Cortex-A65 and Cortex-A78 all implement the Armv8.2-A instruction set. A binary built for that baseline runs on all three. Building for one of them changes how the compiler orders and schedules instructions, and lets it use any optional extension that chip has.

The size of that gain on RDK workloads is not known. It is the first measurement this study needs.

![Three ways one binary still runs tuned](images/brick-model/p37-tuned-one-binary.png)

Three techniques give tuned performance from a single binary, and each reduces what a rebuild could add.

| Technique | How it works | Where it is used |
| --- | --- | --- |
| Tuned base | The glibc under every brick is built for the SoC | Every call into the C library |
| Run-time selection | A library carries several versions of a hot routine and picks one from what the CPU reports when it starts | glibc, OpenSSL and media codecs do this today |
| Work in the vendor wall | Decode, render and mix run in the vendor wall on the chip's hardware | The HAL |

## What Android does

Android uses both, split by layer.

| Layer | Build | Detail |
| --- | --- | --- |
| System | Generic or bespoke | Google's generic system image is one binary per architecture and must run on every compliant device. A manufacturer may build and customise its own system image for a product. System modules updated in the field are one binary for all devices |
| Vendor | Bespoke | The chip vendor builds its image for the chip |
| C library | Generic, with run-time selection | Hot routines are chosen on the device from what the CPU reports |
| Applications | Not comparable | Android applications are bytecode that the device compiles for its own CPU. RDK has no equivalent: its bricks are native code, built ahead |

Android's compatibility tests check behaviour; they do not require identical binaries. The generic system image shows that one system binary can run on every vendor's chip, and manufacturers remain free to rebuild. Performance on a given chip comes mainly from the vendor side. Android's on-device compilation is not available to RDK, so it is no argument for either case here.

## Criteria

| Criterion | What it measures |
| --- | --- |
| Performance | Boot time, application launch, channel change and memory use, on each platform |
| Test confidence | Whether a difference between two platforms' results can come from the build |
| Cost to the business | Development time, testing, builds, infrastructure and deployment for each release, across every product, and the energy they use |
| Risk to the business | Whether a fault can reach customers on a product that the tested binary did not show |
| Consistent behaviour | Whether the same code path runs on every platform |
| Fit for an RDK developer outside Comcast | Whether someone with one platform and their own toolchain can build and use the stack |

## Comparison

| Criterion | A. Generic | B. Bespoke | C. Generic by default |
| --- | --- | --- | --- |
| Performance | Set by the least capable chip. Tuned base and run-time selection still apply | The most each chip can give | As A, plus a tuned build for each listed brick |
| Test confidence | Component tests (L1 to L3) and group tests run once and hold for every platform. A difference in the layer test (L4) comes from the chip or the vendor wall, never the build | Component and group tests run again for each SoC. A difference in the layer test may come from the build | As A for generic bricks; as B for listed bricks |
| Cost to the business | Paid once per architecture: one build, one component test run, one package to deploy; one layer test per platform | Paid again for every SoC, on every release: development, builds, component test runs, infrastructure and deployment; the same layer test per platform | As A, plus the listed bricks multiplied by the SoCs they are tuned for |
| Risk to the business | A product slower than it could be | A fault in one SoC's build that the others did not show | As A for generic bricks; as B for listed bricks |
| Consistent behaviour | The same binary; the path still differs where a library selects a routine at run time or the vendor wall differs | Depends on a rule that switches may change speed and never behaviour | As A for generic bricks; the same rule as B for listed bricks |
| RDK developer | Takes the binaries, or builds from source | Builds from source for their own chip | Either |

## Rules that hold under every option

1. **The same behaviour on every platform.** A core component has no compile-time switch that changes what it does on one SoC. Run-time selection may change how fast a routine runs, never its result. A brick that selects a routine at run time tests every version it carries at its brick gate. A feature that exists on one platform and not another is found at run time and switched on there.
2. **A different build is a different package.** A brick built with other switches is a new package revision. It passes its gate again before a wall may pick it.
3. **Source and binary are both published.** A product takes the stored binary. Anyone may build from the tagged source with their own switches; that build carries no test result from the stored one.

## Building inside Comcast and building as an RDK developer

| | Comcast product build | RDK developer |
| --- | --- | --- |
| Platforms | Many, at once | Often one |
| What matters most | Results that can be compared between platforms, and a low cost per release | Getting one platform working, and freedom to tune it |
| Likely choice | Stored binaries | Either stored binaries or a build from source |

The model supports both from the same tagged source. Only the stored binary carries the gate result.

## Recommendation

Option C, subject to the measurements below. It keeps the cost of most of the stack paid once, whatever the number of products: one tested binary, puts tuning where the chip already differs, and gives a brick a tuned build only when the gain has been shown.

### The strongest argument against it

Building for the least capable chip taxes every better chip in the range, for the life of the product. Run-time selection covers a few hot routines; it does nothing for the general code where a set-top box spends most of its time, such as a JavaScript engine or a browser. On a low-cost chip a few percent can decide whether an application is usable. A threshold that demands proof before a tuned build is allowed places the burden on the team with the least time to measure, so in practice nothing is ever tuned.

## What would change the answer

| If the measurements show | Then |
| --- | --- |
| A tuned middleware gains little on every platform | Option A is enough, and the list in option C stays empty |
| A few bricks account for most of the gain | Option C, with those bricks on the list |
| Tuning gains widely across the middleware, and the gain matters to a product | Option B for that wall, with the test load accepted as its price |
| A tuned build behaves differently from the generic one in any test | The switch that caused it is removed from the allowed set |

## Measurements needed

| Measurement | Unit | On |
| --- | --- | --- |
| Boot to first picture, application launch, channel change | Seconds, generic build against tuned build | Each supported SoC |
| Memory used after start | Megabytes, generic against tuned | Each supported SoC |
| Build time and package storage for one wall release | Hours and gigabytes, per SoC | The build farm |
| Engineering time to reproduce, fix and prove one fault | Hours, one binary against a build per SoC | The component teams |
| Packages to deploy and track for one wall release | Count, per product | Deployment |
| Component tests (L1 to L3) for one wall release | Rig hours, per SoC | The test rigs |
| Layer test (L4) for one wall release | Rig hours, per platform | The test rigs |
| Tests that differ between the generic and the tuned build | Count | Each supported SoC |

The threshold for moving a brick to the bespoke list is set once the first two rows are measured.
