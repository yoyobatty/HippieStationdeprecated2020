// Bot gym scenarios from the 2026-12-01 bot review, area "antags": traitors, sabotage, nuke ops, cult, blob and the other antagonists.
//
// Each scenario here proves one behaviour fix of the review: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[]) so the "before" build compiles.

/datum/bot_scenario/duty/traitor/steal_filing_cabinet
	name = "traitor takes the documents out of a filing cabinet"
	desc = "The objective is any set of secret documents, and they're in a filing cabinet across the room. A fire axe lies on the floor by the bot. It walks over and takes them out with the cabinet's own button, the axe stays where it is, and nothing is broken (bm5_ev1 run6: a traitor took the cabinet for a locker and gave up on it eight times in eighteen minutes)."
	layout = list(
		"#########",
		"#BA....Q#",
		"#########")
	var/obj/structure/filingcabinet/cabinet

/datum/bot_scenario/duty/traitor/steal_filing_cabinet/setup()
	for(var/turf/T in markers["Q"])
		cabinet = new /obj/structure/filingcabinet(T)
		new /obj/item/documents(cabinet)
		place("Q", cabinet)
	for(var/turf/T in markers["A"])
		place("A", new /obj/item/twohanded/fireaxe(T))

/datum/bot_scenario/duty/traitor/steal_filing_cabinet/post_spawn()
	..()
	set_steal_objective(/obj/item/documents)

/datum/bot_scenario/duty/traitor/steal_filing_cabinet/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/acquire_fireaxe) || istype(brain.suspended_goal, /datum/bot_goal/acquire_fireaxe))
		fail_reason = "went for a fire axe to break a filing cabinet"
		return BOT_GYM_FAIL
	return (locate(/obj/item/documents) in bot.GetAllContents()) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// bm5_ev1 run9, Wren Gallagher: a Medical Doctor traitor shut in the Head of Security's office after killing him asked the AI "I've a patient in
/// there" at every door out, 91 tool-fetch goals in three seconds. Medical's courtesy at Security's doors (no_hacking_security) is for a doctor
/// on a call: a traitor goes through like anybody who's up to no good.
/datum/bot_scenario/no_hacking_security/traitor
	name = "traitor doctor at a Security door does not ask to be let in like a doctor on a call"
	desc = "The same casualty behind the same Security door and an officer about, but the doctor is a traitor in the middle of a crime. It doesn't ask the radio to be let in with a doctor's line: it goes at the door the way anybody breaking in does."

/datum/bot_scenario/no_hacking_security/traitor/post_spawn()
	..()
	brain.bot_traitor = TRUE //the antagonist datum isn't the point: what a traitor out on its crime does at a door is (bot_items.dm medical_kept_out_of())
	brain.trouble_until = world.time + 5 MINUTES //up_to_no_good(): an undercover one on a doctor's errand still asks, like the doctor it's passing for

/datum/bot_scenario/no_hacking_security/traitor/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("asking to be let in"))
		fail_reason = "asked to be let in, as a doctor on a call does"
		return BOT_GYM_FAIL
	return bot_transcript_said("trying to hack it") ? BOT_GYM_PASS : BOT_GYM_PENDING

/// A wizard whose nearest man in view is behind glass it can't get through: it picks the next one instead of the same man every few seconds
/// (goals/wizard.dm on_give_up(): wizard_business() "decides again", and the nearest was the same man each time).
/datum/bot_scenario/wizard_kit/next_target
	name = "wizard: the nearest man in view is behind glass, so it goes for the next"
	desc = "A man behind a window is the nearest the wizard can see, and nobody can get to him. Another stands further off on its own side. After the first goal fails it takes the other."
	time_limit = 45 SECONDS //it waits BOT_ROBUST_WAIT_OUT (30 s) by somebody gone where it can't follow before it leaves them (goals/robust.dm)
	layout = list(
		"###########",
		"#C...B.wA.#",
		"###########")
	var/mob/living/carbon/human/behind_glass
	var/mob/living/carbon/human/reachable

/datum/bot_scenario/wizard_kit/next_target/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/wizrobe(bot), ITEM_SLOT_OCLOTHING)
	behind_glass = stand_in(first_marker("A"), "Glen Glass")
	reachable = stand_in(first_marker("C"), "Rae Reachable")

/datum/bot_scenario/wizard_kit/next_target/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.current_goal)
		brain.wizard_business()
	else if(brain.current_goal.target == reachable)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// An operative who takes the disk off a body reports it to its team, on the team's channel, as the lines in goals/nuke_ops.dm were written to.
/// A plain bot_say() from somebody gone_loud() (an operative always is) is swapped for a threat, so "Got the disk." was never said by anybody.
/// Not a /datum/bot_scenario/nukies (station-wide, which a full gym leaves out and which share the operatives-seen flag): it needs neither.
/datum/bot_scenario/operative_reports
	name = "operatives: an operative takes the disk off a body and reports it, instead of snarling a threat"
	desc = "An operative is beside a dead officer who has the disk on them. It takes the disk off the body and reports it on the team's channel; it doesn't swap the report for a threat."
	layout = list(
		"##########",
		"#BK......#",
		"##########")
	time_limit = 20 SECONDS
	var/mob/living/carbon/human/body
	var/obj/item/disk/nuclear/disk

/datum/bot_scenario/operative_reports/post_spawn()
	body = stand_in(first_marker("K"), "Orrin Officer")
	body.mind_initialize()
	body.mind.assigned_role = "Security Officer"
	disk = new(get_turf(body))
	qdel(disk.GetComponent(/datum/component/stationloving)) //it would take itself back to the station, off the gym's z-level
	body.equip_to_slot_or_del(disk, ITEM_SLOT_LPOCKET)
	body.death()
	brain.gym_scripted = TRUE
	brain.op_team = new /datum/bot_nuke_team
	brain.current_goal = new /datum/bot_goal/traitor_kill/robust/op_disk(null, body)
	INVOKE_ASYNC(new /datum/bot_step/op_take_disk, TYPE_PROC_REF(/datum/bot_step, execute), brain)

