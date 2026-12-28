// Fighting: what a bot does once a fight is on (handle_combat(), bot_brain.dm). It used to be fists and a sidestep.
//
//  - It reaches for the heaviest thing on it or within arm's reach, and a dropped weapon doesn't stay dropped.
//  - On this server a disarm is the strongest thing in a melee (a quarter of them put somebody on the floor for 4 seconds,
//    species/disarm()), so a good third of its clicks are disarms, more against somebody armed. Anybody down gets kicked:
//    kicks never miss.
//  - Out of reach, a gun if it has one, and sometimes whatever's in its hand gets thrown.
//  - Somebody with a fire axe, against bare hands, is run away from, sooner the less nerve it has.
//
// Entry points: fight_in_reach(), pick_combat_intent(), reach_for_weapon(), try_attack_from_range() with try_shoot_at() and
//   try_throw_at(), the run_from goal, and look_out_for_bombers() with warn_of_bomber(). handle_combat() (bot_brain.dm) is what
//   calls them.

/// Force at which something in somebody's hand is a reason to run from them.
#define BOT_FIGHT_DANGEROUS_FORCE 15
/// Somebody it's running from this near at the end of the run is still after it.
#define BOT_CHASER_CLOSE 7
/// How far from a live tank bomb (a transfer valve) and from a live grenade is out of what it'll blow (bot_blast_radius())
#define BOT_TANK_BOMB_RADIUS 22
#define BOT_GRENADE_RADIUS 7
/// How long keep_clear waits out a bomb it's getting away from: as long as a fuse runs for something counting down (a saboteur's is two
/// minutes, goals/sabotage_bomb.dm), not long for anything else, and a moment first for the pin to come out
#define BOT_KEEP_CLEAR_FUSE_WAIT (150 SECONDS)
#define BOT_KEEP_CLEAR_IDLE_WAIT (20 SECONDS)
#define BOT_KEEP_CLEAR_PIN_WAIT (2 SECONDS)

/datum/bot_brain
	/// When it next looks for something to hit with.
	var/next_weapon_reach = 0

/// A two-handed weapon in the active hand wielded before a swing at a thing, the other hand cleared for it (into the bag, or down):
/// its force is half or less one-handed. An officer swung a fire axe one-handed at an alien egg for a minute (gym, 2026-11-29), and a
/// greytider's smash spree did the same at every window. TRUE if it's ready to swing.
/datum/bot_brain/proc/wield_for_swing(obj/item/W)
	var/obj/item/twohanded/two = W
	if(!istype(two) || two.wielded)
		return TRUE
	if(owner.get_active_held_item() != two)
		return FALSE
	var/obj/item/other = owner.get_inactive_held_item()
	if(other && !istype(other, /obj/item/twohanded/offhand))
		stow_or_drop(other)
	two.wield(owner)
	return two.wielded

/// The damage a swing with this item does: a wielded two-hander's wielded force, nothing for a thing that can't hurt anybody (or
/// an explosive lance, which is for a nanosuit only).
/proc/bot_weapon_force(obj/item/I)
	if(I.item_flags & (NOBLUDGEON|ABSTRACT) || istype(I, /obj/item/twohanded/spear/explosive)) //a lance is for a nanosuit only (goals/fight_the_suit.dm)
		return 0
	var/obj/item/twohanded/two = I //a fire axe, a spear: wielded before it's swung
	return istype(two) && two.force_wielded ? two.force_wielded : I.force

/// Gets something to hit with into its hands: from the bag, or within arm's reach. Nobody in a fight leaves a toolbox in
/// their backpack, or steps over the crowbar they just knocked out of somebody's hand.
/datum/bot_brain/proc/reach_for_weapon()
	if(world.time < next_weapon_reach)
		return
	next_weapon_reach = world.time + 4 SECONDS
	var/obj/item/melee/transforming/energy/sword/sword = find_carried_tool(/obj/item/melee/transforming/energy/sword)
	if(sword)
		if(!sword.active)
			INVOKE_ASYNC(src, PROC_REF(toggle_in_hand), sword)
		return
	var/obj/item/twohanded/in_hand = weapon_to_hand()
	if(in_hand)
		if(istype(in_hand) && in_hand.force_wielded && !in_hand.wielded) //a spear in one hand is half the weapon
			INVOKE_ASYNC(src, PROC_REF(ready_fireaxe), in_hand)
		return
	breach_kit_cache = null
	var/obj/item/best
	var/best_force = BOT_COMBAT_WEAPON_FORCE - 1
	for(var/atom/source in get_breach_kit())
		var/obj/item/I = source
		if(!istype(I) || QDELETED(I) || istype(I, /obj/item/gun))
			continue
		if(!is_carried(I) && (!isturf(I.loc) || get_dist(owner, I) > 1))
			continue
		var/force = bot_weapon_force(I)
		if(force > best_force)
			best = I
			best_force = force
	if(!best)
		return
	bot_log(src, "reaching for [best]")
	var/obj/item/twohanded/two = best
	if(istype(two) && two.force_wielded && is_carried(best))
		INVOKE_ASYNC(src, PROC_REF(ready_fireaxe), best)
	else if(is_carried(best))
		ready_in_hand(best)
	else
		INVOKE_ASYNC(src, PROC_REF(take_back), best)

/// One click at somebody within reach.
/datum/bot_brain/proc/fight_in_reach(mob/living/target)
	if(world.time - telemetry_last_pickup_time < 2) //just drawn (reach_for_weapon()): the swing is the next input, a beat later
		return
	owner.changeNext_move(CLICK_CD_MELEE)
	owner.face_atom(target)
	if(apex_melee(target)) //apex/combat.dm: shove them down, hit them while they're down
		return
	var/obj/item/weapon = fights_barehanded() ? null : weapon_to_hand() //goals/robust.dm
	var/intent = pick_combat_intent(target)
	if(weapon && (intent != INTENT_DISARM || !target.get_active_held_item())) //anything in hand is swung, unless what they're holding wants knocking away
		owner.a_intent = INTENT_HARM
		telemetry_clicked(target)
		weapon.melee_attack_chain(owner, target)
		bot_log(src, "hitting [target] with [weapon]")
		return
	owner.a_intent = intent
	telemetry_clicked(target)
	owner.UnarmedAttack(target, TRUE)
	bot_log(src, "attacking [target] ([owner.a_intent])")

/// Shoves as often as blows, the way a player on this server fights. Anybody on the floor just gets the boot.
/datum/bot_brain/proc/pick_combat_intent(mob/living/target)
	if(!(target.mobility_flags & MOBILITY_STAND) || isanimal(target)) //nothing to knock out of a beast's hands
		return INTENT_HARM
	if(plays_robust()) //goals/robust.dm: 91% of the clicks of the player it's modelled on were on harm
		return prob(10) ? INTENT_DISARM : INTENT_HARM
	var/obj/item/theirs = target.get_active_held_item()
	if(theirs && prob(theirs.force >= BOT_COMBAT_WEAPON_FORCE ? 60 : 40))
		return INTENT_DISARM
	return prob(35) ? INTENT_DISARM : INTENT_HARM

/// Whether it's worth seeing this one through to the end: they've got a real weapon, they're a killer or wrecking the place,
/// it isn't a person at all, or this bot is in real trouble.
/datum/bot_brain/proc/fight_is_serious(mob/living/foe)
	if(!ishuman(foe) || owner.health < owner.maxHealth * 0.4)
		return TRUE
	var/obj/item/theirs = foe.get_active_held_item()
	if(theirs?.force >= 10)
		return TRUE
	var/datum/bot_wanted/W = bot_get_wanted_entry(foe)
	return W && W.severity >= BOT_CRIME_MAJOR

/// A scuffle between crew is over once one side has plainly lost. Two of them kicked a cook to death in a bar over a
/// quarrel, twenty seconds from the first shove: he'd been on the floor for most of it. That's for somebody out to kill.
/datum/bot_brain/proc/fight_is_won(mob/living/foe)
	if(fight_is_serious(foe) || up_to_no_good() && istype(current_goal, /datum/bot_goal/traitor_kill))
		return FALSE
	if(foe.health > foe.maxHealth * 0.6)
		return FALSE
	if(prob(50))
		bot_say(owner, pick("Stay down.", "Had enough?", "That'll teach you.", "Stay out of my way.", "Don't try that again."))
	LAZYREMOVE(grudges, WEAKREF(foe))
	trouble_until = 0
	return TRUE

