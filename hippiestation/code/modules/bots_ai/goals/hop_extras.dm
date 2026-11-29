// The Head of Personnel and Ian (jobs scope 2026-11-29, wave 2 task 19). A HoP spent 65% of a shift between jobs (job_time.py, bm3_setK/L).
// Ian is the HoP's corgi, and a player in the job keeps an eye on him: a pat on the head now and then (dog attack_hand() on help intent: the
// heart and the happy yap), and a bite of something set down by him, which a corgi goes for by itself (dog.dm's movement_target). A pastime:
// not while the station's in trouble.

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

/datum/bot_goal/visit_ian/resolve_target(datum/bot_brain/bot)
	var/mob/living/simple_animal/pet/dog/corgi/C = target
	if(!istype(C) || QDELETED(C) || C.stat == DEAD)
		target = null

/datum/bot_goal/visit_ian/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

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

/datum/bot_step/paced/photograph_scene/start(datum/bot_brain/bot)
	taken = FALSE
	var/obj/item/camera/C = bot.find_carried_tool(/obj/item/camera)
	return C && C.pictures_left > 0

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

/datum/bot_goal/target_practice/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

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

/datum/bot_goal/captain_inspection/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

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
