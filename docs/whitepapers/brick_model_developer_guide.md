# Developer guide: working with bricks

*What a developer does, day to day, in the Brick Model.*

*It uses the words of [The Brick Model](brick_model.md): brick, wall, gate, store, shelf and pick list. The target is any device that runs the stack: a real device, or a [vDevice](brick_model_vdevice.md). The way of working is the same on all of them.*

## Summary

![A developer's day with bricks](images/brick-model/p45-developer-loop.png)

A developer changes a brick, or several bricks together, builds it locally, proves each in a jig on the build host and again on a target, proves it with its group and its layer, and releases it. Nothing else is rebuilt.

Steps 2 to 5 are the developer's own testing. You run L1 to L4 many times, on your own build host and target, before any commit. A commit holds work that has already passed them. L5, the end-to-end suite, is not part of this: it belongs to image assembly, and the Layer Release Manager runs it at integration test.

| Step | What you do | Works today |
| --- | --- | --- |
| 1. Build your bricks, locally | Clone each at a tag, change it, and build it yourself on the build host allocated to you: a local machine, a network machine or a virtual machine. One brick or several, in one layer or across layers, with one clone for each layer | Yes |
| 2. Test it in a jig | Run the brick's own tests (L1 to L3) on the build host. No target is needed | Yes, where the brick has a jig |
| 3. Take a working stack | Bring up a target running released walls, and note its address | In part: an image is built, not taken from a shelf |
| 4. Install it on the target | Pull your changed brick from your own feed, push it from the build host, or copy the built files across, then restart what you changed; a reboot is not normally needed. The target needs a writable file system | Yes, by hand. One sync command is planned |
| 5. Test it on the target | Run the same tests in a jig on the target, then with its group and the whole layer (L4) | In part: test packages are not yet published |
| 6. Release it | Tag, pass the brick gate, store the brick and its tests | In part: there is no shared store yet |
| 7. Ask for it to be picked | Tell the Layer Release Manager the new version | Yes |

The commands in this guide are standard for the tools they use. They have not yet been run end to end on a target; where a step is planned and not built, the guide says so.

## What you need

This guide is about local editing and local building. Every build in it is a **local build**: one you start yourself, by hand, on the build host allocated to you, from your own clone, as often as you like. It is not CI/CD, and it is not Jenkins or any other build system: no job is queued and nothing waits on a pipeline. It is not the release job's build either, and nothing it produces is a released brick.

![A mock-up of the workbench: VS Code, with the set-top box as a pop-up panel](images/brick-model/p43-vdevice-workbench.png)

| Thing | Detail |
| --- | --- |
| An editor | VS Code is the expected one, in an environment similar to Android Studio: the code, a terminal on the target, and the set-top box in an STB panel that opens as a pop-up. Planned: see [Where vDevice runs](brick_model_vdevice.md#3-where-vdevice-runs). Until then, any editor and an SSH terminal |
| A build host, allocated to you | The Linux machine you edit and build on: a local machine, a network machine you log in to, or a virtual machine. It is yours to use, not a shared build system |
| A target, from step 3 | A real device, or a vDevice. Each is a Linux box you connect to with SSH. Steps 1 and 2 need none |
| A writable file system on the target | One that can be reset, with overlayfs for the files that need it. See below |
| Clones | One for each layer you are working in. See step 1 |
| Access | The repositories of those layers, and the manifest repository for your target's image |

### One way of working, whatever the target

A vDevice is one more target. The development environment does not change with the target: the build host, the build, the jig, the feed, the install commands and the tests are the same.

| | A real device | A vDevice |
| --- | --- | --- |
| Image it runs | That platform's developer image | The vDevice image |
| Address | The device's address on the network | The virtual machine's address |
| Everything else in this guide | The same | The same |

In the commands below, `<target>` is that address. Nothing else in a command depends on which target it is.

### What the target must provide

A product's root file system is read-only, so a package cannot be installed on it as it ships. A target used for development provides the following.

![A target you can write to, and put back](images/brick-model/p50-writable-target.png)

| The target provides | What it is for |
| --- | --- |
| A writable file system | Packages are installed on it, and files are changed on it, as on any Linux box |
| A way to reset it | One step puts the target back to the released image, without writing the image to the device again |
| overlayfs, for the files that need it | A writable layer is laid over read-only files. The files underneath are untouched, and removing the layer puts them back |
| An NFS mount, where it suits | The target mounts the folders being worked on from the build host over the network. A build is on the target as soon as it is written |

Both ways of installing in section 4 need the writable file system. This is a requirement on every target a developer uses: real platforms and the vDevice alike. A developer image provides it; the image that ships to customers does not.

## 1. Build your bricks

This is a local build, on your build host. A change may be to one brick, or to several bricks together. Either is fine, and the bricks may be in different layers.

![One brick, several, or a column](images/brick-model/p47-what-you-change.png)

| What you change | Example | What differs |
| --- | --- | --- |
| One brick | A fix inside one component | Nothing: this is the simplest case |
| Several bricks in one layer | Two middleware components that change together | Build and install each. Test each in its own jig, then together (L4). If they only work at matching versions they are a **group**: see below |
| Bricks across layers | A feature through the vendor, middleware and application layers: a column | Build and install each. Test each in its own jig, then the column from the top |

The rest of this guide says "the brick". With several, do each step for each brick. They stay separate bricks: each has its own tests, its own version and its own release.

### How your bricks are assembled

A developer does by hand, for a few bricks, what the Brick Model does for a product. The same three steps apply, and the same words ([The Brick Model](brick_model.md), sections 2 to 4).

![A group: bricks at their own versions, released as one unit](images/brick-model/p7-group.png)

| In the Brick Model | What it is | What you do as a developer |
| --- | --- | --- |
| A **group** | A versioned list of bricks that only work at matching versions, always picked together. It is not a new binary: each brick stays its own package | Change, build, install and test the bricks of a group together, never one without the others |
| A **pick list** | The exact version of every brick and group in a wall. The Layer Release Manager builds the wall from it | The released wall's pick list is your baseline. Your change list is what differs from it |
| **Image assembly** | The Release Manager packs one finished wall for each layer into an image. Nothing is rebuilt | Not your job. You start from an assembled image and install your changed bricks on it |

A group is an opkg package with no files in it. Its control file is the list: it depends on each brick at an exact version, so installing the group installs those bricks and no others.

```
Package: av-group
Version: 12.0.0-r0
Architecture: armv7at2hf-neon
Depends: videodecoder (= 5.0.0-r0), audiodecoder (= 4.0.0-r0), avclock (= 5.0.0-r0)
Description: The AV bricks at the versions released together
```

A brick in a group can still be built, tested in its jig and installed on its own. The group only records which versions were proved together.

On a target, an installed group holds its bricks at those exact versions. A rebuilt brick has a new package revision (step 1), so it no longer meets the group's dependency, and opkg refuses to install it while the group is installed; `--force-reinstall` does not change that. On a developer target, either remove the group package first (`opkg remove av-group` removes only the list, not the bricks), or install a developer build of the group that names your new revision.

A wall and an image are lists in the same way: a wall names its groups and bricks at exact versions, and an image names one wall for each layer. The only binaries are the bricks, which is why changing a product always comes down to changing a brick ([The Brick Model](brick_model.md#7-bricks-all-the-way-up)).

![Bricks all the way up: an image, a wall and a group are lists](images/brick-model/p46-bricks-all-the-way-up.png)

![Image assembly: the RM chooses one release per layer](images/brick-model/p10-image-assembly.png)

So the target a developer works on is always an assembled image of released walls, plus a change list: the few bricks, or groups, that differ from the pick lists those walls were built from.

![Your target is a released image plus a change list](images/brick-model/p48-change-list.png)

### One clone for each layer

A developer working in more than one layer has a clone of each, side by side.

| Clone | When you need it |
| --- | --- |
| The vendor layer | You are changing vendor bricks |
| The middleware layer | You are changing middleware bricks |
| The application layer | You are changing application bricks |
| The image assembler | Only if an image has to be assembled. In this way of working it should not be: image assembly has already been done, and your changes are installed on its image |

Each layer is built on its own, and what changed is installed on the target.

| Step | Detail |
| --- | --- |
| Build the layer | In its own clone. bitbake writes the packages as part of the build; there is nothing extra to do, provided the build environment is set up correctly |
| Take the change list | The packages that differ from the baseline: the pick list of the released wall you started from |
| Install the change list on the target | Step 4. Only what changed is installed; the rest of the target stays as released |
| Do the same for each layer you changed | The vendor layer, the middleware layer, the application layer |

The build does not yet write the change list for you; until it does, it is the packages of the recipes you changed.

### One brick, step by step

| Step | Detail |
| --- | --- |
| Clone at a tag | `git clone` the brick's repository and check out the released tag you are changing. Never start from an untagged commit |
| Branch | `feature/<issue>-<synopsis>`, from an issue |
| Build | The brick's own build. In a Yocto workspace, point the recipe at your clone first, with `devtool modify -n <recipe> <path to your clone>` or `externalsrc`. The `-n` (`--no-extract`) option uses the clone as it is; without it, `devtool` tries to extract the recipe's source into the folder and refuses one that is not empty. A plain `bitbake <recipe>` builds the source the recipe names, not your clone. Then `bitbake <recipe>`; the packages are written under `tmp/deploy/ipk`, one folder per architecture |
| Package version | Give each rebuild a new, higher package revision, for example by raising `PR` in the recipe. The target treats a package with the installed version as up to date (see step 4) |
| Architectures | Build for the architecture of your target. A released brick is built for 32-bit Arm, 64-bit Arm and x86-64 |

The HAL interface brick in this repository builds on its own. This is host-native development: it needs a toolchain for the build host, and it stages shared libraries and headers, not `.ipk` packages. To get a package for the target, build the brick's Yocto recipe as above.

```
./build_binder.sh
./build_interfaces.sh <component>
```

## 2. Test it in a jig, on the build host

A brick is tested on its own before it goes near a target. Its tests run in a **jig** on the build host: the brick's test bed, which stands in for everything the brick talks to. No target is needed.

![A jig: the brick on its own](images/brick-model/p49-jig.png)

| Step | Detail |
| --- | --- |
| Build the tests with the brick | The brick's tests come from the same source and are built in the same build |
| Run them in the jig | These are the L1 to L3 tests: one component, on its own, with an external stimulus where a test needs one. The suite is built with ut-core, for the build host here and for the target in step 5 |
| Add a test first | For a fault, write the test that fails in the same way before you fix it. For a feature, write the test with it |
| Cover what you added | New functionality and new code paths need tests in the same change. Every test report carries gcov coverage, so code no test reached shows in the report (planned: the pull request check reads it) |
| Upgrade the interface first | If the change needs a new or changed interface, the interface is upgraded to a new version and its tests updated before the code can merge |
| Extend the jig when it cannot show the fault | If the fault needs something the jig lacks, such as a neighbour's behaviour or a timing, add that to the jig, then write the test |

Most of a developer's day is this loop: build, run in the jig, change, build again. It needs no target, no image and no network. Run it on every change, many times a day, and before any commit.

The brick's tests are a package of their own, at the same version as the brick ([Test strategy in the Brick Model](brick_model_test_strategy.md)).

## 3. Take a working stack

A target is needed only once the brick passes in its jig. The aim is a running target that you did not have to build: an image of released walls, started, at an address you can reach.

| Step | A real device | A vDevice |
| --- | --- | --- |
| Get the image | The platform's developer image | The vDevice image |
| Start it | Write the image to the device and start the device | Start the image in a virtual machine |
| Note its address | The device's address on the network | The virtual machine's address |
| Connect | `ssh root@<target>` | `ssh root@<target>` |

Once connected, the target is a Linux box. Everything below is typed on the build host or in that terminal, and is the same for every target.

The intended way for a vDevice is to choose the base kernel image in the editor, which starts it and connects ([Where vDevice runs](brick_model_vdevice.md#3-where-vdevice-runs)):

| Base kernel image | When to use it |
| --- | --- |
| vDevice, for an RDK release picked from a pull-down (default: the current release) | Most work: a released base, the kernel and glibc of that release, to install bricks on |
| An image from your build folder | When the change is to the image itself |

That choice, and taking a finished image from a shelf, are planned. Today an image is built from its manifest. For the vDevice:

| Step | Command |
| --- | --- |
| Fetch the layers at their pinned versions | `repo init -b develop -m vdevice.xml -u <vDevice manifest repository>` then `repo sync` |
| Set up the build | `MACHINE=vdevice_x86-64 source scripts/setup-environment` |
| Build the image | `bitbake vdevice-vendor-image` |
| Start it | Start the image in QEMU, as the manifest's README describes |

A vDevice started on your own machine with a forwarded SSH port is reached at `127.0.0.1` on that port: add `-p <port>` to `ssh` and `-P <port>` to `scp`.

## 4. Install it on the target

![Your changed brick, on to the target](images/brick-model/p44-developer-install.png)

Packages are not required. A developer may install packages, or copy the built files to their place on the target. bitbake builds the packages anyway, so they cost nothing to use.

| Way | Typed on | What happens |
| --- | --- | --- |
| Pull | The target | The target installs packages from your feed |
| Push | The build host | The build host copies packages to the target and installs them |
| Copy files | The build host | The built files are copied to their place on the target. No package is used |

Use whichever suits the change. All three need the writable file system described above.

### Pull: the target installs from your feed

| Step | Where | Command |
| --- | --- | --- |
| Index the package folders | Build host | A Yocto build: `bitbake package-index`. It writes a `Packages.gz` in each architecture folder under `tmp/deploy/ipk`. Elsewhere, run `opkg-make-index . > Packages && gzip -kf Packages` in each folder |
| Serve the feed | Build host | `python3 -m http.server 8000`, run in `tmp/deploy/ipk` (the folder that holds the architecture folders) |
| Point the target at it, once | Target | One line for each architecture folder the target needs, in `/etc/opkg/developer.conf`: `src/gz developer-<arch> http://<build host>:8000/<arch>` |
| Install | Target | `opkg update && opkg install --force-reinstall <package>` |

| Build host | Address to give the target |
| --- | --- |
| A network machine | That machine's address |
| A virtual machine | That machine's address |
| A local machine | That machine's address on the network the target is on |
| The machine a vDevice runs on | The gateway address of the virtual machine's network. With QEMU user networking it ends in `.2`, for example `10.0.2.2` |

### Push: the build host installs on the target

| Step | Command, on the build host |
| --- | --- |
| Copy the package | `scp <package>.ipk root@<target>:/tmp/` |
| Install it | `ssh root@<target> opkg install --force-reinstall /tmp/<package>.ipk` |

`--force-reinstall` is needed because a package with the installed version counts as up to date, and a plain install leaves the old files in place. It installs exactly the file or feed package you name. A new package revision (step 1) also makes it clear which build is on the target. A single sync command that copies everything a build needs and installs it is planned.

### Copy files: no package

| Step | Command, on the build host |
| --- | --- |
| Copy a built file to its place | `scp <built file> root@<target>:<its installed path>` |

Stop every process that uses the file before you copy it, and start them again afterwards. Linux refuses to overwrite a running program ("Text file busy"), and overwriting a library that is in use can crash what has it loaded. Alternatively copy it beside the original and `mv` it into place: running processes keep the old file until they restart.

This is the quickest way to try a change to one program or library. opkg does not know about a file copied this way, so the target still reports the released version. Resetting the file system puts the released file back.

### Making the target run it

Installing a package does not change what is already running. What is installed is your changed brick, not an image: the rest of the stack stays as released, and only what uses the brick is started again.

A reboot is not normally needed. What to do depends on what you changed and what you want to test.

![Use the smallest restart that loads the change](images/brick-model/p51-smallest-restart.png)

| What you do | When | Status |
| --- | --- | --- |
| Stop the application or service and start it again | Most changes: the brick is used by one program | Works today |
| Close the running system, the middleware and applications, and open a new one | The brick is used by several programs, or you want a clean start | Works today |
| Reboot the target with your changed bricks still installed | Optional: the change is loaded at start-up, or you want to test from power-on | Depends on the image. Changes survive a reboot only if the overlayfs upper directory is on persistent storage and the image mounts it again at start-up; with a RAM-backed upper directory they are lost. A developer image is to provide this |

Use the smallest restart that is certain to load the change.

### Putting the target back

Reset the file system, remove the overlayfs layer, or reinstall the released version of the brick. A target that holds a changed brick of yours is not a released stack. Results for an individual brick can still be reused: when the package you tested has the same hash as the one the brick gate would test, your run can stand in for the gate's ([Test strategy](brick_model_test_strategy.md)). Results for the stack as a whole cannot: they never replace the test of the image the Release Manager assembles.

## 5. Test it on the target

The suites that ran in the jig run again on the target, and then the brick is tested with more and more around it. Each rung assumes the one before it passed. The first four rungs are the developer's; the fifth is not.

Rungs 1 to 4, L1 to L4, are run by the developer, many times, before any commit. They do not wait for a pull request or a gate.

![The test ladder: more around the brick at every rung](images/brick-model/p52-test-ladder.png)

| Rung | Level | Where | What it shows |
| --- | --- | --- | --- |
| 1 | L1 to L3 | The jig, on the build host (step 2) | The brick works on its own |
| 2 | L1 to L3 | The jig, on the target, with the brick isolated | The same suite gives the same result on the target. It may test more here: what only a target can show. The brick can be thrashed as hard as its requirements ask, with nothing else in the way |
| 3 | L4 | The target, with the components the brick works with | The group works together |
| 4 | L4 | The target, with the whole layer | The layer works: interoperation, performance, memory and the worst case |
| 5 | L5 | An assembled image, at integration test, run by the Layer Release Manager | The end-to-end suite passes: the product does what its user expects |

The jig rungs are the standard way to work. Nothing forces them on a developer, but putting a changed brick straight into a full stack without either is a waste of your time: a fault there is far harder to find, and the brick cannot be driven to its limits with a stack around it.

| When | What you run |
| --- | --- |
| On every change | The jig on the build host (rung 1) |
| When the change builds and passes there | The jig on the target (rung 2) |
| Before any commit | Rungs 1 to 4: every L1 to L4 suite the change can affect |
| After the commit, at integration test | Rung 5, the end-to-end suite. Run by the Layer Release Manager, not the developer |

The gates run the same suites again after the commit. A gate confirms what the developer has already seen pass; it is not where a fault should first be found.

A failure on any rung goes back to the jig. Reproduce it as a brick test before fixing it, so that it is checked for ever.

The testing suites of a layer are not built by the developer. They are released as prebuilt binaries and installed on the target like any other brick. The code of a suite is the same on every platform; what differs for each platform is its configuration. This is how the VTS works, and other testing suites can follow the same model.

A brick's own tests are built with the brick, from the same source. Released test packages are not yet published to a shared feed; until they are, install them from your own feed.

### Engineering testing suites

L1 to L4 are engineering testing suites. They are code testing code.

| | Engineering testing suites |
| --- | --- |
| Levels | L1 to L4 |
| Written and controlled by | The engineers who write the components and test the layers |
| What sets their requirements | How each interface is to be tested |
| Test framework | [ut-core](https://github.com/rdkcentral/ut-core) (GitHub `rdkcentral/ut-core`): the suite is built with it and runs on the build host or on the target, a vDevice or any other. It supports tests in C, on CUnit, and in C++, on GoogleTest with GoogleMock |
| Host control, where a test needs it | [python_raft](https://github.com/rdkcentral/python_raft) (GitHub `rdkcentral/python_raft`): it drives the target from the host, with consoles, power and remote control |

ut-core and python_raft are optional: a suite may be written without them. A suite that uses them gains two things. Whether the target is a vDevice or a real device is transparent to the caller, and the framework on the target is the same on both.

### L5 is run at image assembly

L5 is all about image assembly. It tests the end-to-end experience: the product as its user sees it. That is outside the normal developer path and outside what an engineer needs to test for a component. The Layer Release Manager runs it at the wall gate's integration test, and has to run it then, whatever a developer ran before.

| | Why L5 belongs at image assembly |
| --- | --- |
| The image is not yours to choose | The Layer Release Manager chooses which bricks and which dependencies a wall consumes. The stack on your target may not be the one that is assembled |
| Your brick may wait | A brick may be released months before a wall picks it. What it was tested with has moved on by then |
| The dependency checks are done again | Because of both, the Layer Release Manager checks the brick's dependencies again when it is picked, against what the wall holds at that time |
| The result belongs to the image | An L5 pass says an assembled image works. It is only true of the image it was run on |

A developer can still run the end-to-end suite on a full stack. It is optional, and it never stands in for the Layer Release Manager's run at integration test.

## 6. Release it

![Your changed brick never ships; a released brick does](images/brick-model/p53-release-path.png)

| Step | Who | Done when |
| --- | --- | --- |
| Commit, once L1 to L4 pass for you on the lead platform | You | The commit holds tested work |
| Open a pull request from your branch, with its test record | You | Reviewed and merged. Planned: a required check rejects a pull request whose test record is missing, stale or failing, or whose new code no test reached |
| Tag the source | The brick's team | The tag exists |
| Build the brick and its tests from that tag, for each architecture | The team's release job | One brick package and one test package per architecture |
| Pass the brick gate | The team's release job | Every brick test passes |
| Store both packages | The team's release job | The brick is in the release feed and its tests in the test feed |

A released brick is never rebuilt. A further change is a new version.

### The test record

*Planned: not built yet.*

![The test record: proof that you ran the tests](images/brick-model/p54-test-record.png)

You have already run the tests, so CI does not run them all again. The test runner writes a **test record** when a run ends: the suites, the results, the gcov coverage, the platform, the time, and the hash of the exact source and packages tested. ut-core writes it for L1 to L3; python_raft collects it where the host drives the run.

| What you do | Why |
| --- | --- |
| Run L1 to L4 from a clean tree, with everything committed | The record names the tree it tested; the runner refuses uncommitted changes |
| Run them again after any further change | A changed tree makes the record stale |
| Push the record with the pull request | The check reads it. It builds nothing |

A small random share of pull requests is run again in full, to show that records can be trusted. What runs again later, and what never does, is in [Test strategy in the Brick Model](brick_model_test_strategy.md#what-runs-again-and-what-does-not).

There is no shared store yet: the address of the release feed is not set. Until it is, a release ends at the tag.

## 7. Ask for it to be picked

A new brick version reaches a product only when a wall picks it. Tell the Layer Release Manager the brick, its new version and what changed. The wall's pick list names the version, the wall passes its gate, and the wall goes on the shelf.

![Layer release: the LRM turns a pick list into a tested wall](images/brick-model/p3-consumption.png)

## What your changed brick is for

| | Your changed brick | A released brick |
| --- | --- | --- |
| Built by | You, as a local build on your build host | The team's release job, from a tag |
| Gate result | None | Passed the brick gate |
| May be installed on | Your own target | Any target |
| May be picked into a wall | Never | Yes |
