// Bot Gym: combat smarts (apex/combat.dm, foundation/meta_book.dm).
//
// Layout letters used here: k the one it's fighting (a stand-in).

/datum/bot_scenario/combat_smarts
	job = "Assistant"
	time_limit = 10 SECONDS
	var/bot_skill = 1
	var/mob/living/carbon/human/foe
	/// What the foe holds
	var/foe_weapon

/datum/bot_scenario/combat_smarts/post_spawn()
	brain.skill = bot_skill
	foe = stand_in(first_marker("k"), "Kit Killer")
	var/obj/item/W
	if(foe_weapon)
		W = new foe_weapon(foe)
		foe.put_in_hands(W)
	brain.on_attacked(foe, "attacked", W)

/datum/bot_scenario/combat_smarts/make_goal()
	return null //the fight is the job

/datum/bot_scenario/combat_smarts/proc/ran()
	return istype(brain.current_goal, /datum/bot_goal/run_from) || bot_transcript_said("running for it")

// ---------------------------------------------------------------------------------------------
// Kiting
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/combat_smarts/kite
	name = "combat: a robust bot with a laser keeps a swordsman coming at it at arm's length"
	desc = "Mid skill, brave, a laser in hand, in a fight with somebody with a claymore walking straight at it a tile a second down a long room. It steps back out of reach and shoots, rather than letting him close and trading blows."
	bot_skill = 0.7
	time_limit = 7 SECONDS //self-defence ends eight seconds after the last blow (BOT_COMBAT_CALM_DOWN), and a stand-in never lands one
	foe_weapon = /obj/item/claymore
	kit_hands = list(/obj/item/gun/energy/laser)
	layout = list(
		"######################",
		"#k..B................#",
		"######################")
	var/closed_in = FALSE

/datum/bot_scenario/combat_smarts/kite/post_spawn()
	..()
	brain.nerve = 1 //it stands and fights rather than running from a claymore

/datum/bot_scenario/combat_smarts/kite/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// The claymore blocks the shots, so he never goes down, and at a player's rate of fire (foundation/gunfight.dm) the laser's twelve shots
	// are gone in six seconds: kept charged, as this is about keeping out of his reach while it has a gun, not about running dry
	for(var/obj/item/gun/energy/G in bot.GetAllContents())
		G.cell.charge = G.cell.maxcharge
	// Shot down (a laser gets through the claymore's block now and then, and five hits drop him): the kiting's done, and going up to hold
	// him for Security after (hold_for_security) isn't letting him close in. It failed that way two runs in three beside other arenas.
	if(!closed_in && (QDELETED(foe) || foe.stat != CONSCIOUS || brain.is_subdued(foe)))
		if(!bot_transcript_said("firing"))
			fail_reason = "he went down without a shot fired"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	// He comes on once the shooting's started: on a busy server the bot's first look came after he'd walked two of the three tiles, and
	// that's the server's lag, not the bot letting him close
	if(!QDELETED(foe) && foe.stat == CONSCIOUS && bot_transcript_said("firing"))
		var/turf/T = get_step_towards(foe, bot)
		if(T && !T.density && !(locate(/mob/living) in T))
			foe.forceMove(T)
	if(get_dist(bot, foe) <= 1)
		closed_in = TRUE
	if(closed_in)
		fail_reason = "let him close in to arm's reach"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/combat_smarts/kite/on_timeout()
	if(!bot_transcript_said("firing"))
		fail_reason = "kept away but never shot"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Choosing its fights
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/combat_smarts/withdraw
	name = "combat: an apex bot with bare hands gets out of a fight with a claymore, brave as it is"
	desc = "Apex and brave, unarmed, in a fight with somebody swinging a claymore: they'd put it down in a few seconds and it'd take it a quarter of a minute to put them down. It gets out rather than standing there, which its nerve alone would have it do."
	foe_weapon = /obj/item/claymore
	layout = list(
		"################",
		"#B.k...........#",
		"################")

/datum/bot_scenario/combat_smarts/withdraw/post_spawn()
	..()
	brain.nerve = 1

/datum/bot_scenario/combat_smarts/withdraw/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return ran() ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/combat_smarts/press
	name = "combat: a hurt apex bot with a claymore stays in a fight with somebody unarmed"
	desc = "Apex, hurt past where it would run, a claymore in hand, in a fight with somebody with bare hands: it'd put them down well before they could it. It stays in, where its nerve alone would have it run."
	time_limit = 6 SECONDS
	kit_hands = list(/obj/item/claymore)
	layout = list(
		"################",
		"#B.k...........#",
		"################")

