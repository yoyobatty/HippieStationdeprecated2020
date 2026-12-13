// Bot telemetry - records what a bot's BODY does, not just what its brain decides.
//
// The decision log (bot_log) says "prying the door open"; it can't say whether the jaws of life
// were in hand, how long the bot then stood there, or where items physically went. This records
// that ground truth so behaviour can be judged the way a watching player would judge it:
//
//  - a sample of every bot every half second: position, facing, tiles moved, goal/step, both
//    hands, the action in progress (covers do_afters), urgency, health
//  - an event for every pickup, drop, stow and equip, captured on the body itself (put_in_hand,
//    doUnEquip, equip_to_slot), so no code path can move items unseen - with where the item came
//    from and how far away it was
//  - an event for every interaction (use_item_on / use_atom), with where the item was beforehand
//  - "shortcut" events at the places the bot calls an engine proc directly instead of clicking
//    (try_to_crowbar, attack_self...), recording whether the item was actually in hand
//  - idle events: stretches of 3s+ with no movement, no action and no event
//  - goal start/success/give-up
//
// Output: data/logs/<round>/bot_telemetry.jsonl.zst, one JSON object per line, zstd-compressed by the log writer's thread (24 times
// smaller; plain bot_telemetry.jsonl when rust_g writes the logs, see __HELPERS/log_writer.dm). Samples are whole lines, the same
// fields every time: leaving out what hadn't changed cost the game more than it saved (5.8 us a sample against 3.9 measured,
// 2026-11-10), and the compression takes the repeats out anyway.
// Read it with: tools/bot_gym/analyze_telemetry.py <round dir or file>, or tools/bot_gym/logread.py

#define BOT_TELEMETRY_SAMPLE_INTERVAL 5 //deciseconds
#define BOT_TELEMETRY_IDLE_THRESHOLD 30 //deciseconds without movement, action or event
#define BOT_TELEMETRY_IDLE_LABEL_HOLD 15 //deciseconds a goal, state or pursuit has to last in a stretch to be what the stretch is written down as

GLOBAL_LIST_EMPTY(bot_brains)
GLOBAL_VAR_INIT(bot_telemetry_running, FALSE)
GLOBAL_VAR(bot_telemetry_log)
/// Whether the sampler writes its twice-a-second lines: not in a Bot Gym (telemetry_sample()) unless bot-gym-samples is set.
GLOBAL_VAR_INIT(bot_telemetry_samples, !(BOT_GYM_PARAMETER in world.params) || ("bot-gym-samples" in world.params))

/datum/bot_brain
	/// What the bot is doing right now that isn't walking - set around interactions, so samples
	/// taken mid do_after show the bot as busy, not idle.
	var/telemetry_action
	var/telemetry_action_start = 0
	var/turf/telemetry_last_turf
	/// Last time the bot moved, acted or produced an event.
	var/telemetry_last_activity = 0
	var/telemetry_idle_since = 0
	/// What the bot was doing while it stood still: sat in a chair at any point of the stretch, and the first thing it was waiting for
	/// ("asked", a duty's name, "hangout"). The idle event reports these from the stretch, not from the moment it ends: a bot that sat
	/// at its desk for four minutes and was up on a new goal when the stretch closed was written down as stood about with a goal
	/// (idle_scan.py's "visit_department stood 273 s" was a Cargo Technician sat in the Cargo Office).
	var/telemetry_idle_sat = FALSE
	var/telemetry_idle_why
	/// What the bot's goal, state and pursuit were for the stretch (telemetry_sample() works them out), not what they were when it closed:
	/// a desk sitting that a round ended was written as "job_round, follow pursuit, 256 s idle" (idle_scan.py's "stood at a hangout").
	var/telemetry_idle_goal
	var/telemetry_idle_state
	var/telemetry_idle_pursuit
	/// What the latest idle sample saw, and since when; it becomes the label above once it has lasted BOT_TELEMETRY_IDLE_LABEL_HOLD.
	var/telemetry_idle_seen_goal
	var/telemetry_idle_seen_state
	var/telemetry_idle_seen_pursuit
	var/telemetry_idle_seen_at = 0
	var/telemetry_idle_labelled_at = 0
	/// The last idle event written (the list its log line was made from), for the Bot Gym to read back: a gym's log is a file nobody reads.
	var/list/telemetry_last_idle
	/// The last sample it was down, asleep or dead on: a stretch of lying in crit isn't one of standing frozen (idle_scan.py counted 300 s ones).
	var/telemetry_down_at = 0
	/// Believability counters, summarised by the Bot Gym. Keys: see telemetry_flag().
	var/list/telemetry_flags
	var/telemetry_last_pickup_time = -100
	/// What it took then, and from where, for the log line of a click in the same instant
	var/telemetry_last_pickup_what
	/// When it last let go of something it held (put away, set down): the next thing it takes comes a beat later (hand_beat(), bot_human.dm)
	var/telemetry_last_release_time = -100
	/// What it let go of then, and the machine it went into if it went into one (telemetry_release_unseen())
	var/datum/weakref/telemetry_last_release_item
	var/datum/weakref/telemetry_last_release_into
	/// What telemetry_clicked() measured for the click in progress, until its event is written.
	var/list/telemetry_click

