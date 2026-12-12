// Bot Gym: the Bot Watch (bot_watch.dm) flags what it's for, and not a bot that's seeing to it. Each scenario sets a situation up, makes
// the watch's thresholds quick (threshold_scale) and has it look every second, and checks the flag. Run them together:
//   NOCOMPILE=1 tools/bot_gym/run_bot_gym.sh "watch:" 1

/datum/bot_scenario/bot_watch
	name = "unnamed"
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#######")
	/// The rule this one is about
	var/rule
	/// Counted in GLOB.bot_gym_watch_runs
	var/counted = FALSE

/// Watch scenarios running on the server, and the watch's own scale from before the first. Each put back what it found as it ended:
/// run together, the first to finish put the scale back to 1 while the others ran, and cuffed_left's three minutes were three minutes in
/// a 20 s run (4 of the night's 27 full gyms, night 2026-12-06).
GLOBAL_VAR_INIT(bot_gym_watch_runs, 0)
GLOBAL_VAR_INIT(bot_gym_watch_scale_was, 1)

/datum/bot_scenario/bot_watch/post_spawn()
	if(!GLOB.bot_gym_watch_runs++)
		GLOB.bot_gym_watch_scale_was = GLOB.bot_watch.threshold_scale
	counted = TRUE
	GLOB.bot_watch.threshold_scale = 0.02 //two minutes are 2.4 s

/datum/bot_scenario/bot_watch/make_goal()
	return null

/// Whether the watch has flagged this rule for this mob
/datum/bot_scenario/bot_watch/proc/flagged(rule_name, atom/movable/who)
	for(var/case_key in GLOB.bot_watch.cases)
		var/datum/bot_watch_case/C = GLOB.bot_watch.cases[case_key]
		if(C.flagged && C.rule.name == rule_name && C.subject?.resolve() == who)
			return TRUE
	return FALSE

/datum/bot_scenario/bot_watch/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	GLOB.bot_watch.look()
	if(flagged(rule, subject()))
		log_line("flagged [rule]")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// What the flag should be on: the bot, unless it's about somebody else
/datum/bot_scenario/bot_watch/proc/subject()
	return bot

/datum/bot_scenario/bot_watch/on_timeout()
	fail_reason = "never flagged [rule]"
	return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/release_run()
	if(counted)
		counted = FALSE
		if(!--GLOB.bot_gym_watch_runs)
			GLOB.bot_watch.threshold_scale = GLOB.bot_gym_watch_scale_was
	. = ..()

/datum/bot_scenario/bot_watch/hurt
	name = "watch: a bot hurt past half that does nothing about it is flagged hurt_untreated"
	desc = "Knocked down to a third of its health, standing about with no heal of its own and no medic: flagged."
	rule = "hurt_untreated"

/datum/bot_scenario/bot_watch/hurt/post_spawn()
	..()
	bot.adjustBruteLoss(bot.maxHealth * 0.65)

/datum/bot_scenario/bot_watch/bad_air
	name = "watch: a bot in air it can't breathe with no tank on is flagged bad_air_no_tank"
	desc = "Stood on airless floor, awake, no internals: flagged."
	rule = "bad_air_no_tank"
	layout = list(
		"#######",
		"#Bvvvv#",
		"#######")

/datum/bot_scenario/bot_watch/bad_air/post_spawn()
	..()
	for(var/turf/T in markers["v"])
		bot.forceMove(T)
		break

/datum/bot_scenario/bot_watch/cuffed
	name = "watch: a bot cuffed and left, out of a cell with nobody walking it, is flagged cuffed_left"
	desc = "Handcuffed in an empty room, no officer about: flagged."
	rule = "cuffed_left"

/datum/bot_scenario/bot_watch/cuffed/post_spawn()
	..()
	var/obj/item/restraints/handcuffs/cuffs = new(bot)
	bot.handcuffed = cuffs
	cuffs.forceMove(bot)
	bot.update_handcuffed()

/datum/bot_scenario/bot_watch/idle
	name = "watch: an engineer with nothing to do for minutes on end is flagged idle_worker"
	desc = "A Station Engineer in an empty room with no work in it, left to itself: flagged once it's been between jobs past the threshold."
	job = "Station Engineer"
	rule = "idle_worker"
	time_limit = 30 SECONDS

/datum/bot_scenario/bot_watch/idle/post_spawn()
	..()
	brain.gym_scripted = FALSE

/datum/bot_scenario/bot_watch/crit
	name = "watch: somebody down in crit that no medic sees to is flagged crit_untreated, with the medic standing by"
	desc = "A man in crit on the floor, a Medical Doctor beside him with no goal: the man's flagged, the idle medic counted in it."
	job = "Medical Doctor"
	rule = "crit_untreated"
	layout = list(
		"#######",
		"#B..C.#",
		"#######")
	var/mob/living/carbon/human/patient

/datum/bot_scenario/bot_watch/crit/post_spawn()
	..()
	patient = stand_in(first_marker("C"), "Down Patient")
	patient.mind_initialize()
	patient.adjustBruteLoss(patient.maxHealth + 20)

/datum/bot_scenario/bot_watch/crit/subject()
	return patient

/datum/bot_scenario/bot_watch/crit/check()
	. = ..()
	if(. == BOT_GYM_PASS)
		for(var/case_key in GLOB.bot_watch.cases)
			var/datum/bot_watch_case/C = GLOB.bot_watch.cases[case_key]
			if(C.rule.name == rule && C.subject?.resolve() == patient)
				log_line(C.detail)
				if(!findtext(C.detail, "1 medic idle"))
					fail_reason = "flagged, but not with the idle medic beside him: [C.detail]"
					return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/crit/release_run()
	qdel(patient)
	patient = null
	. = ..()

/// Not flagged while it's on the thing: a hurt bot on its way to heal itself isn't hurt_untreated.
/datum/bot_scenario/bot_watch/hurt_seeing_to_it
	name = "watch: a hurt bot that's seeing to its own hurts isn't flagged"
	desc = "Hurt past half, and on a self-heal goal the whole time: the watch leaves it be."
	rule = "hurt_untreated"
	time_limit = 8 SECONDS

/datum/bot_scenario/bot_watch/hurt_seeing_to_it/post_spawn()
	..()
	bot.adjustBruteLoss(bot.maxHealth * 0.65)

/datum/bot_scenario/bot_watch/hurt_seeing_to_it/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!istype(brain.current_goal, /datum/bot_goal/self_heal))
		var/datum/bot_goal/self_heal/G = new
		brain.drop_goals("the scenario's own goal")
		brain.current_goal = G
		brain.state = BOT_STATE_GOAL
	GLOB.bot_watch.look()
	if(flagged(rule, bot))
		fail_reason = "flagged hurt_untreated while on a self-heal goal"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/hurt_seeing_to_it/on_timeout()
	brain.drop_goals("the scenario's over")
	brain.state = BOT_STATE_WANDER
	log_line("never flagged while seeing to it")
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// What the watch found
// ---------------------------------------------------------------------------------------------

