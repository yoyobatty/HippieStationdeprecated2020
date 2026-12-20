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
	if(L)
		return bot.assign_goal(new /datum/bot_goal/autolathe_print(L, want))
	bot.ask_cargo_to_print(want) //no lathe it can get at: Cargo's asked to print it (below)
	return FALSE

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
					// Sheets lie about most departments, behind doors this bot has no business opening, and the ones it may walk up to
					// can be further off than six others: the Quartermaster at Cargo's autolathe knew of 18 stacks of metal and tried the
					// nearest 6, every one behind another department's door, and gave up 8 times (Bot Shift night25 crew 80; the
					// Auxiliary Tool Storage's, maintenance access, was further off).
					fetch.lawful_tries = 16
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

// ---------------------------------------------------------------------------------------------
// Asking Cargo to print it
// ---------------------------------------------------------------------------------------------
// Both maps keep their one autolathe in the cargo office, behind Cargo's door: in twelve Bot Shifts (w1a) no assistant printed anything.
// A player without the access asks over the radio, and a cargo technician prints it and brings it round: Cargo's work too, where it
// spends 78% of a shift between jobs.

/// Somebody's ask for a print, as the call it came in (detail: the item path) -> TRUE
GLOBAL_LIST_EMPTY(bot_lathe_asks)

/datum/bot_request_kind/lathe_print
	name = "print order"
	jobs = list("Cargo Technician", "Quartermaster")
	role_words = list("cargo", "quartermaster", "qm")
	ack_lines = list("Sure, I'll print you one.", "One moment, I'll run it off the lathe.", "Can do.", "Coming up.")
	doing = "printing something somebody asked for"
	walks_there = FALSE
	needs_place = FALSE
	precedence = 3 //"cargo, print me a crowbar" isn't a crate order

/datum/bot_request_kind/lathe_print/matches(lower_msg, named, turf/near)
	if(!bot_text_has_any(lower_msg, role_words) || !bot_text_has_any(lower_msg, list("print", "lathe", "make me")))
		return FALSE
	return !!bot_lathe_item_named(lower_msg)

/// The autolathe item a line names: one of the tool words (bot_chatter.dm) the autolathe can print.
/proc/bot_lathe_item_named(lower_msg)
	for(var/word in GLOB.bot_tool_words)
		if(findtext(lower_msg, word) && bot_autolathe_design_for(GLOB.bot_tool_words[word]))
			return GLOB.bot_tool_words[word]
	return null

/datum/bot_request_kind/lathe_print/read_details(datum/bot_request/R, lower_msg)
	R.detail = bot_lathe_item_named(lower_msg)

/datum/bot_request_kind/lathe_print/attend(datum/bot_brain/bot, datum/bot_request/R)
	if(!ispath(R.detail))
		return
	GLOB.bot_lathe_asks[R] = TRUE
	if(bot.state == BOT_STATE_WANDER && !bot.current_goal)
		var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/cargo_print_for)
		D?.try_start(bot)

/// The assistant's side: no autolathe it can walk to, so it asks Cargo. Once every quarter hour at most.
/datum/bot_brain/proc/ask_cargo_to_print(path)
	if(world.time < next_assistant_lathe_ask)
		return FALSE
	next_assistant_lathe_ask = world.time + 15 MINUTES
	var/obj/item/I = path
	var/what = initial(I.name)
	return call_for(/datum/bot_request_kind/lathe_print, pick("Cargo, could you print me \a [what] on your autolathe?", "Cargo, any chance of \a [what] off the lathe?", "Anybody in Cargo? I need \a [what] printed."), path)

/datum/bot_brain
	var/next_assistant_lathe_ask = 0

/datum/bot_duty/cargo_print_for
	name = "printing something somebody asked for"
	jobs = list("Cargo Technician", "Quartermaster")
	interval_min = 100
	interval_max = 300

/datum/bot_duty/cargo_print_for/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	for(var/datum/bot_request/R as anything in GLOB.bot_lathe_asks)
		var/mob/living/carbon/human/asker = R.caller_ref?.resolve()
		if(world.time > R.made + 15 MINUTES || !istype(asker) || asker.stat == DEAD || !ispath(R.detail))
			GLOB.bot_lathe_asks -= R
			continue
		if(R.taken_by && R.taken_by != bot && !QDELETED(R.taken_by))
			continue
		var/obj/machinery/autolathe/L = bot.find_public_autolathe()
		if(!L)
			return FALSE
		var/datum/bot_goal/autolathe_print/G = new(L, R.detail)
		G.for_request = R
		if(bot.find_carried_tool(R.detail))
			GLOB.bot_lathe_asks -= R
			return bot.assign_goal(new /datum/bot_goal/deliver_item(bot.find_carried_tool(R.detail), asker)) //has one on it already
		if(bot.assign_goal(G))
			R.taken_by = bot
			return TRUE
	return FALSE

/datum/bot_goal/autolathe_print
	/// Printed for somebody's ask (bot_lathe_asks): taken round to them after
	var/datum/bot_request/for_request

