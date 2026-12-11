// A round of the job, the user's ruling for every job: "rounds by personality. Walk a round of what matters every 5-15 min and fix what's
// wrong; diligent more often, lazy less." Every so often a bot goes past two or three of what matters in its department, stops at each
// for a look, and whatever duty's for putting it right takes it from there if something isn't (a sleeper with somebody dead in it, a
// cell timer run out, the SMES flat). Bots went only where a duty sent them, and in between stood about or wandered off anywhere.
// How often comes from the duty's interval and the bot's diligence (next_look(), bot_duties.dm): about five minutes for a keen one, a
// quarter of an hour for a slacker.

/// Department -> what's worth a look on a round of it.
GLOBAL_LIST_INIT(bot_round_machines, list(
	"engineering" = list(/obj/machinery/power/smes, /obj/machinery/computer/monitor, /obj/machinery/computer/station_alert),
	"medical" = list(/obj/machinery/sleeper, /obj/machinery/computer/crew, /obj/machinery/computer/cloning, /obj/machinery/atmospherics/components/unary/cryo_cell),
	"science" = list(/obj/machinery/computer/rdconsole, /obj/machinery/rnd/production/protolathe, /obj/machinery/rnd/server),
	"security" = list(/obj/machinery/door_timer, /obj/machinery/computer/secure_data, /obj/machinery/computer/security),
	"supply" = list(/obj/machinery/computer/cargo, /obj/machinery/requests_console),
	"command" = list(/obj/machinery/computer/communications, /obj/machinery/computer/card, /obj/machinery/computer/crew, /obj/machinery/computer/security), //the bridge's crew monitor and cameras too (jobs scope wave 2 task 31)
))

/// How many stops on a round.
#define BOT_ROUND_STOPS 3

/datum/bot_duty/job_round
	name = "doing the rounds"
	tier = BOT_DUTY_WORK
	priority = 1
	interval_min = 3000
	interval_max = 7200

/datum/bot_duty/job_round/applies_to(datum/bot_brain/bot)
	return length(bot.my_departments()) > 0

/datum/bot_duty/job_round/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(bot.owner.bot_life_sentence || bot.is_in_active_cell(bot.owner) || !(is_station_level(bot.owner.z) || bot.gym_run))
		return FALSE
	var/department = pick(bot.my_departments())
	var/list/stops = list()
	for(var/path in GLOB.bot_round_machines[department])
		for(var/obj/machinery/M as anything in bot_instances_of(path))
			if(QDELETED(M) || M.z != bot.owner.z || bot_department_of(get_area(M)) != department)
				continue
			if(bot.gym_run && get_area(M) != get_area(bot.owner))
				continue
			if(bot.in_bad_air(M) && !bot.is_eva_ready())
				continue //not a stop in a room with no air: the round was refused for it, and asked again
			stops += M
	if(!length(stops))
		return FALSE
	stops = shuffle(stops)
	stops.Cut(min(length(stops), BOT_ROUND_STOPS) + 1)
	// Which ones is chance; the order isn't. The nearest first, then the nearest to that, the way somebody walks a round. In a shuffled
	// order the round went back and forth across the department (batch bm3_pairO, 2026-11-28: 32 tiles to the first stop on the median,
	// 73 for one in ten), and the Turing judge's top walking tell is moves that run too long.
	var/list/ordered = list()
	var/atom/from = bot.owner
	while(length(stops))
		var/obj/machinery/next
		for(var/obj/machinery/M as anything in stops)
			if(!next || get_dist(from, M) < get_dist(from, next))
				next = M
		stops -= next
		ordered += next
		from = next
	return bot.assign_goal(new /datum/bot_goal/job_round(ordered))

/datum/bot_goal/job_round
	lawful = TRUE
	doing = "doing my rounds"
	var/list/stops

/datum/bot_goal/job_round/New(list/L)
	. = ..()
	stops = L

/datum/bot_goal/job_round/resolve_target(datum/bot_brain/bot)
	for(var/obj/machinery/M as anything in stops)
		if(QDELETED(M))
			stops -= M
	target = length(stops) ? stops[1] : null

/datum/bot_goal/job_round/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/robotics/S = new
	S.steps = list(new /datum/bot_step/paced/round_of_stops())
	return list(S)

/// From one stop to the next: walked to, a look at it, a moment stood there, and on.
/datum/bot_step/paced/round_of_stops
	max_clicks = 12
	var/at = 1
	var/tries = 0

/datum/bot_step/paced/round_of_stops/start(datum/bot_brain/bot)
	at = 1
	tries = 0
	// What's still in its hands from the last job goes on the belt or in the bag before it sets off: a round is a walk and a look. A goal
	// chained on to the last skips the tidy-up between jobs (tidy_hands(), bot_human.dm), and the Turing judge's least human round windows
	// had the active hand full (batch bm3_pairJ, 2026-11-28: job_round 0.366 over 1066 windows, active_full in 11 of the 18 worst).
	for(var/obj/item/I in bot.owner.held_items)
		if(!bot_keeps_in_hand(I) && bot.put_away(I)) //bot_items.dm: a weapon or cuffs stay to hand
			bot.hand_beat()
	return TRUE

/datum/bot_step/paced/round_of_stops/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/job_round/G = bot.current_goal
	if(!istype(G) || at > length(G.stops))
		return FALSE
	var/obj/machinery/M = G.stops[at]
	if(QDELETED(M))
		at++
		return TRUE
	if(!bot.owner.Adjacent(M))
		if(bot.pursuing_kind)
			wait_for = 10
			return TRUE
		if(++tries > 3) //no way to it: on to the next
			at++
			tries = 0
			return TRUE
		// If the last walk to it was given up at AI turrets with nobody to turn them off, it goes on to the next stop. The Chief Engineer went
		// back for the telecomms servers past the MiniSat's turrets by another door each time, round and round the satellite (Bot Shift
		// night7 run8, Dana Petrov).
		if(tries > 1 && findtext(bot.last_path_fail_reason, "the turrets in"))
			at++
			tries = 0
			wait_for = 2
			return TRUE
		bot.last_path_fail_reason = null
		bot.pursue(M, "follow", force = TRUE) //not "goal": that one's arrival ends the step (on_goal_pursuit_finished())
		// No way to it at all (a Security Post in another department, for a Warden whose card doesn't open it): on to the next straight away.
		// Four searches a stop, each found nothing, a round after round: 580 of the repeated "no path" searches in 12 Bot Shifts (mule3).
		if(bot.no_way_to(M))
			at++
			tries = 0
			wait_for = 2
			return TRUE
		wait_for = 10
		return TRUE
	bot.owner.face_atom(M)
	bot.human_pause(M)
	bot_tally("round stops")
	if(at == length(G.stops) && prob(20) && bot.someone_to_talk_to())
		bot_say(bot.owner, pick("All looks fine.", "Everything's in order.", "Nothing wrong here.", "Rounds done."))
	at++
	tries = 0
	wait_for = rand(15, 40)
	return TRUE

#undef BOT_ROUND_STOPS
