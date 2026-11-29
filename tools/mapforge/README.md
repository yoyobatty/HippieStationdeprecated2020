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
