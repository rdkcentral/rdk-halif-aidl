# Whitepaper: vDevice in the Brick Model

*A vendor wall on virtual hardware, with three separate uses.*

*It uses the words of [The Brick Model](brick_model.md): brick, wall, column, gate and shelf.*

## Summary

vDevice is a vendor wall. It is not a way to bring up the middleware wall, and the two are independent.

| Statement | Detail |
| --- | --- |
| Middleware wall bring-up and vDevice are separate things | They meet only when vDevice is used to test a column during the middleware transformation |
| The old middleware wall cannot be run on vDevice and then turned into the new one | vDevice carries no legacy bricks |
| vDevice is a Linux box a developer connects to | It runs on x86-64 today; shared ARM servers and Apple silicon are planned |
| vDevice has three uses | Proving the VTS now, clean columns during transformation, and testing new walls without hardware afterwards |

## 1. What vDevice is

![vDevice is one more vendor wall](images/brick-model/p38-vdevice-vendor-wall.png)

vDevice is a **vendor wall**. It is built from virtual bricks (vComponents) on virtual hardware, and takes the place of the real vendor wall and the chip beneath the HAL.

Driven by a hardware profile, vDevice **emulates a specific platform**. The middleware and application walls need no code changes: as far as they can tell, they are on that real platform.

Only the bottom wall changes. The HAL contract, and every wall above it, stays the same.

## 2. x86 is one more architecture

![x86 is one more architecture](images/brick-model/p39-vdevice-architectures.png)

vDevice runs on x86-64. That is not a special case: a brick is built once for each architecture it is needed on, and x86-64 is one of them.

| Architecture | Used by | Where the packages come from |
| --- | --- | --- |
| 32-bit Arm | Real products | The store, built once from the brick's tag |
| 64-bit Arm | Real products | The store, built once from the brick's tag |
| x86-64 | vDevice | The store, built once from the brick's tag |

vDevice works in the same way as every other build. Its middleware and application walls are taken from the store and the shelf at a fixed version; nothing is rebuilt for it. Building every brick for all three architectures also means every brick can be tested on all of them.

A developer may still build for x86-64 locally. As with any local build, it carries no gate result.

## 3. Where vDevice runs

![Where vDevice runs](images/brick-model/p42-vdevice-hosts.png)

vDevice is a Linux box. A developer connects to it, opens a terminal and types commands, as on a real device.

| Host | Architecture | Status | What runs on it |
| --- | --- | --- | --- |
| A developer's x86-64 machine | x86-64 | Today | The x86-64 packages |
| A shared ARM virtual machine server | Arm | Planned | The Arm packages a real device uses. Each developer builds and runs a virtual machine of their own |
| A developer's Apple silicon machine | Arm | Planned | The same Arm packages, in a local virtual machine |

On an ARM host the code under test is the real code: the same packages that go into a product. A local host is faster than a remote one; the way of working is the same on both.

The intended way of working is an editor (VS Code) connected to the vDevice, with a view of the target beside the code, whether the vDevice is local or remote.

![Working on vDevice](images/brick-model/p43-vdevice-workbench.png)

The picture is a mock-up of that way of working, not a tool that exists today.

### Installing your own build

![From your build to the vDevice](images/brick-model/p44-vdevice-dev-feed.png)

A developer clones the code, builds it, and installs the packages on the vDevice. The build host serves its package folder as an opkg feed, and the vDevice is set up once with the address of that feed.

| Build host | Feed address the vDevice is given |
| --- | --- |
| The same machine as the vDevice | The host's address as the virtual machine sees it |
| Another virtual machine | That machine's address |
| Another machine on the network | That machine's address |

The steps are the same for all three. An opkg feed is a folder of packages with an index, served over HTTP, so no special server is needed.

| Step | Where | Command |
| --- | --- | --- |
| 1. Build | Build host | The brick's own build; the packages land in one folder |
| 2. Index the folder | Build host | `opkg-make-index . > Packages && gzip -kf Packages` |
| 3. Serve the folder | Build host | `python3 -m http.server 8000` |
| 4. Point the vDevice at it, once | vDevice | A line in `/etc/opkg/developer.conf`: `src/gz developer http://<build host>:8000` |
| 5. Install | vDevice | `opkg update && opkg install <package>` |

A Yocto build does steps 1 and 2 itself: the packages are under `tmp/deploy/ipk`, and `bitbake package-index` writes the index.

There are two ways to get a build on to the target. Both are needed, and both need a writable root on the target: overlayfs, or an NFS mount.

| Way | Started from | What happens | Status |
| --- | --- | --- | --- |
| Pull | The vDevice | The target installs packages from the developer feed, as above | Standard opkg |
| Push (sync) | The build host | One command copies everything the build needs to the target and installs it. The developer does not open the target first | Planned |

A build of your own carries no gate result. It is for development on a vDevice, and is never picked into a wall. The full procedure is in the [developer guide](brick_model_developer_guide.md).

## 4. Three uses

![One vendor wall, three uses](images/brick-model/p41-vdevice-three-uses.png)

| Use | When | Brick Model check |
| --- | --- | --- |
| VTS validation | Now | Vendor wall gate |
| Clean columns, new bricks only | During transformation (optional) | The column's top-down test |
| Middleware and application wall testing without hardware | After transformation | Middleware and application wall gates, comparison testing |

The three uses are separate. Each is described below.

### Proving the VTS

VTS is run against vDevice, with no middleware, to prove that the suite itself is correct and follows the specifications. A VTS proven this way can gate any vendor wall, on any chip.

vDevice is developed for this reason alone, whatever other work is under way. Work that completes or extends it strengthens every gate that depends on it.

| Gain | Detail |
| --- | --- |
| A stronger VTS | The vendor wall gate becomes more robust |
| Better vendor walls | Every vendor wall delivered passes VTS before it reaches the shelf |
| Cleaner middleware integration | When the middleware wall goes on top, its team deals only with its own faults, not faults from the wall below |
| Separation of concerns | Vendor wall faults are caught at the vendor wall gate, before the middleware meets them |

### Transformation as columns

![Test a column on vDevice, or in the older stack](images/brick-model/p40-vdevice-column.png)

A transformation vertical is a **column**: one feature's bricks swapped across every wall as one unit, and only when that feature has its own top-down test. vDevice supports a clean transformation because it carries no legacy bricks.

| Point | Detail |
| --- | --- |
| New bricks only | Everything on vDevice belongs to the new stack, with no bricks from previous stacks |
| No legacy constraints | New bricks are built and tested against the target architecture only |
| The older stack still works | A column can still be tested within the older stack. vDevice does not replace that path; it gives a clean reference beside it |

The gold column is one feature replaced in every wall at once. Every other brick stays as it is.

### Testing walls without hardware

Once the middleware transformation is complete, vDevice takes a different role: the vendor wall beneath new middleware and application walls.

| Check | How vDevice serves it |
| --- | --- |
| Wall gates | The Brick Model tests each wall alone and on top of the wall below. vDevice can be that wall below, so middleware and application changes are tested without hardware |
| Comparison testing | Before a product takes a new wall, the same tests run on the old wall and the new one. vDevice gives a place to run both, so the difference shows what the upgrade changes |

This use is separate from proving the VTS.

## The words

| Word | Meaning |
| --- | --- |
| vDevice | A vendor wall built from virtual bricks on virtual hardware. It stands in for a real vendor wall and its chip |
| vComponent | A virtual brick of the vDevice vendor wall |
| Hardware profile | The description of a platform that vDevice is given, so that it emulates that platform |