/// Whether foe is holding something this bot has no answer to.
/datum/bot_brain/proc/outmatched_by(mob/living/foe)
	// Bare hands in a nanosuit, or a gun: no fair fight with a toolbox. A traitor in one killed twenty of a crew in seven minutes, every one
	// of them stood toe to toe with it, because there was nothing in its hands to be outmatched by. The brave still stay (try_run_for_it()).
	// A gun that fires is the answer to a sword, whatever it weighs as a club (goals/security_tactics.dm find_usable_gun()); not to a
	// nanosuit, a bomb, or another gun
	if(foe && !bot_holds_gun(foe) && !bot_in_nanosuit(foe) && !bot_held_bomb(foe) && find_usable_gun())
		return FALSE
	if(bot_too_dangerous(foe)) //goals/security_tactics.dm
		return TRUE
	var/obj/item/theirs = foe?.get_active_held_item()
	if(!theirs || theirs.force < BOT_FIGHT_DANGEROUS_FORCE)
		return FALSE
	var/obj/item/mine = owner.get_active_held_item()
	return !mine || mine.force * 2 <= theirs.force

/// Share of its health at which this bot stops fighting and runs: the less nerve, the sooner.
/datum/bot_brain/proc/health_to_run_at()
	if(plays_robust()) //goals/robust.dm: it goes while there's still time, and it means to come back
		return 0.5
	return BOT_COMBAT_RUN_AT + (0.5 - nerve) * 0.5

/// Hurt past where it would run from a fight of its own (try_run_for_it(), bot_brain.dm). In one it can't get out of it still fights with all
/// it has (try_suit_kit() and all), but it doesn't go looking for one: not into somebody else's, and not after a nanosuit (bot_witness.dm,
/// goals/fight_the_suit.dm).
/datum/bot_brain/proc/badly_hurt()
	return owner.health <= owner.maxHealth * health_to_run_at()

/// How far from a beast it keeps moving away while the accelerator recharges (until it is a tile further than this)
#define BOT_FAUNA_KITE_RANGE 4

/// Lavaland's wildlife, the way a miner takes it on: the accelerator, point blank if need be, a step back while it recharges, and back
/// to the shuttle once it's going badly. Four explorers died in one shift each stood toe to toe with a watcher, one shot and then their
/// fists, from full health to dead. Without a gun it's the ordinary fight (or the ordinary run for it).
/// The legion (or hivelord) a skull came out of, when there's one in sight to shoot: the skulls die of themselves in ten seconds and it makes
/// more every few, so shooting them one at a time is a fight with no end. A miner shot eleven skulls in four seconds, two or three always on
/// it, and was beaten to death without a shot at the legion (Bot Shift mfboss3 run4, Jamie Novak). A player shoots the legion.
/datum/bot_brain/proc/fauna_spawner_for(mob/living/simple_animal/hostile/asteroid/beast)
	if(!istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelordbrood))
		return beast
	var/mob/living/simple_animal/hostile/asteroid/hivelord/best
	for(var/mob/living/simple_animal/hostile/asteroid/hivelord/H in view(BOT_SIGHT_RANGE, owner))
		if(H.stat == CONSCIOUS && !fauna_futile(H) && (!best || get_dist(owner, H) < get_dist(owner, best)))
			best = H
	return best || beast

/// A legion (or hivelord) not to be walked up to, one of a pack (legion_pack()). A lone one is walked up to and shot however hurt the bot is.
/// Kept off when hurt, a miner swatted a lone legion's skulls for ten seconds at a time from just out of the bolt's reach, and it never died
/// (gym, 2026-12-10).
/datum/bot_brain/proc/keep_off_legions(mob/living/beast)
	return istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelord) && legion_pack(beast)

/// More than one legion at it. Another of them on its feet in sight besides `beast`, or with no legion in sight, three skulls or more on
/// the bot, two tiles off at most. One legion sends a skull every two seconds, and with them swatted as they come it seldom has more than
/// one or two on it. Skulls round the legion itself don't count, they bunch there as they come out.
/datum/bot_brain/proc/legion_pack(mob/living/beast)
	for(var/mob/living/simple_animal/hostile/asteroid/hivelord/other in view(BOT_SIGHT_RANGE, owner))
		if(other != beast && other.stat == CONSCIOUS)
			return TRUE
	// The skulls count only when the legion sending them is out of sight. Three of one legion's own skulls on a miner at 70 sent it running
	// from a legion one shot from dead, and fifteen seconds went by before its next shot (gym, 2026-12-10).
	if(istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelord))
		return FALSE
	var/skulls = 0
	for(var/mob/living/simple_animal/hostile/asteroid/hivelordbrood/skull in view(2, owner))
		if(skull.stat == CONSCIOUS && ++skulls >= 3)
			return TRUE
	return FALSE

/// A legion's skull a step off, swatted with whatever's in hand: a blow of five kills one, and the accelerator's bolt is kept for the legion.
/// The skulls come every two seconds, as fast as it recharges, so a miner shooting each one as it came never had a shot at the legion
/// (gym, 2026-12-09). TRUE if it swung.
/datum/bot_brain/proc/swat_skull()
	if(world.time < owner.next_move || owner.incapacitated())
		return FALSE
	var/obj/item/held = owner.get_active_held_item()
	if(!held || held.force < 5)
		return FALSE
	for(var/mob/living/simple_animal/hostile/asteroid/hivelordbrood/skull in range(1, owner))
		if(skull.stat == CONSCIOUS && owner.Adjacent(skull))
			owner.changeNext_move(CLICK_CD_MELEE)
			owner.face_atom(skull)
			owner.a_intent = INTENT_HARM
			telemetry_clicked(skull)
			held.melee_attack_chain(owner, skull)
			bot_log(src, "swatting [skull] with [held]")
			return TRUE
	return FALSE

/// Out by the wormhole jaunter it carries. The wormhole opens beside it and it steps in (step_into_jaunt()). TRUE if the jaunter went off.
/datum/bot_brain/proc/jaunt_out(why)
	var/obj/item/wormhole_jaunter/J = find_carried_tool(/obj/item/wormhole_jaunter)
	if(!J || owner.incapacitated() || !J.turf_check(owner) || !ready_in_hand(J))
		return FALSE
	bot_log(src, "jaunting out: [why], at [owner.health] health")
	// The valve shut on a tank that's nearly out. The jaunt leaves it stunned for six seconds on the station, where the air's fine. A hunter
	// that went in on 55 kPa lay there breathing the last of it and choked (Bot Shift, 2026-12-12).
	var/obj/item/tank/internals/tank = owner.internal
	if(tank && tank_running_out())
		tank.toggle_internals(owner)
	stop_pursuit()
	J.attack_self(owner)
	jaunt_until = world.time + 3 SECONDS
	addtimer(CALLBACK(src, PROC_REF(step_into_jaunt)), 2)
	return TRUE

/datum/bot_brain/var/jaunt_until = 0
/datum/bot_brain/var/jaunt_clicked_at = 0

/// Its jaunt tunnel, open beside it in the few seconds it has to get in, or null
/datum/bot_brain/proc/jaunt_open()
	if(world.time >= jaunt_until)
		return null
	return locate(/obj/effect/portal/jaunt_tunnel) in range(2, owner)

/// Into the jaunt tunnel it's just opened, a step at a time till it's through or the tunnel's gone
/datum/bot_brain/proc/step_into_jaunt()
	if(QDELETED(owner) || world.time > jaunt_until)
		return
	var/obj/effect/portal/jaunt_tunnel/T = locate() in range(2, owner)
	if(!T)
		return
	if(!owner.incapacitated())
		// It clicks the tunnel when the step won't go, with something stood on its tile or the tunnel under it. A legion's skull on the
		// tunnel's tile kept a miner out of it, and the legions killed it right there (Bot Shift night8 run4, Sasha Brennan).
		var/next_to = owner.Adjacent(T)
		var/stuck = get_turf(T) == get_turf(owner) || (next_to && !owner.Move(get_step_towards(owner, T), get_dir(owner, T)))
		if(stuck && world.time >= jaunt_clicked_at + 1 SECONDS)
			jaunt_clicked_at = world.time
			INVOKE_ASYNC(src, PROC_REF(use_atom), T)
		else if(!next_to)
			owner.Move(get_step_towards(owner, T), get_dir(owner, T))
	addtimer(CALLBACK(src, PROC_REF(step_into_jaunt)), 2)