/// Bot Shift watch1 run4 (Jude Marlowe), flagged hurt_untreated: a janitor beaten to a third of its health mopped and changed lights for
/// minutes on end. try_self_heal_round() is only asked between jobs, and its jobs chained one into the next. mind_injuries() (goals/
/// self_heal.dm) breaks a job off for it. Reached by name, so the code from before it was added still builds.
/datum/bot_scenario/bot_watch/found/hurt_mid_job
	name = "watch found: badly hurt in the middle of a job, a bot breaks off and sees to itself"
	desc = "A janitor at a third of its health, a bruise pack in its bag, partway through a job. It drops the job and patches itself up, as anybody would before carrying on."
	job = "Janitor"
	rule = "hurt_untreated"
	time_limit = 10 SECONDS
	kit_backpack = list(/obj/item/stack/medical/bruise_pack)

/datum/bot_scenario/bot_watch/found/hurt_mid_job/post_spawn()
	..()
	brain.gym_scripted = FALSE
	bot.adjustBruteLoss(bot.maxHealth * 0.65)

/datum/bot_scenario/bot_watch/found/hurt_mid_job/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/self_heal) || istype(brain.current_goal, /datum/bot_goal/seek_medbay_healing))
		log_line("broke off the job for [brain.current_goal.type] at [round(bot.health)] health")
		return BOT_GYM_PASS
	if(!brain.current_goal)
		var/datum/bot_goal/mop_mess/job = new //a job partway through: what the janitor was at
		brain.current_goal = job
		brain.state = BOT_STATE_GOAL
	if(hascall(brain, "mind_injuries"))
		brain.vars["next_injury_look"] = 0
		call(brain, "mind_injuries")()
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/hurt_mid_job/on_timeout()
	fail_reason = "kept at [brain.current_goal ? brain.current_goal.type : "nothing"] at [round(bot.health)] health"
	brain.drop_goals("the scenario's over")
	return BOT_GYM_FAIL

/// Bot Shift watch1, flagged crit_untreated: fourteen lay in crit with no doctor on them, six dying there, with doctors idle on the level
/// who'd never heard. Only the dead were called in when somebody came across them. call_in_downed() (bot_playstyles.dm) calls in the living.
/datum/bot_scenario/bot_watch/found/downed_called_in
	name = "watch found: somebody down in crit in front of a bot is called in to Medical"
	desc = "An assistant in a room with a man down in crit, alive. It says so on the radio for Medical, and the doctors have heard (GLOB.bot_bodies_reported)."
	job = "Assistant"
	rule = "crit_untreated"
	time_limit = 20 SECONDS
	layout = list(
		"#######",
		"#B..C.#",
		"#######")
	var/mob/living/carbon/human/patient

/datum/bot_scenario/bot_watch/found/downed_called_in/post_spawn()
	..()
	patient = stand_in(first_marker("C"), "Down Patient")
	patient.mind_initialize()
	patient.adjustBruteLoss(patient.maxHealth + 20)
	brain.gym_scripted = FALSE
	brain.sociability = 1 //certain: the roll's what's being tested elsewhere

/datum/bot_scenario/bot_watch/found/downed_called_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(patient.stat == DEAD)
		fail_reason = "setup: the patient died"
		return BOT_GYM_FAIL
	if(WEAKREF(patient) in GLOB.bot_bodies_reported)
		log_line("called in: [patient] down in crit")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/downed_called_in/on_timeout()
	fail_reason = "a man down in crit in front of it, and never a word to Medical"
	return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/found/downed_called_in/release_run()
	GLOB.bot_bodies_reported -= WEAKREF(patient)
	qdel(patient)
	patient = null
	. = ..()

/// Bot Shift watch3, flagged bad_air_no_tank and seen in the trace: air hovering at the lungs' oxygen limit had bots open the valve,
/// "find air" on the very tile they stood on, shut the valve, and open it again a few seconds on: 14 times a minute for one officer, half
/// a station at it in run6. Shut, and made for, only in air well inside the limits now (air_trouble(), goals/refill_internals.dm).
/datum/bot_scenario/bot_watch/found/air_at_the_limit
	name = "watch found: air hovering at the oxygen limit, a bot on its tank keeps the valve open, not flicking it shut and open"
	desc = "A room whose oxygen goes a little under and a little over what lungs need, back and forth each second. The bot opens its tank's valve once and leaves it open while the air's like that: not shut, opened, shut every few seconds."
	job = "Assistant"
	rule = "bad_air_no_tank"
	time_limit = 30 SECONDS
	layout = list(
		"#######",
		"#B....#",
		"#.....#",
		"#######")
	var/flip = FALSE

