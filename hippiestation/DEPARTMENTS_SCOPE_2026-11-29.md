# Departments: features, gadgets and devices from other codebases (2026-11-29)

Hippie is a 2020 /tg/station fork, so anything tg added after mid-2020 is missing, and Paradise, Goonstation, Baystation12, Space Station 14 and the tg downstreams each built their own departments out further. I checked the Paradise checkout on this machine (`H:/repos/Paradise`, 2026-11-25) and Hippie's own tree for every "has / hasn't" below. Items from other codebases are from what I know of them and are marked **[unchecked]**.

**Port effort, from a 2020 tg base:** S = a day or less, M = a few days, L = a week or more, XL = a project. Every UI has to be rebuilt in Hippie's tgui-next (Inferno), since tg's are React/TypeScript now and Paradise's differ. That's most of the cost of the bigger items.

**Bot tasks** says what the bot crew would do with it: every feature here should give some job a recurring, visible thing to do. That's the link to the jobs scope (JOBS_SCOPE_2026-11-29.md), where most jobs are idle 55-76% of a shift.

## Already in Hippie (no need to port)
Stasis beds, bees, drying rack, deep fryer, ore silo, cargo bounty console, cameras and photos, photocopier and stamps, jukebox, wrapping paper and destination tagger, delivery chute, janicart, vending refills, turbine, thermomachines, shield generators, emitters, gravity generator, integrated circuits, cloning, nanites, xenobiology, supermatter.

## Not in Hippie (checked)
Plumbing, mail, civilian bounties and the bounty pad, MODsuits, techweb experiments (experi-scanner), cytology, the griddle and oven, the medical kiosk, the crystallizer, the anomaly refinery.

---

## Service

| Idea | From | Effort | What it adds | Bot tasks |
|---|---|---|---|---|
| **Venues: robot customers** | tg 2021 [unchecked] | M | A portal by the restaurant or bar sends robot customers who sit, order a dish or drink, wait, and pay. Cook and bartender get a steady stream of orders. | Cook and Bartender take orders, cook, serve and get paid. The bar's 67% idle becomes service. |
| **Griddle, oven, stove, cutting board** | tg 2021-22 [unchecked], Paradise `cooking/` grill and cooking surfaces (checked) | L | Cooking in steps with doneness: grill a steak, bake bread, plate it. | The recipe engine gets more ways. Dishes take longer and look busier. |
| **Autochef** | Paradise `cooking/autochef*` (checked) | M | A kitchen robot that follows a recipe card. | Cook programs it for the lunch rush; Cargo orders ingredients for it. |
| **Ice-cream vat, bottler/soda machine** | Paradise (checked) | S-M | New drinks and desserts from cargo ingredients. | Bartender and Cook menus grow; Cargo orders syrups. |
| **Fish tanks, fishing** | Paradise `fish/` (checked); tg 2022 fishing [unchecked]. Hippie has some fishing code: check how much before porting. | S-M | Aquariums to feed and clean; fish for the kitchen. | Curator or Assistant keeps the tank; Cook fillets fish. |
| **Barber chair, hair dye** | Skyrat/Nova [unchecked] | S | A barber shop in the service wing. | Assistants get haircuts; a bot barber has customers. |
| **Trading cards, virtual gameboard** | Paradise `tcg/`, `gameboard.dm` (checked) | S | Leisure: open packs, trade, play. | Off-duty bots trade cards and play, instead of wandering. |
| **Merch vendor** | Paradise `merch_vendor.dm` (checked) | S | Nanotrasen swag for credits. | A reason to spend pay; Cargo restocks it. |

## Cargo

| Idea | From | Effort | What it adds | Bot tasks |
|---|---|---|---|---|
| **Mail** | tg 2021 [unchecked] | M | Each shift a mail crate arrives with letters and parcels for named crew. | Cargo sorts and delivers; crew open mail (it can hold useful items). Cargo's 74% idle shrinks. |
| **Civilian bounties and the bounty pad** | tg 2020-21 [unchecked] | M | Any crew member takes a bounty (bring X), fills it at a pad, and earns credits. | Assistants (76% idle) get a job loop: take a bounty, find or make the item, turn it in. |
| **Departmental orders** | tg 2021 [unchecked] | S-M | Heads order from their department budget at a console in their office. | Heads order for their department; Cargo fills and delivers. |
| **Stock market for materials** | tg 2024 [unchecked] | M | Buy and sell sheets at moving prices. | The Quartermaster trades; Cargo sells mining's surplus. |
| **Salvage magnet** | Space Station 14 [unchecked] | L | Pulls a derelict wreck alongside to strip for loot and parts. | Miners and Cargo salvage; Engineering takes the machines. |
| **Trader shuttles** | Goonstation [unchecked] | M | Visiting traders who buy and sell odd goods. | The Quartermaster haggles; Cargo loads and unloads. |

## Mining and Science

| Idea | From | Effort | What it adds | Bot tasks |
|---|---|---|---|---|
| **Smithing** | Paradise `smithing/` (checked: lava furnace, magma crucible, casting basin, power hammer, kinetic assembler, quality tiers) | L | Ore becomes cast parts (tool bits, suit inserts, lenses, knife blades) at quality tiers that improve tools. | Miners feed it; a smith job or Cargo casts; Engineering and Security fit the parts. |
| **Xenoarchaeology** | Baystation12, Beestation and Space Station 14 [unchecked] | L | Dig sites in asteroid rock with strange finds, excavated in layers, then analysed. | Miners dig; Science analyses; finds go to a museum shelf. |
| **Alien artifacts** | Goonstation [unchecked] | L | Random artifacts with triggers (touch, heat, power) and effects. | Scientists trigger and record them. |
| **Experiments (experi-scanner)** | tg 2020-21 [unchecked] (not in Hippie, checked) | M-L | Research nodes need scans: of machines, mobs, plants, items around the station. | Scientists go around scanning things. A visible errand loop across the station. |
| **Cytology** | tg 2021 [unchecked] (not in Hippie, checked) | L | Swab cells from surfaces, grow them in vats into creatures. | Science swabs the station; Xenobiology grows them. |
| **Anomaly refinery and cores** | tg 2022 [unchecked] (not in Hippie, checked) | M | Anomaly cores from events, refined with bombs into anomaly gear. | The anomaly response duty gets a payoff; Toxins tests bombs for it. |
| **Telescience** | Paradise `telesci/` (checked) | L | A telepad and console sending things to coordinates by trigonometry. | Scientists run telescience, retrieve, and calibrate with bluespace crystals. |

## Engineering and Atmos

| Idea | From | Effort | What it adds | Bot tasks |
|---|---|---|---|---|
| **Crystallizer** | tg 2021 [unchecked] (not in Hippie, checked) | M | Gas recipes make crystals and items. | Atmos (52% idle) runs gas recipes for other departments. |
| **Hypertorus fusion reactor** | tg 2021 [unchecked] | XL | A fusion engine with fuel mixes and moderators. | Engineering's showpiece. Too big for now. |
| **Plumbing** | tg 2019-20 [unchecked] (not in Hippie, checked) | L | Ducts, reaction chambers and synthesizers: automated chemistry factories. | Chemists (62% idle) build and run factories; the janitor gets a cleaner line. |
| **MODsuits** | tg 2021-22 [unchecked], Paradise `mod/` (checked: modules per department) | XL | Modular suits with department modules replace hardsuits. | Every department gears up with modules. Too big early. |
| **Floodlights, wall holosigns** | Paradise `floodlight.dm`, `wall_holosign.dm` (checked) | S | Light a dark breach site; mark a work zone. | Engineers set up a site with lights and signs before working. |

## Medical

