// Engineering beyond setup and repair: the APC network, rebuilding what a bomb took, telecomms and power upkeep.
// Bot content push 2026-11-28, area "engineering" (branch bm2/engineering). See the brief: ../bm2_brief.md
//
// Measured over 18 shifts (tools/bot_gym/job_time.py): a Station Engineer was between jobs 47% of its shift, an Atmospheric Technician 52%,
// a Chief Engineer 38%. The engine, solars, cables, windows and walls had work; the rest of a quiet shift didn't. What was missing is what an
// engineer does when the station's been hit: a smashed APC left its room dead for the rest of the round (nobody fixed one, or flipped a
// breaker back), and a bombed machine stayed a frame.
//
// Everything here goes the player's way: the tool in hand, the game's own construction steps in the game's own order (apc.dm,
// constructable_frame.dm), the machine's own ui_act() buttons, a click at a time (human_pause(), the paced steps).
//
// The duties (/datum/bot_duty, collected automatically; each is "heard of a minute or three after the first engineer looks, or seen" for what
// isn't an alarm, and an engineer's own blocks on a target last three minutes):
//   apc_upkeep         a smashed, half-built, unwired, cell-less, switched-off, failed or channels-off APC        (Engineers, CE, Atmos)
//   rebuild_machines   frames and cracked machines and consoles, any board in the game, parts from the floor     (Engineers, CE, Atmos)
//   fit_pipes          destroyed pipes and devices wrenched back into the line                                 (Atmos, Engineers, CE)
//   lay_floors         scorched, cracked and blown-off tiles                                                    (Engineers, CE, Atmos)
//   fix_cameras        dead cameras: 5-12 of them every shift from the first minute                             (Engineers, CE, Atmos)
//   finish_doors       door frames a bomb left, with the access the door had; a doorway built from sheets       (Engineers, CE, Atmos)
//   finish_firelocks   firelock frames                                                                          (Engineers, CE, Atmos)
//   fix_firealarms     cracked, unfinished or detector-off fire alarms                                          (Engineers, CE, Atmos)
//   telecomms_upkeep   a telecomms machine switched off with a multitool                                        (Engineers, CE)
//   wiring_walk        with nothing broken in sight, a look round three APCs and a telecomms machine            (Engineers, CE)
// Gym: gym/scenarios_bm2_engineering.dm. Sweeps pick their kinds from the game's own lists and log "sweep: X of Y".
//
// How a bot comes to do these: each is a /datum/bot_duty (listed above) that fires every 30-90 s while an engineer is idle (wiring_walk every 10-20 minutes),
// and a find_*() proc picks the nearest thing it has heard of (a 30 s to 3 minute alarm delay, or at once if it's in sight) and can get to; one that it
// can't reach is let be for three minutes. Each goal is lawful and exclusive (one engineer per target), fetches what it lacks once each,
// and its paced step reads the thing's state before every click, so it carries on from wherever somebody left off. The goal hooks (resolve_target(),
// get_strategies(), on_success(), on_give_up(), is_feasible(), door_reason()) are documented where bot_goals.dm declares them.

/// How far an engineer sees for itself that something's wrong: nearer than this is known at once, not after its alarm's delay.
#define BOT_UPKEEP_SIGHT 7
/// How long a thing an engineer couldn't get to, or gave up on, is let be.
#define BOT_UPKEEP_REST (3 MINUTES)
/// How long a wreck is left when a part it wants is nowhere to be had (rebuild_machine/on_give_up())
#define BOT_UPKEEP_NO_PART_REST (10 MINUTES)
/// How long there's no floor work after no metal, tile or welder could be had.
#define BOT_FLOOR_REST (5 MINUTES)
/// Between one click of a job and the next, in deciseconds (a paced step's wait_for): a person's input takes about this.
#define BOT_CLICK_WAIT 3
/// The chance, in percent, that an engineer says an APC it rebuilt is back up.
#define BOT_APC_SAY_PERCENT 70

// ---------------------------------------------------------------------------------------------
// The APC network
// ---------------------------------------------------------------------------------------------
// An APC can be wrong in six ways an engineer sets right with their hands:
//   smashed          obj_break(): the frame's cracked. The player's way (apc.dm): the cover prised or knocked off, the cell out, the board
//                    unscrewed, the floor tile up for the terminal (crowbar), the terminal cut (wirecutters), the board out (crowbar: it
//                    breaks), a new frame on it, a new board, screwed down, ten lengths of cable, the cell back, the floor tile back, the
//                    cover shut, the breaker on, and the panel locked with the ID.
//   cover knocked off   only the cover's gone: a new frame on it puts it back.
//   unfinished       a frame somebody left half built: whatever's missing goes in, in the game's order.
//   unwired / no cell  the terminal's gone, or the cell's been taken: cable or a cell, the cover opened first.
//   breaker off      the switch on the panel: ID swipe, the "breaker" button, ID swipe.
//   failed           a power failure (grid check): the panel's "reboot" button.
// What the bot knows is what a player would: an APC in sight, or the alarm on the engineers' consoles half a minute to a minute and a half
// after the room went dead (as cable breaks do, goals/repair_cables.dm).

// ---------------------------------------------------------------------------------------------
// The panel's own buttons
// ---------------------------------------------------------------------------------------------
// ui_act() bails out without an open tgui window (tgui/external.dm), so it can't just be called. A stand-in window that says it's open
// lets the machine's own ui_act() do the button's work: what a click in the window does for a player, the same code, nothing copied.

/// A stand-in for the tgui window a player has open on a machine: ui_act() refuses to run without one (press_button(), press_item_button()).
/datum/tgui/bot_panel
	// not a window: never opened, never registered with SStgui

/datum/tgui/bot_panel/New()
	status = UI_INTERACTIVE

GLOBAL_DATUM_INIT(bot_panel, /datum/tgui/bot_panel, new)

/// Gets a thing into the active hand the way a person does: whatever's in the hand put away (a beat), the thing drawn, a beat before it's used
/// (bot_human.dm hand_beat(): a hand takes a moment, and a drop and a take, or a draw and a click, aren't one input). TRUE once it's there.
/datum/bot_brain/proc/draw_with_beat(obj/item/I)
	if(QDELETED(I))
		return FALSE
	var/drawn = owner.get_active_held_item() != I
	if(!ready_in_hand(I, TRUE))
		return FALSE
	if(drawn)
		hand_beat()
	return !QDELETED(I) && owner.get_active_held_item() == I

/// Presses a button on a machine's window as a player does: a look at it first, and the click at a human pace. The machine's own return.
/datum/bot_brain/proc/press_button(obj/machinery/M, action, list/params = list())
	if(QDELETED(M) || !owner.Adjacent(M))
		return FALSE
	human_pause(M)
	if(QDELETED(M) || !owner.Adjacent(M))
		return FALSE
	telemetry_ui_action(M, action)
	usr = owner
	M.ui_act(action, params, GLOB.bot_panel, GLOB.default_state)
	return TRUE

/// REF(APC) -> list("since" = when it was first found wrong, "notice" = how long before the engineers hear of it)
GLOBAL_LIST_EMPTY(bot_apc_alarms)

#define BOT_APC_NOTICE_MIN (30 SECONDS)
#define BOT_APC_NOTICE_MAX (90 SECONDS)
/// Lengths of cable an APC's terminal takes (apc.dm attackby()).
#define BOT_APC_CABLE 10
/// apc.dm's own APC_COVER_* and APC_ELECTRONICS_* (it undefines them at the end of the file)
#define BOT_APC_COVER_REMOVED 2
#define BOT_APC_ELEC_MISSING 0
#define BOT_APC_ELEC_INSTALLED 1
#define BOT_APC_ELEC_SECURED 2

/// What's wrong with this APC that a pair of hands can put right, as a few words, or null. Not one a malf AI or a cog's got hold of.
/proc/bot_apc_trouble(obj/machinery/power/apc/A)
	if(QDELETED(A) || A.malfhack || A.occupier || A.integration_cog)
		return null
	if(A.stat & BROKEN)
		return "smashed"
	if(A.opened == BOT_APC_COVER_REMOVED)
		return "cover knocked off"
	if(A.has_electronics != BOT_APC_ELEC_SECURED || (A.stat & MAINT))
		return "unfinished"
	if(!A.terminal)
		return "unwired"
	if(!A.cell)
		return "no cell"
	if(!A.operating && !(A.obj_flags & EMAGGED))
		return "breaker off"
	if(A.failure_timer)
		return "failed"
	if(A.cell.charge > 0 && (A.equipment == 0 || A.environ == 0))
		return "channels off" //switched off at the panel with power in the cell: lighting's the lighting breakers' (goals/light_breakers.dm)
	return null

/// Whether it's an APC's trouble that takes the live wiring in hand (the 50% shock of apc.dm and terminal.dm): insulated gloves, as an
/// engineer has them on.
/proc/bot_apc_trouble_is_live(trouble)
	return trouble in list("smashed", "unfinished", "unwired")

/// Whether the engineers have heard of this APC being wrong yet, or this bot is looking at it.
/proc/bot_apc_alarm_reached(obj/machinery/power/apc/A, mob/living/carbon/human/by)
	var/key = REF(A)
	var/list/info = GLOB.bot_apc_alarms[key]
	if(!info)
		info = list("since" = world.time, "notice" = rand(BOT_APC_NOTICE_MIN, BOT_APC_NOTICE_MAX))
		GLOB.bot_apc_alarms[key] = info
	return world.time >= info["since"] + info["notice"] || (by && (A in view(BOT_UPKEEP_SIGHT, by)))

/datum/bot_brain
	/// REF(APC) -> world.time before which it isn't tried again, after a give-up or a job done.
	var/list/apc_fix_blocked
	var/apcs_fixed = 0

/// Whether this bot has insulated gloves on.
/datum/bot_brain/proc/wears_insulated_gloves()
	var/mob/living/carbon/human/H = owner
	return istype(H) && H.gloves && H.gloves.siemens_coefficient == 0

/// The nearest APC this engineer has heard of or can see wrong, that it can do something about and get to.
/datum/bot_brain/proc/find_apc_to_fix()
	repair_door_plan = null
	var/list/found = list() //APC -> how far off
	for(var/obj/machinery/power/apc/A as anything in GLOB.apcs_list)
		if(A.z != owner.z || !(gym_run || is_station_level(A.z)))
			continue
		var/trouble = bot_apc_trouble(A)
		if(!trouble)
			GLOB.bot_apc_alarms -= REF(A)
			continue
		if(gym_run && get_area(A) != get_area(owner))
			continue
		if(LAZYACCESS(apc_fix_blocked, REF(A)) > world.time || taken_by_another(A) || !bot_apc_alarm_reached(A, owner))
			continue
		if(bot_apc_trouble_is_live(trouble) ? !wears_insulated_gloves() : (A.locked && !A.allowed(owner)))
			continue //live wires bare-handed, or a panel its ID won't unlock: not this engineer's
		if(in_bad_air(A) && !is_eva_ready())
			continue //the hull first, and the air back: a room with none isn't one to rebuild an APC in
		found[A] = get_dist(owner, A) - bot_power_rank(A.area) * 40 //Medbay before the library, unless the library's a lot nearer (foundation/spare_cell.dm)
	if(!length(found))
		return null
	var/tries = 0
	for(var/obj/machinery/power/apc/A as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(A))
			return A
		repair_door_plan = repair_doorstep(get_turf(A)) //goals/repair_damage.dm: the AI's asked for the door
		if(repair_door_plan)
			return A
		LAZYSET(apc_fix_blocked, REF(A), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest APC that's wrong, that this engineer can do something about.
/datum/bot_duty/apc_upkeep
	name = "putting an APC right"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	interval_min = 300
	interval_max = 900
	priority = 6 //the room's dark: ahead of the lighting breakers (5)

/datum/bot_duty/apc_upkeep/try_start(datum/bot_brain/bot)
	var/obj/machinery/power/apc/A = bot.find_apc_to_fix()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return A ? bot.assign_goal(new /datum/bot_goal/repair_apc(A, plan)) : FALSE

/// The goal: one APC, put right the player's way: the cover, the board, the cell and terminal, the breaker and the lock.
/datum/bot_goal/repair_apc
	lawful = TRUE
	exclusive = TRUE
	doing = "putting an APC right"
	/// What's wrong with it, from bot_apc_trouble(), when the goal was made.
	var/trouble

/datum/bot_goal/repair_apc/New(obj/machinery/power/apc/A, list/door_plan)
	. = ..()
	target = A
	trouble = bot_apc_trouble(A)
	set_door_plan(door_plan) //goals/repair_damage.dm

/datum/bot_goal/repair_apc/door_reason()
	return "put the APC right"

/datum/bot_goal/repair_apc/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/repair_apc/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/repair_apc/S = new
	S.steps = list()
	if(!(trouble in list("breaker off", "failed", "channels off"))) //those are the ID and the panel's buttons, no tools
		S.steps += new /datum/bot_step/take_tool/crowbar()
		S.steps += new /datum/bot_step/take_tool/screwdriver()
	if(trouble == "smashed")
		S.steps += new /datum/bot_step/take_tool/wirecutters()
	S.steps += new /datum/bot_step/get_apc_supplies()
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/fix_apc()
	return list(S)

/datum/bot_goal/repair_apc/on_success(datum/bot_brain/bot)
	bot.apcs_fixed++
	bot_tally("APCs put right")
	bot_log(bot, "put [target] right ([trouble])")
	if(target && (trouble in list("smashed", "unfinished", "unwired")) && prob(BOT_APC_SAY_PERCENT))
		var/area/room = get_area(target)
		bot_say(bot.owner, pick(":e [room?.name || "That room"]'s APC is back up, power's on.", ":e Rebuilt the APC in [room?.name || "there"]. It's got power again.", ":e [room?.name || "That room"] has power again, APC's rebuilt."))
	if(target)
		LAZYSET(bot.apc_fix_blocked, REF(target), world.time + BOT_UPKEEP_REST)
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/apc_upkeep), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/datum/bot_goal/repair_apc/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.apc_fix_blocked, REF(target), world.time + BOT_UPKEEP_REST)

/datum/bot_strategy/repair_apc/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/datum/bot_step/take_tool/screwdriver
	tool_type = /obj/item/screwdriver

/datum/bot_step/take_tool/wirecutters
	tool_type = /obj/item/wirecutters

/// How many times it's worth going for one kind of thing before it's none to be had: a part wanted three times is fetched three times (a
/// fetch brings one), a stack twice (one stack, and another if that came up short).
/proc/bot_fetch_tries(path, amount)
	return ispath(path, /obj/item/stack) ? 2 : max(1, amount)

