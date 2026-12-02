// The Head of Personnel and Ian (jobs scope 2026-11-29, wave 2 task 19). A HoP spent 65% of a shift between jobs (job_time.py, bm3_setK/L).
// Ian is the HoP's corgi, and a player in the job keeps an eye on him: a pat on the head now and then (dog attack_hand() on help intent: the
// heart and the happy yap), and a bite of something set down by him, which a corgi goes for by itself (dog.dm's movement_target). A pastime:
// not while the station's in trouble.
//
// Entry points: the visit_ian, detective_camera, firing_range, captain_inspection and captain_medal duties.

/// Between one visit to Ian and the next, for one bot.
#define BOT_IAN_GAP (8 MINUTES)
/// How far off Ian can be for the HoP to go to him.
#define BOT_IAN_REACH 40

/datum/bot_brain
	var/next_ian_visit = 0

/// The station's corgi, alive, on this level and near enough, or null. A Bot Gym bot's is in its arena.
/datum/bot_brain/proc/find_ian()
	for(var/mob/living/simple_animal/pet/dog/corgi/C in GLOB.mob_living_list)
		if(C.stat == DEAD || C.z != my_z() || get_dist(owner, C) > BOT_IAN_REACH)
			continue
		if(gym_run ? get_area(C) != get_area(owner) : !istype(C, /mob/living/simple_animal/pet/dog/corgi/Ian))
			continue
		return can_walk_lawfully_to(C) ? C : null
	return null

/datum/bot_duty/visit_ian
	name = "seeing to Ian"
	jobs = list("Head of Personnel")
	pastime = TRUE
	interval_min = 600
	interval_max = 1500

/// The duty "seeing to Ian" (bot_duties.dm): asked while the bot is idle, every 60 s to 2.5 min. Starts the goal when there is
/// something to do and returns TRUE if it did.
/datum/bot_duty/visit_ian/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_ian_visit || (bot.state == BOT_STATE_GOAL && bot.current_goal))
		return FALSE
	bot.next_ian_visit = world.time + BOT_IAN_GAP
	var/mob/living/simple_animal/pet/dog/corgi/C = bot.find_ian()
	return C ? bot.assign_goal(new /datum/bot_goal/visit_ian(C)) : FALSE

/datum/bot_goal/visit_ian
	lawful = TRUE
	doing = "seeing to Ian"
	var/pats = 0
	var/pats_wanted

/datum/bot_goal/visit_ian/New(mob/living/simple_animal/pet/dog/corgi/C)
	. = ..()
	target = C
	pats_wanted = rand(2, 3)

/// Works out what "seeing to Ian" is going to, each time it starts or is tried again; a goal left with no target is refused.
/datum/bot_goal/visit_ian/resolve_target(datum/bot_brain/bot)
	var/mob/living/simple_animal/pet/dog/corgi/C = target
	if(!istype(C) || QDELETED(C) || C.stat == DEAD)
		target = null

/// The ways of going about "seeing to Ian", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/visit_ian/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// The work of "seeing to Ian", a stage (step.stage) a call: returns step.again() to come back in a moment, GOAL_STEP_SUCCESS or
/// GOAL_STEP_FAIL.
/datum/bot_goal/visit_ian/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/simple_animal/pet/dog/corgi/C = target
	if(!istype(C) || QDELETED(C) || C.stat == DEAD)
		return GOAL_STEP_FAIL
	if(!H.Adjacent(C))
		if(++step.actions > 40)
			return GOAL_STEP_FAIL
		bot.pursue(C, "follow") //he wanders: followed rather than walked to where he was
		return step.again(bot, 1 SECONDS)
	bot.stop_pursuit()
	if(pats < pats_wanted)
		if(H.get_active_held_item()) //a pat wants an empty hand
			if(H.get_inactive_held_item())
				bot.make_hand_free()
			else
				H.swap_hand()
			if(H.get_active_held_item())
				return GOAL_STEP_FAIL
		H.face_atom(C)
		bot.human_pause(C)
		if(QDELETED(C) || !H.Adjacent(C))
			return step.again(bot, 5)
		var/old_intent = H.a_intent
		H.a_intent = INTENT_HELP
		C.attack_hand(H) //the pat: a heart and a yap
		H.a_intent = old_intent
		H.changeNext_move(CLICK_CD_MELEE)
		pats++
		if(pats == 1 && prob(50))
			bot_say(H, pick("Who's a good boy?", "Hey, Ian.", "Good boy, Ian.", "There's my boy."))
		return step.again(bot, rand(15, 30))
	// Now and then something to eat, set down by him: he'll have it himself
	if(prob(40))
		for(var/obj/item/reagent_containers/food/snacks/F in H.GetAllContents())
			if(istype(F, /obj/item/reagent_containers/food/snacks/grown) || istype(F, /obj/item/reagent_containers/food/snacks/pie/cream))
				continue
			if(bot.ready_in_hand(F))
				H.dropItemToGround(F)
				bot_log(bot, "IAN: set [F] down by Ian")
			break
	bot_log(bot, "IAN: gave Ian [pats] pat\s")
	bot.telemetry_event("ian", list("pats" = pats))
	bot_tally("visits to Ian")
	return GOAL_STEP_SUCCESS