/datum/bot_scenario/bot_watch/found/air_at_the_limit/post_spawn()
	..()
	brain.gym_scripted = FALSE
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen/engi(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/bot_watch/found/air_at_the_limit/make_goal()
	return null

/datum/bot_scenario/bot_watch/found/air_at_the_limit/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	flip = !flip
	// 15.2 kPa of oxygen and 16.4: a lung's limit is 16, so just short of it and just past it, at a normal pressure
	for(var/turf/open/T in get_area(bot))
		var/datum/gas_mixture/air = T.return_air()
		air.parse_gas_string(flip ? "o2=15.6;n2=88.4;TEMP=293.15" : "o2=16.8;n2=87.2;TEMP=293.15")
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/air_at_the_limit/on_timeout()
	var/opened = 0
	for(var/line in transcript)
		if(findtext(line, "opened the valve"))
			opened++
	if(opened > 2)
		fail_reason = "opened the valve [opened] times in 30 s"
		return BOT_GYM_FAIL
	if(!opened)
		fail_reason = "setup: never opened the valve"
		return BOT_GYM_FAIL
	log_line("opened the valve [opened] time\s, [bot.internal ? "still open" : "shut"] at the end")
	return BOT_GYM_PASS

/// Bot Shift watch3 run11, flagged shut_in: a scientist shut in Virology for twelve minutes, asking to be let out, and the bots who came
/// opened the Break Room's door and Isolation A's, inside the lab, five times. Virology's two airlocks are bolted and cycled from their
/// access buttons, and a bolted door was never one to ask about (doors_shutting_me_in(), bot_requests.dm). Hippie Station's own
/// Virology: station-wide, run by name with MAP=hippiestation.
/datum/bot_scenario/bot_watch/found/virology_let_out
	name = "watch found: somebody shut in Virology is let out through its airlock, from the access button, not through a door inside the lab"
	desc = "A scientist shut in Hippie Station's Virology asks to be let out; a virologist with access stands in the airlock between the two doors. The door it'd open is Virology's interior airlock, and pressing its button opens it."
	job = "Scientist"
	rule = "shut_in"
	station_wide = TRUE
	time_limit = 30 SECONDS
	var/mob/living/carbon/human/virologist
	var/obj/machinery/door/airlock/interior
	var/datum/bot_request/asked
	var/pressed_at = 0

/datum/bot_scenario/bot_watch/found/virology_let_out/post_spawn()
	..()
	for(var/obj/machinery/door/airlock/A as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(A.name == "Virology Interior Airlock")
			interior = A
			break
	if(!interior)
		return
	bot.forceMove(get_step(interior, SOUTH)) //in the lab
	bot.equip_to_slot_or_del(new /obj/item/radio/headset/headset_sci(bot), ITEM_SLOT_EARS) //on the station, a call gets out on telecomms or not at all
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_let_out_call = 0
	virologist = second_bot(get_step(interior, NORTH), "Vira Logist") //in the airlock, between the doors
	virologist.mind.assigned_role = "Virologist"
	var/obj/item/card/id/card = new(virologist)
	card.access = list(ACCESS_MEDICAL, ACCESS_VIROLOGY)
	virologist.equip_to_slot_or_del(card, ITEM_SLOT_ID)

/datum/bot_scenario/bot_watch/found/virology_let_out/make_goal()
	return null

/datum/bot_scenario/bot_watch/found/virology_let_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!interior)
		fail_reason = "setup: no Virology Interior Airlock on this map (MAP=hippiestation)"
		return BOT_GYM_FAIL
	if(pressed_at)
		if(!interior.density)
			log_line("the interior airlock's open")
			return BOT_GYM_PASS
		if(world.time > pressed_at + 5 SECONDS)
			fail_reason = "the button was pressed and the interior airlock stayed shut"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(!asked)
		brain.shut_in_checked_at = -1000
		brain.maybe_ask_to_be_let_out()
		for(var/datum/bot_request/R as anything in GLOB.bot_requests)
			if(!QDELETED(R) && R.caller_ref?.resolve() == bot && istype(R.kind, /datum/bot_request_kind/let_out))
				asked = R
				break
		return BOT_GYM_PENDING
	var/datum/bot_request_kind/let_out/K = asked.kind
	var/obj/machinery/door/D = K.door_for(virologist.bot_brain, asked)
	if(D != interior)
		fail_reason = "the virologist would open [D || "nothing"], not the interior airlock"
		return BOT_GYM_FAIL
	K.attend(virologist.bot_brain, asked)
	pressed_at = world.time
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/virology_let_out/on_timeout()
	fail_reason = asked ? "never got the door open" : "never asked to be let out"
	return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/found/virology_let_out/release_run()
	if(asked)
		qdel(asked)
		asked = null
	qdel(virologist)
	virologist = null
	. = ..()

/// Bot Shift watch3 run12, flagged shut_in: a traitor shut in six tiles of Engineering by the firelocks its own plasma fire brought down
/// tried twelve strolls at a go to places it had no way to, for half an hour. Shut in, a stroll stays in the tiles it can get to
/// (try_next_wander_candidate(), bot_brain.dm).
/datum/bot_scenario/bot_watch/found/shut_in_strolls
	name = "watch found: shut in a room, a bot strolls about in it, not off to places it has no way to"
	desc = "A room whose door the bot's ID doesn't open, and a bigger room beyond it. With nothing to do, its strolls are about the room it's in: not a dozen routes a go to the far side of the door."
	job = "Assistant"
	rule = "shut_in"
	time_limit = 25 SECONDS
	layout = list(
		"###########",
		"#B..#.....#",
		"#...D.....#",
		"#...#.....#",
		"###########")

/datum/bot_scenario/bot_watch/found/shut_in_strolls/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ARMORY)

/datum/bot_scenario/bot_watch/found/shut_in_strolls/post_spawn()
	..()
	brain.gym_scripted = FALSE

/datum/bot_scenario/bot_watch/found/shut_in_strolls/make_goal()
	return null

/datum/bot_scenario/bot_watch/found/shut_in_strolls/check()
	return bot_lost() ? BOT_GYM_FAIL : BOT_GYM_PENDING //the strolls over the whole time (on_timeout())

/datum/bot_scenario/bot_watch/found/shut_in_strolls/on_timeout()
	var/failed = 0
	var/inside = 0
	for(var/line in transcript)
		if(findtext(line, "couldn't reach the"))
			failed++
		if(findtext(line, "shut in here"))
			inside++
	if(failed > 3)
		fail_reason = "[failed] strolls to places it had no way to, [inside] about the room"
		return BOT_GYM_FAIL
	log_line("[inside] stroll\s about the room, [failed] to places it had no way to")
	return BOT_GYM_PASS

/// Batch assess2 run10, Jo Sandoval: let out of a room, the bot came back into it (away from the supermatter's radiation). Its strolls
/// kept out of the room it had been let out of for three minutes, and that was every stroll it had.
/datum/bot_scenario/bot_watch/found/shut_in_strolls/back_in
	name = "watch found: back in the room it was let out of a moment ago, a bot strolls about in it, not stood still for three minutes"
	desc = "As the shut-in room above, with the bot let out of this room a minute ago and back in it. It strolls about the room."

/datum/bot_scenario/bot_watch/found/shut_in_strolls/back_in/post_spawn()
	..()
	var/obj/machinery/door/airlock/A = first_placed("D")
	brain.let_out_of = list()
	for(var/turf/open/T in range(4, bot))
		if(T.x < A.x)
			brain.let_out_of[T] = TRUE
	brain.let_out_of_until = world.time + 2 MINUTES
	brain.let_out_at = world.time - 1 MINUTES

/datum/bot_scenario/bot_watch/found/shut_in_strolls/back_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/inside = 0
	for(var/line in transcript)
		if(findtext(line, "shut in here"))
			inside++
	return inside >= 2 ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/shut_in_strolls/back_in/on_timeout()
	fail_reason = "stood still, no strolls about the room"
	return BOT_GYM_FAIL

/// Bot Shift watch4 run1 and run10, flagged bad_air_no_tank 51 times and shut_in 37: a traitor opened a plasma canister in a hallway and a
/// thin haze, 0.05 to 0.3 kPa, spread over half the station in patches. Bots on their tanks dropped their work to "get out", turned down
/// every job in it ("somewhere I can't breathe and I'm not suited up", mask on and valve open), and shut the valve on each good tile and
/// opened it on the next, till their emergency tanks were empty (on_own_air_in(), emergency_internals(), goals/refill_internals.dm).
/datum/bot_scenario/bot_watch/found/plasma_haze
	name = "watch found: a thin plasma haze, a bot on its tank goes on with what it's doing and keeps its valve open"
	desc = "A room with 0.1 kPa of plasma in its air, clean one second in four. The bot opens its tank's valve, doesn't run off to find air, walks over to the table when it's sent, and doesn't shut the valve at each clean breath."
	job = "Assistant"
	rule = "bad_air_no_tank"
	time_limit = 40 SECONDS
	layout = list(
		"#############",
		"#B..........#",
		"#..........t#",
		"#############")
	/// Seconds since it started
	var/ticks = 0
	var/sent = FALSE

