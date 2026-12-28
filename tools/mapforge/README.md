# mapforge

Hand-drawn blueprints in, finished map tiles out. The designer draws rooms and furniture as ASCII; mapforge does the
rest the way a careful mapper would, then checks it and draws pictures.

```
python tools/mapforge/mapforge.py build blueprints/hippie_service.py     # build, check, pictures
python tools/mapforge/mapforge.py build <bp> --apply                     # also write into the real map
python tools/mapforge/mapforge.py trace x1 y1 x2 y2 /area/a,/area/b     # skeleton of an existing zone to design over
bash tools/mapforge/run_zone_check.sh <name> x1,y1,x2,y2 [hippiestation] # boot the build headless, check in the engine
```

Output: `data/mapforge/<name>.dmm` (whole-map copy), `data/previews/mapforge/<name>_{before,after,wiring,sheet}.png`.

## Plumbing plans on an existing map (`place_atoms.py`, `plan_overlay.py`)

For pipework too fiddly to route by hand (a new loop on a free piping layer, through walls, with machines in it). A plan
is a Python file of `PLACE`, `REPLACE` and `REMOVE` lists in game coordinates; `plan/heat_pump_plant.py` is one.

```
python tools/mapforge/place_atoms.py plan/x.py [map.dmm] [--apply]     # dry run (or write), then the join check
python tools/mapforge/plan_overlay.py plan/x.py --before old.dmm       # before/after renders, the plan drawn over them
```

`place_atoms.py` writes through `forge/dmm.py`'s `merge_write`, so untouched tiles keep their keys, and runs
`forge/atmos.py`'s join check over the tiles it touched. `plan_overlay.py` colours each of the plan's pipe networks,
numbers its machines with a legend (`LABELS`, `NETWORK_NAMES` and `REGION` in the plan), and writes
`data/previews/mapforge/<plan>_{before,after,plan,sheet}.png`. Pretty renders need `data/mapforge/smoothing.txt`
(`smooth_dump.sh`).

## Generated departments (`forge/proc`, the node graph)

A department can also come from a chain of nodes instead of a drawing. Each node takes the geometry (tiles with
attributes, rooms, placed pieces), changes it and hands it on, and each node's output can be drawn.

```
python tools/mapforge/blueprints/science_v3.py           # run the graph: one picture per node, in data/previews/mapforge/proc/
python tools/mapforge/blueprints/science_v3.py --wedge   # the same graph under other parameters, side by side
python tools/mapforge/mapforge.py build blueprints/science_v3.py   # the real build: pipes, cable, lights, checks, sprites
```

| node | what it does |
| --- | --- |
| outline | reads the footprint from the map: our tiles, the ring that must stay wall, kept tiles, doors leading in, the disposal line |
| slice | cuts the free tiles into rooms with a slicing tree (`X(...)`, `Y(...)`); every cut is a one-tile wall |
| stamp | sets prefab modules whose tiles are fixed against each other (the toxins burn chamber) |
| tidy | drops scraps, fills dents, reports doubled walls and corner-only joins |
| openings | doors, desks and glass by rule on the wall two rooms share (`door(a, b, at=...)`, `glass(a, b)`) |
| fields | per-tile attributes: what backs a tile, door aprons, walking lanes, alcoves, distance to walls |
| furnish | hands each room to its asset (`assets/science.py`) |

Two departments run through it: `blueprints/science_v3.py` (one block, two streets, 25 rooms) and
`blueprints/medbay_v2.py` (six blocks around a kept cryo bay, 11 rooms). What the outline fixes is passed in three
ways: `keep` (sealed and left alone: a chute, a launch run), `gates` (kept tiles people walk through: a neighbour's
door, an open public entrance) and `inside` (kept floor that is part of the department: the cryo bay; rooms open
onto it with no wall). A cut can be open-plan (`X(..., wall=0)`) and a leaf `"-"` belongs to no room.

`forge/proc/solve.py` writes the slicing trees from a room list instead of by hand
(`python tools/mapforge/blueprints/science_v3.py --solve`). Each room states its target area, smallest workable
size, the frontage it needs (street, public hall), the tiles the outline ties it to and the rooms it works with.
The solver assigns rooms to the blocks between the streets and tries every ordering and cut of each block. It
knows nothing about furniture: the rest of the graph judges its plan. The streets themselves are still given.

A room asset is a function of one room. It asks which wall faces which neighbour and where the doors are, then
places kits: authored groups of pieces that only work together (fabricator, belt and pickup tile; R&D console and
its machines), written once in their own frame with the tiles a person stands on. The placer never closes a door,
walls off floor, leaves a piece nobody can reach, makes a diagonal squeeze, furnishes a passage two tiles wide or
less, seats anyone in a doorway or stands a bin on the disposal line. A run of wall kits takes the wall that fits
the most of it.
`forge/proc/emit.py` turns the result into an ordinary blueprint, so everything below still applies.

