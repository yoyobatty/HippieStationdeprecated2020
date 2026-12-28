# Bot work, night of 2026-12-27

The files changed are listed at the end.

## Measured

Six batches of nine 40-minute shifts on real BYOND: Hippie, Meta and Box three times each, two traitors and random events. 27 shifts on the
old build (night_base, base2, base3), 27 on the new one (night_after, after2, final). Only night_final has the window fix (7 below).

| Over 27 shifts | Old | New |
|---|---|---|
| Floor repairs given up | 144 | 13 |
| Floor repairs finished | 178 | 254 |
| Part exchanger (RPED) put down on the floor "for a moment" | 358 | 120 |
| Hand samples holding a firefighter tank | 3 to 5% | 0% |
| Thefts looked for with nothing known to steal | 973 | 0 |
| Game minutes lost in give-up loops | 255 | 132 |
| All goals given up | 1620 | 1477 |
| Deaths | 40 | 49 |
| Broken shifts (a bot frozen for minutes) | 2 | 4 |
| Department checks passed | 585 of 612 | 573 of 612 |
| Runtimes | 0 | 0 |

- **Deaths** went from 40 to 49, not explained. By batch: 12, 16, 12 old; 25, 13, 11 new. See the next section.
- **Department checks** are slightly lower. One shift's only scientist was shot by the experiment machine 17 seconds in, which cost four of them.
- **Final batch:** no broken shifts, 11 deaths, 436 given up. One batch, so partly luck.
- **Full gym on BYOND:** 2094 of 2116 on the final build, 2051 of 2101 on the old one. All 22 failures passed on a rerun.
  The jump board test fails about a third of the time on both builds (11 of 40 old, 15 of 40 new).

## The extra deaths (looked into 2026-12-27, daytime)

No change made that night was found behind them, but they aren't proven to be luck either.

- All nine extra deaths are traitors killing crew (22 old, 31 new). Every other kind is 18 on each side. A gap like that comes up by luck
  about one time in three.
- Test: every traitor forced to rampage, four a shift, 36 shifts of 25 minutes on each build, side by side, same maps. Two rounds.

| 36 shifts a side | Old | New | Chance of it by luck |
|---|---|---|---|
| Crew killed by a traitor | 148 | 179 | 27% |
| Everybody who died, traitors too | 282 | 338 | about 5% |
| Beaten, then died with nobody treating them | 13 | 25 | not worked out |
| Burned with no attacker | 17 | 18 | |
| Supermatter meltdowns, of 24 shifts with one | 2 | 10 | 2% |

- Round one had 31% more kills on the new build, round two 12%.
- Each change but one was checked against the logs; carried items (3) was not. Prison: nobody broke out. Interrupted walks: 247 restarts, 2 in the minute before a crew
  death where chance gives 4.5. Windows and floors: nobody unhurt suffocated on the new build (2 on the old). Job cover: Medical Doctor
  covered 9 times old, 8 new. Thefts: the old code already turned down a theft with no target and went on to the next thing.
- **Meltdowns** are not explained. Seven of the ten came after a traitor sabotaged the engine; the repairs failed for fire, bad air or no
  radiation suit left, as on the old build. Last night's ordinary shifts had one on each build. Shifts with a meltdown had no more deaths.
- To settle a real 20% rise takes about 100 shifts a side. Both builds are kept in `data/night_bots/` (`deathold`, `deathnew`), with the
  counting scripts (`deaths_key.py`, `pool.py`, `engine.py`, `restart_risk.py`).
- Count killers by account key, not by name: a traitor wearing a stolen ID shows up as its victim.

## What changed

Each has a gym test that fails before and passes after (`gym/scenarios_night1227.dm`), except 4: only the shifts show that one.

1. **Prison cells.** A prisoner whose timer isn't running walks out or strolls in the cell, not frozen for up to 8 minutes. A traitor with an
   emag tries the door, else the window. No prisoner tried to escape in any of the 27 shifts, so that part is proven only in the gym.
2. **Floors.** Tiles it can't walk to no longer count as available. It makes tiles from metal, and rests the job when there's neither.
3. **Things held all shift.** Firefighter tanks and RPEDs are put away. With an RPED in one hand, the other hand's item goes down, not the RPED.
4. **Traitor thefts.** With nothing known to steal, it looks again after 30 seconds, not constantly.
5. **Covering a job.** With no Head of Personnel, nobody takes over a job in a room their card doesn't open. Two assistants had "covered" Cook.
6. **Interrupted walks.** A walk ended by picking something up on the way starts again once before the job is given up.
7. **Windows.** Engineers work from the station side. They leave a window that would seal them in: a Chief Engineer glazed themself into one
   tile of the Chapel and suffocated (night_after run2). The old code could do this too. No window repair came up in night_final, so it was
   checked on the real Hippie map: it accepts 527 of 1023 windows (457 before), and four engineers given a smashed window each fixed three.

## The day after: filmed and watched

`tools/testkit/film_action.py` runs a shift with a real client following the action and keeps the film. Watching rampages and engine
sabotage on the old and new builds turned up five faults, all older than that night's work. All are fixed, with gym tests.

1. **Running away.** Hurt crew running from an attacker turned back to fight as soon as they were hit. Now they turn only when they're
   on their feet and haven't left their tile for 2 seconds. Turned back within 5 seconds: 75 of 179 before, 12 of 153 after. Whether it
   saves lives isn't shown: dead within a minute went from 26% to 29%, well within chance.
