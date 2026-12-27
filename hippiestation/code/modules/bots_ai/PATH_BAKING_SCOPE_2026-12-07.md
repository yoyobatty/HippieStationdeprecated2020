# Baking more tiles into the station picture: scope (2026-12-07)

Asked: take the idea from tg's navmap PR (tgstation/tgstation#97312, merged 2026-11-15, DLL at CabinetOnFire/navmap-pathfinder)
into Hippie's path engine. That PR stores, on every turf, which ways a mob can step on and off it, and only checks doors
and other "it depends who's asking" things during a search.

## The short answer

- Our path engine already gets most of what tg's PR is after: a strict search averages 0.67 ms, 3.8 times faster than
  the old DM search. tg's screenshot shows one search at 0.46 ms (against 25.5 ms for their old DM search on a
  different route). Both native engines land in about the same half-millisecond range.
- What's left: in a strict search, 68% of the time is DM answering tiles the station picture won't keep (windows,
  tables, machines, doors). Two thirds of those tiles answer by their density and direction alone, the same for every
  bot. Baking those would make strict searches about 1.6 to 1.8 times faster again.
- On the whole server that's small: pathing is about 5% of DM proc time in a Bot Shift today, so baking saves roughly
  1.5 to 2% of it, plus smaller spikes from big failed searches.
- The cost is a day or so of work. The risk is a tile answer going stale when something changes density with no hook
  hearing it, and a check mode catches that before it's turned on.

## What we have today (path engine v3, `bot_path_engine.dm`, `tools/path_engine`)

- The Rust engine runs A*. When it needs a tile it doesn't know, it asks DM in rounds (`path_engine_rounds()`), and DM
  answers with one number per tile: which of the 4 ways onto it are refused, which ways off it are refused, and the
  tile's price for weighted searches.
- The station picture (`station_picture.dm`, `picture.rs`) keeps that answer between searches only for plain floor,
  open space and walls. Anything else (a window, a table, a machine, a door, a seated person, a hazard) is "volatile"
  and asked about every single search.
- So our answer format is already per direction, like tg's. The difference is what gets kept.

## Measured (2026-12-07)

`tools/path_bench/run_path_bench.sh` with the new `EXTRA_PARAMS=census=1` (600 random searches each way on the Hippie
station, every answer checked against `AStar()`: 0 different, 0 runtimes, 118 s):

| | strict (first pass of every route) | permissive (forcing doors, climbing, breaking) |
|---|---|---|
| per search, engine | 670 us | 1,539 us |
| per search, old DM `AStar()` | 2,523 us (3.76x) | 5,274 us (3.43x) |
| inside the Rust library | 106 us | 159 us |
| DM answering tiles | 459 us (68%), 100 tiles at 4.6 us each | 1,228 us (80%), 149 tiles at 8.3 us each |

The 670 us includes the census's own bookkeeping, so the real figure is a little lower. Searches that yielded part
way (181 strict, 299 permissive) aren't in the timings, as in every earlier bench run.

What the tiles DM was asked about hold, by share of asks (strict; permissive is within a point or two):

| on the tile | share | answers by | bakeable |
|---|---|---|---|
| grille (window spawners: grille + full window; some bare space grilles) | 18.5% | density, dir | yes |
| table or rack | 16.0% | density | yes |
| dense machine | 12.8% | density | yes, with hooks |
| airlock | 9.4% | ID, button side, welds, vacuum | no |
| firelock | 9.3% | state | no |
| machine, not dense | 7.3% | density | yes, with hooks |
| locker or crate | 6.6% | density (opens and shuts) | later, with hooks |
| dense structure | 4.7% | density | yes, with hooks |
| shutter or blast door | 4.6% | state, ID | no |
| directional window | 3.8% | density, dir | yes |
| windoor | 1.7% | ID, dir | no |
| other (pools, flaps, hazards, MULEs, seated, fields, first looks) | 5% | | no |

So 66% of strict asks are tiles that hold only things answering by density and direction. (For a table or grille the
caller's pass flags count too. Bots normally have none; dwarfism and angel wings give `PASSTABLE`, and those searches
skip BAKED tiles.)

Live share: the 12 profiled Bot Shifts of 2026-12-05 (`data/logs/shift_batch/fin1205c`, profiler.json) spent 5.2% of
DM proc time on pathing (4.7% to 7.4% per shift), almost all of it `path_engine_rounds()`.