/datum/bot_goal/autolathe_print/on_success(datum/bot_brain/bot)
	var/datum/bot_request/R = for_request
	if(!R)
		return
	GLOB.bot_lathe_asks -= R
	var/mob/living/carbon/human/asker = R.caller_ref?.resolve()
	var/obj/item/made_one = bot.find_carried_tool(item_path)
	if(istype(asker) && made_one)
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, start_deliver_item), made_one, asker))

/datum/bot_brain/proc/start_deliver_item(obj/item/I, mob/living/carbon/human/who)
	if(QDELETED(I) || QDELETED(who) || who.stat == DEAD)
		return FALSE
	return assign_goal(new /datum/bot_goal/deliver_item(I, who))

/// Something carried over to somebody and set down beside them, on a table if there's one by them: hands are the only way this game passes
/// a thing over.
/datum/bot_goal/deliver_item
	lawful = TRUE
	doing = "taking something over to somebody"
	var/obj/item/thing
	var/datum/weakref/who_ref
	/// When it first found no way to them
	var/cut_off_at = 0

/datum/bot_goal/deliver_item/New(obj/item/I, mob/living/carbon/human/who)
	. = ..()
	thing = I
	who_ref = WEAKREF(who)
	target = who

/datum/bot_goal/deliver_item/resolve_target(datum/bot_brain/bot)
	var/mob/living/carbon/human/who = who_ref?.resolve()
	target = (QDELETED(thing) || QDELETED(who) || who.stat == DEAD) ? null : who

/// No way to them. They're told, and where it is.
/datum/bot_goal/deliver_item/on_give_up(datum/bot_brain/bot)
	. = ..()
	var/mob/living/carbon/human/who = who_ref?.resolve()
	if(QDELETED(who) || who.stat != CONSCIOUS || QDELETED(thing))
		return
	if(bot.leave_order_out(thing, who)) //bot_loans.dm: food goes on the counter for them
		return
	who.bot_brain?.order_off(bot.owner, "they couldn't get to me")
	if(bot.has_headset())
		bot.say_after_typing(";Can't get to you, [who.first_name()]. Your [thing.name]'s with me in [get_area_name(bot.owner, TRUE)].")
	bot_tally("deliveries that couldn't get there")

/datum/bot_goal/deliver_item/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/deliver_item/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/carbon/human/who = who_ref?.resolve()
	if(QDELETED(thing) || QDELETED(who) || who.stat == DEAD)
		return GOAL_STEP_FAIL
	if(!bot.is_carried(thing))
		if(!isturf(thing.loc) || ++step.tries > 3)
			return GOAL_STEP_FAIL
		return step.fetch(bot, thing)
	if(!H.Adjacent(who))
		if(++step.actions > 120)
			return GOAL_STEP_FAIL
		var/went = step.follow(bot, who) //gives up after three looks with no way to them
		if(went != GOAL_STEP_FAIL)
			return went
		// They're in maintenance or a room its ID doesn't open. People don't stay put, and three looks was three seconds:
		// 9 of 18 orders were called off that way in six shifts.
		if(!cut_off_at)
			cut_off_at = world.time
			if(who.client && bot.has_headset())
				bot.say_after_typing(";I've got your [thing.name], [who.first_name()], but I can't get in where you are.")
		if(world.time > cut_off_at + 45 SECONDS)
			return GOAL_STEP_FAIL
		step.no_way = 0
		return step.again(bot, 5 SECONDS)
	bot.stop_pursuit()
	if(!bot.ready_in_hand(thing))
		return GOAL_STEP_FAIL
	var/obj/structure/table/T
	for(var/turf/next in get_adjacent_open_turfs(who))
		T = locate() in next
		if(T && H.Adjacent(T))
			break
		T = null
	if(T)
		bot.use_tool_on(thing, T)
	else
		H.dropItemToGround(thing)
	H.face_atom(who)
	bot_say(H, pick("Here's your [thing.name], [who.first_name()].", "[capitalize(thing.name)] for you, [who.first_name()].", "There you go, one [thing.name]."))
	bot_log(bot, "DELIVERY: took [thing] over to [who] in [get_area_name(who, TRUE)]")
	bot.telemetry_event("deliver_item", list("item" = "[thing]", "area" = get_area_name(who, TRUE)))
	bot_tally("things delivered by hand")
	bot_set_aside(thing, who)
	who.bot_brain?.order_ready(H, thing) //bot_loans.dm: busy just now, it has it once it's free
	// A bot that asked for food gets on with eating it (goals/eat_and_drink.dm)
	if(istype(thing, /obj/item/reagent_containers/food/snacks) && who.bot_brain && who.bot_brain.state == BOT_STATE_WANDER && !who.bot_brain.current_goal)
		var/datum/bot_goal/have_meal/M = new
		M.given = thing
		who.bot_brain.assign_goal(M)
	return GOAL_STEP_SUCCESS