| Idea | From | Effort | What it adds | Bot tasks |
|---|---|---|---|---|
| **Medical kiosk** | tg 2020 [unchecked] (not in Hippie, checked) | S | A paid self-scan in the lobby. | Patients scan themselves; doctors triage from the readout. |
| **Body scanner with printouts** | Paradise `adv_med.dm` (checked) | S-M | A full scan printed on paper for the patient's file. | Doctors scan, print and file; this deepens triage. |
| **Autoclave** | Paradise `autoclave.dm` (checked) | S | Sterilizes surgical tools. | Doctors clean tools between operations. |
| **Defib wall mounts** | Paradise `defib_mount.dm` (checked) | S | Wall-mounted defibrillators around the station. | Doctors restock them; anyone grabs one in an emergency. |
| **Cryopods** | Paradise `cryopod.dm` (checked) | S | Leave the round cleanly; items go to storage. | Bots end their shift properly, and the crew list stays tidy. |

## Security and Command

| Idea | From | Effort | What it adds | Bot tasks |
|---|---|---|---|---|
| **Fax machines between departments** | Paradise (checked), Baystation12 [unchecked] | M | Paper requests, warrants and reports faxed between offices and Central Command. | Heads, Security and the Lawyer send and answer paperwork. |
| **Blueshield, NT Representative, Magistrate** | Paradise (checked) | M each | New command roles: a bodyguard for the heads, a Central Command liaison, a judge. | New jobs with their own loops: guard the heads, audit departments, try cases. |
| **Brig-cell console, labor camp points** | Paradise `brig_cell`, labor camp (checked) | S-M | One console for all the cells; prisoners work off their sentence. | The Warden (63% idle) runs the brig; prisoners mine. |
| **Security citations and fines** | tg 2023 [unchecked] | M | Tickets paid from bank accounts. | Officers fine small offences instead of arresting. |
| **Guest passes** | Paradise `guestpass.dm` (checked) | S | Temporary access passes. | The HoP hands them out; visitors use them. |
| **Station traits** | tg 2021 [unchecked] | M | Random per-shift quirks: a lower budget, a party, a bad crop, extra mail. | Every shift plays a little differently, for players and bots. |

## Civilian, all crew

| Idea | From | Effort | What it adds | Bot tasks |
|---|---|---|---|---|
| **Art gallery** | tg [unchecked] | S-M | Paint on canvases and hang them; they're kept between rounds. | The Curator and artists paint and hang work. |
| **Pool** | Paradise `poolcontroller.dm` (checked) | M | A swimming pool. | Off-duty bots swim. |
| **Newscaster stories** | Hippie has newscasters | S | Bots write news: the arrests, the engine, the bar's special. | The Curator or a reporter files stories; crew read them. |

---

## What I'd do first (top 10 for a bot-crew server)

Ordered by recurring visible tasks per unit of effort, aimed at the idlest jobs:

1. **Venues** (Cook and Bartender, M). A steady stream of customers who order food and drink. This turns the bar and the restaurant into a working business.
2. **Mail** (Cargo and everyone, M). A daily delivery loop that touches every crew member.
3. **Civilian bounties and the bounty pad** (Assistants, M). Gives the idlest job (76%) a self-driven loop.
4. **Departmental orders** (Heads and Cargo, S-M). Something for heads to do in their offices; Cargo delivers.
5. **Experiments** (Science, M-L). Scanning errands across the station.
6. **Fax machines and paperwork** (Command, Security, Lawyer, M). Office work for the heads.
7. **Medical kiosk and body scanner printouts** (Medbay, S + S-M). Triage that looks like triage.
8. **Brig-cell console and labor camp points** (Warden, S-M).
9. **Smithing** (Mining, Cargo, Engineering, L). A cross-department production chain.
10. **Station traits** (everyone, M). Variety from shift to shift.

Each port comes with its bot behaviour in the same change (the goal, duty and gym scenario), measured the same way as the jobs scope: idle share down, humanness not worse.
