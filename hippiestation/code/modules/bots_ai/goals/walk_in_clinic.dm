// A sleeper put up where people keep getting hurt (2026-12-20).
//
// A doctor who's had two people down at the same far end of the station, or whose own sleepers have gone dark, builds one more out in the public
// hallway there. It's a player's job from end to end: the board and the parts off a techfab, metal, glass and cable found, a frame put up
// against the wall and wired, and a word on the radio about where it is. After that it's everybody's. The hurt climb in and press the buttons,
// somebody bringing a casualty in stops at it, and anybody with a screwdriver and a crowbar can walk off with the parts.
//
// What the doctor goes by is what it's come across itself: patients it went to, calls for a medic it heard, people it was told it couldn't
// reach (note_trouble()). Nobody hurt far from a bed, nothing built.
//
// Entry points: the walk_in_clinic duty, and note_trouble() from the medical goals and the calls heard on the radio.

/// How far a casualty is from any working sleeper, in tiles, for the doctor to think the place wants one.
#define BOT_CLINIC_FAR 30
/// How near two casualties are to each other to count as the same trouble spot.
#define BOT_CLINIC_SPREAD 22
/// How long the doctor bears a casualty in mind.
#define BOT_CLINIC_MEMORY (35 MINUTES)
/// How long somebody with no bed to go in counts towards Medbay being full.
#define BOT_CLINIC_NO_BED_MEMORY (10 MINUTES)
/// Most of these the crew puts up in a round.
#define BOT_CLINIC_MOST 2
/// How far from the trouble the doctor will put it.
#define BOT_CLINIC_REACH 18
/// How long a colleague's building is taken at their word. They may have died halfway through it.
#define BOT_CLINIC_BUILD_TIME (15 MINUTES)
/// How long after it's up (and after each look) the doctor goes back to see how it's getting on.
#define BOT_CLINIC_LOOK_GAP (7 MINUTES)

/// Sleepers the crew has put up in a hallway: /datum/bot_clinic, whether they're still standing or not.
GLOBAL_LIST_EMPTY(bot_clinics)

/datum/bot_clinic
	/// The sleeper's spot, against a wall.
	var/turf/site
	/// Why there, for the log.
	var/why
	/// The name of whoever's building it.
	var/builder
	/// The sleeper once it's up.
	var/obj/machinery/sleeper/bed
	/// When it went up, 0 until then.
	var/built_at = 0
	/// Times the building was given up, and when it's next worth another go.
	var/give_ups = 0
	var/next_try = 0
	/// When the builder next goes back to look at it.
	var/next_look = 0
	/// Times somebody's been put in it or climbed in.
	var/used = 0
	/// When it was thought of.
	var/started_at = 0

/datum/bot_clinic/New()
	. = ..()
	started_at = world.time

/datum/bot_clinic/proc/put_up(obj/machinery/sleeper/S)
	bed = S
	built_at = world.time
	RegisterSignal(S, COMSIG_PARENT_QDELETING, PROC_REF(taken_apart))

/datum/bot_clinic/proc/taken_apart()
	SIGNAL_HANDLER
	bed = null

/// How near one has to be for somebody with nothing to patch themselves up with to go there rather than look for a kit.
#define BOT_CLINIC_HANDY 25

/datum/bot_brain
	/// When it'll next think of a sleeper the crew put up, after the last time.
	var/next_walk_in = 0
	/// People hurt away from Medbay that this doctor's come across: list(ref, turf, when, whether there was a bed for them).
	var/list/trouble_notes
	/// The sleeper it's putting up, or has put up.
	var/datum/bot_clinic/clinic

/// Somebody hurt that this doctor's gone to or heard called in, remembered by where they were. `no_bed` is for one it had no sleeper for.
/datum/bot_brain/proc/note_trouble(mob/living/carbon/human/H, no_bed = FALSE)
	if(!istype(H) || !is_medical_job())
		return
	var/turf/T = get_turf(H)
	if(!T || !(gym_run || is_station_level(T.z)))
		return
	var/who = REF(H)
	for(var/list/note as anything in trouble_notes)
		if(note[1] == who && world.time < note[3] + 10 MINUTES)
			note[4] = note[4] || no_bed
			return
	if(bot_in_medbay(H) && !no_bed)
		return
	LAZYADD(trouble_notes, list(list(who, T, world.time, no_bed)))