/datum/bot_brain/proc/fight_fauna(mob/living/simple_animal/hostile/asteroid/beast)
	beast = fauna_spawner_for(beast)
	// Its jaunt tunnel is open beside it. It waits for the step in and leaves the fight alone.
	if(jaunt_open())
		return TRUE
	// Already digging its way off from them (drill_away_from()), it keeps at it. Each look tried a run on foot first, which dropped the tunnel
	// and found no way past them, and a miner by two goliaths started its tunnel over three times (gym, 2026-12-10).
	var/datum/bot_goal/trek_to/digging = current_goal
	if(istype(digging) && digging.getaway && world.time < digging.getaway_until)
		return TRUE
	// Back to the shuttle at half health, a miner; sooner, anybody who isn't one (an explorer out from the station), who's
	// less to fight with and less idea how. Legions, watchers and goliaths had one or two of them a batch, early on.
	// Two goliaths on it is a fight nobody wins with an accelerator: one holds, the other beats (fauna_after2: 5 of 12 fauna deaths were
	// miners stood fighting two at once, from full health to dead in seconds). Out of it while it's still on its feet.
	var/goliaths = 0
	for(var/mob/living/simple_animal/hostile/asteroid/goliath/G in view(6, owner))
		if(G.stat == CONSCIOUS)
			goliaths++
	var/outnumbered = goliaths >= 2
	// A pack of legions too, once it's hurt. Their skulls come thick, and a miner that waited for half health had two seconds left to get
	// going in (gym, 2026-12-10).
	var/legions = istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelord) || istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelordbrood)
	var/pack = legions && owner.health < owner.maxHealth * 0.75 && legion_pack(beast)
	if((outnumbered || pack || owner.health <= owner.maxHealth * max(is_miner() ? 0.5 : 0.7, health_to_run_at())) && world.time >= next_run_for_it)
		// Off again a few seconds on if they're still at it. A miner's run from the legions ended with their skulls still on it, and the
		// half minute it had to wait for another was the rest of its life (gym, 2026-12-10).
		next_run_for_it = world.time + 5 SECONDS
		bot_say(owner, outnumbered ? pick("Two of them, nope.", ";Goliaths, a pair of them, I'm off.", "Not both of you.") : pack ? pick("Too many skulls, I'm out.", ";Bunch of legions out here, heading back.", "Nope, not all of you.") : pick("Nope, nope, nope.", "Too much, I'm out.", "Back to the shuttle!", ";Getting chewed up out here, heading back."))
		// The jaunter, if it carries one, once it's badly hurt or a pack's on it. A miner at 29 health with four watchers on it dug into the
		// rock, stopped to put its jaunter in its bag for a tank, and was dead a second later (Bot Shift night7 run7, Devon Whitfield).
		if((owner.health <= owner.maxHealth * 0.4 || ((outnumbered || pack) && owner.health <= owner.maxHealth * 0.6)) && jaunt_out("hurt, [beast] at me"))
			return TRUE
		// Into the rock, a miner's way out: a goliath's tentacles come up wherever it can see, and a tunnel a few tiles in is out of its
		// sight, where running across the open ground was in it the whole way (the user's ruling, 2026-11-30: miners drill out of a
		// fight they can't win)
		// But with one a step off, its blows come every couple of seconds while the tunnel's dug a rock at a time: in a pocket it had dug, two
		// goliaths beside it beat a miner to death long before it was through (Bot Shift mfboss3 run2, Sam Delacroix; gym). A goliath walks a
		// tile in four seconds, so out on foot first where there's open ground to go, and into the rock from out of their reach.
		if((goliath_in_reach() || world.time < broke_out_until) && run_on_foot_from(beast))
			return TRUE
		if(goliath_in_reach() && break_out_from(beast))
			return TRUE
		// A boss close as well (a watcher at a hunter mid-fight): away from the boss, which kills quicker. A hunter ran from a watcher to a
		// spot three tiles from the hierophant (Bot Shift mfboss3 run12, Dana Petrov).
		var/mob/living/boss = boss_near(owner, 9)
		if(boss)
			run_from(boss, "hurt, [beast] at me and [boss] close")
			return TRUE
		// Not into the rock from legions. Their skulls come down the tunnel after it, and a hurt miner that dug in from them was bitten to
		// death in there (Bot Shift mfdeath1 run1, Shay Okonkwo)
		if(!legions && drill_away_from(beast))
			return TRUE
		run_from(beast, "hurt, and [beast] is still at me")
		return TRUE
	var/obj/item/gun/energy/kinetic_accelerator/KA = find_carried_tool(/obj/item/gun/energy/kinetic_accelerator)
	if(!KA)
		// Nothing to fight a goliath with: it hits for 25 and holds whoever it grabs, and the live run had miners with no accelerator going at one
		// with a flashlight. Away, for the outpost, the way a hurt one goes (run_from() takes it that way on Lavaland).
		if(istype(beast, /mob/living/simple_animal/hostile/asteroid/goliath))
			if(world.time >= next_run_for_it && !istype(current_goal, /datum/bot_goal/run_from))
				next_run_for_it = world.time + 30 SECONDS
				bot_say(owner, pick("No gun, no way.", "Not with this, I'm out.", "Back to the outpost!", ";A goliath and nothing to shoot it with, heading back."))
				run_from(beast, "nothing to fight [beast] with")
			return TRUE
		return FALSE
	// Nothing to keep away from in a beast that does no harm (a goldgrub: no claws, no shot, it only runs and burrows): it's walked up to
	// and shot, with no stepping back between shots. A miner danced three tiles back and forth for a minute of a shift shooting one
	// (Bot Shift batch w3b, 2026-11-30).
	var/harmless = beast.melee_damage_upper <= 0 && !beast.ranged
	// Between shots the accelerator recharges for a second and a half: it keeps moving, away from the beast, as a player does, instead of
	// standing there for its tentacles (range seven) and its fists (a goliath's shot-down cooldown is a second a hit). The shot is from three
	// tiles, and a step in again when it's ready.
	if(!harmless && !KA.can_shoot() && get_dist(owner, beast) <= BOT_FAUNA_KITE_RANGE && world.time >= next_fauna_step)
		if(fauna_kite_step(beast, KA))
			return TRUE
	// Not let close: a goliath's tentacles hold whoever they come up under, and one that's next to them beats them while they're held - a
	// miner shooting one point blank was beaten to death in twenty seconds. From three tiles off, held is all it is: they're slow. A step
	// back keeps them there, and the shot comes between steps. (Running from them instead left a goliath stood in the only tunnel home,
	// and the miner behind it ran out of air.)
	var/reach = bot_ka_range(KA)
	if(!harmless && get_dist(owner, beast) <= 2 && world.time >= next_fauna_step)
		var/turf/shot_from = fauna_shot_tile(beast, reach)
		// Two tiles off with no tile three off to shoot from, as in a tunnel on the diagonal, it shoots from here. Stepping back put it
		// where the bolt falls short, and the step in came straight after.
		if(shot_from || get_dist(owner, beast) < 2 || !KA.can_shoot())
			next_fauna_step = world.time + 6
			stop_pursuit()
			var/turf/was = get_turf(owner)
			if(shot_from)
				step_towards(owner, shot_from)
			else
				step_back_from(beast)
			if(get_turf(owner) != was)
				return TRUE
	// Ready to shoot, and too far for the shot to get there: the accelerator's bolt goes three tiles and stops, and the bot fired from five and
	// seven tiles off at a goliath that wasn't scratched. A step in to three, when it comes to that.
	// Not in among a pack of legions for a shot at one (keep_off_legions()). Their skulls come thicker the nearer it is, and a miner at 60 that
	// stepped in to shoot one of three was bitten down in the swarm (gym, 2026-12-09). From where it is, the skulls swatted as they come.
	if(KA.can_shoot() && !bot_bolt_reaches(owner, beast, reach) && world.time >= next_fauna_step && !keep_off_legions(beast))
		if(fauna_close_step(beast, KA, reach))
			return TRUE
	// The legion first when it's in the bolt's reach. Swatting each skull as it came, a miner never got its next shot off at a legion three
	// tiles off, and the legion lived out the fight on 35 health (gym, 2026-12-10)
	if(istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelord) && KA.can_shoot() && get_dist(owner, beast) <= 3)
		if(world.time >= owner.next_move && try_shoot_at(beast))
			return TRUE
		watch_for_shot_at(beast, KA)
	if(swat_skull())
		return TRUE
	if(try_shoot_at(beast))
		return TRUE
	// The legion's skulls between it and the shot: the bolt stops at the first, so the nearest of them, which one bolt kills
	if(istype(beast, /mob/living/simple_animal/hostile/asteroid/hivelord))
		var/mob/living/simple_animal/hostile/asteroid/hivelordbrood/skull
		for(var/mob/living/simple_animal/hostile/asteroid/hivelordbrood/B in view(3, owner))
			if(B.stat == CONSCIOUS && (!skull || get_dist(owner, B) < get_dist(owner, skull)))
				skull = B
		if(skull && try_shoot_at(skull))
			return TRUE
	return TRUE

/datum/bot_brain
	/// A watch_for_shot_at() is going
	var/watching_for_shot = FALSE

/// The accelerator is charged and the legion in the bolt's reach, but a skull's in the line or the last swing isn't done. It shoots the
/// moment the line's clear, as a player clicks it, and swats a skull that comes up beside it meanwhile. Left to the next look a second on,
/// there was always another skull in the way by then. A miner swatted skull after skull with the legion three tiles off on 35 health and
/// fired once in twenty seconds (gym, 2026-12-10). It doesn't fire through the skulls. They come out on the legion's own tile and walk
/// down the line at the bot, and shots that way killed the newest skull every time and left the legion untouched.
/datum/bot_brain/proc/watch_for_shot_at(mob/living/beast, obj/item/gun/energy/kinetic_accelerator/KA)
	set waitfor = FALSE
	if(watching_for_shot)
		return
	watching_for_shot = TRUE
	for(var/i in 1 to 20)
		sleep(1)
		if(QDELETED(owner) || QDELETED(beast) || QDELETED(KA) || beast.stat == DEAD || owner.incapacitated() || !KA.can_shoot() || get_dist(owner, beast) > 3)
			break
		if(world.time < owner.next_move)
			continue
		if(has_clear_shot(beast))
			if(try_shoot_at(beast))
				break
			continue
		swat_skull()
	watching_for_shot = FALSE

