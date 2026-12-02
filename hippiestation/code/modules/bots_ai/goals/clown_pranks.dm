// The clown's pranks (jobs scope 2026-11-29, wave 1 tasks 10-12; the user's ruling: the full list). Before this a clown spent 71% of a
// shift between jobs (job_time.py, bm3_setK/L): its show, a honk in passing, and nothing else. Each prank is the player's clicks:
//
//  - Cream pies. A pie from the clown's freezer (the Hippie map has one in the clown's room) or a kitchen counter, or asked of the cook
//    on the radio; then somebody worth a pie, a head first, a friend otherwise; walked up to within throwing range, the pie in hand and
//    thrown (carbon throw_item()), a honk, and away.
//  - Crayon art. A crayon from wherever one's lying about, a drawing picked on the crayon's own window (its ui_act "select_stencil"),
//    and a click on a hallway or bar floor. The janitor mops it up later: crayon is a cleanable like any other (goals/janitor.dm).
//  - The locker ambush. An unlocked locker in a hallway, the clown stood in it and the door pulled shut from inside (closet close(), which
//    takes in whoever's on its tile), a wait for somebody to walk past, and out with a honk (relaymove() from inside opens it).
//
// None of it while the station's in trouble: they're pastimes (bot_duties.dm station_in_trouble()).
//
// Entry points: three duties for the Clown, all pastimes (so never while the station's in trouble): clown_pie, clown_crayon and clown_ambush. Each
// one's goal is a single staged job (staged_work()).

/// Between one prank and the next, for one clown.
#define BOT_PRANK_GAP (4 MINUTES)
/// How far off a pie or a crayon can be.
#define BOT_PRANK_REACH 60
/// A pie's thrown from no further than this.
#define BOT_PIE_RANGE 4
/// How long a clown waits in a locker for somebody to come past.
#define BOT_AMBUSH_WAIT (90 SECONDS)

/// Who's worth a pie first: the heads. Anybody else in sight comes after.
GLOBAL_LIST_INIT(bot_pie_heads, list("Captain", "Head of Personnel", "Head of Security", "Chief Engineer", "Research Director", "Chief Medical Officer", "Quartermaster"))

/datum/bot_brain
	/// When it may start the next pie, drawing or ambush (BOT_PRANK_GAP).
	var/next_prank = 0
	/// When it last asked the kitchen for a pie.
	var/pie_asked_at = -INFINITY

/// Whether a cook's on shift to ask for a pie.
/datum/bot_brain/proc/kitchen_on_shift()
	return bot_on_duty(list("Cook"), owner) //bot_hopping.dm

/// The nearest thing of this type it knows of, loose or in a locker it may open, within reach and lawfully walked to (three tries at
/// most), or null. Quiet: nothing said and nothing logged, for a duty's look before it commits to the errand. It is the thing itself, never the locker
/// it's in: its loc says whether it's loose (isturf()) or has a locker to be opened first. It had returned the locker, and give_medal and the virus
/// fetch took it for the item and tried to pick a locker up (bm5_ev1 runs 10 and 11: "undefined proc /obj/structure/closet/secure_closet/RD/dropped()").
/datum/bot_brain/proc/find_lawful_item(type, reach)
	var/list/found = list()
	for(var/obj/item/I as anything in bot_instances_of(type))
		if(QDELETED(I) || !isturf(I.loc) || I.anchored || I.z != my_z() || !knows_of(I))
			continue
		var/dist = get_dist(owner, I)
		if(dist <= reach)
			found[I] = dist
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet))
		if(QDELETED(C) || !isturf(C.loc) || C.z != my_z() || (C.secure && C.locked && !C.allowed(owner)) || !knows_of_inside(C, type))
			continue
		var/dist = get_dist(owner, C)
		if(dist <= reach)
			found[C] = dist + 3
	for(var/i in 1 to 3)
		var/atom/nearest
		for(var/atom/A as anything in found)
			if(!nearest || found[A] < found[nearest])
				nearest = A
		if(!nearest)
			return null
		found -= nearest
		if(can_walk_lawfully_to(nearest))
			return isitem(nearest) ? nearest : knows_of_inside(nearest, type)
	return null

/// Whether somebody's a fair mark for a prank now: awake, about, not in a fight, not Security's prisoner, not the clown's own kind.
/datum/bot_brain/proc/fair_prank_mark(mob/living/carbon/human/H)
	if(!istype(H) || H == owner || H.stat != CONSCIOUS || H.handcuffed || H.restrained() || !H.mind)
		return FALSE
	if(H.mind.assigned_role in list("Clown", "Mime"))
		return FALSE
	if(H.bot_brain && (H.bot_brain.state == BOT_STATE_COMBAT || H.bot_brain.state == BOT_STATE_ARREST))
		return FALSE
	if(gym_run && get_area(H) != get_area(owner))
		return FALSE
	return TRUE

