# Whitepaper: vDevice in the Brick Model

*A vendor wall on virtual hardware, with three separate uses.*

*It uses the words of [The Brick Model](brick_model.md): brick, wall, column, gate and shelf.*

## Summary

vDevice is a vendor wall. It is not a way to bring up the middleware wall, and the two are independent.

| Statement | Detail |
| --- | --- |
| Middleware wall bring-up and vDevice are separate things | They meet only when vDevice is used to test a column during the middleware transformation |
| The old middleware wall cannot be run on vDevice and then turned into the new one | vDevice carries no legacy bricks |
| vDevice has three uses | Proving the VTS now, clean columns during transformation, and testing new walls without hardware afterwards |

## 1. What vDevice is

![vDevice is one more vendor wall](images/brick-model/p38-vdevice-vendor-wall.png)

vDevice is a **vendor wall**. It is built from virtual bricks (vComponents) on virtual hardware, and takes the place of the real vendor wall and the chip beneath the HAL.

Driven by a hardware profile, vDevice **emulates a specific platform**. The middleware and application walls need no code changes: as far as they can tell, they are on that real platform.

Only the bottom wall changes. The HAL contract, and every wall above it, stays the same.

## 2. x86 today, ARM as the target

![On ARM, only the vendor wall changes](images/brick-model/p39-vdevice-x86-arm.png)

| Wall | Today (x86) | Target (ARM) |
| --- | --- | --- |
| Application | Rebuilt for x86 from the same source | The same shelved wall a real device uses |
| Middleware | Rebuilt for x86 from the same source | The same shelved wall a real device uses |
| Vendor | vDevice | vDevice, the only wall that changes |

On x86 the Brick Model's build-once rule cannot hold for the walls above, because they are built again for a different architecture. ARM restores it: the middleware and application walls come off the shelf as they are.

## 3. Three uses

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