/// Hurt, nothing on it to treat itself with, and one of the crew's own sleepers is just along the hall: in it goes. From try_self_heal_round()
/// (goals/self_heal.dm). TRUE if it's on its way.
/datum/bot_brain/proc/try_walk_in_sleeper()
	if(owner.health >= 80 || world.time < next_walk_in || !has_headset()) //it was announced on the radio, and at 80 a sleeper calls it well
		return FALSE
	for(var/datum/bot_clinic/C as anything in GLOB.bot_clinics)
		var/obj/machinery/sleeper/S = C.bed
		if(!S || S.occupant || S.z != owner.z || get_dist(owner, S) > BOT_CLINIC_HANDY || !bot_sleeper_usable(S) || !healing_machine_is_ours(S))
			continue
		if(!bot_sleeper_dose_for(S, owner, outside = TRUE)) //goals/self_heal.dm
			continue
		next_walk_in = world.time + 3 MINUTES
		return assign_goal(new /datum/bot_goal/seek_medbay_healing())
	return FALSE

/// A call for a medic that went out over the radio, to every doctor with ears. From bot_offer_request() (bot_requests.dm).
/proc/bot_doctors_note_call(datum/bot_request/R)
	if(!istype(R.kind, /datum/bot_request_kind/medical))
		return
	var/mob/living/carbon/human/H = R.caller_ref?.resolve()
	if(!istype(H) || isarea(R.place) && get_area(H) != R.place)
		return
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(QDELETED(B.owner) || B.owner == H || B.owner.stat != CONSCIOUS || B.owner.z != H.z || (B.gym_run && get_area(B.owner) != get_area(H)))
			continue
		if(istype(B.owner.ears, /obj/item/radio/headset))
			B.note_trouble(H)

/// Whether a sleeper would do anybody any good just now: power to it, in one piece, and anybody can walk up to it.
/proc/bot_sleeper_usable(obj/machinery/sleeper/S)
	return !QDELETED(S) && !(S.stat & (BROKEN|NOPOWER|MAINT)) && !S.panel_open

/// How far a tile is from the nearest working sleeper that's Medbay's or out in a hallway.
/datum/bot_brain/proc/nearest_bed_to(turf/T)
	. = INFINITY
	for(var/obj/machinery/sleeper/S as anything in bot_instances_of(/obj/machinery/sleeper))
		if(S.z == T.z && bot_sleeper_usable(S) && healing_machine_is_ours(S))
			. = min(., get_dist(S, T))

/// Where the trouble is: list(the middle of it, why), or null. Medbay's own sleepers dead or full with people waiting comes first.
/datum/bot_brain/proc/trouble_spot()
	var/list/people_waiting = list()
	for(var/list/note as anything in trouble_notes?.Copy())
		if(world.time > note[3] + BOT_CLINIC_MEMORY)
			LAZYREMOVE(trouble_notes, list(note))
			continue
		if(note[4] && world.time < note[3] + BOT_CLINIC_NO_BED_MEMORY)
			people_waiting[note[1]] = TRUE
	if(!LAZYLEN(trouble_notes))
		return null
	var/obj/machinery/sleeper/ours
	var/working = 0
	for(var/obj/machinery/sleeper/S as anything in bot_instances_of(/obj/machinery/sleeper))
		if(S.z != owner.z || !(gym_run ? get_area(S) == get_area(owner) : istype(get_area(S), /area/medical)))
			continue
		ours = S
		working += bot_sleeper_usable(S)
	if(ours && length(people_waiting) && (!working || length(people_waiting) >= 2))
		if(nearest_bed_to(get_turf(ours)) > BOT_CLINIC_SPREAD || working)
			return list(get_turf(ours), working ? "Medbay's sleepers are full and [length(people_waiting)] people had none" : "Medbay's sleepers are dead")
	var/far = gym_run ? 8 : BOT_CLINIC_FAR
	var/turf/worst
	var/worst_count = 1
	for(var/list/note as anything in trouble_notes)
		var/turf/T = note[2]
		var/list/people = list()
		for(var/list/other as anything in trouble_notes)
			var/turf/O = other[2]
			if(O.z == T.z && get_dist(T, O) <= BOT_CLINIC_SPREAD)
				people[other[1]] = TRUE
		if(length(people) > worst_count && nearest_bed_to(T) > far)
			worst = T
			worst_count = length(people)
	return worst ? list(worst, "[worst_count] people hurt round [get_area_name(worst, TRUE)], and no sleeper near it") : null

