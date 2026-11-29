# Bot capstones: the hardest things a player pulls off (2026-11-29)

You asked for a few bold tasks that test everything a bot knows: game knowledge, skill, experience and a long stretch of
round time. Each one below is something a good player does maybe once in a good round. None is a shortcut: every step is
the clicks, tools and machines a player uses, and the bot has to get every part itself (access, materials, research,
other departments).

**How they're tested:** a new long gym file, `gym/scenarios_capstone.dm`, run on the real station with timewarp, outside the
full suite (each one takes 20-60 game minutes). Each has a pass bar and telemetry checks (no instant steps, no long
freezes, the right tool in hand). A capstone also gets a rate in normal Bot Shifts: how often a bot with the right job,
skill and playstyle tries it and pulls it off on its own. **The bar is set against human players:** most players never
do these, so the target for an apex bot (skill 0.9 and up) is about 1 success in 3 tries, not every time.

**Effort:** S = an evening, M = a night, L = two nights or more. Each builds on code that's already there, named in the
"Builds on" column.

## The capstones, hardest first

### 1. Necropolis run: kill a megafauna and bring home its chest (L)
- **The player way:** spend mining points on a kit: kinetic accelerator mods, a survival medipen belt, an explorer suit with
  goliath-hide plates, a GPS, and fulton packs. Go down to Lavaland and learn the boss's moves. The ash drake's fire lines
  and swoop, the colossus's bolt patterns and bubblegum's charges each have their own dodge. Kill it, open its chest and
  carry the loot home, then use it: the drake's lava staff, the colossus's crystal, the hierophant club.
- **What it tests:** reading boss attacks and dodging them, healing in the fight, knowing when to retreat, and the long
  trip home with loot.
- **Builds on:** `mining.dm`, `mining_points.dm`, `exploring.dm`, `mining_mech.dm`, the combat kiting in `apex/combat.dm`.
  The game has 6 megafauna (ash drake, colossus, bubblegum, legion, hierophant, blood-drunk miner) and tendril chests.
- **Pass:** a megafauna chest opened and its loot on the station, the bot alive. Tiers: a tendril chest (any good miner),
  the ash drake (mid skill and up), the colossus or bubblegum (apex only).

### 2. A death factory: conveyors and disposals as a traitor (L)
- **The player way:**
  - Pick a quiet maintenance room.
  - Get an RPD or work the pipe dispenser, plus conveyor belts and a conveyor switch.
  - Build a disposal loop with no way out (whoever goes in rides the pipes forever), or a belt line that ends in an
    emagged recycler.
  - Hide it with a door that has no access set.
  - Capture victims: a chloral syringe or a stun and cuffs, then drag them in, throw them on the belt or stuff them in the
    rigged bin.
- **What it tests:** building pipes and conveyors from parts, emags, capturing a victim without witnesses, and choosing
  victims.
- **Builds on:** `disposals.dm` (bots already flush stunned players), `crafting.dm`, `traitor_objectives.dm`, the kill
  planner (`apex/kill_planner.dm`), and the capture and drag code in Security custody. The recycler takes an emag
  (`code/game/machinery/recycler.dm`).
- **The crew's side, in the same change:** people go missing. The detective follows the disposal pipes, engineers cut the
  loop apart, and Security raids the room.
- **Pass:** the factory built and working, and 2 or more crew put through it before Security finds it. A second check:
  the crew finds and dismantles it in some shifts.

### 3. Bearium by the bottle: the deepest chem chain at 300 units (M-L)
- **The player way:** the deepest recipe in the code is Bearium, 10 steps deep. Its chain has 83 parts in all. It needs
  Liquid Life (which takes uranium and bluespace from Mining), Volt and ephedrine, heated to 460 K, and it's a centrifuge
  recipe. Arclumin is 9 steps with 97 parts; Volt and Rotatium are 8-9 steps. A chemist plans the whole tree, orders the
  ores from Mining through the ore machine and the requests console, makes each step in a big enough batch, holds the
  heat, and bottles it.
- **What it tests:** planning a whole tree, amounts that come out right at every step, getting raw materials from other
  departments, heat control, and not wasting reagents.
- **Builds on:** `reaction_planner.dm` (it already reads every `/datum/chemical_reaction`), `chem_lab.dm` and
  `mining_requests.dm`.
- **Pass:** 300 units of Bearium, then Arclumin, bottled and in the chem fridge, with every ingredient made or fetched on
  the station.

