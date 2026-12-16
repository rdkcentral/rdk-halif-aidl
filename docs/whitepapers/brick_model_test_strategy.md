# Whitepaper: Test strategy in the Brick Model

*Test suites are bricks. A failure becomes a brick test.*

*An engineering deep dive. It uses the words of [The Brick Model](brick_model.md): brick, group, wall, gate, store, shelf and pick list. Package names and version numbers are examples.*

## Summary

| Rule | What it settles |
| --- | --- |
| **A test suite is a brick.** It has a name and a version, is built once, and passes a gate before it is stored. | What a test result was produced with |
| **Suites live in the store.** Each is an opkg package in the package repository, in a test feed beside the release feed. | Where a suite comes from, at any gate, years later |
| **The pick list names the suites.** A wall's pick list names the version of every suite it is tested with. | Which tests a wall passed |
| **Suites clip on and come off.** At a wall or product gate they are installed on the image that ships, and removed before it ships. A developer installs them beside a changed brick, with no image generated. | That the thing tested is the thing shipped |
| **A test runs again only when what it tests is rebuilt.** A brick that has not been rebuilt has not changed, so its own tests are not repeated. | Which tests each gate runs |
| **A failure becomes a brick test.** A failure found above the brick gate is reproduced in the brick's own tests before it is fixed. | That a fault found once is checked for ever |

![A test suite is a brick: made, gated, stored and picked](images/brick-model/p30-test-suite-life.png)

## 1. Test suites are bricks

![Four tests, one stack](images/brick-model/p14-suites.png)

A test suite is made, versioned, stored and picked in the same way as the code it tests.

| Suite | Tests | Owned by | Its version follows |
| --- | --- | --- | --- |
| Brick tests | One brick on its own | The brick's team | The brick: same source tag, same version |
| Group tests | The bricks of one group at their matching versions | The group's team | The group |
| VTS | The vendor wall, the same test on every chip | The HAL interface team | The HAL interface versions it tests |
| MTS | One middleware feature on its own | The feature's team | The feature's bricks |
| TTS | A feature inside the middleware (Thunder) | The middleware team | The middleware interfaces it tests |
| FTS | The product as the customer sees it (Firebolt) | The application platform team | The Firebolt interface version it tests |

The suites sit on five test levels.

![The test ladder: more around the brick at every rung](images/brick-model/p52-test-ladder.png)

| Level | Scope | Suites | Gate | Runs again when |
| --- | --- | --- | --- | --- |
| L1 | One component: each function of its interface | Brick tests | Brick gate | The brick is rebuilt |
| L2 | One component: its behaviour as a module | Brick tests | Brick gate | The brick is rebuilt |
| L3 | One component, with an external stimulus where the test needs one | Brick tests | Brick gate | The brick is rebuilt |
| L4, group | The components of one group and what they depend on, working together, before they go into a layer | Group tests | Brick gate, for the group | A brick of the group is rebuilt or changes version |
| L4, layer | One complete layer: that it works as a whole | The wall's suite | Wall gate | The wall changes, or the wall below it does |
| L5 | The user experience: the product as the customer uses it | The wall suites, on the assembled stack | Wall gate, at its integration test; then the product gate | A wall is integrated, or the product takes a new wall |

A brick is built once and then only copied, so its L1 to L3 result stays true in every wall and every product that uses it. L4 has two steps: a group is tested together first, and the complete layer after it. L5 tests the user experience on the assembled stack: first by the Layer Release Manager at the wall gate's integration test, then on the product at the product gate.

L1 to L4 are engineering testing suites: code testing code, written and controlled by the engineers who write the components and test the layers, with requirements set by how each interface is to be tested. A developer runs them many times before any commit. L5 is the end-to-end suite: it belongs to image assembly, and the Layer Release Manager runs it at the wall gate's integration test. How a developer runs L1 to L4, on the build host and on a target, is in the [developer guide](brick_model_developer_guide.md#5-test-it-on-the-target).

### Who writes the tests, and from what

![Engineering writes the tests, from the specification](images/brick-model/p55-who-writes-tests.png)

| Rule | Detail |
| --- | --- |
| Engineering writes the tests | The engineers who write a component write its tests, as code. The engineers who test a layer write the layer's tests |
| Tests are written from the architecture specification | The specification says what an interface must do. A test checks that, not what the code happens to do |
| Engineering writes the interface update and its test requirements | A change to an interface is written by engineering, together with the requirement for how the change is tested |
| The interface is upgraded first | A change that needs a new or changed interface cannot merge until the interface is upgraded to a new version and its tests are updated |
| Every test report carries coverage | gcov statistics are generated with every test report: lines, functions and branches, for each source file |
| New code brings new coverage | New functionality and new code paths are covered by tests in the same change. A change that adds code and no test for it cannot merge |