#undef BOT_IAN_GAP
#undef BOT_IAN_REACH

// ---------------------------------------------------------------------------------------------
// The detective's camera (jobs scope wave 2 task 32)
// ---------------------------------------------------------------------------------------------
// A detective photographs the scene before it touches anything: a camera from wherever one's lying (the detective's office has one on both
// maps), a photo of the body (camera afterattack(), the picture into its hand), and the photos left on the Security desk with the forensic
// report (goals/job_extras.dm leave_report).

/datum/bot_brain
	/// Photos of the scene it's taken for the case it's on, to go on the desk with the report
	var/list/case_photos
	var/camera_looked_for = FALSE

/datum/bot_duty/detective_camera
	name = "picking up a camera"
	jobs = list("Detective")
	interval_min = 300
	interval_max = 600

/// The duty "picking up a camera" (bot_duties.dm): asked while the bot is idle, every 30 s to 60 s. Starts the goal when there is
/// something to do and returns TRUE if it did.
/datum/bot_duty/detective_camera/try_start(datum/bot_brain/bot)
	if(bot.camera_looked_for || bot.find_carried_tool(/obj/item/camera))
		return FALSE
	bot.camera_looked_for = TRUE //once a shift: a camera it can't get at isn't looked for again
	var/atom/where = bot.find_lawful_item(/obj/item/camera, 80) //goals/clown_pranks.dm
	if(!where)
		return FALSE
	var/datum/bot_goal/acquire_item_type/fetch = new
	fetch.item_type = /obj/item/camera
	fetch.lawful = TRUE
	return bot.assign_goal(fetch)

/// A photo of the body, if it has a camera with film in it. Never holds the case up: no camera, no photo.
/datum/bot_step/paced/photograph_scene
	max_clicks = 3
	optional = TRUE //no camera: on to the scan
	var/taken = FALSE

/// Once, as the step begins; FALSE skips the step (it can't be done from here).
/datum/bot_step/paced/photograph_scene/start(datum/bot_brain/bot)
	taken = FALSE
	var/obj/item/camera/C = bot.find_carried_tool(/obj/item/camera)
	return C && C.pictures_left > 0

/// The step's action, repeated every wait_for ticks until it returns FALSE.
/datum/bot_step/paced/photograph_scene/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/body = bot.current_goal?.target
	var/obj/item/camera/C = bot.find_carried_tool(/obj/item/camera)
	if(taken || QDELETED(body) || !C || !bot.ready_in_hand(C))
		return FALSE
	var/list/before = list()
	for(var/obj/item/photo/P in bot.owner.GetAllContents())
		before += P
	bot.human_pause(body)
	bot.use_item_on(C, body) //the shutter: camera afterattack()
	taken = TRUE
	wait_for = 2 SECONDS
	for(var/obj/item/photo/P in bot.owner.GetAllContents() + range(1, bot.owner))
		if(!(P in before) && (P.loc == bot.owner || P.loc?.loc == bot.owner || isturf(P.loc)))
			if(isturf(P.loc))
				bot.try_pickup_target(P)
			bot.stow_or_drop(P)
			LAZYADD(bot.case_photos, WEAKREF(P))
			bot_log(bot, "DETECTIVE: photographed the scene in [get_area_name(body, TRUE)]")
			bot_tally("crime scenes photographed")
			break
	return TRUE

