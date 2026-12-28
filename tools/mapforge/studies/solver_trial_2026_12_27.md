# Department placement by a solver: the trial of 2026-12-26/27

**State: parked.** The solver works end to end and looks better than the old placement, but it misses the test it was
given: crew 40 still fails the shape gate. The user chose to document it and work on bots. Nothing is installed into
`_maps`, and no station from this trial has been booted in the game.

## The question
Would a constraint solver place departments better than the slot search in `gen/blocks.py` and `gen/compose.py`? Only
the placement changes. The room planner and every later pass are the same. The test set at the start: go on if crew 40
passes the shape gate and most placement faults go, else stop.

## What there is now
- `gen/solve_layout.py`: OR-Tools CP-SAT. It draws a pool of plans per department, then picks a plan, a hall edge, a
  flip and a position for each. Hard rules: nothing overlaps, 2 tiles of maint between departments (`GAP`), engineering
  and atmos are one block, and the cargo, mining and toxins spots keep clear space outside. It minimises the
  station's box, hall arm length, distance between departments that touch on the human maps, distance from the usual
  radius, and rooms left out.
- `GEN_LAYOUT=solver` turns it on in `gen/build.py`; the old placement stays the default. `GEN_ROUNDS` sets the room rounds.
- It needs ortools, which is only in `data/mapforge/solver_venv` (git-ignored):

```
GEN_LAYOUT=solver GEN_DEPTS=mapper FN_KIT2=1 FN_KIT3=1 data/mapforge/solver_venv/Scripts/python tools/mapforge/gen/build.py --crew 100 --seed 7 --stage full
```

## Two faults that made every station look worse, old and new
Both came from files this disk doesn't have, and both are fixed.

1. **Five dressing passes crashed** (`glaze`, `fixtures`, `tidy`, `habits`, `bin_swap`). They read
   `data/mapforge/station_v6_accepted.dmm`, and `data/` is git-ignored. `gen/dress.py` logs a crash and goes on, so the
   builds finished with no windows. The passes now treat a missing file as "no accepted rooms". After any build, run
   `grep " failed: " <log>` (lower case).
2. **Room types were dropped.** The cutoff was 8 map families, meant for 32; this disk has 9. `MIN_FAM` in `gen/rooms.py`
   is a share now, with 3 families at least, and the odds in `rooms.py` and `compose.py` use the real family count. 108 room
   types qualify instead of 51 (locker room, surgery, tool storage and restrooms among them).

## Results
One seed per size (crew 40 seed 2, 80 seed 1, 100 seed 7), one room round, both fixes on for both methods. Each cell is
solver / old placement.

| | crew 40 | crew 80 | crew 100 |
|---|---|---|---|
| shape checks failed | 16 / 16 | 12 / 14 | 10 / 14 |
| department problems | 22 / 23 | 25 / 16 | 17 / 20 |
| longest hall arm | 39 / 53.5 | 54.5 / 64 | 58 / 68.5 |
| share of its box filled | 0.293 / 0.247 | 0.323 / 0.276 | 0.306 / 0.286 |
| medbay floor | 231 / 438 | 388 / 540 | 490 / 541 |
| enclosed pockets made into rooms | 2 / 3 | 20 / 54 | 16 / 12 |
| toxins burn chamber | yes / yes | yes / no | yes / yes |
| build minutes | 9 / 33 | 10 / 36 | 10 / 19 |

What the fixes did to the solver's own stations: shape checks 23 to 16, 14 to 12 and 21 to 10; glass per 1000 floor from
13-15 to 50-55 (Meta, Box, Delta and Hippie have 172-240, counted the same way).

These numbers don't compare with the t1-t10 batches in `night_2026_12_06.md`. Those had 38 maps to learn from and
kept the best of four rounds. This disk has only the repo's 9, so the gate's bands are the plain minimum and maximum.

## Why the stations still look off
Three agents audited the stations against Meta, Box, Delta and Hippie, and a fourth re-measured their claims. This is
what held up. "Both" means the old placement has it too.

| Fault | Generated / human maps | From |
|---|---|---|
| Fields of identical maint rooms in closed-off pockets (`gen/voids.py`) | largest cluster 4-18 / 2-3 | both; the solver leaves pockets because nothing in its objective counts them |
| Departments don't share walls | 1 pair / 5-8 pairs | both; the solver's `GAP` is 2 even for pairs that touch on the human maps |
| Few departments face the central loop | 0.33-0.56 / 0.68-0.77 of its edge | both |
| Halls have little furniture | 1.2-1.7% / 5-12% of tiles | both |
| Maint has few cables | 8-11% / 36-43% of tiles | both |
| Little lattice, few docking ports | 4 ports / 16-18 | both |
| A yellow pipe runs in the open over halls and labs | 6 of 7 maps / none | both, not traced |
| Glass is still low | about 50 / 172-240 per 1000 floor | `glaze` skips wall runs under 3 tiles |

`build.py` also puts the planned rooms' floors back after dressing, so posters and intercoms that `fixtures` hangs in
those rooms are thrown away.

The solver stops at its time limit with a 47-52% gap to its bound. Runs with nearly the same cost gave quite different
stations, so the objective doesn't say enough about what a good station is.

## If this is picked up again
1. Penalise closed-off pockets in the solver, or cap the rooms `voids.py` makes from one. It's the first thing you see.
2. Furnish the halls, and let `fixtures` reach the planned rooms.
3. Bring back the 38-map corpus and re-run several seeds per size before trusting small differences.
4. Crew 40: Security comes out 14 wide and loses the brig, prison and HoS office; Medical, Science and Service each lose a
   room they must have (virology, xenobiology, hydroponics).
5. Reward departments for facing the loop. One try with a 400-point penalty took loop frontage from 0.32 to 0.51 and
   raised block fails from 9 to 11.

## Looking at the stations
`data/mapforge/trial/viewer/make.py` cuts full-size renders into tiles for a click-to-jump viewer, with the same room on
a human map beside it. `data/mapforge/trial/score.py` prints the gate's numbers for one map. Both are git-ignored.