/// Somebody in sight worth a pie: a head if there's one, otherwise anybody fair. Null if nobody.
/datum/bot_brain/proc/pick_pie_mark()
	var/list/heads = list()
	var/list/others = list()
	for(var/mob/living/carbon/human/H in view(7, owner))
		if(!fair_prank_mark(H))
			continue
		if(bot_job_of(H) in GLOB.bot_pie_heads)
			heads += H
		else
			others += H
	if(length(heads))
		return pick(heads)
	return length(others) ? pick(others) : null

// ---------------------------------------------------------------------------------------------
// Cream pies
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/clown_pie
	name = "a cream pie for somebody"
	jobs = list("Clown")
	pastime = TRUE
	interval_min = 300
	interval_max = 900

/// A mark in sight, and a pie to throw (carried, lying about, or asked of the Cook, once every 15 minutes): sets off. BOT_PRANK_GAP between one prank
/// and the next.
/datum/bot_duty/clown_pie/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_prank)
		return FALSE
	var/mob/living/carbon/human/mark = bot.pick_pie_mark()
	if(!mark)
		return FALSE
	var/obj/item/reagent_containers/food/snacks/pie/cream/P = locate() in bot.owner.GetAllContents()
	if(!P && !bot.find_lawful_item(/obj/item/reagent_containers/food/snacks/pie/cream, BOT_PRANK_REACH))
		if(world.time > bot.pie_asked_at + 15 MINUTES && bot.kitchen_on_shift())
			bot.pie_asked_at = world.time
			bot.call_for(/datum/bot_request_kind/food_order, pick("Kitchen, could you make me a cream pie? It's for... a friend.", "Cook, one cream pie please. Don't ask.", "Kitchen, I need a cream pie. Honk."))
		bot.next_prank = world.time + BOT_PRANK_GAP
		return FALSE
	bot.next_prank = world.time + BOT_PRANK_GAP
	return bot.assign_goal(new /datum/bot_goal/clown_pie(mark))

/datum/bot_goal/clown_pie
	lawful = TRUE
	doing = "getting somebody with a cream pie"
	/// Who it's after.
	var/datum/weakref/mark_ref

/// Getting `mark` with a pie.
/datum/bot_goal/clown_pie/New(mob/living/carbon/human/mark)
	. = ..()
	mark_ref = WEAKREF(mark)
	target = mark

/// The mark, while they're still a fair one.
/datum/bot_goal/clown_pie/resolve_target(datum/bot_brain/bot)
	var/mob/living/carbon/human/mark = mark_ref?.resolve()
	target = bot.fair_prank_mark(mark) ? mark : null

/// One staged job (staged_work()).
/datum/bot_goal/clown_pie/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Gets a pie if it has none, walks up to within BOT_PIE_RANGE with a clear shot, draws it, aims for a beat, throws, honks, and runs off (stage
/// "thrown"; success once it's away).
/datum/bot_goal/clown_pie/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/carbon/human/mark = mark_ref?.resolve()
	if(step.stage == "thrown")
		return GOAL_STEP_SUCCESS //back from getting away
	if(!bot.fair_prank_mark(mark))
		return GOAL_STEP_FAIL
	var/obj/item/reagent_containers/food/snacks/pie/cream/P = locate() in H.GetAllContents()
	if(!P)
		if(++step.tries > 3)
			return GOAL_STEP_FAIL
		var/datum/bot_goal/acquire_item_type/fetch = new
		fetch.item_type = /obj/item/reagent_containers/food/snacks/pie/cream
		fetch.lawful = TRUE
		return bot.suspend_goal_for(fetch) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	var/dist = get_dist(H, mark)
	if(dist > BOT_PIE_RANGE || !(mark in view(7, H)) || !bot.has_clear_shot(mark))
		if(++step.actions > 60)
			return GOAL_STEP_FAIL
		bot.pursue(mark, "follow")
		return step.again(bot, 1 SECONDS)
	bot.stop_pursuit()
	if(!bot.draw_with_beat(P)) //goals/engineering_projects.dm
		return GOAL_STEP_FAIL
	H.face_atom(mark)
	bot.human_pause(mark) //the aim
	if(QDELETED(P) || !(P in H.held_items) || !bot.fair_prank_mark(mark))
		return GOAL_STEP_FAIL
	H.throw_item(mark)
	H.changeNext_move(CLICK_CD_RANGE)
	bot_log(bot, "PRANK: threw a cream pie at [mark] ([bot_job_of(mark) || "crew"])")
	bot.telemetry_event("prank", list("kind" = "pie", "mark" = "[mark]", "job" = "[bot_job_of(mark)]", "dist" = dist))
	bot_tally("cream pies thrown")
	if(prob(70))
		H.emote("laugh")
	var/obj/item/bikehorn/horn = locate() in H.GetAllContents()
	if(horn && prob(60))
		horn.attack_self(H)
	if(prob(40))
		bot_say(H, pick("HONK!", "Got you!", "Pie-eyed!", "Special delivery!", "Compliments of the chef!"))
	step.stage = "thrown"
	return bot.suspend_goal_for(new /datum/bot_goal/run_from(mark)) ? GOAL_STEP_PENDING : GOAL_STEP_SUCCESS //bot_fighting.dm: off before they can wipe their face

// ---------------------------------------------------------------------------------------------
// Crayon art
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/clown_crayon
	name = "a drawing on the floor"
	jobs = list("Clown")
	pastime = TRUE
	interval_min = 600
	interval_max = 1500

/// A crayon about, and a clear bit of floor in a hallway or the bar: goes and draws something.
/datum/bot_duty/clown_crayon/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_prank)
		return FALSE
	var/obj/item/toy/crayon/C = locate() in bot.owner.GetAllContents()
	if(!C && !bot.find_lawful_item(/obj/item/toy/crayon, BOT_PRANK_REACH))
		return FALSE
	var/turf/open/floor/spot = bot.crayon_spot()
	if(!spot)
		return FALSE
	bot.next_prank = world.time + BOT_PRANK_GAP
	return bot.assign_goal(new /datum/bot_goal/crayon_art(spot))