// ---------------------------------------------------------------------------------------------
// Lifecycle
// ---------------------------------------------------------------------------------------------

/// Whether this round writes bot_telemetry.jsonl. Test runs do (their checks read it). A live round only does with BOT_TELEMETRY,
/// or with PLAYER_LOG_CKEY set, since that player's log is only any use beside the bots'. Otherwise it's ~53 MB a 20-bot round
/// and the sampler's 2-3% of the server for files nobody reads. Events still reach the Bot Crew monitor (bot_crew_monitor.dm).
/proc/bot_telemetry_wanted()
	if("bot-telemetry-off" in world.params) // a test round as a live server runs it, for measuring what the telemetry costs
		return FALSE
	if((BOT_GYM_PARAMETER in world.params) || (BOT_SHIFT_PARAMETER in world.params) || ("bot-mode" in world.params))
		return TRUE
	return CONFIG_GET(flag/bot_telemetry) || length(CONFIG_GET(string/player_log_ckey))

/datum/bot_brain/New(mob/living/carbon/human/new_owner)
	. = ..()
	GLOB.bot_brains += src
	telemetry_last_activity = world.time
	if(!GLOB.bot_telemetry_running && bot_telemetry_wanted())
		GLOB.bot_telemetry_running = TRUE
		GLOB.bot_telemetry_log = hippie_log_compressed("[GLOB.log_directory]/bot_telemetry.jsonl")
		INVOKE_ASYNC(GLOBAL_PROC, GLOBAL_PROC_REF(bot_telemetry_loop))
	telemetry_event("spawn", list("job" = owner?.mind?.assigned_role))
	GLOB.bot_watch.start() //bot_watch.dm: bots who probably should be doing something, flagged as it happens

/datum/bot_brain/Destroy()
	GLOB.bot_brains -= src
	return ..()

/proc/bot_telemetry_loop()
	while(TRUE)
		for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
			if(QDELETED(B) || QDELETED(B.owner) || B.gym_frozen) //gym_frozen: its Bot Gym run is over (gym/bot_gym.dm)
				continue
			if(B.owner.stat == DEAD) //a corpse says the same thing twice a second, and that was 46% of a round where everybody died
				B.telemetry_touch()
			else
				B.telemetry_sample()
		// A test round's checks (Bot Gym tells, Bot Shift idle stretches) read it at this rate; reading back a live round doesn't need
		// it, and it was 2-3% of the server's time there.
		sleep(GLOB.bot_ai_test_round ? BOT_TELEMETRY_SAMPLE_INTERVAL : BOT_TELEMETRY_SAMPLE_INTERVAL * 2)

// ---------------------------------------------------------------------------------------------
// Writing
// ---------------------------------------------------------------------------------------------

/// A type's path without the usual start ("/datum/bot_goal/repair_hull" -> "repair_hull"). Worked out once a type: it was a
/// search for six prefixes, three or four times a sample and once an event, 1.4 s of a shift's server time (2026-11-10).
/proc/bot_telemetry_short(path)
	if(!path)
		return ""
	var/static/list/known = list()
	. = known[path]
	if(!isnull(.))
		return
	var/text = "[path]"
	. = text
	for(var/prefix in list("/datum/bot_goal/", "/datum/bot_strategy/", "/datum/bot_step/", "/obj/item/", "/obj/structure/", "/obj/machinery/"))
		if(findtext(text, prefix) == 1)
			. = copytext(text, length(prefix) + 1)
			break
	known[path] = .

