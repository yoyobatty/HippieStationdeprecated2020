# Atmos tick pipelining: prototype result (2026-11-28)

The off-tick study's first pick (see offtick_study.md), built on branch `offtick/atmos-pipeline` from ff05cc42 and measured.
**Verdict: do not merge.** The worker's tick could not be used once, in 3,941 tries.

## What was built

- `tools/atmos_engine/src/pipeline.rs`. At the end of SSair's excited groups step, `atmos_engine_pipeline_launch` starts
  the next fire's tile tick on a persistent worker thread. The worker reads the engine's own Known, World and Config and works
  in a Tick of its own. It never calls BYOND and never takes the state's lock. It stops if it needs a turf the engine has no
  air or kind for.
- `lock_settled()` in `lib.rs` waits for the worker before any call that could change what it reads. Only `archives`,
  `react_sample`, `own_turn`, `machine_wakes`, `reconcile` and `pipes_check` skip the wait.
- `own_sync` marks the worker's tick unusable in these cases:
  - a turf it read was touched or made dirty;
  - a turf was woken;
  - a turf was removed from a group, or an event hit a turf it read.
- `own_run` also refuses the tick when it is for another fire, or when the planetary mixes differ.
- `own_run` takes the tick when nothing marked it (`atmos-engine-pipeline=on`). Otherwise it runs the tick in line as before.
  `=check` always runs it in line and compares the two bit for bit (`Tick::same_as`).
- A panic on the worker comes back as an error from the next call, and `tile_engine_failed()` then hands atmos to LINDA.
- Off by default. `tile_engine.dm` does the setup and the launch. The atmos bench gets a line, and the stress bench gets
  `#pipe` counters.

## Measured

**Atmos bench, check mode, 600 worker ticks:** 0 usable. Of the 600:
- 530 needed a turf DM would have had to pack ("incomplete");
- 70 had read a turf DM touched before the next fire.

All 600 differed from the in-line tick, so refusing them was right. The worker's own time was 0.05 ms a tick when calm,
0.11 ms in the gas release, 0.19 ms in the fire and 0.37 ms in the breaches. Launching cost 0.01 ms on the main thread.

**Stress bench, check mode (40 bots, all disasters), 3,341 worker ticks:** 0 usable. From the grid check on, almost every
launch was incomplete; from the plasma fire on, all of them were: 238 of 238 at maxcap and 469 of 469 at tesla. When calm, it
was about 40% incomplete and 60% touched. Worker time was at most 175 ms over the 120 s maxcap phase, against 759 ms of
`tile native` on the main thread.

**Atmos bench, on against off (ms per SSair fire):**

| Scene | on | off (rerun) |
|---|---|---|
| calm | 4.75 | 5.74 |
| gas release | 7.35 | 8.32 |
| fire | 12.11 | 14.69 |
| breach | 15.00 | 14.85 |

`on` took 0 ticks, so these differences are run-to-run noise. The gain is 0. There were no runtimes and no engine failures.
The first `off` run hit "Lobby build failed: Maximum recursion level reached" at boot, which then failed the engine
("turf 314282's kind and neighbours were never sent") and dropped atmos to LINDA. The pipeline is off in that mode, so the
failure is not from this code, and the rerun was clean. It is a flaky boot that is already in ff05cc42 and worth its own look.

## Why it can't work

Every fire, the engine needs DM to pack turfs it hasn't got: new neighbours of turfs that woke, and turfs whose air DM
touched. The in-line tick makes about 3.5 round trips with DM a fire, even when calm. That means the input a worker would need
does not exist until the next fire's own round trips with DM. On a calm station, where everything happens to be known, DM
touches a turf the tick reads before the next fire most of the time anyway. The compute that could move is also small. A
whole worker tick, even one cut short, costs 0.05-0.4 ms. Most of the 1-4 ms of "the engine itself" is the byondapi reads
and writes, and those must stay on the main thread. Rerunning only the touched parts would not change this: the incomplete
ticks are most of the misses, and the most a partial rerun could save is under 0.4 ms a fire.

## Risks if it were kept

- The worker reads `known` and `world` through raw pointers. That is sound only while every exception to `lock_settled()`
  stays read-only. `reconcile` takes `&mut State` whole, which is formally aliasing even though it never writes those fields.
- An extra thread sits idle in every server.

Recommendation: leave the branch unmerged as a record. The atmos time that's left is DM-bound work: the air write-back
(`apply air`, 19.9 ms/s on maxcap), machinery and high pressure. Those are where atmos gets faster.