/// A clear bit of floor in a hallway or the bar, near enough, that nobody's drawn on yet. A Bot Gym bot's is in its arena.
/datum/bot_brain/proc/crayon_spot()
	var/list/spots = list()
	for(var/turf/open/floor/F in view(6, owner))
		if(F.density || is_blocked_turf(F, TRUE) || (locate(/obj/effect/decal/cleanable) in F) || (locate(/obj/machinery) in F))
			continue
		var/area/A = get_area(F)
		if(gym_run ? (A != get_area(owner)) : !(istype(A, /area/hallway) || istype(A, /area/crew_quarters/bar) || istype(A, /area/crew_quarters/theatre)))
			continue
		spots += F
	return length(spots) ? pick(spots) : null

/datum/bot_goal/crayon_art
	lawful = TRUE
	doing = "drawing on the floor"

/// Drawing on `T`.
/datum/bot_goal/crayon_art/New(turf/T)
	. = ..()
	target = T

/// One staged job (staged_work()).
/datum/bot_goal/crayon_art/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Gets a crayon if it has none, goes up to the spot, picks a drawing on the crayon's window, and draws it.
/datum/bot_goal/crayon_art/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/turf/open/floor/F = target
	if(!istype(F))
		return GOAL_STEP_FAIL
	var/obj/item/toy/crayon/C = locate() in H.GetAllContents()
	if(!C)
		if(++step.tries > 3)
			return GOAL_STEP_FAIL
		var/datum/bot_goal/acquire_item_type/fetch = new
		fetch.item_type = /obj/item/toy/crayon
		fetch.lawful = TRUE
		return bot.suspend_goal_for(fetch) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	if(!H.Adjacent(F))
		return step.go_to(bot, F)
	if(!bot.draw_with_beat(C))
		return GOAL_STEP_FAIL
	// The crayon's window: a drawing picked off its list, as the Select button sends it
	if(!GLOB.bot_hands_window)
		GLOB.bot_hands_window = new
	usr = H
	var/drawing = pick(C.drawings + C.graffiti)
	C.ui_act("select_stencil", list("item" = drawing), GLOB.bot_hands_window)
	bot.human_pause(F)
	var/obj/effect/decal/cleanable/crayon/before = locate() in F
	bot.use_item_on(C, F)
	var/obj/effect/decal/cleanable/crayon/drawn = locate() in F
	if(!drawn || drawn == before)
		return GOAL_STEP_FAIL
	bot_log(bot, "PRANK: drew \a [drawing] on the floor in [get_area_name(F, TRUE)]")
	bot.telemetry_event("prank", list("kind" = "crayon", "drawing" = drawing, "area" = get_area_name(F, TRUE)))
	bot_tally("crayon drawings")
	if(prob(30))
		H.emote("giggle")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// The locker ambush
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/clown_ambush
	name = "hiding in a locker to jump out at somebody"
	jobs = list("Clown")
	pastime = TRUE
	interval_min = 900
	interval_max = 2400

