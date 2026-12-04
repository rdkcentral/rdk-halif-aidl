# Whitepaper: Test strategy in the Brick Model

*Test suites are bricks. A failure becomes a brick test.*

*An engineering deep dive. It uses the words of [The Brick Model](brick_model.md): brick, group, wall, gate, store, shelf and pick list. Package names and version numbers are examples.*

## Summary

| Rule | What it settles |
| --- | --- |
| **A test suite is a brick.** It has a name and a version, is built once, and passes a gate before it is stored. | What a test result was produced with |
| **Suites live in the store.** Each is an opkg package in the package repository, in a test feed beside the release feed. | Where a suite comes from, at any gate, years later |
| **The pick list names the suites.** A wall's pick list names the version of every suite it is tested with. | Which tests a wall passed |
| **Suites clip on and come off.** They are installed on the image that ships, and removed before it ships. | That the thing tested is the thing shipped |
| **A failure becomes a brick test.** A failure found above the brick gate is reproduced in the brick's own tests before it is fixed. | That a fault found once is checked for ever |

```mermaid
flowchart TD
    subgraph make["1. Make"]
        src["Tagged source: the brick and its tests"]
        build["Built once: a brick package and a test package"]
        bgate{"Brick gate"}
    end
    subgraph store["2. Store: the opkg package repository"]
        rel["Release feed: brick packages"]
        tst["Test feed: test packages"]
    end
    subgraph wall["3. Build and test a wall"]
        pick["Pick list: brick versions and suite versions"]
        img["Wall built from the release feed"]
        clip["Suites installed from the test feed"]
        wgate{"Wall gate"}
        shelf["Shelf: the wall, its version and its result sheet"]
    end
    subgraph product["4. Product"]
        asm["Image assembled from walls on the shelf"]
        pgate{"Product gate"}
        roll["Lab, trial homes, everyone"]
    end
    src --> build --> bgate
    bgate -- "pass" --> rel
    bgate -- "pass" --> tst
    rel --> pick
    tst --> pick
    pick --> img --> clip --> wgate
    wgate -- "pass" --> shelf --> asm --> pgate
    pgate -- "pass" --> roll
    bgate -- "fail" --> src
    wgate -- "fail" --> src
    pgate -- "fail" --> src
```

## 1. Test suites are bricks

A test suite is made, versioned, stored and picked in the same way as the code it tests.

| Suite | Tests | Owned by | Its version follows |
| --- | --- | --- | --- |
| Brick tests | One brick on its own | The brick's team | The brick: same source tag, same version |
| Group tests | The bricks of one group at their matching versions | The group's team | The group |
| VTS | The vendor wall, the same test on every chip | The HAL interface team | The HAL interface versions it tests |
| MTS | One middleware feature on its own | The feature's team | The feature's bricks |
| TTS | A feature inside the middleware (Thunder) | The middleware team | The middleware interfaces it tests |
| FTS | The product as the customer sees it (Firebolt) | The application platform team | The Firebolt interface version it tests |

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

A test package is never rebuilt. The suite that runs at the wall gate and the product gate is the same package that passed the brick.

The package records what it tests in its control file. opkg refuses to install a suite beside a brick version it was not built for.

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
| Known good | The last released version of what it tests | The suite passes where it should |
| Known bad | A version with the fault each new test was written for | Each new test fails where it should |

## 3. Storing a test suite

```mermaid
flowchart LR
    pkg["Test package from the brick gate"]
    up["Uploaded to the test feed of its wall and architecture"]
    idx["Feed index rebuilt"]
    use["Any gate installs it by exact file name"]
    pkg --> up --> idx --> use
```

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