/datum/bot_brain/proc/telemetry_write(list/record)
	if(!GLOB.bot_telemetry_log)
		return
	record["t"] = world.time
	record["b"] = owner ? owner.real_name : "?"
	WRITE_LOG(GLOB.bot_telemetry_log, json_encode(record))

/// An event line (pickup, goal_start, sit...) with where and what it was on, and a touch: an event is activity, so it isn't a freeze.
/// `touch` FALSE for a line about the bot that isn't its doing (the watch's notes).
/datum/bot_brain/proc/telemetry_event(kind, list/fields, touch = TRUE)
	var/list/record = list("k" = "e", "ev" = kind)
	if(fields)
		record += fields
	var/turf/T = get_turf(owner)
	if(T)
		record["x"] = T.x
		record["y"] = T.y
		record["z"] = T.z
	record["g"] = bot_telemetry_short(current_goal?.type)
	record["step"] = current_strategy && current_step_index ? bot_telemetry_short(current_strategy.steps[min(current_step_index, length(current_strategy.steps))]?.type) : null
	telemetry_write(record)
	if(touch)
		telemetry_touch()

/// Notes that it did something just now (moved, acted, produced an event): the idle clock starts again from here.
/datum/bot_brain/proc/telemetry_touch()
	telemetry_last_activity = world.time

/// Counts a believability tell (tool_not_in_hand, idle_3s, pickup_burst...) and writes where it came from to the trace. The Bot Gym fails a run on the forbidden ones.
/datum/bot_brain/proc/telemetry_flag(flag)
	LAZYSET(telemetry_flags, flag, LAZYACCESS(telemetry_flags, flag) + 1)
	// Where it came from, in the trace: tools/bot_gym/tell_sources.py counts them by goal and step
	var/datum/bot_step/step = (current_strategy && current_step_index) ? LAZYACCESS(current_strategy.steps, current_step_index) : null
	bot_log_verbose(src, "tell: [flag] in [current_goal ? current_goal.type : "no goal"] at [step ? step.type : "no step"]")

/// Where an item is relative to the bot, as a player would see it.
/datum/bot_brain/proc/telemetry_item_where(obj/item/I)
	return bot_item_where(owner, I)

/proc/bot_item_where(mob/owner, obj/item/I)
	if(!I || QDELETED(I))
		return "none"
	if(I == owner.get_active_held_item())
		return "active_hand"
	if(I == owner.get_inactive_held_item())
		return "inactive_hand"
	if(I.loc == owner)
		return "worn"
	if(I.loc && I.loc.loc == owner)
		return "carried:[bot_telemetry_short(I.loc.type)]" //in the bot's own backpack/belt/pocket storage
	if(isturf(I.loc))
		return "floor"
	return "in:[bot_telemetry_short(I.loc?.type)]"

/// Target position and whether the bot is facing it - a player's click always turns them toward what they click.
/datum/bot_brain/proc/telemetry_target_fields(atom/A)
	var/turf/TT = get_turf(A)
	var/turf/me = get_turf(owner)
	if(!TT || !me)
		return list()
	var/facing = (TT == me) || !!(get_dir(me, TT) & owner.dir)
	// Sitting down, nobody turns - a player in a chair reaches for what's beside them without their sprite
	// moving either (face_atom() does nothing while buckled). Recorded, but not a tell.
	var/seated = !!owner.buckled
	// Nor in crit: face_atom() turns nobody who isn't fully conscious, a player included. An engineer was beaten into crit between
	// reaching for a door and clicking it (Bot Shift night3 run5, Wren Gallagher).
	if(!facing && !seated && owner.stat == CONSCIOUS)
		telemetry_flag("not_facing_target")
	return list("tx" = TT.x, "ty" = TT.y, "d" = owner.dir, "facing" = facing, "seated" = seated)

/datum/bot_brain/proc/telemetry_hands()
	var/obj/item/A = owner.get_active_held_item()
	var/obj/item/B = owner.get_inactive_held_item()
	return list("ah" = A ? "[A.name]" : null, "ih" = B ? "[B.name]" : null)

// ---------------------------------------------------------------------------------------------
// Sampling
// ---------------------------------------------------------------------------------------------