/datum/bot_scenario/bot_watch/found/plasma_haze/setup()
	haze(TRUE)

/datum/bot_scenario/bot_watch/found/plasma_haze/post_spawn()
	..()
	brain.gym_scripted = FALSE
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/tank/internals/emergency_oxygen/engi(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/bot_watch/found/plasma_haze/make_goal()
	return null

/// 0.1 kPa of plasma in normal air (a lung's limit is 0.05), or the same air with none.
/datum/bot_scenario/bot_watch/found/plasma_haze/proc/haze(on)
	for(var/turf/open/T in arena_area)
		var/datum/gas_mixture/air = T.return_air()
		air.parse_gas_string(on ? "o2=21.8;n2=82.2;plasma=0.1;TEMP=293.15" : "o2=21.8;n2=82.2;TEMP=293.15")

/datum/bot_scenario/bot_watch/found/plasma_haze/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	ticks++
	haze(ticks % 4 != 0)
	var/opened = 0
	var/closed = 0
	var/walked = FALSE
	for(var/line in transcript)
		if(findtext(line, "getting out") || findtext(line, "not suited up"))
			fail_reason = "on its tank in the haze: [line]"
			return BOT_GYM_FAIL
		if(findtext(line, "opened the valve"))
			opened++
		if(findtext(line, "closed the valve"))
			closed++
		if(findtext(line, "walk_up_to succeeded"))
			walked = TRUE
	if(opened > 2 || closed > 1)
		fail_reason = "opened the valve [opened] times and shut it [closed] in [ticks] s"
		return BOT_GYM_FAIL
	if(!sent && bot.internal && ticks >= 5)
		sent = TRUE
		var/obj/structure/table/table
		for(var/turf/T in markers["t"])
			table = locate() in T
		var/path = text2path("/datum/bot_goal/walk_up_to")
		if(!table || !path || !brain.assign_goal(new path(table)))
			fail_reason = "turned down a walk over to the table, on its tank"
			return BOT_GYM_FAIL
	if(walked && ticks >= 20)
		log_line("on its tank: valve opened [opened] time\s, shut [closed], walked over to the table")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/plasma_haze/on_timeout()
	fail_reason = sent ? "never got to the table" : "never opened its valve"
	return BOT_GYM_FAIL

/// Bot Shift watch4 run6: a doctor answered the officer's call for Parker Osei, a pale prisoner kept in the Courtroom for Medical, walked
/// over, found nothing it could do there and went; the officer said "No answer from Medical" and put him in a cell. 11 of the 12 called
/// for in watch4 went that way. Blood was only given in Medbay (give_blood/resolve_target()). Hippie Station's own Courtroom, with its
/// drips in Medbay and the Brig: station-wide, run by name with MAP=hippiestation.
/datum/bot_scenario/bot_watch/found/kept_prisoner_blood
	name = "watch found: a pale prisoner Security's keeping in the Courtroom for a doctor is put on a drip by the doctor who came"
	desc = "Hippie Station's Courtroom: a prisoner in cuffs, pale from losing blood, held by the officer keeping them there for Medical, and the doctor who answered the call beside them with a pack of O- in hand. It fetches a drip, wheels it over and puts them on it."
	job = "Medical Doctor"
	rule = "crit_untreated"
	station_wide = TRUE
	time_limit = 120 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")
	var/mob/living/carbon/human/prisoner
	var/mob/living/carbon/human/officer
	var/next_round = 0

/datum/bot_scenario/bot_watch/found/kept_prisoner_blood/post_spawn()
	..()
	var/area/court = locate(/area/security/courtroom) in GLOB.sortedAreas
	if(!court)
		return
	var/list/spots = list()
	for(var/turf/open/floor/T in court)
		if(!is_blocked_turf(T, TRUE) && !bot_turf_is_deadly(T))
			spots += T
	var/turf/here //in the open: floor all round, so nobody's boxed in behind anybody else
	for(var/turf/T as anything in spots)
		var/open = TRUE
		for(var/direction in GLOB.alldirs)
			if(!(get_step(T, direction) in spots))
				open = FALSE
				break
		if(open)
			here = T
			break
	if(!here)
		return
	prisoner = stand_in(here, "Pat Prisoner")
	prisoner.handcuffed = new /obj/item/restraints/handcuffs(prisoner)
	prisoner.update_handcuffed()
	prisoner.blood_volume = 400 //pale: under BLOOD_VOLUME_SAFE
	officer = second_bot(get_step(here, EAST), "Sam Officer")
	officer.mind.assigned_role = "Security Officer"
	var/datum/bot_goal/brig_prisoner/brig_care/G = new(prisoner, null)
	officer.bot_brain.current_goal = G
	officer.bot_brain.state = BOT_STATE_GOAL
	GLOB.bot_work_claims[REF(prisoner)] = officer.bot_brain
	officer.start_pulling(prisoner)
	bot.forceMove(get_step(here, WEST))
	give_job_id(list(ACCESS_MEDICAL, ACCESS_MAINT_TUNNELS))
	bot.put_in_hands(new /obj/item/reagent_containers/blood/OMinus(bot))
	brain.gym_run = null //a doctor on the station, Medbay being Medbay
	log_line("Sam Officer keeps [prisoner] ([round(prisoner.blood_volume)] blood) in [get_area_name(here, TRUE)] for a doctor, holding them")

/datum/bot_scenario/bot_watch/found/kept_prisoner_blood/make_goal()
	return null

/datum/bot_scenario/bot_watch/found/kept_prisoner_blood/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!prisoner)
		fail_reason = "setup: no Courtroom with room for three on this map (MAP=hippiestation)"
		return BOT_GYM_FAIL
	if(call(/proc/bot_on_a_drip)(prisoner))
		log_line("[prisoner] on a drip, [round(prisoner.blood_volume)] blood")
		return BOT_GYM_PASS
	// Its round on arriving, as bot_request_kind/medical/attend() does, and every few seconds after while it has nothing in hand
	if(!brain.current_goal && world.time >= next_round)
		if(!next_round) //what the doctor makes of them, once: the first thing to read when it fails
			log_line("kept for a doctor: [brain.kept_for_a_doctor(prisoner)], taken: [brain.taken_by_another(prisoner)], needs blood: [bot_needs_blood(prisoner)], in Medbay: [brain.in_my_medbay(prisoner)], [get_dist(bot, prisoner)] tiles off")
		next_round = world.time + 5 SECONDS
		brain.called_patient = WEAKREF(prisoner)
		brain.called_patient_until = world.time + 2 MINUTES
		brain.try_medical_round()
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/kept_prisoner_blood/on_timeout()
	fail_reason = "[prisoner] never put on a drip ([brain.current_goal ? "doing [brain.current_goal.type]" : "nothing in hand"])"
	return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/found/kept_prisoner_blood/release_run()
	if(prisoner)
		GLOB.bot_work_claims -= REF(prisoner)
	brain.gym_run = src
	return ..()