2. **Hurt with nowhere to go.** With no supplies and no sleeper free, badly hurt crew went back to work. They now wait in Medbay for a
   doctor. The first version hardly ever found a way in, because it tried only the four nearest tiles, behind Medbay's own doors. From 40
   places on Hippie Station an engineer was found a spot from 8, where 36 had a way in. It now takes the nearest tile it can walk to.
3. **The failing crystal.** Engineers set the chamber's air alarm to Cycle, the purge ruled for on 2026-11-07. **That purge is gone** (the user's ruling, 2026-12-27: keep it out),
   because it killed the crystals it was meant to save. Cycle shuts the vents until the chamber is empty, and the scrubbers can't empty
   it: they stop at 50 atmospheres, which gas at 10,000 K is at once. The loop's cold nitrogen sat behind the shut vents. Engineers now
   leave the cycle alone, and open the vents again if anything else has shut them.

   | MetaStation, pumps off for 20 seconds, no engineers | Integrity after 4 minutes |
   |---|---|
   | Cycle, as before | 16% and falling |
   | Cycle ended after 10 seconds | 67%, nearly level |
   | No cycle, as now | 69%, nearly level |

   With engineers at work and the pumps sabotaged over and over, the crystal ended at 41 to 94% in five runs of the new
   build (one with the alarm set to Cycle by hand), and at 4% (still falling) and 55% in two of the old one.

4. **Changing suits.** With the engine room's air gone, an engineer in a radiation suit had no path through it and one in a hardsuit none
   through the radiation, so they swapped suits while the crystal died. With the crystal in trouble they now go in in an engineering
   hardsuit if the part is in bad air. It stops three quarters of the dose and comes out contaminated.
5. **Nobody knew they were waiting.** Crew waiting in Medbay now radio for a doctor when they get there. The six minutes before they'd
   wait again now start on arrival; they used to start on setting off, so anybody called away on the way was barred.

**In 18-shift batches of rampages** (four traitors, Hippie, Meta and Box, 25 minutes):

| | Before | 1 and first 2 | + 3, better 2 | + 4, radio | + arrival timer |
|---|---|---|---|---|---|
| Batch | run_before | run_waitmed | run_engfix | run_suits | run_final |
| Turned back within 5 s | 42% | 8% | 11% | 15% | 14% |
| Crew deaths | 115 | 121 | 114 | 99 | 122 |
| Crystals exploded, of those sabotaged | 2 of 5 | 3 of 4 | 2 of 5 | 0 of 6 | 2 of 8 |

- **Crystals:** 2 of 14 lost with the suit fix, 7 of 14 in the three batches before it (p = 0.10). Likely better, not proven.
- **Crew deaths haven't moved.** Batches of the same build differ by 20 or more.
- **Treatment hasn't either:** a medic treated 4 of the 29 who waited in the last two batches.
- **The two crystals lost in run_final:** in run12 the loop was back within a minute and the crystal still wore away over a quarter of an
  hour. In run5 the saboteur was an engineer, another died, and nobody put the pumps back.

## Still open

- The fourth of those windows, (124,62) on Hippie in Engineering, was given up in seconds with no reason logged.
- Traitors retry the same failed theft: a filing cabinet four times, a supermatter sliver five times.
- Medics who come to somebody waiting often don't manage to treat them, not looked into.
- An engineer in run_final run6 was given "no path" to the crystal's pumps 81 times. The crystal held.
- The crystal's nitrogen canisters run empty and still count as connected, so nobody fetches more.
- Bots stand frozen when shut in somewhere hot or airless (Alex Reyes, 5 minutes in Medbay, night_after2 run9), or at a meeting the other
  one is late for (Toni Achebe, 3 minutes, run2).
- About one pill request in six gets an answer. The chemist has none, or can't reach the asker.

## Files

- `hippiestation.dme`
- `hippiestation/code/modules/bots_ai/bot_brain.dm`
- `hippiestation/code/modules/bots_ai/bot_fighting.dm`
- `hippiestation/code/modules/bots_ai/bot_goals.dm`
- `hippiestation/code/modules/bots_ai/bot_hazards.dm`
- `hippiestation/code/modules/bots_ai/bot_hopping.dm`
- `hippiestation/code/modules/bots_ai/bot_human.dm`
- `hippiestation/code/modules/bots_ai/docs/antags.md`
- `hippiestation/code/modules/bots_ai/docs/core.md`
- `hippiestation/code/modules/bots_ai/docs/engineering.md`
- `hippiestation/code/modules/bots_ai/docs/medical.md`
- `hippiestation/code/modules/bots_ai/docs/movement.md`
- `hippiestation/code/modules/bots_ai/docs/science.md`
- `hippiestation/code/modules/bots_ai/docs/security.md`
- `hippiestation/code/modules/bots_ai/goals/engineering_projects.dm`
- `hippiestation/code/modules/bots_ai/goals/gear_up_eva.dm`
- `hippiestation/code/modules/bots_ai/goals/prisoner.dm`
- `hippiestation/code/modules/bots_ai/goals/repair_damage.dm`
- `hippiestation/code/modules/bots_ai/goals/rnd_bench.dm`
- `hippiestation/code/modules/bots_ai/goals/security_medevac.dm`
- `hippiestation/code/modules/bots_ai/goals/sabotage_engine.dm`
- `hippiestation/code/modules/bots_ai/goals/self_heal.dm`
- `hippiestation/code/modules/bots_ai/goals/setup_supermatter.dm`
- `hippiestation/code/modules/bots_ai/goals/traitor.dm`
- `hippiestation/code/modules/bots_ai/gym/scenarios_night1227.dm`
- `tools/testkit/film_action.py`, `shots.ps1`, `README.md`