/// Once, when the clicks are over: GOAL_STEP_SUCCESS if the step's work is done, GOAL_STEP_FAIL if not.
/datum/bot_step/paced/photograph_scene/finish(datum/bot_brain/bot)
	return GOAL_STEP_SUCCESS

/// The case's photos on the desk beside the report.
/datum/bot_brain/proc/leave_case_photos(atom/desk)
	for(var/datum/weakref/ref as anything in case_photos)
		var/obj/item/photo/P = ref.resolve()
		if(QDELETED(P) || !(P in owner.GetAllContents()) || !ready_in_hand(P))
			continue
		human_pause(desk)
		use_item_on(P, desk)
		bot_log(src, "left [P] on the desk with the report")
	case_photos = null

// ---------------------------------------------------------------------------------------------
// The firing range (jobs scope wave 2 task 27)
// ---------------------------------------------------------------------------------------------
// On a quiet shift an officer puts a few rounds into a target on the range (MetaStation's, in /area/security/range; the Hippie map has
// none), from a few tiles back, its own gun in hand, at a player's pace. A pastime: not while the station's in trouble.

#define BOT_RANGE_GAP (20 MINUTES)

/datum/bot_brain
	var/next_range_visit = 0

/// A target on a security range, or in a Bot Gym bot's arena, it can get to.
/datum/bot_brain/proc/find_range_target()
	for(var/obj/item/target/T as anything in bot_instances_of(/obj/item/target))
		if(QDELETED(T) || T.z != my_z() || !isturf(T.loc))
			continue
		var/area/A = get_area(T)
		if(gym_run ? A != get_area(owner) : !istype(A, /area/security/range))
			continue
		if(can_walk_lawfully_to(T))
			return T
	return null

/datum/bot_duty/firing_range
	name = "target practice"
	jobs = list("Security Officer", "Warden", "Head of Security")
	pastime = TRUE
	interval_min = 1200
	interval_max = 3000

/// The duty "target practice" (bot_duties.dm): asked while the bot is idle, every 2 min to 5 min. Starts the goal when there is
/// something to do and returns TRUE if it did.
/datum/bot_duty/firing_range/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_range_visit || (bot.state == BOT_STATE_GOAL && bot.current_goal) || !bot.find_usable_gun())
		return FALSE
	bot.next_range_visit = world.time + BOT_RANGE_GAP
	var/obj/item/target/T = bot.find_range_target()
	return T ? bot.assign_goal(new /datum/bot_goal/target_practice(T)) : FALSE

/datum/bot_goal/target_practice
	lawful = TRUE
	exclusive = TRUE //one at the target
	doing = "at the firing range"
	var/shots = 0
	var/shots_wanted

/datum/bot_goal/target_practice/New(obj/item/target/T)
	. = ..()
	target = T
	shots_wanted = rand(3, 6)

/// The ways of going about "at the firing range", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/target_practice/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// The work of "at the firing range", a stage (step.stage) a call: returns step.again() to come back in a moment,
/// GOAL_STEP_SUCCESS or GOAL_STEP_FAIL.
/datum/bot_goal/target_practice/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/item/target/T = target
	if(QDELETED(T) || !isturf(T.loc))
		return GOAL_STEP_FAIL
	var/dist = get_dist(H, T)
	if(dist > 7 || !(T in view(7, H)))
		if(++step.tries > 6)
			return GOAL_STEP_FAIL
		return step.go_to(bot, T)
	if(dist < 3) //a few tiles back from it
		var/turf/back = get_step_away(H, T)
		if(back && !back.density && !is_blocked_turf(back, TRUE) && ++step.actions < 20)
			step_towards(H, back)
			return step.again(bot, 4)
	var/obj/item/gun/G = bot.find_usable_gun()
	if(!G || !bot.ready_in_hand(G))
		return GOAL_STEP_FAIL
	if(shots >= shots_wanted)
		bot_log(bot, "RANGE: [shots] shots at [T]")
		bot.telemetry_event("range", list("shots" = shots))
		bot_tally("target practice")
		return GOAL_STEP_SUCCESS
	H.face_atom(T)
	if(shots == 0)
		bot.human_pause(T) //the aim
	H.changeNext_move(CLICK_CD_RANGE)
	INVOKE_ASYNC(G, TYPE_PROC_REF(/obj/item/gun, afterattack), T, H, FALSE, null)
	shots++
	return step.again(bot, bot.shot_interval(G) + rand(0, 8)) //foundation/gunfight.dm