This holds for every layer. The VTS, MTS, TTS and FTS are engineering testing suites of the same kind: component tests and group tests, released as packages. None is CI automation. An engineer runs any of them locally by pulling the test packages for a component, or for a group of components, from the test feed and running them on the box.

Coverage is a measure of what the tests reached, not of whether the tests are right. It shows the code no test ran; the specification still decides what a test must check.

L1 to L3 test one component and assume nothing about any other. L4 is the first level that assumes components are together. It has several kinds of test.

| Kind of L4 test | What it measures |
| --- | --- |
| Interoperation | That the components work with each other |
| Performance | Speed, with the components together |
| Memory | Memory used, with the components together |
| Worst case | Behaviour at the limits: the heaviest load, the least memory, faults and bad input |

One case needs care. A brick that picks a routine at run time from what the CPU reports runs different code on different chips without being rebuilt. Its brick tests cover every version of the routine it carries, so the L1 to L3 result still holds on every platform. A new version of a routine, for a new chip, is a new brick version and passes the brick gate again.

Two components that cannot work apart may be tested together at L3, as one. They are then released together too, and lose their independent cadence, so this is the exception.

Brick tests are built from the same tagged source as the brick, so a brick version names its tests. A suite that tests more than one brick is a brick of its own, with its own repository, tag and version.

A test framework that suites share is a brick too. A suite names the framework version it needs, and the framework is stored and picked like any other brick.

## 2. Making a test suite

| Step | What happens | Done when |
| --- | --- | --- |
| 1. Tag | The team tags the source. For brick tests, it is the brick's own tag | The tag exists on the team's repository |
| 2. Build | The suite is built once, for each architecture a wall needs | One test package per architecture |
| 3. Pack | The suite, its test data and its configuration are packed as an opkg package | The package records what it tests |
| 4. Gate | The suite runs against the brick it was built with | Every test passes |
| 5. Stamp and store | The brick package goes to the release feed and the test package to the test feed | Both are in the repository at the same version |

A test package is never rebuilt. The wall suite that runs at the product gate is the same package that ran at the wall gate.

The package records what it tests in its control file. The rig reads that record and compares it with the brick versions installed before it installs anything.

```
Package: hdmi-cec-tests
Version: 1.4.0-r0
Architecture: armv7at2hf-neon
Section: tests
Depends: hdmi-cec (= 1.4.0-r0), ut-core (>= 5.1.0)
Description: Brick tests for hdmi-cec 1.4.0
```

A suite that is a brick of its own passes its gate in two runs before it is stamped.

| Run | Against | Proves |
| --- | --- | --- |
| Known good | A version of what it tests that is verified to pass: the last released one, or the fixed one when the release has the fault | The suite passes where it should |
| Known bad | A version with the fault each new test was written for | Each new test fails where it should |

## 3. Storing a test suite

![One store, two feeds: only a test rig reads the test feed](images/brick-model/p31-test-feeds.png)

The store is the opkg package repository. It holds two feeds for each wall and architecture.

| Feed | Holds | Read by |
| --- | --- | --- |
| Release feed | Brick packages | Wall builds and image assembly |
| Test feed | Test packages, and the debug-symbol packages for the bricks they test | Test rigs only |

| Step | Who | Detail |
| --- | --- | --- |
| Upload | The team's release job, on a brick gate pass | The package file is written once and never replaced. A change is a new version or a new package revision |
| Index | The repository | The feed's `Packages` index is rebuilt with `opkg-make-index` |
| Keep | The repository | A test package is kept for as long as the brick version it tests is in the store |
| Retire | The repository | A test package is removed with the brick version it tests, when no wall uses it |

Wall builds and image assembly read only the release feed, so a test package cannot enter a product image.

## 4. Picking test suites

A wall's pick list has a test section. It names the version of every suite the wall is tested with.

In opkg, a list is a package with no files, whose control file depends on each thing it names at an exact version. A wall's pick list is two such packages, because a suite must never be installed on a product.

| Package | Feed | Depends on |
| --- | --- | --- |
| The wall's list | Release feed | Each group and brick in the wall, at an exact version |
| The wall's test list | Test feed | The wall's list, and each suite it is tested with, at an exact version |

Every dependency is pinned with `=`. A looser pin would let opkg take the newest package in the feed, and the pick list would no longer decide.