/// A locker in a hallway to hide in: takes it on.
/datum/bot_duty/clown_ambush/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_prank)
		return FALSE
	var/obj/structure/closet/C = bot.ambush_locker()
	if(!C)
		return FALSE
	bot.next_prank = world.time + BOT_PRANK_GAP
	return bot.assign_goal(new /datum/bot_goal/locker_ambush(C))

/// An unlocked, unwelded locker in a hallway (a Bot Gym bot's arena), near enough to walk to, with room for a person. Null if none.
/datum/bot_brain/proc/ambush_locker()
	var/obj/structure/closet/best
	var/best_dist
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet))
		if(QDELETED(C) || !isturf(C.loc) || C.z != my_z() || C.welded || C.locked || C.anchored == FALSE && istype(C, /obj/structure/closet/crate))
			continue
		if(istype(C, /obj/structure/closet/crate) || istype(C, /obj/structure/closet/body_bag) || istype(C, /obj/structure/closet/secure_closet) || C.mob_storage_capacity < 1)
			continue
		var/area/A = get_area(C)
		if(gym_run ? (A != get_area(owner)) : !istype(A, /area/hallway))
			continue
		var/dist = get_dist(owner, C)
		if(dist > BOT_PRANK_REACH)
			continue
		if(!best || dist < best_dist)
			best = C
			best_dist = dist
	return best && can_walk_lawfully_to(best) ? best : null

/datum/bot_goal/locker_ambush
	lawful = TRUE
	exclusive = TRUE
	doing = "hiding in a locker"
	/// When it shut the door on itself.
	var/hid_at

/// Hiding in `C`.
/datum/bot_goal/locker_ambush/New(obj/structure/closet/C)
	. = ..()
	target = C

/// One staged job (staged_work()).
/datum/bot_goal/locker_ambush/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Never left shut in: opens up if it's inside.
/datum/bot_goal/locker_ambush/on_give_up(datum/bot_brain/bot)
	var/obj/structure/closet/C = target
	if(istype(C) && bot.owner.loc == C)
		C.open(bot.owner) //never left shut in

/// "start": goes to the locker, opens it, steps in and shuts it behind it. "hiding": waits up to BOT_AMBUSH_WAIT for somebody fair to come within a
/// tile of it, then out with a honk; nobody coming, out again.
/datum/bot_goal/locker_ambush/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/structure/closet/C = target
	if(QDELETED(C))
		return GOAL_STEP_FAIL
	switch(step.stage)
		if("start")
			if(!C.opened)
				if(!H.Adjacent(C))
					return step.go_to(bot, C)
				bot.human_pause(C)
				if(!C.open(H))
					return GOAL_STEP_FAIL
				return step.again(bot, 5)
			if(H.loc != C.loc)
				if(++step.tries > 8)
					return GOAL_STEP_FAIL
				if(!H.Adjacent(C))
					return step.go_to(bot, C)
				H.Move(C.loc, get_dir(H, C.loc)) //onto its tile, as a player steps into an open locker
				return step.again(bot, 3)
			bot.human_pause(C)
			if(!C.close(H) || H.loc != C)
				return GOAL_STEP_FAIL
			hid_at = world.time
			step.stage = "hiding"
			bot_log(bot, "PRANK: hiding in [C] in [get_area_name(C, TRUE)]")
			return step.again(bot, 1 SECONDS)
		if("hiding")
			if(H.loc != C)
				return GOAL_STEP_FAIL //let out, or it never was in
			var/mob/living/carbon/human/mark
			for(var/mob/living/carbon/human/other in range(1, C))
				if(bot.fair_prank_mark(other))
					mark = other
					break
			if(!mark)
				if(world.time > hid_at + BOT_AMBUSH_WAIT)
					C.open(H)
					bot_log(bot, "PRANK: nobody came past [C] - out again")
					return GOAL_STEP_SUCCESS
				return step.again(bot, 1 SECONDS)
			bot.human_pause(mark) //the moment
			if(H.loc != C)
				return GOAL_STEP_FAIL
			C.open(H)
			H.face_atom(mark)
			var/obj/item/bikehorn/horn = locate() in H.GetAllContents()
			if(horn)
				horn.attack_self(H)
			bot_say(H, pick("BOO!", "HONK!", "SURPRISE!", "Gotcha!", "Honk honk!"))
			if(prob(60))
				H.emote("laugh")
			bot_log(bot, "PRANK: jumped out of [C] at [mark]")
			bot.telemetry_event("prank", list("kind" = "ambush", "mark" = "[mark]", "waited" = (world.time - hid_at) / 10))
			bot_tally("locker ambushes")
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

#undef BOT_PRANK_GAP
#undef BOT_PRANK_REACH
#undef BOT_PIE_RANGE
#undef BOT_AMBUSH_WAIT
