# fxgraph: node-graph effects for BYOND

Build effects like the ported lava and pool water (flowing layers, masks cut from moving heat maps, light webs, glints,
heat haze) as a node graph, look at them in a preview, and export DM code plus a `.dmi` for HippieStation or Paradise.
It knows the BYOND traps those effects hit, so the code it writes doesn't have to rediscover them.

```
cd tools/fxgraph
python -m fxgraph edit demos/plasma_pool.fxg.json      # the node editor
python -m fxgraph preview demos/void_floor.fxg.json --gif
python -m fxgraph check demos/toxic_sludge.fxg.json
python -m fxgraph export demos/*.fxg.json --root ../.. --target hippie --dme
python -m fxgraph nodes                                # every node and setting
python -m pytest tests                                 # about two minutes
```

Needs Python 3.10+, numpy, Pillow (and tkinter for the editor, which comes with Python on Windows).

## How a graph works

Three kinds of value run along the links (port colours in the editor):

| kind | colour | what it is | runtime cost |
|---|---|---|---|
| `tex` | blue | a picture baked into the `.dmi`: animated or still, repeating every `period` tiles | none |
| `layer` | violet | a plane on the player's screen drawing a texture over every tile of the effect, with BYOND filters | a full screen pass each frame, plus one per filter |
| `effect` | orange | the finished turf | |

**Texture nodes** (baked offline): Noise (fbm, ridged, cells; scrolls or wobbles), Caustics (a web of light lines),
FlowMap (curl-noise displacement map), Glints, Bubbles, Scanlines, Grid, Solid, Sprite (any state of an existing `.dmi`),
ColorRamp, Mix (mix/add/multiply/screen/max/min/difference, with an optional factor texture), Levels, Blur.

**Layer nodes** (runtime): Layer (blend normal/add/multiply/subtract, alpha, hidden), Flow (two flow maps a quarter wave
apart, the lava's swirl), Mask (shows a layer where a texture is bright or dark, cut on its own hidden plane, optionally
flowing with the layer), Displace (bend by a map, steady or pulsing), Bloom, BlurLayer, Wave, Tint.

**Output**: the turf type, its name, emissive glow colour, its light, a soft rim where it meets other turfs, and the
lowest graphics setting that gets the movement (Hippie).

Settings per graph: `period` (tiles before the textures repeat), `frames` and `frame_delay` (an animated texture's loop),
`target` (hippie or paradise), and the preview's shape, ambient light and floor colour.

## What the export writes

`python -m fxgraph export a.fxg.json b.fxg.json --root <checkout> --target hippie|paradise [--dme]`

- `<code dir>/_fx_common.dm`: what all effects share (the plane master hook, kept render-source names).
- `<code dir>/fx_<name>.dm` for each graph: plane defines, the turf, its overlays, one plane master type per plane and the
  filters for each, the hidden screen objects for animated textures, and the code that puts the planes on screen only for
  players near the effect.
- `<icon dir>/fx_<name>.dmi`: every texture cut into its `period x period` pieces, the rim pieces, and a `map` state for map
  editors.

Hippie: code in `hippiestation/code/modules/fx`, icons in `hippiestation/icons/effects/fx`, turfs `/turf/open/fx/<name>`.
Paradise: `code/modules/fx`, `icons/effects/fx`, `/turf/simulated/floor/fx/<name>`, filters through `add_filter()`.
Planes are numbered across every graph exported together, so export all your effects in one command. Hidden planes go
from -300 up (never drawn, so anywhere). Drawn planes are the scarce part. On Hippie they must sit between lighting v2's dark
fill (plane -50, a full-screen plane that covers anything under it) and the floor (-2), in the 23 numbers nothing else there
uses (the pool's and fires' hidden planes were moved out to -400..-386 to make room). A layer with no filters of its own
doesn't take a plane: it's drawn as an overlay on the plane under it when that one has no filters either. `check` and the
editor's status bar show how many planes an effect takes. The four demos take 19 of the 23 together. On Paradise they go
from -89 up. Exported demos compile on Paradise (BYOND 516.1666; it refuses newer), not yet run there.

The generated code handles, so you don't have to:
- one plane master type per plane (a shared parent type becomes one more plane master: the hud makes every subtype);
- planes only on the screen of players near the effect (16-tile chunks), since each is a full screen pass even when empty;
- flows found by render source to animate them, not by their place in the filter list;
- render-source names kept alive (BYOND 516 drops a mutable appearance's render_source text: `tools/byond_reports/ma_render_source`);
- animated textures drawn once per player and copied to every tile, so tiles stay in step;
- displace filters put on again two seconds after the planes come on screen (they can come up blank);
- masks cut on their own hidden plane (a threshold on the layer itself would change its colours);
- emissive glow in the effect's own colour (Hippie's lighting v2 spreads the emissive plane's colours: white washes out).

## The preview

`preview.py` draws the plan's planes with numpy the way BYOND composes plane masters and filters: close, not exact
(BYOND's bloom, wave and displace differ a little). The same plan drives the export, so plane order, masks, flows and blend
modes match. Check the real thing in game: `tools/keybind_check/fx_shots.dm` builds a room for each demo and shoots it with
a real client.

## Demos (`demos/`, made by `demos/build_demos.py`, which is also an example of building graphs in Python)

| demo | what it shows | planes / filters |
|---|---|---|
| `plasma_pool` | liquid plasma: a violet body and cyan veins flowing against each other, a light web masked to the bright parts, glints with bloom, emissive, purple light | 10 / 8 |
| `hologram_floor` | hard light: a glowing grid with a wave and bloom, rolling scanlines, a drifting shimmer | 5 / 2 |
| `toxic_sludge` | a slow sludge with a scum crust masked to its coolest parts (the mask flows with it), bubbles popping, not emissive | 9 / 9 |
| `void_floor` | a window onto space: two nebulae (one bent by a pulsing gravity map, one flowing), twinkling stars, bright stars with bloom | 9 / 4 |

## Code map

`fxgraph/nodes.py` node types; `graph.py` graph, links, JSON, checks; `textures.py` bakers; `plan.py` graph to planes and
filters; `preview.py` offline renderer; `export.py` DM and `.dmi` writer; `editor.py` tkinter editor; `__main__.py` command
line. To add a node: register it in `nodes.py`, then a `_<name>` baker in `textures.py` (texture) or a branch in
`plan.build_plan` (layer), and a test.
