// Assistants at the autolathe (jobs scope 2026-11-29, wave 1 task 1). An assistant with no tools of its own does what a player with no job
// does once maintenance has been picked over: goes to an autolathe it can get at, feeds it metal it's fetched if it's run dry, and prints
// the tool it's missing, a crowbar or a flashlight first. Every step is the player's: the walk, the sheets slapped into the lathe
// (material_container's attackby), the Print button on the autolathe's window (its own ui_act()), the wait while it works, and picking the
// tool up off the lathe.
//
// Before this, assistants spent 76% of a shift between jobs (job_time.py, bm3_setK/L): the idlest job on the crew.

/// What an assistant prints for itself, in order: the first it doesn't carry. Paths, since design ids differ between codebases.
GLOBAL_LIST_INIT(bot_assistant_lathe_wants, list(
	/obj/item/crowbar,
	/obj/item/flashlight,
	/obj/item/screwdriver,
	/obj/item/wrench,
	/obj/item/wirecutters,
	/obj/item/weldingtool,
	/obj/item/multitool,
))

/// Between one look at the autolathe and the next, for one bot.
#define BOT_LATHE_GAP (6 MINUTES)
/// How far off an autolathe can be.
#define BOT_LATHE_REACH 70
/// Sheets fetched when the lathe can't cover the print.
#define BOT_LATHE_SHEETS 10

/datum/bot_brain
	var/next_assistant_lathe = 0

/// The autolathe design that builds this path, or null. Looked up once per path.
/proc/bot_autolathe_design_for(path)
	var/static/list/found = list()
	if(path in found)
		return found[path]
	. = null
	for(var/id in SSresearch.techweb_designs)
		var/datum/design/D = SSresearch.techweb_designs[id]
		if(D.build_path == path && (D.build_type & AUTOLATHE))
			. = D
			break
	found[path] = .

/// Whether this autolathe can print the design now, out of what's in it.
/proc/bot_autolathe_can_print(obj/machinery/autolathe/L, datum/design/D)
	if(QDELETED(L) || L.disabled || L.panel_open || !L.is_operational() || !D || !L.stored_research?.researched_designs[D.id])
		return FALSE
	var/datum/component/material_container/materials = L.GetComponent(/datum/component/material_container)
	if(!materials)
		return FALSE
	var/coeff = ispath(D.build_path, /obj/item/stack) ? 1 : L.prod_coeff
	for(var/mat in D.materials)
		if(materials.amount(mat) < D.materials[mat] * coeff)
			return FALSE
	return TRUE

/// The sheets an autolathe's short of for one of this design, metal first, or null if it isn't short of either.
/proc/bot_autolathe_short_of(obj/machinery/autolathe/L, datum/design/D)
	var/datum/component/material_container/materials = L.GetComponent(/datum/component/material_container)
	if(!materials || !D)
		return null
	var/coeff = ispath(D.build_path, /obj/item/stack) ? 1 : L.prod_coeff
	if(materials.amount(MAT_METAL) < (D.materials[MAT_METAL] || 0) * coeff)
		return /obj/item/stack/sheet/metal
	if(materials.amount(MAT_GLASS) < (D.materials[MAT_GLASS] || 0) * coeff)
		return /obj/item/stack/sheet/glass
	return null

/// The nearest working autolathe this bot can walk to lawfully, or null. A Bot Gym bot's is in its arena.
/datum/bot_brain/proc/find_public_autolathe(lawful = TRUE)
	var/list/near = list()
	for(var/obj/machinery/autolathe/L as anything in bot_instances_of(/obj/machinery/autolathe))
		if(QDELETED(L) || L.z != my_z() || L.disabled || L.panel_open || !L.is_operational())
			continue
		if(gym_run && get_area(L) != get_area(owner))
			continue
		var/dist = get_dist(owner, L)
		if(dist <= BOT_LATHE_REACH)
			near[L] = dist
	for(var/i in 1 to 3)
		var/obj/machinery/autolathe/nearest
		for(var/obj/machinery/autolathe/L as anything in near)
			if(!nearest || near[L] < near[nearest])
				nearest = L
		if(!nearest)
			return null
		near -= nearest
		if(!lawful || can_walk_lawfully_to(nearest)) //a traitor's goes in where it has to (traitor_download breaks_in)
			return nearest
	return null

/datum/bot_duty/assistant_lathe
	name = "printing a tool at the autolathe"
	tier = BOT_DUTY_WORK
	jobs = list("Assistant")
	interval_min = 900
	interval_max = 2400