The v6 station is built this way, one hand-designed department at a time on the bare plan canvas
(`plan/station_plan.py`, `plan/canvas.py`): `blueprints/medical_v6.py`, `science_v6.py` and `security_v6.py`.
Before a department, `python tools/mapforge/studies/dept_rooms.py MetaStation security --render` reads a stock
department room by room: every walled room with its size and contents, every door and the two rooms it joins, and
a picture with room ids in `data/previews/mapforge/study/`. `glass(a, b, along=("y", 88))` keeps a window to the
wall run on one row or column (a corner cell's street side, not its side wall), and `glass(..., shutter="id")`
puts shutters over the panes (brig cells' street windows).

`security_v6.py` is drawn tile by tile instead of sliced: its `DRAWING` is the block in plan coordinates, one
character per tile (`#` wall, a letter per room, `CHARS` names them), so rooms can be L-shaped or stepped. A
`check` node reports any drawn room tile that lands on the outline ring. Two pieces hung on one tile keep their own
walls (a corner tile can carry a cell timer on one wall and a poster on the other), and every build checks that each
timed brig door has its timer on a wall within two tiles.

## Whole stations (`station/`)

`station/v6_station.py` lays the ten hand-drawn v6 departments into one station and adds what they share. That covers:
- maint rooms, solars and docks;
- windows, hall dressing and signs;
- power (grid, engine input, AI sat), air (chambers, mixer, distro, waste filter) and disposals with mail.

How it works, how to check it, and what's open: `station/V6_NOTES.md`.

`station/to_dmm.py` grows a whole station from a seed and a layout and writes a playable map: the .dmm in
`_maps/map_files/Generated/` and its `_maps/<name>.json`. The committed seeds are 1 pinwheel, 2 spine and 3 ring.

```
python tools/mapforge/station/to_dmm.py 2 --layout spine                 # rebuild a committed map
MAPFORGE_OUT=<dir> python tools/mapforge/station/to_dmm.py 2 --layout spine   # trial: the .dmm only, in <dir>
```

The log reports each pass. After the departments are built it runs these:
- **Engine:** MetaStation's supermatter block is copied whole and turned to fit the engine room.
- **Maint:** every run gets exits, and pockets left between rooms become maint rooms or wall.
- **Bathrooms:** toilets and sinks stand on the floor facing out, and each restroom gets a maint door.
- **Hall firelocks:** a full-width line every 7-12 corridor tiles.
- **Maint dressing:** at MetaStation's density.
- **One piece per wall face:** a light, urinal, alarm or sign never shares a bit of wall with another.

Then `forge/function.py` reviews every machine where it stands, and `forge/check.py` runs.

Pictures of a whole station use the game's own sprites:
`forge.render.render(dmm, png, z=1, scale=0.5)`, cropped to the station.

## What the builder does

- **Areas, turfs, windows** from `LAYOUT` + `ROOMS`; `~` keeps the existing tile (shell walls, hall doors, chutes).
- **Furniture** from the legend (global `LEGEND`, overridden per room by `ROOMDEFS[r]["legend"]`). `face="table"`
  turns chairs to their table, `face="open"` turns machines to the room.
- **Doors**: firelocks added where an airlock joins two areas.
- **Wall mounts** with offsets mined from hippiestation.dmm + MetaStation (`forge/kit.py` `MOUNT`): APC (skipped
  when the area already has one in maintenance via `areastring`, Hippie's habit), air alarm, fire alarm beside each
  door, light switch, extinguisher, newscaster, camera in a corner; explicit ones (`mount=[...]`) first.
- **Lights**: greedy cover of the floor from wall faces, tubes ~4.6 tiles reach, small bulbs in small rooms.
- **Atmos**: vents by k-means over each area's floor, scrubbers beside them; pipes routed as a forest: through-lines
  the old zone carried are kept joined, each vent fed from the nearest stub or laid pipe, walls between rooms avoided,
  edges hugged, supply and scrubbers run together. Unused stubs in maintenance are trimmed back to their junction.
- **Cable** the same way from new APCs to the grid; never touches kept cables it shouldn't join.
- **Disposals** in the zone are carried over unchanged (design around the bins).
- **Decals**: `trim="green"` paints tile-corner trim along walls (dir 1=NW, 4=NE, 2=SE, 8=SW quarters).

## Checks (`forge/check.py`, every build)

APC/air alarm/vent/scrubber/light/fire alarm per area; pipes joined to the station, no open ends; APCs cabled;
every floor tile walkable from outside, every machine reachable (diagonals count); no stacked dense objects;
nothing outside the old footprint; unknown types; inventory lost/gained against the old rooms.
`zone_check.dm` repeats the important ones in the running game (mains, lights on, pressure and temperature after
the air settles, vents on a pipenet, open ends, bins on trunks, runtimes).

## Measuring against human maps (`studies/perfect_generation_plan.md`, phase P0)

Every map, human or generated, is read by the same parser, so the numbers compare like with like.

```
python tools/mapforge/forge/parse.py MetaStation            # rooms, halls, doors, hung pieces of one map
python tools/mapforge/forge/fingerprint.py                  # 38 features: human range vs Generated/*.dmm
python tools/mapforge/forge/fingerprint.py --fresh a.dmm b.dmm   # only these trial builds
python tools/mapforge/forge/rules.py                        # the user's rulings, hits per 1000 floor, every map
python tools/mapforge/forge/rules.py --list                 # each ruling in the user's words, what enforces it
python tools/mapforge/forge/rules.py --crops                # crops of each rule's hits, data/previews/mapforge/rules/
python tools/mapforge/forge/gallery.py [--tag before a.dmm]  # department crops in game sprites, per tag
python tools/mapforge/forge/gallery.py --compare before after   # the same crops side by side
```

- `forge/parse.py`: `SemanticMap` (tile classes, glass, rooms as wall-bounded regions of one area, doors and what
  they join, open seams, dense/furniture tiles, wall pieces per face, counts on station floor).
- `forge/fingerprint.py`: station, department, room, fixture, wall and tile features; the 3x3 pattern distance is
  measured against the other human maps (leave one out). `RULED` marks features where a ruling overrides the human
  maps (shown, not counted). Output: `data/mapforge/fingerprint/report.{txt,json}` and
  `data/previews/mapforge/fingerprint/fingerprint.png`.
- `forge/rules.py`: the registry. A new ruling gets an entry the same day (date, the user's words, the rule, a map
  check, what in the builder enforces it).
- `forge/gallery.py`: full renders cached by file hash in `data/mapforge/gallery_cache/` (16 px a tile).
- `forge/space.py` (plan B2): space syntax on the region graph. It measures mean depth, integration, how much the
  halls are the core, intelligibility, depth of rooms from the halls, dead ends, loops and cut nodes, all against
  the human range. Output: `data/mapforge/space/report.txt`. Takes about 11 s.
- `forge/trip_walk.py` (plan C4; was `forge/walk.py` until 2026-11-22, when that name went to the v6 gate's reach and
  walk measures): walks 93 shift trips on every map (commutes, deliveries, patients, arrests, escape),
  shortest 4-way path over walkable tiles. It reports detour, trip length, failures, shortcuts through other
  departments, maintenance walking, 1-wide traffic, hot corridors and blocked airlocks. `--heat` draws traffic
  pictures to `data/previews/mapforge/walk/traffic.png`. Takes about 13 s.
- `forge/review.py` (plan C5): department crops at 32 px a tile with map coordinates and the review rubric, written
  to `data/mapforge/review/<map>/`. Claude reviews them and writes findings that name tiles to `review.md`.
- `forge/blind.py` (plan F1, F2): `build` cuts blind pairs (one human crop, one generated, at room, dept, quarter and
  whole scales) and tag crops. `serve` runs the page on http://localhost:8765 (launch config `mapforge-blind`).
  `score` gives the human-pick rate per scale (pass: 55% or less). Answers and tile tags go to
  `data/mapforge/blind/answers.jsonl`.

### Human corpus and the discriminator (plan A1, A3, C2)

```
python tools/mapforge/forge/corpus_index.py                 # index the cloned maps: data/mapforge/corpus/index.json
python tools/mapforge/forge/tensor.py MetaStation           # one map's semantic tensor and channel sums
python tools/mapforge/forge/disc.py smoke                   # CPU check of the discriminator code
python tools/mapforge/forge/disc.py train --device cuda     # held-out folds, data/mapforge/disc/<run>/report.txt
python tools/mapforge/forge/disc.py heat <run dir> <map>    # heatmaps, data/previews/mapforge/disc/
python tools/mapforge/forge/fixmine.py list                 # tg commits touching station maps, fault classes
python tools/mapforge/forge/fixmine.py diff --n 200         # tile diffs of fixes: data/mapforge/fixes/report.txt
```

- Corpus: sparse, blobless clones of tg, BeeStation, Yogstation, Paradise and Citadel in `data/mapforge/corpus/<src>/`
  (map files only, about 900 MB). `corpus_index.py` reads each station map on its main z-level, drops near-copies
  (70%+ of wall/floor tiles the same at the same coordinates) and maps under 2500 floor tiles, and groups remakes into
  families (50%+ the same). 29 kept, so 38 human maps in all. `parse.humans()` lists them, `parse.load()` reads them.
  With 20+ human maps the judges' human range is the 10th to 90th percentile, not min to max.
- `forge/alias.py`: rewrites later and other codebases' paths to 2020 tg ones (areas under `/area/station/`, the 2021
  department renames, Paradise `/turf/simulated`, `.../directional/<dir>` wall pieces back to pixel offsets).
- `forge/tensor.py`: a map as 19 channels (space, wall, glass, door, floor, dense, furniture, wall pieces per side,
  hall, maint, dept, decal, light, vent, item, area edge) plus the station mask, cached in `data/mapforge/tensors/`.
  Floor and rock outside the station read as space, so a planet or asteroid round a station is not a tell. Bump
  `VERSION` when alias.py or parse.py change what a map reads as.
- `forge/disc.py`: a fully convolutional network scoring 48x48 crops human or generated; its per-tile logits are the
  heatmap. Folds hold out whole families (and generated layouts). Needs more generated maps than the 3 committed:
  pass `--gen <dir>` for extra builds.
- `forge/fixmine.py`: reads tg's history (blobless clone: each map version is fetched on first read). A fix is a
  commit whose title says so, touching 3 station maps or fewer. `diff` compares each tile's whole text before and
  after, so access and dir edits count, and sums what changed: layout, objects, vars, turfs, areas.

### Room by room against the stock look (2026-11-22)

Each tool takes a built map (a path, or a name in `data/mapforge/`) and compares it with Meta, Delta, Omega
(citadel's) and Hippie.

```
python tools/mapforge/forge/room_twin.py data/mapforge/station_v6.dmm [--dept medical] [--area sleeper]
python tools/mapforge/forge/style_bands.py data/mapforge/station_v6.dmm [--dept science]
python tools/mapforge/forge/style_bands.py --show medical/surgery
python tools/mapforge/forge/disc_rooms.py data/mapforge/station_v6.dmm [--run data/mapforge/disc/v6]
```

- `forge/room_stats.py` holds the numbers these tools share, one set per room: size, fill, corners, doors, furniture,
  dense tiles, decals, trim, items, grime, wall pieces per face, glass, lights, and the floor turf mix. It also lists
  the object families in each room. A room's type is its area path, or the path's parent when the stock maps have too
  few rooms of it.
- `forge/room_twin.py` draws each room beside its nearest stock room of the same type on each of the four maps, all
  at one scale. Under each picture are its numbers, red where the room is above its twins and blue where below.
  Output: `data/previews/mapforge/room_twin/<map>/<dept>.png` (worst room first) and `report.md`.
- `forge/style_bands.py` takes, for each room type, the band (min..median..max) of every number over all the stock
  rooms of that type, and checks each room of the map against it. It lists the objects most stock rooms of the type
  have that the room lacks, and the objects none of them have. It opens with the habits: the share of rooms outside
  the band on each number, and the map's median against the stock median. Output: `data/mapforge/style_bands/<map>.md`.
- `forge/size_budget.py` shows where a map spends its floor. It lists rooms bigger than every stock room of their
  type, room types 3+ stock maps have and the map lacks, each department's share against the stock range, and hall
  floor by width. `--picture` draws the hall widths.
- `forge/room_stamp.py` copies a stock room whole, in any of 8 orientations. Pipes, cables and pipe-bound machines
  stay behind; the station's own passes lay them again.
- `station/v6_gate.py` is the v6 build's gate, run on every build by `v6_station.py` (`--no-gate` skips it). It
  checks the map against the stock maps and against the accepted baseline in `data/mapforge/gate_v6.json`, and
  fails the build when a check fails.
- `forge/disc_rooms.py` averages the discriminator's tile logits per room, hall and maint area, using the fold that
  held the map out, on the CPU. It ranks the places that look most generated and draws the worst rooms beside their
  heat. Output: `data/mapforge/disc_rooms/<map>.md` and `data/previews/mapforge/disc_rooms/<map>.png`.

### Generator targets from the whole corpus (`studies/full_generator_plan.md`, 2026-11-22)

Five studies read all 38 human maps (`parse.humans()`, 32 families) and set the full generator's targets. Each
family counts once, and a band is the 10th..90th percentile over families. Each study caches its per-map results
in `data/mapforge/gen_targets/` and writes `<study>.txt` and `<study>_targets.json` there. `--map <dmm>` checks a
build against the bands, and `--fresh` measures again.

```
python tools/mapforge/studies/skeleton_types.py [--picture]   # hall layout: hub / donut / spine / tree / islands
python tools/mapforge/studies/dept_scaling.py                 # floor from crew, department floor from station floor
python tools/mapforge/studies/dept_adjacency.py               # which departments touch, radial place, door fronts
python tools/mapforge/studies/space_sizes.py                  # hall and maint widths, pockets, room sizes and shapes
python tools/mapforge/studies/stamp_supply.py                 # stock rooms to copy per type, look maps vs corpus
```

- `studies/corpus_common.py` holds the parts the studies share: map families, the cache, bands, power fits, and
  `crew()`. `crew()` counts job start landmarks without tg's hangover spawns, which parse.crew counts.
- `skeleton_types.py --picture` draws each map's halls, hall centre line and loop blocks to
  `data/previews/mapforge/gen_targets/skeletons.png`.

### The full generator (`gen/`, plan `studies/full_generator_plan.md`)

```
python tools/mapforge/gen/gate.py --calibrate              # the gate on all 38 human maps (M0's exit test)
python tools/mapforge/gen/gate.py --bands                  # every band and pair rule
python tools/mapforge/gen/gate.py <map.dmm> [--stage blocks|full] [--name N --accept]
python tools/mapforge/gen/build.py --crew 80 --seed 1      # one station: data/mapforge/gen/gen_hub_c80_s1.dmm + .png
python tools/mapforge/gen/build.py --set --sheet           # the regression set (gen/seeds.py) and a contact sheet
```

- `gen/gate.py`: every number of the four corpus studies against its band, plus pair rules and v6_gate's hard
  checks.
  - A band is the corpus families with the most extreme 10% at each end dropped (at least 80% of families inside),
    joined with the four look maps' min..max, so Meta, Delta, Omega and Hippie pass every band.
  - Pairs: "must touch" when 80%+ of families and all four look maps join the pair; "never touch" at 5% or under
    and none of the look maps.
  - RULED checks are the user's rulings, stricter than the stock maps; calibration lists them apart.
  - `--name` keeps a per-build ratchet baseline in `data/mapforge/gen/baseline/`.
- `gen/program.py` (S0): floor from crew, each department's budget from its fit at that floor, held inside the
  gate's share band.
- `gen/blocks.py` (S1 + S2): the hub block plan.
  - Halls: the command core inside a 3-wide hall loop, and 4 spokes.
  - Corners: departments whose radial band reaches 0.2 or less wrap the loop's corners as L blocks.
    `_corner_pick` gives each corner the department whose radial band fits it, but first the permutation that
    loses the fewest must rooms to its corners' size (`_corner_short`, from compose's trial compositions; crew 40
    n19 put service in a corner 15 wide and lost the theatre and janitor's closet).
  - Spokes: the rest line both sides of the spokes, nearest first; arrivals, escape and the AI sit past the spoke
    tips.
  - Test range: a 5x5 at 0.86-0.98 of the radius, as on Meta, Delta, Omega, Hippie and Box.
  - Maint runs are added up to the maint budget.
  - Painted as a .dmm with walls, rough partitions, doors and one area per department.
- `gen/build.py`: tries layouts and nudges its numbers until the gate's block stage passes. Writes the .dmm, a
  .json of every try, and a block picture in `data/previews/mapforge/gen/`.
  - What's left after the tries goes to a seeded local search (`repair`): it swaps slots, moves lobbies, and scales
    quotas, the outpost and the depth, keeping any move that lowers failures plus band distance.
  - `GEN_REPAIR=N` sets that search's budget.
  - `--stage rooms` furnishes the plan (S3) and gates the bands, pairs and M2's hard checks.
  - `GEN_OUT=<dir>` writes a trial build elsewhere.
  - A batch runs `tools/gpu_share.py wait` before each seed, so a Last Light timed run goes first.
- `gen/solve_layout.py` (trial, `GEN_LAYOUT=solver`): department placement by a constraint solver in place of `blocks.py`'s
  slots. Parked 2026-12-27; results, faults found and what to do next in `studies/solver_trial_2026_12_27.md`.
- `gen/stamps.py`: the stock-room library over all 38 maps (`data/mapforge/gen/stamps.json`).
  - A room is copyable when every path resolves here: as it is; renamed (other codebases' air alarm, holopad,
    plants...); dropped (mapping helpers, nav landmarks, loose items a later codebase added); or as its nearest
    known ancestor at least 3 segments deep, never a bare base type.
  - 135 types in 3+ families; 76 of the 78 common types.
- `gen/rooms.py` (S3): fills each department block with copied stock rooms.
  - Room program: the department's common types first, then the same types again into what is left.
  - Packing: skyline-style at the block's free corners, in 8 orientations, tightest fit.
  - Corridors: the department's own corridor area; a piece over 120 tiles becomes walled maint pockets.
  - Atmos: its gas chambers.
  - Doors: a second door for one-door rooms down to the human 40%, and a door cut between atmos and engineering.

### Seeing a build and its passes (2026-12-05)

Findings and the night's fixes: `studies/night_2026_12_05.md`; the research behind them:
`studies/generator_research_2026_12_05.md`.

```
python tools/mapforge/layerview.py <map.dmm> [--snaps data/mapforge/snaps/<build>]   # layer view, pass timeline
GEN_SNAP=data/mapforge/snaps GEN_REUSE=1 python tools/mapforge/gen/build.py --crew 100 --seed 7 --stage full
python tools/mapforge/gen/popgate.py data/mapforge/gen_night/n2/gen_hub_c*_s?.json  # the gate over a set of builds
python tools/mapforge/gen/blockexp.py --set '{"runw": [0.45, 0.0]}'                 # block-stage shape, seconds
python tools/mapforge/gen/learn/patterns.py <map.dmm> --list                          # unseen 2x2/3x3 patterns
python tools/mapforge/gen/learn/fixtures.py <map.dmm> --regions                       # firedoor regions, no boot
bash data/mapforge/gen_night/night_builds.sh <tag>                                    # the 4 bar seeds, then popgate
```

- `layerview.py`: a page per build in `data/previews/mapforge/layerview/<build>/` with switchable layers (sprites,
  pipes, cables, plan, areas, doors, vents and alarms, APCs, disposals, fixtures, steps from the halls, open maint /
  7+ wide halls / dead ends, faults) and hover info. Serve the folder with
  `python -m http.server 8765 --bind 127.0.0.1 --directory data/previews/mapforge/layerview`.
  - `--snaps`: the pass timeline, the map after each pass of the kept round, the tiles each pass changed and the
    faults after it.
- `GEN_SNAP=<dir>`: build.py writes the map after every pass of every round, and `kept.txt` (the round kept).
  `GEN_REUSE=1` builds from the saved `<name>.layout.json` instead of searching the block plan again.
- `gen/popgate.py`: per build must / shape / band / pair counts, PASS at must 0 and soft (shape + band + pair) 7 or
  less (the median human map's count); then each check that fails on 2+ builds and over 1 in 5 of them (the
  generator's bias, not noise).
- `gen/blockexp.py`: rebuilds saved block plans with changed params and prints open maint, the maint width mix and
  7+ wide halls. The later passes change these little, so a block-stage fix mostly holds; confirm with a full build.
- `gen/learn/patterns.py`: tile patterns no human map has, per 1000 station tiles (humans 4.6 to 140, median 13).
- `gen/learn/fixtures.py`: `fire_regions` counts what tg's firedoor test counts (regions firedoors close, and which
  have a fire alarm) from the map file; it matches the boot on f53 exactly. `fire_alarms` hangs one in each region of
  6+ tiles without one; the gate's "fire alarms" check allows stock Hippie's 35% without.
- Zone check (`run_zone_check.sh`, `zone_check.dm`): also runs tg's map tests `firedoor regions` and `powernets`
  (tg master b40eae95, rewritten for the 2020 code), and keeps the compile line in its output. A vent counts as off
  a network only when its line has no pipe and no other machine.

Late passes added that night (all in build.py's full stage, after the last furnishing):

```
python tools/mapforge/gen/landmarks.py <map.dmm> [--place --crew 80 --seed 1 --out <new.dmm>]  # start points
python tools/mapforge/gen/navbeacons.py <map.dmm> [--place --out <new.dmm>]                    # bot beacons
```

- `gen/landmarks.py`: job starts, AI, cyborg, observer, blob/xeno/event/carp spawns (the room copier drops them).
- `gen/navbeacons.py`: MULE delivery stops, a home stop under each mulebot, a patrol loop over the halls (no leg
  over 110 steps, tg's patrol path stops at 120). A department with an access number gets a stock delivery chute
  first: a wall tile of the department turned into flaps + a windoor with the beacon on it (the MULE drives in; 2020
  tg never pushes a closed crate off the beacon, so the crate stays where the beacon is). `_chute` wants the wall
  one thick, hall or maint outside that a cargo-access MULE reaches (`_mule_reach`), the inside tile walked to
  already and bare, nothing hung on that wall, the stop's own rooms (`_owner`) and no hazard room (`NO_CHUTE`).
  Else a hidden beacon beside the department's door nearest its first requests console, then near a crowded door,
  then the nearest hall tile a MULE reaches.
- `walls._cams_off`: `join_corners` moves a security camera off the tile it walls (cameras aren't mounts to
  `mounts.side`).
- `floorplan.plan`: in a narrow block the corridor goes to the side when no strip is deep enough for a cell room.
- `audit.recycler_first`: the slime consoles' monkey recycler moved to a tile of its room that loads before every
  console (rows load from the top; the console links only recyclers that already exist).
- `compose.ANCHORS["cargo"]` includes the QM's office: narrow cargo slots left it out (the slot search now tries
  other depths and widths until it fits). `compose._anchors(dept)` adds every must room of the department's
  program (security's offices and armory, service's theatre and janitor's closet), and `fit()` tries depths 44 and
  52 for them too.
- `floorplan.cap_rooms` never turns a must room that is the only one of its kind into another kind (crew 40 n18:
  Science's server room became a storeroom).
- `walkfix.fix(late=True)` keeps the operating table and linked machines in place (moving the table cut its computer
  link); a machine that moves whole (`function.MOVE_WHOLE`, not `TIED`, not in `LINKS`) may move, and with no free
  spot it is put back, never deleted (`walkfix._late_movable`; the captain's office plugged by its ID console and
  suit storage, crew 40 n17). Portable pumps, scrubbers and canisters move like loose things, unless on a connector
  port (a toxins canister on a door front, crew 40 n20).
- `walkfix.portable_joins` (each walk fix round): loose portables never part a room (stock Meta none, Hippie one
  2-tile nook). The way between the room's pieces over the fewest of them is found and those set aside in the same
  room, where the room comes out in no more pieces (wall-mount tiles allowed). `walkfix.reach` walks every door
  whatever its access, so a split room looks reached: crew 100 n20's toxins mixing half by the experimentation lab
  opened only through the RD's door, and the scientist shut in there ran no experiment.
- `settle.cut_off` refuses a move that leaves floor unreached or the room in more pieces (`settle._pieces`); the
  `density` and `airy` passes use it (crew 40 n20: a counter moved across the kitchen, 0 dishes all shift).
- `doorfix`: a double wall is opened behind a door only into the door's own room, or maint into maint (crew 80 n20:
  a maint hatch opened through into the RD's office, "function: secure rooms").
- `audit.mech_links`: each mech bay console 2 tiles in line from a recharge port (2020 tg links nothing else).
- `walkfix.fix` runs a second time after the last furnishing pass; `walkfix.reach` walks from the largest piece of
  the halls, so a walled-off piece of hall counts as cut off; `walkfix._splits(m, tile)` says whether a dense thing
  there would part a walk (the disposal exit and `_move_dense` avoid such tiles).
- `walkfix.stub_doors`: a 1-wide dead end past 5 tiles gets an airlock at its tip, or is walled back to 5.
- `walls.hollow_mass`: a block of plain wall whose middle is solid 3x3 (stock at most 12 such cells) becomes a
  closet: floor, the area beside it (maint, else the room), a door from `_closet_door` (maint: "Maintenance"
  access 12; a room: its own airlock type and access, named "<room> Storage"), a small light, loot in maint ones.
  Never by the AI, telecomms, armory, supermatter, brig, prison, a shuttle or space (`HOLLOW_NOT`), nor in r-wall.
- `compose.reach_doors(m, log, maint_only=True)`, after hollow_mass: a room the halls reach only through maint
  (and that no stock map reaches so, `floorplan.maint_only_ok`) gets a door from its pocket to floor reached
  without maint.
- `doordb.style(m, seed, log, only={(x, y)})`: the airlocks the late passes added get type, access and name; the
  rest keep theirs (a full restyle turned a plain closet door into an external "Supply Dock Airlock").
- Window spawners are effects, so `kit.dense` misses them: `landmarks._free` and `navbeacons._clear/_mule_reach`
  skip `/obj/effect/spawner/structure` (n8 had 8-13 spawns a build on window tiles, a cargo technician's start
  among them).
- The department corridors' areas (`rooms.CORRIDOR_AREA`) are tg parents; four had no name and showed as "Space"
  (the engineering, service, command and chapel corridors): named in
  `hippiestation/code/game/area/Space_Station_13_areas.dm`.
- `zone_check.dm` says where the mining shuttle docked (its roundstart template; a dock with no shuttle is an
  airlock onto space).
- The telecomms server room keeps one door, from its control room, as on stock Hippie and Meta: it is in
  `compose.ONE_DOOR_ROOMS` (`second_doors` had given it a no-access maintenance door onto fore maint), and
  `walkfix.fix` and `compose.reach_doors` never cut into `/area/tcommsat` (`walkfix.SEALED`, which also holds the
  AI satellite for the walk fix). Its 80 K air let out tripped the Fore Primary Hallway's fire alarm at 252 K; the
  firelocks shut cargo and medical in and the MULE found no route (Bot Shift n8, n9). The game log now says what
  air tripped a fire alarm ("tripped by the air").
- `compose.BEHIND` (room -> host): the server room is composed onto its control room's wall, its one door into it
  (`Comp.host_walls`, `attach(walls=...)`); the host is placed whatever the program drew, and placed again
  elsewhere (up to 4 tries, `Comp.snapshot/restore`) when nothing fits behind it; when the server fits nowhere with
  the host standing, the host gives way and comes back after it. `compose()` picks among its stem variants by the
  must rooms kept first, then rooms behind their host, then floor. Before, its door opened into the
  AI's corridor on every build (crew 40 n17: the 80 K air reached the Starboard Primary Hallway once a bot bolted
  the MiniSat door open).
- Reach (`forge/function.py`): a piece is reached from a tile beside it that someone walks to (`reached`: from a
  primary hall or any airlock), or from a diagonal one when the corner between lets a hand across (tg's
  ClickCross: only tables, racks, morgue trays and sandbags; a hydroponics tray stops a hand). `review()` reports
  "hand"; `fix()` turns the piece, moves what stands on its side to a wall spot (`SHIFT_ASIDE`; closets carry their
  contents; a droppable thing is dropped when there's no spot) or moves the piece whole (`MOVE_WHOLE`); a droppable
  piece nobody can reach and nothing frees is taken out. Droppable (`droppable` in `fix()`): `DROP_ASIDE`, a
  CondiMaster outside the kitchen, a tray while its room keeps more than 8. `audit.reach_pieces`, after `strip_density_hints`, runs it once more after the late
  passes. Gate check "function: in reach" (`audit.out_of_reach`, `REACH_SPARE` 2): more than 2 such pieces outside
  maint fail the build (stock Meta 1, Hippie 0 outside its maint bar).
- `essentials.apply` never takes gas chamber floors or airless floor for a room's work piece (an atmos suit
  storage in the air tank, 3 of 4 n17 builds). To fit a work piece it may take out tables, racks, chairs and filing
  cabinets (`OPT_FURNITURE`), never machines or closets (crew 40 n20: no R&D server in a 3 x 3 server room).
- `net._engine` takes the best engine site that leaves the arrivals dock room (`net.arrivals_fits`, a dry run of
  `to_dmm.side_dock` on a shadow map; `ENGINE_ARR_TRIES` 60): crew 40 n20's supermatter annex took the arrivals
  shuttle's only hull stretch ("function: docks on the map").
- `doordb.style`: a door from the halls or maint into a room every stock map locks (`doordb.LOCKED`: telecomms,
  the AI's, heads' offices, bridge, armory, warden, RD server, teleporter, tech storage, supermatter, gateway)
  keeps that room's learned access (`doordb.locked_access`) when the style picked has none. The late styling also
  takes any airlock still bare (no name, no access). `locked_access` leaves out a room's doors within itself: tech
  storage's are its secure storage's "19;23" (heads and tech storage both), and its maint doors took that, so no
  engineer reached the insulated gloves (crew 100 n20); now "23;30".
- `fn_engineering` tech fix: a tech storage piece that is neither the store (its biggest piece) nor its secure room
  is the store's too: its airlocks onto the engineering hall, engineering, the break room, the halls, maint or
  the store become Tech Storage doors, access 23, never one into the secure room. Crew 100 n23's third piece held
  the store's table with the insulated gloves behind 19;23 doors only (stock: one store at 23, one secure room
  at 19;23). `audit.job_reach` can't see this: it judges tech storage by its learned room door, the secure one.
- Gate check "function: secure rooms" (`audit.open_secure`, kind hard): a `LOCKED` room somebody with only an
  assistant's access walks into from the primary halls fails the build. Stock Meta: none; stock Hippie: its bridge
  meeting room's maintenance door.
- Pass timeline tip: a pass that pads and crops the map (`net.outside`) shifts coordinates between frames, so follow
  a thing by what it touches, not by tile: `snap_doors.py <frames dir> <area>` lists the doors into an area
  frame by frame (it found the server room's maint door at frame 02, `second_doors`).
- `audit.coldroom_door` (after `recycler_first`): a kitchen cold room door onto anything but the kitchen or maint
  moves to the cold room's wall with the kitchen, or is walled up when the kitchen already has one; a kitchen door
  boxed in by furniture is cleared on its kitchen side first. Undone if it would leave cold room tiles unreached.
  The 193 K cold room opened onto the service corridor and tripped the kitchen's and hydroponics' alarms (n9).
- `landmarks._free` skips tiles with a mob on them (a MULE, a pet).
- `net.tune_smes` (end of `net.power`): the charged main SMES output `OUT_PER_APC` (3 kW) for each APC on the
  main grid, raised evenly up to tg's 200 kW each. tg's default is 50 kW an SMES, so supply was 50 kW times
  whatever the layout got: 230 kW against ~335 kW of load on crew 80 n9, where the telecomms APC drained with mains
  on. The boot check now prints each APC's draw and the grid's load and excess.
- `audit.coldroom_air` (after `coldroom_door`): at most `COLD_SHARE` (0.2) of the cold room's and kitchen's floor
  stays cold-room floor (157 mol at 193 K a tile), on the tiles farthest from the cold room's doors; the rest becomes
  plain freezer floor (same icon, room air). Mixed through the open door, the two rooms then stay at 265 K or more,
  over the fire alarm's 260 K cold trip. A cold room as big as its kitchen tripped the Kitchen alarm 20-80 s into
  the n11 shifts and its firelocks shut the botanist out of the bay. Meta: 24 cold tiles beside 54 of kitchen.
- `audit.coldroom_alarm` (after `coldroom_air`): a fire alarm outside the cold room within 2 tiles (king's moves)
  of a cold room door moves to the nearest free wall face of its own firedoor region `COLD_ALARM_GAP` (3) or more
  tiles off, else to a face holding only a sign (the sign taken down). An alarm reads its own tile's air, and the
  cold room's spills over that tile each time the door opens: the Kitchen alarm 1 tile from the door tripped at
  254-255 K in the crew 100 and crew 40 n22 shifts. Stock Meta: 3 tiles.
- `cable_nets.py <map.dmm>`: the cable nets of a finished map as the game links its smart cables (same-layer
  neighbours link, except an SMES's tile and its own terminal's), with each net's SMES, charging SMES and APCs, and
  SPLIT where an SMES/terminal pair parts two nets that both hold APCs. Gate check "function: one grid"
  (`audit.grid_split`, kind hard): 3 or more APCs on a net apart from the main grid fail the build. The grid router
  (`net.power` `cost_grid`) never steps between an SMES and its own terminal: crew 120 n11's grid crossed a
  maintenance SMES that way, and 39 APCs (medical, science, dorms) ran on one solar SMES at 50 kW.
  An SMES terminal an earlier pass wired (the solar rooms') is not a grid target.
- `audit.alarm_types`: a plain air alarm in the telecomms or RD server room, the cold room, the supermatter or the
  burn chamber becomes stock's type there (`airalarm/server`, `/kitchen_cold_room`, `/engine`, `/mixingchamber`).
  A plain one calls the server room's 80 K air danger and bots open doors to "clean" it.
- `audit.space_pockets`: space turf shut in by walls inside a room's own area becomes the room's floor (every n11
  build: a 2-tile nook in the MiniSat storage behind a bare airlock). `POCKET_OK` areas keep theirs, as stock does.
- `audit.cycle_docks`: each arrival, escape and mining dock door becomes stock's cycling pair (inner door two tiles
  in, walled vestibule, cyclelink helpers); wall mounts beside it move along the hull. The arrivals shuttle leaves
  when empty, so a lone door then opens onto space. The log says why a door stays single.
- `net.crop` keeps each docking port's whole rect on the map (the shuttle lands on it; a west-facing escape port at
  the station's west end had its 18-deep rect cut 4 tiles off, and the emergency shuttle never docked: 307 runtimes
  in `ripple_area`, crew 80 n12). Gate check "function: docks on the map" (`audit.dock_off_map`, kind hard).
  "function: one grid" and this one weigh as ESSENTIAL in the build's try choice.
- `fixtures.fire_alarms`: a firedoor region with no free wall face takes a face held only by a sign (logged).
  `audit.sign_twins` (late): the same sign on a touching tile goes (stock Meta, Delta, Hippie: none; builds had 1-4);
  the sign scatter (`to_dmm` signs) skips a sign already hanging within 3 tiles.
- Work kit (`essentials.WORK_KIT`): the R&D server (research points come only from a server; 16 of 53 night builds had
  none) and the lab's 50 metal and 50 glass (the lathe's first sheets; stock 4 of 4) joined it. `essentials.apply(m,
  work_only=True)` runs again after the late passes, and wall pieces (APC, lights, alarms, screens) no longer block
  the floor under them. Gate check "function: work kit" (`audit.work_kit_missing`, kind hard, ESSENTIAL): each
  WORK_KIT piece of each room type on the map.
- `audit.turret_panels` (last late pass, after the nav beacons): one turret panel per area with turrets, as stock Hippie
  and Meta. The MiniSat rooms come from stock Hippie with their wall panels but not its hallway area, so "Chamber
  Hallway Turret Control" named an area the map lacks: a boot runtime ("Bad control_area path", a stack_trace the boot
  check's count missed) on every crew 80 and 100 build since n5. Panels for areas with no turrets and second panels
  come off; an area with turrets and none (the AI upload, every build) gets one by its door, outside it when a wall
  face is free, with stock's name and access. Gate check "function: turret panels" (`audit.turret_panels_bad`, ESSENTIAL).
- Delivery chutes hold the crate on the beacon tile (2020 tg's MULE never steps a crate off), and crates are dense
  even open, so a crate left there stops the next MULE to that beacon ("Unable to reach destination"). The bot crew's
  cargo carries a crate round by hand while the drop is taken (`bot_collabs.dm bot_delivery_drop_taken()`).
- After the turret pass, three more and a last `mounts.fix` (Bot Shift n16, 2026-12-05):
  `audit.fix_foreign_vars` renames or drops later tg's vars on copied rooms (poddoor `id_tag` is 2020's `id`; turret
  panel `check_synth`; a `req_access` list naming an access number this code lacks), gate "function: map vars";
  `audit.unweld_aimless` makes a welded emitter whose beam meets no reflector, field generator or crystal a loose
  spare (crew 120: one in engineering storage aimed through a rack at a fuel tank; an engineer firing the engine's
  emitters set it off), gate "function: emitters aimed"; `audit.strip_density_hints` takes off the `density = 1` that
  `forge/alias.py` adds to imported types as a hint (holopads, wall screens and buttons blocked their tiles, "open"
  shutters blocked doorways), gate "function: density as coded". All three ESSENTIAL; stock Hippie and Meta pass each.
- `mounts.side`: the game hangs an APC by its dir alone (apc.dm New() resets the pixel offset from it), so a plain
  APC's side is its dir (default south), not its offset; `mounts.fix` rehangs it on the side its offset meant when
  that is a wall. APCs on a table tile count too. The renders (dmm-tools) draw by the offset, so only the game showed
  these over the floor.

### Learned departments and the function pass (`gen/learn/`, 2026-11-25..27)

State, open items and every finding: `studies/function_pass_2026_11_26.md` ("Start here" at the top).

```
python tools/mapforge/gen/learn/plancheck.py                  # plan faults over every department, 6 seeds
python tools/mapforge/gen/learn/plancheck.py --dept cargo -v   # one department's frames, its hub figures
python tools/mapforge/gen/learn/variety.py --plans 6           # room sizes and shapes against the stock maps
python tools/mapforge/gen/audit.py <map.dmm> --list            # function audit: doors, kit, reach, wall joins
python tools/mapforge/gen/mounts.py <map.dmm>                  # wall mounts with no wall behind them
python tools/mapforge/gen/roomreview.py <map.dmm> --only quartermaster --out <dir>
bash data/mapforge/gen_learn/chainL.sh gen_hub_c100_s7 genF53_c100_s7   # boot + 30-min Bot Shift + pictures
```

- `gen/learn/floorplan.py`: a department's rooms in strips off its stem; `HUB` (cargo built round its bay at
  the block's far end), `DEEPEN` (planned again deeper when rooms of the program are left out), `reach_rooms`.
- `gen/learn/fn_<dept>.py`: department function passes (specs in `studies/dept_specs/`).
- `gen/net.py`: docks; `supply_dock` stamps Box's dock strip, `strip_fits` is the block-stage check
  "cargo dock strip" (weighs 3 fails in the layout search, `gen/build.py BLOCK_HEAVY`).
- `gen/walls.py`: wall joins (no corner-only joins), stray windows, hull sealing.

### Plan passes that close the discriminator's tells (`station/to_dmm.py`, after `carve_pens`)

- `split_rooms`: rooms of 56+ tiles get a straight partition (glass in most of it, a door in the middle); rooms of
  24+ tiles get a closet or two in a corner. Humans have twice our rooms per area and half our median room size.
  `MAPFORGE_NO_SPLIT=1` skips it.
- `break_walls`: glass strips in straight wall runs, with chances by what the wall parts (room and hall, two rooms,
  room and space, maint and space) taken from the shares on Meta, Delta, Box and Kilo; a hall door into a department
  hall or a big public room may get a second leaf. Closed rooms (vaults, cells, the AI) keep plain walls.
  `MAPFORGE_NO_BREAK=1` skips it.
- `add_doors`: a room with one way in gets a second door, onto a room of its own department first, then a hall,
  then maint; a room with two sometimes gets a third. Brought dead-end rooms from 0.51-0.55 into the human range
  (0.36-0.39). `MAPFORGE_NO_DOORS=1` skips it.
- `trim_maint` (opt-in, `MAPFORGE_TRIM=1`, runs before the others): where a 1-2 wide maint run lies between a room
  and another room, a hall or the hull, the room takes the run over, so maint wraps fewer rooms. Small effect so far
  (maint|room walls -4%): most of the excess comes from `pinwheel.trace_maint` tracing maint round every department.
- `bay_rooms` (after `split_rooms`): a big room with an open middle (floor 3+ tiles from any wall) gets a partition
  down its long axis that you walk round, or wall stubs every third tile off its longest wall, up to three times
  while the middle stays open; `fill_ward` puts a bed in each bay corner of the medbay ward. Open-middle share of room
  floor went 0.171 to 0.137 (humans 0.109). Stamped rooms (`NO_BAYS`) keep their floor. `MAPFORGE_NO_BAYS=1` skips it.
- `python tools/mapforge/forge/disc_ablate.py <run dir> --gen <dir>`: blanks each channel on each fold's held-out
  crops and prints how far the score gap falls. The channel whose loss closes the gap is the tell.

### Rooms that work as rooms (walk of the station, 2026-11-18)

A walk round a generated station asked what a player asks: where do I get treated, is the kitchen behind the bar,
can I use the microwave. Each answer was checked against the stock maps first.

- Suites (`SUITES` in `station/to_dmm.py`): the pieces `split_rooms` cuts off a room take roles by size, in order:
  treatment gets patient rooms, an exam room and recovery; surgery an observation room and a prep room; chemistry
  chemical storage and a pharmacy; virology two isolation cells. Every stock isolation cell is a 2x3 with a bed, so
  virology's closets are cut 2x3, virology takes one partition at most, and after the build a cell keeps one plain
  bed (the furnishing put two roller beds in each).
- Counters (`add_counters`, `COUNTERS`): a table in the wall line between two rooms that work together, on the owner's
  side, with a firedoor and the owner's windoor or shutters. Kitchen to bar (a serving hatch, 2-3 tiles), hydroponics
  to the hall and to the kitchen, chemistry and the warden onto their halls, the HoP's reception window, R&D and
  robotics desks, cargo, atmos and the checkpoints. Counter tiles take no wall mounts. `MAPFORGE_NO_COUNTERS=1` skips
  it. `rooms.edge_kind` reads a poddoor edge as a door, so a template never puts a table in front of the hatch.
- Access text: every `*_txt` var is written quoted. A bare `req_access_txt = 12` made tg's `text2access()` runtime in
  `splittext` and left the door open to anyone.
- Kitchen appliances (`forge/function.py`): a microwave, oven, griddle, fryer or grill needs the tile below it free
  to stand on; a processor, gibber, grinder or chem machine needs a straight side free. One that has neither moves to
  the nearest free table top of its room, else onto a new table against a wall, else goes if another of its kind in
  the room works. A pipe under a table no longer counts as a machine on it. `AREA_CAP` keeps an area to two fryers
  and two microwaves (every stock kitchen has two of each); the furnisher's `CAPPED` stops a fryer cluster being
  picked again.
- Placement: the captain's office links to its bedroom and the bridge, and hydroponics sits near the kitchen
  (`station/program.py`; `grow.py` near weight 0.7). A barber or photo studio counts toward the lounge cap
  (`SIDE_SHARES` in `station/pinwheel.py`), since both are drawn as the lounge area.
