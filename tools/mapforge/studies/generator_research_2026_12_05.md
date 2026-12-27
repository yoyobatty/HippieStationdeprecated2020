# Map generator research, 2026-12-05

What other games, papers and SS13 codebases do that could make the mapforge station generator better, and which tools
would make working on it easier. Written for the full generator in `tools/mapforge/gen/` as it stood after the
2026-11-26 function pass (builds f20-f53).

## The short answer

Ranked by how much each is likely to help for the work it costs:

1. **A layer viewer with a pass-by-pass timeline** (tool, a few hours). One page that stacks the map's layers (floor,
   walls, pipes, cables, disposals, areas, door access, audit findings) with on/off boxes, plus a slider that steps
   through the generator's passes. Our local dmm-tools can already render pipes alone and cables alone. This is the
   thing the user asked for, and it also attacks the main cause of the struggle: a later fix pass quietly breaking an
   earlier one (the plasma dispenser locked behind a blast door, the engine's only door walled up).
2. **An "unseen pattern" check learned from the 38 human maps** (a few hours). Cut every human map into 2x2 and 3x3
   windows of tile kinds (wall, glass, door, floor, space). Any window in a generated map that never occurs in a human
   map is a fault. One general check catches diagonal wall joins, double walls, one-tile slivers and doors into walls,
   which today are separate hand-written rules added one complaint at a time. Later the same table can forbid those
   windows while generating (the way WaveFunctionCollapse and Sturgeon do), so they can't happen at all.
3. **One solver per department instead of a chain of repair passes** (1-2 days for a first department). Put the
   department's rooms into Google OR-Tools CP-SAT (free, Python) as rectangles: inside the outline, no overlap,
   doors only where two rooms share enough wall, sizes inside the human range. Rules that must never break become
   constraints; preferences (rooms that work together sit together, a room near its stock size) become the score.
   This is the published way to do it (Wu et al. 2018) and it removes whole classes of fixer passes.
4. **Split the gate into hard rules and population statistics** (an hour of thought, a day of code). Hard rules hold
   on every map. Shares and ratios only need to hold across many seeds, not inside each map. The FDG 2024 paper
   "You-Only-Randomize-Once" is built on this split. It ends the whack-a-mole where pushing one station-wide share
   into its band pushes another out.
5. **Boot-time map tests from tg, tg's map linter, and Goon-style in-game overlays** (a day). tg has tests for "every
   area gets air from a distribution loop", "no powernet without power", "every firedoor region has a fire alarm",
   and about 50 YAML map lint rules. Hippie has two unit tests. These catch what Bot Shift now finds the slow way.

Items 1, 2 and 5 are tools and checks: cheap, and they help whatever generator design we keep. Item 3 is the
real design change. Item 4 changes what "pass" means.

## Why the generator is hard to push further (from the project notes)

- **Generate, then repair.** A build runs a long chain of passes (compose, walkfix, doorfix, join_corners, reshape,
  absorb_gaps, mend, fn_engineering, trim ...). Each pass fixes something an earlier pass made and can break
  something else. Measured examples: trim removed the engine's plasma tank dispenser; fn_engineering's secure storage
  trapped it behind a blast door; _fix_engine_doors walled the engine's only door once side rooms counted as ways in.
- **Rules added one complaint at a time.** Diagonal wall joins took four complaints in one night and seven different
  fixes (join_corners, absorb_gaps, hull_corners, fill_slivers, blind_windows, fix_diagonals, the audit check).
- **The gate is made of station-wide shares.** The median human map fails 7 of its own checks. Moving one share
  moves others.
- **Too little data for a learned generator.** We have 38 human maps. The deep-learning floor plan models (House-GAN,
  HouseDiffusion) train on RPLAN, about 80,000 apartment plans.
- **Nobody else has shipped this.** The 2026-12-05 SS13 survey found no codebase that builds a whole working station
  from a seed. The closest real game is Shadows of Doubt, and it starts from designer-drawn floor footprints.

The methods below are picked because they answer one of these five.

## Methods worth taking

### Correct by construction instead of repair

The common lesson from the papers and the shipped games: make the faulty thing impossible to express, rather than
detect and repair it afterwards.

- **Slicing and room-boundary walls.** Our own `forge/proc` slicer already works this way: every cut is a one-tile
  wall line, so it can't make double walls or solid chunks. The user called the node-graph Science v3 "brilliant".
  The full generator's learned floorplans don't use it everywhere.
- **Brogue's room accretion.** Rooms are added one at a time, and a room only fits where none of its tiles overlap
  and one of its doors faces the existing dungeon. The map is therefore always connected; no pass has to find and fix
  unreachable rooms. Loops are added afterwards (up to 30 a level), and a lake is kept only if it doesn't cut a path.
  [Brogue generation write-up](https://anderoonies.github.io/2020/03/17/brogue-generation.html),
  [part 2](https://anderoonies.github.io/2020/04/07/brogue-generation-2.html).
- **Constraint solvers.** State the rules; a solver finds a map that meets them all, or says none exists.
  - Smith and Mateas, [Answer Set Programming for PCG](https://course.ccs.neu.edu/cs5150f14/readings/smith_asp4pcg.pdf)
    (2011): write the design space as rules and let the clingo solver generate; output is correct by design.
  - Seth Cooper, [Sturgeon](https://ojs.aaai.org/index.php/AIIDE/article/view/21944) (AIIDE 2022): tile levels
    from constraints learned from example levels (which tile patterns may sit next to which) plus hand-written ones
    such as "the goal is reachable". Open source; runs on PySAT, clingo or SciPy's MILP solver. Later versions add
    graph rewrite rules ([MKIV](https://ojs.aaai.org/index.php/AIIDE/article/view/31862)).
  - Wu, Fan, Liu, Wonka, [MIQP-based layout design for building interiors](https://diglib.eg.org/handle/10.1111/cgf13380)
    (2018): rooms inside a building outline as a mixed-integer program with size, position, adjacency and outline
    constraints; works for offices and supermarkets, not only flats, and is orders of magnitude faster than earlier
    methods. OR-Tools CP-SAT (`AddNoOverlap2D`, interval variables) is a free way to do the same in Python.
  - Maxim Gumin's [MarkovJunior](https://github.com/mxgmn/MarkovJunior): rewrite rules plus constraint propagation,
    with dungeon and building examples. Good for trying maint fill ideas quickly; it is C#, so a prototype tool
    rather than part of the pipeline.

### Rooms from human maps, laid out by a graph

The pattern most shipped games use: hand-made rooms, procedural arrangement.

- **Ma, Vining, Lefebvre, Sheffer, [Game level layout from design specification](https://hal-univ-tlse3.archives-ouvertes.fr/INRIA/hal-00927311)**
  (2014; code: [LevelSyn](https://github.com/chongyangma/LevelSyn)). Input: a graph of which rooms connect and a set
  of room shapes. Precomputed "configuration spaces" give every position where two shapes can touch with a door
  between them; the graph is laid out a piece at a time.
- **Edgar** ([Edgar-DotNet](https://github.com/ondrejnepozitek/edgar-dotnet), Unity and Godot ports) is Ondřej
  Nepožitek's faster version: the graph is cut into chains (each node has at most two neighbours) and each chain is
  placed by simulated annealing ([paper](https://artemis.ms.mff.cuni.cz/main/papers/Fast_Configurable_Tile_Based_Dungeon_Level_Generator.pdf)).
  Its docs recommend fewer than 30 rooms per run, so for us it fits one department at a time. Check its licence
  before porting code; the method itself can be rewritten in Python.
- **Enter the Gungeon** uses pre-authored room graphs ("flows") filled with room templates; the floor plan is made
  separately from each room's contents. [Boris the Brave's study](https://www.boristhebrave.com/2019/07/28/dungeon-generation-in-enter-the-gungeon).
- **Barotrauma outposts** are built from modules. Each module says where others may connect, how many copies an outpost
  may hold, and how common it is; hallway modules fill the gaps; navigation waypoints must line up at every joint.
  The generator's source can be read on GitHub: `Barotrauma/BarotraumaShared/SharedSource/Map/Outposts/OutpostGenerator.cs`
  (Barotrauma's own licence, so ideas only). ([issue 13547](https://github.com/FakeFishGames/Barotrauma/issues/13547)
  points into it; the module settings come from modding discussions.)
- **Space Station 14** has `PrefabDunGen`: a preset is a list of bounding boxes ("room packs"), each filled with room
  prototypes loaded from map files. ([DungeonPresetPrototype](https://spacestation14.com/space-station-14/api/Content.Shared/Content.Shared.Procedural.DungeonPresetPrototype.html),
  [PrefabDunGen](https://spacestation14.com/space-station-14/api/Content.Shared/Content.Shared.Procedural.DungeonGenerators.PrefabDunGen.html).)
- **Cogmind** tunnels corridors, then drops hand-drawn prefabs and "encounters" into finished rooms, mostly after the
  layout phases. ([Map prefabs in depth](https://www.moddb.com/news/map-prefabs-in-depth),
  [map composition](https://www.moddb.com/games/cogmind/news/map-composition).)

For us: the room templates are the rooms of the 38 human maps (we already cut them: `stamp_supply`, `room_stamp`,
`roomdb`). A department becomes a graph (from `dept_adjacency` and the dept specs) laid out with templates whose
doors line up. The rooms then look human because they are human, and only the arrangement is generated. Note the
2026-11-25 ruling: copying whole human departments was rejected. This copies single rooms, arranged anew.

### Department and room placement: what architects and planners use

- **Systematic Layout Planning** (Richard Muther): every pair of departments gets a closeness letter, A (absolutely
  necessary), E, I, O, U (unimportant) or X (keep apart), with a reason (shared staff, material flow, safety). The
  letters become weights and the layout maximises weighted closeness. Our `dept_adjacency` study already measures
  which departments touch on human maps; written as an A-to-X chart it becomes one score term instead of many rules.
  ([Muther relationship diagram procedure](https://richardmuther.com/wp-content/uploads/2014/06/RMA%201111%20Procedure%20for%20Making%20Relationship%20Diagram.pdf),
  [HKUST layout notes](https://ieda.ust.hk/dfaculty/ajay/courses/ieem513/Layout/lecLayout.html).)
- **Merrell, Schkufza, Koltun, [Computer-generated residential building layouts](https://www.cs.princeton.edu/courses/archive/spring11/cos598A/pdfs/Merrell10a.pdf)**
  (2010): a Bayesian network trained on 120 real houses picks the room list and sizes; stochastic optimisation then
  lays them out. Close to our program + layout split, and it worked from a small corpus like ours.
- **Lopes et al., [A constrained growth method for procedural floor plan generation](https://graphics.tudelft.nl/~rafa/myPapers/bidarra.GAMEON10.pdf)**
  (2010): rooms grow from seed cells inside the outline (rectangles, then L-shapes) until they meet; designer
  constraints steer it; reachability and connectivity are part of the method. A simple way to get L-shaped rooms,
  which our variety study says we lack (stock L share 0.04-0.11).
- **Space syntax** measures how deep each room sits from the entrance (steps through other rooms) and how central
  each space is ("integration"). Public rooms are shallow, secure rooms deep. [depthmapX](https://www.ucl.ac.uk/bartlett/architecture/depthmapx-visual-and-spatial-network-analysis-software)
  is the standard open tool (free for academic use; Python scripting). Step depth per room type, measured on the 38
  maps, is a human-likeness check that doesn't depend on station-wide shares. `placestudy.py` already measures depth
  from front doors; this extends it to every room.

### Furniture and fit-out: one score, staged

- **Yu et al., [Make it Home](https://ww3.math.ucla.edu/camreport/cam11-49.pdf)** (2011): one cost function with
  accessibility (room to use each piece), visibility, and clear paths between doors, learned from example rooms and
  minimised by simulated annealing. Without those terms layouts come out "packed and uninhabitable".
- **Infinigen Indoors** ([paper](https://arxiv.org/abs/2406.11824), CVPR 2024): rules written in a small Python
  constraint language, kept apart from the solver; simulated annealing solves floor plans first, then large
  furniture, then small objects; one term is the shortest path to the entrance.

Our kits (`forge/proc/place.py`), `synth` and `settle` are most of this already. The step these papers add is one
annealer over one score per stage, instead of placing and then running fix passes (trim, seat_big, pair_up,
doorfix.pockets).

### Learning from 38 maps without a big dataset

- **Karth and Smith, [Addressing the fundamental tension of PCGML with discriminative learning](https://arxiv.org/abs/1809.04432)**
  (2019): instead of learning to generate (needs lots of data), learn to judge, from positive and negative fragments.
  They train WaveFunctionCollapse on both, and the designer adds negatives by critiquing earlier outputs. Our
  discriminator (`forge/disc.py`) is the judge; the missing step is feeding each complaint back as a negative crop
  and using the judge inside generation, not only after it.
- **Constrained MAP-Elites and expressive range** ([Khalifa et al., Talakat](https://arxiv.org/abs/1806.04718);
  [Alvarez et al., Interactive Constrained MAP-Elites](https://arxiv.org/abs/2003.03377), used for dungeon rooms):
  keep a grid of the best map for each combination of two
  features (say, hall share and department count), so variety is searched for, not hoped for. Expressive range plots
  (two metrics, one dot per seed, human maps as reference dots) show at a glance whether 50 seeds cover what humans
  make or cluster in one corner.
- **[You-Only-Randomize-Once](https://arxiv.org/abs/2409.00837)** (Katz, Bateni, Smith, FDG 2024): hard rules hold on
  every output; statistics such as tile shares are shaped across the population by ordering the solver's choices,
  not enforced on each map. Code: [jediahkatz/you-only-randomize-once](https://github.com/jediahkatz/you-only-randomize-once).
- **Language models as planners**: [Holodeck](https://arxiv.org/abs/2312.09067) (CVPR 2024) has GPT-4 write spatial
  relations between objects ("desk against the wall facing the door") and a solver place them. Human raters preferred
  it to hand-written procedural baselines. For us: Claude writes or checks the per-department room graph and the
  "what is this room for" list (the dept specs are already this); the solver does the placing.

### Circulation: loops, not trees

- **Cyclic generation** (Joris Dormans, Unexplored): every level is built around loops, so there are two ways
  between places; 24 cycle types are rewritten by a graph grammar on a grid of nodes.
  [Boris the Brave on Unexplored](https://www.boristhebrave.com/2021/04/10/dungeon-generation-in-unexplored/),
  [Game Developer article](https://gamedeveloper.com/design/unexplored-s-secret-cyclic-dungeon-generation-).
  Human stations work the same way: a main ring and maint loops, few long dead ends. A loop count and a longest
  dead-end check per map would catch tree-like halls.
- **Shadows of Doubt** draws a hallway from the entrance when it is far from a corner, because "without them you
  tend to generate a bunch of rooms that are only ever accessed via each other".

### SS13 generators

- **Yogstation procedural maint** ([PR 20555](https://github.com/yogstation13/Yogstation/pull/20555), merged
  2024-04-01): marked areas are merged into one block, a Rust function cuts it by binary space partition (BSP) down
  to a minimum size, puts a room in each part, then scatters premade maint-ruin rooms with random placement (which
  ignores the BSP rooms and can overlap them). A whole z-level of it took about 3 minutes and lagged the server. The
  author on a whole station: "god have mercy on you for how much behavior specifying code that will require". Useful
  for us as a maint filler between departments, nothing more.
- **UristMcStation** has WFC "Maintrooms" (Rust DLL); **Goonstation's Probstation** is a fixed shell with random room
  prefabs; **tg** has the modular map loader and random-room templates; **Paradise** has mapmanip. None builds a
  whole station (from the 2026-12-05 Goon tooling survey).

### Shadows of Doubt in more detail (the closest real game)

[DevBlog 13: procedural interiors](https://colepowered.com/shadows-of-doubt-devblog-13-creating-procedural-interiors/),
[DevBlog 17: ventilation shafts](https://colepowered.itch.io/shadows/devlog/98636/shadows-of-doubt-devblog-17-ventilation-shafts).

- The designer draws floor footprints split into "addresses" (an apartment, an office) in their own tool. The
  generator only divides each address into rooms.
- Rooms are placed in order of importance (living room, then bathroom ...). For each room it tries every free spot,
  scores it (floor area, how few corners, windows), and keeps the best.
- Rules on top: which room types may connect (everything to a hallway, kitchen to living room), rooms limited to one
  door (bathroom), which rooms may hold the address's entrance, and a room may take floor from an earlier room with
  too much. That last rule is the "size by need" pass our notes list as not built yet (2026-11-26: bar 37 tiles vs
  stock 121 while the transfer centre had 57 vs 20).
- Air ducts are generated per building after the rooms, choosing gameplay over realism, as our networks pass does.

## Tools

### What we already have

- `forge/render.py`, `gen/pictures.py`: real-sprite renders through SpacemanDMM's dmm-tools.
- `studies/net_view.py`: one picture of supply, scrubbers, cable and disposals over walls and floor.
- `forge/overlay.py`, `plan_overlay.py`: the wiring drawn over a dimmed render.
- `forge/gallery.py`: the same crops of every map, before and after a change.
- `gen/roomreview.py`, `forge/review.py`: one picture and card per room for review.
- `tools/mapviewer/`: zoom, pan and hover any tile in a browser.
- In game: Check Plumbing, Check Power, Test Areas, Camera Range Display (`code/modules/admin/verbs/`).

What's missing: one view where layers switch on and off, and a way to watch the map change pass by pass.

### Our dmm-tools can already split layers

`tools/mapviewer/.cache/dmm-tools.exe list-passes` (suite-1.12, checked 2026-12-05) has `only-pipenet` (atmos pipes
only), `only-powernet` (cables only) and `only-wires-and-pipes`, besides the normal passes. There is no
disposals-only pass; `net_view.py` already draws disposals.

### What others built

- **Goonstation's in-game info overlays** (`code/modules/admin/diagnostics.dm` in the local clone at
  `H:/repos/goonstation-ref`): a debug mode that colours or labels every turf by one property. Among about 60:
  areas, area power, atmos air groups, power networks, power network power, disposal pipes, atmos pipes (by pipe
  network), camera coverage, light switches, navbeacons, blocked directions, temperature, landmarks. This is the
  layer-by-layer view on the live, booted map. Goon code is CC BY-NC-SA and can't be copied into Hippie (AGPL);
  the idea has to be rewritten. Goonhub's web maps only switch between z-levels (checked 2026-12-05).
- **[SS13 WebMap](https://webmap.affectedarc07.co.uk/)** (AffectedArc07; 38 codebases including HippieStation): a
  Leaflet map with a "Base Map" layer and a "Pipenet" checkbox, rendered with dmm-tools.
- **tg's map linter** (`tools/maplint/lints/*.yml` in tg master): YAML rules run on .dmm files, such as two airlocks
  on a tile, stacked grilles, tables, windows or machinery, disposal pipes without trunks, identical pipes or cables
  on a tile, colourless decals, area varedits. Portable (AGPL to AGPL) and cheap to run on every build.
- **tg's map unit tests** (`code/modules/unit_tests/` in tg master), run on the booted map:
  `atmospherics_sanity` (every goal area is reached by a distribution loop), `cable_powernets` (no net without
  cables, nodes or roundstart power), `firedoor_regions` (each region closed by firedoors has a fire alarm),
  `required_map_items`, `mapping_nearstation_test` (things placed in space), `area_contents`, `map_landmarks`.
- **Paradise's per-tile map checks** are AGPL and can be copied as they are.

### Tools to build (in order)

1. **Layer viewer** (`tools/mapforge/layerview.py`, a few hours). For one .dmm: render the base map with dmm-tools,
   pipes with `only-pipenet`, cables with `only-powernet`, and draw our own layers in Python (areas in colour,
   disposals, door access by colour, vents and scrubbers, APC and alarm coverage, audit findings, discriminator heat,
   walking distance from the halls). Write each as a transparent PNG and one HTML page that stacks them with on/off
   boxes and opacity sliders, built on `tools/mapviewer/viewer.html` so hover still names the tile.
2. **Pass timeline** in the same page. `gen/trace.py` already runs the generator pass by pass; save the map after each
   pass, add a slider to step through them and a "changed tiles" highlight between two steps. A fault then shows at
   the pass that made it, which is how `forge/proc`'s per-node drawings already work.
3. **Unseen-pattern table** from the 38 maps, drawn as a layer: red where a generated window never occurs in a human
   map.
4. **Boot checks**: port the tg tests above into the headless boot that `data/mapforge/gen_net/chain.sh` already
   runs, plus a Hippie info-overlay verb (areas, area power, pipe networks, power networks, disposals) for looking at
   a booted map in game.
5. **Expressive range plot**: 50 seeds as dots on two metrics, the human maps as labelled dots.

## Other places to read

- Boris the Brave's blog: [Gungeon](https://www.boristhebrave.com/2019/07/28/dungeon-generation-in-enter-the-gungeon),
  [Binding of Isaac](https://boristhebrave.com/2020/09/12/dungeon-generation-in-binding-of-isaac),
  [Unexplored](https://www.boristhebrave.com/2021/04/10/dungeon-generation-in-unexplored/).
- Bob Nystrom, [Rooms and Mazes](https://journal.stuffwithstuff.com/2014/12/21/rooms-and-mazes) (one of
  MarkovJunior's starting points).
- [Subveillance: procedural generation of building interiors](https://unusual-intersection.itch.io/subveillance/devlog/492733/procedural-generation-of-building-interiors-part-1)
  (six parts; notes that without guards the method makes unusable rooms, such as single deep square rooms).
- [HouseDiffusion](https://arxiv.org/abs/2211.13287) and Graph2Plan: floor plans from a room graph by deep learning.
  Not usable for us (they need RPLAN-size data), but their input, a "bubble diagram" of rooms and doors, is the same
  structure as our department graph.
- [How Townscaper works](https://www.gamedeveloper.com/game-platforms/how-townscaper-works-a-story-four-games-in-the-making)
  (WFC with hand-made pieces; WFC was tried here for floor looks in `forge/look_wfc.py` and paused).