/// Bot Shift watch6 run4, flagged shut_in for the last 25 minutes of the shift: the Warden went into MetaStation's Virology airlock (the
/// six tiles between its two doors) for air while its outer door stood open, and the firelock on that door came down behind him. The
/// call to be let out named only the inner airlock, whose console is in the lab, and nobody gets into the lab but through that airlock:
/// 21 calls, nobody to take one, the Captain at the door chatting with him through it. The firelock is in the call now, for anybody with
/// a crowbar (maybe_ask_to_be_let_out(), let_out/door_for(), bot_requests.dm). MetaStation's own Virology: station-wide, run by name
/// with MAP=metastation.
/datum/bot_scenario/bot_watch/found/virology_airlock_let_out
	name = "watch found: shut in the Virology airlock by a firelock, an engineer with a crowbar pries it and lets them out"
	desc = "A Warden in MetaStation's Virology airlock, between its two doors: the outer airlock stands open and its firelock is down. The Warden asks to be let out; an engineer with a crowbar and no Virology access, outside in the anteroom, takes the call, pries the firelock and the Warden walks out."
	job = "Warden"
	rule = "shut_in"
	station_wide = TRUE
	time_limit = 40 SECONDS
	var/mob/living/carbon/human/engineer
	var/obj/machinery/door/airlock/exterior
	var/obj/machinery/door/firedoor/firelock
	var/datum/bot_request/asked
	var/taken = FALSE

/datum/bot_scenario/bot_watch/found/virology_airlock_let_out/post_spawn()
	..()
	for(var/obj/machinery/door/airlock/A as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(A.name == "Virology Exterior Airlock")
			exterior = A
			break
	if(!exterior)
		return
	firelock = locate() in get_turf(exterior)
	if(!firelock)
		return
	exterior.unbolt()
	INVOKE_ASYNC(exterior, TYPE_PROC_REF(/obj/machinery/door/airlock, open)) //cycled by a doctor a moment ago: autoclose is off, it stays open
	INVOKE_ASYNC(firelock, TYPE_PROC_REF(/obj/machinery/door/firedoor, close))
	bot.forceMove(get_step(exterior, WEST)) //in the airlock, between the doors
	var/obj/item/card/id/card = new(bot)
	card.access = list(ACCESS_SECURITY, ACCESS_SEC_DOORS, ACCESS_BRIG, ACCESS_ARMORY, ACCESS_COURT, ACCESS_MAINT_TUNNELS, ACCESS_MORGUE)
	bot.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	bot.equip_to_slot_or_del(new /obj/item/radio/headset/headset_sec(bot), ITEM_SLOT_EARS) //on the station, a call gets out on telecomms or not at all
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_let_out_call = world.time + 1 MINUTES //asked in check(), once the doors are still
	engineer = second_bot(get_step(get_step(exterior, EAST), EAST), "Engi Neer") //in the anteroom outside
	engineer.mind.assigned_role = "Station Engineer"
	var/obj/item/card/id/eng_card = new(engineer)
	eng_card.access = list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP, ACCESS_MAINT_TUNNELS, ACCESS_CONSTRUCTION)
	engineer.equip_to_slot_or_del(eng_card, ITEM_SLOT_ID)
	engineer.equip_to_slot_or_del(new /obj/item/crowbar(engineer), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/bot_watch/found/virology_airlock_let_out/make_goal()
	return null

/datum/bot_scenario/bot_watch/found/virology_airlock_let_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!exterior || !firelock)
		fail_reason = "setup: no Virology Exterior Airlock with a firelock on this map (MAP=metastation)"
		return BOT_GYM_FAIL
	if(bot.x > exterior.x)
		log_line("out of the airlock")
		return BOT_GYM_PASS
	if(!asked)
		if(!firelock.density || firelock.operating || exterior.density || exterior.operating)
			return BOT_GYM_PENDING //the doors still on their way
		brain.shut_in_checked_at = -1000
		brain.next_let_out_call = 0
		brain.maybe_ask_to_be_let_out()
		for(var/datum/bot_request/R as anything in GLOB.bot_requests)
			if(!QDELETED(R) && R.caller_ref?.resolve() == bot && istype(R.kind, /datum/bot_request_kind/let_out))
				asked = R
				break
		if(asked)
			var/list/doors = islist(asked.detail) ? asked.detail : list()
			log_line("asked to be let out; the call's doors: [english_list(doors)]")
		return BOT_GYM_PENDING
	if(!taken)
		var/datum/bot_brain/eng = engineer.bot_brain
		var/datum/bot_request_kind/let_out/K = asked.kind
		var/obj/machinery/door/D = K.door_for(eng, asked)
		if(D != firelock)
			fail_reason = "the engineer would open [D || "nothing"], not the firelock: nobody to take the call"
			return BOT_GYM_FAIL
		taken = eng.take_call(asked)
		if(!taken)
			fail_reason = "the engineer couldn't take the call"
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/virology_airlock_let_out/on_timeout()
	fail_reason = asked ? (taken ? "the engineer took the call, and the Warden's still in the airlock" : "nobody took the call") : "never asked to be let out"
	return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/found/virology_airlock_let_out/release_run()
	if(asked)
		qdel(asked)
		asked = null
	qdel(engineer)
	engineer = null
	if(firelock?.density)
		INVOKE_ASYNC(firelock, TYPE_PROC_REF(/obj/machinery/door/firedoor, open))
	if(exterior)
		if(!exterior.density)
			INVOKE_ASYNC(exterior, TYPE_PROC_REF(/obj/machinery/door/airlock, close))
		addtimer(CALLBACK(exterior, TYPE_PROC_REF(/obj/machinery/door/airlock, bolt)), 2 SECONDS)
	. = ..()

/// Bot Shift watch6 run12, flagged shut_in for the last 24 minutes of the shift: a prisoner let out of its cell got into MetaStation's
/// Brig Control, then the storeroom off it, Secure Gear Storage. The Captain came and opened the storeroom's door; it walked out into
/// Brig Control, still shut in there, and its next stroll took it straight back into the storeroom while the door stood open. The
/// door shut behind it and it asked again: twelve doors opened for it, and it never left. MetaStation's own Brig Control: station-wide,
/// run by name with MAP=metastation.
/datum/bot_scenario/bot_watch/found/brig_control_way_out
	name = "watch found: let out of a storeroom into Brig Control, it doesn't stroll back in while the door's open"
	desc = "An assistant shut in Secure Gear Storage, off MetaStation's Brig Control, every door shut. The Captain, in Brig Control, opens the storeroom's door for it; it walks out, and in the 15 s the door then stands open it doesn't go back in."
	job = "Assistant"
	rule = "shut_in"
	station_wide = TRUE
	time_limit = 40 SECONDS
	var/mob/living/carbon/human/captain
	var/obj/machinery/door/airlock/way_out
	var/obj/machinery/door/airlock/storeroom_door
	var/datum/bot_request/asked
	var/out_at = 0
	var/back_in = 0