/// What fixing this APC takes that isn't in the room: type -> how many (stacks: how much).
/datum/bot_brain/proc/apc_needs(obj/machinery/power/apc/A)
	. = list()
	var/smashed = A.stat & BROKEN
	if((smashed || A.opened == BOT_APC_COVER_REMOVED) && !find_carried_tool(/obj/item/wallframe/apc))
		.[/obj/item/stack/sheet/metal] = 2 //the frame is made from two sheets, "apc frame" in the stack's menu
	if(smashed || A.has_electronics == BOT_APC_ELEC_MISSING)
		.[/obj/item/electronics/apc] = 1 //a smashed APC's board breaks coming out
	if(!A.terminal)
		.[/obj/item/stack/cable_coil] = BOT_APC_CABLE
	if(!A.cell)
		.[/obj/item/stock_parts/cell] = 1

/// Whether it has what fixing needs of this type, or this many of it for a stack.
/datum/bot_brain/proc/apc_has(path, amount)
	if(ispath(path, /obj/item/stack))
		return carried_stack(path, amount)
	return find_carried_tool(path)

/// Everything it takes that isn't in the APC's room, fetched once each before it sets off.
/datum/bot_step/get_apc_supplies
	/// What it has gone for already, and how many times: a part wanted three times is fetched three times.
	var/list/tried
	var/robbed_a_room = FALSE

/datum/bot_step/get_apc_supplies/execute(datum/bot_brain/bot)
	var/obj/machinery/power/apc/A = bot.current_goal?.target
	if(!istype(A) || QDELETED(A))
		return GOAL_STEP_FAIL
	var/list/needs = bot.apc_needs(A)
	for(var/path in needs)
		if(bot.apc_has(path, needs[path]))
			continue
		var/obj/item/wanted = path
		if(LAZYACCESS(tried, path) >= bot_fetch_tries(path, needs[path]))
			// The vendor it walked to was out of cells. There may be a room that can spare one (foundation/spare_cell.dm).
			var/obj/machinery/power/apc/other = (path == /obj/item/stock_parts/cell && !robbed_a_room && bot.find_carried_tool(/obj/item/crowbar)) ? bot.apc_to_take_a_cell_from(A) : null
			robbed_a_room = TRUE
			if(other && bot.suspend_goal_for(new /datum/bot_goal/take_spare_cell(other, A)))
				return GOAL_STEP_PENDING
			bot_log(bot, "none to be had of [initial(wanted.name)] for [A]")
			return GOAL_STEP_FAIL
		LAZYSET(tried, path, LAZYACCESS(tried, path) + 1)
		var/datum/bot_goal/acquire_item_type/get = new
		get.item_type = path
		get.lawful = TRUE
		get.doing = "getting [initial(wanted.name)] for an APC"
		return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/// The heaviest thing it's holding or carrying that isn't a tool: a crowbar or a screwdriver swung at the APC does the APC's own tool act, which
/// takes the blow and does nothing. Any weapon-ish thing at all before a tool.
/datum/bot_brain/proc/apc_smasher()
	RETURN_TYPE(/obj/item)
	var/obj/item/best
	for(var/obj/item/I in owner.GetAllContents())
		if(I.tool_behaviour || I.force <= 0 || istype(I, /obj/item/gun) || istype(I, /obj/item/stack) || istype(I, /obj/item/storage/backpack) || HAS_TRAIT(I, TRAIT_NODROP))
			continue
		if(I.loc == owner && !(I in owner.held_items))
			continue //worn
		if(!best || I.force > best.force)
			best = I
	return best || heaviest_smasher() //goals/crafting.dm: a tool's better than nothing

/// What a player does next at this APC, from what it looks like now: one of a few words, or null when it's right. `pried`: the floor tile's
/// been taken up at its turf, and goes back once the terminal's in.
/datum/bot_brain/proc/apc_next_action(obj/machinery/power/apc/A, pried)
	var/turf/T = get_turf(A)
	if(A.stat & BROKEN)
		if(!A.opened)
			return "smash"
		if(A.cell)
			return "cell out"
		if(A.has_electronics == BOT_APC_ELEC_SECURED)
			return "unscrew board"
		if(A.terminal)
			return T.intact ? "pry floor" : "cut terminal"
		if(A.has_electronics == BOT_APC_ELEC_INSTALLED)
			return "pull board"
		return "new frame"
	if(A.opened == BOT_APC_COVER_REMOVED)
		return "new frame"
	if(A.has_electronics == BOT_APC_ELEC_MISSING)
		return A.opened ? "put board in" : "open"
	if(A.has_electronics == BOT_APC_ELEC_INSTALLED)
		return A.opened ? "secure board" : "open"
	if(!A.terminal)
		if(!A.opened)
			return "open"
		if(T.intact)
			return "pry floor"
		return carried_stack(/obj/item/stack/cable_coil, BOT_APC_CABLE) ? "wire" : "pick up cable"
	if(pried && isfloorturf(T) && !T.intact)
		return "lay tile"
	if(!A.cell)
		return A.opened ? "cell in" : "open"
	var/needs_buttons = A.failure_timer || !A.operating || (A.cell.charge > 0 && (A.equipment == 0 || A.environ == 0))
	if(needs_buttons)
		// The window's the cover's: with the cover up (the hand takes the cell) or the wires bare nobody can work its buttons
		if(A.panel_open)
			return "close the panel"
		if(A.opened)
			return "close"
	if(A.failure_timer)
		return "reboot"
	if(!A.operating)
		if(A.locked)
			return A.opened ? "close" : "unlock"
		return "breaker"
	if(A.cell.charge > 0 && (A.equipment == 0 || A.environ == 0))
		if(A.locked)
			return A.opened ? "close" : "unlock"
		return A.equipment == 0 ? "equipment on" : "environment on"
	if(A.opened)
		return "close"
	if(A.locked || !A.allowed(owner))
		return null
	return "lock"

/// From beside the APC: whatever's next, a click at a time, until it's right. The state is read each time, so it picks up where anybody
/// left off, and a thing that doesn't take is tried a few times and given up.
/datum/bot_step/paced/fix_apc
	max_clicks = 70
	/// Whether the floor tile has been prised up (it goes back once the terminal's in).
	var/pried = FALSE
	/// The last click, to tell one that isn't taking.
	var/last_action
	/// How many times in a row that click has been made.
	var/repeats = 0
	/// The APC's integrity at the last swing: beating a cracked cover off takes as many as it takes, so it's judged by whether the frame gets weaker.
	var/last_integrity = INFINITY

/datum/bot_step/paced/fix_apc/start(datum/bot_brain/bot)
	last_integrity = INFINITY
	pried = FALSE
	last_action = null
	repeats = 0
	var/obj/machinery/power/apc/A = bot.current_goal?.target
	return istype(A) && !QDELETED(A) && bot.owner.Adjacent(A)

/datum/bot_step/paced/fix_apc/do_click(datum/bot_brain/bot)
	var/obj/machinery/power/apc/A = bot.current_goal?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(A) || QDELETED(A) || H.incapacitated() || !H.Adjacent(A))
		return FALSE
	var/action = bot.apc_next_action(A, pried)
	if(!action)
		return FALSE
	// The same thing three times running and the APC no different: it isn't taking (beating the cover off takes as many swings as it takes, so
	// that one's judged by whether the frame's getting any weaker)
	if(action == "smash")
		if(A.obj_integrity >= last_integrity && ++repeats >= 6)
			bot_log(bot, "[A]: the swings aren't doing anything - leaving it")
			last_action = "stuck"
			return FALSE
		last_integrity = A.obj_integrity
		last_action = action
	else if(action == last_action)
		if(++repeats >= 4)
			bot_log(bot, "[A]: [action] isn't taking - leaving it")
			last_action = "stuck"
			return FALSE
	else
		last_action = action
		repeats = 0
	var/turf/T = get_turf(A)
	H.face_atom(A)
	switch(action)
		if("smash")
			// A cracked frame's cover can't be prised (apc.dm crowbar_act()): it's beaten off, as a player does
			var/obj/item/hit = bot.apc_smasher()
			if(!hit)
				return FALSE
			bot.use_item_on(hit, A, TRUE)
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("cell out")
			bot.telemetry_ui_action(A, "take the cell out")
			if(!bot.hand_free_for_pickup())
				if(!bot.put_away(H.get_active_held_item()))
					return FALSE
				bot.hand_beat() //the hand's emptied, and the next click is the cell's
			bot.use_atom(A) //apc.dm attack_hand(): the cell comes out into the hand
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("unscrew board", "secure board", "close the panel")
			var/obj/item/screwdriver/driver = bot.find_carried_tool(/obj/item/screwdriver)
			if(!driver)
				return FALSE
			bot.use_tool_on(driver, A)
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("pry floor")
			var/obj/item/crowbar/bar = bot.find_carried_tool(/obj/item/crowbar)
			if(!bar)
				return FALSE
			bot.use_tool_on(bar, T)
			pried = TRUE
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("cut terminal")
			var/obj/item/wirecutters/cutters = bot.find_carried_tool(/obj/item/wirecutters)
			if(!cutters)
				return FALSE
			bot.use_tool_on(cutters, A) //apc.dm wirecutter_act(): terminal.dismantle(), five seconds, ten lengths of cable on the floor
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("pick up cable")
			var/obj/item/stack/cable_coil/coil = locate() in T
			if(!coil)
				for(var/turf/next_to in H.loc.contents + get_adjacent_open_turfs(T))
					coil = locate() in next_to
					if(coil)
						break
			if(!coil || !bot.try_pickup_target(coil, TRUE))
				return FALSE
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("pull board")
			var/obj/item/crowbar/bar = bot.find_carried_tool(/obj/item/crowbar)
			if(!bar)
				return FALSE
			bot.use_tool_on(bar, A) //crowbar_act(): five seconds; a smashed one's board breaks
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("new frame")
			var/obj/item/wallframe/apc/frame = bot.find_carried_tool(/obj/item/wallframe/apc)
			if(!frame)
				if(!bot.make_from_stack(/obj/item/stack/sheet/metal, /obj/item/wallframe/apc)) //crafting.dm: "apc frame", two sheets
					return FALSE
				wait_for = BOT_CLICK_WAIT
				return TRUE
			bot.use_item_on(frame, A) //apc.dm attackby(): a new frame in, five seconds
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("put board in")
			var/obj/item/electronics/apc/board = bot.find_carried_tool(/obj/item/electronics/apc)
			if(!board)
				return FALSE
			bot.use_item_on(board, A)
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("wire")
			var/obj/item/stack/cable_coil/coil = bot.carried_stack(/obj/item/stack/cable_coil, BOT_APC_CABLE)
			if(!coil)
				return FALSE
			bot.use_item_on(coil, A) //two seconds, and the terminal's made and joined to the cable under it
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("lay tile")
			var/obj/item/stack/tile/tile = bot.find_carried_tool(/obj/item/stack/tile)
			if(!tile)
				tile = locate() in T
				if(!tile)
					pried = FALSE //no tile to be had: plating's a floor too
					return TRUE
				if(!bot.try_pickup_target(tile, TRUE))
					pried = FALSE
				return TRUE
			bot.use_tool_on(tile, T)
			pried = FALSE
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("cell in")
			var/obj/item/stock_parts/cell/cell = bot.find_carried_tool(/obj/item/stock_parts/cell)
			if(!cell)
				return FALSE
			bot.use_item_on(cell, A)
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("open")
			if(A.panel_open)
				var/obj/item/screwdriver/driver = bot.find_carried_tool(/obj/item/screwdriver)
				if(!driver)
					return FALSE
				bot.use_tool_on(driver, A) //the wires covered up: the cover won't lift over them
				wait_for = BOT_CLICK_WAIT
				return TRUE
			if(A.coverlocked && !(A.stat & MAINT))
				if(A.locked)
					bot.human_pause(A)
					if(QDELETED(A) || !H.Adjacent(A))
						return FALSE
					usr = H
					bot.telemetry_ui_action(A, "swipe ID")
					A.togglelock(H)
				else
					bot.press_button(A, "cover") //the panel's cover lock button
				return TRUE
			var/obj/item/crowbar/bar = bot.find_carried_tool(/obj/item/crowbar)
			if(!bar)
				return FALSE
			bot.use_tool_on(bar, A)
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("close")
			var/obj/item/crowbar/bar = bot.find_carried_tool(/obj/item/crowbar)
			if(!bar)
				return FALSE
			bot.use_tool_on(bar, A)
			wait_for = BOT_CLICK_WAIT
			return TRUE
		if("unlock", "lock")
			bot.human_pause(A)
			if(QDELETED(A) || !H.Adjacent(A))
				return FALSE
			usr = H
			bot.telemetry_ui_action(A, "swipe ID")
			A.togglelock(H)
			return TRUE
		if("breaker", "reboot")
			bot.press_button(A, action) //the panel's own buttons (apc.dm ui_act())
			return TRUE
		if("equipment on")
			bot.press_button(A, "channel", list("eqp" = "3")) //Equipment to Auto (on): apc.dm ui_act() "channel"
			return TRUE
		if("environment on")
			bot.press_button(A, "channel", list("env" = "3"))
			return TRUE
	return FALSE

/datum/bot_step/paced/fix_apc/finish(datum/bot_brain/bot)
	var/obj/machinery/power/apc/A = bot.current_goal?.target
	if(!istype(A) || QDELETED(A))
		return GOAL_STEP_FAIL
	// Never left open: a cover off is a cell anybody can walk off with
	if(A.opened && A.opened != BOT_APC_COVER_REMOVED && bot.owner.Adjacent(A) && !(A.stat & BROKEN) && A.has_electronics == BOT_APC_ELEC_SECURED)
		var/obj/item/crowbar/bar = bot.find_carried_tool(/obj/item/crowbar)
		if(bar)
			bot.use_tool_on(bar, A)
	return !bot_apc_trouble(A) && !A.opened ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Rebuilding what a bomb took: machine frames, computer frames, broken consoles
// ---------------------------------------------------------------------------------------------
// A machine that's destroyed leaves a wired frame with its circuit board and its parts on the floor round it (machinery deconstruct():
// spawn_frame()); a computer leaves a computer frame with its board inside, and a smashed one (stat BROKEN) can be taken apart with a
// screwdriver into the same. The game's own steps, which this reads off the frame as a player does (constructable_frame.dm,
// computer/buildandrepair.dm), so one engine puts back any of the ~140 machines and ~90 consoles on the station:
//   machine frame   cable, (the frame wrenched down if the board says so), the board in, each part the board asks for put in by hand
//                   (the frame's own list of what's still wanted), a screwdriver.
//   computer frame  wrenched down, the board in, screwed, five cable, two sheets of glass, a screwdriver.
//   broken console  a screwdriver takes the monitor apart, then as a computer frame.
// Parts lying about are picked up and put in; what's missing is fetched like anything else (lockers, vendors, the floor).

/// REF -> list("since", "notice"): when the engineers first heard of a wreck, and how long before they get round to hearing
GLOBAL_LIST_EMPTY(bot_wreck_alarms)