/// Whether something could stand here without being in anybody's way: bare hallway floor against a wall, the way open in front of it and no
/// door beside it.
/datum/bot_brain/proc/hall_spot_ok(turf/open/floor/T)
	if(!istype(T) || is_blocked_turf(T, TRUE))
		return FALSE
	var/area/A = T.loc
	if(!(gym_run ? A == get_area(owner) : istype(A, /area/hallway)))
		return FALSE
	for(var/obj/O in T)
		if(isitem(O) || (O.level == 1 && (istype(O, /obj/structure/cable) || istype(O, /obj/structure/disposalpipe) || istype(O, /obj/machinery/atmospherics))))
			continue
		if(istype(O, /obj/effect)) //a stain, a decal
			continue
		return FALSE
	for(var/turf/near in range(1, T))
		if(locate(/obj/machinery/door) in near)
			return FALSE
	for(var/dir in GLOB.cardinals)
		if(!isclosedturf(get_step(T, dir)))
			continue
		var/turf/front = get_step(T, turn(dir, 180))
		var/turf/beyond = front && get_step(front, turn(dir, 180))
		if(isopenturf(front) && isopenturf(beyond) && !is_blocked_turf(front, TRUE) && !is_blocked_turf(beyond, TRUE))
			return TRUE
	return FALSE

/// The nearest good spot to the trouble that this doctor can walk to, or null.
/datum/bot_brain/proc/clinic_site(turf/middle)
	var/list/spots = list()
	for(var/turf/open/floor/T in range(BOT_CLINIC_REACH, middle))
		var/area/A = T.loc
		if(A.powered(AREA_USAGE_EQUIP) && hall_spot_ok(T))
			spots[T] = get_dist(T, middle)
	sortTim(spots, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/turf/T as anything in spots)
		if(++tries > 5)
			break
		if(gym_run || can_walk_lawfully_to(T))
			return T
	return null

/// The crew's clinic that this sleeper is, if it's one.
/proc/bot_clinic_of(obj/machinery/sleeper/S)
	for(var/datum/bot_clinic/C as anything in GLOB.bot_clinics)
		if(S && C.bed == S)
			return C

/// Somebody's in one of the crew's sleepers: counted, and said in the log.
/proc/bot_clinic_used(obj/machinery/sleeper/S, mob/living/who, datum/bot_brain/by)
	var/datum/bot_clinic/C = bot_clinic_of(S)
	if(!C)
		return
	C.used++
	bot_tally("clinic: somebody used a sleeper the crew put up")
	bot_log(by, "CLINIC: [who] in the sleeper [C.builder] put up in [get_area_name(S, TRUE)] ([C.used] so far)")

/datum/bot_duty/walk_in_clinic
	name = "putting a sleeper up where people keep getting hurt"
	tier = BOT_DUTY_WORK
	jobs = list("Medical Doctor", "Chief Medical Officer", "Virologist", "Geneticist")
	interval_min = 500
	interval_max = 1200
	priority = 3

/datum/bot_duty/walk_in_clinic/try_start(datum/bot_brain/bot)
	if(bot.owner.incapacitated() || bot_shuttle_boarding())
		return FALSE
	if(bot.clinic?.built_at)
		return look_in(bot)
	if(bot.clinic)
		if(world.time < bot.clinic.next_try)
			return FALSE
		return bot.assign_goal(new /datum/bot_goal/rebuild_machine/walk_in_clinic(bot.clinic))
	if(!LAZYLEN(bot.trouble_notes) || bot.diligence < 0.35)
		return FALSE
	var/list/others = list()
	for(var/datum/bot_clinic/other as anything in GLOB.bot_clinics)
		if(!other.built_at && world.time > other.started_at + BOT_CLINIC_BUILD_TIME)
			GLOB.bot_clinics -= other
			continue
		if(!bot.gym_run || get_area(other.site) == get_area(bot.owner))
			others += other
	if(length(others) >= BOT_CLINIC_MOST)
		return FALSE
	var/list/spot = bot.trouble_spot()
	if(!spot)
		return FALSE
	for(var/datum/bot_clinic/other as anything in others)
		if(!other.built_at || get_dist(other.site, spot[1]) <= BOT_CLINIC_FAR && !QDELETED(other.bed))
			return FALSE //a colleague's on it, and said so
	if(!bot_researched_design("sleeper"))
		bot_log_verbose(bot, "clinic: [spot[2]], but Science hasn't got the board yet")
		return FALSE
	var/turf/site = bot.clinic_site(spot[1])
	if(!site)
		bot_log_verbose(bot, "clinic: [spot[2]], but nowhere to stand one")
		return FALSE
	var/datum/bot_clinic/C = new
	C.site = site
	C.why = spot[2]
	C.builder = bot.owner.real_name
	if(!bot.assign_goal(new /datum/bot_goal/rebuild_machine/walk_in_clinic(C)))
		return FALSE
	bot.clinic = C
	GLOB.bot_clinics += C
	bot_log(bot, "CLINIC: [C.why] - putting a sleeper up in [get_area_name(site, TRUE)] at [bot_coord(site)]")
	bot_tally("clinic: started")
	bot.telemetry_event("clinic_start", list("why" = C.why, "where" = get_area_name(site, TRUE)))
	if(!bot.gym_scripted)
		bot.say_after_typing(":m " + pick("We keep getting people hurt round [get_area_name(spot[1], TRUE)]. I'm putting a sleeper up there.", "I'm going to build a sleeper over in [get_area_name(site, TRUE)], it's miles from here if you're bleeding."))
	return TRUE

