// No cell to be had for an APC, and there's one behind every other APC on the station.
//
// Two MetaStation shifts in four left Medbay dark for twenty minutes with the cells all gone, the engineers stood outside asking round for
// one, and a full cell in the library's wall (crew challenge, 2026-12-20). An engineer who plays a lot takes it from a room nobody needs and
// says so on the radio. The library's APC is then one with no cell like any other, so it gets the next one that turns up (find_apc_to_fix()).
//
// It's one of the ways in another_way.dm. bot_power_rank() says which rooms go without for which.

/// Seconds at the other APC: the swipe, the cover, the cell, and shut again
#define BOT_SPARE_CELL_WORK 15
/// Less charge than this, as a percentage, and it isn't worth the walk
#define BOT_SPARE_CELL_CHARGE 25
/// How many rooms it checks the way to
#define BOT_SPARE_CELL_TRIES 4

/// How badly a room needs its power. 2 for where people die without it, 0 for where they just find somewhere else to be.
/proc/bot_power_rank(area/A)
	var/static/list/cant_wait = typecacheof(list(/area/medical, /area/security, /area/engine, /area/tcommsat, /area/ai_monitored, /area/bridge, /area/comms))
	var/static/list/can_wait = typecacheof(list(/area/maintenance, /area/library, /area/chapel, /area/vacant_room, /area/storage/art, /area/storage/emergency,
		/area/crew_quarters/abandoned_gambling_den, /area/crew_quarters/electronic_marketing_den, /area/crew_quarters/fitness, /area/crew_quarters/locker,
		/area/crew_quarters/lounge, /area/crew_quarters/theatre, /area/crew_quarters/toilet, /area/hydroponics/garden, /area/medical/abandoned, /area/medical/morgue))
	if(!A)
		return 0
	if(can_wait[A.type])
		return 0
	return cant_wait[A.type] ? 2 : 1

/datum/bot_way/spare_cell
	name = "take one from a room that can wait"
	for_item = TRUE

/datum/bot_way/spare_cell/cost(datum/bot_brain/bot, datum/bot_setback/S)
	var/datum/bot_goal/repair_apc/job = S.goal
	if(S.item_type != /obj/item/stock_parts/cell || !istype(job) || !bot.find_carried_tool(/obj/item/crowbar))
		return null
	var/obj/machinery/power/apc/A = bot.apc_to_take_a_cell_from(job.target)
	return A ? get_dist(bot.owner, A) * 0.6 + BOT_SPARE_CELL_WORK : null

/datum/bot_way/spare_cell/start(datum/bot_brain/bot, datum/bot_setback/S)
	var/obj/machinery/power/apc/A = bot.apc_to_take_a_cell_from(S.goal.target)
	return A && bot.assign_goal(new /datum/bot_goal/take_spare_cell(A, S.goal.target))

/// The nearest APC in a room that matters less than this one's, with nobody in it and a cell worth having
/datum/bot_brain/proc/apc_to_take_a_cell_from(obj/machinery/power/apc/dark)
	if(QDELETED(dark))
		return null
	var/rank = bot_power_rank(dark.area)
	if(!rank)
		return null
	var/list/found = list()
	for(var/obj/machinery/power/apc/A as anything in GLOB.apcs_list)
		if(A == dark || A.z != owner.z || (gym_run ? get_dist(A, dark) > 12 : !is_station_level(A.z)) || bot_power_rank(A.area))
			continue
		if(bot_apc_trouble(A) || A.opened || A.panel_open || (A.obj_flags & EMAGGED) || A.cell.percent() < BOT_SPARE_CELL_CHARGE)
			continue
		if((A.locked && !A.allowed(owner)) || taken_by_another(A) || in_bad_air(A))
			continue
		found[A] = get_dist(owner, A)
	var/tries = 0
	for(var/obj/machinery/power/apc/A as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(++tries > BOT_SPARE_CELL_TRIES)
			return null
		if(!bot_anybody_in(A.area, owner) && can_walk_lawfully_to(A))
			return A
	return null

/proc/bot_anybody_in(area/A, mob/living/but)
	for(var/mob/living/carbon/human/H in GLOB.alive_mob_list)
		if(H != but && get_area(H) == A)
			return TRUE
	return FALSE

/datum/bot_goal/take_spare_cell
	lawful = TRUE
	exclusive = TRUE
	doing = "borrowing another room's power cell"
	var/obj/machinery/power/apc/dark

/datum/bot_goal/take_spare_cell/New(obj/machinery/power/apc/from, obj/machinery/power/apc/dark)
	. = ..()
	target = from
	src.dark = dark

/datum/bot_goal/take_spare_cell/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/take_spare_cell())
	return list(S)