#undef BOT_RANGE_GAP

// ---------------------------------------------------------------------------------------------
// The Captain's inspections (jobs scope wave 2 task 30)
// ---------------------------------------------------------------------------------------------
// A Captain (56% of a shift between jobs) goes round a department now and then: into its main room, a look about, a word with whoever's
// working there, and what it found said on the radio. A mess is the janitor's and a smashed window the engineers', called for from the
// spot as anybody would (bot_requests.dm). A pastime: not while the station's in trouble.

#define BOT_INSPECTION_GAP (12 MINUTES)

/// The rooms a Captain inspects, in turn: area type -> what it's called on the radio.
GLOBAL_LIST_INIT(bot_inspection_rooms, list(
	/area/engine/engineering = "Engineering",
	/area/medical/medbay/central = "Medbay",
	/area/science/research = "Research",
	/area/quartermaster/storage = "Cargo",
	/area/crew_quarters/kitchen = "the kitchen",
	/area/hydroponics = "Hydroponics",
	/area/security/brig = "the Brig",
	/area/crew_quarters/bar = "the bar",
))

/datum/bot_brain
	var/next_inspection = 0
	var/inspection_turn = 0

/datum/bot_duty/captain_inspection
	name = "inspecting a department"
	jobs = list("Captain")
	pastime = TRUE
	interval_min = 900
	interval_max = 1800

/// The duty "inspecting a department" (bot_duties.dm): asked while the bot is idle, every 90 s to 3 min. Starts the goal when
/// there is something to do and returns TRUE if it did.
/datum/bot_duty/captain_inspection/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_inspection || (bot.state == BOT_STATE_GOAL && bot.current_goal))
		return FALSE
	bot.next_inspection = world.time + BOT_INSPECTION_GAP
	var/list/rooms = GLOB.bot_inspection_rooms
	for(var/i in 1 to length(rooms))
		bot.inspection_turn = bot.inspection_turn % length(rooms) + 1
		var/area_type = rooms[bot.inspection_turn]
		var/area/A = bot.gym_run ? get_area(bot.owner) : GLOB.areas_by_type[area_type]
		if(!A)
			continue
		var/turf/T = bot.nearest_spot_in(A)
		if(T && bot.can_walk_lawfully_to(T))
			return bot.assign_goal(new /datum/bot_goal/captain_inspection(T, rooms[area_type]))
	return FALSE

/datum/bot_goal/captain_inspection
	lawful = TRUE
	doing = "inspecting a department"
	var/room_name
	var/looks = 0

/datum/bot_goal/captain_inspection/New(turf/T, name)
	. = ..()
	target = T
	room_name = name
	doing = "inspecting [name]"

/// The ways of going about "inspecting a department", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/captain_inspection/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// The work of "inspecting a department", a stage (step.stage) a call: returns step.again() to come back in a moment,
/// GOAL_STEP_SUCCESS or GOAL_STEP_FAIL.
/datum/bot_goal/captain_inspection/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/turf/T = target
	var/area/room = get_area(T)
	if(get_area(H) != room)
		return step.go_to(bot, T)
	if(looks < 3) //a look about: a machine, a person, the floor
		var/list/things = list()
		for(var/obj/machinery/M in view(5, H))
			things += M
		for(var/mob/living/carbon/human/other in view(5, H))
			if(other != H)
				things += other
		if(length(things))
			bot.human_pause(pick(things))
		looks++
		return step.again(bot, rand(10, 25))
	// A word with somebody working here
	var/mob/living/carbon/human/staff
	for(var/mob/living/carbon/human/other in view(5, H))
		if(other != H && other.stat == CONSCIOUS && other.mind?.assigned_role)
			staff = other
			break
	if(staff)
		H.face_atom(staff)
		bot_say(H, pick("How are things in here, [staff.first_name()]?", "Everything running smoothly, [staff.first_name()]?", "Keep up the good work, [staff.first_name()].", "Anything you need from Command, [staff.first_name()]?"))
	// What it found
	var/messes = 0
	var/broken = 0
	for(var/turf/F in view(6, H))
		if(get_area(F) != room)
			continue
		if(bot.turf_has_mess(F))
			messes++
		for(var/obj/structure/grille/G in F)
			if(G.broken || !(locate(/obj/structure/window) in F))
				broken++
	if(messes >= 3)
		bot.call_for(/datum/bot_request_kind/janitor, pick("Janitor to [room_name], please. It's a mess in here.", "Can the janitor come to [room_name]? The floor needs seeing to."))
	else if(broken)
		bot.call_for(/datum/bot_request_kind/engineer, pick("Engineering, there's a broken window in [room_name].", "Engineer to [room_name], a window's out."))
	else if(prob(50))
		bot_say(H, ";[pick("Just been round [room_name]: looking good.", "[capitalize(room_name)]'s in good order. Well done.", "Inspected [room_name]. No complaints.")]")
	bot_log(bot, "INSPECTION: [room_name] - [messes] mess(es), [broken] broken window(s)")
	bot.telemetry_event("inspection", list("room" = room_name, "messes" = messes, "broken" = broken))
	bot_tally("inspections")
	return GOAL_STEP_SUCCESS

#undef BOT_INSPECTION_GAP

// ---------------------------------------------------------------------------------------------
// The Captain's medals (jobs scope wave 2 task 29)
// ---------------------------------------------------------------------------------------------
// Once a shift, past the twenty minute mark, the Captain takes a medal out of the medal box (a lockbox its ID opens) and pins it on
// whoever's done the most for the station: patients treated, holes patched, drinks and dishes served, machines upgraded, orders filled,
// bots built. The pin's the medal's own (medal attack(): on help intent, a moment, onto the jumpsuit), and the station hears why.

/// The work a medal's for, as the brain's own counters: var name -> weight
GLOBAL_LIST_INIT(bot_medal_deeds, list("hull_patched" = 5, "machines_upgraded" = 2, "bots_built" = 3, "drinks_served" = 0.5, "dishes_served" = 0.5, "orders_placed" = 1, "requests_ordered" = 2, "designs_printed" = 0.5))

/datum/bot_brain
	var/medal_given = FALSE

/// Whoever's done the most this shift, by the counters, alive and on the station, not the Captain: list(mob, a line for why) or null.
/datum/bot_brain/proc/medal_recipient()
	var/datum/bot_brain/best
	var/best_score = 4 //something worth a medal
	var/best_deed
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == src || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != owner.z || B.gone_loud() || !istype(B.owner.w_uniform, /obj/item/clothing/under))
			continue
		if(gym_run && get_area(B.owner) != get_area(owner))
			continue
		var/score = 0
		var/top_deed
		var/top_part = 0
		for(var/deed in GLOB.bot_medal_deeds)
			var/part = (B.vars[deed] || 0) * GLOB.bot_medal_deeds[deed]
			score += part
			if(part > top_part)
				top_part = part
				top_deed = deed
		if(score > best_score)
			best = B
			best_score = score
			best_deed = top_deed
	if(!best)
		return null
	var/static/list/why = list("hull_patched" = "keeping the hull together", "machines_upgraded" = "keeping the station's machines in shape", "bots_built" = "Robotics' fine work", "drinks_served" = "keeping the bar going", "dishes_served" = "feeding the crew", "orders_placed" = "keeping Cargo running", "requests_ordered" = "getting everybody what they asked for", "designs_printed" = "the lathe work")
	return list(best.owner, why[best_deed] || "outstanding service")

/datum/bot_duty/captain_medal
	name = "giving out a medal"
	jobs = list("Captain")
	pastime = TRUE
	interval_min = 1200
	interval_max = 2400

/// The duty "giving out a medal" (bot_duties.dm): asked while the bot is idle, every 2 min to 4 min. Starts the goal when there
/// is something to do and returns TRUE if it did.
/datum/bot_duty/captain_medal/try_start(datum/bot_brain/bot)
	if(bot.medal_given || (bot.state == BOT_STATE_GOAL && bot.current_goal))
		return FALSE
	if(!bot.gym_run && world.time < SSticker.round_start_time + 20 MINUTES)
		return FALSE
	var/list/pick = bot.medal_recipient()
	if(!pick)
		return FALSE
	var/obj/item/clothing/accessory/medal/M = locate() in bot.owner.GetAllContents()
	var/obj/item/storage/lockbox/medal/box = locate() in bot.owner.GetAllContents()
	if(!M && !box)
		box = bot.find_lawful_item(/obj/item/storage/lockbox/medal, 80) //goals/clown_pranks.dm
		if(!box)
			return FALSE
	bot.medal_given = TRUE //once a shift, however it goes
	return bot.assign_goal(new /datum/bot_goal/give_medal(pick[1], pick[2]))

