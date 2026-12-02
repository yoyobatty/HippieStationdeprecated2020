// Hidden research off the evidence locker (capstone 4 of CAPSTONE_SCOPE_2026-11-29: Alien and Illegal Technology). The hidden nodes
// only show on the tree once something of theirs has been through the destructive analyzer (goals/rnd_analysis.dm), and Science never
// had one: a traitor's kit went into an officer's bag, or since the sweeps (goals/contraband_sweep.dm) into the evidence locker. What a
// research-minded player does: knows the emag in evidence is Illegal Technology, and asks Security for it.
//
//  - A scientist or the RD looks over what's in the evidence locker now and then (it's told: Security says what it's found on the
//    radio) and, for anything that would put a hidden node on the tree, asks Security for it
//  - An officer who's free takes it out of the evidence locker and brings it over to whoever asked, on a table by them in Science
//  - From there the analysis is the usual (thing_to_analyse(): anything lying in Science that's worth it)
//
// Entry point: the "asking Security for something to research" duty (Scientist, Research Director; every 3-6 minutes, from inside
// Science), answered by a free officer (bot_answer_evidence_ask()), who takes it out of the locker and over (deliver_item/from_evidence).

/// Asked for once a shift each, by item (REF)
GLOBAL_LIST_EMPTY(bot_evidence_asked)

/// Something in an evidence locker that puts a hidden node on Science's tree, and its locker: list(item, locker, node name) or null.
/datum/bot_brain/proc/evidence_worth_research(datum/techweb/web)
	for(var/obj/structure/closet/secure_closet/C as anything in bot_instances_of(/obj/structure/closet/secure_closet))
		if(QDELETED(C) || C.z != my_z())
			continue
		var/area/A = get_area(C)
		var/fits = istype(C, /obj/structure/closet/secure_closet/evidence) || istype(A, /area/security/warden) && !istype(C, /obj/structure/closet/secure_closet/brig)
		if(!fits || (gym_run && A != get_area(owner)))
			continue
		for(var/obj/item/I in C)
			if(GLOB.bot_evidence_asked[REF(I)])
				continue
			var/id = bot_research_worth(I, web)
			if(id && web.hidden_nodes[id])
				var/datum/techweb_node/N = SSresearch.techweb_node_by_id(id)
				return list(I, C, N?.display_name || id)
	return null

/// An officer to bring it: on duty, not busy with anything that matters, not a traitor, the nearest.
/proc/bot_free_officer_for(mob/living/carbon/human/asker, datum/bot_run)
	var/datum/bot_brain/best
	var/best_dist
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != asker.z || !B.is_security_job() || B.is_bot_traitor() || B.gone_loud())
			continue
		if(B.state != BOT_STATE_WANDER || B.dangerous_suspect_in_sight())
			continue
		if(bot_run && B.gym_run != bot_run)
			continue
		var/dist = get_dist(B.owner, asker)
		if(best && dist >= best_dist)
			continue
		best = B
		best_dist = dist
	return best

/datum/bot_duty/ask_evidence_for_research
	name = "asking Security for something to research"
	jobs = list("Scientist", "Research Director")
	priority = 3
	interval_min = 1800
	interval_max = 3600

/datum/bot_duty/ask_evidence_for_research/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER || bot.is_bot_traitor() || !bot.in_science_rooms(bot.owner))
		return FALSE
	var/obj/machinery/rnd/destructive_analyzer/D = bot.find_research_analyzer()
	if(!D)
		return FALSE
	var/list/found = bot.evidence_worth_research(D.linked_console.stored_research)
	if(!found)
		return FALSE
	var/obj/item/I = found[1]
	var/datum/bot_brain/officer = bot_free_officer_for(bot.owner, bot.gym_run)
	if(!officer)
		return FALSE
	GLOB.bot_evidence_asked[REF(I)] = TRUE
	bot_say(bot.owner, ";[pick("Security, could Science have the [I.name] out of evidence? There's [found[3]] to be had off it.", "Security, that [I.name] you've got in evidence. Bring it to R&D? It's [found[3]] on the tree.")]")
	bot_log(bot, "EVIDENCE: asked Security for [I] ([found[3]])")
	bot_tally("evidence asked for by Science")
	// The answer, a moment later, from the officer who's free (a word back, and it goes)
	addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_answer_evidence_ask), officer, I, bot.owner), rand(30, 60))
	bot.stand_still_until = max(bot.stand_still_until, world.time + 2 SECONDS)
	return TRUE

/// The free officer's answer to a scientist asking for something out of evidence: a word back, and the delivery goal.
/proc/bot_answer_evidence_ask(datum/bot_brain/officer, obj/item/I, mob/living/carbon/human/asker)
	if(QDELETED(officer) || QDELETED(officer.owner) || QDELETED(I) || QDELETED(asker) || officer.state != BOT_STATE_WANDER)
		return
	bot_say(officer.owner, ";[pick("On it, bringing it over.", "Sure, I'll fetch it.", "Copy, coming to R&D.")]")
	officer.assign_goal(new /datum/bot_goal/deliver_item/from_evidence(I, asker))

/// Out of the evidence locker first (opened with its card, as anybody with the access does), then over as any delivery.
/datum/bot_goal/deliver_item/from_evidence
	doing = "taking something over to Science"

/datum/bot_goal/deliver_item/from_evidence/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(thing))
		return GOAL_STEP_FAIL
	var/obj/structure/closet/C = thing.loc
	if(istype(C))
		if(!H.Adjacent(C))
			return step.go_to(bot, C)
		bot.use_atom(C) //open: what's in it comes out on its tile
		if(!C.opened)
			return GOAL_STEP_FAIL
		bot.human_pause(C)
		return step.again(bot, 5)
	. = ..()
	// Shut again behind it, once it's in hand
	if(bot.is_carried(thing))
		for(var/obj/structure/closet/secure_closet/S in orange(1, H))
			if(S.opened && istype(S, /obj/structure/closet/secure_closet/evidence) || S.opened && istype(get_area(S), /area/security/warden))
				bot.use_atom(S)
				break