/datum/bot_scenario/combat_smarts/press/post_spawn()
	..()
	brain.nerve = 0.2
	bot.adjustBruteLoss(65)

/datum/bot_scenario/combat_smarts/press/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(ran())
		fail_reason = "ran from a fight it was winning"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/combat_smarts/press/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/combat_smarts/press_low
	name = "combat: a hurt low-skill bot with a claymore runs as it always did"
	desc = "The same for an ordinary player: hurt past its nerve, it runs."
	bot_skill = 0.3
	time_limit = 6 SECONDS
	kit_hands = list(/obj/item/claymore)
	layout = list(
		"################",
		"#B.k...........#",
		"################")

/datum/bot_scenario/combat_smarts/press_low/post_spawn()
	..()
	brain.nerve = 0.2
	bot.adjustBruteLoss(65)

/datum/bot_scenario/combat_smarts/press_low/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return ran() ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Strafing
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/combat_smarts/strafe
	name = "combat: an apex bot in a gunfight steps across the line of fire, and takes fewer hits"
	desc = "Apex, brave, a laser each, six tiles apart; the gunman fires once a second, eight shots, where he saw it a third of a second before, as a player does. Between its own shots it steps across his line of fire, so his shots go where it was. Standing still trading shots, every one of his lands."
	time_limit = 16 SECONDS
	foe_weapon = /obj/item/gun/energy/laser
	kit_hands = list(/obj/item/gun/energy/laser)
	layout = list(
		"################",
		"#..............#",
		"#..............#",
		"#..B.....k.....#",
		"#..............#",
		"#..............#",
		"################")
	var/shots = 0
	var/hits = 0
	var/last_shot_at = 0

/datum/bot_scenario/combat_smarts/strafe/post_spawn()
	..()
	brain.nerve = 1
	bot.maxHealth = 1000 //it's the hits that count, not who goes down
	bot.health = 1000
	foe.maxHealth = 1000 //nor its shots putting him past "had enough" (fight_is_won()), and it standing still after
	foe.health = 1000

/datum/bot_scenario/combat_smarts/strafe/proc/shoot(obj/item/gun/G, turf/at)
	if(QDELETED(G) || QDELETED(foe))
		return
	if(!G.can_shoot())
		var/obj/item/gun/energy/E = G
		E.cell?.give(E.cell.maxcharge)
	foe.face_atom(at)
	G.process_fire(at, foe)

/datum/bot_scenario/combat_smarts/strafe/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	// Kept charged, as in the kiting test: its twelve shots are gone in five seconds and his eight take eight. Run dry, it went to
	// shoving him, he dropped his gun on the floor, his shots stopped and the run timed out (1 run in 8 beside the ash drake, 2026-12-07).
	// This is about where it stands when he fires, not its ammo.
	for(var/obj/item/gun/energy/E in bot.GetAllContents())
		E.cell?.give(E.cell.maxcharge)
	// And him kept on his feet: his 1000 health isn't what a body goes out at, and seventeen of its shots put him down at 660 with his
	// gun on the floor, his shots stopped, and the run timed out
	if(!QDELETED(foe) && foe.stat != DEAD)
		foe.adjustFireLoss(-foe.getFireLoss())
		foe.adjustBruteLoss(-foe.getBruteLoss())
	if(QDELETED(foe))
		return BOT_GYM_PENDING
	var/obj/item/gun/G = locate() in foe.held_items
	if(shots < 8 && istype(G))
		shots++
		last_shot_at = world.time
		gym_after(3, CALLBACK(src, PROC_REF(shoot), G, get_turf(bot))) //where it saw the bot a moment ago: a player's reaction
		return BOT_GYM_PENDING
	if(shots < 8)
		return BOT_GYM_PENDING
	if(world.time < last_shot_at + 2 SECONDS)
		return BOT_GYM_PENDING //the last one's still on its way
	hits = round(bot.getFireLoss() / 20) //a laser's 20 burn a hit
	fail_reason = "took [hits] of [shots] shots"
	return hits <= 5 ? BOT_GYM_PASS : BOT_GYM_FAIL