/// Back to see how it's getting on, every few minutes: somebody in it is seen to, and if it's gone the station hears about it.
/datum/bot_duty/walk_in_clinic/proc/look_in(datum/bot_brain/bot)
	var/datum/bot_clinic/C = bot.clinic
	if(world.time < C.next_look)
		return FALSE
	C.next_look = world.time + BOT_CLINIC_LOOK_GAP
	return bot.assign_goal(new /datum/bot_goal/look_in_on_clinic(C))

/datum/bot_goal/look_in_on_clinic
	lawful = TRUE
	doing = "checking on the sleeper I put up"
	var/datum/bot_clinic/clinic

/datum/bot_goal/look_in_on_clinic/New(datum/bot_clinic/C)
	. = ..()
	clinic = C
	target = C.site

/datum/bot_goal/look_in_on_clinic/resolve_target(datum/bot_brain/bot)
	return

/datum/bot_goal/look_in_on_clinic/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to())
	return list(S)

/datum/bot_goal/look_in_on_clinic/on_success(datum/bot_brain/bot)
	var/obj/machinery/sleeper/S = clinic.bed
	if(!QDELETED(S) && get_dist(S, clinic.site) <= 1)
		var/mob/living/carbon/human/H = S.occupant
		if(istype(H) && H.stat != DEAD)
			bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, run_sleeper_for), S, H)) //bot_claims.dm
		return
	if(locate(/obj/structure/frame/machine) in clinic.site)
		return //in pieces on the spot: Engineering puts wrecks back (goals/engineering_projects.dm)
	// Gone. It says so, and if people go on getting hurt there it's free to build another.
	bot_log(bot, "CLINIC: the sleeper in [get_area_name(clinic.site, TRUE)] is gone ([clinic.used] used it)")
	bot_tally("clinic: gone when the doctor came back")
	bot.clinic = null
	if(!bot.gym_scripted)
		bot.say_after_typing(";" + pick("Who's nicked the sleeper out of [get_area_name(clinic.site, TRUE)]? People were using that.", "Somebody's walked off with my sleeper in [get_area_name(clinic.site, TRUE)]. Very funny. Put it back."))

// ---------------------------------------------------------------------------------------------
// The building of it
// ---------------------------------------------------------------------------------------------

/// What it takes, in the order it's got together: what, how many, and the design to print if the techfab has it.
GLOBAL_LIST_INIT(bot_clinic_parts, list(
	list(/obj/item/circuitboard/machine/sleeper, 1, "sleeper"),
	list(/obj/item/stock_parts/matter_bin, 1, "basic_matter_bin"),
	list(/obj/item/stock_parts/manipulator, 1, "micro_mani"),
	list(/obj/item/stack/cable_coil, 6, "cable_coil"),
	list(/obj/item/stack/sheet/glass, 2, null),
	list(/obj/item/stack/sheet/metal, 5, null)))

/// A frame put up and filled the way Engineering rebuilds one (rebuild_machine, goals/engineering_projects.dm), with everything brought along.
/datum/bot_goal/rebuild_machine/walk_in_clinic
	doing = "putting a sleeper up in the hallway"
	var/datum/bot_clinic/clinic
	/// What it's been after, and how many times.
	var/list/looked_for

/datum/bot_goal/rebuild_machine/walk_in_clinic/New(datum/bot_clinic/C)
	. = ..(null)
	clinic = C
	site = C.site
	target = C.site
	result_type = /obj/machinery/sleeper
	result_name = "sleeper"

/datum/bot_goal/rebuild_machine/walk_in_clinic/resolve_target(datum/bot_brain/bot)
	target = (locate(/obj/structure/frame/machine) in site) || (locate(/obj/machinery/sleeper) in site) || site

/datum/bot_goal/rebuild_machine/walk_in_clinic/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/rebuild_machine/S = new
	S.steps = list(new /datum/bot_step/take_tool/screwdriver(), new /datum/bot_step/take_tool/wrench(), new /datum/bot_step/staged(), new /datum/bot_step/paced/rebuild_machine())
	return list(S)

/datum/bot_goal/rebuild_machine/walk_in_clinic/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/obj/structure/frame/machine/frame = locate() in site
	switch(step.stage)
		if("start")
			// The small bits in the bag and the sheets in the hands. With a full bag it swapped a manipulator for a stack of metal and back
			// until it gave up (Bot Shift cp1 run3, Ash Kowalski).
			for(var/obj/item/I in H.held_items)
				if(istype(I, /obj/item/stack/sheet) || !(is_part(I) || istype(I, /obj/item/wrench) || istype(I, /obj/item/screwdriver)))
					continue
				if(bot.bag_part(I, GLOB.bot_clinic_parts))
					return step.again(bot, 3)
			for(var/list/part as anything in GLOB.bot_clinic_parts)
				if(has_part(bot, part, frame))
					continue
				return get_part(bot, step, part)
			// It put the wrench down to pick the glass up and got to the frame without it, four times over (Bot Shift cp11 run2, Jesse Okafor)
			for(var/tool in list(/obj/item/wrench, /obj/item/screwdriver))
				if(!bot.find_carried_tool(tool))
					return get_part(bot, step, list(tool, 1, null))
			step.stage = "walk"
			step.tries = 0
			return step.again(bot, 1)
		if("walk")
			if(!frame && is_blocked_turf(site, TRUE)) //somebody's put a crate there since
				var/turf/other = bot.clinic_site(site)
				if(!other)
					return GOAL_STEP_FAIL
				clinic.site = other
				site = other
				target = other
			if(get_dist(H, site) > 1)
				return step.go_to(bot, site)
			step.stage = "frame"
			return step.again(bot, 2)
		if("frame")
			if(frame)
				target = frame
				return GOAL_STEP_SUCCESS
			if(get_turf(H) != site)
				if(!H.Move(site, get_dir(H, site)) && ++step.tries > 6)
					return GOAL_STEP_FAIL
				return step.again(bot, 5)
			frame = bot.build_frame_here()
			if(!frame)
				return ++step.tries > 8 ? GOAL_STEP_FAIL : step.again(bot, 10)
			bot_log(bot, "CLINIC: the frame's up")
			target = frame
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// Whether a part's on it already, or in the frame.
/datum/bot_goal/rebuild_machine/walk_in_clinic/proc/has_part(datum/bot_brain/bot, list/part, obj/structure/frame/machine/frame)
	var/path = part[1]
	if(frame)
		if(ispath(path, /obj/item/stack/sheet/metal) || (frame.circuit && ispath(path, /obj/item/circuitboard)))
			return TRUE
		if(frame.state == 3 && frame.req_components && !(frame.req_components[path] > 0))
			return TRUE
	if(ispath(path, /obj/item/stack))
		return !!bot.carried_stack(path, part[2])
	return !!bot.find_carried_tool(path)

/datum/bot_goal/rebuild_machine/walk_in_clinic/proc/is_part(obj/item/I)
	for(var/list/part as anything in GLOB.bot_clinic_parts)
		if(istype(I, part[1]))
			return TRUE
	return FALSE

