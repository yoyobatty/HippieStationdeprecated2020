// The HoP's paperwork (jobs scope wave 2 task 21). A transfer or an access change at the HoP's console left no record: a player HoP
// writes it up and files it, and an ID that turns up with access nobody remembers giving can be looked up. Once a few minutes have
// gone by after one, the HoP:
//
//  - takes a sheet off the paper bin in its office, and a pen (its own, or the desk's)
//  - writes the change down, one line each, in the paper's window with the pen in hand (paper ui_act "write")
//  - stamps it with the HoP's stamp, if the office has one
//  - files it in the filing cabinet, or leaves it on the desk if there's none, and puts the pen and stamp back where they were
//
// Entry points: the hop_paperwork duty, and note_paperwork() (called from bot_hopping.dm when the HoP transfers or re-ranks
//   somebody at the ID console).

/datum/bot_brain
	/// Lines for the next filing, from the HoP's console (bot_hopping.dm)
	var/list/paperwork_due
	/// When the first of them was done
	var/paperwork_since = 0

/// Adds a line to the HoP's pile of paperwork to file once enough time's gone by (hop_paperwork.dm).
/datum/bot_brain/proc/note_paperwork(line)
	if(!LAZYLEN(paperwork_due))
		paperwork_since = world.time
	LAZYADD(paperwork_due, "[station_time_timestamp("hh:mm")] - [line]")

/// The HoP's office, or the gym arena in a test.
/datum/bot_brain/proc/hop_office_area()
	if(gym_run)
		return get_area(owner)
	for(var/area/crew_quarters/heads/hop/A in GLOB.sortedAreas)
		if(A.z == my_z())
			return A
	return null

/// The first of `type` lying in `A` (not carried).
/proc/bot_first_in_area(area/A, type)
	for(var/turf/T in A)
		var/atom/movable/AM = locate(type) in T
		if(AM)
			return AM
	return null

/datum/bot_duty/hop_paperwork
	name = "doing the paperwork"
	jobs = list("Head of Personnel")
	tier = BOT_DUTY_WORK
	priority = 12
	interval_min = 300
	interval_max = 600

/// The duty "doing the paperwork" (bot_duties.dm): asked while the bot is idle, every 30 s to 60 s. Starts the goal when there is
/// something to do and returns TRUE if it did.
/datum/bot_duty/hop_paperwork/try_start(datum/bot_brain/bot)
	if(!LAZYLEN(bot.paperwork_due) || bot.state != BOT_STATE_WANDER)
		return FALSE
	if(!bot.gym_run && world.time < bot.paperwork_since + 3 MINUTES)
		return FALSE //a few at a time, not each one as it's done
	var/area/A = bot.hop_office_area()
	var/obj/item/paper_bin/bin = A && bot_first_in_area(A, /obj/item/paper_bin)
	if(!bin || !bin.total_paper || !bot.can_walk_lawfully_to(bin))
		return FALSE
	var/obj/item/pen/pen = bot.find_carried_tool(/obj/item/pen) || bot_first_in_area(A, /obj/item/pen)
	if(!pen)
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/hop_paperwork(bin, pen, bot_first_in_area(A, /obj/item/stamp/hop), bot_first_in_area(A, /obj/structure/filingcabinet)))

/datum/bot_goal/hop_paperwork
	lawful = TRUE
	doing = "doing the paperwork"
	holds_for_calls = TRUE
	var/obj/item/paper_bin/bin
	var/obj/item/pen/pen
	var/obj/item/stamp/stamp
	var/obj/structure/filingcabinet/cabinet
	var/obj/item/paper/sheet
	/// Where the desk's pen and stamp were, to go back
	var/turf/pen_from
	var/turf/stamp_from
	var/list/lines

/datum/bot_goal/hop_paperwork/New(obj/item/paper_bin/B, obj/item/pen/P, obj/item/stamp/S, obj/structure/filingcabinet/C)
	. = ..()
	bin = B
	pen = P
	stamp = S
	cabinet = C
	target = B

/// The ways of going about "doing the paperwork", tried in order (bot_goals.dm); built from: staged.
/datum/bot_goal/hop_paperwork/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/// Runs when "doing the paperwork" is given up on, to clean up after it.
/datum/bot_goal/hop_paperwork/on_give_up(datum/bot_brain/bot)
	put_things_back(bot)
	if(!QDELETED(sheet) && (sheet in bot.owner.held_items))
		bot.set_down(sheet)