/// The half-second look at the bot: where it moved, whether it's down, the sample line, and the idle stretch (3 s or more with no step, action or event) closed or carried on.
/datum/bot_brain/proc/telemetry_sample()
	var/turf/T = get_turf(owner)
	var/moved = 0
	if(T && telemetry_last_turf && T != telemetry_last_turf && T.z == telemetry_last_turf.z)
		moved = get_dist(T, telemetry_last_turf) //get_dist() is -1 for the same turf, hence the T != check
	telemetry_last_turf = T
	if(moved || telemetry_action)
		telemetry_touch()
	var/incapacitated = owner.incapacitated()
	// A Bot Gym's verdicts read the tells and the idle stretches below, not these lines, and nothing reads a gym's file back: writing
	// them was 10% of a full gym's server time (2026-11-09). bot-gym-samples=1 keeps them.
	if(GLOB.bot_telemetry_samples)
		telemetry_write_sample(T, moved, incapacitated)
	// Idle tracking: report a stretch once it ends, with what the bot was supposedly doing.
	if(owner.stat != CONSCIOUS || incapacitated)
		telemetry_down_at = world.time
	var/idle_for = world.time - max(telemetry_last_activity, telemetry_down_at)
	if(idle_for >= BOT_TELEMETRY_IDLE_THRESHOLD && owner.stat == CONSCIOUS && !incapacitated)
		if(!telemetry_idle_since)
			telemetry_idle_since = max(telemetry_last_activity, telemetry_down_at)
			telemetry_idle_sat = FALSE
			telemetry_idle_why = null
			telemetry_idle_seen_at = 0
			telemetry_idle_labelled_at = 0
		// Noted on every sample of the stretch, since what ends it (a new goal, getting up) is not what it was doing all that while
		if(owner.buckled)
			telemetry_idle_sat = TRUE
		var/goal_type = current_goal?.type
		if(!telemetry_idle_seen_at || goal_type != telemetry_idle_seen_goal || state != telemetry_idle_seen_state || pursuing_kind != telemetry_idle_seen_pursuit)
			telemetry_idle_seen_goal = goal_type
			telemetry_idle_seen_state = state
			telemetry_idle_seen_pursuit = pursuing_kind
			telemetry_idle_seen_at = world.time
		// The first thing seen is what the stretch was; a goal, state or pursuit seen later takes over once it has lasted a second and a half. A
		// goal that was handed out in the instant before the stretch closed (the round that got a desk sitter up) is the stretch's end, not its cause.
		if(!telemetry_idle_labelled_at || (telemetry_idle_seen_at > telemetry_idle_labelled_at && world.time - telemetry_idle_seen_at >= BOT_TELEMETRY_IDLE_LABEL_HOLD))
			telemetry_idle_goal = bot_telemetry_short(telemetry_idle_seen_goal)
			telemetry_idle_state = telemetry_idle_seen_state
			telemetry_idle_pursuit = telemetry_idle_seen_pursuit
			telemetry_idle_labelled_at = telemetry_idle_seen_at
		telemetry_idle_why ||= holding_duty ? bot_telemetry_short(holding_duty.type) : (world.time < stand_still_until ? "asked" : (world.time < hangout_until ? "hangout" : null))
	else if(telemetry_idle_since)
		var/duration = world.time - telemetry_idle_since
		telemetry_idle_since = 0
		telemetry_flag("idle_3s")
		// "sit" and "why" say whether it was sat down (a break, a hangout) or waiting on something on purpose, which a watcher
		// doesn't take for a freeze, against standing with nothing at all (tools/bot_gym/idle_scan.py). Of the stretch, not of the
		// instant it ended: see telemetry_idle_sat.
		telemetry_last_idle = list("k" = "e", "ev" = "idle", "dur" = duration, "x" = T?.x, "y" = T?.y, "z" = T?.z,
			"g" = telemetry_idle_goal, "st" = telemetry_idle_state, "pk" = telemetry_idle_pursuit, "sit" = (telemetry_idle_sat || owner.buckled) ? 1 : 0,
			"why" = telemetry_idle_why || (holding_duty ? bot_telemetry_short(holding_duty.type) : (world.time < stand_still_until ? "asked" : (world.time < hangout_until ? "hangout" : null))))
		telemetry_write(telemetry_last_idle)
		telemetry_idle_sat = FALSE
		telemetry_idle_why = null