/datum/bot_scenario/bot_watch/found/brig_control_way_out/post_spawn()
	..()
	for(var/obj/machinery/door/airlock/A as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(A.name == "Brig Control" && istype(get_area(get_step(A, NORTH)), /area/security/warden) && istype(get_area(get_step(A, SOUTH)), /area/security/brig))
			way_out = A
			break
	if(!way_out)
		return
	storeroom_door = locate() in locate(way_out.x, way_out.y + 4, way_out.z)
	if(!storeroom_door)
		return
	for(var/obj/machinery/door/airlock/A in range(10, way_out))
		if(!A.density)
			INVOKE_ASYNC(A, TYPE_PROC_REF(/obj/machinery/door/airlock, close))
	bot.forceMove(locate(way_out.x, way_out.y + 6, way_out.z)) //in the storeroom
	var/obj/item/card/id/card = new(bot)
	card.access = list(ACCESS_MAINT_TUNNELS)
	bot.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	bot.equip_to_slot_or_del(new /obj/item/radio/headset(bot), ITEM_SLOT_EARS)
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_let_out_call = world.time + 1 MINUTES //asked in check(), once the doors are still
	captain = second_bot(locate(way_out.x, way_out.y + 3, way_out.z), "Cap Tain") //in Brig Control, in front of the storeroom's door, where the shift's Captain stood
	captain.mind.assigned_role = "Captain"
	var/obj/item/card/id/cap_card = new(captain)
	cap_card.access = get_all_accesses()
	captain.equip_to_slot_or_del(cap_card, ITEM_SLOT_ID)
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))

/// Into the storeroom again once it was out of it
/datum/bot_scenario/bot_watch/found/brig_control_way_out/proc/bot_moved(atom/movable/mover, atom/old_loc)
	SIGNAL_HANDLER
	if(out_at && storeroom_door && bot.y > storeroom_door.y)
		back_in++

/// Out: in the doorway or past it. With the Captain stood in front of the door, the walk out ends in the doorway, as in the shift.
/datum/bot_scenario/bot_watch/found/brig_control_way_out/proc/bot_out()
	return bot.y <= storeroom_door.y && brain.current_goal?.type != /datum/bot_goal/walk_up_to

/datum/bot_scenario/bot_watch/found/brig_control_way_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!way_out || !storeroom_door)
		fail_reason = "setup: no Brig Control with Secure Gear Storage off it on this map (MAP=metastation)"
		return BOT_GYM_FAIL
	if(back_in)
		fail_reason = "back into the storeroom [world.time - out_at < 0 ? 0 : round((world.time - out_at) / 10)] s after it was let out of it"
		return BOT_GYM_FAIL
	if(out_at)
		if(!storeroom_door.density)
			storeroom_door.autoclose = FALSE //stood open, as when somebody holds it
		if(world.time > out_at + 15 SECONDS)
			log_line("out of the storeroom 15 s with its door open, not back in")
			return BOT_GYM_PASS
		return BOT_GYM_PENDING
	if(asked && bot_out())
		out_at = world.time
		log_line("out in Brig Control")
		// In the doorway, where the shift's walk out ended: the Captain stood on the tile it was walking to, and the walk counted as there.
		// A look from the doorway has both rooms as one, the storeroom's door being open with the bot in it.
		storeroom_door.autoclose = FALSE
		if(get_turf(bot) != get_turf(storeroom_door) && !storeroom_door.density)
			bot.forceMove(get_turf(storeroom_door))
		// Twenty stroll picks in a row (one or two come in the 15 s, so whether one goes back in is a coin toss): how many are in the storeroom
		var/picks_in = 0
		brain.shut_in_checked_at = -1000 //a fresh look, with the storeroom's door open: what the shift's next stroll saw
		brain.region_floods = null
		for(var/i in 1 to 20)
			brain.pursue_target = null
			brain.wander_retry_count = 1
			brain.try_next_wander_candidate()
			var/turf/T = get_turf(brain.pursue_target)
			if(T && T.y > storeroom_door.y && T.x >= storeroom_door.x - 2 && T.x <= storeroom_door.x + 1)
				picks_in++
		if(picks_in)
			fail_reason = "[picks_in] of 20 strolls picked a spot back in the storeroom while its door stood open"
			return BOT_GYM_FAIL
		log_line("20 strolls picked, none back in the storeroom")
		return BOT_GYM_PENDING
	if(!asked)
		if(storeroom_door.operating)
			return BOT_GYM_PENDING
		brain.shut_in_checked_at = -1000
		brain.next_let_out_call = 0
		brain.maybe_ask_to_be_let_out()
		for(var/datum/bot_request/R as anything in GLOB.bot_requests)
			if(!QDELETED(R) && R.caller_ref?.resolve() == bot && istype(R.kind, /datum/bot_request_kind/let_out))
				asked = R
				break
		if(!asked)
			return BOT_GYM_PENDING
		var/datum/bot_request_kind/let_out/K = asked.kind
		var/obj/machinery/door/D = K.door_for(captain.bot_brain, asked)
		if(D != storeroom_door)
			fail_reason = "the Captain would open [D || "nothing"], not the storeroom's door"
			return BOT_GYM_FAIL
		asked.taken_by = captain.bot_brain //taken, as take_call() marks it: the call's own offer a few seconds on (bot_offer_if_heard()) passes it by
		K.attend(captain.bot_brain, asked)
		GLOB.bot_requests -= asked //answered, as answer_call's end does: not taken again from its old list of the storeroom's doors
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/brig_control_way_out/on_timeout()
	fail_reason = asked ? "never got out of the storeroom" : "never asked to be let out"
	return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/found/brig_control_way_out/release_run()
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	if(asked)
		qdel(asked)
		asked = null
	qdel(captain)
	captain = null
	if(storeroom_door)
		storeroom_door.autoclose = TRUE
		if(!storeroom_door.density)
			INVOKE_ASYNC(storeroom_door, TYPE_PROC_REF(/obj/machinery/door/airlock, close))
	. = ..()

/// Bot Shift watch6 run12: a greytider arrested on a raid was processed into a cell and let out half a minute later, still counting as
/// having broken in where it was (broke_in_lately(), goals/greytide.dm). Shut in Brig Control after, it tried to hack its way out with no
/// multitool every two minutes and never asked to be let out. Processed into a cell, the raid's over (bot_note_uncuffed_in_cell()).
/datum/bot_scenario/bot_watch/found/released_asks_out
	name = "watch found: arrested on a raid and let out of its cell, shut in after, it asks to be let out instead of breaking out"
	desc = "A raider, caught and processed into a cell since its raid, shut in a room whose door its ID doesn't open: it asks on the radio to be let out, as anybody let out of the Brig does, not off to hack the door the way it came."
	job = "Assistant"
	rule = "shut_in"
	time_limit = 15 SECONDS
	layout = list(
		"###########",
		"#B..#.....#",
		"#...D.....#",
		"#...#.....#",
		"###########")