/// Something in its hand into a pocket or the bag, and with the bag full the smallest things it doesn't need for the job come out for it, the
/// way a chemist makes room for a brew (bag_brew_part(), goals/chem_lab.dm). TRUE if it's put away.
/datum/bot_brain/proc/bag_part(obj/item/I, list/parts)
	if(put_away(I, allow_equip = FALSE))
		return TRUE
	for(var/slot in list(ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET))
		if(!owner.get_item_by_slot(slot) && owner.equip_to_slot_if_possible(I, slot, FALSE, TRUE))
			return TRUE
	var/obj/item/storage/bag = worn_bag() //goals/clear_bag.dm
	var/datum/component/storage/room = bag?.GetComponent(/datum/component/storage)
	if(!room || I.w_class > room.max_w_class)
		return FALSE
	var/taken_out = 0
	// Junk first. Then its medicine too: a doctor with nothing but kit in the bag held on to the cable, and set it down each time it picked the
	// metal up (Bot Shift cp8 run3, Emery Haldane).
	for(var/spare_kit in list(FALSE, TRUE))
		for(var/size in WEIGHT_CLASS_TINY to WEIGHT_CLASS_NORMAL)
			for(var/obj/item/junk in bag)
				if(junk.w_class != size || traitor_keeps_hold_of(junk) || bot_keeps_in_hand(junk) || is_tool_or_toolbox(junk) || istype(junk, /obj/item/storage/box))
					continue
				if(!spare_kit && (keeps_for_brew(junk) || istype(junk, /obj/item/storage/firstaid)))
					continue
				var/needed = FALSE
				for(var/list/part as anything in parts)
					needed = needed || istype(junk, part[1])
				if(needed)
					continue
				human_pause(bag)
				if(QDELETED(I) || !(I in owner.held_items))
					return FALSE
				if(QDELETED(junk) || junk.loc != bag || !SEND_SIGNAL(bag, COMSIG_TRY_STORAGE_TAKE, junk, owner.drop_location()))
					continue
				bot_log(src, "taking [junk] out of the bag to make room for [I]")
				if(put_away(I, allow_equip = FALSE))
					return TRUE
				if(++taken_out >= 4)
					return FALSE
	return FALSE

/// A techfab it can get to with this many sheets of something in the stores and nobody's hold on them.
/datum/bot_brain/proc/lathe_with_sheets(mat, sheets)
	for(var/obj/machinery/rnd/production/L as anything in bot_instances_of(/obj/machinery/rnd/production))
		if(QDELETED(L) || L.z != owner.z || (L.stat & (BROKEN|NOPOWER)) || (L.requires_console && !L.linked_console))
			continue
		var/datum/component/material_container/stores = L.materials?.mat_container
		if(!stores || L.materials.on_hold() || !stores.has_materials(list("[mat]" = sheets * MINERAL_MATERIAL_AMOUNT)))
			continue
		if(gym_run ? get_area(L) == get_area(owner) : can_walk_lawfully_to(L))
			return L

/// Off to get one part: one lying on a techfab, one printed, or one found about the place. The building's off if there's none to be had.
/datum/bot_goal/rebuild_machine/walk_in_clinic/proc/get_part(datum/bot_brain/bot, datum/bot_step/staged/step, list/part)
	var/path = part[1]
	var/obj/item/what = path
	var/times = LAZYACCESS(looked_for, path)
	LAZYSET(looked_for, path, times + 1)
	if(times >= 7)
		bot_log(bot, "CLINIC: no [initial(what.name)] to be had")
		return GOAL_STEP_FAIL
	step.tries = 0
	// Sheets come out of the techfab's stores: the Eject button on its materials page
	var/mat = ispath(path, /obj/item/stack/sheet/metal) ? MAT_METAL : (ispath(path, /obj/item/stack/sheet/glass) ? MAT_GLASS : null)
	var/obj/machinery/rnd/production/stores = mat && bot.lathe_with_sheets(mat, 5)
	if(stores)
		if(!bot.owner.Adjacent(stores))
			looked_for[path] = times //the walk there isn't a go at it
			return step.go_to(bot, stores)
		var/obj/item/stack/sheet/out = locate(path) in stores.drop_location()
		if(out?.amount >= part[2])
			return step.fetch(bot, out)
		bot.human_pause(stores)
		if(!QDELETED(stores) && bot.owner.Adjacent(stores))
			bot.owner.face_atom(stores)
			bot.telemetry_ui_action(stores, "eject 5 [initial(what.name)]")
			usr = bot.owner
			stores.Topic(null, list("ejectsheet" = mat, "eject_amt" = "5"))
			bot_log(bot, "CLINIC: took 5 [initial(what.name)] out of [stores]")
		return step.again(bot, 5)
	var/datum/design/D = part[3] && bot_researched_design(part[3])
	if(D)
		for(var/obj/machinery/rnd/production/L as anything in bot_instances_of(/obj/machinery/rnd/production))
			if(L.z != bot.owner.z || (bot.gym_run && get_area(L) != get_area(bot.owner)))
				continue
			for(var/obj/item/I in get_turf(L))
				if(istype(I, path) && !bot.taken_by_another(I) && (bot.gym_run || bot.can_walk_lawfully_to(L)))
					return step.fetch(bot, I)
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = path
	get.lawful = TRUE
	get.lawful_tries = 16
	get.min_amount = ispath(path, /obj/item/stack) ? part[2] : 0
	get.doing = "getting [initial(what.name)] for a sleeper"
	if(D) //a few pence of metal at the techfab, before somebody else's parts
		var/obj/machinery/rnd/production/L = bot.lathe_for(D) //goals/powergame.dm
		if(L && bot.suspend_goal_for(new /datum/bot_goal/print_design/for_clinic(L, D, ispath(path, /obj/item/stack) ? part[2] : 1)))
			return GOAL_STEP_PENDING
		if(ispath(path, /obj/item/circuitboard))
			bot_log(bot, "CLINIC: no techfab I can get to will print the board")
			return GOAL_STEP_FAIL
	return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : step.again(bot, 2 SECONDS)