/// The twice-a-second "where and what" line. "u" is the urgency the brain last worked out (get_urgency() would work out the air
/// again whenever the brain hadn't this tick).
/datum/bot_brain/proc/telemetry_write_sample(turf/T, moved, incapacitated)
	var/list/record = list(
		"k" = "s",
		"x" = T?.x, "y" = T?.y, "z" = T?.z,
		"d" = owner.dir,
		"mv" = moved,
		"st" = state,
		"g" = bot_telemetry_short(current_goal?.type),
		"sg" = bot_telemetry_short(current_strategy?.type),
		"step" = current_strategy && current_step_index ? bot_telemetry_short(current_strategy.steps[min(current_step_index, length(current_strategy.steps))]?.type) : null,
		"act" = telemetry_action,
		"pk" = pursuing_kind,
		"pl" = length(current_path),
		"u" = urgency_override >= 0 ? urgency_override : urgency_known,
		"hp" = owner.health,
		"inc" = incapacitated ? 1 : 0,
		"cuf" = owner.handcuffed ? 1 : 0, // tools/bot_gym/oddities.py tells prisoners from staff by it
		"int" = owner.a_intent,
	)
	record += telemetry_hands()
	telemetry_write(record)

// ---------------------------------------------------------------------------------------------
// Body hooks - every item movement on a bot, whichever code path caused it
// ---------------------------------------------------------------------------------------------

/mob/living/carbon/human/put_in_hand(obj/item/I, hand_index, forced = FALSE, ignore_anim = TRUE)
	if(!bot_brain || !I)
		return ..()
	var/atom/from = I.loc
	var/from_where = bot_brain.telemetry_item_where(I)
	var/turf/item_turf = get_turf(I)
	var/dist = item_turf ? get_dist(src, item_turf) : 0 //nowhere at all: being handed over by a machine or a cabinet, not lying somewhere far away
	. = ..()
	if(.)
		bot_brain.telemetry_on_pickup(I, from, from_where, dist)
		bot_brain.note_drawn_at_work(I, from_where) //bot_items.dm

/// Something went into a hand: a pickup or a draw event, flagged if it was taken from further than a step or in the same instant as something let go (a tell).
/datum/bot_brain/proc/telemetry_on_pickup(obj/item/I, atom/from, from_where, dist)
	if(from_where == "active_hand" || from_where == "inactive_hand")
		return //swapping hands, not a pickup
	var/drawn = findtext(from_where, "carried:") == 1 || from_where == "worn"
	var/gap = world.time - telemetry_last_pickup_time
	telemetry_last_pickup_time = world.time
	telemetry_last_pickup_what = "[I] from [from_where]"
	// Something taken in the instant something else was let go of: two inputs in one (a hand put to use takes a moment, hand_beat())
	if(world.time - telemetry_last_release_time < 2 && !telemetry_release_unseen(I, from))
		telemetry_flag("instant_swap")
	if(!drawn)
		if(dist > 1)
			telemetry_flag("remote_pickup")
		if(gap < 3)
			telemetry_flag("pickup_burst")
	telemetry_event(drawn ? "draw" : "pickup", list("item" = "[I.name]", "type" = bot_telemetry_short(I.type),
		"from" = from_where, "from_type" = bot_telemetry_short(from?.type), "dist" = dist, "since_last_pickup" = gap))

/// A let-go and a take in one instant that a player makes in one click, or that nobody sees at all, isn't two inputs at once:
/// - the same thing put away and taken back out in the same tick: it never leaves the hand on screen (picked up, put in the bag and
///   drawn again; put away at a goal's end and drawn by the next). 170 of the 951 instant_swaps of a 12-shift batch were these (bm8a,
///   tools/bot_gym/hand_gaps.py --examples), most in the same tick;
/// - what a machine hands back for the thing put in it: a carton into the grinder gives back its beaker (replace_beaker() drops it at
///   the machine and puts it in the hand), one click in the game as well.
/datum/bot_brain/proc/telemetry_release_unseen(obj/item/I, atom/from)
	if(world.time != telemetry_last_release_time)
		return FALSE
	if(telemetry_last_release_item?.resolve() == I)
		return TRUE
	var/obj/machinery/M = telemetry_last_release_into?.resolve()
	return istype(M) && (from == M || (isturf(from) && get_dist(from, M) <= 1))