#define BOT_WRECK_NOTICE_MIN (1 MINUTES)
#define BOT_WRECK_NOTICE_MAX (3 MINUTES)
/// Cable a frame wants (constructable_frame.dm, computer/buildandrepair.dm)
#define BOT_FRAME_CABLE 5
/// Glass a computer's screen takes
#define BOT_SCREEN_GLASS 2

/// Machines that are BROKEN of their own accord or by their own rules (an SMES with no terminal beside it), and taking them apart mends nothing.
GLOBAL_LIST_INIT(bot_not_taken_apart, typecacheof(list(/obj/machinery/power/smes, /obj/machinery/power/supermatter_crystal, /obj/machinery/power/emitter, /obj/machinery/gravity_generator)))

/// turf -> the machine type an engineer's put together there: one that's BROKEN again isn't taken apart a second time
GLOBAL_LIST_EMPTY(bot_rebuilt_sites)

/// Frames and consoles that can be rebuilt.
GLOBAL_LIST_INIT(bot_rebuildable_types, typecacheof(list(/obj/structure/frame/machine, /obj/structure/frame/computer)))

/// The circuit board that goes in a frame lying on a tile: the one inside it, or one on the floor with it.
/proc/bot_board_for_frame(obj/structure/frame/F)
	if(F.circuit)
		return F.circuit
	var/turf/T = get_turf(F)
	if(!T)
		return null
	var/board_type = istype(F, /obj/structure/frame/computer) ? /obj/item/circuitboard/computer : /obj/item/circuitboard/machine
	for(var/obj/item/circuitboard/board in T)
		if(istype(board, board_type) && board.build_path)
			return board
	return null

/// What a machine standing there is rebuilt as: what its board builds. A vending machine of one of the brands (Space Cola, Pwr Game: the bar's
/// cola/random and snack/random come up as one) has a board that builds the kind's base machine, so it's put back as that, and a job that waited
/// for the brand to stand there again never saw it done: "failed (target: the Space Cola Vendor @ nonexistent location)", the machine in
/// one piece on the floor behind it (fin1205c: five of the 13 rebuild_machine give-ups).
/proc/bot_rebuilds_as(obj/machinery/M)
	var/obj/item/circuitboard/B = M.circuit
	if(istype(B) && ispath(B.build_path) && ispath(M.type, B.build_path))
		return B.build_path
	return M.type

/// What a frame or a broken console would come to when it's put back, or null if there's nothing to rebuild it from: a path to a machine.
/proc/bot_rebuild_result(atom/A)
	if(QDELETED(A))
		return null
	var/obj/machinery/computer/C = A
	if(istype(C))
		return (C.stat & BROKEN) && C.circuit && !(C.flags_1 & NODECONSTRUCT_1) ? bot_rebuilds_as(C) : null
	var/obj/machinery/M = A
	if(istype(M)) //a machine that's cracked and still stands: taken apart with a screwdriver and a crowbar, and put together again
		if(!(M.stat & BROKEN) || (M.flags_1 & NODECONSTRUCT_1) || !length(M.component_parts) || GLOB.bot_rebuilt_sites[get_turf(M)] == M.type)
			return null
		return is_type_in_typecache(M, GLOB.bot_not_taken_apart) ? null : bot_rebuilds_as(M)
	var/obj/structure/frame/F = A
	if(!istype(F) || (F.flags_1 & NODECONSTRUCT_1))
		return null
	if(istype(F, /obj/structure/frame/machine))
		var/obj/structure/frame/machine/MF = F
		if(MF.state < 1)
			return null
	var/obj/item/circuitboard/board = bot_board_for_frame(F)
	return board?.build_path

/// Whether it's somewhere engineers are meant to be putting machines back: the station's own rooms, not a shuttle or a ruin.
/proc/bot_rebuild_place_ok(atom/A)
	var/area/where = get_area(A)
	if(!where || istype(where, /area/shuttle) || istype(where, /area/space) || istype(where, /area/ruin) || istype(where, /area/awaymission))
		return FALSE
	return TRUE

/// The parts on or around a tile of a kind: items lying within a step of it that are one (or a subtype), in a list.
/proc/bot_loose_parts(turf/T, path)
	. = list()
	for(var/obj/item/I in range(1, T))
		if(istype(I, path) && isturf(I.loc))
			. += I

/// How many of a part type are lying within a step of a tile, or on this bot (stacks by their amount).
/datum/bot_brain/proc/parts_at_hand(turf/T, path)
	. = 0
	var/list/found = bot_loose_parts(T, path)
	// Only what it can take out and put in (find_carried_tool()). The power cell inside a tablet computer counted as the one a soda dispenser
	// wants. The engineer put the rest in, had no cell to put in and gave the job up, four times (Bot Shift night4 run2, Jean Kovac).
	for(var/obj/item/I in owner)
		if(istype(I, path))
			found += I
	for(var/obj/item/storage/S in owner)
		for(var/obj/item/I in S)
			if(istype(I, path))
				found += I
	for(var/obj/item/I as anything in found)
		var/obj/item/stack/S = I
		. += istype(S) ? S.get_amount() : 1

/// What fixing this takes that isn't already lying at the site or on the bot: path -> how many.
/datum/bot_brain/proc/machine_needs(turf/site)
	. = list()
	var/obj/machinery/computer/broken = locate() in site
	var/obj/structure/frame/computer/CF = locate() in site
	var/obj/structure/frame/machine/MF = locate() in site
	if(istype(broken) && (broken.stat & BROKEN) && broken.circuit)
		if(parts_at_hand(site, /obj/item/stack/sheet/glass) < BOT_SCREEN_GLASS)
			.[/obj/item/stack/sheet/glass] = BOT_SCREEN_GLASS //a smashed one lost its glass
		return
	if(CF)
		var/obj/item/circuitboard/board = bot_board_for_frame(CF)
		if(!board)
			return
		if(CF.state <= 2 && parts_at_hand(site, /obj/item/stack/cable_coil) < BOT_FRAME_CABLE)
			.[/obj/item/stack/cable_coil] = BOT_FRAME_CABLE
		if(CF.state <= 3 && parts_at_hand(site, /obj/item/stack/sheet/glass) < BOT_SCREEN_GLASS)
			.[/obj/item/stack/sheet/glass] = BOT_SCREEN_GLASS
		return
	if(MF)
		var/obj/item/circuitboard/machine/board = bot_board_for_frame(MF)
		if(!board)
			return
		if(MF.state <= 1 && parts_at_hand(site, /obj/item/stack/cable_coil) < BOT_FRAME_CABLE)
			.[/obj/item/stack/cable_coil] = BOT_FRAME_CABLE
		var/list/wanted = MF.state == 3 ? MF.req_components : board.req_components
		for(var/path in wanted)
			var/amount = wanted[path]
			if(amount <= 0)
				continue
			var/have = parts_at_hand(site, path)
			if(have < amount)
				.[path] = amount - have

/datum/bot_brain
	/// REF -> world.time before which a wreck isn't tried again
	var/list/machine_blocked
	var/machines_rebuilt = 0

/// The nearest wreck an engineer has heard of or can see that it can do something about and get to.
/datum/bot_brain/proc/find_wreck_to_rebuild()
	repair_door_plan = null
	var/list/found = list()
	var/list/in_sight = view(BOT_UPKEEP_SIGHT, owner)
	var/list/candidates = list()
	for(var/path in list(/obj/structure/frame/machine, /obj/structure/frame/computer, /obj/machinery/computer))
		candidates += bot_instances_of(path)
	for(var/obj/machinery/M as anything in GLOB.machines) //the cracked ones that still stand
		if(M.stat & BROKEN)
			candidates |= M
	for(var/atom/A as anything in candidates)
		if(QDELETED(A) || A.z != owner.z || !(gym_run || is_station_level(A.z)) || !isturf(A.loc))
			continue
		if(!bot_rebuild_result(A))
			continue
		if(gym_run && get_area(A) != get_area(owner))
			continue
		var/key = REF(A)
		if(LAZYACCESS(machine_blocked, key) > world.time || taken_by_another(A) || !bot_rebuild_place_ok(A))
			continue
		var/list/info = GLOB.bot_wreck_alarms[key]
		if(!info)
			info = list("since" = world.time, "notice" = rand(BOT_WRECK_NOTICE_MIN, BOT_WRECK_NOTICE_MAX))
			GLOB.bot_wreck_alarms[key] = info
		if(world.time < info["since"] + info["notice"] && !(A in in_sight))
			continue
		if(in_bad_air(A) && !is_eva_ready())
			continue
		found[A] = get_dist(owner, A)
	if(!length(found))
		return null
	var/tries = 0
	for(var/atom/A as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(A))
			return A
		repair_door_plan = repair_doorstep(get_turf(A))
		if(repair_door_plan)
			return A
		LAZYSET(machine_blocked, REF(A), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest frame, cracked machine or broken console it can rebuild.
/datum/bot_duty/rebuild_machines
	name = "putting a wrecked machine back"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	interval_min = 300
	interval_max = 900
	priority = 2

/datum/bot_duty/rebuild_machines/try_start(datum/bot_brain/bot)
	var/atom/A = bot.find_wreck_to_rebuild()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return A ? bot.assign_goal(new /datum/bot_goal/rebuild_machine(A, plan)) : FALSE

/// The goal: a machine put together again from its frame, board and parts, a click at a time.
/datum/bot_goal/rebuild_machine
	lawful = TRUE
	exclusive = TRUE
	doing = "putting a wrecked machine back"
	var/turf/site
	/// The type it comes to when it's built.
	var/result_type
	/// Its name, for what it says.
	var/result_name
	/// It was a machine standing there cracked, which has to be taken apart first; the new one must come out sound
	var/stood_broken = FALSE
	/// A part it wants that's nowhere to be had (get_machine_parts): the wreck's left longer
	var/missing_part

/datum/bot_goal/rebuild_machine/New(atom/A, list/door_plan)
	. = ..()
	target = A
	site = get_turf(A)
	var/obj/machinery/M = A
	stood_broken = istype(M) && (M.stat & BROKEN)
	result_type = bot_rebuild_result(A)
	var/atom/what = result_type
	result_name = what ? initial(what.name) : "machine"
	set_door_plan(door_plan)

/datum/bot_goal/rebuild_machine/door_reason()
	return "put the [result_name] back"

/datum/bot_goal/rebuild_machine/resolve_target(datum/bot_brain/bot)
	// What's on the tile now: the frame the console fell apart into is the same job
	if(QDELETED(target))
		target = (locate(/obj/structure/frame) in site) || (locate(/obj/machinery) in site)
		if(QDELETED(target))
			target = null

/datum/bot_goal/rebuild_machine/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/rebuild_machine/S = new
	S.steps = list(new /datum/bot_step/take_tool/screwdriver(), new /datum/bot_step/take_tool/wrench(), new /datum/bot_step/take_tool/crowbar(), new /datum/bot_step/get_machine_parts())
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/rebuild_machine()
	return list(S)

/datum/bot_goal/rebuild_machine/on_success(datum/bot_brain/bot)
	bot.machines_rebuilt++
	bot_tally("machines rebuilt")
	GLOB.bot_rebuilt_sites[site] = result_type
	bot_log(bot, "put the [result_name] back at [bot_coord(site)]")
	if(target)
		LAZYSET(bot.machine_blocked, REF(target), world.time + BOT_UPKEEP_REST)
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/rebuild_machines), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/datum/bot_goal/rebuild_machine/on_give_up(datum/bot_brain/bot)
	if(stood_broken)
		GLOB.bot_rebuilt_sites[site] = result_type //a cracked one that wouldn't come apart: not tried again
	if(target)
		// A part that isn't to be had anywhere doesn't turn up in three minutes: an atmos tech took the same frame up and dropped it in
		// the same instant every three minutes for a quarter of an hour (Bot Shift fixes_after_1202 run1, Harper Nwosu). Ten, then.
		LAZYSET(bot.machine_blocked, REF(target), world.time + (missing_part ? BOT_UPKEEP_NO_PART_REST : BOT_UPKEEP_REST))

/datum/bot_strategy/rebuild_machine/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/datum/bot_step/take_tool/wrench
	tool_type = /obj/item/wrench

/// What it takes that isn't at the site: fetched once each. Nothing to be had is the end of it for a while.
/datum/bot_step/get_machine_parts
	/// What it has gone for already, and how many times (bot_fetch_tries()).
	var/list/tried

/datum/bot_step/get_machine_parts/execute(datum/bot_brain/bot)
	var/datum/bot_goal/rebuild_machine/G = bot.current_goal
	if(!istype(G) || !G.site)
		return GOAL_STEP_FAIL
	var/list/needs = bot.machine_needs(G.site)
	for(var/path in needs)
		var/obj/item/wanted = path
		if(LAZYACCESS(tried, path) >= bot_fetch_tries(path, needs[path]))
			bot_log(bot, "none to be had of [initial(wanted.name)] for the [G.result_name]")
			return GOAL_STEP_FAIL
		LAZYSET(tried, path, LAZYACCESS(tried, path) + 1)
		var/datum/bot_goal/acquire_item_type/away_from/get = new
		get.item_type = path
		get.lawful = TRUE
		get.avoid = G.site
		get.doing = "getting [initial(wanted.name)] for the [G.result_name]"
		if(bot.suspend_goal_for(get))
			return GOAL_STEP_PENDING
		G.missing_part = path
		bot_log(bot, "no [initial(wanted.name)] to be had for the [G.result_name] at [bot_coord(G.site)]: leaving it a while")
		return GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/// A fetch that doesn't take the parts of the wreck it's for (a bin from the frame's own pile is a bin short there)
/datum/bot_goal/acquire_item_type/away_from
	/// Where the wreck is: parts lying beside it are left for it.
	var/turf/avoid

/// Not a part lying beside the wreck it's for: that's one the wreck itself wants.
/datum/bot_goal/acquire_item_type/away_from/will_do(obj/item/I)
	if(avoid && isturf(I.loc) && get_dist(I, avoid) <= 1)
		return FALSE
	return ..()

/// Whether the machine's there at the site: a console with its screen smashed isn't (that's what's being fixed), but a machine that
/// comes up BROKEN of its own accord (an SMES with no terminal beside it) is built, and the rest is somebody else's job.
/proc/bot_machine_built(turf/site, result_type, strict = FALSE)
	var/obj/machinery/M = locate(result_type) in site
	return M && !QDELETED(M) && (!(strict || istype(M, /obj/machinery/computer)) || !(M.stat & BROKEN))

