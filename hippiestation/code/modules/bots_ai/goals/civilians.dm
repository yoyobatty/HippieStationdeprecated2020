// Civilians and command: the jobs whose work is mostly a matter of being somewhere and being seen at it.
//
//  - a Mime can't speak (mind.miming), so everything a bot would have said comes out as a gesture
//  - a Clown or a Mime with somebody nearby puts on a bit of a show: the horn and a joke, or the invisible wall
//  - whoever has an office spends some of the shift sat at the desk in it (the HoP says the desk is open)
//  - the Captain picks the nuclear disk up and keeps it, and says a word to the crew over the announcement
//    system once the shift is under way
//  - the Chaplain, and the doctors when nobody needs treating, take the dead to the morgue: drag the body to a
//    free tray, slide it in, shut the drawer

// ---------------------------------------------------------------------------------------------
// Mime
// ---------------------------------------------------------------------------------------------

GLOBAL_LIST_INIT(bot_mime_gestures, list("gestures.", "waves a hand about.", "mimes something.", "shrugs expressively.", "pulls a face."))
GLOBAL_LIST_INIT(bot_mime_acts, list(
	"presses both hands flat against an invisible wall.",
	"feels along an invisible wall, looking for the way out.",
	"hauls on an invisible rope, hand over hand.",
	"leans into an invisible wind.",
	"juggles three invisible balls.",
	"is trapped in an invisible box!",
	"walks down an invisible staircase.",
	"takes a deep bow.",
))
GLOBAL_LIST_INIT(bot_clown_lines, list(
	"Honk!",
	"Why did the clown go to medbay? He was feeling a little funny.",
	"What do you call a security officer with a banana? An upgrade.",
	"I'd tell you a joke about the engine, but it'd blow up in my face.",
	"Knock knock. Who's there? Honk.",
	"I'm not saying the captain's a clown. That would be an insult to my profession.",
	"What's the difference between a clown and an assistant? I chose this.",
	"Why did the clown get banned from the bar? He kept making faces at the drinks.",
	"I was going to tell a joke about toxins, but it'd go off too soon.",
	"What do you call a clown who got spaced? A close call.",
	"Knock knock. Who's there? Banana. Banana who? Security, we've got him.",
	"I told Security a joke once. They arrested me for the punchline.",
	"What's a clown's favourite department? Medbay. Everyone's laughing, or crying.",
	"Honk honk honk.",
	"Why did the clown go to Cargo? He heard there was a crate expectation.",
))

/// What a mime does in place of saying `line`. Nothing at all for the radio.
/datum/bot_brain/proc/mime_instead(line)
	if(!line || QDELETED(owner) || owner.stat != CONSCIOUS)
		return
	var/first = copytext(line, 1, 2)
	if(first == ";" || first == ":")
		return
	var/lower = lowertext(line)
	if(bot_text_has_any(lower, GLOB.bot_greeting_words))
		owner.emote("wave")
	else if(bot_text_has_any(lower, list("no idea", "not sure", "beats me", "tell you", "wish i knew", "nothing much")))
		owner.emote("shrug")
	else if(bot_text_has_any(lower, list("thanks", "sure", "alright", "no problem", "on my way", "coming", "yeah", "anytime", "fine")))
		owner.emote("nod")
	else if(findtext(lower, "?"))
		owner.emote("me", EMOTE_VISIBLE, pick("tilts [owner.p_their()] head.", "raises an eyebrow.", "spreads [owner.p_their()] hands questioningly."), TRUE)
	else
		owner.emote("me", EMOTE_VISIBLE, pick(GLOB.bot_mime_gestures), TRUE)
	bot_log(src, "mimed it instead of saying \"[line]\"")

// ---------------------------------------------------------------------------------------------
// Performing
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	var/shows_put_on = 0

/datum/bot_duty/perform
	name = "performing"
	pastime = TRUE //a show while the crew are dying is in poor taste, even for a clown
	jobs = list("Clown", "Mime")
	interval_min = 600
	interval_max = 1500

