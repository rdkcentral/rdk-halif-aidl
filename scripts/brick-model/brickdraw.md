<!--
  Copyright 2026 RDK Management
  Licensed under the Apache License, Version 2.0
  SPDX-License-Identifier: Apache-2.0
-->

# brickdraw.py: Brick Model pictures from YAML

```bash
python3 scripts/brick-model/brickdraw.py <pictures.yaml> docs/whitepapers/images/brick-model --png
```

Writes `<name>.svg` and, with `--png`, `<name>.png` at 2000 px wide (needs `rsvg-convert` and PyYAML). The bricks, panels, badges and colours come from the `p*.py` scripts beside it, so new pictures match the whitepapers'. Run it from the repository root; the pictures go beside the whitepapers' and are mirrored to the wiki with them.

## A picture

```yaml
pictures:
  - name: p61-big-picture          # file name, no extension
    title: "The big picture"       # 52 px heading
    subtitle: "One line under it"
    flow: true                     # arrows between panels (default true)
    widths: [1.35, 1, 1, 1, 1]     # relative panel widths (default equal)
    footer: "Bold line under the panels"   # optional
    panels:
      - head: Who runs it          # panel heading, beside its number
        fill: pale                 # pale, lilac, cream, blue or white
        badge: purple              # number colour: purple, gold, green, blue, red
        number: 1                  # default: its position
        tick: true                 # green tick, top right
        planned: true              # dashed outline
        show: [ ... ]              # things, stacked and centred
        caption: {head: "Anyone", lines: ["the same way", "every time"]}
```

## Things in a panel

| kind | Keys | Draws |
|---|---|---|
| `brick` | `label`, `colour`, `plate` (lift of a purple test plate), `size` | One 6 × 2 brick |
| `bricks` | `row: [{label, colour}, ...]`, `size` | Bricks side by side |
| `plate` | `opacity`, `size` | A purple test plate on its own |
| `stack` | `walls: [[colour, label], ...]` bottom up, `hot: [[wall, course, place], ...]` yellow bricks, `lid` (plate colour), `size` | Walls on a baseplate |
| `sheet` | `head`, `rows: [[left, right], ...]`, `colour`, `width` | A record card |
| `box` | `lines` (first is the name), `colour`, `width`, `height`, `planned` | A tool or service, not a brick |
| `people` | `who: [{name, note, colour, planned}, ...]` | People with a line each |
| `text` | `lines`, `font`, `colour`, `weight` | Centred lines |
| `gap` | `height` | Space |

Brick colours: green, blue, red, grey, orange, teal, purple, yellow, tan. Text in the YAML is escaped, so `<` and `&` are safe.