/// The next thing that wants doing at this site, from what's there: list(action, thing to use it on, what with), or null when it's built.
/datum/bot_brain/proc/machine_next_action(turf/site, result_type, stood_broken = FALSE)
	if(bot_machine_built(site, result_type, stood_broken))
		return null
	var/obj/machinery/standing = locate(result_type) in site
	if(stood_broken && standing && !istype(standing, /obj/machinery/computer) && (standing.stat & BROKEN))
		// Cracked and still standing: the panel unscrewed, then the crowbar (machinery default_deconstruction_crowbar()): it comes apart into
		// its frame, board and parts, which are put together again
		return list(standing.panel_open ? "take it apart" : "open the panel", standing, standing.panel_open ? /obj/item/crowbar : /obj/item/screwdriver)
	var/obj/machinery/computer/broken = locate() in site
	if(broken && (broken.stat & BROKEN) && broken.circuit)
		return list("take the monitor apart", broken, /obj/item/screwdriver)
	var/obj/structure/frame/computer/CF = locate() in site
	if(CF)
		switch(CF.state)
			if(0)
				return list("wrench down", CF, /obj/item/wrench)
			if(1)
				if(!CF.circuit)
					return board_to_fit(CF, /obj/item/circuitboard/computer, result_type)
				return list("screw the board in", CF, /obj/item/screwdriver)
			if(2)
				return list("wire", CF, /obj/item/stack/cable_coil)
			if(3)
				return list("glass", CF, /obj/item/stack/sheet/glass)
			if(4)
				return list("connect the monitor", CF, /obj/item/screwdriver)
		return null
	var/obj/structure/frame/machine/MF = locate() in site
	if(MF)
		switch(MF.state)
			if(1)
				return list("wire", MF, /obj/item/stack/cable_coil)
			if(2)
				var/list/fit = board_to_fit(MF, /obj/item/circuitboard/machine, result_type)
				var/obj/item/circuitboard/machine/board = fit?[3] || bot_board_for_frame(MF)
				if(!board)
					return null
				if(board.needs_anchored && !MF.anchored)
					return list("wrench down", MF, /obj/item/wrench)
				return fit
			if(3)
				for(var/path in MF.req_components)
					if(MF.req_components[path] > 0)
						var/list/loose = bot_loose_parts(site, path)
						var/obj/item/part = find_carried_tool(path) || (length(loose) ? loose[1] : null) //what's in hand first: a bot holding one and going for another off the floor swapped the two for ever when its hands were full (bm5_after_1 run10, 430 pickups of one empty high-capacity cell)
						return part ? list("put part in", MF, part) : null
				return list("screw it shut", MF, /obj/item/screwdriver)
	return null

/// The board for a frame: in hand if it's picked it up, else lying at the site (to be taken up first).
/datum/bot_brain/proc/board_to_fit(obj/structure/frame/F, board_type, result_type)
	var/obj/item/circuitboard/board = find_carried_tool(board_type)
	// Only if it's this machine's: a bot that picked up another's board on the way builds the wrong thing
	if(board && board.build_path && (ispath(board.build_path, result_type) || ispath(result_type, board.build_path)))
		return list("put board in", F, board)
	board = bot_board_for_frame(F)
	return board ? list("take board", board, null) : null

/// From beside the wreck: whatever it needs next, a click at a time, until the machine's back.
/datum/bot_step/paced/rebuild_machine
	max_clicks = 80
	/// The last click, to tell one that isn't taking.
	var/last_action
	/// How many times in a row it was made.
	var/repeats = 0

/datum/bot_step/paced/rebuild_machine/start(datum/bot_brain/bot)
	last_action = null
	repeats = 0
	var/datum/bot_goal/rebuild_machine/G = bot.current_goal
	return istype(G) && G.site && get_dist(bot.owner, G.site) <= 2

/datum/bot_step/paced/rebuild_machine/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/rebuild_machine/G = bot.current_goal
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(G) || H.incapacitated())
		return FALSE
	var/list/next = bot.machine_next_action(G.site, G.result_type, G.stood_broken)
	if(!next)
		return FALSE
	var/action = next[1]
	var/atom/on = next[2]
	var/with = next[3]
	if(QDELETED(on))
		return FALSE
	var/key = "[action] [REF(on)] [with ? (ispath(with) ? "[with]" : REF(with)) : ""]"
	if(key == last_action)
		if(++repeats >= 4)
			bot_log(bot, "[G.result_name]: [action] isn't taking - leaving it")
			last_action = "stuck"
			return FALSE
	else
		last_action = key
		repeats = 0
	if(action == "take board")
		var/got = reach(bot, on)
		if(got != 1)
			return got == 0
		if(!bot.try_pickup_target(on, TRUE))
			return FALSE
		wait_for = BOT_CLICK_WAIT
		return TRUE
	var/obj/item/tool
	if(istype(with, /obj/item))
		tool = with
		if(isturf(tool.loc))
			var/got = reach(bot, tool)
			if(got != 1)
				return got == 0
			if(!bot.try_pickup_target(tool, TRUE))
				return FALSE
			wait_for = BOT_CLICK_WAIT
			return TRUE
	else
		switch(action)
			if("take the monitor apart", "screw the board in", "connect the monitor", "screw it shut", "open the panel")
				tool = bot.find_carried_tool(/obj/item/screwdriver)
			if("take it apart")
				tool = bot.find_carried_tool(/obj/item/crowbar)
			if("wrench down")
				tool = bot.find_carried_tool(/obj/item/wrench)
			if("wire")
				tool = bot.carried_stack(/obj/item/stack/cable_coil, BOT_FRAME_CABLE)
				if(!tool)
					tool = bot_pick_up_stack(bot, G.site, /obj/item/stack/cable_coil, BOT_FRAME_CABLE)
			if("glass")
				tool = bot.carried_stack(/obj/item/stack/sheet/glass, BOT_SCREEN_GLASS)
				if(!tool)
					tool = bot_pick_up_stack(bot, G.site, /obj/item/stack/sheet/glass, BOT_SCREEN_GLASS)
			else
				tool = bot.find_carried_tool(with)
	if(!tool)
		return FALSE
	var/got = reach(bot, on)
	if(got != 1)
		return got == 0
	H.face_atom(on)
	wait_for = BOT_CLICK_WAIT
	bot.use_item_on(tool, on)
	return TRUE

/// 1 if it's within reach of the thing, 0 if it took a step towards it (the click's a step), -1 if it can't get any nearer.
/datum/bot_step/paced/rebuild_machine/proc/reach(datum/bot_brain/bot, atom/A)
	var/mob/living/carbon/human/H = bot.owner
	if(H.Adjacent(A))
		return 1
	var/turf/towards = get_step_towards(H, get_turf(A))
	if(!towards || !step_to(H, towards))
		return -1
	wait_for = 4
	return 0

/// A stack of this type with at least this much, lying at the site, taken up. Null if there isn't one.
/proc/bot_pick_up_stack(datum/bot_brain/bot, turf/site, path, amount)
	for(var/obj/item/stack/S as anything in bot_loose_parts(site, path))
		if(S.get_amount() >= amount && bot.try_pickup_target(S, TRUE))
			return S
	return null

/datum/bot_step/paced/rebuild_machine/finish(datum/bot_brain/bot)
	var/datum/bot_goal/rebuild_machine/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	return bot_machine_built(G.site, G.result_type, G.stood_broken) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Pipes a bomb took
// ---------------------------------------------------------------------------------------------
// A pipe, a vent, a pump or a valve that's destroyed (or unwrenched) leaves its fitting on the floor as an /obj/item/pipe, and the line's
// open at that tile. The player's way is a wrench on the fitting, which builds it back facing as it lay, if it joins the lines beside it
// (pipe/construction.dm wrench_act()). Nothing did that, so a distribution loop with a hole in it stayed open for the rest of the round,
// leaking into the room and starving the ones beyond. The Atmospheric Technicians, and the engineers when there are no technicians, go
// for any fitting lying where it would join a line, one wrench at a time.

/// How many of this fitting's open ends meet a line already laid (a pipe or device beside it that opens back towards it, on its layer).
/// 0 for one lying where nothing would take it.
/proc/bot_pipe_joins(obj/item/pipe/P)
	var/turf/T = P.loc
	if(!isturf(T) || !P.pipe_type)
		return 0
	var/open_ends = SSair.get_init_dirs(P.pipe_type, P.fixed_dir())
	. = 0
	for(var/direction in GLOB.cardinals)
		if(!(open_ends & direction))
			continue
		for(var/obj/machinery/atmospherics/M in get_step(T, direction))
			if(M.piping_layer != P.piping_layer && !(M.pipe_flags & PIPING_ALL_LAYER))
				continue
			if(M.GetInitDirections() & turn(direction, 180))
				.++
				break

/// Whether the wrench would take it where it lies: nothing hogging the tile, no line of the sort there already.
/proc/bot_pipe_takes(obj/item/pipe/P)
	var/turf/T = P.loc
	if(!isturf(T) || !P.pipe_type)
		return FALSE
	var/obj/machinery/atmospherics/fakeA = P.pipe_type
	var/flags = initial(fakeA.pipe_flags)
	for(var/obj/machinery/atmospherics/M in T)
		if(M.pipe_flags & flags & PIPING_ONE_PER_TURF)
			return FALSE
		if(M.piping_layer != P.piping_layer && !((M.pipe_flags | flags) & PIPING_ALL_LAYER))
			continue
		if(M.GetInitDirections() & SSair.get_init_dirs(P.pipe_type, P.fixed_dir()))
			return FALSE
	return TRUE

/datum/bot_brain
	var/pipes_put_back = 0

/// The fitting this bot knows of lying where it'd join a line that's open, that it can get to.
/datum/bot_brain/proc/find_pipe_to_fit()
	repair_door_plan = null
	var/list/found = list() //fitting -> how far, less how well it fits
	var/list/in_sight = view(BOT_UPKEEP_SIGHT, owner)
	for(var/obj/item/pipe/P as anything in bot_instances_of(/obj/item/pipe))
		if(QDELETED(P) || !isturf(P.loc) || P.z != owner.z || !(gym_run || is_station_level(P.z)) || !P.pipe_type)
			continue
		if(gym_run && get_area(P) != get_area(owner))
			continue
		var/key = REF(P)
		if(LAZYACCESS(machine_blocked, key) > world.time || taken_by_another(P) || !bot_rebuild_place_ok(P))
			continue
		var/joins = bot_pipe_joins(P)
		if(!joins || !bot_pipe_takes(P))
			continue
		var/list/info = GLOB.bot_wreck_alarms[key]
		if(!info)
			info = list("since" = world.time, "notice" = rand(BOT_WRECK_NOTICE_MIN, BOT_WRECK_NOTICE_MAX))
			GLOB.bot_wreck_alarms[key] = info
		if(world.time < info["since"] + info["notice"] && !(P in in_sight))
			continue
		if(info["stuck_until"] > world.time)
			continue //an engineer walked up to it and couldn't get at it: it's the same walk for this one
		if(in_bad_air(P) && !is_eva_ready())
			continue
		found[P] = get_dist(owner, P) - joins * 3 //one that closes a gap at both ends first
	if(!length(found))
		return null
	var/tries = 0
	for(var/obj/item/pipe/P as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(P))
			return P
		repair_door_plan = repair_doorstep(get_turf(P))
		if(repair_door_plan)
			return P
		LAZYSET(machine_blocked, REF(P), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest loose fitting that would join a line that's open.
/datum/bot_duty/fit_pipes
	name = "putting the pipes back"
	jobs = list("Atmospheric Technician", "Station Engineer", "Chief Engineer")
	interval_min = 300
	interval_max = 900
	priority = 3

/datum/bot_duty/fit_pipes/try_start(datum/bot_brain/bot)
	var/obj/item/pipe/P = bot.find_pipe_to_fit()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return P ? bot.assign_goal(new /datum/bot_goal/fit_pipe(P, plan)) : FALSE

/// The goal: a wrench on the fitting, from beside it.
/datum/bot_goal/fit_pipe
	lawful = TRUE
	exclusive = TRUE
	doing = "putting a pipe back"
	var/turf/site
	/// What it builds (the fitting's pipe type), to check it took.
	var/pipe_type

/datum/bot_goal/fit_pipe/New(obj/item/pipe/P, list/door_plan)
	. = ..()
	target = P
	site = get_turf(P)
	pipe_type = P.pipe_type
	set_door_plan(door_plan)

/datum/bot_goal/fit_pipe/door_reason()
	return "put a pipe back"

/datum/bot_goal/fit_pipe/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target) || !isturf(target.loc))
		target = null

/datum/bot_goal/fit_pipe/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fit_pipe/S = new
	S.steps = list(new /datum/bot_step/take_tool/wrench())
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/wrench_pipe()
	return list(S)

/datum/bot_goal/fit_pipe/on_success(datum/bot_brain/bot)
	bot.pipes_put_back++
	bot_tally("pipes put back")
	bot_log(bot, "put the pipe back at [bot_coord(site)]")
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/fit_pipes), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/// A fitting somebody gave up on: nobody goes for it again for a while, a longer while each time (3, 6, 12, then 24 minutes). In fin1205c run10 two
/// engineers took turns walking the length of the station to the same two fittings lying beyond a blown-off airlock assembly, once every
/// three minutes each, for the rest of the round: each one's own rest was the flat three minutes and the other's didn't count.
/proc/bot_pipe_note_stuck(obj/item/pipe/P)
	var/list/info = GLOB.bot_wreck_alarms[REF(P)]
	if(!info)
		return
	var/fails = min(info["fails"] + 1, 4)
	info["fails"] = fails
	info["stuck_until"] = world.time + BOT_UPKEEP_REST * (2 ** (fails - 1))

/datum/bot_goal/fit_pipe/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.machine_blocked, REF(target), world.time + BOT_UPKEEP_REST)
		bot_pipe_note_stuck(target)

/datum/bot_strategy/fit_pipe/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// A wrench on the fitting, from beside it.
/datum/bot_step/paced/wrench_pipe
	max_clicks = 4

/datum/bot_step/paced/wrench_pipe/start(datum/bot_brain/bot)
	var/obj/item/pipe/P = bot.current_goal?.target
	return istype(P) && !QDELETED(P) && bot.owner.Adjacent(P)

/datum/bot_step/paced/wrench_pipe/do_click(datum/bot_brain/bot)
	var/obj/item/pipe/P = bot.current_goal?.target
	if(!istype(P) || QDELETED(P) || !isturf(P.loc) || !bot.owner.Adjacent(P))
		return FALSE
	var/obj/item/wrench/wrench = bot.find_carried_tool(/obj/item/wrench)
	if(!wrench)
		return FALSE
	bot.use_tool_on(wrench, P) //pipe/construction.dm wrench_act(): the line's built where it lay, facing as it did
	wait_for = BOT_CLICK_WAIT
	return FALSE