/// Somebody awake nearby to perform for, who isn't in the middle of a fight.
/datum/bot_duty/perform/proc/find_audience(datum/bot_brain/bot)
	var/mob/living/carbon/human/nearest
	for(var/mob/living/carbon/human/H in view(6, bot.owner))
		if(H == bot.owner || H.stat != CONSCIOUS || (H.mind?.assigned_role in jobs))
			continue
		if(H.bot_brain && (H.bot_brain.state == BOT_STATE_COMBAT || H.bot_brain.state == BOT_STATE_ARREST))
			continue
		if(!nearest || get_dist(bot.owner, H) < get_dist(bot.owner, nearest))
			nearest = H
	return nearest

/datum/bot_duty/perform/try_start(datum/bot_brain/bot)
	if(bot.work_role() == "Clown" && !bot.find_carried_tool(/obj/item/bikehorn))
		return FALSE //no horn, no act
	var/mob/living/carbon/human/audience = find_audience(bot)
	if(!audience)
		// Nobody about just now: another look in a few seconds, not in a minute or three (run_duties() has put the next one that far off
		// already). One glance every couple of minutes had to land on a moment with somebody within six tiles: a clown with its horn on
		// it, in and out of the bar, was 21 minutes into a shift before its first act.
		if(bot.duty_next_check)
			bot.duty_next_check[src] = world.time + rand(5 SECONDS, 15 SECONDS)
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/perform(audience))

/datum/bot_goal/perform
	lawful = TRUE
	doing = "putting on a bit of a show"

/datum/bot_goal/perform/New(mob/living/audience)
	. = ..()
	target = audience

/datum/bot_goal/perform/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/perform/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/perform/S = new
	S.steps = list(new /datum/bot_step/paced/perform())
	return list(S)

/datum/bot_strategy/perform/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// A few turns of the act, a couple of seconds apart, from where the bot is stood: the audience is in sight already.
/datum/bot_step/paced/perform
	var/list/done
	var/turns

/datum/bot_step/paced/perform/start(datum/bot_brain/bot)
	done = list()
	turns = rand(3, 4)
	return TRUE

/datum/bot_step/paced/perform/do_click(datum/bot_brain/bot)
	var/mob/living/audience = bot.current_goal?.target
	if(QDELETED(audience) || length(done) >= turns || audience.stat != CONSCIOUS || !(audience in view(7, bot.owner)))
		return FALSE
	bot.owner.face_atom(audience)
	wait_for = rand(25, 45)
	if(bot.owner.mind?.miming)
		var/act = pick(GLOB.bot_mime_acts - done)
		done += act
		bot.owner.emote("me", EMOTE_VISIBLE, act, TRUE)
		return TRUE
	var/obj/item/bikehorn/horn = bot.find_carried_tool(/obj/item/bikehorn)
	if(!horn)
		return FALSE
	// The horn, and every other turn a line to go with it.
	if(length(done) % 2)
		var/line = bot_fresh_pick(bot, GLOB.bot_clown_lines - done) //not the one it told last time round either
		done += line
		bot_say(bot.owner, line)
		return TRUE
	done += "honk [length(done)]"
	if(!bot.ready_in_hand(horn, TRUE)) //paced: the snack set down and the horn drawn a beat apart, not in one instant
		return FALSE
	bot.toggle_in_hand(horn)
	return TRUE

/datum/bot_step/paced/perform/finish(datum/bot_brain/bot)
	var/obj/item/bikehorn/horn = bot.find_carried_tool(/obj/item/bikehorn)
	if(horn && (horn in bot.owner.held_items))
		bot.put_away(horn, allow_equip = FALSE)
	if(!length(done))
		return GOAL_STEP_FAIL
	bot.shows_put_on++
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// At the desk
// ---------------------------------------------------------------------------------------------

