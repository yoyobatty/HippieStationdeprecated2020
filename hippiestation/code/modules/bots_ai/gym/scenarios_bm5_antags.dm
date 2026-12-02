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
