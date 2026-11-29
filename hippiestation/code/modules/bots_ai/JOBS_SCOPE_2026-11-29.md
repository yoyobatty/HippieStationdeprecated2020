# Bot jobs: the big scope (2026-11-29)

You asked for more jobs and tasks, and more depth in the existing ones, scoped huge. This is built from the latest batches (bm3_setK/L, 12 shifts, f0ba307e), the code inventory (153 duties), and what players actually do in each job on a 2020 tg/Hippie server.

## Where the time goes now

Share of the shift spent **between jobs** (wandering, nothing to do), from `job_time.py`:

| Job | Idle | What fills its work time now |
|---|---|---|
| Assistant | 76% | fetching items, holding for Security |
| Cargo Technician | 74% | rounds, the cargo console, manifests |
| Clown | 71% | entertain, honk in passing, pranks |
| Bartender | 67% | mixing drinks 14%, glasses, the bar sign |
| Head of Personnel | 65% | holding doors, job transfers, rounds |
| Warden | 63% | prisoners, rounds, console |
| Chemist | 62% | synthesizing medicine 20% |
| Detective | 61% | patrol, hunting, prints |
| Roboticist | 60% | Ripley, medibots, limbs |
| Security Officer | 58% | patrol, rounds, prisoners |
| Captain | 56% | holding doors 11%, rounds, announcements |
| Cook | 56% | fetching ingredients 21%, cooking 8% |
| Medical Doctor | 54% | synthesizing medicine 16%, ward rounds |
| Head of Security | 53% | console, doors, rounds, armory |
| Atmospheric Technician | 52% | rounds, engine, repairs |
| Scientist, Engineer, Botanist, Janitor, Miner, CE | 30-41% | already busy |

Most of the crew does nothing for more than half the shift. Duties per job in code: Engineering has 22-23 and Science 14-16, but most service, command and civilian jobs have 1-6.

## The scope: about 45 new or deeper tasks in 4 waves

Each task gets real player clicks (no shortcuts), a gym scenario that fails before and passes after, and a batch measure of the job's idle share and humanness. "New" means nothing in the code does it today; "deeper" builds on something that exists.

### Wave 1: the idlest civilians and service (Assistant, Cargo, Clown, Bartender)

**Assistant (76% idle)**
1. New: the autolathe. It prints what it lacks (a crowbar, a flashlight) or what someone asked for, with metal it fetches.
2. New: volunteering. It helps a short-handed department: pushes Cargo's crates to the requester, carries Botany's produce to the kitchen, hands out tools at Engineering's call (that last one exists as fetch_for_engineers; generalize it).
3. New: small builds. It crafts a chair, a table or a lamp where a room lacks one, and puts up a poster.
4. Deeper: the HoP queue. It goes to ask for a job, waits in line at the desk, and takes the new ID to the department.

**Cargo Technician (74% idle)**
5. New: ore to materials. It runs the ore redemption machine and carries the sheets to whoever asked (R&D, Robotics, Engineering).
6. New: crate returns. It closes empty crates around the station and sends them back on the shuttle for credits.
7. New: mail. It wraps packages, tags them with the destination tagger, and sends them through the sorting system.
8. Deeper: delivery to the door. It takes an ordered crate to the requester's department by hand or on the MULE, then calls them.
9. New: vendor restocking. It orders refill canisters and refills empty vendors around the station.

**Clown (71% idle)**
10. New: cream pies. It throws one at a head or a friend, then runs off honking.
11. New: crayon art. It draws on hallway floors and in the bar, and the janitor cleans it up later.
12. New: locker ambush. It hides in a locker and jumps out at passers-by.
13. Deeper: stand-up at the bar. A scheduled performance that the crew comes to watch, building on perform/entertain.

**Bartender (67% idle)**
14. Deeper: glasses. It collects empties from the tables and floor and washes them at the sink.
15. New: keeping order. It warns a rowdy customer, then uses the beanbag shotgun if needed.
16. New: drinks to go. It fills radio orders and walks them to the department.
17. New: stock. It asks Cargo for booze crates when the dispenser runs low.
18. New: the kitchen pass. It carries the cook's dishes to the bar tables.