/// Job -> the kinds of area its desk is in.
GLOBAL_LIST_INIT(bot_desk_areas, list(
	"Head of Personnel" = list(/area/crew_quarters/heads/hop),
	"Captain" = list(/area/bridge, /area/crew_quarters/heads/captain),
	"Warden" = list(/area/security/warden),
	"Detective" = list(/area/security/detectives_office),
	"Lawyer" = list(/area/lawoffice),
	"Curator" = list(/area/library),
	"Chaplain" = list(/area/chapel/office, /area/chapel/main),
	"Research Director" = list(/area/crew_quarters/heads/hor),
	"Chief Medical Officer" = list(/area/crew_quarters/heads/cmo),
	"Head of Security" = list(/area/crew_quarters/heads/hos),
	"Quartermaster" = list(/area/quartermaster/qm),
	"Geneticist" = list(/area/medical/genetics),
	"Virologist" = list(/area/medical/virology),
	"Shaft Miner" = list(/area/quartermaster/miningdock),
	// The departments' Security checkpoints: an officer's post between calls and patrols, as on a server with department officers (an
	// officer was between jobs 60% of a shift, batch bm3_pairB 2026-11-28, wandering the halls)
	"Security Officer" = list(/area/security/checkpoint/engineering, /area/security/checkpoint/medical, /area/security/checkpoint/science/research,
		/area/security/checkpoint/supply, /area/security/checkpoint/customs, /area/security/checkpoint/auxiliary),
	// Cargo's front office and the robotics lab: where a technician minds the desk between shuttles, and a roboticist sits between builds
	// (between jobs 74% and 62% of a shift, batch bm3_pairB)
	"Cargo Technician" = list(/area/quartermaster/office, /area/quartermaster/sorting),
	"Roboticist" = list(/area/science/robotics/lab),
	// The chem lab, with the fridge stocked (between jobs 56%, batch bm3_pairB)
	"Chemist" = list(/area/medical/chemistry),
	// Medbay's floor with nobody to see to, and Engineering's between jobs (between jobs 50% and 41%, batch bm3_pairB)
	"Medical Doctor" = list(/area/medical/medbay/central),
	"Station Engineer" = list(/area/engine/engineering),
	// Atmospherics, between jobs 55% of a shift (batch bm3_pairB)
	"Atmospheric Technician" = list(/area/engine/atmos),
))
/// When somebody last said over the radio that the HoP's desk is open.
GLOBAL_VAR_INIT(bot_hop_desk_called, 0)
/// How long a bot sits at its desk once it has sat down (hangout_until): 1-3 minutes, unless work comes up (it was 2-5: bots stood or sat
/// still 39.9% of the time in batch bm5_after_1 against the player's 28.7%, and the desk was the largest part of it that was a choice). The
/// desk is what fills the between-jobs time of the jobs that have one (40-75% of a shift in batch bm3_pairB, see GLOB.bot_desk_areas).
#define BOT_DESK_SIT_TIME rand(600, 1800)
/// Out of a hundred: how often the desk duty, each time it looks (every 1.5-4 min), sends the bot to its chair.
#define BOT_DESK_PERCENT 60

/datum/bot_brain
	var/desk_sittings = 0
	var/list/desk_blocked

/// A free chair in this bot's office that it can walk to, the nearest first. In the Bot Gym, one in its arena.
/datum/bot_brain/proc/find_desk_chair()
	var/list/chairs = list() //chair -> how far off
	var/list/area_types = GLOB.bot_desk_areas[work_role()]
	// Not a stool: it can't be sat on (can_buckle 0), and the walk over ended in a give-up. Left out before the four nearest are looked at:
	// counted among them, Hippie's Atmospherics had nothing but stools nearest the door and no chair was ever found (2026-11-28).
	var/list/rooms = gym_run ? list(get_area(owner)) : list()
	if(!gym_run)
		for(var/area_type in area_types)
			var/area/office = GLOB.areas_by_type[area_type]
			if(office)
				rooms += office
	for(var/area/room as anything in rooms)
		for(var/obj/structure/chair/C in room)
			if(C.can_buckle && C.z == owner.z)
				chairs[C] = get_dist(owner, C)
	var/tries = 0
	while(length(chairs) && tries++ < 4)
		var/obj/structure/chair/nearest
		for(var/obj/structure/chair/C as anything in chairs)
			if(!nearest || chairs[C] < chairs[nearest])
				nearest = C
		chairs -= nearest
		if(QDELETED(nearest) || nearest.has_buckled_mobs() || LAZYACCESS(desk_blocked, nearest) > world.time)
			continue
		var/turf/seat = get_turf(nearest)
		if(locate(/mob/living) in (seat.contents - owner))
			continue
		if(can_walk_lawfully_to(nearest))
			return nearest
		LAZYSET(desk_blocked, nearest, world.time + 10 MINUTES)
	return null

/datum/bot_duty/desk
	name = "at the desk"
	interval_min = 900
	interval_max = 2400