/datum/bot_goal/print_design/for_clinic
	doing = "printing parts for a sleeper"

/datum/bot_goal/print_design/for_clinic/on_success(datum/bot_brain/bot)
	return

/datum/bot_goal/print_design/for_clinic/on_give_up(datum/bot_brain/bot)
	return

/// A machine frame on the tile it's standing on, out of five sheets of metal and the metal's own menu. It takes a few seconds.
/datum/bot_brain/proc/build_frame_here()
	var/obj/item/stack/S = carried_stack(/obj/item/stack/sheet/metal, 5)
	if(!S || !ready_in_hand(S, TRUE))
		return null
	var/index = 0
	for(var/i in 1 to length(S.recipes))
		var/datum/stack_recipe/R = S.recipes[i]
		if(istype(R) && R.result_type == /obj/structure/frame/machine)
			index = i
			break
	if(!index)
		return null
	human_pause(S)
	if(QDELETED(S) || owner.get_active_held_item() != S)
		return null
	usr = owner //the menu goes by whoever clicked it
	S.Topic(null, list("make" = "[index]", "multiplier" = "1"))
	return locate(/obj/structure/frame/machine) in owner.loc

/datum/bot_goal/rebuild_machine/walk_in_clinic/on_success(datum/bot_brain/bot)
	var/obj/machinery/sleeper/S = locate() in site
	clinic.put_up(S)
	clinic.next_look = world.time + BOT_CLINIC_LOOK_GAP
	bot_log(bot, "CLINIC: the sleeper's up in [get_area_name(site, TRUE)] at [bot_coord(site)]")
	bot_tally("clinic: finished")
	bot.telemetry_event("clinic_built", list("where" = get_area_name(site, TRUE)))
	if(!bot.gym_scripted)
		bot.say_after_typing(";" + pick("There's a sleeper in [get_area_name(site, TRUE)] now. If you're hurt down there, climb in and press the buttons.", "I've put a sleeper up in [get_area_name(site, TRUE)]. Anyone can use it, saves you the walk to Medbay."))

/datum/bot_goal/rebuild_machine/walk_in_clinic/on_give_up(datum/bot_brain/bot)
	clinic.give_ups++
	clinic.next_try = world.time + 3 MINUTES
	bot_log(bot, "CLINIC: stopped building ([clinic.give_ups])")
	if(clinic.give_ups < 4)
		return
	bot_tally("clinic: given up for good")
	GLOB.bot_clinics -= clinic
	bot.clinic = null
	bot.trouble_notes = null

#undef BOT_CLINIC_FAR
#undef BOT_CLINIC_SPREAD
#undef BOT_CLINIC_MEMORY
#undef BOT_CLINIC_NO_BED_MEMORY
#undef BOT_CLINIC_MOST
#undef BOT_CLINIC_REACH
#undef BOT_CLINIC_LOOK_GAP
#undef BOT_CLINIC_HANDY
#undef BOT_CLINIC_BUILD_TIME

// The board has been in Hippie's designs all along with no research that gives it, so nobody could print one.
/datum/techweb_node/biotech/New()
	. = ..()
	design_ids += "sleeper"