/datum/bot_step/paced/wrench_pipe/finish(datum/bot_brain/bot)
	var/datum/bot_goal/fit_pipe/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	var/obj/item/pipe/P = G.target
	if(!QDELETED(P) && isturf(P.loc))
		return GOAL_STEP_FAIL //still lying there: it wouldn't take
	for(var/obj/machinery/atmospherics/M in G.site)
		if(istype(M, G.pipe_type))
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Floors a bomb took
// ---------------------------------------------------------------------------------------------
// A blast scorches and cracks tiles, and blows others clean off to the plating. Nobody put a floor back, so a bombed hallway stayed a patchwork
// of bare plating for the round. Each tile that's scorched, cracked or taken up to plating in a room (not maintenance, which is plating
// anyway) goes on a list as it happens, and an engineer takes the nearest, the player's way (floor.dm, plating.dm): a crowbar prises a
// damaged tile off (floor/remove_tile(): the broken plating, no tile), a lit welder smooths damaged plating, and a floor tile from the stack
// goes on the clean plating.

/// turf -> list("tile" = what was on it, "since", "notice")
GLOBAL_LIST_EMPTY(bot_bad_floors)

/// Bad floors the engineers keep track of at most
#define BOT_BAD_FLOORS_MAX 400

/// A tile that's just been scorched, cracked, or taken off.
/proc/bot_note_bad_floor(turf/T, tile_type)
	if(!istype(T, /turf/open/floor) || !length(GLOB.bot_brains) || !SSticker.HasRoundStarted())
		return
	var/area/where = get_area(T)
	if(!is_station_level(T.z) && !istype(where, /area/bot_gym))
		return
	if(!bot_rebuild_place_ok(T) || istype(where, /area/maintenance) || istype(where, /area/solar) || istype(where, /area/mine) || istype(where, /area/lavaland) || istype(where, /area/construction))
		return
	if(GLOB.bot_bad_floors[T] || (locate(/obj/machinery/power/apc) in T) || (locate(/obj/machinery/power/terminal) in T))
		return //(a tile prised up at an APC's terminal goes back down when the cable's in: the APC engineer's own)
	if(length(GLOB.bot_bad_floors) >= BOT_BAD_FLOORS_MAX)
		GLOB.bot_bad_floors.Cut(1, 2) //a whole deck blown out: the oldest are let go, they'll be seen when somebody walks by
	GLOB.bot_bad_floors[T] = list("tile" = tile_type, "since" = world.time, "notice" = rand(BOT_WRECK_NOTICE_MIN, BOT_WRECK_NOTICE_MAX))

/// A tile that breaks: written down as a floor to put back (bot_note_bad_floor()).
/turf/open/floor/break_tile()
	var/was_broken = broken
	var/was_tile = floor_tile
	. = ..()
	if(!was_broken && broken)
		bot_note_bad_floor(src, was_tile)

/turf/open/floor/burn_tile()
	var/was_damaged = broken || burnt
	var/was_tile = floor_tile
	. = ..()
	if(!was_damaged && burnt)
		bot_note_bad_floor(src, was_tile)

/// A tile taken to its plating: written down likewise, if it had a tile.
/turf/open/floor/make_plating()
	var/was_tile = floor_tile
	var/turf/was_here = src //the turf's replaced under this proc: what's left of src is what was there
	. = ..()
	if(was_tile)
		bot_note_bad_floor(was_here, was_tile)

/// Whether it knows of a stack of this lying on the floor it could go and take, by doors its own ID opens.
/datum/bot_brain/proc/loose_stack_known(path)
	var/looks = 0
	for(var/obj/item/stack/S as anything in bot_instances_of(path))
		if(QDELETED(S) || !isturf(S.loc) || S.z != owner.z || !knows_of(S))
			continue
		if(gym_run && get_area(S) != get_area(owner))
			continue
		// One it can get to. The one stack three engineers knew of was behind a door none of them opens, so metal was never thought of, and
		// they gave up on 50 floors between them (Bot Shift night_base run6). The nearest few: each look is a route search.
		if(++looks > 3)
			break
		if(can_walk_lawfully_to(S))
			return TRUE
	return FALSE

/datum/bot_brain
	var/floors_put_back = 0
	/// No floor work before this: there was no metal, tile or welder to be had.
	var/floor_work_blocked_until = 0

/// Whether this floor still needs seeing to: a damaged tile, damaged plating, or bare plating where there was a tile.
/proc/bot_floor_wants_work(turf/T)
	var/turf/open/floor/F = T
	if(!istype(F) || (F.flags_1 & NODECONSTRUCT_1))
		return FALSE
	if(F.broken || F.burnt)
		return TRUE
	return !F.intact && !istype(F, /turf/open/floor/engine) && !(locate(/obj/structure/lattice) in F) && GLOB.bot_bad_floors[F] && GLOB.bot_bad_floors[F]["tile"]

/// The nearest bad floor this engineer has heard of or can see, that it can get to.
/datum/bot_brain/proc/find_floor_to_fix()
	repair_door_plan = null
	var/list/found = list()
	var/list/in_sight = view(BOT_UPKEEP_SIGHT, owner)
	for(var/turf/T as anything in GLOB.bot_bad_floors.Copy())
		if(!bot_floor_wants_work(T))
			GLOB.bot_bad_floors -= T
			continue
		if(T.z != owner.z || (gym_run && get_area(T) != get_area(owner)))
			continue
		var/list/info = GLOB.bot_bad_floors[T]
		if(LAZYACCESS(machine_blocked, REF(T)) > world.time || taken_by_another(T))
			continue
		if(world.time < info["since"] + info["notice"] && !(T in in_sight))
			continue
		if(in_bad_air(T) && !is_eva_ready())
			continue
		found[T] = get_dist(owner, T)
	if(!length(found))
		return null
	var/tries = 0
	for(var/turf/T as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(T))
			return T
		LAZYSET(machine_blocked, REF(T), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest damaged or missing floor tile it can get to.
/datum/bot_duty/lay_floors
	name = "putting the floor back"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	interval_min = 300
	interval_max = 900
	priority = 1

/datum/bot_duty/lay_floors/try_start(datum/bot_brain/bot)
	if(!length(GLOB.bot_bad_floors) || world.time < bot.floor_work_blocked_until)
		return FALSE
	var/turf/T = bot.find_floor_to_fix()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return T ? bot.assign_goal(new /datum/bot_goal/fix_floor(T, plan)) : FALSE

/// The goal: a damaged tile prised up, damaged plating welded smooth, a tile laid.
/datum/bot_goal/fix_floor
	lawful = TRUE
	exclusive = TRUE
	doing = "putting a floor tile back"

/datum/bot_goal/fix_floor/New(turf/T, list/door_plan)
	. = ..()
	target = T
	set_door_plan(door_plan)

/datum/bot_goal/fix_floor/door_reason()
	return "put a floor tile back"

/datum/bot_goal/fix_floor/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fix_floor/S = new
	S.steps = list(new /datum/bot_step/take_tool/crowbar(), new /datum/bot_step/get_floor_tiles())
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/fix_floor()
	return list(S)

/datum/bot_goal/fix_floor/on_success(datum/bot_brain/bot)
	bot.floors_put_back++
	bot_tally("floor tiles put back")
	GLOB.bot_bad_floors -= target
	bot_log(bot, "put the floor back at [bot_coord(target)]")
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/lay_floors), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/datum/bot_goal/fix_floor/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.machine_blocked, REF(target), world.time + BOT_UPKEEP_REST)

/datum/bot_strategy/fix_floor/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// A floor tile to lay: made from a sheet of metal if it has one, or fetched; and a welder if the plating's damaged under it.
/datum/bot_step/get_floor_tiles
	/// What it has gone for already (a welder, tiles or metal): once each.
	var/list/tried

/datum/bot_step/get_floor_tiles/execute(datum/bot_brain/bot)
	var/turf/open/floor/F = bot.current_goal?.target
	if(!istype(F))
		return GOAL_STEP_FAIL
	var/list/needs = list()
	if(!F.intact && (F.broken || F.burnt) && !bot.find_carried_tool(/obj/item/weldingtool))
		needs += /obj/item/weldingtool
	if(!bot.carried_stack(/obj/item/stack/tile/plasteel, 1))
		if(bot.carried_stack(/obj/item/stack/sheet/metal, 1))
			bot.make_from_metal(/obj/item/stack/tile/plasteel) //a sheet of metal makes tiles in the stack's menu (goals/repair_hull.dm)
		if(!bot.carried_stack(/obj/item/stack/tile/plasteel, 1))
			// Tiles if it knows of a stack lying about, else a sheet of metal (which makes four, and is the commonest thing in Engineering)
			// that it hasn't been after already: tiles it couldn't get are no reason not to make some.
			needs += (!(/obj/item/stack/tile/plasteel in tried) && bot.loose_stack_known(/obj/item/stack/tile/plasteel)) ? /obj/item/stack/tile/plasteel : /obj/item/stack/sheet/metal
	for(var/path in needs)
		var/obj/item/wanted = path
		if(LAZYFIND(tried, path))
			return none_to_be_had(bot, wanted)
		LAZYADD(tried, path)
		var/datum/bot_goal/acquire_item_type/get = new
		get.item_type = path
		get.lawful = TRUE
		get.doing = "getting [initial(wanted.name)] for a floor"
		if(bot.suspend_goal_for(get))
			return GOAL_STEP_PENDING
		// Knows of none at all: metal next if that was tiles. With neither, every other floor would end the same way, so they all wait: it
		// gave up on the next tile of the same hole seconds later, 53 times in one shift's loops (Bot Shift night_base run6).
		return path == /obj/item/stack/tile/plasteel ? execute(bot) : none_to_be_had(bot, wanted)
	return GOAL_STEP_SUCCESS

/// No floors for a while: what they take isn't to be had.
/datum/bot_step/get_floor_tiles/proc/none_to_be_had(datum/bot_brain/bot, obj/item/wanted)
	bot_log(bot, "none to be had of [initial(wanted.name)] for the floor at [bot_coord(bot.current_goal?.target)]")
	bot.floor_work_blocked_until = world.time + BOT_FLOOR_REST
	return GOAL_STEP_FAIL

/// A damaged tile prised up, damaged plating welded smooth, a tile laid: whatever the floor wants next.
/datum/bot_step/paced/fix_floor
	max_clicks = 8
	var/made = 0

/datum/bot_step/paced/fix_floor/start(datum/bot_brain/bot)
	made = 0
	return TRUE

/datum/bot_step/paced/fix_floor/do_click(datum/bot_brain/bot)
	var/turf/open/floor/F = bot.current_goal?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(F) || H.incapacitated() || ++made > max_clicks)
		return FALSE
	if(!H.Adjacent(F))
		// A window or railing on the tile's edge blocks it even from next door. Ash Kowalski walked to the MiniSat five times for a tile
		// like that, under a transit tube behind a window (Bot Shift night9 run2).
		if(get_dist(H, F) <= 1)
			bot_log(bot, "can't reach the floor at [bot_coord(F)] past what's on its edge, leaving it")
			GLOB.bot_bad_floors -= F
		return FALSE
	H.face_atom(F)
	if(F.intact && (F.broken || F.burnt))
		var/obj/item/crowbar/bar = bot.find_carried_tool(/obj/item/crowbar)
		if(!bar)
			return FALSE
		bot.use_tool_on(bar, F) //crowbar_act(): the broken plating comes off, no tile
		wait_for = BOT_CLICK_WAIT
		return TRUE
	if(F.broken || F.burnt)
		var/obj/item/weldingtool/W = bot.find_carried_tool(/obj/item/weldingtool)
		if(!W || !bot.draw_with_beat(W))
			return FALSE
		bot.equip_welding_eye_protection()
		if(!W.isOn())
			bot.toggle_in_hand(W)
		if(!W.isOn())
			return FALSE
		bot.use_tool_on(W, F) //plating.dm welder_act(): the dents smoothed
		if(!QDELETED(W) && W.isOn() && H.is_holding(W))
			bot.toggle_in_hand(W)
		wait_for = BOT_CLICK_WAIT
		return TRUE
	if(!F.intact)
		var/obj/item/stack/tile/plasteel/tile = bot.carried_stack(/obj/item/stack/tile/plasteel, 1)
		if(!tile)
			return FALSE
		bot.use_tool_on(tile, F) //plating.dm attackby(): the tile goes down
		wait_for = BOT_CLICK_WAIT
		return TRUE
	return FALSE

/datum/bot_step/paced/fix_floor/finish(datum/bot_brain/bot)
	var/turf/open/floor/F = bot.current_goal?.target
	return (istype(F) && F.intact && !F.broken && !F.burnt) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Cameras that are down
// ---------------------------------------------------------------------------------------------
// Every shift starts with some of the station's cameras dead (camera.dm Initialize(): 3% of the mapped ones are switched off, 5 to 12 in
// the batch summaries' "cameras broken" at a minute in), and bombs, singularities and saboteurs add more. Nothing fixed one: the AI and
// Security watched dark rooms for the whole shift. The engineers' old chore, the player's way (camera.dm): a screwdriver opens the panel,
// the wirecutters mend the wires (which switches it back on and heals it; on a camera that's on they'd cut it), the screwdriver shuts it.

/datum/bot_brain
	var/cameras_fixed = 0

/// The nearest dead camera this engineer has heard of (the AI's camera alarm, a dark screen at Security) or can see, that it can get to by its
/// own ID: not worth asking the AI or the Brig to open up for.
/datum/bot_brain/proc/find_camera_to_fix()
	repair_door_plan = null
	var/list/found = list()
	var/list/in_sight = view(BOT_UPKEEP_SIGHT, owner)
	for(var/obj/machinery/camera/C as anything in GLOB.cameranet.cameras)
		if(QDELETED(C) || C.status || C.z != owner.z || !isturf(C.loc) || (C.flags_1 & NODECONSTRUCT_1))
			continue
		if(!(gym_run || is_station_level(C.z)) || (gym_run && get_area(C) != get_area(owner)))
			continue
		var/key = REF(C)
		if(LAZYACCESS(machine_blocked, key) > world.time || taken_by_another(C))
			continue
		var/list/info = GLOB.bot_wreck_alarms[key]
		if(!info)
			info = list("since" = world.time, "notice" = rand(BOT_WRECK_NOTICE_MIN, BOT_WRECK_NOTICE_MAX))
			GLOB.bot_wreck_alarms[key] = info
		if(world.time < info["since"] + info["notice"] && !(C in in_sight))
			continue
		if(in_bad_air(C) && !is_eva_ready())
			continue
		found[C] = get_dist(owner, C)
	if(!length(found))
		return null
	var/tries = 0
	for(var/obj/machinery/camera/C as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(C))
			return C
		LAZYSET(machine_blocked, REF(C), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest dead camera it can get to by its own ID.
/datum/bot_duty/fix_cameras
	name = "mending the cameras"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	interval_min = 300
	interval_max = 900
	priority = 4

/datum/bot_duty/fix_cameras/try_start(datum/bot_brain/bot)
	var/obj/machinery/camera/C = bot.find_camera_to_fix()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return C ? bot.assign_goal(new /datum/bot_goal/fix_camera(C, plan)) : FALSE

/// The goal: the panel open, the wires mended (which switches it back on), the panel shut.
/datum/bot_goal/fix_camera
	lawful = TRUE
	exclusive = TRUE
	doing = "mending a camera"

/datum/bot_goal/fix_camera/New(obj/machinery/camera/C, list/door_plan)
	. = ..()
	target = C
	set_door_plan(door_plan)

/datum/bot_goal/fix_camera/door_reason()
	return "mend a camera"

/datum/bot_goal/fix_camera/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/fix_camera/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fix_camera/S = new
	S.steps = list(new /datum/bot_step/take_tool/screwdriver(), new /datum/bot_step/take_tool/wirecutters())
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/fix_camera()
	return list(S)

/datum/bot_goal/fix_camera/on_success(datum/bot_brain/bot)
	bot.cameras_fixed++
	bot_tally("cameras mended")
	bot_log(bot, "mended the camera at [bot_coord(get_turf(target))] ([get_area_name(target, TRUE)])")
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/fix_cameras), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/datum/bot_goal/fix_camera/on_give_up(datum/bot_brain/bot)
	if(target)
		// Given up at the AI's turrets with no AI to turn them off (turret_hold(), goals/silicon_ai_turrets.dm): that won't be any different
		// in three minutes. Two engineers went back for the same camera in the AI Satellite four and six times, each walk given up at the
		// Antechamber's door (Bot Shift blockers10 run2 Sasha Brennan, run10 Skyler Voss; blockers9 the same).
		var/behind_turrets = findtext(bot.last_path_fail_reason, "the turrets in") && !bot_ai_can_open_doors()
		LAZYSET(bot.machine_blocked, REF(target), world.time + (behind_turrets ? 20 MINUTES : BOT_UPKEEP_REST))