## The design

1. **A new picture kind, BAKED**, which keeps the tile's strict answer (refused ways on and off, plus the price for
   weighted strict searches). `picture.answer()` gets the search's rules: a strict search takes a BAKED answer, a
   permissive one still asks DM. That's because for permissive searches, windows, grilles and tables depend on the bot
   (can it breach, may it climb).
2. **An opt-in type list**, `station_picture_bakeable`: windows, grilles, tables, racks, then anchored machines and
   structures whose density only changes in places we hook. Things not on the list stay volatile, as today. In
   `path_engine_rounds()` a tile is BAKED when every non-inert thing on it is on the list, nothing is seated, it's not
   a hazard, field, pool or deadly floor, and the caller has no pass flags (else the search sets a mode bit and
   ignores BAKED tiles).
3. **Hooks for what can change a baked answer** without the picture hearing it today. Movement on and off a tile,
   creation, deletion, turf changes, shuttles and buckling are already heard. New ones:
   - window `setDir()` (an unanchored window rotated in place)
   - `/obj/structure/do_climb()` (a table goes non-dense for the climb)
   - `/obj/machinery/open_machine()` / `close_machine()` (sleepers, scanners, suit storage and so on)
   - closet `open()` / `close()` (stage C only)
   - `vv_edit_var()` for `density` and `dir` (admin edits)
   - the in-place density writes in code: about 80 in procs and 28 on another atom (fulton, gravity generator parts,
     blob, windoor assembly, mech chassis, infrared beams...). Each one's type either goes on a deny list or gets a
     hook. The opt-in list keeps the deny list short.
4. **Safety net.** `path-picture=check` already compares every picture answer with DM's. It covers BAKED with no extra
   work. Plus a cheap self-heal: when a walk is refused on a tile the picture called open (`on_stuck_timeout()`), that
   tile is marked changed, so a missed hook costs one repath, not a stuck bot.

## Stages

- **A: windows, grilles, tables, racks.** About 38% of strict asks. Their density only changes when they're destroyed,
  which is already heard. Only the `setDir()` and `do_climb()` hooks are needed. Lowest risk.
- **B: anchored dense machines and structures, non-dense machines.** About another 25%. Needs the machine hooks and
  the deny list. Anchored machines can bake for permissive searches too: `bot_movable_obstacle()` (foundation/movables.dm)
  never counts an anchored thing.
- **C: lockers and crates.** 6.6%. Closet `open()`/`close()` hooks.
- **Maybe later, D: door tiles.** 25% of asks. They stay asked about, but DM could call the door alone instead of
  looping over the whole tile (tg's "conditional edge"). Smaller win, since DM is still called.

## What it should buy

- Strict search: tile time 459 us to about 160 to 200 us (window tiles have a fast path, so they save less than
  average), so roughly 670 us to 380 to 420 us a search.
- Permissive search (stage B only): about a quarter fewer asks, roughly 1,540 us to 1,200 us.
- Whole server: pathing goes from about 5% of DM time to about 3 to 3.5%.
- Big failed searches (a sealed department, thousands of tiles) shrink by the same share, so fewer path spikes.

## Not worth taking from tg

- Multi-z links (ladders, stairs): our maps are one level.
- Area prices (avoid maintenance, prefer hallways): `bot_turf_penalty()` already prices tiles, and the bots' route
  rules are richer.
- Navmap files baked at build time: the picture fills itself in during the first minutes and stays correct through
  hooks. Prebaking would only move cost to boot.
- Their native time slices: our searches already yield between rounds (`CHECK_TICK`) and wait in a fair slot line.

## Checks before it's on by default

- Rust unit tests: BAKED answers by rule kind, forgets, a BAKED tile never answering a permissive search.
- `tools/path_bench` (`census=1`): 0 different against `AStar()`, the new timing split.
- `path-picture=check` on a 6-shift Bot Shift batch: 0 wrong picture answers.
- Full gym, then a 6 + 6 Bot Shift A/B (`tools/machine_cost/shift_costs.py --jsonl` into abkit) for the server-time
  change.

## Time

About a day: half for the engine and DM changes (stage A + B), half for the checks above. Stage C is an hour more.