### 4. Alien and Illegal Technology: research the hidden nodes (M)
- **The player way:** Alien Technology, Alien Biological Tools and Alien Engineering stay hidden until an abductor tool or
  gun goes into the destructive analyzer. Illegal Technology needs a Syndicate item. A scientist hunts one down: it buys or
  trades for a traitor's item, loots a space ruin, or gets abductor tools after an abductor round, then deconstructs it.
  Then it researches the whole tree, and Robotics and Medbay put the alien tools to use.
- **What it tests:** knowing which item unlocks which node, getting it from people who don't want to give it up, and
  spending points on the full tree.
- **Builds on:** `rnd_analysis.dm`, `science.dm`, `space_ruins.dm`, `experimentor.dm`, and the explorers' loot rulings.
- **Pass:** a hidden node researched and an alien tool printed and used (alien surgery tools in a surgery).

### 5. Hyper-noblium in a canister (M-L)
- **The player way:** a formation gas made only under extreme heat in the burn chamber, from tritium and nitrogen. First
  make tritium (a plasma fire with little oxygen), then run the formation burn, filter the noblium out, and fill a
  canister.
- **What it tests:** gas reactions, temperature and pressure control, filters and pumps, and not blowing up toxins.
- **Builds on:** `toxins.dm` (bots already make maxcap tank bombs in the burn chamber), `setup_atmospherics.dm`, and the
  native atmos reactions.
- **Pass:** a canister with 50 or more moles of hyper-noblium, then stimulum the same way.

### 6. The super-soldier: a powergamer at full power (L)
- **The player way:** all access, then genetics for hulk, telekinesis, x-ray vision and no pain. Then the surgery
  implants research gives (thermal eyes, an arm toolset, a nutriment pump), a Durand or Gygax mech fully armed, gold and
  adamantine slime cores, and a stack of top medicines. Each piece comes from a different department.
- **What it tests:** the whole station's chains in one bot, and asking, trading or stealing for each piece.
- **Builds on:** `powergame.dm`, `genetics.dm`, `surgery.dm`, `limb_replacement.dm`, `mech_build.dm`, `xenobiology.dm`.
- **Pass:** 5 of the 7 pieces on one bot by the 40-minute mark.

### 7. The full slime chart (M)
- **The player way:** breed through every slime colour up to rainbow, with mutation chems and the right feeding.
  Harvest every core type, then use them: bluespace cores for telecrystals or Science, adamantine for a golem shell, gold
  for mobs.
- **Builds on:** `xenobiology.dm`, `xeno_extracts.dm`, `sabotage_slimes.dm`.
- **Pass:** a rainbow slime and at least 10 core types harvested.

### 8. 100-potency plants: Ambrosia Gaia and Death Nettle (M)
- **The player way:** mutate with mutagen, move good genes between seeds with the DNA manipulator, stack yield and
  potency, add bees, and get a strain to 100 potency.
- **Builds on:** `plant_breeding.dm`, `botany_projects.dm`, `tend_hydroponics.dm`.
- **Pass:** Ambrosia Gaia at 100 potency, and a Death Nettle at 100 handed to the traitor who asked for it.

### 9. A custom virus (M)
- **The player way:** grow a virus, mutate it with mutagen, plasma and virus food, isolate the symptoms you want, mix
  them into one strain, and spread it or vaccinate against it. A healing virus for Medbay, or a lethal stealth virus for
  a traitor.
- **Builds on:** `sabotage_virus.dm` and Medbay's goals.
- **Pass:** a strain with at least 4 chosen symptoms made, and the crew's side (cure found, quarantine set) seen in the
  same shift.

### 10. Hijack the escape shuttle (L)
- **The player way:** the traitor's hardest objective. Gear up through the uplink and the armory, slip aboard the
  shuttle, and make sure no loyal crew are alive on it when it lands. That means a fight in a small space, or emptying it
  before it docks.
- **Builds on:** `traitor_objectives.dm`, `apex/kill_planner.dm`, `bot_shuttle.dm`, `nuke_defence.dm`.
- **The crew's side:** Security guards the shuttle once it's called, and the crew boards in groups.
- **Pass:** the shuttle hijacked in some apex shifts and stopped in others: both outcomes seen.

## Order

Capstones depend on the gap work. Traitor objectives and Security come before the death factory and the hijack.
Silicons come before anything the AI should notice. Order in the queue: after the traitor-objective work, 1 -> 3 -> 2 ->
4 -> 5 -> 6 -> 7 -> 8 -> 9 -> 10. About 10-14 nights solo in all.
