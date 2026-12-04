# Whitepaper: Test strategy in the Brick Model

*A failure becomes a brick test.*

*An engineering deep dive. It uses the words of [The Brick Model](brick_model.md): brick, group, wall, gate, store and pick list.*

```mermaid
flowchart TD
    found["Failure found at the wall gate or the product gate"]
    owner["Sent to the team that owns the brick"]
    write["Team writes a brick test for the failure"]
    repro{"Does the brick test fail in the same way?"}
    fix["Team fixes the brick"]
    gate["Brick gate: every brick test passes, the new one included"]
    store["New version stamped and put in the store"]
    wall["Pick list names the new version; the wall is tested again"]

    found --> owner --> write --> repro
    repro -- "No" --> write
    repro -- "Yes" --> fix --> gate --> store --> wall
```

## The rule

A failure found above the brick gate is reproduced in the brick's own tests before it is fixed.

| Step | Who | Done when |
| --- | --- | --- |
| 1. Reproduce | The team that owns the brick | A new brick test fails in the same way as the wall or product test |
| 2. Fix | The same team | The new test passes, and every other brick test still passes |
| 3. Release | The same team | A new version is stamped and in the store |
| 4. Confirm | Layer Release Manager | The wall, built from a pick list that names the new version, passes the test that first failed |

The new test stays in the brick's suite. Every later version of the brick is checked for the same fault at the brick gate, before a wall is built.

## What the test proves

| Result | What it shows |
| --- | --- |
| The new test fails before the fix | The team has found the fault, not a symptom of it |
| The new test passes after the fix | The fix works, on the brick alone |
| The wall test passes with the new version | The fault found in the wall was the one fixed in the brick |

## When the brick's tests cannot show the failure

The brick test is rewritten until it fails in the same way. Two cases stop that, and each has its own answer.

| Case | Answer |
| --- | --- |
| The brick's test bed lacks something the wall has, such as a neighbour's behaviour or a timing | The team extends the test bed, then writes the test |
| The fault is in how two bricks work together, and neither is wrong alone | The test is added at the lowest gate that can show it: the group's test, or the wall's |

The gate that gains the test is recorded with the fix.

## What each gate keeps

| Gate | Tests it owns | Gains a test when |
| --- | --- | --- |
| Brick gate | One brick on its own | A failure anywhere above is traced to the brick |
| Wall gate | Bricks and groups working together, and the wall on the wall below it | A fault lies between bricks |
| Product gate | The product as a customer uses it | A fault shows only in the assembled product |