/// The desk's pen and stamp back where they lay: on their table with a click, as they were picked off it.
/datum/bot_goal/hop_paperwork/proc/put_things_back(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	for(var/obj/item/I in list(pen, stamp))
		var/turf/from = I == pen ? pen_from : stamp_from
		if(QDELETED(I) || !from || !(I in H.GetAllContents()))
			continue
		var/obj/structure/table/T = locate() in from
		if(T && H.Adjacent(T) && bot.ready_in_hand(I))
			bot.use_item_on(I, T)
		else if(I in H.held_items)
			bot.stow_item(I)

/// The work of "doing the paperwork", a stage (step.stage) a call - start, sheet, write, stamp, file, tidy: returns step.again()
/// to come back in a moment, GOAL_STEP_SUCCESS or GOAL_STEP_FAIL.
/datum/bot_goal/hop_paperwork/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	switch(step.stage)
		if("start")
			// The pen first: its own, or off the desk
			if(QDELETED(pen))
				return GOAL_STEP_FAIL
			if(!(pen in H.GetAllContents()))
				pen_from = get_turf(pen)
				return step.fetch(bot, pen)
			if(!QDELETED(stamp) && !(stamp in H.GetAllContents()) && isturf(stamp.loc) && get_dist(H, stamp) <= 10)
				stamp_from = get_turf(stamp)
				return step.fetch(bot, stamp)
			step.tries = 0
			step.stage = "sheet"
			return step.again(bot, 5)
		if("sheet")
			if(QDELETED(bin) || !bin.total_paper)
				return GOAL_STEP_FAIL
			if(!H.Adjacent(bin))
				return step.go_to(bot, bin)
			// A hand free for the sheet: the stamp in the bag a moment, the pen kept
			if(!QDELETED(stamp) && (stamp in H.held_items))
				bot.stow_item(stamp)
			if(H.get_active_held_item() && H.get_inactive_held_item() && !bot.make_hand_free())
				return GOAL_STEP_FAIL
			if(H.get_active_held_item())
				H.swap_hand()
			bot.use_atom(bin) //paper_bin attack_hand(): a sheet into the hand
			sheet = locate() in H.held_items
			if(!sheet)
				return GOAL_STEP_FAIL
			bot.human_pause(bin)
			step.stage = "write"
			return step.again(bot, 1 SECONDS)
		if("write")
			if(QDELETED(sheet) || QDELETED(pen))
				return GOAL_STEP_FAIL
			if(!bot.ready_in_hand(pen) || H.get_active_held_item() != pen)
				return GOAL_STEP_FAIL
			lines = bot.paperwork_due?.Copy()
			if(!length(lines))
				return GOAL_STEP_FAIL
			var/text = "\[b\]Changes at the HoP's console\[/b\]\n" + jointext(lines, "\n") + "\n\nSigned, \[sign\]"
			bot.press(sheet, "write", list("text" = text)) //the paper's window, the pen in hand (paperwork_tgui.dm)
			if(!length(sheet.info))
				return GOAL_STEP_FAIL
			sheet.name = "paper - 'ID changes'"
			bot.human_pause(sheet)
			bot_log(bot, "PAPERWORK: wrote up [length(lines)] change\s")
			step.stage = "stamp"
			return step.again(bot, rand(10, 20))
		if("stamp")
			if(QDELETED(sheet))
				return GOAL_STEP_FAIL
			if(!QDELETED(stamp) && (stamp in H.GetAllContents()) && bot.ready_in_hand(stamp))
				bot.use_tool_on(stamp, sheet) //paper attackby(): the stamp on it
			step.tries = 0
			step.stage = "file"
			return step.again(bot, 5)
		if("file")
			if(QDELETED(sheet))
				return GOAL_STEP_FAIL
			var/atom/into = cabinet
			if(QDELETED(cabinet))
				into = locate(/obj/structure/table) in orange(1, bin)
			if(!into)
				return GOAL_STEP_FAIL
			if(!H.Adjacent(into))
				return step.go_to(bot, into)
			if(!bot.ready_in_hand(sheet))
				return GOAL_STEP_FAIL
			bot.use_item_on(sheet, into) //filingcabinet attackby(): in a drawer
			if(sheet in H.GetAllContents())
				return GOAL_STEP_FAIL
			for(var/line in lines)
				LAZYREMOVE(bot.paperwork_due, line)
			bot_log(bot, "PAPERWORK: [length(lines)] change\s filed in [into][LAZYLEN(sheet.stamped) ? ", stamped" : ""]")
			bot_tally("paperwork filed")
			step.tries = 0
			step.stage = "tidy"
			return step.again(bot, 5)
		if("tidy")
			put_things_back(bot) //whatever's beside it goes down
			for(var/obj/item/I in list(pen, stamp))
				var/turf/from = I == pen ? pen_from : stamp_from
				if(!QDELETED(I) && from && (I in H.GetAllContents()) && !H.Adjacent(from) && step.tries < 6)
					return step.go_to(bot, from)
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL
