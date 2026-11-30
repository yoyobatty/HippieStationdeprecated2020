# Capstone 1: bot miners fight the ash drake (2026-11-29 night)

Branch `megafauna` in `H:\HippieStationdeprecated2020-master\hb_megafauna` (off bm4/night f7d23800). Not pushed.

## What a bot miner does now

1. **Kit.** A "hunter" miner (skill 60+ and bold, or a powergamer, or apex) spends its mining points on what a player saves for: the
   accelerator's damage mod first, a survival medipen, a wormhole jaunter, the cooldown mod, then the scanner and first-aid kit. It fits
   each mod the way a player does: accelerator in one hand, mod clicked onto it. It shops at the outpost's vendor too.
2. **Finding one.** Miners note any boss they see and say where on the radio (the other miners hear it). A kitted hunter with no
   sighting takes a GPS off the outpost's rack; the bosses show on its screen as signals.
3. **The fight** (ash drake only; it walks away from the others). Hood up first. It keeps three tiles off, never next to it, and never
   stands still. Each tick it reads what a player can see or hear, after a reaction time set by skill:
   - the roar of the breath: off the three fire lines (at it, and 40 degrees either side)
   - the swoop's red circle: out of it, the short way
   - lava warnings, fireball marks, flames on the ground, the fire arena's safe tiles
   - corners: it prefers open ground
   It shoots between dodges, uses a medipen when hurt or overheating, and does not roll on the floor to put itself out while the drake is
   near (that drops the gun for six seconds). Badly hurt: the jaunter out if it has one; with none, it fights on, because nobody outruns
   the swoop.
4. **Loot.** It opens the chest where the drake fell, takes what was inside, picks up anything the fire burned off it (belt, ID), and
   heads home with it.

## Proof

- Gym "a bold miner with 1,000 points buys the accelerator's damage mod and fits it": before 0/12 (bought the scanner), after 12/12.
- Gym "a geared miner sees an ash drake, fights it…" (a measure, not in the full suite; 2 damage mods + cooldown mod, 2 medipens, explorer
  suit, skill 70): before 0/12 (10 killed by the drake, 2 never went), after 5/12 and 4/12 in two sets of 12: about 1 in 3, the capstone's
  bar. Winning fights take 60-100 game seconds and 40-50 bolts.
- Bot Shift batches with `bot-megafauna=1` (miners start with 3,500 points, the first one a hunter): 27 forty-minute shifts (mf1 3,
  mf2 12, mf3 12). Hunters bought and fitted mods in 9 shifts, read the GPS in 3, and set off on 11 hunts. **None reached a drake:**
  the drakes were 85 to 210 tiles away across rock and lava, and the walk there (the explorers' dig-through walk) gave up every time.
  So: no fight, no kill, no chest in a shift yet. No hunter died in a fight. Three hunters died of other things, each now fixed or
  guarded: a storm by the EVA door (the shelter fix below), a storm while wandering outside (not looked into, see "Not done"), and one
  who set out on 87 kPa of air and suffocated on the shuttle home (a hunt now needs 400 kPa in the tank). A boss it can't get to is left
  alone for 20 minutes (one miner started 9 hunts in a shift before that).

## Fixes found on the way

- tg drake.dm: the fire arena looked for `L.client`, so a bot never got its safe tiles and the drake healed 250 every arena.
- necropolis.dm: the tendril chest got dragged a tile while it opened, so the loot was out of reach ("nothing I could carry", mf1 run1).
- mining.dm storm shelter: the walk ended beside the roofed tile, not on it; a miner stood one step outside the EVA door until the storm
  burned her to death (mf1 run2).
- scenarios_science.dm: the old points scenario now pins an ordinary miner (a rolled hunter shops differently).

## Not done

- The long walk across Lavaland to a far boss: the next piece, and the one that gates shift results.
- Miners dying in ash storms while wandering outside the outpost (mf2 run with Blake Ferreira): seen, not fixed.

- Colossus, bubblegum, hierophant, legion, blood-drunk miner: no hunt (bots only flee them).
- Goliath-hide plates, the crusher, partners.
- Using the loot (lava staff, spectral blade).