![A wall's pick list is two lists](images/brick-model/p59-wall-lists.png)

| Suite | How the pick list names it |
| --- | --- |
| Brick tests and group tests | By the brick or group version already in the pick list |
| VTS, MTS, TTS, FTS | By the suite's own version |
| Test framework | By its own version |

A suite version in a pick list changes for one of three reasons.

| Reason | Example |
| --- | --- |
| The pick list takes a new version of what the suite tests | A newer HAL interface version brings the VTS version that tests it |
| A failure became a test | A fault found in a product is now checked at the gate below |
| The suite itself was wrong | A test that passed a faulty brick is corrected |

A new suite version runs against the last released wall before it runs against a new one. A result that changes there is caused by the suite, and is settled before the new wall is judged.

## 5. Clipping a suite on to the stack

A suite is clipped on in two places, and they are not the same. At the wall gate and the product gate the thing under test is an assembled image. On a developer's target it is a changed brick, and no image is generated to test it.

### At the wall gate and the product gate

![A suite clips on, proves one thing, and comes off](images/brick-model/p32-test-clip-on.png)

| Rule | Reason |
| --- | --- |
| The image under test is the image that ships. Nothing is rebuilt to make it testable | The brick that ships is the brick that was tested |
| A test package only adds files. It replaces no file of a brick | Installing a suite does not change what is tested |
| The rig installs a test package by its exact file name, taken from the pick list | The pick list decides the version, never the newest package in the feed |
| The rig checks the installed brick versions against the test package before installing it. A suite that does not match is not installed and not run | A result from the wrong suite is worth nothing |
| The device reads the test feed only. Installing a suite never installs, upgrades or replaces a brick | opkg would otherwise fetch the brick version a suite depends on, and the image would no longer be the one that ships |
| Test packages are removed, or the device is flashed again, before any other use | A suite is never left on a device that leaves the lab |

The device under test needs opkg and a writable area for test packages. Both are part of the wall, so that every wall can be tested in the same way.

### On a developer's target

![A suite clips on in two places, and they differ](images/brick-model/p56-gate-or-developer.png)

A developer does not generate an image. The target already runs an image of released walls, which the developer did not build. The changed brick and its tests are built locally and installed on that running target. The [developer guide](brick_model_developer_guide.md) gives the steps.

| | At the wall gate and the product gate | On a developer's target |
| --- | --- | --- |
| Under test | An assembled image, as it will ship | A changed brick, on a running image of released walls |
| Is an image generated | Yes, by the Layer Release Manager, from the release feed | No. The developer builds bricks and their tests, nothing else |
| The bricks come from | The release feed, inside the image | The developer's own feed, installed with opkg |
| The suite comes from | The test feed, by the exact file name in the pick list | The developer's own feed, built with the brick from the same source |
| May a brick be replaced | Never | Yes: replacing the released brick with the changed one is the purpose |
| The result | A result sheet for the wall or the product | A test record for the brick (planned) |
| Run by | The Layer Release Manager, or the Release Manager at the product gate | The developer, many times before any commit |

The rules in the table above this one protect a claim about an image: that what ships is what was tested. A developer's target makes no such claim. It is never shipped, and its result says only that the changed brick works, at L1 to L4, on the lead platform.

## 6. The gates, step by step

The brick gate runs the test package it has just built. The wall gate and the product gate take their suites from the test feed. Each gate writes a **result sheet**: every test, its result, and the versions of the suite and of everything under test.

![Three gates, each proving one thing](images/brick-model/p58-three-gates.png)

Every result sheet carries coverage, so that every test report has it.

| Gate | Coverage on its result sheet | Where it comes from |
| --- | --- | --- |
| Brick gate | The gcov coverage of the brick: lines, functions and branches, for each source file | Measured in the run, on a coverage build of the same tag |
| Wall gate | The coverage of every brick in the pick list, with each brick's version | Copied forward from each brick's result sheet in the store. Nothing is measured again |
| Product gate | The coverage of every brick in every wall of the product | Copied forward from each wall's result sheet |

The wall gate and the product gate test the image that ships, and nothing in it is rebuilt, so gcov cannot count there. The figures on their sheets say how well each brick was tested on its own. They do not say how much of a brick the wall's suite reached.

### Pull request check

*Planned: the test record and this check are not built yet.*

![The test record: proof that you ran the tests](images/brick-model/p54-test-record.png)

A developer has already run L1 to L4 on the lead platform, many times, before the commit. Running them all again for every pull request repeats work that is done and spends machines and power for no new information. The pull request carries proof that the tests were run, and the check reads the proof.

The **lead platform** is the platform a brick is developed and first tested on. The **test record** is a small file the test runner writes when a run ends.

| The test record holds | Why |
| --- | --- |
| The git tree hash of the source that was tested | It ties the result to exact code. Any later change makes the record stale, so "run recently" needs no time limit |
| The hash of each package that was tested | It ties the result to a binary |
| Each suite, its version and its level | What was run |
| Every test and its result | What passed |
| The gcov coverage of the run: lines, functions and branches, for each source file | What the tests reached, and that new code is covered |
| The platform and its architecture | That it was the lead platform |
| The time of the run, beside the time of the commit | For the reader; the tree hash is what the check uses |

| Step | Who | Done when |
| --- | --- | --- |
| 1. Run L1 to L4 on the lead platform, from a clean tree | The developer | The runner writes a test record. It refuses a tree with uncommitted changes |
| 2. Push the record with the pull request | The developer | The record is on the pull request |
| 3. Check the record | CI, as a required check | The record is for this tree, on the lead platform, with every required suite present and passed, and every executable source line the pull request adds or changes reached by a test. Comments, blank lines and documentation have no execution count and are not checked, so a documentation-only pull request needs no coverage. The check builds nothing and takes seconds |
| 4. Run a sample again in full | CI, on a small random share of pull requests | The result matches the record. A record that does not match is a false record |

A pull request with no record, a stale record, a failing record or new code that no test reached cannot merge.

gcov counts only in a build made with coverage switched on, and that is a different binary from the one that ships. The coverage run is therefore a second local build of the same tree: the tests pass on the package that will be released, and run once more on the coverage build to produce the statistics. Both results go into the one record.

| Who writes the record | For |
| --- | --- |
| [ut-core](https://github.com/rdkcentral/ut-core) (GitHub `rdkcentral/ut-core`) | L1 to L3: it runs the brick's tests, on the build host and on the target, so it knows what ran and what passed |
| [python_raft](https://github.com/rdkcentral/python_raft) (GitHub `rdkcentral/python_raft`) | Runs driven from the host: it knows the target, its platform and its address, and collects the records from the target |

A record written on a developer's machine can be falsified. The clean tree, the package hashes and the sample run in step 4 are what make that hard to do and likely to be caught. The sample is the one part that repeats a run on purpose.

### What runs again, and what does not

![What runs again, and what does not](images/brick-model/p57-what-runs-again.png)

A test result belongs to a binary, on what that binary stands on. L1 to L3 test one component and assume nothing about any other, so their result holds wherever the same binary goes. Group tests (L4, group) prove the group's bricks together, at the versions the group names; they run once, at the group's brick gate, and hold wherever the same binaries go. The wall gate checks each brick's dependencies again but does not rerun group tests. Layer tests (L4, layer) and L5 depend on the layer and the walls around the brick, and that changes with each platform.

| Situation | L1 to L3 | L4, group | L4, layer and L5 |
| --- | --- | --- | --- |
| Pull request, with a test record for this tree | No | No | No |
| Release build from the tag | Once, at the brick gate. Not at all once the package hash matches the one in the test record | Once, at the group's brick gate, when a brick of the group is rebuilt or changes version | No |
| The same binary, consumed on another platform | No | No: the group's binaries have not changed | Yes: what it depends on has changed |
| Built for another architecture | Yes: it is a different binary | Yes: different binaries, so the group's gate again | Yes |
| Picked into a wall months after its release | No | No | Yes, by the Layer Release Manager |

The run at the brick gate remains because the release job builds its own binary from the tag, and the developer's result was for the developer's build. When a build is reproducible, the two packages have the same hash and the run is not needed.

When L4 fails on a platform a brick was never tested on, running its L1 to L3 suite in the jig on that target is a quick way to find out why. It is a diagnosis, not a gate.

### Brick gate

| Step | Who | Done when |
| --- | --- | --- |
| 1. Build the brick and its tests from one tag | The brick's team | A brick package and a test package exist |
| 2. Run the brick tests on the brick's test bed | The brick's team | Every test passes. Planned: skipped when the package hash matches the one in the test record |
| 3. Stamp the version | The brick's team | The tag is final |
| 4. Store both packages and the result sheet | The team's release job | The brick is in the release feed and its tests in the test feed |

A group passes the same gate with its group tests, with every brick of the group at its matching version. Nothing is built for a group: it is a list of brick versions, and its gate tests the brick binaries that already passed their own.

### Wall gate

| Step | Who | Done when |
| --- | --- | --- |
| 1. Write the pick list: bricks, groups and suites | Layer Release Manager | Every version named is in the store |
| 2. Build the wall from the release feed | Layer Release Manager | A wall image exists; no brick was rebuilt |
| 3. Run the wall's suite | Layer Release Manager | The wall passes on its own |
| 4. Integration test: run the wall's suite on a released version of the wall below | Layer Release Manager | The wall passes on the wall it will stand on. Once the stack is complete this is the L5 run |
| 5. Put the wall on the shelf with its version, pick list and result sheet | Layer Release Manager | The wall can be chosen for a product. The sheet carries each brick's coverage, copied forward |

The wall gate does not repeat brick tests or group tests. Every brick and group in the pick list passed its own gate, and none has been rebuilt. It does check each brick's dependencies again, against what the wall holds now: a brick may have been released months before it is picked.

| Wall | Its suite | Stands on |
| --- | --- | --- |
| Vendor | VTS | The base |
| Middleware | MTS and TTS | A released vendor wall |
| Application | FTS | A released middleware wall and vendor wall |

### Product gate

| Step | Who | Done when |
| --- | --- | --- |
| 1. Choose one version of each wall from the shelf | Release Manager | Every wall chosen has passed its wall gate |
| 2. Assemble the image | Image assembly | The image holds the chosen walls; nothing was rebuilt |
| 3. Run the wall suites each wall's pick list names, on the product | Release Manager | A result sheet exists for the new image |
| 4. Run the same versions of the wall suites (VTS, MTS, TTS, FTS) on the image in the field | Release Manager | A result sheet exists for the field image, from the same tests |
| 5. Compare the two result sheets | Release Manager | Every difference is judged on its risk and signed off, or the product stays where it is |
| 6. Roll out: lab, trial homes, everyone | Release Manager | Each stage passes before the next starts |

Brick tests and group tests are not run at the product gate: no brick has been rebuilt. The wall suites run on both images.

The suites at the product gate are the packages that ran at the wall gates. The product gate adds no suite of its own: it runs the same tests on the assembled product and on real hardware.

## 7. When a gate fails

![A failure becomes a brick test](images/brick-model/p33-test-failure.png)

A failure found above the brick gate is reproduced in the brick's own tests before it is fixed.

| Step | Who | Done when |
| --- | --- | --- |
| 1. Reproduce | The team that owns the brick | A new brick test fails in the same way as the wall or product test |
| 2. Fix | The same team | The new test passes, and every other brick test still passes |
| 3. Release | The same team | A new brick version and its test package are in the store |
| 4. Confirm | Layer Release Manager | The wall, built from a pick list that names the new version, passes the test that first failed |

The new test is part of the brick's test package from that version on. Every later version of the brick is checked for the same fault at the brick gate, before a wall is built.

| Result | What it shows |
| --- | --- |
| The new test fails before the fix | The team has found the fault, not a symptom of it |
| The new test passes after the fix | The fix works, on the brick alone |
| The wall test passes with the new version | The fault found in the wall was the one fixed in the brick |

The brick test is rewritten until it fails in the same way. Two cases stop that, and each has its own answer.

| Case | Answer |
| --- | --- |
| The brick's test bed lacks something the wall has, such as a neighbour's behaviour or a timing | The team extends the test bed, then writes the test |
| The fault is in how two bricks work together, and neither is wrong alone | The test is added to the lowest suite that can show it: the group tests, or the wall's suite |

The suite that gains the test is recorded with the fix.

## 8. What each gate keeps

| Gate | Suites it runs | Gains a test when | Keeps |
| --- | --- | --- | --- |
| Brick gate | Brick tests, group tests | A failure anywhere above is traced to the brick | The test package and result sheet, with the brick version |
| Wall gate | VTS, MTS, TTS or FTS | A fault lies between bricks | The pick list and result sheet, with the wall version |
| Product gate | The wall suites its walls were tested with | A fault shows only in the assembled product; the test goes into FTS | The result sheet and the signed comparison, with the image version |

A result sheet is kept for as long as the version it belongs to. Any result can be produced again: the pick list names the wall and the suites, and the store still holds both.

## Appendix: the words

| Term | Plain meaning |
| --- | --- |
| Test suite | A set of tests released together as a brick, with a name and a version |
| Test package | A test suite packed as an opkg package, with its test data and configuration |
| Test bed | What a brick's tests run on when the brick is tested on its own |
| Test rig | The equipment that flashes a device, installs suites, runs them and collects results |
| Release feed | The part of the opkg package repository that holds brick packages |
| Test feed | The part of the opkg package repository that holds test packages; read by test rigs only |
| Result sheet | Every test and its result, with the versions of the suite and of everything under test, and the coverage of every brick under test |
| Known good, known bad | The two versions a new suite is run against before it is stamped |