/mob/living/carbon/human/doUnEquip(obj/item/I, force, newloc, no_move, invdrop = TRUE)
	if(!bot_brain || !I)
		return ..()
	var/was = bot_brain.telemetry_item_where(I)
	// What hangs off the jumpsuit falls with it (human/inventory.dm), and is gone back for as a thing knocked out of its hand is
	// (bot_reflexes.dm): a jumpsuit burnt away in a lathe fire took a gym engineer's ID to the floor, and it went on without, no APC and no
	// door opening to it (night 2026-12-06).
	// The suit's storage falls the same way when the suit comes off. A miner swapped its explorer suit for a hardsuit out of a necropolis
	// chest, the tank it breathed from fell out, and it walked off without it and died in the ash (Bot Shift batch real_b117_bubblegum
	// run1, Robin Castellanos).
	var/list/hung = (I == w_uniform && invdrop) ? list(wear_id, belt, r_store, l_store) : (I == wear_suit && invdrop) ? list(s_store) : null
	. = ..()
	for(var/obj/item/fell in hung)
		if(!QDELETED(fell) && isturf(fell.loc) && bot_brain && bot_brain.worth_going_back_for(fell))
			bot_brain.on_knocked_from_hand(fell)
	if(was == "floor" || findtext(was, "in:") == 1)
		return //never on the bot - e.g. a plant bag scooping produce off the floor goes through here
	if(. && !QDELETED(I))
		if(was == "active_hand" || was == "inactive_hand")
			bot_brain.telemetry_last_release_time = world.time
			bot_brain.telemetry_last_release_item = WEAKREF(I)
			bot_brain.telemetry_last_release_into = istype(I.loc, /obj/machinery) ? WEAKREF(I.loc) : null
		var/now = isturf(I.loc) ? "floor" : "in:[bot_telemetry_short(I.loc?.type)]"
		bot_brain.telemetry_event(isturf(I.loc) ? "drop" : "unequip", list("item" = "[I.name]", "was" = was, "to" = now))

/mob/living/carbon/human/equip_to_slot(obj/item/I, slot)
	if(!bot_brain || !I)
		return ..()
	var/was = bot_brain.telemetry_item_where(I)
	var/put_on_by_another = ismob(I.loc) && I.loc != src //from somebody else's hand, by the strip menu (an officer dressing a prisoner)
	. = ..()
	if(!bot_brain.being_issued_kit && !put_on_by_another && (was == "floor" || findtext(was, "in:") == 1))
		bot_brain.telemetry_flag("equip_without_holding")
		bot_log_verbose(bot_brain, "equip_without_holding: [I] went straight to slot [slot] from [was]")
	bot_brain.telemetry_event("equip", list("item" = "[I.name]", "slot" = slot, "from" = was))

// ---------------------------------------------------------------------------------------------
// Interaction hooks
// ---------------------------------------------------------------------------------------------

/// Called by use_atom()/use_item_on() (bot_items.dm) at the instant of the click, once the bot has turned
/// to its target: how far away the target was and whether the bot was facing it. Measured here rather
/// than when the call returns - a door's attack_hand() only returns once it has finished opening, by
/// which time the bot has walked through it and is two tiles on, facing away. A call that never gets
/// this far (out of reach by the time the bot got round to it) made no click and is judged on nothing.
/datum/bot_brain/proc/telemetry_clicked(atom/A)
	// A click in the instant of the draw or pickup it's for: a draw is an input, and so is the click (hand_beat(), bot_human.dm)
	if(world.time - telemetry_last_pickup_time < 2)
		telemetry_flag("instant_click")
		bot_log_verbose(src, "  clicked [A] in the instant of taking [telemetry_last_pickup_what]")
	var/turf/me = get_turf(owner)
	telemetry_click = list("dist" = get_dist(owner, A), "cx" = me?.x, "cy" = me?.y) + telemetry_target_fields(A)

/// The click's own measurements if use_atom()/use_item_on() got as far as clicking, or just the distance now if it didn't.
/datum/bot_brain/proc/telemetry_take_click(atom/A)
	. = telemetry_click || list("dist" = get_dist(owner, A), "clicked" = FALSE)
	telemetry_click = null

/datum/bot_brain/use_item_on(obj/item/I, atom/A, harm = FALSE)
	var/where = telemetry_item_where(I)
	var/started = world.time
	telemetry_action = "use [I] on [A]"
	telemetry_click = null
	. = ..()
	telemetry_action = null
	telemetry_event("use", list("item" = "[I]", "item_was" = where, "target" = "[A]", "target_type" = bot_telemetry_short(A?.type),
		"harm" = harm, "dur" = world.time - started, "ok" = .) + telemetry_take_click(A))

/datum/bot_brain/use_atom(atom/A)
	var/started = world.time
	telemetry_action = "click [A]"
	telemetry_click = null
	. = ..()
	telemetry_action = null
	telemetry_event("click", list("target" = "[A]", "target_type" = bot_telemetry_short(A?.type),
		"dur" = world.time - started, "ok" = .) + telemetry_take_click(A))