/datum/bot_strategy/fix_camera/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// The panel open, the wires mended, the panel shut.
/datum/bot_step/paced/fix_camera
	max_clicks = 6
	var/made = 0

/datum/bot_step/paced/fix_camera/start(datum/bot_brain/bot)
	made = 0
	var/obj/machinery/camera/C = bot.current_goal?.target
	return istype(C) && !QDELETED(C) && bot.owner.Adjacent(C)

/datum/bot_step/paced/fix_camera/do_click(datum/bot_brain/bot)
	var/obj/machinery/camera/C = bot.current_goal?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(C) || QDELETED(C) || H.incapacitated() || !H.Adjacent(C) || ++made > max_clicks)
		return FALSE
	H.face_atom(C)
	if(C.status && !C.panel_open)
		return FALSE //mended and shut
	var/obj/item/tool
	if(!C.panel_open || C.status)
		tool = bot.find_carried_tool(/obj/item/screwdriver) //the panel open to get at the wires, or shut again once they're mended
	else
		tool = bot.find_carried_tool(/obj/item/wirecutters) //camera.dm wirecutter_act(): mended, and switched back on
	if(!tool)
		return FALSE
	bot.use_tool_on(tool, C)
	wait_for = BOT_CLICK_WAIT
	return TRUE

/datum/bot_step/paced/fix_camera/finish(datum/bot_brain/bot)
	var/obj/machinery/camera/C = bot.current_goal?.target
	return (istype(C) && !QDELETED(C) && C.status && !C.panel_open) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Doors a bomb took, and door frames nobody finished
// ---------------------------------------------------------------------------------------------
// A destroyed airlock leaves its assembly standing in the doorway (airlock.dm deconstruct()): anchored, wired, with no electronics, and
// dense, so the doorway stays shut for good (35 empty door frames at the end of a bombed shift in the batch summaries, 3 on Hippie's map
// from the first minute). The player's way (door_assembly.dm): airlock electronics in (the access set on them first, as the door had it),
// a screwdriver to finish; or from nothing at a doorway: four sheets of metal for the assembly from the stack's menu, a wrench, a length of
// cable, the electronics, a screwdriver.

/// How long a frame somebody took apart on purpose is left to them
#define BOT_BY_HAND_REST (10 MINUTES)

/// An airlock frame left by a destroyed door: it keeps what the door's access was, so the new one gets it.
/obj/structure/door_assembly
	/// The access the airlock this frame came from had (set when it was destroyed): put back on the new electronics
	var/list/bot_req_access
	/// Whether that access was one-of (a list any of which opens it) rather than all-of.
	var/bot_one_access = FALSE
	/// Taken apart by hand (deconstruct(TRUE)): somebody's moving or replacing it, so it isn't finished for them for a while
	var/bot_by_hand_until = 0
	/// Stood there when the map loaded: a mapper's unfinished doorway (Hippie has three in maintenance), not a wreck
	var/bot_mapped = FALSE

/obj/structure/door_assembly/Initialize(mapload)
	. = ..()
	bot_mapped = mapload

/// A destroyed airlock leaves its frame with its access (bot_req_access), and one taken apart by hand is left to whoever did it for ten minutes.
/obj/machinery/door/airlock/deconstruct(disassembled = TRUE, mob/user)
	var/turf/where = loc
	gen_access() //req_access is made from its text the first time anything checks it: a door nobody's used yet has none
	var/list/access = length(req_access) ? req_access.Copy() : null
	var/one_of = FALSE
	if(!access && length(req_one_access))
		access = req_one_access.Copy()
		one_of = TRUE
	. = ..()
	if(!QDELETED(src) || !isturf(where))
		return
	var/obj/structure/door_assembly/frame = locate() in where
	if(frame)
		frame.bot_req_access = access
		frame.bot_one_access = one_of
		if(disassembled)
			frame.bot_by_hand_until = world.time + BOT_BY_HAND_REST

/datum/bot_brain
	var/doors_built = 0

/// A window's worth of ui_act() on something in hand (airlock electronics): like press_button(), but it's carried, so there's no reaching to it.
/datum/bot_brain/proc/press_item_button(obj/item/I, action, list/params = list())
	if(QDELETED(I) || !(I in owner.held_items))
		return FALSE
	human_pause(I)
	if(QDELETED(I) || !(I in owner.held_items))
		return FALSE
	telemetry_shortcut("attack_self", I, null)
	usr = owner
	I.ui_act(action, params, GLOB.bot_panel, GLOB.default_state)
	return TRUE

/// What a door site needs that it hasn't got: 1 metal assembly, wire, electronics. Null if there's an airlock there.
/datum/bot_brain/proc/airlock_needs(turf/site)
	if(locate(/obj/machinery/door/airlock) in site)
		return null
	. = list()
	var/obj/structure/door_assembly/DA = locate() in site
	if(!DA)
		if(!carried_stack(/obj/item/stack/sheet/metal, 4))
			.[/obj/item/stack/sheet/metal] = 4
		.[/obj/item/stack/cable_coil] = 1
		.[/obj/item/electronics/airlock] = 1
		return
	if(DA.state <= AIRLOCK_ASSEMBLY_NEEDS_WIRES)
		.[/obj/item/stack/cable_coil] = 1
	if(DA.state <= AIRLOCK_ASSEMBLY_NEEDS_ELECTRONICS)
		.[/obj/item/electronics/airlock] = 1

/// A door frame this engineer knows of, or a doorway a project's put one in, that it can finish and get to.
/datum/bot_brain/proc/find_door_to_build()
	repair_door_plan = null
	var/list/found = list()
	var/list/in_sight = view(BOT_UPKEEP_SIGHT, owner)
	for(var/obj/structure/door_assembly/DA as anything in bot_instances_of(/obj/structure/door_assembly))
		if(QDELETED(DA) || !isturf(DA.loc) || DA.z != owner.z || !(gym_run || is_station_level(DA.z)) || (gym_run && get_area(DA) != get_area(owner)))
			continue
		if((!DA.anchored && !gym_run) || DA.bot_mapped || world.time < DA.bot_by_hand_until)
			continue //a frame somebody's carried about is not a doorway, and one the mapper left unfinished is theirs
		var/key = REF(DA)
		if(LAZYACCESS(machine_blocked, key) > world.time || taken_by_another(DA) || !bot_rebuild_place_ok(DA))
			continue
		var/list/info = GLOB.bot_wreck_alarms[key]
		if(!info)
			info = list("since" = world.time, "notice" = rand(BOT_WRECK_NOTICE_MIN, BOT_WRECK_NOTICE_MAX))
			GLOB.bot_wreck_alarms[key] = info
		if(world.time < info["since"] + info["notice"] && !(DA in in_sight))
			continue
		if(in_bad_air(DA) && !is_eva_ready())
			continue
		found[DA] = get_dist(owner, DA)
	if(!length(found))
		return null
	var/tries = 0
	for(var/obj/structure/door_assembly/DA as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(DA))
			return DA
		repair_door_plan = repair_doorstep(get_turf(DA))
		if(repair_door_plan)
			return DA
		LAZYSET(machine_blocked, REF(DA), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest door frame a bomb left, or a doorway that wants a door.
/datum/bot_duty/finish_doors
	name = "finishing a door frame"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	interval_min = 300
	interval_max = 900
	priority = 3

/datum/bot_duty/finish_doors/try_start(datum/bot_brain/bot)
	var/obj/structure/door_assembly/DA = bot.find_door_to_build()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return DA ? bot.assign_goal(new /datum/bot_goal/build_airlock(DA, plan)) : FALSE

/// The goal: an airlock frame finished, or built from sheets: electronics set to the old door's access, put in, screwed shut.
/datum/bot_goal/build_airlock
	lawful = TRUE
	exclusive = TRUE
	doing = "putting an airlock in"
	var/turf/site

/datum/bot_goal/build_airlock/New(atom/where, list/door_plan)
	. = ..()
	target = where
	site = get_turf(where)
	set_door_plan(door_plan)

/datum/bot_goal/build_airlock/door_reason()
	return "put an airlock in"

/datum/bot_goal/build_airlock/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/build_airlock/S = new
	S.steps = list(new /datum/bot_step/take_tool/wrench(), new /datum/bot_step/take_tool/screwdriver(), new /datum/bot_step/get_airlock_parts())
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/build_airlock()
	return list(S)

/datum/bot_goal/build_airlock/on_success(datum/bot_brain/bot)
	bot.doors_built++
	bot_tally("doors built")
	bot_log(bot, "put an airlock in at [bot_coord(site)]")
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/finish_doors), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/datum/bot_goal/build_airlock/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.machine_blocked, REF(target), world.time + BOT_UPKEEP_REST)

/datum/bot_strategy/build_airlock/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// What the door takes: metal for an assembly if there's none, cable, electronics. Once each.
/datum/bot_step/get_airlock_parts
	/// What it has gone for already (once each): a second go at what couldn't be had is the end of it.
	var/list/tried

/datum/bot_step/get_airlock_parts/execute(datum/bot_brain/bot)
	var/datum/bot_goal/build_airlock/G = bot.current_goal
	if(!istype(G) || !G.site)
		return GOAL_STEP_FAIL
	var/list/needs = bot.airlock_needs(G.site)
	if(isnull(needs))
		return GOAL_STEP_SUCCESS //somebody's done it
	for(var/path in needs)
		if(bot.apc_has(path, needs[path]))
			continue
		var/obj/item/wanted = path
		if(LAZYACCESS(tried, path) >= bot_fetch_tries(path, needs[path]))
			bot_log(bot, "none to be had of [initial(wanted.name)] for the door at [bot_coord(G.site)]")
			return GOAL_STEP_FAIL
		LAZYSET(tried, path, LAZYACCESS(tried, path) + 1)
		var/datum/bot_goal/acquire_item_type/get = new
		get.item_type = path
		get.lawful = TRUE
		get.doing = "getting [initial(wanted.name)] for a door"
		return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/// From the doorway: the assembly made from sheets if there's none, a wrench, a length of cable, the electronics set for the access the door
/// had and put in, a screwdriver.
/datum/bot_step/paced/build_airlock
	max_clicks = 40
	/// The last click, to tell one that isn't taking.
	var/last_action
	/// How many times in a row it was made.
	var/repeats = 0

/datum/bot_step/paced/build_airlock/start(datum/bot_brain/bot)
	last_action = null
	repeats = 0
	var/datum/bot_goal/build_airlock/G = bot.current_goal
	return istype(G) && G.site && get_dist(bot.owner, G.site) <= 2

/datum/bot_step/paced/build_airlock/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/build_airlock/G = bot.current_goal
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(G) || H.incapacitated())
		return FALSE
	var/turf/site = G.site
	if(locate(/obj/machinery/door/airlock) in site)
		return FALSE
	var/obj/structure/door_assembly/DA = locate() in site
	var/action
	if(!DA)
		action = "make the frame"
	else if(!DA.anchored)
		action = "wrench it down"
	else switch(DA.state)
		if(AIRLOCK_ASSEMBLY_NEEDS_WIRES)
			action = "wire it"
		if(AIRLOCK_ASSEMBLY_NEEDS_ELECTRONICS)
			action = "electronics in"
		if(AIRLOCK_ASSEMBLY_NEEDS_SCREWDRIVER)
			action = "screw it shut"
	if(!action)
		return FALSE
	if(action == last_action)
		if(++repeats >= 5)
			bot_log(bot, "the door at [bot_coord(site)]: [action] isn't taking - leaving it")
			last_action = "stuck"
			return FALSE
	else
		last_action = action
		repeats = 0
	switch(action)
		if("make the frame")
			// The assembly's built on the tile the bot's stood on, as a girder is
			if(get_turf(H) != site)
				if(!H.Adjacent(site) || !step_to(H, site))
					return FALSE
				wait_for = 5
				return TRUE
			var/obj/item/stack/sheet/metal/metal = bot.carried_stack(/obj/item/stack/sheet/metal, 4)
			if(!metal || !bot.draw_with_beat(metal))
				return FALSE
			// The assemblies are a sub-menu of the stack's menu ("airlock assemblies", sheet_types.dm)
			var/sublist = 0
			var/index = 0
			for(var/i in 1 to length(metal.recipes))
				var/datum/stack_recipe_list/menu = metal.recipes[i]
				if(!istype(menu))
					continue
				for(var/n in 1 to length(menu.recipes))
					var/datum/stack_recipe/R = menu.recipes[n]
					if(istype(R) && R.result_type == /obj/structure/door_assembly)
						sublist = i
						index = n
						break
				if(index)
					break
			if(!index)
				return FALSE
			bot.human_pause(metal)
			if(QDELETED(metal) || H.get_active_held_item() != metal || get_turf(H) != site)
				return FALSE
			usr = H
			metal.Topic(null, list("sublist" = "[sublist]", "make" = "[index]", "multiplier" = "1")) //"standard airlock assembly": five seconds, on the tile
			wait_for = 5
			return TRUE
	// Everything else from beside it, not on its tile
	if(get_turf(H) == site)
		for(var/turf/open/next_to in get_adjacent_open_turfs(site))
			if(!is_blocked_turf(next_to, TRUE) && step_to(H, next_to))
				break
		wait_for = 5
		return TRUE
	if(!H.Adjacent(DA))
		return FALSE
	H.face_atom(DA)
	var/obj/item/tool
	switch(action)
		if("wrench it down")
			tool = bot.find_carried_tool(/obj/item/wrench)
		if("wire it")
			tool = bot.carried_stack(/obj/item/stack/cable_coil, 1)
		if("screw it shut")
			tool = bot.find_carried_tool(/obj/item/screwdriver)
		if("electronics in")
			var/obj/item/electronics/airlock/E = bot.find_carried_tool(/obj/item/electronics/airlock)
			if(!E || !bot.draw_with_beat(E))
				return FALSE
			// The access the old door had, set on them before they go in: the panel's own buttons, a press each
			var/list/want = DA.bot_req_access
			if(DA.bot_one_access != !!E.one_access && length(want))
				bot.press_item_button(E, "one_access")
				wait_for = BOT_CLICK_WAIT
				return TRUE
			for(var/id in want)
				if(!(id in E.accesses))
					bot.press_item_button(E, "set", list("access" = "[id]"))
					wait_for = BOT_CLICK_WAIT
					return TRUE
			tool = E
	if(!tool)
		return FALSE
	bot.use_tool_on(tool, DA)
	wait_for = BOT_CLICK_WAIT
	return TRUE