/datum/bot_scenario/operative_reports/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.threats_made)
		fail_reason = "snarled a threat where it should have reported the disk"
		return BOT_GYM_FAIL
	return brain.find_carried_tool(/obj/item/disk/nuclear) ? BOT_GYM_PASS : BOT_GYM_PENDING

/// goals/revolution.dm go_after(): the uprising followed the head of staff about by their position, wherever they were, a walk straight to
/// somebody it couldn't see. It goes by what it's seen now (foundation/hunt.dm), like the hit-list traitors.
/datum/bot_scenario/rev_uprising_unseen
	name = "revolution: the uprising doesn't walk straight to a head of staff it can't see"
	desc = "A head of staff in the next room behind a shut door, and the gym has no office for a search to start from. The revolutionary doesn't set off for the head's position."
	time_limit = 12 SECONDS
	layout = list(
		"############",
		"#B....D...H#",
		"############")
	var/mob/living/carbon/human/head

/datum/bot_scenario/rev_uprising_unseen/post_spawn()
	head = stand_in(first_marker("H"), "Hal Head")
	head.mind_initialize()
	head.mind.assigned_role = "Captain"

/datum/bot_scenario/rev_uprising_unseen/make_goal()
	return new /datum/bot_goal/traitor_kill/uprising(head)

/datum/bot_scenario/rev_uprising_unseen/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(brain.pursue_target == head || brain.current_goal?.target == head && brain.pursuing_kind)
		fail_reason = "set off for a head of staff it couldn't see"
		return BOT_GYM_FAIL
	return world.time > start_time + 8 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// bm5_ev1 run9, Wren Gallagher (a rampage traitor): after the Head of Security's death it held the Captain's card it had taken off a body in
/// its other hand. The route planner counts a card in either hand, a door only the active one and the worn one, so it planned through the
/// office door, was refused at it, and set off for it again five times a second for fourteen minutes: 14 log lines a second.
/datum/bot_scenario/duty/traitor/robust_card_in_other_hand
	name = "robust: the card that opens the door is in its other hand, so it moves it to the hand that counts and goes through"
	desc = "A suited traitor with its mark behind an airlock that wants the Captain's access. Its own card has none; the Captain's spare is in its other hand. It swaps hands and the door opens, instead of being refused at the door again and again."
	time_limit = 40 SECONDS
	layout = list(
		"###########",
		"#B...D...V#",
		"###########")
	var/mob/living/carbon/human/victim

/datum/bot_scenario/duty/traitor/robust_card_in_other_hand/setup()
	for(var/turf/T in markers["V"])
		victim = new(T)
		place("V", victim)
		victim.equipOutfit(/datum/outfit/bot_gym)
	for(var/turf/T in markers["D"])
		for(var/obj/machinery/door/airlock/A in T)
			A.req_access = list(ACCESS_CAPTAIN)
			A.req_one_access = null

/datum/bot_scenario/duty/traitor/robust_card_in_other_hand/post_spawn()
	..()
	brain.set_playstyle(BOT_STYLE_ROBUST)
	brain.traitor_shopped = TRUE
	set_kill_objective(victim)
	victim.mind.assigned_role = "Assistant" //next_victim() (goals/robust.dm) passes over anybody without a job
	var/obj/item/clothing/suit/space/hardsuit/nano/N = new(bot.loc)
	brain.being_issued_kit = TRUE
	bot.equip_to_slot_if_possible(N, ITEM_SLOT_OCLOTHING, FALSE, TRUE, TRUE)
	brain.being_issued_kit = FALSE
	N.shutdown = FALSE
	var/obj/item/card/id/captains_spare/spare = new(bot)
	if(!bot.put_in_inactive_hand(spare))
		spare.forceMove(bot.drop_location())

/datum/bot_scenario/duty/traitor/robust_card_in_other_hand/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/refused = 0
	for(var/line in transcript)
		if(findtext(line, "won't open for me"))
			refused++
	if(refused > 8)
		fail_reason = "refused at the door [refused] times in [DisplayTimeText(world.time - start_time)]"
		return BOT_GYM_FAIL
	return victim.stat == DEAD ? BOT_GYM_PASS : BOT_GYM_PENDING

/// bm5_ev1 run6, Rowan Kessler: one steal objective gave up eight times in eighteen minutes, two minutes apart. Each try that comes to nothing
/// leaves it longer now, as a player leaves what keeps not working. Reads the park after each give-up, which is all that needs reading.
/datum/bot_scenario/traitor_steal_park_grows
	name = "traitor: a steal that keeps coming to nothing is left longer each time"
	desc = "The same steal objective given up four times running. The wait before it's tried again gets longer each time, not the same two minutes."
	layout = list(
		"#####",
		"#B..#",
		"#####")
	time_limit = 8 SECONDS

/datum/bot_scenario/traitor_steal_park_grows/check()
	var/datum/objective/steal/S = new
	S.steal_target = /obj/item/hand_tele
	var/datum/bot_goal/traitor_steal/G = new(S)
	var/last = 0
	var/list/lengths = list()
	for(var/i in 1 to 4)
		G.on_give_up(brain)
		var/wait = LAZYACCESS(brain.objectives_parked, S) - world.time
		lengths += round(wait / 10)
		if(wait <= last)
			fail_reason = "left it [wait / 10] s after try [i], no longer than the [last / 10] s before ([lengths.Join(", ")])"
			return BOT_GYM_FAIL
		last = wait
	return BOT_GYM_PASS
