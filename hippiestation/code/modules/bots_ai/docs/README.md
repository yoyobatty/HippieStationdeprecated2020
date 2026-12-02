# Bot AI: the maintainers' guide

The bot crew is about 100,000 lines of DM in `hippiestation/code/modules/bots_ai/`. Each file there starts with a header that says what it
covers, the way a player does the same thing, and where the brain calls into it. This folder has one guide per area of the code,
written during the review of 2026-12-01; start with `core.md`, which explains how a bot thinks.

## How a bot works, in one paragraph

Each bot is a human mob with a `/datum/bot_brain` (`bot_brain.dm`). Twice a second the brain looks around and is in one state: wandering
(between jobs), on a goal, in a fight, or making an arrest. Work comes as **goals** (`/datum/bot_goal`, `bot_goals.dm`): a goal has a
target and one or more **strategies**, each a list of **steps** (walk there, use a tool, press a button) that run at a player's pace.
Goals are started by **duties** (`/datum/bot_duty`, `bot_duties.dm`: "the Botanist tends trays every so often"), by **requests** from
other crew (`bot_requests.dm`), by **reflexes** (`bot_reflexes.dm`: on fire, hit, slipped) and by the round's antagonist roles. A goal that
fails is given up and rested before it is tried again; the rest grows each time it fails in a row (`grown_rest()`, `bot_goals.dm`).

## The areas

| Guide | What it covers |
|---|---|
| [core.md](core.md) | The brain, goals, duties, personalities and playstyles, departments, life between jobs (strolls, breaks, meals), telemetry |
| [movement.md](movement.md) | Walking and route planning (the path engine), doors and access, items in hand, hazards, air and EVA, self-care, fetching tools |
| [social.md](social.md) | Talking, radio, typing, requests and favours, working together, witnesses, chaos, greytide raids, the Clown's pranks |
| [security.md](security.md) | Space Law, patrols, arrests, the brig and its cells, the Warden and the armory, fighting and tactics, the HoP |
| [antags.md](antags.md) | Traitors and their objectives, sabotage, nuclear operatives, cult, changelings, wizards, revolution, blob, the hijack |
| [engineering.md](engineering.md) | The engines (supermatter, Tesla), atmospherics, repairs, solars, disposals, circuits, the AI and cyborgs |
| [science.md](science.md) | R&D, toxins, anomalies, the experimentor, xenobiology, nanites, genetics, robotics and mechs |
| [supply.md](supply.md) | Mining and the mining shuttle, Lavaland and its megafauna, Cargo, exploring space ruins |
| [medical.md](medical.md) | Treating patients, surgery, cloning, limbs, blood, chemistry and the medicine it makes |
| [service.md](service.md) | Botany, the kitchen, the bar, the janitor, crafting, and the quieter jobs' extras |

`GOAP_REFERENCE.md` (one folder up) is the older design reference: what each job and antagonist does in the game itself.

## Finding odd behaviour

The bar is human-like: a watching player shouldn't see anything looping, frozen, omniscient or funny. These read the logs of a batch of
Bot Shifts (`tools/bot_gym/run_shift_batch.sh`), each with its own docstring:

| Tool | Finds |
|---|---|
| `tools/bot_gym/oddities.py` | Security staff in brig cells, z-level ping-pong (shuttle trips), A-B-A-B room loops, the same goal on the same target again and again, picking the same item up over and over, idling in another department |
| `tools/bot_gym/giveup_loops.py` | The same goal failing for minutes with no success between |
| `tools/bot_gym/hollow_goals.py` | Goals that "succeed" over and over doing nothing |
| `tools/bot_gym/pacing_scan.py`, `idle_scan.py`, `stuck_walks.py` | Pacing on two tiles, standing frozen, a route with no steps taken |
| `tools/bot_gym/speech_report.py`, `held_report.py`, `shuttle_pingpong.py` | Repeated lines, hands never empty, mining shuttle sent straight back |
| `tools/bot_gym/turing.py` | How human the bots look next to a logged player |
| `tools/bot_gym/death_story.py`, `logread.py` | One bot at one moment: what it did and why |

## Changing a behaviour

The skill `.claude/skills/bot-ai-testing/SKILL.md` (main checkout) is the workflow: find the cause in the logs, change the code, write a
gym scenario that fails before the change and passes after (`tools/bot_gym/ab_gym.sh`), compile with 0 errors and lint with nothing new,
then a full gym and a shift batch. Each area guide lists its scenarios and the command to run them.

Scenarios that pass only some of the time, by design (don't A/B on them, and don't read one failure as a regression): the capstones
(`gym/scenarios_capstone.dm` and capstone 9 in `scenarios_wave1.dm`: hard jobs measured at about one success in three), the duels and
the swordsman and nanosuit fights (combat odds), and the breeding checks (a generation's stats are a dice roll). Station-wide scenarios
(the armory, red alert, the supermatter swaps) share globals with every arena: run them alone, by name.

Notes that keep the code readable:
- Comments say why, with the evidence (which shift, which bot, what happened), in plain English. Keep them when you change the code.
- A `///` doc goes where a proc does something you couldn't guess from its name; a framework override (`resolve_target`, `on_give_up`,
  a step's `execute`) needs one only when it does something unusual.
- Times, ranges and counts are named `#define`s at the top of the file, `#undef`'d at the bottom; ones shared between files go at the end
  of `code/__DEFINES/~hippie_defines/bots_ai.dm`.
- Anything a bot can't reach or keeps failing at is remembered and left alone for a while: never retried every look.