/datum/bot_duty/desk/applies_to(datum/bot_brain/bot)
	return !!GLOB.bot_desk_areas[bot.work_role()]

/datum/bot_duty/desk/try_start(datum/bot_brain/bot)
	if(bot.owner.buckled || !prob(BOT_DESK_PERCENT))
		return FALSE
	var/obj/structure/chair/C = bot.find_desk_chair()
	return C ? bot.assign_goal(new /datum/bot_goal/sit_at_desk(C)) : FALSE

/datum/bot_goal/sit_at_desk
	lawful = TRUE
	doing = "heading back to my desk"
	var/obj/structure/chair/chair

/datum/bot_goal/sit_at_desk/New(obj/structure/chair/C)
	. = ..()
	chair = C

/datum/bot_goal/sit_at_desk/resolve_target(datum/bot_brain/bot)
	target = QDELETED(chair) ? null : get_turf(chair)

/datum/bot_goal/sit_at_desk/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/sit_at_desk/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/sit_at_desk())
	return list(S)

/datum/bot_goal/sit_at_desk/on_give_up(datum/bot_brain/bot)
	if(chair)
		LAZYSET(bot.desk_blocked, chair, world.time + 10 MINUTES)

/datum/bot_strategy/sit_at_desk/is_feasible(datum/bot_brain/bot)
	return TRUE

/// Sits down, and stays for a few minutes (hangout_until, bot_brain.dm) unless work comes up.
/datum/bot_step/sit_at_desk/execute(datum/bot_brain/bot)
	var/datum/bot_goal/sit_at_desk/G = bot.current_goal
	var/obj/structure/chair/C = istype(G) ? G.chair : null
	if(QDELETED(C) || C.has_buckled_mobs() || get_turf(bot.owner) != get_turf(C))
		return GOAL_STEP_FAIL
	bot.human_pause(C)
	if(QDELETED(C) || C.has_buckled_mobs() || get_turf(bot.owner) != get_turf(C))
		return GOAL_STEP_FAIL
	bot.telemetry_event("sit", list("on" = "[C]"))
	if(!C.user_buckle_mob(bot.owner, bot.owner))
		return GOAL_STEP_FAIL
	bot.hangout_until = world.time + BOT_DESK_SIT_TIME
	bot.desk_sittings++
	bot_log(bot, "sat down at the desk in [get_area_name(C, TRUE)]")
	if(bot.work_role() == "Head of Personnel" && !bot.gym_scripted && (!GLOB.bot_hop_desk_called || world.time > GLOB.bot_hop_desk_called + 10 MINUTES))
		GLOB.bot_hop_desk_called = world.time
		bot.say_after_typing(";[pick("HoP desk is open if anybody needs anything.", "HoP's at the desk - come by if you need access sorting out.", "Head of Personnel's office is open.")]")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Captain
// ---------------------------------------------------------------------------------------------

/// Whether the captain has said their piece to the crew this round.
GLOBAL_VAR_INIT(bot_captain_greeted, FALSE)
GLOBAL_LIST_INIT(bot_captain_greetings, list(
	"Good day, crew, this is your captain speaking. Keep it safe, keep it tidy, and have a productive shift.",
	"Attention all hands: captain on the bridge. Heads of staff, bring any problems straight to me. Carry on.",
	"This is the captain. Welcome aboard, everyone. Look after the station and it will look after you.",
))

/datum/bot_brain
	var/captain_blocked_until = 0

/// The nearest working comms console it has a way to, else the nearest. Nearest as the crow flies wasn't enough: on the Hippie map
/// the Captain's office console is nearer than the Bridge's for most of the station, and only the Captain's ID gets in there. In
/// the user's round (2026-11-10, the user was Captain) three heads went for it eleven times over half an hour to call the shuttle,
/// never got in, and the shuttle never came.
/datum/bot_brain/proc/find_comms_console()
	var/list/consoles = list()
	for(var/obj/machinery/computer/communications/C as anything in bot_instances_of(/obj/machinery/computer/communications))
		if(QDELETED(C) || C.z != owner.z || (C.stat & (BROKEN|NOPOWER)))
			continue
		if(gym_run && get_area(C) != get_area(owner))
			continue
		consoles[C] = get_dist(owner, C)
	var/obj/machinery/computer/communications/nearest
	while(length(consoles))
		var/obj/machinery/computer/communications/best
		for(var/obj/machinery/computer/communications/C as anything in consoles)
			if(!best || consoles[C] < consoles[best])
				best = C
		consoles -= best
		nearest = nearest || best
		if(has_way_to(best))
			return best
	return nearest

/datum/bot_brain
	/// REF() of something it's asked has_way_to() about -> list(when it found out, the answer)
	var/list/way_to_known

/// Whether there's a route it may walk, with its own ID, to beside that (the first of the move_to cascade's passes,
/// bot_movement.dm): the way a player knows the doors they can open. Remembered a couple of minutes.
/datum/bot_brain/proc/has_way_to(atom/A)
	var/turf/there = get_turf(A)
	if(!there)
		return FALSE
	if(get_dist(owner, there) <= 1)
		return TRUE
	var/list/known = LAZYACCESS(way_to_known, REF(A))
	if(known && world.time < known[1] + 2 MINUTES)
		return known[2]
	. = FALSE
	var/obj/item/card/id/id_card = route_card()
	for(var/turf/open/T in orange(1, there))
		if(is_blocked_turf(T, TRUE))
			continue
		if(T == get_turf(owner) || length(bot_path_to(T, /turf/proc/Distance_cardinal, /turf/proc/bot_reachable_strict, id_card, !can_path_through_space())))
			. = TRUE
			break
	LAZYSET(way_to_known, REF(A), list(world.time, .))

/datum/bot_duty/captain
	name = "the captain's business"
	jobs = list("Captain")
	interval_min = 300
	interval_max = 900

/datum/bot_duty/captain/try_start(datum/bot_brain/bot)
	if(world.time < bot.captain_blocked_until)
		return FALSE
	// The disk goes on the captain's person and stays there.
	if(!bot.find_carried_tool(/obj/item/disk/nuclear))
		var/datum/bot_goal/acquire_item_type/secure_disk/fetch = new
		if(bot.assign_goal(fetch))
			return TRUE
	// A word to the crew, once the shift is properly under way.
	if(!GLOB.bot_captain_greeted && (bot.gym_run || world.time > SSticker.round_start_time + 2 MINUTES) && bot.find_comms_console())
		return bot.assign_goal(new /datum/bot_goal/captain_announce())
	return FALSE

/datum/bot_goal/acquire_item_type/secure_disk
	item_type = /obj/item/disk/nuclear
	lawful = TRUE
	doing = "securing the disk"

/datum/bot_goal/acquire_item_type/secure_disk/on_success(datum/bot_brain/bot)
	var/obj/item/disk/nuclear/disk = bot.find_carried_tool(/obj/item/disk/nuclear)
	if(disk && (disk in bot.owner.held_items))
		bot.put_away(disk, allow_equip = FALSE)
	bot_log(bot, "has the nuclear disk")

/datum/bot_goal/acquire_item_type/secure_disk/on_give_up(datum/bot_brain/bot)
	..()
	bot.captain_blocked_until = world.time + 5 MINUTES

/datum/bot_goal/captain_announce
	lawful = TRUE
	doing = "about to make an announcement"

/datum/bot_goal/captain_announce/resolve_target(datum/bot_brain/bot)
	target = bot.find_comms_console()

/datum/bot_goal/captain_announce/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/captain_announce/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/captain_announce())
	return list(S)

/datum/bot_goal/captain_announce/on_give_up(datum/bot_brain/bot)
	bot.captain_blocked_until = world.time + 5 MINUTES

/datum/bot_strategy/captain_announce/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// At the communications console: the "make an announcement" option, and what it sends.
/datum/bot_step/captain_announce/execute(datum/bot_brain/bot)
	var/obj/machinery/computer/communications/C = bot.current_goal?.target
	if(!istype(C) || QDELETED(C) || !bot.owner.Adjacent(C) || GLOB.bot_captain_greeted)
		return GOAL_STEP_FAIL
	bot.human_pause(C)
	if(QDELETED(C) || !bot.owner.Adjacent(C) || (C.stat & (BROKEN|NOPOWER)) || GLOB.bot_captain_greeted)
		return GOAL_STEP_FAIL
	bot.owner.face_atom(C)
	var/line = pick(GLOB.bot_captain_greetings)
	bot.telemetry_ui_action(C, "make announcement")
	// Typing it out takes as long as it takes.
	sleep(bot_typing_time(line))
	if(QDELETED(C) || QDELETED(bot.owner) || bot.owner.stat != CONSCIOUS || !bot.owner.Adjacent(C))
		return GOAL_STEP_FAIL
	if(!SScommunications.make_announcement(bot.owner, FALSE, line) && !GLOB.bot_captain_greeted)
		bot_log(bot, "the announcement system wouldn't take it")
	GLOB.bot_captain_greeted = TRUE
	bot_log(bot, "announced: \"[line]\"")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// The morgue
// ---------------------------------------------------------------------------------------------

/// How long somebody has to have been dead before they're taken to the morgue: the doctors get first go at them.
#define BOT_MORGUE_AFTER (3 MINUTES)

/datum/bot_brain
	var/bodies_stored = 0
	var/list/morgue_blocked

/// A body lying about that ought to be in the morgue, the nearest this bot can walk to.
/datum/bot_brain/proc/find_body_for_morgue()
	var/list/bodies = list() //body -> how far off
	for(var/mob/living/carbon/human/H in GLOB.dead_mob_list)
		if(H.z != owner.z || !isturf(H.loc) || H.buckled || H.pulledby || world.time < H.timeofdeath + BOT_MORGUE_AFTER)
			continue
		if(gym_run && get_area(H) != get_area(owner))
			continue
		if(LAZYACCESS(morgue_blocked, H) > world.time || taken_by_another(H) || !knows_of_casualty(H)) //bot_knowledge.dm: it's come across the body, or been told
			continue
		if(bot_body_wanted_back(H) || (world.time < H.timeofdeath + BOT_CLONE_MORGUE_WAIT && bot_clonable(H))) //somebody may yet come back to that (goals/cloning.dm)
			continue
		bodies[H] = get_dist(owner, H)
	var/tries = 0
	while(length(bodies) && tries++ < 3)
		var/mob/living/carbon/human/nearest
		for(var/mob/living/carbon/human/H as anything in bodies)
			if(!nearest || bodies[H] < bodies[nearest])
				nearest = H
		bodies -= nearest
		if(can_walk_lawfully_to(nearest))
			return nearest
		LAZYSET(morgue_blocked, nearest, world.time + 5 MINUTES)
	return null

/// Where to stand to work a morgue drawer: beside the spot its tray slides out to, within reach of the drawer too.
/datum/bot_brain/proc/morgue_standing_spot(obj/structure/bodycontainer/morgue/M)
	var/turf/tray_spot = get_step(M, M.dir)
	if(!isopenturf(tray_spot) || is_blocked_turf(tray_spot, TRUE))
		return null
	for(var/turf/open/T in orange(1, tray_spot))
		if(T == get_turf(M) || T.density || is_blocked_turf(T, TRUE) || get_dist(T, M) > 1)
			continue
		if(T.Adjacent(tray_spot) && T.Adjacent(M))
			return T
	return null

