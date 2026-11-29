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