### Wave 2: command and security (HoP, Warden, Officers, Captain, Detective, HoS)

**Head of Personnel (65%)**
19. New: Ian. It feeds the corgi, pets him, and walks him round the bridge.
20. Deeper: access requests. It adds or removes access on someone's ID when asked over radio or at the desk.
21. New: paperwork. It stamps and files transfer forms in the office.

**Warden (63%)**
22. New: armory inventory. It counts and racks weapons, recharges the energy guns, and logs it.
23. New: gearing up. On a raised alert it hands officers armor and weapons at the armory window.
24. Deeper: evidence. It sorts confiscated items into the evidence lockers.

**Security Officer (58%)**
25. New: security records. It sets criminal status and writes notes after an arrest.
26. New: ID checks. It asks for ID at its checkpoint post and checks access.
27. New: the firing range. Target practice when quiet.
28. Deeper: contraband sweeps. It walks a department looking for contraband on the floor and in lockers.

**Captain (56%)**
29. New: medals. It awards one to a crew member who did well (a revival, a fixed breach, an arrest).
30. Deeper: inspections. It visits a department, asks how it's going, and gives feedback on the radio.
31. New: the office. It reads paperwork at the desk and checks the crew monitor and cameras from the consoles.

**Detective (61%)**
32. New: photographs. It photographs a crime scene with the camera and files the photos.
33. New: the morgue. It scans bodies for prints and fibres and writes the case on paper.
34. Deeper: witnesses. It asks people near the crime what they saw.

### Wave 3: medical, science, engineering and the kitchen (Chemist, Roboticist, Doctor, Atmos, Cook)

**Chemist (62%)**
35. New: cleaner. It makes space cleaner and fills spray bottles for the janitor.
36. Deeper: standing stock. It keeps the medbay fridge stocked to a list (patches, pills, bottles) without being asked.

**Roboticist (60%)**
37. New: more bots. It builds floorbots, firebots and secbots for departments that have none (cleanbots exist).
38. New: an Odysseus for Medbay, and mech recharging and repair.
39. New: cyborgs. From an MMI and a borg frame, when a brain is donated.

**Medical Doctor (54%)**
40. New: first-aid kits. It refills empty kits from the NanoMed and puts them back around the station.
41. Deeper: triage. It works the lobby: scans whoever's waiting, treats or admits.
42. Deeper: paramedic runs. It goes to crew-monitor alerts before anyone calls.

**Atmospheric Technician (52%)**
43. New: canisters. It fills air and oxygen canisters and leaves them in departments that ask.
44. New: re-airing. After a breach is patched, it refills the room from a canister.
45. New: distro and scrubbers. It checks distribution pressure and sets scrubbers in rooms with bad air.

**Cook (56%)**
46. New: meat. It butchers monkeys or uses the gibber for meat when the fridge is out.
47. Deeper: meals to go. It fills radio food orders and walks them to the department.
48. New: the kitchen. It wipes counters and restocks condiments.

### Wave 4: everyone, depth that cuts across jobs
49. A shift arc: arrive, gear up, work, lunch at the cafeteria, work, end-of-shift wind-down.
50. Asking other departments for things (requests console or radio), and the other side answering. This already exists for some pairs (chem, botany, robotics); make it general.
51. Department chat at work: two bots on the same job talking shop while they do it.

## How I'd measure it

- **Per task:** a gym scenario that fails before and passes after.
- **Per wave:** paired shift batches (two pairs pooled, as tonight), measuring each touched job's idle share (the main target) and the judge's humanness (guard: no significant drop). Plus a full gym before every push.
- **The goal:** cut the idle share of the ten idlest jobs from 55-76% toward 35-45%, where Engineering, Botany and Janitor are now.

## How to run it

At one person's pace (mine, solo) this is days of work. It splits cleanly by job: no two waves touch the same files. That's what the 11-28 push did, with 5 agents in their own worktrees and branches, each owning a job group, and me merging and measuring. Running it that way covers a wave in hours instead of a day, at a large token cost and 4-5 more gym servers on the machine.