/datum/bot_step/paced/build_airlock/finish(datum/bot_brain/bot)
	var/datum/bot_goal/build_airlock/G = bot.current_goal
	return (istype(G) && (locate(/obj/machinery/door/airlock) in G.site)) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Telecomms
// ---------------------------------------------------------------------------------------------
// A telecomms machine can be switched off at its own panel (a multitool in hand, "Power Status": machine_interactions.dm Topic()): a
// saboteur's quietest way to cut the station's radio, and no crew call reaches Security or Medbay while the hub or a server is off. An
// engineer finds out the way anybody does: a radio call of its own that didn't get out (radio_call_lost(), bot_radio.dm), a machine it can
// see dark in the Telecommunications room, or the alarm a minute or three after. It goes to the machine with a multitool and presses the
// switch: the machine's own Topic() does the work.

/// Whether anybody's radio call has gone unheard lately.
/proc/bot_radio_calls_failing()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.radio_dead_until > world.time)
			return TRUE
	return FALSE

/datum/bot_brain
	var/telecomms_switched_on = 0

/// The nearest telecomms machine switched off that this engineer knows of and can get to.
/datum/bot_brain/proc/find_telecomms_to_switch_on()
	repair_door_plan = null
	var/list/found = list()
	var/list/in_sight = view(BOT_UPKEEP_SIGHT, owner)
	var/calls_failing = bot_radio_calls_failing()
	for(var/obj/machinery/telecomms/M in GLOB.telecomms_list) // the list also holds the message monitor console, not a telecomms machine
		if(QDELETED(M) || M.toggled || M.z != owner.z || !(gym_run || is_station_level(M.z)) || (M.flags_1 & NODECONSTRUCT_1))
			continue
		if(gym_run && get_area(M) != get_area(owner))
			continue
		var/key = REF(M)
		if(LAZYACCESS(machine_blocked, key) > world.time || taken_by_another(M))
			continue
		var/list/info = GLOB.bot_wreck_alarms[key]
		if(!info)
			info = list("since" = world.time, "notice" = rand(BOT_WRECK_NOTICE_MIN, BOT_WRECK_NOTICE_MAX))
			GLOB.bot_wreck_alarms[key] = info
		if(!calls_failing && world.time < info["since"] + info["notice"] && !(M in in_sight))
			continue
		found[M] = get_dist(owner, M)
	if(!length(found))
		return null
	var/tries = 0
	for(var/obj/machinery/telecomms/M as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(M))
			return M
		repair_door_plan = repair_doorstep(get_turf(M))
		if(repair_door_plan)
			return M
		LAZYSET(machine_blocked, REF(M), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest telecomms machine that's switched off.
/datum/bot_duty/telecomms_upkeep
	name = "checking the telecomms"
	jobs = list("Station Engineer", "Chief Engineer")
	interval_min = 300
	interval_max = 900
	priority = 7 //the radio's out: ahead of a dead APC

/datum/bot_duty/telecomms_upkeep/try_start(datum/bot_brain/bot)
	var/obj/machinery/telecomms/M = bot.find_telecomms_to_switch_on()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return M ? bot.assign_goal(new /datum/bot_goal/switch_on_telecomms(M, plan)) : FALSE

/// The goal: a multitool, and the machine's own Power Status link.
/datum/bot_goal/switch_on_telecomms
	lawful = TRUE
	exclusive = TRUE
	doing = "switching the telecomms back on"

/datum/bot_goal/switch_on_telecomms/New(obj/machinery/telecomms/M, list/door_plan)
	. = ..()
	target = M
	set_door_plan(door_plan)

/datum/bot_goal/switch_on_telecomms/door_reason()
	return "switch the telecomms back on"

/datum/bot_goal/switch_on_telecomms/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/switch_on_telecomms/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/switch_on_telecomms/S = new
	S.steps = list(new /datum/bot_step/take_tool/multitool())
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/switch_on_telecomms()
	return list(S)

/datum/bot_goal/switch_on_telecomms/on_success(datum/bot_brain/bot)
	bot.telecomms_switched_on++
	bot_tally("telecomms machines switched back on")
	bot_log(bot, "switched [target] back on in [get_area_name(target, TRUE)]")
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/telecomms_upkeep), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/datum/bot_goal/switch_on_telecomms/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.machine_blocked, REF(target), world.time + BOT_UPKEEP_REST)

/datum/bot_strategy/switch_on_telecomms/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/datum/bot_step/take_tool/multitool
	tool_type = /obj/item/multitool

/// The multitool in hand, and the machine's "Power Status" link.
/datum/bot_step/paced/switch_on_telecomms
	max_clicks = 4

/datum/bot_step/paced/switch_on_telecomms/start(datum/bot_brain/bot)
	var/obj/machinery/telecomms/M = bot.current_goal?.target
	return istype(M) && !QDELETED(M) && bot.owner.Adjacent(M)

/datum/bot_step/paced/switch_on_telecomms/do_click(datum/bot_brain/bot)
	var/obj/machinery/telecomms/M = bot.current_goal?.target
	if(!istype(M) || QDELETED(M) || !bot.owner.Adjacent(M) || M.toggled)
		return FALSE
	var/obj/item/multitool/tool = bot.find_carried_tool(/obj/item/multitool)
	if(!tool || !bot.draw_with_beat(tool))
		return FALSE
	bot.human_pause(M)
	if(QDELETED(M) || !bot.owner.Adjacent(M) || bot.owner.get_active_held_item() != tool)
		return FALSE
	bot.owner.face_atom(M)
	bot.telemetry_ui_action(M, "power status")
	usr = bot.owner
	M.Topic("src=[REF(M)];input=toggle", list("src" = "[REF(M)]", "input" = "toggle")) //machine_interactions.dm: the window's own "Power Status" link
	wait_for = BOT_CLICK_WAIT
	return FALSE

/datum/bot_step/paced/switch_on_telecomms/finish(datum/bot_brain/bot)
	var/obj/machinery/telecomms/M = bot.current_goal?.target
	return (istype(M) && !QDELETED(M) && M.toggled) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Firelocks a bomb took
// ---------------------------------------------------------------------------------------------
// A destroyed firelock leaves its frame in the doorway (firedoor.dm deconstruct()): dense, at the step where the cover plate's off and the
// wires show. Two clicks put it back (a crowbar to pry the cover plate in, a wrench to bolt it down: the game's own steps); a frame further
// gone wants its wires put back (five lengths of cable) or its circuit board (firelock electronics) first. Until then the doorway's shut
// and the fire doors on that run of hall don't hold.

/// firedoor.dm's CONSTRUCTION_* (undefined at the end of the file)
#define BOT_FIRELOCK_PANEL_OPEN 1
#define BOT_FIRELOCK_WIRES_EXPOSED 2
#define BOT_FIRELOCK_GUTTED 3
#define BOT_FIRELOCK_NOCIRCUIT 4

/// A firelock frame left by a destroyed firelock: one taken apart by hand is left to whoever did it for ten minutes.
/obj/structure/firelock_frame
	/// Stood there when the map loaded: not a wreck
	var/bot_mapped = FALSE
	/// Taken apart by hand (deconstruct(TRUE)): somebody's moving it, so it's left to them for a while
	var/bot_by_hand_until = 0

/// A destroyed firelock leaves its frame, and one taken apart by hand is left to whoever did it for ten minutes.
/obj/machinery/door/firedoor/deconstruct(disassembled = TRUE)
	var/turf/where = loc
	. = ..()
	if(disassembled && isturf(where))
		var/obj/structure/firelock_frame/frame = locate() in where
		if(frame)
			frame.bot_by_hand_until = world.time + BOT_BY_HAND_REST

/obj/structure/firelock_frame/Initialize(mapload)
	. = ..()
	bot_mapped = mapload

/// What a firelock frame needs from the bot at this step that it hasn't got: cable, a circuit.
/datum/bot_brain/proc/firelock_needs(obj/structure/firelock_frame/F)
	. = list()
	if(F.constructionStep >= BOT_FIRELOCK_GUTTED)
		.[/obj/item/stack/cable_coil] = 5
	if(F.constructionStep >= BOT_FIRELOCK_NOCIRCUIT)
		.[/obj/item/electronics/firelock] = 1

/// The nearest firelock frame this engineer has heard of or can see, that it can finish and get to.
/datum/bot_brain/proc/find_firelock_to_build()
	repair_door_plan = null
	var/list/found = list()
	var/list/in_sight = view(BOT_UPKEEP_SIGHT, owner)
	for(var/obj/structure/firelock_frame/F as anything in bot_instances_of(/obj/structure/firelock_frame))
		if(QDELETED(F) || !isturf(F.loc) || F.z != owner.z || !(gym_run || is_station_level(F.z)) || (gym_run && get_area(F) != get_area(owner)))
			continue
		if(F.bot_mapped || world.time < F.bot_by_hand_until || (locate(/obj/machinery/door/firedoor) in F.loc))
			continue
		var/key = REF(F)
		if(LAZYACCESS(machine_blocked, key) > world.time || taken_by_another(F) || !bot_rebuild_place_ok(F))
			continue
		var/list/info = GLOB.bot_wreck_alarms[key]
		if(!info)
			info = list("since" = world.time, "notice" = rand(BOT_WRECK_NOTICE_MIN, BOT_WRECK_NOTICE_MAX))
			GLOB.bot_wreck_alarms[key] = info
		if(world.time < info["since"] + info["notice"] && !(F in in_sight))
			continue
		if(in_bad_air(F) && !is_eva_ready())
			continue
		found[F] = get_dist(owner, F)
	if(!length(found))
		return null
	var/tries = 0
	for(var/obj/structure/firelock_frame/F as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(F))
			return F
		repair_door_plan = repair_doorstep(get_turf(F))
		if(repair_door_plan)
			return F
		LAZYSET(machine_blocked, REF(F), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest firelock frame it can finish.
/datum/bot_duty/finish_firelocks
	name = "putting a firelock back"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	interval_min = 300
	interval_max = 900
	priority = 3

/datum/bot_duty/finish_firelocks/try_start(datum/bot_brain/bot)
	var/obj/structure/firelock_frame/F = bot.find_firelock_to_build()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return F ? bot.assign_goal(new /datum/bot_goal/build_firelock(F, plan)) : FALSE

/// The goal: the frame finished, a step at a time as it shows (circuit, wires, cover plate, bolts).
/datum/bot_goal/build_firelock
	lawful = TRUE
	exclusive = TRUE
	doing = "putting a firelock back"
	var/turf/site

/datum/bot_goal/build_firelock/New(obj/structure/firelock_frame/F, list/door_plan)
	. = ..()
	target = F
	site = get_turf(F)
	set_door_plan(door_plan)

/datum/bot_goal/build_firelock/door_reason()
	return "put a firelock back"

/datum/bot_goal/build_firelock/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/build_firelock/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/build_firelock/S = new
	S.steps = list(new /datum/bot_step/take_tool/crowbar(), new /datum/bot_step/take_tool/wrench(), new /datum/bot_step/get_firelock_parts())
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/build_firelock()
	return list(S)

/datum/bot_goal/build_firelock/on_success(datum/bot_brain/bot)
	bot.doors_built++
	bot_tally("firelocks put back")
	bot_log(bot, "put the firelock back at [bot_coord(site)]")
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/finish_firelocks), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/datum/bot_goal/build_firelock/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.machine_blocked, REF(target), world.time + BOT_UPKEEP_REST)

/datum/bot_strategy/build_firelock/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// Fetches the cable and circuit the frame's step wants, once each.
/datum/bot_step/get_firelock_parts
	/// What it has gone for already (once each): a second go at what couldn't be had is the end of it.
	var/list/tried

/datum/bot_step/get_firelock_parts/execute(datum/bot_brain/bot)
	var/obj/structure/firelock_frame/F = bot.current_goal?.target
	if(!istype(F) || QDELETED(F))
		return GOAL_STEP_FAIL
	var/list/needs = bot.firelock_needs(F)
	for(var/path in needs)
		if(bot.apc_has(path, needs[path]))
			continue
		var/obj/item/wanted = path
		if(LAZYACCESS(tried, path) >= bot_fetch_tries(path, needs[path]))
			bot_log(bot, "none to be had of [initial(wanted.name)] for the firelock at [bot_coord(F)]")
			return GOAL_STEP_FAIL
		LAZYSET(tried, path, LAZYACCESS(tried, path) + 1)
		var/datum/bot_goal/acquire_item_type/get = new
		get.item_type = path
		get.lawful = TRUE
		get.doing = "getting [initial(wanted.name)] for a firelock"
		return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/// From beside the frame, each step by what the frame shows: the circuit in, the wires, the cover plate pried in, the bolts.
/datum/bot_step/paced/build_firelock
	max_clicks = 12
	/// The frame's construction step at the last click, to tell one that isn't taking.
	var/last_step = 0
	/// How many times in a row it was the same.
	var/repeats = 0

/datum/bot_step/paced/build_firelock/start(datum/bot_brain/bot)
	last_step = 0
	repeats = 0
	var/obj/structure/firelock_frame/F = bot.current_goal?.target
	return istype(F) && !QDELETED(F) && bot.owner.Adjacent(F)