```mermaid
sequenceDiagram
    participant LRM as Layer Release Manager
    participant Rig as Test rig
    participant Dev as Device under test
    participant Repo as opkg package repository
    LRM->>Rig: Pick list: wall version and suite versions
    Rig->>Dev: Flash the wall image, as it will ship
    Rig->>Dev: Install each named test package by exact file name
    Dev->>Repo: Fetch the test packages from the test feed
    Repo-->>Dev: Test packages
    Dev-->>Rig: opkg confirms each suite matches the bricks installed
    Rig->>Dev: Run each suite
    Dev-->>Rig: Results
    Rig->>Dev: Remove the test packages
    Rig-->>LRM: Result sheet, stored against the wall version
```

| Rule | Reason |
| --- | --- |
| The image under test is the image that ships. Nothing is rebuilt to make it testable | The brick that ships is the brick that was tested |
| A test package only adds files. It replaces no file of a brick | Installing a suite does not change what is tested |
| The rig installs a test package by its exact file name, taken from the pick list | The pick list decides the version, never the newest package in the feed |
| A suite that does not match the bricks installed is not run | A result from the wrong suite is worth nothing |
| Test packages are removed, or the device is flashed again, before any other use | A suite is never left on a device that leaves the lab |

The device under test needs opkg and a writable area for test packages. Both are part of the wall, so that every wall can be tested in the same way.

## 6. The gates, step by step

Each gate takes its suites from the test feed and writes a **result sheet**: every test, its result, and the versions of the suite and of everything under test.

### Brick gate

| Step | Who | Done when |
| --- | --- | --- |
| 1. Build the brick and its tests from one tag | The brick's team | A brick package and a test package exist |
| 2. Run the brick tests on the brick's test bed | The brick's team | Every test passes |
| 3. Stamp the version | The brick's team | The tag is final |
| 4. Store both packages and the result sheet | The team's release job | The brick is in the release feed and its tests in the test feed |

A group passes the same gate with its group tests, with every brick of the group at its matching version.

### Wall gate

| Step | Who | Done when |
| --- | --- | --- |
| 1. Write the pick list: bricks, groups and suites | Layer Release Manager | Every version named is in the store |
| 2. Build the wall from the release feed | Layer Release Manager | A wall image exists; no brick was rebuilt |
| 3. Run the brick tests of every brick the pick list changed | Layer Release Manager | They pass inside the wall as they did alone |
| 4. Run the wall's suite | Layer Release Manager | The wall passes on its own |
| 5. Run the wall's suite on a released version of the wall below | Layer Release Manager | The wall passes on the wall it will stand on |
| 6. Put the wall on the shelf with its version, pick list and result sheet | Layer Release Manager | The wall can be chosen for a product |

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
| 3. Run the suites each wall's pick list names, on the product | Release Manager | A result sheet exists for the new image |
| 4. Compare it with the result sheet of the image in the field | Release Manager | Every difference is judged on its risk and signed off, or the product stays where it is |
| 5. Roll out: lab, trial homes, everyone | Release Manager | Each stage passes before the next starts |

The suites at the product gate are the packages that ran at the wall gates. The product gate adds no suite of its own: it runs the same tests on the assembled product and on real hardware.

## 7. When a gate fails

```mermaid
flowchart TD
    found["Failure found at the wall gate or the product gate"]
    owner["Sent to the team that owns the brick"]
    write["Team writes a brick test for the failure"]
    repro{"Does the brick test fail in the same way?"}
    fix["Team fixes the brick"]
    gate["Brick gate: every brick test passes, the new one included"]
    store["New brick version and new test package stored"]
    wall["Pick list names the new version; the wall is tested again"]

    found --> owner --> write --> repro
    repro -- "No" --> write
    repro -- "Yes" --> fix --> gate --> store --> wall
```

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
| Wall gate | Brick tests of changed bricks; VTS, MTS, TTS or FTS | A fault lies between bricks | The pick list and result sheet, with the wall version |
| Product gate | Every suite its walls were tested with | A fault shows only in the assembled product; the test goes into FTS | The result sheet and the signed comparison, with the image version |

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
| Result sheet | Every test and its result, with the versions of the suite and of everything under test |
| Known good, known bad | The two versions a new suite is run against before it is stamped |