/datum/bot_brain
	var/next_fauna_step = 0
	/// Bumped for each kite so that an old one's follow-ups stop
	var/fauna_kite_chain = 0

/// A goliath on its feet a step off, that can get at it (not behind a window): its blows are 25 a time.
/datum/bot_brain/proc/goliath_in_reach()
	for(var/mob/living/simple_animal/hostile/asteroid/goliath/G in range(1, owner))
		if(G.stat == CONSCIOUS && owner.Adjacent(G))
			return TRUE
	return FALSE

/// Out over open ground from the beast, if there's ground to go over: somewhere four tiles or more from it, without a door. TRUE if it's off.
/datum/bot_brain/proc/run_on_foot_from(mob/living/beast)
	// Ground it gets to without passing by the beast. The flood went through the beast's own tile, and its only way off was past it.
	var/turf/out = furthest_open_floor_from(beast, 8, 2)
	if(!out || get_dist(out, beast) < 4)
		return FALSE
	return run_from(beast, "[beast] a step off: out over the open ground")

/// A tunnel dug away from the beast, a few tiles into the rock beside it, with the pick or the accelerator (head_for_ruin digs: goals/
/// megafauna.dm trek_to). Only where there's rock to go into on the far side of it from the beast. TRUE if it's on its way.
/datum/bot_brain/proc/drill_away_from(mob/living/beast)
	if(!on_lavaland() && !gym_run)
		return FALSE
	if(storm_keeps_me_in()) //a tunnel dug out of the rock is under the sky
		return FALSE
	if(!find_carried_tool(/obj/item/pickaxe) && !find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
		return FALSE
	var/turf/here = get_turf(owner)
	var/away_dir = get_dir(beast, owner)
	var/turf/best
	for(var/d in list(away_dir, turn(away_dir, 45), turn(away_dir, -45), turn(away_dir, 90), turn(away_dir, -90)))
		var/turf/next = get_step(here, d)
		if(!ismineralturf(next) || istype(next, /turf/closed/mineral/gibtonite))
			continue
		var/turf/end = next
		for(var/i in 1 to 3)
			var/turf/further = get_step(end, d)
			// Nor on through what no pick gets through (space past the rock, a wall that won't break): a miner by the edge of the gym's room set
			// off to dig to a tile of space, found no way, and stood digging the one rock while legions' skulls bit it (gym, 2026-12-09)
			if(!further || bot_turf_is_deadly(further) || ground_kind_now(further) == GROUND_BLOCKED)
				break
			end = further
		if(get_dist(end, beast) > get_dist(here, beast))
			best = end
			break
	if(!best)
		return FALSE
	var/datum/bot_goal/trek_to/dig = new(best)
	dig.never_rests = TRUE
	dig.getaway = TRUE
	dig.getaway_until = world.time + 20 SECONDS
	state_before_combat = null
	drop_goals("drilling away from [beast]")
	if(!assign_goal(dig))
		return FALSE
	bot_log(src, "into the rock away from [beast], to [bot_coord(best)]")
	bot_tally("drilled away from fauna")
	return TRUE

/datum/bot_brain
	/// Through the side of a pocket (break_out_from()): off over the open ground at the next look
	var/broke_out_until = 0

/// Out of a pocket through its side, with goliaths at its mouth: the one rock beside it that opens on to the open ground, clear of their
/// reach, dug through and then off over the ground the moment it's through (trek_to on_success()). A tunnel straight back into the rock was a dead
/// end. Their tentacles came up under the miner in it with nowhere to step but back beside them, and the gym's pocket cases lost most
/// runs that way (night 2026-12-10). TRUE if it's digging.
/datum/bot_brain/proc/break_out_from(mob/living/beast)
	if(!on_lavaland() && !gym_run)
		return FALSE
	if(storm_keeps_me_in())
		return FALSE
	if(!find_carried_tool(/obj/item/pickaxe) && !find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
		return FALSE
	var/turf/here = get_turf(owner)
	var/list/goliaths = list()
	for(var/mob/living/simple_animal/hostile/asteroid/goliath/G in range(8, owner))
		if(G.stat == CONSCIOUS)
			goliaths += G
	var/turf/best_rock
	var/best_score
	for(var/d in GLOB.cardinals)
		var/turf/rock = get_step(here, d)
		if(ground_kind_now(rock) != GROUND_ROCK)
			continue
		for(var/turf/open/out in orange(1, rock))
			if(out == here || ground_kind_now(out) != GROUND_OPEN || is_blocked_turf(out, TRUE) || !step_goes(rock, out))
				continue
			var/nearest = INFINITY
			for(var/mob/living/G as anything in goliaths)
				nearest = min(nearest, get_dist(out, G))
			if(nearest < 2 || bot_ways_off(out) < 4)
				continue //in their reach, or another pocket
			var/score = min(nearest, 6) * 2 + bot_ways_off(out)
			if(!best_rock || score > best_score)
				best_rock = rock
				best_score = score
	if(!best_rock)
		return FALSE
	var/datum/bot_goal/trek_to/dig = new(best_rock)
	dig.never_rests = TRUE
	dig.getaway = TRUE
	dig.getaway_until = world.time + 8 SECONDS
	dig.breaking_out_from = WEAKREF(beast)
	state_before_combat = null
	drop_goals("breaking out from [beast]")
	if(!assign_goal(dig))
		return FALSE
	broke_out_until = world.time + 15 SECONDS //and off over the ground once through, in their reach or not
	bot_log(src, "out through the side of the pocket from [beast], by [bot_coord(best_rock)]")
	bot_tally("broke out from fauna")
	return TRUE

/// One step away from the beast while the accelerator recharges, and the next a few deciseconds on for as long as it does: the brain ticks once a
/// second, which is one step of the second and a half the recharge takes.
/datum/bot_brain/proc/fauna_kite_step(mob/living/simple_animal/hostile/asteroid/beast, obj/item/gun/energy/kinetic_accelerator/KA, chain)
	if(QDELETED(owner) || QDELETED(beast) || QDELETED(KA) || owner.incapacitated() || beast.stat != CONSCIOUS)
		return FALSE
	if(chain && chain != fauna_kite_chain)
		return FALSE //another kite has taken over
	if(KA.can_shoot() || get_dist(owner, beast) > BOT_FAUNA_KITE_RANGE)
		return FALSE //ready to shoot again, or far enough off
	next_fauna_step = world.time + 3
	stop_pursuit()
	var/turf/was_kiting = get_turf(owner)
	var/turf/back = fauna_kite_tile(beast)
	if(back)
		step_towards(owner, back)
	if(get_turf(owner) == was_kiting)
		fauna_sidestep(beast) //against a wall or in a corner: along it to more room
	if(get_turf(owner) == was_kiting)
		bot_log_verbose(src, "kiting: no step back from [beast] at [bot_coord(was_kiting)], [get_dist(owner, beast)] tiles off")
		return FALSE
	bot_log_verbose(src, "kiting: a step back from [beast], [get_dist(owner, beast)] tiles off[chain ? "" : " (the first)"]")
	if(!chain)
		chain = ++fauna_kite_chain
	addtimer(CALLBACK(src, PROC_REF(fauna_kite_step), beast, KA, chain), 3)
	return TRUE

/// One step in toward the beast for a shot, and the next a few deciseconds on till the bolt reaches it. The brain ticks once a second, and at a
/// step a second a miner closing on a legion two tiles out of reach was bitten down by its skulls on the way (gym, 2026-12-11).
/datum/bot_brain/proc/fauna_close_step(mob/living/simple_animal/hostile/asteroid/beast, obj/item/gun/energy/kinetic_accelerator/KA, reach, chain)
	if(QDELETED(owner) || QDELETED(beast) || QDELETED(KA) || owner.incapacitated() || beast.stat != CONSCIOUS || !KA.can_shoot() || jaunt_open())
		return FALSE
	if(chain && (chain != fauna_kite_chain || pursuing_kind))
		return FALSE //another kite or step in has taken over, or it's walking off somewhere
	if(bot_bolt_reaches(owner, beast, reach))
		if(chain)
			watch_for_shot_at(beast, KA)
		return FALSE
	next_fauna_step = world.time + 3
	stop_pursuit()
	var/turf/closing = get_turf(owner)
	var/turf/ahead = fauna_shot_tile(beast, reach) || get_step_towards(owner, beast)
	// Not on to a tentacle that's showing (step_back_from(), goals/security_tactics.dm), out into the storm, or into lava. A miner stepped in
	// on to lava for its shot at a goliath and burned to death rolling there (Bot Shift night6 run1, Corey Ishikawa).
	if(ahead && !bot_tentacle_at(ahead) && !storm_shuts_out(ahead) && !bot_turf_is_deadly(ahead) && bot_diagonal_clear(closing, ahead))
		step_towards(owner, ahead)
	if(get_turf(owner) == closing)
		return FALSE
	if(!chain)
		chain = ++fauna_kite_chain
	addtimer(CALLBACK(src, PROC_REF(fauna_close_step), beast, KA, reach, chain), 3)
	return TRUE

/// The kite's step away from a beast: of the tiles beside it no nearer the beast and clear (nothing standing there, not deadly, no tentacle
/// showing, nor on the tile a diagonal step goes over), the best for being further off and having ways off it (bot_ways_off(),
/// goals/mining.dm), a tile further off counting as two ways; null if none beats where it stands. Straight back (step_back_from()) took a
/// miner into the corner of a tendril's room beside the tendril, two ways off it, and a goliath's tentacles came up on both and held it there
/// (gym, night 2026-12-05). A player kiting keeps out of corners.
/datum/bot_brain/proc/fauna_kite_tile(mob/living/beast)
	var/turf/here = get_turf(owner)
	if(!here)
		return null
	var/here_dist = get_dist(here, beast)
	var/best_score = 2 * here_dist + bot_ways_off(here)
	var/turf/best
	var/kept_in = storm_keeps_me_in()
	for(var/turf/open/T in orange(1, here))
		var/dist = get_dist(T, beast)
		if(dist < here_dist || is_blocked_turf(T) || bot_turf_is_deadly(T) || bot_tentacle_at(T) || !bot_diagonal_clear(here, T) || storm_shuts_out(T, kept_in))
			continue
		var/score = 2 * dist + bot_ways_off(T)
		if(score > best_score)
			best = T
			best_score = score
	return best

/// How many tiles the accelerator's bolt flies before it stops, range modkits counted (kinetic_accelerator.dm).
/proc/bot_ka_range(obj/item/gun/energy/kinetic_accelerator/KA)
	var/obj/item/projectile/kinetic/bolt = /obj/item/projectile/kinetic
	. = initial(bolt.range)
	for(var/obj/item/borg/upgrade/modkit/range/M in KA?.modkits)
		. += M.modifier

/// Whether a bolt shot from `from` gets into `target`'s tile. It flies its tiles in a straight line, and three tiles off on the diagonal is
/// more than four tiles away. Miners fired from spots like that and missed, 35 of 127 shots from three tiles off (Bot Shift night6).
/proc/bot_bolt_reaches(atom/from, atom/target, reach)
	var/dx = abs(target.x - from.x)
	var/dy = abs(target.y - from.y)
	var/far = max(dx, dy)
	if(!far)
		return TRUE
	var/near = min(dx, dy)
	// The line crosses into the target's tile half a tile before its middle
	return (far - 0.5) * sqrt(1 + (near / far) ** 2) <= reach

/// A tile to shoot the beast from, here or one beside it: three tiles off it or more, in the bolt's reach (bot_bolt_reaches()), clear the
/// way fauna_kite_tile() wants it, and the one with the most ways off. Null if there's none.
/datum/bot_brain/proc/fauna_shot_tile(mob/living/beast, reach)
	var/turf/here = get_turf(owner)
	if(!here)
		return null
	var/kept_in = storm_keeps_me_in()
	var/turf/best
	var/best_ways = -1
	for(var/turf/open/T in range(1, here))
		if(get_dist(T, beast) < 3 || !bot_bolt_reaches(T, beast, reach))
			continue
		if(T != here && (is_blocked_turf(T) || bot_turf_is_deadly(T) || bot_tentacle_at(T) || !bot_diagonal_clear(here, T) || storm_shuts_out(T, kept_in)))
			continue
		var/ways = bot_ways_off(T) + (T == here)
		if(ways > best_ways)
			best = T
			best_ways = ways
	return best

/// Whether a step from `start` to the tile `dest` beside it goes over nothing deadly and no tentacle showing. A diagonal step is made as two
/// (/atom/movable/Move(): the north or south one first, the east or west one first if that's blocked), and the tile between is stood on.
/proc/bot_diagonal_clear(turf/start, turf/dest)
	var/step_dir = get_dir(start, dest)
	if(!(step_dir & (step_dir - 1)))
		return TRUE
	var/turf/between = get_step(start, step_dir & (NORTH|SOUTH))
	if(!between || is_blocked_turf(between))
		between = get_step(start, step_dir & (EAST|WEST))
	return between && !bot_turf_is_deadly(between) && !bot_tentacle_at(between)

/// Backed against a wall or into a corner, where no step gets it further from the beast: a step along it to the tile beside it with the most
/// ways off (bot_ways_off(), goals/mining.dm), no nearer the beast and no tentacle showing, if that has more than here. Kiting goliaths in the
/// corner of a tendril's room, miners stood a tile from one shooting and were beaten to death there (gym, night 2026-12-05); a player walks
/// out along the wall past a beast that takes four seconds over a tile.
/datum/bot_brain/proc/fauna_sidestep(mob/living/beast)
	var/turf/here = get_turf(owner)
	if(!here)
		return FALSE
	var/here_dist = get_dist(here, beast)
	var/best_ways = bot_ways_off(here)
	var/turf/best
	var/kept_in = storm_keeps_me_in()
	for(var/turf/open/T in orange(1, here))
		if(get_dist(T, beast) < here_dist || is_blocked_turf(T, TRUE) || bot_turf_is_deadly(T) || bot_tentacle_at(T) || storm_shuts_out(T, kept_in))
			continue
		var/ways = bot_ways_off(T)
		if(ways > best_ways)
			best = T
			best_ways = ways
	if(!best)
		return FALSE
	owner.Move(best, get_dir(here, best))
	if(get_turf(owner) == here)
		return FALSE
	bot_log_verbose(src, "kiting: along the wall from [beast], to [bot_coord(best)] ([best_ways] ways off)")
	return TRUE

/// Somebody out of reach and still a threat: shot if it has a gun, or sometimes pelted with what's in its hand.
/datum/bot_brain/proc/try_attack_from_range(mob/living/target)
	var/dist = get_dist(owner, target)
	if(bot_wizard && dist <= BOT_SIGHT_RANGE && (wizard_escape() || wizard_cast_at(target))) //goals/wizard.dm
		return TRUE
	if(dist < 2 || dist > BOT_SIGHT_RANGE)
		return FALSE
	if(try_shoot_at(target))
		return TRUE
	return dist <= 4 && try_throw_at(target)

/// A shot at this target with a loaded gun it's carrying (it reloads if they're all empty), in hand and with a clear line, at a
/// player's pace (shot_interval()). Puts it on harm intent and keeps firing on them (keep_firing_on()). TRUE if it fired or
/// reloaded.
/datum/bot_brain/proc/try_shoot_at(mob/living/target)
	if(world.time < next_taser_time)
		return FALSE
	var/obj/item/gun/G = find_carried_tool(/obj/item/gun)
	if(G && (!G.can_shoot() || !bot_gun_shoots_others(G))) //the first one it found is empty, or fires at nobody else: another that will
		G = null
		for(var/obj/item/gun/other in owner.GetAllContents())
			if(other.can_shoot() && bot_gun_shoots_others(other))
				G = other
				break
	if(!G)
		return reload_a_gun()
	if(!has_clear_shot(target) || !bot_shot_reaches(G, owner, target) || !ready_in_hand(G) || tank_in_the_line(G, target))
		return FALSE
	owner.a_intent = INTENT_HARM
	owner.face_atom(target)
	owner.changeNext_move(CLICK_CD_RANGE)
	next_taser_time = world.time + shot_interval(G) //foundation/gunfight.dm: at a player's pace, not once a decision
	bot_log(src, "firing [G] at [target] (dist [get_dist(owner, target)])")
	INVOKE_ASYNC(G, TYPE_PROC_REF(/obj/item/gun, afterattack), target, owner, FALSE, null)
	keep_firing_on(target, "combat")
	return TRUE

/// Whether the round in G gets as far as the target. A taser's bolt stops after seven tiles and a plasma cutter's after four or five,
/// counted along its line, so six tiles off on the diagonal is out of a taser's reach (bot_bolt_reaches()). The accelerator's range
/// mods only go on as it fires, and its fights check its reach themselves (bot_ka_range()).
/proc/bot_shot_reaches(obj/item/gun/G, atom/from, atom/target)
	var/obj/item/projectile/P = G.chambered?.BB
	if(!P || istype(G, /obj/item/gun/energy/kinetic_accelerator))
		return TRUE
	return bot_bolt_reaches(from, target, P.range)

/// Whether G fires at anybody but whoever holds it. A Russian revolver's mechanism won't let it, and a miner with the cursed one off a
/// Lavaland ruin pulled the trigger at a watcher a hundred times in nine seconds (Bot Shift night4 run10, Harper Nwosu). The reverse
/// revolver shoots whoever pulls the trigger.
/proc/bot_gun_shoots_others(obj/item/gun/G)
	return !istype(G, /obj/item/gun/ballistic/revolver/russian) && !istype(G, /obj/item/gun/ballistic/revolver/reverse)

/datum/bot_brain
	var/next_reload_time = 0

/// Out of rounds, with a magazine for the gun on it: the magazine into the other hand and onto the gun, which swaps it for the spent
/// one (a tactical reload, ballistic.dm attackby()), and the spent one goes on the floor. Nothing reloaded before: a bot fired one
/// magazine and was done with the gun, an operative's pistol included. Guns loaded a round at a time (revolvers, pump shotguns) aren't.
/datum/bot_brain/proc/reload_a_gun()
	if(world.time < next_reload_time)
		return FALSE
	var/list/carried = owner.GetAllContents()
	for(var/obj/item/gun/ballistic/G in carried)
		if(G.can_shoot() || G.internal_magazine || G.bolt_type == BOLT_TYPE_NO_BOLT)
			continue
		var/obj/item/ammo_box/magazine/fresh
		for(var/obj/item/ammo_box/magazine/M in carried)
			if(M != G.magazine && istype(M, G.mag_type) && M.ammo_count())
				fresh = M
				break
		if(!fresh)
			continue
		next_reload_time = world.time + 2 SECONDS
		if(!ready_in_hand(G))
			return FALSE
		var/obj/item/other = owner.get_inactive_held_item()
		if(other && other != fresh && !put_away(other))
			return FALSE
		if(!(fresh in owner.held_items) && !owner.put_in_inactive_hand(fresh))
			return FALSE
		owner.changeNext_move(CLICK_CD_MELEE)
		G.attackby(fresh, owner)
		for(var/obj/item/ammo_box/magazine/spent in owner.held_items)
			if(!spent.ammo_count())
				owner.dropItemToGround(spent)
		bot_log(src, "reloaded [G]: [G.can_shoot() ? "ready" : "still not firing"]")
		return TRUE
	return FALSE

/// A throw of the thing in its active hand, if it's the sort of thing that hurts when thrown and there's a clear line (a chance
/// by temper). TRUE if it threw.
/datum/bot_brain/proc/try_throw_at(mob/living/target)
	var/obj/item/I = owner.get_active_held_item()
	if(!I || I.throwforce < 10 || HAS_TRAIT(I, TRAIT_NODROP) || !prob(20 + temper * 30) || !has_clear_shot(target, null, TRUE))
		return FALSE
	if(is_apex() && I.force >= BOT_COMBAT_WEAPON_FORCE && I.force >= I.throwforce)
		return FALSE //apex/combat.dm: a good weapon hits harder in the hand, and thrown it's in their hands
	owner.face_atom(target)
	owner.changeNext_move(CLICK_CD_MELEE)
	bot_log(src, "throwing [I] at [target]")
	owner.throw_item(target)
	return TRUE

// ---------------------------------------------------------------------------------------------
// Getting away
// ---------------------------------------------------------------------------------------------

/// Off out of the way of somebody, as far off as it can think of, by the doors it can open.
/datum/bot_goal/run_from
	lawful = TRUE
	never_rests = TRUE
	doing = "getting away from somebody"
	var/datum/weakref/foe_ref

/datum/bot_goal/run_from/New(atom/foe)
	. = ..()
	foe_ref = WEAKREF(foe)

/// Running from a beast of Lavaland, its blows on the way are what the run is getting away from, not a fight to turn and take: a miner off
/// over the open ground from two goliaths turned to fight at the first blow, a tile out of its pocket, and they beat it down there (gym)
/datum/bot_goal/run_from/fights_it_itself(datum/bot_brain/bot, mob/living/user)
	if(target && bot.keeps_running_from(user)) //bot_brain.dm
		return TRUE
	var/atom/foe = foe_ref?.resolve()
	// A boss the same. A miner running from the blood-drunk miner turned and swung its pickaxe at it at the first bolt, a tenth of a second
	// into the run, and was cut down (Bot Shift night9 run1, Kit Brannigan).
	if(istype(user, /mob/living/simple_animal/hostile/megafauna) && user == foe)
		return !!target
	if(!istype(user, /mob/living/simple_animal/hostile/asteroid) || !istype(foe, /mob/living/simple_animal/hostile/asteroid))
		return FALSE
	return !!target //a run with somewhere to go: one with none is a fight after all

/datum/bot_goal/run_from/resolve_target(datum/bot_brain/bot)
	var/atom/foe = foe_ref?.resolve()
	// Out in air it can't breathe already (Lavaland's), anywhere else in it is no worse: "Back to the shuttle!" went nowhere, every
	// spot it thought of being open ground it couldn't breathe on unsuited, and a goliath beat an explorer to death where it stood.
	braves_bad_air = bot.in_bad_air(get_turf(bot.owner))
	// From a beast of Lavaland, clear of any other beast about too (other_fauna_about()). Run from one of two goliaths, the way out went past
	// the other, and it was given up at the first bump with the pair of them beating it (gym, 2026-12-10).
	var/list/beasts = bot.other_fauna_about(foe)
	// Under a roof in an ash storm, the run stays under it (storm_keeps_me_in(), goals/mining.dm). The walk to the outpost is out in it.
	var/kept_in = bot.storm_keeps_me_in()
	// On Lavaland, back towards the outpost, not some spot on the station it's a shuttle ride from.
	var/obj/machinery/suit_storage_unit/mining/outpost = bot.on_lavaland() && !kept_in ? bot.lavaland_outpost() : null
	if(outpost && get_dist(outpost, bot.owner) > 3)
		// But not past the beast: a goliath between it and the outpost reaches seven tiles with its tentacles, and a miner who ran for home
		// that way was held and beaten to death (tank_disp6: 13 of 32 fauna deaths were on a run home, most of them to goliaths). Away from
		// it first, and home once out of its reach.
		var/atom/beast = foe_ref?.resolve()
		if(isliving(beast) && get_dist(beast, bot.owner) <= 8 && get_dist(beast, outpost) <= get_dist(bot.owner, outpost) + 2)
			var/turf/away = bot.furthest_open_floor_from(beast, 10, get_dist(beast, bot.owner), beasts)
			if(away && get_dist(away, beast) > get_dist(bot.owner, beast))
				target = away
				return
		target = outpost
		return
	var/best_score
	// From a live bomb, out of what it'll blow: a tank bomb takes a room and the corridors round it, and running five tiles from a
	// grenade, then wandering back past it, was no running at all.
	var/radius = bot_blast_radius(foe)
	var/turf/foe_at = get_turf(foe)
	var/near_now = foe_at ? get_dist(bot.owner, foe_at) : 0
	// Somebody can come at it, so a way that goes by them is running at them: from somebody, it keeps to its own side of them, never
	// nearer than it stands now. A bomb or a grenade on the floor can't, and the way past one is still the way out of a dead end: a
	// timid assistant who had strolled past a ticking tank bomb ran nowhere further than six tiles from it, rather than back past it.
	var/keep_off = ismob(foe) ? near_now : 0
	var/list/away_spots = list()
	if(foe)
		// Down whatever corridor gets it furthest from it, as well as the places it knows of, which may all be the wrong side of it
		// (or, in an arena, a few tiles off). Straight away from it ran into walls: from beside it on a diagonal, "away" is a wall.
		// From anybody, not only a bomb: the places it knows of can all be behind doors its ID doesn't open, and this one never is.
		// From a beast of Lavaland, a good way further than it is now. A legion keeps after whoever's within nine tiles and its skulls
		// within ten, and a miner hurt by skulls ran to twelve tiles from the legion, five from where it stood, and they followed it there.
		var/enough = radius ? radius : (istype(foe, /mob/living/simple_animal/hostile/asteroid) ? max(12, near_now + 12) : 12)
		var/turf/far = bot.furthest_open_floor_from(foe, enough, keep_off, beasts)
		if(far)
			away_spots += far
	var/list/spots = list() //somewhere to run to -> how good a place it is
	for(var/i in 1 to ((radius ? 10 : 5) + length(away_spots)))
		var/turf/T = i <= length(away_spots) ? away_spots[i] : (bot.gym_run ? bot.pick_local_destination() : (bot.pick_poi_destination() || bot.pick_local_destination()))
		// Not into air it can't breathe from air it can: assign_goal() refuses that, and a bot that picked a breached room ran nowhere.
		// Nor on to a shut door or a machine: a spot is somewhere to stand, and the walk there ends on it or not at all.
		if(!T || is_blocked_turf(T, TRUE) || (!braves_bad_air && bot.in_bad_air(T)) || bot.storm_shuts_out(T, kept_in))
			continue
		// Nor to a boss. A miner running from an ancient goliath ran into the Hierophant's arena and the Hierophant killed it (Bot Shift
		// night10b run4, Bailey Rourke).
		if(bot.boss_near(T, 12) || istype(T.loc, /area/ruin/unpowered/hierophant))
			continue
		var/away = foe_at ? get_dist(T, foe_at) : 0
		if(foe_at && away <= near_now)
			continue //no further from it than where it stands is no getting away
		// Away from the other beasts about as well. A miner ran from one goliath to the spot furthest from it, a tile from the other one,
		// and was held and beaten to death by the pair (Bot Shift batch real_b110_hierophant run4, Marlow Singh).
		if(beasts)
			away = min(away, bot_dist_to_nearest(T, beasts))
		spots[T] = (radius ? min(away, radius * 1.5) * 2 : away) - get_dist(T, bot.owner) / 2
	// The best of them it has a way to by its own doors, and not by way of what it's getting away from. The places it thinks of are anywhere
	// on the station, and the one furthest from whoever it is was as often as not somewhere its ID doesn't open (the Armory, Xenobiology,
	// the Captain's office): no route, the run given up the moment it began, and the bot left stood beside what it meant to get away from.
	// A third of all runs went so. The route looked at is the one the walk takes (do_repath(), bot_movement.dm: the legit pass, to the
	// spot itself).
	target = null
	var/obj/item/card/id/id_card = bot.route_card()
	var/simulated_only = !bot.can_path_through_space()
	var/no_tailgating = !bot.is_shut_in()
	bot.begin_reach_scope() //one look at what's out of reach does for all of them (bot_pathing_permissive.dm)
	while(length(spots) && !target && !QDELETED(bot.owner))
		var/turf/best = null
		for(var/turf/spot as anything in spots)
			if(!best || spots[spot] > best_score)
				best = spot
				best_score = spots[spot]
		spots -= best
		bot.pathing_no_tailgating = no_tailgating
		var/list/route = bot.bot_path_to(best, /turf/proc/Distance_cardinal, /turf/proc/bot_reachable_strict, id_card, simulated_only)
		bot.pathing_no_tailgating = FALSE
		if(!length(route) || bot.path_crosses_bad_air(route))
			bot_log_verbose(bot, "run_from: no way to [best] @ [bot_coord(best)]")
			continue
		// From somebody, a way there that goes nearer them than it stands now is running at them, to get past them to the far side.
		var/past_it = FALSE
		if(keep_off)
			for(var/turf/on_the_way as anything in route)
				if(get_dist(on_the_way, foe_at) < keep_off)
					past_it = TRUE
					break
		if(!past_it && beasts)
			for(var/turf/on_the_way as anything in route)
				if(bot_too_near_any(on_the_way, beasts))
					past_it = TRUE
					break
		if(past_it)
			bot_log_verbose(bot, "run_from: the way to [best] @ [bot_coord(best)] goes by [foe]")
			continue
		var/out_in_it = FALSE
		if(kept_in)
			for(var/turf/on_the_way as anything in route)
				if(!bot.is_under_cover(on_the_way))
					out_in_it = TRUE
					break
		if(out_in_it)
			bot_log_verbose(bot, "run_from: the way to [best] @ [bot_coord(best)] goes out into the storm")
			continue
		target = best
	bot.end_reach_scope()
	// None of them: the furthest floor it can walk to without a door (from somebody, without going by them). The flood that found it
	// walked there, so there's a way. In the Bot Gym a saboteur stood on the tank bomb it had just set found no spot at all, and
	// stayed beside it.
	if(!target && length(away_spots) && foe_at)
		var/turf/far = away_spots[1]
		if(get_dist(far, foe_at) > near_now && (braves_bad_air || !bot.in_bad_air(far)) && !bot.storm_shuts_out(far, kept_in))
			bot_log_verbose(bot, "run_from: none of the spots, so the furthest floor it can walk to, [far] @ [bot_coord(far)]")
			target = far

/// Away from a boss that's still after it, it keeps going: the first run's only out of its reach (Ash Kowalski, mine_ore/resolve_target(),
/// goals/mining.dm). Run from again, the next one's for the outpost.
/datum/bot_goal/run_from/on_success(datum/bot_brain/bot)
	var/mob/living/simple_animal/hostile/megafauna/boss = foe_ref?.resolve()
	if(istype(boss) && bot.boss_after_me() == boss && !istype(bot.suspended_goal, /datum/bot_goal/megafauna_hunt))
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, run_from), boss, "the [boss.name]'s still after me"), TRUE)
		return
	// Somebody it ran from a fight with, come after it: on again, not a stop for them to catch up at (keeps_running_from(), bot_brain.dm). A
	// run is some eleven tiles, and it turned to fight at the end of it with them a step behind (gym night1227, chased).
	var/mob/living/carbon/human/chaser = foe_ref?.resolve()
	if(istype(chaser) && chaser.stat == CONSCIOUS && bot.ran_from?.resolve() == chaser && world.time < bot.next_run_for_it && get_dist(bot.owner, chaser) <= BOT_CHASER_CLOSE)
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, run_from), chaser, "[chaser]'s still after me"), TRUE)