/datum/bot_step/paced/build_firelock/do_click(datum/bot_brain/bot)
	var/obj/structure/firelock_frame/F = bot.current_goal?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(F) || QDELETED(F) || H.incapacitated() || !H.Adjacent(F))
		return FALSE
	if(F.constructionStep == last_step)
		if(++repeats >= 3)
			bot_log(bot, "the firelock frame at [bot_coord(get_turf(F))]: step [F.constructionStep] isn't taking - leaving it")
			return FALSE
	else
		last_step = F.constructionStep
		repeats = 0
	H.face_atom(F)
	var/obj/item/tool
	switch(F.constructionStep)
		if(BOT_FIRELOCK_NOCIRCUIT)
			tool = bot.find_carried_tool(/obj/item/electronics/firelock)
		if(BOT_FIRELOCK_GUTTED)
			tool = bot.carried_stack(/obj/item/stack/cable_coil, 5)
		if(BOT_FIRELOCK_WIRES_EXPOSED)
			tool = bot.find_carried_tool(/obj/item/crowbar) //the cover plate pried back into place
		if(BOT_FIRELOCK_PANEL_OPEN)
			tool = bot.find_carried_tool(/obj/item/wrench) //bolted down: the firelock
	if(!tool)
		return FALSE
	bot.use_tool_on(tool, F)
	wait_for = BOT_CLICK_WAIT
	return TRUE

/datum/bot_step/paced/build_firelock/finish(datum/bot_brain/bot)
	var/datum/bot_goal/build_firelock/G = bot.current_goal
	return (istype(G) && (locate(/obj/machinery/door/firedoor) in G.site)) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// A walk round the station's wiring
// ---------------------------------------------------------------------------------------------
// With nothing broken in sight, a diligent engineer walks the station's wiring now and then: a few APCs round the departments (a look at
// each panel: is it lit, locked, charging) and the Telecommunications room. It's the rounds of goals/job_rounds.dm, but out into the other
// departments' halls and rooms as well as Engineering's own, which is where the trouble is not seen from the engine. Whatever it finds
// wrong in sight is heard of at once (no waiting out the alarm's delay) and the duties above go to work on it.

/// The duty: with nothing broken in sight, a round of three APCs from different rooms and a telecomms machine (goals/job_rounds.dm).
/datum/bot_duty/wiring_walk
	name = "walking round the station's wiring"
	jobs = list("Station Engineer", "Chief Engineer")
	interval_min = 6000
	interval_max = 12000
	priority = 0

/datum/bot_duty/wiring_walk/applies_to(datum/bot_brain/bot)
	return ..() && bot.diligence >= 0.4

/datum/bot_duty/wiring_walk/try_start(datum/bot_brain/bot)
	if(bot.state == BOT_STATE_GOAL && bot.current_goal)
		return FALSE
	if(bot.owner.bot_life_sentence || bot.is_in_active_cell(bot.owner) || !(is_station_level(bot.owner.z) || bot.gym_run))
		return FALSE
	var/list/stops = list()
	// Telecomms, one machine of the room, and a few APCs from different rooms of the station
	var/list/candidates = list()
	for(var/obj/machinery/telecomms/M in GLOB.telecomms_list) // the list also holds the message monitor console, not a telecomms machine
		if(!QDELETED(M) && M.z == bot.owner.z && (bot.gym_run ? get_area(M) == get_area(bot.owner) : TRUE))
			candidates += M
	if(length(candidates))
		stops += pick(candidates)
	var/list/apcs = list()
	var/list/areas_taken = list()
	for(var/obj/machinery/power/apc/A as anything in shuffle(GLOB.apcs_list.Copy()))
		if(QDELETED(A) || A.z != bot.owner.z || (bot.gym_run ? get_area(A) != get_area(bot.owner) : !is_station_level(A.z)))
			continue
		var/area/where = get_area(A)
		if(where in areas_taken)
			continue
		if(bot.in_bad_air(A) && !bot.is_eva_ready())
			continue
		if(!bot.gym_run && !bot.can_walk_lawfully_to(A))
			continue
		areas_taken += where
		apcs += A
		if(length(apcs) >= 3)
			break
	stops += apcs
	if(length(stops) < 2)
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/job_round(stops)) //goals/job_rounds.dm

// ---------------------------------------------------------------------------------------------
// Fire alarms that are broken
// ---------------------------------------------------------------------------------------------
// A cracked fire alarm (stat BROKEN: a blast, a fight, a fire) doesn't set off the firelocks, and one with its detector disconnected at the
// panel (a multitool) never sees a fire. The player's way (firealarm.dm attackby(), by the build stage): a screwdriver opens the panel; the
// wirecutters cut the wires (stage 1); the crowbar takes the destroyed circuit out, which mends the break (stage 0); a new circuit goes in
// (1), five lengths of cable (2) and the screwdriver shuts the panel. A disconnected detector is a multitool on the open panel.

/// What's wrong with a fire alarm that hands can put right, or null.
/proc/bot_firealarm_trouble(obj/machinery/firealarm/F)
	if(QDELETED(F) || (F.flags_1 & NODECONSTRUCT_1))
		return null
	if(F.stat & BROKEN)
		return "broken"
	if(F.buildstage != 2)
		return "unfinished"
	if(!F.detecting)
		return "detector off"
	return null

/// What a fire alarm's next step is, from what it shows now; null when it's right.
/datum/bot_brain/proc/firealarm_next_action(obj/machinery/firealarm/F)
	switch(F.buildstage)
		if(2)
			if(F.stat & BROKEN)
				return F.panel_open ? "cut the wires" : "open the panel"
			if(!F.detecting)
				return F.panel_open ? "reconnect the detector" : "open the panel"
			return F.panel_open ? "close the panel" : null
		if(1)
			if(F.stat & BROKEN)
				return "pull the circuit"
			return "wire it"
		if(0)
			return "circuit in"
	return null

/// What a fire alarm needs that isn't in the room: a circuit, five lengths of cable.
/datum/bot_brain/proc/firealarm_needs(obj/machinery/firealarm/F)
	. = list()
	var/broken = F.stat & BROKEN //a cracked one goes down to its bare frame and back up
	if(F.buildstage <= 0 || broken)
		.[/obj/item/electronics/firealarm] = 1
	if(F.buildstage <= 1 || broken)
		.[/obj/item/stack/cable_coil] = 5

/datum/bot_brain
	/// Part type -> until when it's not gone looking for again for a fire alarm: it couldn't get one for the last
	var/list/firealarm_parts_short

/// Wants a part for F it couldn't get hold of a little while ago, and still hasn't got
/datum/bot_brain/proc/firealarm_short_of(obj/machinery/firealarm/F)
	var/list/needs = firealarm_needs(F)
	for(var/path in needs)
		if(LAZYACCESS(firealarm_parts_short, path) > world.time && !apc_has(path, needs[path]))
			return TRUE
	return FALSE

/// The nearest fire alarm this engineer has heard of or can see wrong, that it can get to.
/datum/bot_brain/proc/find_firealarm_to_fix()
	repair_door_plan = null
	var/list/found = list()
	var/list/in_sight = view(BOT_UPKEEP_SIGHT, owner)
	for(var/obj/machinery/firealarm/F as anything in bot_instances_of(/obj/machinery/firealarm))
		if(!bot_firealarm_trouble(F) || F.z != owner.z || !(gym_run || is_station_level(F.z)) || (gym_run && get_area(F) != get_area(owner)))
			continue
		var/key = REF(F)
		if(LAZYACCESS(machine_blocked, key) > world.time || taken_by_another(F) || !bot_rebuild_place_ok(F))
			continue
		if(firealarm_parts_short && firealarm_short_of(F))
			continue
		var/list/info = GLOB.bot_wreck_alarms[key]
		if(!info)
			info = list("since" = world.time, "notice" = rand(BOT_WRECK_NOTICE_MIN, BOT_WRECK_NOTICE_MAX))
			GLOB.bot_wreck_alarms[key] = info
		if(world.time < info["since"] + info["notice"] && !(F in in_sight))
			continue
		if(in_bad_air(F) && !is_eva_ready())
			continue
		found[F] = get_dist(owner, F)
	if(!length(found))
		return null
	var/tries = 0
	for(var/obj/machinery/firealarm/F as anything in sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE))
		if(gym_run || can_walk_lawfully_to(F))
			return F
		LAZYSET(machine_blocked, REF(F), world.time + BOT_UPKEEP_REST)
		if(++tries >= 3)
			break
	return null

/// The duty: the nearest cracked, unfinished or detector-off fire alarm.
/datum/bot_duty/fix_firealarms
	name = "mending a fire alarm"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	interval_min = 300
	interval_max = 900
	priority = 3

/datum/bot_duty/fix_firealarms/try_start(datum/bot_brain/bot)
	var/obj/machinery/firealarm/F = bot.find_firealarm_to_fix()
	var/list/plan = bot.repair_door_plan
	bot.repair_door_plan = null
	return F ? bot.assign_goal(new /datum/bot_goal/fix_firealarm(F, plan)) : FALSE

/// The goal: the panel, the wires, the circuit, the cable, the panel shut: whatever the alarm shows it wants next.
/datum/bot_goal/fix_firealarm
	lawful = TRUE
	exclusive = TRUE
	doing = "mending a fire alarm"
	/// The parts it went to fetch (get_firealarm_parts)
	var/list/parts_sought

/datum/bot_goal/fix_firealarm/New(obj/machinery/firealarm/F, list/door_plan)
	. = ..()
	target = F
	set_door_plan(door_plan)

/datum/bot_goal/fix_firealarm/door_reason()
	return "mend a fire alarm"

/datum/bot_goal/fix_firealarm/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/fix_firealarm/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fix_firealarm/S = new
	S.steps = list(new /datum/bot_step/take_tool/screwdriver(), new /datum/bot_step/take_tool/wirecutters(), new /datum/bot_step/take_tool/crowbar(), new /datum/bot_step/get_firealarm_parts())
	var/obj/machinery/firealarm/alarm = target
	if(istype(alarm) && !alarm.detecting)
		S.steps.Insert(1, new /datum/bot_step/take_tool/multitool()) //the detector's reconnected with one
	S.steps += steps_in()
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/fix_firealarm()
	return list(S)

/datum/bot_goal/fix_firealarm/on_success(datum/bot_brain/bot)
	bot_tally("fire alarms mended")
	bot_log(bot, "mended the fire alarm at [bot_coord(get_turf(target))] ([get_area_name(target, TRUE)])")
	if(target)
		LAZYSET(bot.machine_blocked, REF(target), world.time + BOT_UPKEEP_REST)
	bot.continue_goal_chain(CALLBACK(bot_duty_of(/datum/bot_duty/fix_firealarms), TYPE_PROC_REF(/datum/bot_duty, try_start), bot))

/datum/bot_goal/fix_firealarm/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.machine_blocked, REF(target), world.time + BOT_UPKEEP_REST)
	// A part it went for and came back without isn't gone for again at the next alarm a minute on. An engineer with no fire alarm circuit
	// anywhere it knew of set off for four alarms in a row and gave each up the same way (Bot Shift n1213a run8, Kit Brannigan).
	for(var/path in parts_sought)
		if(!bot.apc_has(path, parts_sought[path]))
			LAZYSET(bot.firealarm_parts_short, path, world.time + BOT_UPKEEP_REST)

/datum/bot_strategy/fix_firealarm/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// Fetches the circuit and cable the alarm needs, once each.
/datum/bot_step/get_firealarm_parts
	/// What it has gone for already (once each): a second go at what couldn't be had is the end of it.
	var/list/tried

/datum/bot_step/get_firealarm_parts/execute(datum/bot_brain/bot)
	var/obj/machinery/firealarm/F = bot.current_goal?.target
	if(!istype(F) || QDELETED(F))
		return GOAL_STEP_FAIL
	var/list/needs = bot.firealarm_needs(F)
	for(var/path in needs)
		if(bot.apc_has(path, needs[path]))
			continue
		var/obj/item/wanted = path
		if(LAZYACCESS(tried, path) >= bot_fetch_tries(path, needs[path]))
			bot_log(bot, "none to be had of [initial(wanted.name)] for the fire alarm at [bot_coord(get_turf(F))]")
			return GOAL_STEP_FAIL
		LAZYSET(tried, path, LAZYACCESS(tried, path) + 1)
		var/datum/bot_goal/fix_firealarm/G = bot.current_goal
		if(istype(G))
			LAZYSET(G.parts_sought, path, needs[path])
		var/datum/bot_goal/acquire_item_type/get = new
		get.item_type = path
		get.lawful = TRUE
		get.doing = "getting [initial(wanted.name)] for a fire alarm"
		return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/// By what the alarm shows: the panel, the wires, the circuit, cable, the panel shut.
/datum/bot_step/paced/fix_firealarm
	max_clicks = 16
	/// The last click, to tell one that isn't taking.
	var/last_action
	/// How many times in a row it was made.
	var/repeats = 0

/datum/bot_step/paced/fix_firealarm/start(datum/bot_brain/bot)
	last_action = null
	repeats = 0
	var/obj/machinery/firealarm/F = bot.current_goal?.target
	return istype(F) && !QDELETED(F) && bot.owner.Adjacent(F)

/datum/bot_step/paced/fix_firealarm/do_click(datum/bot_brain/bot)
	var/obj/machinery/firealarm/F = bot.current_goal?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(F) || QDELETED(F) || H.incapacitated() || !H.Adjacent(F))
		return FALSE
	var/action = bot.firealarm_next_action(F)
	if(!action)
		return FALSE
	if(action == last_action)
		if(++repeats >= 3)
			bot_log(bot, "the fire alarm at [bot_coord(get_turf(F))]: [action] isn't taking - leaving it")
			return FALSE
	else
		last_action = action
		repeats = 0
	H.face_atom(F)
	var/obj/item/tool
	switch(action)
		if("open the panel", "close the panel")
			tool = bot.find_carried_tool(/obj/item/screwdriver)
		if("cut the wires")
			tool = bot.find_carried_tool(/obj/item/wirecutters)
		if("pull the circuit")
			tool = bot.find_carried_tool(/obj/item/crowbar)
		if("reconnect the detector")
			tool = bot.find_carried_tool(/obj/item/multitool)
		if("wire it")
			tool = bot.carried_stack(/obj/item/stack/cable_coil, 5)
		if("circuit in")
			tool = bot.find_carried_tool(/obj/item/electronics/firealarm)
	if(!tool)
		return FALSE
	bot.use_item_on(tool, F)
	wait_for = BOT_CLICK_WAIT
	return TRUE

/datum/bot_step/paced/fix_firealarm/finish(datum/bot_brain/bot)
	var/obj/machinery/firealarm/F = bot.current_goal?.target
	return (istype(F) && !QDELETED(F) && !bot_firealarm_trouble(F) && !F.panel_open) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
#undef BOT_UPKEEP_SIGHT
#undef BOT_UPKEEP_REST
#undef BOT_UPKEEP_NO_PART_REST
#undef BOT_FLOOR_REST
#undef BOT_CLICK_WAIT
#undef BOT_APC_SAY_PERCENT