/// An empty, shut morgue drawer with room to work at it, the nearest to `near` that the bot can walk to by its own doors.
/datum/bot_brain/proc/find_free_morgue(atom/near)
	var/list/drawers = list()
	for(var/obj/structure/bodycontainer/morgue/M as anything in bot_instances_of(/obj/structure/bodycontainer/morgue))
		if(QDELETED(M) || M.z != owner.z || M.locked || !M.connected || M.connected.loc != M)
			continue
		if(gym_run && get_area(M) != get_area(owner))
			continue
		if((locate(/mob/living) in M) || LAZYACCESS(morgue_blocked, M) > world.time || !morgue_standing_spot(M))
			continue
		drawers[M] = get_dist(near, M)
	sortTim(drawers, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	// Hippie's Robotics Lab has a drawer of its own. Doctors took bodies from the hall outside towards it and gave up at the lab's door, 11
	// times in two shifts (Bot Shift night2 run5 and run9).
	var/tries = 0
	for(var/obj/structure/bodycontainer/morgue/M as anything in drawers)
		if(can_walk_lawfully_onto(morgue_standing_spot(M)))
			return M
		if(++tries >= 3)
			break
	return null

/datum/bot_duty/morgue
	name = "the morgue"
	jobs = list("Chaplain", "Medical Doctor", "Chief Medical Officer")
	interval_min = 400
	interval_max = 900

/datum/bot_duty/morgue/try_start(datum/bot_brain/bot)
	if(!length(GLOB.dead_mob_list))
		return FALSE
	var/mob/living/carbon/human/body = bot.find_body_for_morgue()
	if(!body)
		return FALSE
	var/obj/structure/bodycontainer/morgue/M = bot.find_free_morgue(body)
	return M ? bot.assign_goal(new /datum/bot_goal/morgue_body(body, M)) : FALSE

/datum/bot_goal/morgue_body
	lawful = TRUE
	exclusive = TRUE
	doing = "taking somebody to the morgue"
	var/obj/structure/bodycontainer/morgue/drawer
	var/turf/standing_spot

/datum/bot_goal/morgue_body/New(mob/living/body, obj/structure/bodycontainer/morgue/M)
	. = ..()
	target = body
	drawer = M

/datum/bot_goal/morgue_body/resolve_target(datum/bot_brain/bot)
	standing_spot = QDELETED(drawer) ? null : bot.morgue_standing_spot(drawer)
	if(QDELETED(target) || !standing_spot)
		target = null

/datum/bot_goal/morgue_body/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/morgue/S = new
	var/datum/bot_step/move_to/to_drawer = new
	to_drawer.step_target = standing_spot
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/take_hold_of_body(), to_drawer, new /datum/bot_step/load_morgue())
	return list(S)

/datum/bot_goal/morgue_body/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(target)
		LAZYSET(bot.morgue_blocked, target, world.time + 5 MINUTES)

/datum/bot_strategy/morgue/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/datum/bot_step/take_hold_of_body/execute(datum/bot_brain/bot)
	var/mob/living/body = bot.current_goal?.target
	if(!istype(body) || QDELETED(body) || !bot.owner.Adjacent(body))
		return GOAL_STEP_FAIL
	bot.human_pause(body)
	if(QDELETED(body) || !bot.owner.Adjacent(body) || body.pulledby)
		return GOAL_STEP_FAIL
	if(!bot.drag_out_of_the_pool(body)) //treat_patient.dm: nothing in the water can be pulled over the edge
		return GOAL_STEP_FAIL
	bot.owner.face_atom(body)
	bot.telemetry_event("pull", list("target" = "[body]"))
	bot.owner.start_pulling(body)
	return bot.owner.pulling == body ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// At the drawer with the body in tow: slide the tray out, the body onto it, and the tray back in.
/datum/bot_step/load_morgue/execute(datum/bot_brain/bot)
	var/datum/bot_goal/morgue_body/G = bot.current_goal
	var/mob/living/body = G?.target
	var/obj/structure/bodycontainer/morgue/M = istype(G) ? G.drawer : null
	if(QDELETED(body) || QDELETED(M) || !M.connected || bot.owner.pulling != body || !bot.owner.Adjacent(M))
		return GOAL_STEP_FAIL
	var/obj/structure/tray/tray = M.connected
	if(tray.loc == M)
		if(locate(/mob/living) in M)
			return GOAL_STEP_FAIL //somebody got there first
		bot.use_atom(M)
	if(QDELETED(tray) || !isturf(tray.loc) || !bot.owner.Adjacent(tray) || !bot.owner.Adjacent(body))
		return GOAL_STEP_FAIL
	bot.human_pause(tray)
	if(QDELETED(tray) || QDELETED(body) || !isturf(tray.loc) || !bot.owner.Adjacent(tray) || !bot.owner.Adjacent(body))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(tray)
	bot.owner.stop_pulling()
	bot.telemetry_event("drag_onto", list("what" = "[body]", "onto" = "[tray]"))
	tray.MouseDrop_T(body, bot.owner)
	if(QDELETED(body) || body.loc != tray.loc)
		return GOAL_STEP_FAIL
	bot.use_atom(tray) //clicking the tray slides it back in
	if(QDELETED(body) || body.loc != M)
		return GOAL_STEP_FAIL
	bot.bodies_stored++
	bot_log(bot, "put [body] in the morgue")
	if(bot.work_role() == "Chaplain" && !bot.gym_scripted && prob(60))
		bot_say(bot.owner, pick("Rest in peace.", "May you find your way.", "Go gently."))
	return GOAL_STEP_SUCCESS