/datum/bot_goal/take_spare_cell/on_success(datum/bot_brain/bot)
	var/obj/machinery/power/apc/from = target
	LAZYREMOVE(bot.item_way_rests, /obj/item/stock_parts/cell) //the next dark room may need one as well
	// It's only just emptied that one. Somebody else can fill it sooner if they've a cell.
	LAZYSET(bot.apc_fix_blocked, REF(from), world.time + 5 MINUTES)
	bot_log(bot, "took the cell out of [from] for [dark]")
	if(QDELETED(dark))
		return
	bot.say_after_typing(";" + pick("Taking the power cell out of [from.area.name] for [dark.area.name]. You'll get the next one.", "No cells left, so [dark.area.name] is getting the one out of [from.area.name].", "If the lights go out in [from.area.name], that's me. [dark.area.name] needs the cell more."))

/// ID, the cover lock, crowbar, the cell out by hand, crowbar, ID
/datum/bot_step/paced/take_spare_cell
	max_clicks = 14
	var/obj/item/stock_parts/cell/got

/datum/bot_step/paced/take_spare_cell/own_item()
	return got

/datum/bot_step/paced/take_spare_cell/start(datum/bot_brain/bot)
	got = null
	var/obj/machinery/power/apc/A = bot.current_goal?.target
	return istype(A) && !QDELETED(A) && bot.owner.Adjacent(A)

/datum/bot_step/paced/take_spare_cell/do_click(datum/bot_brain/bot)
	var/obj/machinery/power/apc/A = bot.current_goal?.target
	var/obj/item/crowbar/bar = bot.find_carried_tool(/obj/item/crowbar)
	if(!istype(A) || QDELETED(A) || !bar || bot.owner.incapacitated() || !bot.owner.Adjacent(A))
		return FALSE
	bot.owner.face_atom(A)
	wait_for = 3
	if(got)
		if(A.opened)
			bot.use_tool_on(bar, A)
			return !A.opened
		if(A.locked || !bot.card_for_swipe(A))
			return FALSE
		usr = bot.owner
		bot.telemetry_ui_action(A, "swipe ID")
		A.togglelock(bot.owner)
		return FALSE
	if(!A.cell)
		return FALSE //somebody's beaten it to it
	if(!A.opened)
		if(!A.coverlocked)
			bot.use_tool_on(bar, A)
			return A.opened
		if(!A.locked)
			bot.press_button(A, "cover")
			return !A.coverlocked
		if(bot.card_for_swipe(A) == 2)
			return TRUE //the card's in its hand now, the swipe's the next click
		usr = bot.owner
		bot.telemetry_ui_action(A, "swipe ID")
		A.togglelock(bot.owner)
		return !A.locked
	if(!bot.hand_free_for_pickup())
		return bot.put_away(bot.owner.get_active_held_item())
	var/obj/item/stock_parts/cell/cell = A.cell
	bot.telemetry_ui_action(A, "take the cell out")
	bot.use_atom(A)
	if(A.cell == cell)
		return FALSE
	got = cell
	return TRUE

/datum/bot_step/paced/take_spare_cell/finish(datum/bot_brain/bot)
	var/obj/machinery/power/apc/A = bot.current_goal?.target
	var/obj/item/crowbar/bar = bot.find_carried_tool(/obj/item/crowbar)
	if(istype(A) && !QDELETED(A) && A.opened && bar && bot.owner.Adjacent(A))
		bot.use_tool_on(bar, A)
	if(QDELETED(got))
		return GOAL_STEP_FAIL
	// The crowbar may have wanted the hand it was in
	if(isturf(got.loc) && bot.owner.Adjacent(got))
		bot.try_pickup_target(got, TRUE)
	return bot.is_carried(got) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

#undef BOT_SPARE_CELL_WORK
#undef BOT_SPARE_CELL_CHARGE
#undef BOT_SPARE_CELL_TRIES