/datum/bot_goal/run_from/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/run_from/S = new
	S.steps = list(new /datum/bot_step/move_to())
	var/atom/foe = foe_ref?.resolve()
	if(bot_blast_radius(foe))
		S.steps += new /datum/bot_step/paced/keep_clear(foe)
	return list(S)

/// The other beasts of Lavaland on their feet within eight tiles of it, besides `foe`, when `foe` is one, each with how near a way out
/// may go to it. A tile off one further off than that, and never nearer one beside it than it is now. Stood in a pocket with a goliath on
/// each side, every way out starts beside them both. Legions' skulls aren't counted, a blow kills one. Null if none, or `foe` is no beast.
/datum/bot_brain/proc/other_fauna_about(atom/foe)
	if(!istype(foe, /mob/living/simple_animal/hostile/asteroid))
		return null
	for(var/mob/living/simple_animal/hostile/asteroid/other in view(8, owner))
		if(other != foe && other.stat == CONSCIOUS && !istype(other, /mob/living/simple_animal/hostile/asteroid/hivelordbrood))
			LAZYSET(., other, min(2, get_dist(owner, other)))

/// How far T is from the nearest of `things`
/proc/bot_dist_to_nearest(turf/T, list/things)
	. = INFINITY
	for(var/atom/A as anything in things)
		. = min(., get_dist(T, A))

