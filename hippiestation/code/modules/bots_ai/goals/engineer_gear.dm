// Engineers kit themselves out early in the round, the way a player does: insulated gloves first
// (they spend the shift around live power - cable repair, APCs, SMES), and the Chief Engineer also
// takes their cloak out of their own locker and wears it. Found through the ordinary tool-fetching
// goal (acquire_tool), so a CE goes to their locker, a station engineer to the electrical supplies.
//
// Entry points: try_engineer_gear_round() (bot_brain.dm's idle check, every 30-60 s) assigns /datum/bot_goal/engineer_gear while anything
// engineer_gear_wanted() lists isn't worn yet. Each item is one /datum/bot_step/wear_item: worn already, carried (put on), or fetched
// with acquire_tool (the goal waits) and put on when back. wear() is also what other goals call to put a thing on.

/// How long an engineer leaves a piece of gear alone once there was none to be found.
#define BOT_GEAR_NONE_REST (20 MINUTES)
/// Trips for one piece of gear while it knows of another it can get to (wear_item): one that came back without it (a door it couldn't get
/// through, somebody else took it first) sends it on to the next place it knows of, as anybody goes, not to the rest above.
#define BOT_GEAR_TRIPS 3

/datum/bot_brain
	/// When engineer_gear_wanted() was last checked: the round-start gear check is made once in a while, not every tick.
	var/next_engineer_gear_check_time = 0
	/// Gear type -> until when it isn't looked for again, after a trip that found none. The check came round every 30-60 s and sent the Chief
	/// Engineer for the cloak the blast had burned, each time through the station's closets and toolboxes for nothing (fin1205c run10,
	/// Ollie Strand: four trips in 21 minutes).
	var/list/gear_none_until

/// Whether this bot's job is one that works live power: Station Engineer or Chief Engineer.
/datum/bot_brain/proc/is_power_engineer_job()
	var/role = work_role()
	return role == "Station Engineer" || role == "Chief Engineer"

/// What this engineer should be wearing, as list(item type = slot), in the order to fetch them.
/datum/bot_brain/proc/engineer_gear_wanted()
	. = list()
	// Security out of its lockers the same way: the full security belt (baton, cuffs, flash, spare cuffs) an officer's or the Warden's
	// locker has, and the Warden's sechailer. Nobody took anything out of them, and the Warden's locker sat full all shift (the user,
	// watching a round, 2026-11-30: "warden doesn't even take any of his stuff inside it").
	var/role = work_role()
	if(role == "Security Officer" || role == "Warden")
		.[/obj/item/storage/belt/security] = ITEM_SLOT_BELT
	if(role == "Warden")
		.[/obj/item/clothing/mask/gas/sechailer] = ITEM_SLOT_MASK
	if(!is_power_engineer_job())
		return
	// Gloves go on two hands (species can_equip()). A Chief Engineer with its arm cut off fetched its gloves, couldn't put them on and went
	// on trying, four times in eight minutes (Bot Shift night4 run5, Noel Abernathy).
	if(owner.get_num_arms(FALSE) < 2)
		if(work_role() == "Chief Engineer")
			.[/obj/item/clothing/neck/cloak/ce] = ITEM_SLOT_NECK
		return
	if(work_role() == "Chief Engineer")
		.[/obj/item/clothing/gloves/chief_engineer] = ITEM_SLOT_GLOVES //their locker's advanced insulated gloves
		.[/obj/item/clothing/neck/cloak/ce] = ITEM_SLOT_NECK
	else
		.[/obj/item/clothing/gloves/color/yellow] = ITEM_SLOT_GLOVES

/datum/bot_brain/proc/is_wearing(item_type, slot)
	var/obj/item/worn = owner.get_item_by_slot(slot)
	return istype(worn, item_type)

/// Sets the gear goal going if anything wanted isn't on yet. TRUE if it did.
/datum/bot_brain/proc/try_engineer_gear_round()
	var/list/wanted = engineer_gear_wanted()
	for(var/item_type in wanted)
		if(!is_wearing(item_type, wanted[item_type]) && LAZYACCESS(gear_none_until, item_type) <= world.time)
			return assign_goal(new /datum/bot_goal/engineer_gear())
	return FALSE

/// Putting on what the job wants (insulated gloves; the Chief Engineer's cloak; Security's belt): one wear_item step per item.
/datum/bot_goal/engineer_gear

/datum/bot_goal/engineer_gear/resolve_target(datum/bot_brain/bot)
	target = bot.owner

/datum/bot_goal/engineer_gear/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/S = new /datum/bot_strategy/engineer_gear()
	S.steps = list()
	var/list/wanted = bot.engineer_gear_wanted()
	for(var/item_type in wanted)
		if(LAZYACCESS(bot.gear_none_until, item_type) > world.time)
			continue
		var/datum/bot_step/wear_item/W = new
		W.item_type = item_type
		W.slot = wanted[item_type]
		S.steps += W
	return list(S)

/datum/bot_strategy/engineer_gear/is_feasible(datum/bot_brain/bot)
	return TRUE

/// Wear an item of item_type in slot: already worn -> done; carried -> put it on; otherwise go and
/// fetch it (pausing this goal) and put it on when back.
/datum/bot_step/wear_item
	var/item_type
	var/slot
	/// Trips made for it: another while it knows of one it can get to (BOT_GEAR_TRIPS at most), then the step gives up.
	var/fetch_tries = 0

/datum/bot_step/wear_item/execute(datum/bot_brain/bot)
	if(bot.is_wearing(item_type, slot))
		return GOAL_STEP_SUCCESS
	var/obj/item/I = bot.find_carried_tool(item_type)
	if(I)
		return bot.wear(I, slot) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
	var/obj/item/path = item_type
	var/datum/bot_goal/acquire_tool/fetch = new(item_type)
	if(fetch_tries)
		// The trip came back without it. Another it knows of and can get to (resolve_typed_target(), acquire_tool.dm: the source that just
		// failed is left alone a minute or two) is the next trip, as anybody goes on to the next place: Bot Shift night23 crew 100's
		// engineers found tech storage's pair behind a heads-only door and left gloves alone for the rest below, 20 minutes, with three
		// pairs in Engineering; crew 120's went for a pair a coworker had just taken.
		if(fetch_tries >= BOT_GEAR_TRIPS || !fetch.resolve_typed_target(bot))
			bot_log(bot, "couldn't find [initial(path.name)] anywhere I can get to")
			LAZYSET(bot.gear_none_until, item_type, world.time + BOT_GEAR_NONE_REST)
			return GOAL_STEP_FAIL
		bot_log(bot, "no [initial(path.name)] to be had there - going to another I know of")
	else
		// Only to a place it knows holds one. acquire_tool's fallback when it knows of none, a toolbox or any tool lying about, is for a
		// job that wants a tool: Bot Shift night25 crew 40's officer, no officer's locker on that map, set off for the Chief Engineer's
		// toolbox for a security belt. Asked about instead, as anybody asks.
		bot.glance_at_items()
		if(!fetch.resolve_typed_target(bot))
			bot.ask_where(item_type)
			bot_log(bot, "couldn't find [initial(path.name)] anywhere I can get to")
			LAZYSET(bot.gear_none_until, item_type, world.time + BOT_GEAR_NONE_REST)
			return GOAL_STEP_FAIL
		bot_log(bot, "going to get [initial(path.name)] to wear")
	fetch_tries++
	if(bot.suspend_goal_for(fetch))
		return GOAL_STEP_PENDING
	LAZYSET(bot.gear_none_until, item_type, world.time + BOT_GEAR_NONE_REST) //nowhere to look: the same as having looked
	return GOAL_STEP_FAIL

/// Puts on a worn item the way a player does: in hand first, then onto the body. Whatever was in
/// that slot goes into the bag, not onto the floor (the CE's black gloves, a hard hat...).
/// paced: taken up a beat after anything let go of this instant (ready_in_hand()), for a caller that has just put something down.
/datum/bot_brain/proc/wear(obj/item/I, slot, paced = FALSE)
	if(owner.get_item_by_slot(slot) == I)
		return TRUE //on already: picking it up put it straight on (stow_item(), bot_items.dm)
	if(!ready_in_hand(I, paced))
		return FALSE
	human_pause(owner)
	if(QDELETED(I) || !owner.is_holding(I)) //taken out of its hand meanwhile (on_another(), bot_items.dm)
		return FALSE
	swap_out_worn(owner.get_item_by_slot(slot), I)
	if(!owner.equip_to_slot_if_possible(I, slot, FALSE, TRUE, TRUE))
		return FALSE
	bot_log(src, "put on [I]")
	return TRUE
