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

Brick colours: green, blue, red, grey, orange, teal, purple, yellow, tan, gold. Text in the YAML is escaped, so `<` and `&` are safe.

`--only p7-group,p8-reuse` draws just those pictures. `png_width: 1920` on a picture sets its PNG width (default 2000).

## A free-placed picture: `layout: canvas`

The panel layout above stacks things for you. A picture with `layout: canvas` places every item itself, in pixels from the top left, and is drawn in the order listed. The whitepaper pictures in `whitepaper-pictures.yaml` are drawn this way.

```yaml
pictures:
  - name: p7-group
    layout: canvas
    size: [2000, 1072]             # pixels (default 2000 x 1120)
    title: "A group: bricks at their own versions"
    title_size: 48                 # default 52
    subtitle: "One line under it"
    items:
      - {kind: panel, x: 60, y: 192, w: 900, h: 840, fill: pale, head: "av group v12"}
      - kind: iso
        x: 437
        y: 479
        u: 29
        parts:
          - {brick: [0, 0, 0.45, 6, 2, 1], colour: red, label: videodecoder v5, size: 15}
```

A colour is a name or `#rrggbb`. Names are tried in order: the inks (purple, gold, green, blue, red, ink, muted), the fills (pale, lilac, cream, blue, white), then the brick colours (their front face). A `fill` tries the panel fills first, so `fill: blue` is the pale blue panel and `colour: blue` the blue ink.

### Canvas items

| kind | Keys | Draws |
|---|---|---|
| `text` | `x`, `y`, `s` or `lines`, `font` (24), `colour`, `weight`, `style`, `anchor` (start, middle, end), `leading`, `rotate` | Lines of text from (`x`, `y`) |
| `rect` | `x`, `y`, `w`, `h`, `rx` (14), `fill`, `stroke`, `width`, `dash`, `opacity` | A rectangle |
| `panel` | `x`, `y`, `w`, `h`, `fill` (pale), `rx` (28), `pad` (32), `badge`, `badge_colour`, `head`, `head_size`, `head_colour`, `sub` (lines), `sub_size` | A rounded panel with an optional number badge and heading |
| `badge` | `x`, `y`, `n`, `r` (30), `colour` | A numbered circle |
| `line` | `points: [[x, y], ...]`, `colour`, `width` (5), `dash`, `fill`, `arrow`, `arrow_start`, `opacity` | A line through the points, with arrow heads |
| `path` | `d` (SVG path), and the keys of `line` | Any SVG path |
| `circle` | `x`, `y`, `r` (6), `fill`, `stroke`, `width` | A dot or circle |
| `tick`, `cross`, `plus` | `x`, `y`, `r` (17), `colour` | Green tick, red cross, amber plus in a circle |
| `person` | `x`, `y` (head centre), `colour`, `scale` | A person |
| `people` | `n`, `per_row`, `dx` (40), `dy` (70), and the keys of `person` | People in rows |
| `node` | `x`, `y`, `w`, `h`, `rx`, `fill`, `stroke`, `width`, `head`, `head_size` (24), `head_colour`, `sub` (lines), `sub_size` (18) | A box with centred heading and lines |
| `diamond` | `x`, `y` (centre), `w`, `h`, `fill`, `stroke`, `width`, and the text keys of `node` | A decision |
| `legend` | `x`, `y`, `rows: [[colour, text], ...]`, `step` (40), `swatch` (26), `font` (22), `colour` (muted) | Colour swatches with text |
| `magnifier` | `x`, `y`, `scale` | A magnifying glass |
| `iso` | `x`, `y` (origin), `u` (pixels per stud, 26), `opacity`, `parts` | Bricks in the isometric style (below) |
| `group` | `dx`, `dy`, `scale`, `opacity`, `items` | Items moved and scaled: reuse a drawing with a YAML anchor (`&name`, `*name`) |
| `title` | `x`, `y`, `s`, `font`, `sub`, `sub_font` | A heading and the line under it |

### Parts of an `iso` item

In stud units: x runs down to the right, y down to the left, z up. Parts are drawn in order, so list them back to front and bottom up.

| part | Keys | Draws |
|---|---|---|
| `brick: [x, y, z, w, d, h]` | `colour`, `studs` (true), `ghost`, `label`, `size`, `at` (label position), `face` (front, side, top) | A brick; `ghost` draws it dashed and see-through |
| `wall: [x, y, z]` | `colour`, `label`, `size` | A wall of the other pictures' shape |
| `plate: [x, y, z, w, d]` | | A grey baseplate |
| `label` | `at: [x, y, z]`, `size`, `face`, `fill`, `stroke`, `weight`, `style` | Text lying on a brick face |
| `line: [[x, y, z], [x, y, z]]` | `colour`, `width`, `dash` | A line in iso space |
| `dot: [x, y, z]` | `r`, `colour` | A dot |