/// Whether T is nearer any of `keep` (a thing to how near is allowed, other_fauna_about()) than it may go.
/proc/bot_too_near_any(turf/T, list/keep)
	for(var/atom/A as anything in keep)
		if(get_dist(T, A) < keep[A])
			return TRUE
	return FALSE

/// The open floor it can walk to, without a door, that's furthest from A: a flood out from where it stands, a few hundred tiles at
/// most, stopping at the first one out of reach of it. With keep_off, never by way of floor nearer A than that.
/datum/bot_brain/proc/furthest_open_floor_from(atom/A, enough, keep_off = 0, list/avoid)
	var/turf/start = get_turf(owner)
	var/turf/from = get_turf(A)
	if(!start || !from)
		return null
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/at = 1
	var/turf/best
	// With others to avoid, it's the floor furthest from all of them (run_from's resolve_target())
	var/best_dist = avoid ? min(get_dist(start, from), bot_dist_to_nearest(start, avoid)) : get_dist(start, from)
	while(at <= length(queue) && length(queue) < 400)
		var/turf/T = queue[at++]
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			// Nor over lava or a chasm: a miner off over the open ground from a goliath picked a tile of lava to run to, found no way to it,
			// and stood there (Bot Shift mfdeath1 run11, Avery Solano)
			if(!next || seen[next] || next.density || isspaceturf(next) || bot_turf_is_deadly(next) || is_blocked_turf(next, TRUE))
				continue
			seen[next] = TRUE
			var/dist = get_dist(next, from)
			if(dist < keep_off || (avoid && bot_too_near_any(next, avoid)))
				continue //that way's by it, or by another
			queue += next
			if(avoid)
				dist = min(dist, bot_dist_to_nearest(next, avoid))
			if(dist > best_dist)
				best = next
				best_dist = dist
				if(dist >= enough)
					return best
	return best