/// Call right before a direct engine call that a player would perform by clicking with an item
/// (try_to_crowbar, attack_self, attackby...). Records whether the item was actually in hand.
/datum/bot_brain/proc/telemetry_shortcut(proc_name, obj/item/I, atom/target)
	var/where = telemetry_item_where(I)
	var/in_hand = (where == "active_hand" || where == "inactive_hand")
	var/worn_ok = (where == "worn" && istype(I, /obj/item/clothing)) //worn clothing toggled via its action button (magboots) is legitimate; a tool clipped to the belt is not
	if(!in_hand && !worn_ok)
		telemetry_flag("tool_not_in_hand")
	telemetry_event("shortcut", list("proc" = proc_name, "item" = "[I]", "item_was" = where, "in_hand" = in_hand, "legit" = in_hand || worn_ok,
		"target" = target ? "[target]" : null, "dist" = target ? get_dist(owner, target) : null) + (target ? telemetry_target_fields(target) : list()))

/// Call where the bot moves an object it isn't holding (forceMove etc) - never something a player can do.
/datum/bot_brain/proc/telemetry_teleport(atom/movable/AM, atom/destination)
	telemetry_flag("item_teleport")
	telemetry_event("teleport_item", list("item" = "[AM]", "from" = bot_telemetry_short(AM?.loc?.type),
		"to" = bot_telemetry_short(destination?.type), "dist" = get_dist(owner, AM)))

// ---------------------------------------------------------------------------------------------
// Goal hooks
// ---------------------------------------------------------------------------------------------

/datum/bot_brain/assign_goal(datum/bot_goal/goal)
	. = ..()
	if(.)
		telemetry_event("goal_start", list("goal" = bot_telemetry_short(goal.type), "target" = "[goal.target]",
			"target_dist" = get_dist(owner, goal.target), "nested" = suspended_goal ? bot_telemetry_short(suspended_goal.type) : null))

/datum/bot_brain/goal_succeeded()
	telemetry_event("goal_end", list("goal" = bot_telemetry_short(current_goal?.type), "result" = "success"))
	return ..()

/datum/bot_brain/give_up_goal()
	telemetry_flag("gave_up")
	telemetry_event("goal_end", list("goal" = bot_telemetry_short(current_goal?.type), "result" = "gave_up"))
	return ..()

/// A machine panel button pressed the way a player would (SSU "dispense", etc) - legitimate, logged for pacing analysis.
/datum/bot_brain/proc/telemetry_ui_action(obj/machinery/M, action)
	owner.face_atom(M) //a click on a screen is a click on the machine: nobody works one with their back to it
	telemetry_event("ui_action", list("machine" = "[M]", "action" = action, "dist" = get_dist(owner, M)) + telemetry_target_fields(M))

/// What grew over a shift (the Bot Shift summary's "Bot memory" line): the longest lists the brains and the bot_ globals hold, as
/// "name total entries (longest one's)". A list that only ever gets added to is a leak a three-hour round feels as a slower tick and
/// a heavier hard-delete sweep; this is how one shows. Lists under `floor` entries are left out.
/proc/bot_list_census(floor = 50)
	var/list/totals = list()
	var/list/longest = list()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		for(var/name in B.vars)
			if(name == "vars")
				continue
			var/value = B.vars[name]
			if(!islist(value))
				continue
			var/list/L = value
			if(length(L) < floor)
				continue
			totals[name] += length(L)
			longest[name] = max(longest[name], length(L))
	for(var/name in GLOB.vars)
		if(name == "vars" || copytext(name, 1, 5) != "bot_")
			continue
		var/value = GLOB.vars[name]
		if(!islist(value))
			continue
		var/list/L = value
		if(length(L) < floor)
			continue
		totals["GLOB.[name]"] = length(L)
		longest["GLOB.[name]"] = length(L)
	var/list/rows = list()
	while(length(totals) && length(rows) < 12)
		var/biggest
		for(var/name in totals)
			if(!biggest || totals[name] > totals[biggest])
				biggest = name
		rows += "[biggest] [totals[biggest]] ([longest[biggest]])"
		totals -= biggest
	return length(rows) ? jointext(rows, ", ") : "nothing over [floor]"

#undef BOT_TELEMETRY_IDLE_LABEL_HOLD