/datum/bot_duty/assistant_lathe/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_assistant_lathe)
		return FALSE
	bot.next_assistant_lathe = world.time + BOT_LATHE_GAP
	var/want
	for(var/path in GLOB.bot_assistant_lathe_wants)
		if(!bot.find_carried_tool(path) && bot_autolathe_design_for(path))
			want = path
			break
	if(!want)
		return FALSE
	var/obj/machinery/autolathe/L = bot.find_public_autolathe()
	return L ? bot.assign_goal(new /datum/bot_goal/autolathe_print(L, want)) : FALSE

/datum/bot_goal/autolathe_print
	lawful = TRUE
	exclusive = TRUE //one at a lathe
	doing = "printing something at the autolathe"
	var/item_path
	var/datum/design/design
	/// The print, once it's come out.
	var/obj/item/made

/datum/bot_goal/autolathe_print/New(obj/machinery/autolathe/L, path)
	. = ..()
	target = L
	item_path = path
	design = bot_autolathe_design_for(path)
	if(design)
		doing = "printing \a [initial(design.name)] at the autolathe"

/datum/bot_goal/autolathe_print/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/autolathe_print/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/autolathe_print/on_give_up(datum/bot_brain/bot)
	bot.next_assistant_lathe = world.time + BOT_LATHE_GAP * 2

/datum/bot_goal/autolathe_print/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/machinery/autolathe/L = target
	if(QDELETED(L) || !design || L.disabled || !L.is_operational())
		bot_log_verbose(bot, "autolathe print: [QDELETED(L) ? "no lathe" : (!design ? "no autolathe design for [item_path]" : "the lathe's [L.disabled ? "disabled" : "not working"]")]")
		return GOAL_STEP_FAIL
	if(bot.find_carried_tool(item_path))
		bot.telemetry_event("autolathe_print", list("item" = "[initial(design.name)]", "area" = get_area_name(L, TRUE)))
		bot_tally("autolathe prints by assistants")
		return GOAL_STEP_SUCCESS
	switch(step.stage)
		if("start", "fed")
			if(!bot_autolathe_can_print(L, design))
				var/sheet_type = bot_autolathe_short_of(L, design)
				if(!sheet_type || ++step.actions > 12)
					bot_log_verbose(bot, "autolathe print: [sheet_type ? "fed it twelve times" : "short of nothing it can fetch"], and it still can't print  [initial(design.name)]")
					return GOAL_STEP_FAIL //short of nothing it can fetch, or fed again and again and it still can't
				var/obj/item/stack/sheet/M = locate(sheet_type) in H.GetAllContents()
				if(!M)
					if(++step.tries > 4)
						return GOAL_STEP_FAIL
					var/datum/bot_goal/acquire_item_type/fetch = new
					fetch.item_type = sheet_type
					fetch.lawful = TRUE
					return bot.suspend_goal_for(fetch) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
				if(!H.Adjacent(L))
					return step.go_to(bot, L)
				if(!bot.draw_with_beat(M)) //goals/engineering_projects.dm
					return GOAL_STEP_FAIL
				bot.use_tool_on(M, L) //material_container: the sheets go into the lathe
				bot_log(bot, "AUTOLATHE: fed [L] some [M.name] for \a [initial(design.name)]")
				step.stage = "fed"
				return step.again(bot, 1 SECONDS)
			if(!H.Adjacent(L))
				return step.go_to(bot, L)
			if(L.busy)
				return ++step.tries > 20 ? GOAL_STEP_FAIL : step.again(bot, 3 SECONDS)
			bot.press(L, "print", list("id" = design.id, "amount" = 1)) //goals/reaction_planner.dm: the window's own button
			bot_log(bot, "AUTOLATHE: printing \a [initial(design.name)] at [L]")
			step.stage = "printing"
			step.tries = 0
			return step.again(bot, 2 SECONDS)
		if("printing")
			var/obj/item/I = locate(item_path) in L.drop_location()
			if(I)
				made = I
				step.stage = "taking"
				step.tries = 0
				return step.fetch(bot, I)
			return ++step.tries > 30 ? GOAL_STEP_FAIL : step.again(bot, 2 SECONDS)
		if("taking")
			if(QDELETED(made))
				return GOAL_STEP_FAIL
			if(made.loc != H && !(made in H.GetAllContents()))
				return step.fetch(bot, made)
			bot.stow_or_drop(made)
			return step.again(bot, 5)
	return GOAL_STEP_FAIL

#undef BOT_LATHE_GAP
#undef BOT_LATHE_REACH
#undef BOT_LATHE_SHEETS