/// Something that's about to go off: a grenade with its pin out, a tank bomb with its timer going or on a dead man's switch.
/proc/bot_live_explosive(atom/A)
	if(QDELETED(A))
		return FALSE
	if(istype(A, /obj/item/grenade))
		var/obj/item/grenade/G = A
		return G.active
	if(istype(A, /obj/item/transfer_valve))
		var/obj/item/transfer_valve/V = A
		var/obj/item/assembly/timer/T = V.attached_device
		return (istype(T) && T.timing) || istype(V.attached_device, /obj/item/assembly/health)
	return FALSE

/// How far off to be from a bomb or a grenade being run from: 0 for anything else. Not whether it's live: the bomber log the crew hears
/// a grenade by (bot_note_bomb()) comes before the grenade's marked active, so one being primed read as a dud and nobody kept clear.
/proc/bot_blast_radius(atom/A)
	if(QDELETED(A))
		return 0
	if(ishuman(A))
		return bot_held_bomb(A) ? BOT_BOMB_RUN_FROM : 0 //somebody with one in their hands
	if(istype(A, /obj/item/transfer_valve))
		return BOT_TANK_BOMB_RADIUS
	return istype(A, /obj/item/grenade) ? BOT_GRENADE_RADIUS : 0

// ---------------------------------------------------------------------------------------------
// Somebody with a tank bomb in their hands
// ---------------------------------------------------------------------------------------------
// The user's ruling (2026-11-10): bots who see one keep away, warn the radio, and fight from range. In the user's Captain round
// (round-20.37.50) three officers piled into Chemistry on a Captain holding a tank bomb on a health sensor, and it took all three.