#undef BOT_MORGUE_AFTER
#undef BOT_DESK_SIT_TIME
#undef BOT_DESK_PERCENT

// ---------------------------------------------------------------------------------------------
// A honk in passing
// ---------------------------------------------------------------------------------------------
// The show (above) and the tour (goals/job_extras.dm) are a few a shift: a pastime, put off while the station's in trouble, and only with an
// audience within six tiles at the moment of a look. A clown player's horn is going all shift: at whoever walks past, a honk, now and then two,
// and a word. In batch bm3_pairB (2026-11-28) clowns were between jobs 69% of a shift, the tour 1% of it.

/datum/bot_brain
	var/honks_given = 0

/datum/bot_duty/honk_in_passing
	name = "honking at whoever's passing"
	pastime = TRUE //not with the bodies piling up
	jobs = list("Clown")
	interval_min = 300
	interval_max = 900

/datum/bot_duty/honk_in_passing/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(!bot.find_carried_tool(/obj/item/bikehorn))
		return FALSE
	var/mob/living/carbon/human/mark
	for(var/mob/living/carbon/human/H in view(3, bot.owner))
		if(H == bot.owner || H.stat != CONSCIOUS || (H.mind?.assigned_role in list("Clown", "Mime")))
			continue
		if(H.bot_brain && (H.bot_brain.state == BOT_STATE_COMBAT || H.bot_brain.state == BOT_STATE_ARREST))
			continue
		if(!mark || get_dist(bot.owner, H) < get_dist(bot.owner, mark))
			mark = H
	if(!mark)
		if(bot.duty_next_check)
			bot.duty_next_check[src] = world.time + rand(5 SECONDS, 10 SECONDS) //another look in a moment
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/honk_at(mark))

/datum/bot_goal/honk_at
	lawful = TRUE
	doing = "honking at somebody"

/datum/bot_goal/honk_at/New(mob/living/mark)
	. = ..()
	target = mark

/datum/bot_goal/honk_at/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/honk_at/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/perform/S = new
	S.steps = list(new /datum/bot_step/paced/honk_at())
	return list(S)

/// The horn out and squeezed at them, once or twice, and sometimes a word.
/datum/bot_step/paced/honk_at
	max_clicks = 3
	var/honks = 0
	var/wanted = 1

/datum/bot_step/paced/honk_at/start(datum/bot_brain/bot)
	honks = 0
	wanted = prob(35) ? 2 : 1
	return TRUE

/datum/bot_step/paced/honk_at/do_click(datum/bot_brain/bot)
	var/mob/living/mark = bot.current_goal?.target
	if(QDELETED(mark) || honks >= wanted || !(mark in view(5, bot.owner)))
		return FALSE
	var/obj/item/bikehorn/horn = bot.find_carried_tool(/obj/item/bikehorn)
	if(!horn || !bot.ready_in_hand(horn, TRUE))
		return FALSE
	bot.owner.face_atom(mark)
	bot.toggle_in_hand(horn) //bikehorn attack_self(): the honk
	honks++
	wait_for = rand(4, 9)
	return TRUE

/datum/bot_step/paced/honk_at/finish(datum/bot_brain/bot)
	var/obj/item/bikehorn/horn = bot.find_carried_tool(/obj/item/bikehorn)
	if(horn && (horn in bot.owner.held_items))
		bot.put_away(horn, allow_equip = FALSE) //back in the pocket or the bag, as after a show
	if(!honks)
		return GOAL_STEP_FAIL
	var/mob/living/mark = bot.current_goal?.target
	bot.honks_given++
	bot_log(bot, "honked at [mark]")
	bot_tally("honks in passing")
	if(ishuman(mark) && prob(25 + 30 * bot.sociability))
		var/mob/living/carbon/human/H = mark
		bot_say(bot.owner, bot_fresh_pick(bot, list("HONK!", "Honk honk, [H.first_name()]!", "Heh.", "Got you, [H.first_name()].", "Honk!")))
	return GOAL_STEP_SUCCESS