/datum/bot_scenario/bot_watch/found/released_asks_out/setup()
	var/obj/machinery/door/airlock/A = first_placed("D")
	A.req_access = list(ACCESS_ARMORY)

/datum/bot_scenario/bot_watch/found/released_asks_out/post_spawn()
	..()
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_let_out_call = 0
	brain.broke_in_until = world.time + 10 MINUTES //its raid
	bot_note_uncuffed_in_cell(bot) //caught, and processed into a cell; let out since

/datum/bot_scenario/bot_watch/found/released_asks_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(istype(brain.current_goal, /datum/bot_goal/tide/break_out))
		fail_reason = "set off to break out the way it came: still taken for a raider"
		return BOT_GYM_FAIL
	brain.shut_in_checked_at = -1000
	brain.maybe_ask_to_be_let_out()
	for(var/datum/bot_request/R as anything in GLOB.bot_requests)
		if(!QDELETED(R) && R.caller_ref?.resolve() == bot && istype(R.kind, /datum/bot_request_kind/let_out))
			log_line("asked to be let out")
			GLOB.bot_requests -= R //off the list, not deleted on it: the hard delete left a null that every later look through the calls ran into
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/released_asks_out/on_timeout()
	fail_reason = "never asked to be let out"
	return BOT_GYM_FAIL

/// Bot Shift watch6 run12: MetaStation's Shared Engineering Storage, its airlock with a firelock come down under it. The Captain came to let
/// an assistant out and opened the airlock; the firelock under it stayed down, and the walk out had no way through. Whoever lets somebody
/// out opens both (let_out/attend(), door_for(), bot_requests.dm).
/datum/bot_scenario/bot_watch/found/airlock_and_firelock
	name = "watch found: an airlock with its firelock down under it, the one letting them out opens both"
	desc = "An assistant shut in a small room whose one door is an airlock with a firelock come down under it. An engineer outside, with access and a crowbar, takes the call: the firelock pried and the airlock opened, the assistant walks out."
	job = "Assistant"
	rule = "shut_in"
	time_limit = 30 SECONDS
	layout = list(
		"###########",
		"#B..D.....#",
		"###########")
	var/obj/machinery/door/airlock/door
	var/obj/machinery/door/firedoor/firelock
	var/mob/living/carbon/human/engineer
	var/datum/bot_request/asked
	var/taken = FALSE

/datum/bot_scenario/bot_watch/found/airlock_and_firelock/setup()
	door = first_placed("D")
	door.req_access = list(ACCESS_ENGINE)
	firelock = new(get_turf(door))
	INVOKE_ASYNC(firelock, TYPE_PROC_REF(/obj/machinery/door, close))

/datum/bot_scenario/bot_watch/found/airlock_and_firelock/post_spawn()
	..()
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	brain.next_let_out_call = world.time + 1 MINUTES //asked in check(), once the doors are still
	engineer = second_bot(locate(door.x + 3, door.y, door.z), "Engi Neer")
	engineer.mind.assigned_role = "Station Engineer"
	var/obj/item/card/id/card = new(engineer)
	card.access = list(ACCESS_ENGINE, ACCESS_MAINT_TUNNELS)
	engineer.equip_to_slot_or_del(card, ITEM_SLOT_ID)
	engineer.equip_to_slot_or_del(new /obj/item/crowbar(engineer), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/bot_watch/found/airlock_and_firelock/make_goal()
	return null

/datum/bot_scenario/bot_watch/found/airlock_and_firelock/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.x > door.x)
		log_line("out past the door")
		return BOT_GYM_PASS
	if(!asked)
		if(!firelock.density || firelock.operating || !door.density || door.operating)
			return BOT_GYM_PENDING //the doors still on their way
		brain.shut_in_checked_at = -1000
		brain.next_let_out_call = 0
		brain.maybe_ask_to_be_let_out()
		for(var/datum/bot_request/R as anything in GLOB.bot_requests)
			if(!QDELETED(R) && R.caller_ref?.resolve() == bot && istype(R.kind, /datum/bot_request_kind/let_out))
				asked = R
				break
		if(asked)
			var/list/doors = islist(asked.detail) ? asked.detail : list()
			log_line("asked to be let out; the call's doors: [english_list(doors)]")
		return BOT_GYM_PENDING
	if(!taken)
		var/datum/bot_request_kind/let_out/K = asked.kind
		if(!K.door_for(engineer.bot_brain, asked))
			fail_reason = "the engineer would open nothing"
			return BOT_GYM_FAIL
		taken = engineer.bot_brain.take_call(asked)
		if(!taken)
			fail_reason = "the engineer couldn't take the call"
			return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/airlock_and_firelock/on_timeout()
	fail_reason = asked ? (taken ? "the engineer took the call, and the assistant's still in: [firelock.density ? "the firelock" : "the airlock"] shut" : "nobody took the call") : "never asked to be let out"
	return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/found/airlock_and_firelock/release_run()
	if(asked)
		qdel(asked)
		asked = null
	qdel(engineer)
	engineer = null
	. = ..()

/// Bot Shift watch6 run12: the Captain, a greytider, pried its way into MetaStation's Shared Engineering Storage to shove an assistant, and the
/// firelock came down again behind it. A crowbar in its pocket, it walked the room with the assistant for the rest of the shift: a stroll
/// doesn't plan through a shut firelock, and the pry out was only for a bot with no crowbar (try_pry_my_way_out(), goals/acquire_tool.dm).
/datum/bot_scenario/bot_watch/found/crowbar_in_pocket
	name = "watch found: shut in behind a firelock with a crowbar in its pocket, it pries its way out"
	desc = "A Captain in a small room whose one doorway has a firelock down in it, and a crowbar in its pocket. It goes over to the firelock, pries it and walks out."
	job = "Captain"
	rule = "shut_in"
	time_limit = 30 SECONDS
	layout = list(
		"###########",
		"#B..F.....#",
		"###########")
	var/obj/machinery/door/firedoor/firelock

/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/setup()
	firelock = first_placed("F")

/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/post_spawn()
	..()
	brain.gym_scripted = FALSE
	brain.gym_asks_out = TRUE
	bot.equip_to_slot_or_del(new /obj/item/crowbar(bot), ITEM_SLOT_LPOCKET)

/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/make_goal()
	return null

/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.x > firelock.x)
		log_line("out past the firelock")
		return BOT_GYM_PASS
	if(!firelock.density || firelock.operating)
		return BOT_GYM_PENDING
	if(!brain.current_goal) //the look it takes now and then, sooner
		brain.shut_in_checked_at = -1000
		brain.next_let_out_call = 0
		brain.maybe_ask_to_be_let_out()
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/on_timeout()
	fail_reason = firelock.density ? "still in behind the firelock, the crowbar in its pocket" : "pried the firelock and never walked out"
	return BOT_GYM_FAIL