/datum/bot_goal/give_medal
	lawful = TRUE
	doing = "giving somebody a medal"
	var/datum/weakref/who_ref
	var/why

/datum/bot_goal/give_medal/New(mob/living/carbon/human/H, reason)
	. = ..()
	who_ref = WEAKREF(H)
	why = reason
	target = H

/// The ways of going about "giving somebody a medal", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/give_medal/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// The work of "giving somebody a medal", a stage (step.stage) a call: returns step.again() to come back in a moment,
/// GOAL_STEP_SUCCESS or GOAL_STEP_FAIL.
/datum/bot_goal/give_medal/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/carbon/human/who = who_ref?.resolve()
	if(QDELETED(who) || who.stat != CONSCIOUS)
		return GOAL_STEP_FAIL
	var/obj/item/clothing/accessory/medal/M
	for(var/obj/item/clothing/accessory/medal/each in H.GetAllContents())
		if(!istype(each.loc, /obj/item/clothing/under) && !istype(each, /obj/item/clothing/accessory/medal/gold/captain)) //not one it's wearing, nor its own
			M = each
			break
	if(!M)
		var/obj/item/storage/lockbox/medal/box = locate() in H.GetAllContents()
		if(!box)
			if(++step.tries > 2)
				return GOAL_STEP_FAIL
			var/obj/item/storage/lockbox/medal/found = bot.find_lawful_item(/obj/item/storage/lockbox/medal, 80)
			if(!found)
				return GOAL_STEP_FAIL
			if(!isturf(found.loc))
				var/datum/bot_goal/acquire_item_type/fetch = new
				fetch.item_type = /obj/item/storage/lockbox/medal
				fetch.lawful = TRUE
				return bot.suspend_goal_for(fetch) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
			return step.fetch(bot, found)
		// The box opened with its ID, as the Captain does (lockbox attackby()), and a medal taken out
		if(SEND_SIGNAL(box, COMSIG_IS_STORAGE_LOCKED))
			var/obj/item/card/id/card = H.get_idcard(TRUE)
			if(!card || !bot.ready_in_hand(box))
				return GOAL_STEP_FAIL
			bot.use_tool_on(card, box)
			if(SEND_SIGNAL(box, COMSIG_IS_STORAGE_LOCKED))
				return GOAL_STEP_FAIL
		var/obj/item/clothing/accessory/medal/inside
		for(var/obj/item/clothing/accessory/medal/each in box)
			if(!istype(each, /obj/item/clothing/accessory/medal/gold/captain)) //the Captain's own, not to give away
				inside = each
				break
		if(!inside)
			return GOAL_STEP_FAIL
		bot.human_pause(box)
		if(!SEND_SIGNAL(box, COMSIG_TRY_STORAGE_TAKE, inside, H.drop_location()) || !H.put_in_hands(inside))
			return GOAL_STEP_FAIL
		return step.again(bot, 5)
	if(!H.Adjacent(who))
		if(++step.actions > 120)
			return GOAL_STEP_FAIL
		bot.pursue(who, "follow")
		return step.again(bot, 1 SECONDS)
	bot.stop_pursuit()
	if(!bot.ready_in_hand(M))
		return GOAL_STEP_FAIL
	H.face_atom(who)
	bot_say(H, pick("[who.first_name()], this is for [why].", "On behalf of the station, [who.first_name()]: for [why].", "Hold still, [who.first_name()]. You've earned this."))
	var/old_intent = H.a_intent
	H.a_intent = INTENT_HELP
	M.attack(who, H) //the pin: a moment, onto the jumpsuit (medal attack())
	H.a_intent = old_intent
	if(!istype(M.loc, /obj/item/clothing/under))
		return ++step.tries > 3 ? GOAL_STEP_FAIL : step.again(bot, 2 SECONDS)
	bot_say(H, ";[who.real_name] has been awarded \a [M.name] for [why].")
	bot_log(bot, "MEDAL: pinned [M] on [who] for [why]")
	bot.telemetry_event("medal", list("who" = "[who]", "why" = why))
	bot_tally("medals awarded")
	return GOAL_STEP_SUCCESS