/// A tank bomb in their hands with both tanks on it, or null.
/proc/bot_held_bomb(mob/living/carbon/human/H)
	if(!istype(H))
		return null
	for(var/obj/item/transfer_valve/V in H.held_items)
		if(V.tank_one && V.tank_two)
			return V
	return null

/// Somebody nobody walks up to whatever they're doing: a tank bomb in their hands on a dead man's switch (a health sensor: it goes off when
/// they go down), or held by somebody Security's after. A scientist taking a test bomb to the range is neither.
/proc/bot_bomber(mob/living/carbon/human/H)
	var/obj/item/transfer_valve/V = bot_held_bomb(H)
	if(!V)
		return null
	if(istype(V.attached_device, /obj/item/assembly/health) || bot_get_wanted_entry(H) || bot_in_nanosuit(H))
		return V
	if(V.bot_for_blob) //Science's, for the blob, told of on the radio (goals/blob_tactics.dm): through the Bar or past the Bridge, it's going there
		return null
	if(bot_bomb_out_of_place(H)) //apex/defenders.dm: in the Bar, on the Bridge, in Security - nobody's taking that to the range
		return V
	return null

/// Whether anybody at all is walking about with one: a look round a few valves, before anybody looks round the room for it.
/proc/bot_any_bomber()
	for(var/obj/item/transfer_valve/V as anything in bot_instances_of(/obj/item/transfer_valve))
		if(!QDELETED(V) && ishuman(V.loc) && bot_bomber(V.loc))
			return TRUE
	return FALSE

/// REF(holder) -> when anybody can next call them out
GLOBAL_LIST_EMPTY(bot_bomber_warned)

/// On the radio, once a minute between everybody: who has it, and where, and the crew are to keep out of there.
/datum/bot_brain/proc/warn_of_bomber(mob/living/carbon/human/H)
	if(GLOB.bot_bomber_warned[REF(H)] > world.time)
		return
	GLOB.bot_bomber_warned[REF(H)] = world.time + 1 MINUTES
	GLOB.bot_keep_clear[get_area(H)] = world.time + 2 MINUTES //goals/security_tactics.dm
	GLOB.bot_keep_clear_for -= get_area(H) //for the bomb, not whoever it was kept clear for before
	bot_log(src, "[H] has a bomb in their hands")
	bot_say(owner, ";[pick("[H.name]'s got a bomb", "Bomb! [H.name]'s holding a tank bomb", "[H.name] has a bomb in their hands")], [get_area_name(H, TRUE)]! Keep clear!")

/// A look round for anybody with one, from keep_an_eye_out() (bot_witness.dm). The crew say so and get away; Security goes to arrest
/// somebody it wants, from range (goals/security_tactics.dm keep_it_at_range()). TRUE if somebody was seen.
/datum/bot_brain/proc/look_out_for_bombers()
	if(!bot_any_bomber())
		return FALSE
	for(var/mob/living/carbon/human/H in view(BOT_SIGHT_RANGE, owner))
		if(H == owner || H.stat == DEAD || H.handcuffed || !bot_bomber(H))
			continue
		warn_of_bomber(H)
		report_bomb_carrier(H) //apex/defenders.dm: on the record, if it wasn't
		if(is_security_job() && bot_get_wanted_entry(H) && begin_arrest(H))
			return TRUE
		if(get_dist(owner, H) < BOT_BOMB_RUN_FROM && !istype(current_goal, /datum/bot_goal/run_from))
			run_from(H, "[H.name] has a bomb")
		return TRUE
	return FALSE

/// In a fight with somebody holding a tank bomb: shot at from out of its reach if there's a gun to hand, otherwise away from them. Nobody
/// trades punches with that.
/datum/bot_brain/proc/stand_off_bomber(mob/living/carbon/human/H)
	warn_of_bomber(H)
	if(!find_usable_gun()) //goals/security_tactics.dm
		state_before_combat = null
		disengage_combat("they've got a bomb")
		run_from(H, "they've got a bomb")
		return TRUE
	var/dist = get_dist(owner, H)
	if(dist < BOT_BOMB_KEEP_AWAY)
		stop_pursuit()
		step_back_from(H)
	else if(dist > BOT_SIGHT_RANGE)
		var/turf/spot = spot_short_of(H, BOT_BOMB_KEEP_AWAY)
		if(spot)
			combat_chase(spot)
	else
		stop_pursuit()
	try_shoot_at(H)
	return TRUE

/// Out of the way of it until it's gone off or somebody's seen to it: not back past it on some errand. By the clock (do_click()): as long
/// as a fuse can run for something counting down, twenty seconds for anything else.
/datum/bot_step/paced/keep_clear
	max_clicks = 60
	var/datum/weakref/thing_ref
	var/started = 0

/datum/bot_step/paced/keep_clear/New(atom/A)
	. = ..()
	thing_ref = WEAKREF(A)

/datum/bot_step/paced/keep_clear/start(datum/bot_brain/bot)
	started = world.time
	return TRUE

/datum/bot_step/paced/keep_clear/do_click(datum/bot_brain/bot)
	var/atom/A = thing_ref?.resolve()
	if(QDELETED(A) || (!bot_live_explosive(A) && !bot_held_bomb(A) && world.time > started + BOT_KEEP_CLEAR_PIN_WAIT)) //a moment for the pin to come out
		return FALSE
	// By the clock: a wait isn't counted as a click (next_click(), goals/tend_hydroponics.dm), so max_clicks never ended this, and a tank
	// bomb on a dead man's switch never goes off on a clock. Everybody who saw a traitor scientist carrying one stood where they'd run to
	// until the goal was failed for going quiet, three minutes at a time, with him at work four tiles off and walking past them. With
	// nothing counting down there's nothing to wait out: twenty seconds, and where they were seen is kept clear of for two minutes anyway
	// (warn_of_bomber()). A timer running is waited out: a saboteur's fuse is two minutes (sixty ticks of the timer, one every two
	// seconds, goals/sabotage_bomb.dm), so not less than that, and short of the three the goal's failed at.
	var/obj/item/transfer_valve/V = ishuman(A) ? bot_held_bomb(A) : A
	var/obj/item/assembly/timer/fuse = istype(V) ? V.attached_device : null
	var/counting_down = istype(A, /obj/item/grenade) || (istype(fuse) && fuse.timing)
	if(world.time > started + (counting_down ? BOT_KEEP_CLEAR_FUSE_WAIT : BOT_KEEP_CLEAR_IDLE_WAIT))
		return FALSE
	// And they walk about with it. Back in sight and in reach of it, here isn't out of the way: this run ends, and the next look round
	// (look_out_for_bombers()) starts another.
	if(ishuman(A) && world.time > started + BOT_KEEP_CLEAR_PIN_WAIT && get_dist(bot.owner, A) < BOT_BOMB_RUN_FROM && (A in view(BOT_SIGHT_RANGE, bot.owner)))
		return FALSE
	wait_for = 10
	return TRUE

/datum/bot_strategy/run_from/is_feasible(datum/bot_brain/bot)
	return TRUE

/// Drops what it's doing and goes. TRUE if it's on its way.
/datum/bot_brain/proc/run_from(atom/foe, reason)
	if(state == BOT_STATE_ARREST || owner.incapacitated())
		return FALSE
	bot_log(src, "getting away from [foe] ([reason])")
	bot_tally("ran")
	state_before_combat = null
	drop_goals(reason)
	return assign_goal(new /datum/bot_goal/run_from(foe))

#undef BOT_FIGHT_DANGEROUS_FORCE
#undef BOT_CHASER_CLOSE
#undef BOT_TANK_BOMB_RADIUS
#undef BOT_GRENADE_RADIUS
#undef BOT_KEEP_CLEAR_FUSE_WAIT
#undef BOT_KEEP_CLEAR_IDLE_WAIT
#undef BOT_KEEP_CLEAR_PIN_WAIT
#undef BOT_FAUNA_KITE_RANGE