/// The same, under a full gym's load: out through the firelock it had pried, it strolled straight back into the room three seconds after.
/// One let out by somebody keeps out of the room three minutes (kept_out_of(), bot_brain.dm); one that pried its own way out does too now.
/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/stays_out
	name = "watch found: pried its own way out of a room, it doesn't stroll back in"
	desc = "The Captain shut in behind a firelock with a crowbar in its pocket pries it and walks out. With the firelock left open, none of twenty stroll picks is back in the room, and it doesn't go back in over the next 15 s."
	time_limit = 45 SECONDS
	var/out_at = 0
	var/back_in = 0

/// Into the room again once it was out of it
/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/stays_out/proc/bot_moved(atom/movable/mover, atom/old_loc)
	SIGNAL_HANDLER
	if(out_at && firelock && bot.x < firelock.x)
		back_in++

/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/stays_out/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(back_in)
		fail_reason = "back into the room [round((world.time - out_at) / 10)] s after it pried its way out"
		return BOT_GYM_FAIL
	if(out_at)
		if(world.time > out_at + 15 SECONDS)
			log_line("out 15 s with the firelock open, not back in")
			return BOT_GYM_PASS
		return BOT_GYM_PENDING
	if(bot.x <= firelock.x)
		return ..() //still prying its way out
	out_at = world.time
	log_line("out past the firelock")
	// Twenty stroll picks in a row (one or two come in the 15 s, so whether one goes back in is a coin toss): how many are in the room
	var/picks_in = 0
	brain.shut_in_checked_at = -1000 //a fresh look, with the firelock open
	brain.region_floods = null
	for(var/i in 1 to 20)
		brain.pursue_target = null
		brain.wander_retry_count = 1
		brain.try_next_wander_candidate()
		var/turf/T = get_turf(brain.pursue_target)
		if(T && T.x < firelock.x)
			picks_in++
	if(picks_in)
		fail_reason = "[picks_in] of 20 strolls picked a spot back in the room it pried its way out of"
		return BOT_GYM_FAIL
	log_line("20 strolls picked, none back in the room")
	RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/stays_out/release_run()
	if(bot)
		UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	. = ..()

/datum/bot_scenario/bot_watch/found/crowbar_in_pocket/stays_out/on_timeout()
	fail_reason = firelock.density ? "still in behind the firelock, the crowbar in its pocket" : "pried the firelock and never walked out"
	return BOT_GYM_FAIL

/// Found proving the storeroom fix above: a door opened for a bot while it was opening a locker it had walked up to. The locker was opened
/// from inside the route search that ended on arrival there, and the click takes a moment (human_pause()); the walk out started in that
/// moment had its route search put off a tick, turned away as the first search was still running, and was left with no route and nothing
/// walking it: 24 s stood still till the stall check gave it up (pursue(), bot_movement.dm).
/datum/bot_scenario/bot_watch/found/walk_set_off_mid_click
	name = "watch found: a walk set off while it's opening a locker it walked up to still gets walked"
	desc = "A bot beside a locker, two seconds from its next click, walks up to the locker and opens it; while the click to open it is under way, it sets off on a stroll to the far end of the room. It steps off within 3 s of the click being done: the old code put the stroll's route search off a tick, the click was still under way then, and the stroll was left with no route and nothing walking it till the stall check (24 s in the storeroom)."
	job = "Assistant"
	rule = "stuck_walk"
	time_limit = 12 SECONDS
	layout = list(
		"##########",
		"#L########",
		"#B.......#",
		"##########")
	var/obj/structure/closet/locker
	var/turf/far
	var/set_off = FALSE
	var/set_off_at = 0
	/// When the click on the locker is done (mid_click_until): the walk's timed from there, as the bot can't step before
	var/click_done_at = 0
	var/first_step_at = 0

/// Its first step on the walk
/datum/bot_scenario/bot_watch/found/walk_set_off_mid_click/proc/bot_moved(atom/movable/mover, atom/old_loc)
	SIGNAL_HANDLER
	if(!first_step_at)
		first_step_at = world.time

/datum/bot_scenario/bot_watch/found/walk_set_off_mid_click/setup()
	locker = first_placed("L")

/datum/bot_scenario/bot_watch/found/walk_set_off_mid_click/make_goal()
	return null

/datum/bot_scenario/bot_watch/found/walk_set_off_mid_click/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!set_off)
		set_off = TRUE
		far = locate(bot.x + 7, bot.y, bot.z)
		brain.next_click_time = world.time + 2 SECONDS //it's just clicked something: the locker's click waits for its next
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), locker, "locker") //there already: opened on arrival, from inside the route search
		if(!brain.repathing)
			fail_reason = "setup: the locker wasn't being opened from inside a route search"
			return BOT_GYM_FAIL
		log_line("opening the locker from inside a route search: a stroll to the far end now")
		set_off_at = world.time
		click_done_at = max(world.time, brain.mid_click_until)
		RegisterSignal(bot, COMSIG_MOVABLE_MOVED, PROC_REF(bot_moved))
		INVOKE_ASYNC(brain, TYPE_PROC_REF(/datum/bot_brain, pursue), far, "wander")
		return BOT_GYM_PENDING
	// Timed from the click's end: it steps as the click's done. The click is a long one (next_click_time): with the quick one a bot makes on
	// a locker it hasn't just clicked (0.2-0.6 s) the old code's put-off search could come after it and get through (1.7 s in the gym), and
	// the walk was a goal's walk at first, which its next tick runs again: both left the old code too close to the new to tell apart.
	if(first_step_at && first_step_at - click_done_at > 3 SECONDS)
		fail_reason = "stood [(first_step_at - click_done_at) / 10] s after the click before the walk got a route"
		return BOT_GYM_FAIL
	if(get_dist(bot, far) <= 1)
		log_line("first step [(first_step_at - set_off_at) / 10] s after the walk was given, [(first_step_at - click_done_at) / 10] s after the click; walked to the far end")
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/bot_watch/found/walk_set_off_mid_click/release_run()
	UnregisterSignal(bot, COMSIG_MOVABLE_MOVED)
	. = ..()

/datum/bot_scenario/bot_watch/found/walk_set_off_mid_click/on_timeout()
	fail_reason = "stood at the locker: the stroll set off mid-click had no route and nothing walking it"
	return BOT_GYM_FAIL

/datum/bot_scenario/bot_watch/rad_suit_no_hood
	name = "watch: a bot in a radiation suit with its hood off is flagged bare_head"
	desc = "A scientist in the radiation suit, the hood in its bag. Flagged."
	job = "Scientist"
	rule = "bare_head"

/datum/bot_scenario/bot_watch/rad_suit_no_hood/post_spawn()
	..()
	if(bot.head)
		qdel(bot.head)
	if(bot.wear_suit)
		qdel(bot.wear_suit)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/radiation(bot), ITEM_SLOT_OCLOTHING)
	new /obj/item/clothing/head/radiation(bot.back || get_turf(bot))
