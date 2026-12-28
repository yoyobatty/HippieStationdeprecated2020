// The goal framework: what a bot does when it has an errand (BOT_STATE_GOAL).
//
// A goal (/datum/bot_goal) is something to get done. It names a target (resolve_target(), when it's assigned) and a list of strategies, each
// a list of steps. assign_goal() is the one door in: it turns a goal down for the reasons a person would (air it can't breathe, a place
// Security's told everybody to keep out of, a goal that has just failed and is resting, a sleeper it's still recovering in), and
// starts the first strategy. Steps run one at a time (run_current_step()): execute() answers GOAL_STEP_SUCCESS (the next step),
// GOAL_STEP_FAIL (this strategy is over; try the next) or GOAL_STEP_PENDING (a walk or a wait is under way and will call
// advance_goal_step() when it ends). Out of strategies, give_up_goal() notes the failure (note_give_up(): the same goal failing on the
// same target again and again rests for a while), and end_goal() puts the bot back to wandering, or resumes the goal a tool fetch had
// parked (suspend_goal_for(), bot_items.dm).
//
//  - handle_goal() is the state's tick: it unbuckles the bot and watches for a goal nothing is driving any more (a walk that ended
//    while the goal was parked, a step that has gone quiet for three minutes) and fails that step.
//  - What starts goals: the duties (bot_duties.dm), the rounds and reflexes in handle_wander() (bot_brain.dm), requests (bot_requests.dm), and
//    other goals' on_success() chaining on (continue_goal_chain(), bot_brain.dm).
//  - The flags on a goal say how it's treated: lawful (only where its ID goes), exclusive (one bot to a target), careful (walks),
//    braves_bad_air, never_rests, holds_for_calls, off_duty. GOAL_STEP_* are in code/__DEFINES/~hippie_defines/bots_ai.dm.
// The goals themselves are in goals/*.dm, one file per job or task. The steps every goal shares (move_to, interact, use_item, the pickups)
// are here.

// GOAL_STEP_* defines: code/__DEFINES/~hippie_defines/bots_ai.dm

/// The longest a goal that keeps failing is left alone for (grown_rest(): 5, 10, 20 minutes, then this).
#define BOT_GIVE_UP_REST_CAP (30 MINUTES)

/datum/bot_goal
	var/atom/target
	var/list/datum/bot_strategy/strategies
	var/flavor_success //optional line said aloud on success, see goal_succeeded()
	/// Everyday work: the bot only goes where its ID lets it, hacking, breaking and climbing nothing on the way
	/// (pursuit_is_lawful(), bot_movement.dm). Off for the goals that were written to get through anything.
	var/lawful = FALSE
	/// Whether a door its ID doesn't open is one it'll swipe an emag at, with one on it (bot_doors.dm).
	var/breaks_in = FALSE
	/// What the bot says it's up to when asked, to finish "I'm ..." (bot_chatter.dm).
	var/doing
	/// Work for one pair of hands: while a bot is on this goal its target is claimed (GLOB.bot_work_claims), no other
	/// bot is given the same target, and finders can skip it with taken_by_another(). Three engineers once set off
	/// for the same stray singularity generator, got in each other's way, and all three gave up on it.
	var/exclusive = FALSE
	/// Walked rather than run, start to finish (update_gait()): a janitor without galoshes on its own wet floor.
	var/careful = FALSE
	/// Taken on even where the air would kill and the bot has no suit on - only for the goals that are about bad air,
	/// or about getting out of it. Anything else is turned down at the outset if its target is somewhere the bot
	/// couldn't breathe (assign_goal(), in_bad_air()): an engineer who hadn't found a hardsuit used to carry on with
	/// the engine regardless, out into the vacuum round it, and died there with a full oxygen tank in its bag.
	var/braves_bad_air = FALSE
	/// Taken on in air it can't breathe when a mask and a tank are all that air wants, with a fire suit and helmet as well where it's hot
	/// (can_kit_up_for(), goals/refill_internals.dm): the kit goes on before it sets off (/datum/bot_step/kit_up_for_air) and comes off
	/// after. Not a vacuum, nor flames. Cargo's crates aboard a supply shuttle full of air nobody can breathe (the user's ruling, 2026-11-12).
	var/on_internals = FALSE
	/// Goes on being tried however often it fails (note_give_up()): only for the goals that are about staying alive.
	var/never_rests = FALSE
	/// Kept to through a call for help on the radio or somebody wanted walking past (can_drop_for_call(), goals/security_patrol.dm):
	/// the walk to a keycard device for red alert, opening the armory, arming up. A Head of Security left the keycard swipe sixteen
	/// seconds in to answer a call, the Captain stood at the other device alone, and five officers fought a nanosuit with tasers.
	var/holds_for_calls = FALSE
	/// A break, a bite, a game, an errand of its own: not for Security while there's a nanosuit loose (assign_goal()). The Head of
	/// Security went for a drink between the first fight with one and the second.
	var/off_duty = FALSE

/datum/bot_goal/smoke
	off_duty = TRUE

/datum/bot_goal/buy_smokes
	off_duty = TRUE

/datum/bot_goal/pet_animal
	off_duty = TRUE

/datum/bot_goal/play_arcade
	off_duty = TRUE

/datum/bot_goal/work_out
	off_duty = TRUE

/datum/bot_goal/have_meal
	off_duty = TRUE

/datum/bot_goal/have_drink
	off_duty = TRUE

/datum/bot_goal/rummage
	off_duty = TRUE

/datum/bot_goal/sit_at_desk
	off_duty = TRUE

/datum/bot_goal/perform
	off_duty = TRUE

/datum/bot_goal/visit_department
	off_duty = TRUE

/datum/bot_goal/tide
	off_duty = TRUE

/datum/bot_goal/fight_fire
	braves_bad_air = TRUE

/datum/bot_goal/clean_contamination
	braves_bad_air = TRUE
	// Only where its card goes. An engineer hacked its way into the HoP's office for the Vault's alarm in a plasma leak, and its welder set
	// the room alight (Bot Shift night10b run5, Avery Solano).
	lawful = TRUE

/datum/bot_goal/seek_air
	braves_bad_air = TRUE
	never_rests = TRUE

/datum/bot_goal/refill_internals
	braves_bad_air = TRUE
	never_rests = TRUE

/datum/bot_goal/evacuate
	braves_bad_air = TRUE
	never_rests = TRUE

/datum/bot_goal/gym_reach
	braves_bad_air = TRUE //a Bot Gym scenario sends its bot where it means to
	never_rests = TRUE

/// Whether doing something at A would mean standing in air this bot can't breathe.
/datum/bot_brain/proc/in_bad_air(atom/A)
	var/turf/T = get_turf(A)
	if(!T || A == owner)
		return FALSE
	if(isopenturf(T))
		return !turf_air_is_breathable(T)
	// On or in a wall (a button, a light fitting): it's the floor next to it that matters.
	for(var/turf/open/next_to in get_adjacent_open_turfs(T))
		if(turf_air_is_breathable(next_to))
			return FALSE
	return TRUE

/// REF(target) -> the brain of the bot whose `exclusive` goal is after it. By REF(), not the target itself: a mess mopped up, or blown
/// away, while the bot cleaning it was gibbed stayed claimed here, and was a hard delete.
GLOBAL_LIST_EMPTY(bot_work_claims)

/// TRUE if another bot has `target` in hand right now: it claimed it, and is still on a goal that's after it.
/datum/bot_brain/proc/taken_by_another(atom/target)
	var/key = REF(target)
	var/datum/bot_brain/other = GLOB.bot_work_claims[key]
	if(!other || other == src)
		return FALSE
	if(QDELETED(other) || QDELETED(other.owner) || other.owner.stat != CONSCIOUS || (other.current_goal?.target != target && other.suspended_goal?.target != target))
		GLOB.bot_work_claims -= key //dropped it one way or another without saying so
		return FALSE
	return TRUE

/datum/bot_brain/proc/release_claim(datum/bot_goal/goal)
	if(goal?.exclusive && goal.target && GLOB.bot_work_claims[REF(goal.target)] == src)
		GLOB.bot_work_claims -= REF(goal.target)

/// Works out what the goal is for, as the bot it's given to: sets `target`. Left null there's nothing to do, and assign_goal() turns the goal down.
/datum/bot_goal/proc/resolve_target(datum/bot_brain/bot)
	return

/// The ways to get it done, in the order they're tried: a list of /datum/bot_strategy, each with its steps.
/datum/bot_goal/proc/get_strategies(datum/bot_brain/bot)
	return list()

/// Called by give_up_goal() right before it ends this goal - a hook for a goal to
/// remember why it failed so a future resolve_target() call doesn't just pick the exact
/// same doomed target again. See acquire_tool's override: resolve_target() there picks
/// the nearest tool by raw distance with no reachability check, so a target on the far
/// side of a currently-unreachable door would otherwise get re-picked on every retry.
/datum/bot_goal/proc/on_give_up(datum/bot_brain/bot)
	return

/// Called by goal_succeeded() right before it ends this goal - the positive-memory
/// counterpart to on_give_up() above. See acquire_tool's override: a closet/toolbox that
/// actually yielded a tool gets remembered so a future acquire_tool prefers it over
/// re-scanning the whole station from scratch.
/datum/bot_goal/proc/on_success(datum/bot_brain/bot)
	return

/datum/bot_strategy
	var/list/datum/bot_step/steps
	var/attempts = 0
	var/max_attempts = 1

/// Whether this strategy can be tried now (a quick look: the target's there, the tool's to hand). An infeasible one is skipped.
/datum/bot_strategy/proc/is_feasible(datum/bot_brain/bot)
	return FALSE

/datum/bot_step
	/// A step that sets off walking and then just waits to arrive. With no walk in progress one of these is
	/// going nowhere - see handle_goal().
	var/waits_on_walk = FALSE
	/// A walk with the goal's target in tow: it stops the moment that's let go of (do_step_next_node(), bot_movement.dm),
	/// and lost_hold() says what then.
	var/hauling = FALSE

/// Does the step. GOAL_STEP_SUCCESS goes on to the next, GOAL_STEP_FAIL fails the strategy, GOAL_STEP_PENDING means a walk or a wait is
/// under way that will call advance_goal_step() itself when it ends.
/datum/bot_step/proc/execute(datum/bot_brain/bot)
	return GOAL_STEP_FAIL

/// What a hauling step does when the bot finds it's let go of what it was dragging: by default the step has failed.
/datum/bot_step/proc/lost_hold(datum/bot_brain/bot)
	bot.advance_goal_step(FALSE)

/datum/bot_step/move_to
	waits_on_walk = TRUE
	var/atom/step_target
	/// Set off again once already, after something on the way ended the walk (goal_watchdog's stall, below)
	var/set_off_again = FALSE

/datum/bot_step/move_to/execute(datum/bot_brain/bot)
	// Each shielded airlock strip burns ~6 units of welding fuel, and route planning refuses
	// shielded doors once the welder can't fully strip one - so a bot that spent its fuel on
	// the doors so far got "no path" to the captain's locker from the Bridge (right after
	// fetching the axe) and gave the whole goal up. Top up BEFORE setting off on the leg.
	// Not once the bot is already at/near the locker or has moved on to brute force: every
	// shielded door is behind it by then and fuel no longer matters (it stood at the locker
	// and went off to refill its welder).
	if(istype(bot.current_goal, /datum/bot_goal/acquire_captains_id) && !bot.suspended_goal 		&& !istype(bot.current_strategy, /datum/bot_strategy/brute_force) 		&& bot.current_goal.target && get_dist(bot.owner, bot.current_goal.target) > 12 		&& world.time >= bot.fuel_retry_time && bot.welder_needs_fuel())
		bot.fuel_retry_time = world.time + 1800
		bot_log(bot, "my welder is low on fuel - topping it up before the next stretch")
		if(bot.suspend_goal_for(new /datum/bot_goal/acquire_fuel()))
			return GOAL_STEP_PENDING
	var/atom/T = step_target || bot.current_goal?.target
	if(!T)
		return GOAL_STEP_FAIL
	// acquire_tool (goals/acquire_tool.dm) may have already verified a real path to
	// this exact target while picking it as a candidate - reuse it directly instead of
	// letting pursue() run a brand new search that isn't guaranteed to find the same
	// route (see is_reachable()'s comment). One-shot: cleared the moment it's read, so
	// a LATER retry against the same target (after failing partway, say) always gets a
	// fresh, current search rather than a stale cached one.
	var/list/cached
	var/datum/bot_goal/acquire_tool/AT = bot.current_goal
	if(istype(AT) && AT.cached_path_target == T && AT.cached_path && AT.cached_path.len)
		cached = AT.cached_path
		AT.cached_path = null
		AT.cached_path_target = null
	bot.pursue(T, "goal", force = TRUE, precomputed_path = cached)
	return GOAL_STEP_PENDING

/datum/bot_step/interact
	var/atom/step_target

/datum/bot_step/interact/execute(datum/bot_brain/bot)
	var/atom/T = step_target || bot.current_goal?.target
	if(!T)
		return GOAL_STEP_FAIL
	// Breaking a locker's lock bust_open()s it (closets.dm: the lock breaks AND open() is
	// called), so a locker smashed with the axe is already standing open - and a bare-hand
	// click on an open closet CLOSES it, which is exactly how the bot broke the locker,
	// then shut it again and couldn't take the ID.
	if(istype(T, /obj/structure/closet))
		var/obj/structure/closet/C = T
		if(C.opened)
			return GOAL_STEP_SUCCESS
		return bot.open_closet(C) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL //unlock-then-open, see open_closet() (bot_items.dm)
	return bot.use_atom(T) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_step/use_item
	var/item_type
	var/atom/step_target

/datum/bot_step/use_item/New(item_type, atom/step_target)
	. = ..()
	src.item_type = item_type
	src.step_target = step_target

/datum/bot_step/use_item/execute(datum/bot_brain/bot)
	var/atom/T = step_target || bot.current_goal?.target
	var/obj/item/I = item_type ? (locate(item_type) in bot.owner) : null
	if(!T || !I)
		return GOAL_STEP_FAIL
	return bot.use_item_on(I, T) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_step/pickup_from_target
	var/item_type

/datum/bot_step/pickup_from_target/New(item_type)
	. = ..()
	src.item_type = item_type

/datum/bot_step/pickup_from_target/execute(datum/bot_brain/bot)
	var/atom/T = bot.current_goal?.target
	if(!T)
		return GOAL_STEP_FAIL
	// Both hands busy with a wielded two-hander means nothing can be picked up.
	var/obj/item/twohanded/held_two = bot.owner.get_active_held_item()
	if(istype(held_two) && held_two.wielded)
		bot.stow_or_drop(held_two)
	// A closet's `contents` list holds its items regardless of `opened` - BYOND's
	// `for(var/x in container)` walks contents directly, it isn't gated by any
	// gameplay-visible "is this actually open" flag. Without this check, a strategy
	// whose interact step silently failed (e.g. attack_hand() denied for lack of
	// access) would still let this step reach in and grab the item anyway, making the
	// whole point of id_access/emag/brute_force as distinct strategies moot.
	if(istype(T, /obj/structure/closet))
		var/obj/structure/closet/C = T
		if(!C.opened)
			bot_log_verbose(bot, "pickup_from_target: [C] isn't open (locked=[C.locked], broken=[C.broken], welded=[C.welded])")
			return GOAL_STEP_FAIL
	// /obj/structure/closet/open() (closets.dm) calls dump_contents() the instant it
	// opens, which forceMove()s everything straight out onto the closet's turf - so by
	// the time this step runs (right after interact opened it), the item is no longer
	// "in" T at all. Search both: T itself, for anything that DOESN'T dump on open
	// (most non-closet targets), and T's turf, for the closet case.
	var/datum/bot_goal/acquire_item_type/fetch = bot.current_goal
	if(!istype(fetch))
		fetch = null
	for(var/obj/item/I in T)
		if(item_type && !istype(I, item_type) || fetch && !fetch.will_do(I))
			continue
		if(bot.try_pickup_target(I))
			return GOAL_STEP_SUCCESS
	var/turf/drop_turf = get_turf(T)
	if(drop_turf && drop_turf != T)
		for(var/obj/item/I in drop_turf)
			if(item_type && !istype(I, item_type) || fetch && !fetch.will_do(I))
				continue
			if(bot.try_pickup_target(I))
				return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

// Grabs every tool it can find at the target, not just the first - a locked airlock
// hack needs a whole set (screwdriver, wirecutters, welder, crowbar, multitool), and a
// real person clearing out a tool locker takes everything useful in one trip rather
// than walking back and forth once per tool. Paced one item per CLICK_CD_MELEE, the
// same cadence handle_combat()/attack_until_broken() already use for every other
// hands-on action - grabbing all 5 in a single synchronous instant read as an obviously
// inhuman "vacuum" rather than someone actually picking things up one at a time.
/datum/bot_step/pickup_tool_from_target
	var/list/obj/item/pending_items
	var/got_any = FALSE
	// True if the target actually had at least one useful tool in it, even if every
	// single one got filtered out as a duplicate the bot already carries - see
	// grab_next()'s comment for why this matters separately from got_any.
	var/saw_any_tool = FALSE
	// The container being emptied (a toolbox's contents sit INSIDE it, not on a turf).
	var/atom/pickup_source
	// True if at least one non-duplicate tool was actually targeted for pickup.
	var/had_pending = FALSE

/datum/bot_step/pickup_tool_from_target/execute(datum/bot_brain/bot)
	var/atom/T = bot.current_goal?.target
	if(!T)
		return GOAL_STEP_FAIL
	// A closet's `contents` list holds its items regardless of `opened` - BYOND's
	// `for(var/x in container)` below walks contents directly, unguarded by any
	// gameplay-visible "is this actually open" flag (the exact same gotcha
	// pickup_from_target, below, already guards against). Without this check, a bot
	// could reach into a closed-but-UNLOCKED locker's contents and take tools straight
	// through the shut door - interact() (the step immediately before this one in
	// grab_tool_from_locker, acquire_tool.dm) is supposed to have already opened it, but
	// nothing here ever verified that actually happened before reading contents.
	if(istype(T, /obj/structure/closet))
		var/obj/structure/closet/C = T
		if(!C.opened)
			bot_log_verbose(bot, "pickup_tool_from_target: [C] isn't open (locked=[C.locked], broken=[C.broken], welded=[C.welded])")
			return GOAL_STEP_FAIL
	// Came for something specific and already have it (grabbed it in passing, say): done - don't
	// rummage through the locker anyway. Telemetry caught a bot that already had the insulated
	// gloves walk on to the electrical locker and take the toolbox out of it.
	var/datum/bot_goal/acquire_tool/fetch = bot.current_goal
	var/needed_type = istype(fetch) ? fetch.needed_tool_type : null
	if(!pending_items && bot.tool_need_already_satisfied())
		return GOAL_STEP_SUCCESS
	if(!pending_items)
		pending_items = list()
		saw_any_tool = FALSE
		pickup_source = T
		// already_carries_matching_tool() (bot_items.dm) skips a specific tool type the
		// bot already has one of - one screwdriver does the job exactly as well as two,
		// and grabbing a duplicate here used to be exactly the kind of pointless
		// "successful" trip that left the bot no better equipped than before it
		// started. A toolbox target itself never matches this (the check only ever
		// matches actual tool types), so it's always still worth grabbing.
		for(var/obj/item/I in T)
			if(!bot.is_tool_or_toolbox(I) && !(needed_type && istype(I, needed_type))) //a specific non-tool (the CE's cloak) counts too
				continue
			saw_any_tool = TRUE
			if(bot_wants_from_locker(bot, I, needed_type))
				pending_items += I
		// /obj/structure/closet/open() dumps its contents onto its own turf the instant
		// it opens (see pickup_from_target's comment above) - a toolbox item's own
		// storage contents aren't affected by this, only a closet/locker target is.
		if(istype(T, /obj/structure/closet))
			var/turf/drop_turf = get_turf(T)
			if(drop_turf && drop_turf != T)
				for(var/obj/item/I in drop_turf)
					if(!bot.is_tool_or_toolbox(I) && !(needed_type && istype(I, needed_type)))
						continue
					saw_any_tool = TRUE
					if(bot_wants_from_locker(bot, I, needed_type))
						pending_items += I
		// A specific need is met by one item - take the first match, not every copy.
		if(needed_type && length(pending_items) > 1)
			pending_items.Cut(2)
		got_any = FALSE
		had_pending = pending_items.len > 0
	return grab_next(bot)

/// Takes the next tool on the list, one a click delay (a person takes things one at a time), and comes back for the rest; GOAL_STEP_PENDING while
/// there are more. Whether the trip counts as done is the last comment in it.
/datum/bot_step/pickup_tool_from_target/proc/grab_next(datum/bot_brain/bot)
	while(pending_items.len)
		var/obj/item/I = pending_items[1]
		pending_items.Cut(1, 2)
		// Items inside the target toolbox legitimately have loc == the toolbox, not a turf -
		// requiring a turf here skipped every one of them, so a toolbox trip "succeeded"
		// (saw_any_tool) having picked up nothing at all.
		if(QDELETED(I) || (!isturf(I.loc) && I.loc != pickup_source))
			continue //picked up by someone/something else, or otherwise gone, since this step started
		if(bot.try_pickup_target(I))
			got_any = TRUE
		bot.owner.changeNext_move(CLICK_CD_MELEE)
		if(pending_items.len)
			addtimer(CALLBACK(src, PROC_REF(continue_grab), bot), CLICK_CD_MELEE)
			return GOAL_STEP_PENDING
		break
	// !got_any doesn't necessarily mean this trip was pointless - grab_passing_tools()
	// (bot_movement.dm) can grab the exact tool this container was going to provide
	// WHILE the bot was still walking here (it runs on every step of the pursuit, not
	// just on arrival), so by the time this step actually ran, everything left in the
	// box was correctly skipped as an already-carried duplicate. That's the goal
	// succeeding via a shortcut, not the strategy failing - reporting FAIL here used to
	// blacklist (on_give_up(), goals/acquire_tool.dm) a perfectly good, still-useful
	// toolbox for the crime of the bot getting lucky on the way there.
	var/result = got_any || (saw_any_tool && !had_pending)
	// Came for one thing in particular, got nothing, and still hasn't got one: that's a wasted trip, whatever else was in the box. Counted
	// as a success, the box was never put aside (on_give_up(), goals/acquire_tool.dm), and a bot after wirecutters it didn't know where to
	// find went back to the same emergency toolbox 76 times in one shift (2026-11-09, bot_knowledge.dm).
	if(!got_any && bot.needs_specific_tool_still())
		result = FALSE
	pending_items = null
	got_any = FALSE
	saw_any_tool = FALSE
	return result ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_step/pickup_tool_from_target/proc/continue_grab(datum/bot_brain/bot)
	if(QDELETED(bot) || bot.state != BOT_STATE_GOAL || bot.current_strategy?.steps?[bot.current_step_index] != src)
		return //goal moved on (succeeded/failed/replaced) while we were waiting - don't act on stale state
	var/result = grab_next(bot)
	if(result != GOAL_STEP_PENDING)
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

/datum/bot_step/pickup_item/execute(datum/bot_brain/bot)
	var/obj/item/I = bot.current_goal?.target
	if(!istype(I) || QDELETED(I))
		return GOAL_STEP_FAIL
	// grab_passing_tools() (bot_movement.dm) runs on every step of the move_to pursuit
	// that got the bot here, not just on arrival - it can (and did, per the "picked up
	// X" / "grabbed X in passing" pair right before an immediate second "picked up X")
	// already have grabbed this EXACT item while the bot was still walking toward it.
	// !isturf(I.loc) means it's no longer sitting where it was - already in the bot's
	// hand/belt/pocket - so calling try_pickup_target() again would just produce a
	// second, redundant "picked up X" log for an item that never left its possession,
	// which reads exactly like the bot pulling a duplicate out of thin air even though
	// nothing was actually duplicated.
	if(!isturf(I.loc))
		if(get(I.loc, /mob) == bot.owner)
			return GOAL_STEP_SUCCESS
		return went_for_another(bot, I)
	return bot.try_pickup_target(I, TRUE) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL //what the errand's for: room is made for it (make_room_for_item())

/datum/bot_step/pickup_item
	/// It's gone for the next one once already, after somebody else took the one it was going for.
	var/went_for_next = FALSE

/// Somebody else picked it up first. Two bots went for the one bruise pack in the Pool and the one that didn't get it counted it as picked
/// up. It went to put it on, had nothing to put on, and gave itself up for five minutes (Bot Shift night4 run1). It goes for the next nearest.
/datum/bot_step/pickup_item/proc/went_for_another(datum/bot_brain/bot, obj/item/taken)
	var/datum/bot_goal/acquire_item_type/G = bot.current_goal
	if(!istype(G) || went_for_next)
		return GOAL_STEP_FAIL
	went_for_next = TRUE
	var/atom/old = G.target
	G.target = null
	G.resolve_target(bot)
	if(!istype(G.target, /obj/item) || G.target == taken)
		G.target = old
		return GOAL_STEP_FAIL
	bot_log(bot, "somebody else took [taken], going for [G.target] instead")
	bot.current_step_index = 1
	addtimer(CALLBACK(src, PROC_REF(set_off_again), bot, G), 1)
	return GOAL_STEP_PENDING

/datum/bot_step/pickup_item/proc/set_off_again(datum/bot_brain/bot, datum/bot_goal/G)
	if(QDELETED(bot?.owner) || bot.current_goal != G || bot.current_step_index != 1)
		return
	bot.run_current_step()

/datum/bot_brain
	var/datum/bot_goal/current_goal
	var/datum/bot_strategy/current_strategy
	var/current_step_index = 0
	var/state_before_combat
	/// When handle_goal() first saw the goal with nothing driving it; it steps in after a few seconds of that.
	var/goal_stalled_since = 0
	/// Where the bot was when handle_goal() last saw it somewhere new, and when - a walk that isn't getting anywhere.
	var/turf/goal_progress_turf
	var/goal_progress_time = 0
	var/goal_last_handled = 0
	/// Set while a goal has the bot walking rather than running (bot_goal.careful).
	var/walking_for_goal = FALSE
	/// The step handle_goal() last saw the goal on, and since when - a step that has gone quiet gets failed.
	var/datum/bot_step/goal_watch_step
	var/goal_watch_since = 0
	var/goal_giveup_time = 0
	var/fireaxe_retry_time = 0
	var/fuel_retry_time = 0
	var/list/set_down_items
	// A goal pursuit that hits a locked door it can't hack for lack of tools (see
	// seek_tool_for_obstacle(), bot_items.dm) suspends itself here and assigns a
	// throwaway acquire_tool goal in its place, rather than either giving up outright
	// or silently overwriting current_goal (which would lose the original goal's
	// strategy/step position with no way back). end_goal() restores and resumes
	// whichever goal is parked here once the tool-fetch finishes, success or not.
	var/datum/bot_goal/suspended_goal
	var/datum/bot_strategy/suspended_strategy
	var/suspended_step_index = 0
	// Counts consecutive suspend-for-tools cycles for the current outer goal (reset
	// whenever a fresh top-level goal is assigned or fully succeeds/gives up). Caps a
	// pathological case where the tool-fetch itself keeps failing on the same
	// obstacle the outer goal is also stuck on (e.g. two different goals both routing
	// through one door neither can get past) - each individual tool-fetch already
	// fails cleanly (handle_blocker_failure(), bot_items.dm), but nothing previously
	// stopped the outer goal from just suspending and trying again indefinitely.
	var/goal_suspend_count = 0
	// Targets acquire_tool (goals/acquire_tool.dm) has already tried and failed to
	// reach, mapped to a cooldown (same LAZYSET/world.time pattern as failed_areas/
	// failed_blockers) - resolve_target() excludes these so a retry doesn't just pick
	// the exact same unreachable tool again. See bot_goal/on_give_up().
	var/list/failed_tool_targets
	// Closets/toolboxes acquire_tool has actually pulled a needed tool from before -
	// see on_success() (goals/acquire_tool.dm). Plain list, not a cooldown map like
	// failed_tool_targets: a source that worked once is worth trying again indefinitely
	// (until it's empty or gone, which known_source_candidates() checks for directly),
	// there's no reason for this kind of memory to expire on a timer.
	var/list/known_tool_sources
	// See is_failed_engine_part() below.
	var/list/failed_engine_parts
	// Cooldown map for setup_atmospherics.dm, same pattern as failed_engine_parts above -
	// kept as its own list (rather than sharing failed_engine_parts) since the two goals
	// run for different jobs and there's no reason a slow atmos pump retry should share a
	// cooldown clock with the engine room.
	var/list/failed_atmos_parts

/datum/bot_brain/proc/is_failed_tool_target(atom/A)
	var/cooldown = LAZYACCESS(failed_tool_targets, A)
	return cooldown && world.time < cooldown

/// A COOLDOWN again, like failed_tool_targets above - NOT permanent. Briefly was made
/// permanent to fix a real problem (the "Secure Storage" spare-parts emitters kept
/// getting retried on a repeating cooldown, each cycle burning a ~17s frozen pathfind
/// for a target that could never succeed), but permanence itself turned out wrong for
/// the OTHER three callers (remove_singularity_generator, activate_field_generator,
/// wrench_tesla_coil, wrench_grounding_rod): confirmed in-game, the singularity
/// generator's very FIRST removal attempt fired before the bot had even geared up or
/// left its spawn point, failed on distance/readiness alone (not genuine
/// unreachability), and permanently blacklisting it off that one premature failure
/// meant it could never be removed for the rest of the round even once the bot was
/// fully ready and standing right next to it. The emitter spare-parts problem is now
/// solved differently anyway (find_incomplete_tesla_emitter() filters by the /anchored
/// subtype, so the unreachable spares are never even candidates - see that proc's
/// comment), so nothing here still needs permanence.
/datum/bot_brain/proc/is_failed_engine_part(atom/A)
	var/cooldown = LAZYACCESS(failed_engine_parts, A)
	return cooldown && world.time < cooldown

/// See failed_atmos_parts' declaration above.
/datum/bot_brain/proc/is_failed_atmos_part(atom/A)
	var/cooldown = LAZYACCESS(failed_atmos_parts, A)
	return cooldown && world.time < cooldown

/datum/bot_brain
	/// Set while assign_goal() is inside a goal's resolve_target(): nothing else is assigned until it's back (or
	/// this long has passed, in case it never is).
	var/resolving_goal_until = 0

/// Lying in a sleeper or cryo cell, and not well enough yet to get up: below three quarters of its health for the timid, down to a sixth
/// for somebody with all the nerve in the world.
/// Left in there three minutes with nothing in its blood to mend it, nobody's seeing to it: it gets up.
/datum/bot_brain/proc/convalescing()
	if(!istype(owner.loc, /obj/machinery/sleeper) && !istype(owner.loc, /obj/machinery/atmospherics/components/unary/cryo_cell))
		convalescing_since = 0
		return FALSE
	if(!convalescing_since)
		convalescing_since = world.time
	if(owner.health >= owner.maxHealth * clamp(0.75 - 0.6 * nerve, 0.15, 0.75))
		return FALSE
	if(world.time < convalescing_since + 3 MINUTES)
		return TRUE
	for(var/datum/reagent/R as anything in owner.reagents?.reagent_list)
		if(istype(R, /datum/reagent/medicine))
			return TRUE
	return FALSE

/datum/bot_brain
	/// When it was first found lying in a sleeper or cryo cell (convalescing())
	var/convalescing_since = 0
	/// REF() of a spot -> until when nothing wanted there is taken on, something having been turned down there for the air (assign_goal()).
	/// The spot, not the thing: the air's the same whatever it was wanted for, and somebody carried out of it is worth a fresh look at once.
	var/list/air_refusals

/// Somewhere something was turned down a moment ago for air this bot couldn't breathe (assign_goal()): a selector passes it over for the
/// next one, or for something else to do, until the minute's up or the bot has suited up. Not where it's standing, which it can tell for
/// itself. The duties asked for the same thing every time they looked and were turned down every time: three officers 117 times between
/// them for a cuffed traitor lying in Atmospherics as its air went, an engineer 74 times for a pump by a burning supermatter, a Head of
/// Security let out of a cell 41 times for its things in the cell locker, in a saboteur's plasma (bugs1112b runs 3, 4 and 5).
/datum/bot_brain/proc/refused_for_air(atom/target)
	var/turf/where = get_turf(target)
	if(!where || !air_refusals || target == owner || where == get_turf(owner))
		return FALSE
	return world.time < LAZYACCESS(air_refusals, REF(where))

/// The one door a goal comes in by. TRUE if the bot took it on, FALSE if it didn't (already on one, dead, convalescing in a sleeper, the target
/// can't be found or is somewhere it shouldn't go: no air, a radiation storm, a place Security's closed off, resting after failing, claimed by
/// somebody else). Resolves the target (which can take real time), claims it if `exclusive`, and starts the first strategy.
/datum/bot_brain/proc/assign_goal(datum/bot_goal/goal)
	if(!goal)
		return FALSE
	// The radio and the air alarms still reach a corpse, and to everything that hands out goals a corpse looks idle.
	if(QDELETED(owner) || owner.stat == DEAD)
		return FALSE
	if(state == BOT_STATE_GOAL && current_goal)
		return FALSE
	// In a sleeper or cryo and still badly hurt: it stays to get better. How badly depends on its nerve (the user's ruling, 2026-11-10).
	// An engineer at -0.3 climbed out of a sleeper two seconds after the Captain gave him saline, to hold a traitor for Security, and suffocated.
	if(convalescing() && !istype(goal, /datum/bot_goal/run_from) && !istype(goal, /datum/bot_goal/self_heal) && !istype(goal, /datum/bot_goal/seek_medbay_healing))
		if(world.time >= next_keep_clear_note)
			next_keep_clear_note = world.time + 1 MINUTES
			bot_log(src, "still being seen to in [owner.loc] at [round(owner.health)] health - not getting up for [goal.type]")
		return FALSE
	// Finding the target can take real time (checking there's a way to it yields inside the route search), and the
	// bot's next tick doesn't wait. Only one goal is weighed up at a time, and one that comes back to find the bot
	// already busy stands down - two used to start on top of each other, and the first one's callbacks then
	// failed the second.
	if(world.time < resolving_goal_until)
		return FALSE
	resolving_goal_until = world.time + 5 SECONDS
	var/state_before = state
	goal.resolve_target(src)
	resolving_goal_until = 0
	if(QDELETED(src) || QDELETED(owner) || (state == BOT_STATE_GOAL && current_goal) || state != state_before)
		return FALSE
	if(!goal.target)
		bot_log(src, "couldn't find a target for [goal.type] (currently @ [bot_coord(get_turf(owner))])")
		return FALSE
	// Aboard the evacuation shuttle there is nowhere to go but the shuttle: once it leaves, what's outside the
	// hull is hyperspace (goals/evacuate.dm). A doctor hurt at launch once set off for a first-aid kit 85 tiles away.
	// Not a hijacker's canister left at the door while it's still docked (goals/hijack_plasma.dm): batch hj4 had one refuse it four times
	if(bot_staying_aboard(owner) && !bot_aboard_shuttle(goal.target) && !(istype(goal, /datum/bot_goal/sabotage_plasma/hijack) && bot_shuttle_boarding()))
		bot_log(src, "[goal.target] isn't aboard the shuttle - not leaving it for [goal.type]")
		return FALSE
	// A radiation storm coming or blowing, and under cover from it (goals/rad_storm.dm): nothing out in it is worth going out for till it's
	// passed, as a player sits it out in the tunnels. What held it there (the shelter duty's keep_holding()) only stopped what comes below it
	// in handle_wander(): a meal, a call, a traitor's mark each walked it back out into the storm, the duty turned it round at the door, and
	// the next one walked it out again, 169 dashes for shelter by 28 crew in one storm (bugs1112base run1), a dose and a chance of a
	// mutation each time. Another stretch of maintenance is no better: it's reached through the halls.
	var/turf/standing_on = get_turf(owner)
	var/datum/weather/rad_storm/storm = standing_on && bot_rad_storm(standing_on.z)
	if(storm && !out_in_rads(storm) && !rad_storm_errand_ok(goal))
		if(world.time >= next_keep_clear_note)
			next_keep_clear_note = world.time + 1 MINUTES
			bot_log(src, "sheltering from the radiation storm - not going out for [goal.type] (or anything else out there till it's passed)")
		return FALSE
	// Security's told everybody to keep out of there (goals/security_tactics.dm): nobody but Security goes in for anything that can wait.
	if(!is_security_job() && !bot_traitor && !op_team && !bot_wizard && !is_changeling && !istype(goal, /datum/bot_goal/run_from) && !goal.braves_bad_air && bot_told_to_keep_clear(goal.target) && !bot_told_to_keep_clear(owner))
		if(world.time >= next_keep_clear_note) //it's asked again every time a duty looks: once a minute in the log is plenty
			next_keep_clear_note = world.time + 1 MINUTES
			bot_log(src, "[goal.target] is where Security's told everybody to keep clear of - not doing [goal.type] (or anything else in there for now)")
		return FALSE
	if(goal.off_duty && is_security_job() && suit_at_large()) //goals/security_tactics.dm
		if(world.time >= next_keep_clear_note)
			next_keep_clear_note = world.time + 1 MINUTES
			bot_log(src, "there's a nanosuit loose - no [goal.type] for Security now")
		return FALSE
	// Turned down for the air there, now or a moment ago: said once, and then nothing wanted there is taken on for a minute (refused_for_air()).
	if(!goal.braves_bad_air && (refused_for_air(goal.target) || in_bad_air(goal.target)) && !is_eva_ready() && !(goal.on_internals && can_kit_up_for(goal.target)) && !on_own_air_in(goal.target))
		var/spot = REF(get_turf(goal.target))
		if(world.time < LAZYACCESS(air_refusals, spot))
			bot_log_verbose(src, "no air where [goal.target] is a moment ago - not doing [goal.type] yet")
			return FALSE
		for(var/old in air_refusals?.Copy()) //what's had its minute
			if(air_refusals[old] <= world.time)
				air_refusals -= old
		LAZYSET(air_refusals, spot, world.time + 1 MINUTES)
		bot_log(src, "[goal.target] is somewhere I can't breathe and I'm not suited up - not doing [goal.type], nor anything else there for a minute")
		return FALSE
	if(goal_is_resting(goal))
		bot_log_verbose(src, "not trying [goal.type] on [goal.target] again just yet - it hasn't worked")
		return FALSE
	if(goal.lawful && !goal.never_rests && no_way_in_lately(goal.target)) //bot_movement.dm
		bot_log_verbose(src, "no way into where [goal.target] is lately - not trying [goal.type] there yet")
		return FALSE
	// Both arms gone or hurt past use: nothing that wants a hand is set off for (a meal, a part, a console), as a person with no hands doesn't.
	// A Scientist who lost an arm to the experimentor's fireball, the other hurt past use, went for a boiled egg, a scanning module, the R&D
	// consoles and a vending machine in turn and gave up on every one at "no hand that works", 14 times in ten minutes (Bot Shift fin1205c
	// run7, Cam Oyelaran). What it does about its arms (self_heal, seek_medbay_healing) isn't an everyday errand and is let through.
	if(goal.lawful && !goal.never_rests && !use_a_working_hand())
		if(world.time >= next_keep_clear_note)
			next_keep_clear_note = world.time + 1 MINUTES
			bot_log(src, "no hand that works - not doing [goal.type]")
		return FALSE
	if(cardless_rest_on(goal)) //bot_movement.dm: no ID on it, and that kind of errand found no way in lately
		bot_log_verbose(src, "no ID on me and [goal.type] found no way in a moment ago - not trying it for [goal.target]")
		return FALSE
	if(goal.exclusive)
		if(taken_by_another(goal.target))
			bot_log_verbose(src, "[goal.target] is already being seen to - leaving [goal.type] to them")
			return FALSE
		GLOB.bot_work_claims[REF(goal.target)] = src
	goal.strategies = goal.get_strategies(src)
	// Where a break-in set off from: the way back out (break_out_the_way_it_came(), goals/greytide.dm). Not a second one from inside the first.
	var/datum/bot_goal/tide/break_in = goal
	if(istype(break_in) && break_in.is_break_in && (world.time >= broke_in_until || !broke_in_from))
		broke_in_from = get_turf(owner)
	stop_pursuit()
	current_goal = goal
	state = BOT_STATE_GOAL
	update_gait()
	if(!suspended_goal)
		goal_suspend_count = 0 //fresh top-level goal, not a tool-fetch nested under one
	try_next_strategy()
	return TRUE

/datum/bot_brain/proc/try_next_strategy()
	if(!current_goal || !current_goal.strategies || !current_goal.strategies.len)
		if(find_another_way()) //foundation/another_way.dm
			return
		give_up_goal()
		return
	var/datum/bot_strategy/S = current_goal.strategies[1]
	current_goal.strategies.Cut(1, 2)
	if(!S.is_feasible(src))
		try_next_strategy()
		return
	current_strategy = S
	current_step_index = 1
	bot_log(src, "trying [S.type] for [current_goal.type] (target: [current_goal.target] @ [bot_coord(get_turf(current_goal.target))])")
	run_current_step()

/datum/bot_brain/proc/run_current_step()
	if(QDELETED(owner))
		return //the body went while a click or a walk was asleep, and its goal's next step is what woke: nobody to run it with (a kill-mode gym, bot-gym-kill)
	if(!current_strategy || !current_strategy.steps || current_step_index > current_strategy.steps.len)
		goal_succeeded()
		return
	// Capture what we need to log BEFORE calling execute() - a step (ensure_tools,
	// acquire_captains_id.dm, is the one that actually does this) can synchronously
	// give up the ENTIRE goal from inside its own execute() call (seek_tool_for_obstacle()
	// hitting goal_suspend_count's cap), which clears current_strategy/current_goal
	// before execute() even returns. Referencing current_strategy AFTER that call, as
	// this logging used to, crashed reading .steps off a now-null current_strategy.
	var/datum/bot_step/step = current_strategy.steps[current_step_index]
	var/step_type = step.type
	var/step_index = current_step_index
	var/step_count = current_strategy.steps.len
	// A step that sleeps (a human_pause(), a craft) can wake after an urgent duty has dropped its goal and started another: its FAIL then
	// landed on the new goal's strategy (max_attempts 1), which failed in the same tick it was begun. Fin1205c run10, the supermatter's loop
	// switched off: Noel Abernathy dropped a craft for "Mix to Gas", the craft's step woke with FAIL six hundredths of a second later and the
	// pump was given up on and left alone for minutes; Riley Osei the same with a camera job, on the same pump.
	var/datum/bot_goal/running_goal = current_goal
	var/result = step.execute(src)
	bot_log_verbose(src, "run_current_step: step [step_index]/[step_count] ([step_type]) -> [result == GOAL_STEP_PENDING ? "PENDING" : (result == GOAL_STEP_SUCCESS ? "SUCCESS" : "FAIL")]")
	if(result == GOAL_STEP_PENDING)
		return
	if(current_goal != running_goal)
		return //its goal is gone: the result isn't the next goal's to carry
	advance_goal_step(result == GOAL_STEP_SUCCESS)

/datum/bot_brain/proc/on_goal_pursuit_finished(atom/target, success)
	bot_log_verbose(src, "on_goal_pursuit_finished: target=[target], success=[success]")
	advance_goal_step(success)

/// The step's over: a success goes to the next step, a failure retries the strategy up to its max_attempts and then tries the next one.
/datum/bot_brain/proc/advance_goal_step(success)
	if(!current_strategy || QDELETED(owner))
		return //no goal, or the body's gone (above)
	if(!success)
		current_strategy.attempts++
		if(current_strategy.attempts < current_strategy.max_attempts)
			run_current_step()
		else
			bot_log(src, "[current_strategy.type] failed (target: [current_goal.target] @ [bot_coord(get_turf(current_goal.target))])")
			try_next_strategy()
		return
	current_step_index++
	run_current_step()

/// Done: its streak of failures is forgotten, on_success() chains whatever comes next, the goal ends.
/datum/bot_brain/proc/goal_succeeded()
	bot_log(src, "goal [current_goal?.type] succeeded (target: [current_goal?.target] @ [bot_coord(get_turf(current_goal?.target))])")
	if(current_goal)
		LAZYREMOVE(give_up_streaks, current_goal.give_up_key())
		LAZYREMOVE(give_up_levels, current_goal.give_up_key())
		LAZYREMOVE(give_up_levels, "[current_goal.type]")
	var/wander_before = next_wander_time
	current_goal?.on_success(src)
	var/wait_asked = next_wander_time != wander_before ? next_wander_time : 0 //see end_goal()
	if(current_goal?.flavor_success && someone_to_talk_to()) //"Found a screwdriver." to an empty room, otherwise
		bot_say(owner, current_goal.flavor_success)
	end_goal()
	if(wait_asked > next_wander_time)
		next_wander_time = wait_asked

/datum/bot_brain/proc/give_up_goal()
	note_gave_up(current_goal) //admin/bot_crew_panel.dm: before the line below, which would be the last line it has
	bot_log(src, "giving up on [current_goal?.type] (target: [current_goal?.target] @ [bot_coord(get_turf(current_goal?.target))])")
	note_give_up(current_goal)
	var/wander_before = next_wander_time
	current_goal?.still_no_way_in(src) //foundation/another_way.dm
	current_goal?.on_give_up(src)
	var/wait_asked = next_wander_time != wander_before ? next_wander_time : 0 //see end_goal()
	let_go_of_given_up(current_goal)
	put_aside(current_goal) //foundation/another_way.dm
	// Only the captain's-ID goal gets auto-retried (handle_wander(), bot_brain.dm) - this
	// used to be set on EVERY give-up, so a doctor losing track of a patient or a
	// security officer's suspect breaking free would, a minute or two later, send that
	// bot off to break into the captain's office.
	if(istype(current_goal, /datum/bot_goal/acquire_captains_id))
		goal_giveup_time = world.time + grown_rest("[current_goal.type]", rand(600, 1200))
	end_goal()
	if(wait_asked > next_wander_time)
		next_wander_time = wait_asked

/// A job given up with what it had the bot dragging still in tow: it lets go, as a person does whose plan is off. A roboticist gave up a
/// barricade and kept the easel in tow through a drink and a medibot and into the one-tile way by Robotics' maintenance door, where the
/// easel behind it shut it in behind a doctor stood in the way out: 102 s stuck (atl_final run6, Jean Kovac). What the job was after, or
/// what its walk set off dragging (haul_load) unless a job put off for this one is still to go back to. Not a person: a patient or a
/// prisoner in tow is the job's own business.
/datum/bot_brain/proc/let_go_of_given_up(datum/bot_goal/goal)
	var/atom/movable/dragged = owner?.pulling
	if(!goal || !dragged || isliving(dragged))
		return
	if(dragged != goal.target && (dragged != haul_load || suspended_goal))
		return
	owner.stop_pulling()
	bot_log(src, "letting go of [dragged]: what it was for is off")

/// The same for jobs put down for a duty that can't wait (drop_goals()). The one put off for this one goes as well, and its haul with it.
/datum/bot_brain/proc/let_go_of_dropped()
	var/atom/movable/dragged = owner?.pulling
	if(!dragged || isliving(dragged))
		return
	if(dragged != haul_load && dragged != current_goal?.target && dragged != suspended_goal?.target)
		return
	owner.stop_pulling()
	bot_log(src, "letting go of [dragged]: what it was for is off")

/datum/bot_brain
	/// give_up_key() -> times running the bot has given up on it.
	var/list/give_up_streaks
	/// give_up_key() -> when it's worth trying again. See note_give_up().
	var/list/give_up_rests
	/// give_up_key() (or "[goal type]" for the captain's-ID retry) -> how many rests that has had without a success since: each is twice the last
	/// (grown_rest()). Forgotten when the goal succeeds (goal_succeeded()).
	var/list/give_up_levels

/// What the bot remembers a failed goal by: what it was and what it was after. A string, so remembering a target
/// doesn't keep it from being deleted.
/datum/bot_goal/proc/give_up_key()
	return "[type] [REF(target)]"

/// Most goals have their own memory of what failed (on_give_up()), but not all of them do, and it only takes one to
/// keep a bot going round the same failure all shift: a Chief Engineer tried for the same hardsuit 1,079 times. Doing
/// the same thing to the same target and failing a few times in a row, a person moves on and comes back to it later.
/// Goals that are about staying alive (never_rests) always get another go. That used to be all the braves_bad_air ones,
/// and three of Endo's engineers spent an hour on one air alarm behind a firelock they couldn't get past.
/datum/bot_brain/proc/note_give_up(datum/bot_goal/goal)
	if(!goal?.target || goal.never_rests)
		return
	var/key = goal.give_up_key()
	var/streak = LAZYACCESS(give_up_streaks, key) + 1
	if(streak < BOT_GIVE_UP_LIMIT)
		LAZYSET(give_up_streaks, key, streak)
		return
	give_up_streaks -= key
	var/rest = grown_rest(key, BOT_GIVE_UP_REST)
	LAZYSET(give_up_rests, key, world.time + rest)
	bot_log(src, "[goal.type] on [goal.target] isn't working - leaving it alone for [round(rest / (1 MINUTES))] minutes")

/// How long to leave something alone that keeps failing: `base` the first time, twice that the second time running, and so on up to
/// BOT_GIVE_UP_REST_CAP, until it works (goal_succeeded() forgets `key`). Rests were always the same length, so a goal that could never work (the
/// captain's ID with the captain alive, in the batch's every shift) was tried again every five minutes, or every minute or two, all shift.
/datum/bot_brain/proc/grown_rest(key, base)
	var/level = LAZYACCESS(give_up_levels, key)
	LAZYSET(give_up_levels, key, level + 1)
	return min(base * (2 ** min(level, 6)), BOT_GIVE_UP_REST_CAP)

/// Whether this goal on this target has been failing and is being left alone for now (note_give_up()). Not a never_rests goal.
/datum/bot_brain/proc/goal_is_resting(datum/bot_goal/goal)
	return give_up_rests && !goal.never_rests && world.time < LAZYACCESS(give_up_rests, goal.give_up_key())

/// goal_is_resting() for a goal of goal_type on target, before there's a goal to ask: a finder passes over what that goal would be turned down
/// on. A bartender started a drink every few seconds for a glass from the Booze-O-Mat it was resting from, and gave each up at its first step
/// (fin1205b run11, Sam Delacroix).
/datum/bot_brain/proc/goal_type_resting_on(goal_type, atom/target)
	return give_up_rests && world.time < LAZYACCESS(give_up_rests, "[goal_type] [REF(target)]")

/// Back to wandering (or to the fight it was in before the goal), the walk stopped and the claim let go. A goal parked for a tool fetch is resumed.
/datum/bot_brain
	/// A stay somewhere that the goals in the middle of it don't end (a bartender's behind its bar, start_bar_stay(), goals/bartender.dm):
	/// till then, while it's still in stay_spot's room, a goal's end leaves the stroll clock at it (end_goal()).
	var/stay_until = 0
	var/turf/stay_spot

/datum/bot_brain/proc/end_goal()
	// The goal that just ended may still have an active pursuit in flight (a move_to
	// step's self-rescheduling movement timer chain, bot_movement.dm) - without
	// cancelling it here, that pursuit keeps walking the bot toward a destination
	// nothing cares about anymore, and if it ever finishes, finish_pursuit() ->
	// on_goal_pursuit_finished() -> advance_goal_step() would run against whatever
	// current_strategy happens to be BY THEN (null, or a totally unrelated goal's
	// strategy if one was assigned since) - already guarded against crashing
	// (advance_goal_step() checks current_strategy first), but still wrong behavior.
	stop_pursuit()
	release_claim(current_goal)
	current_goal?.setback?.goal = null //the two hold each other, and neither would be collected (foundation/another_way.dm)
	current_goal = null
	current_strategy = null
	current_step_index = 0
	state = state_before_combat || BOT_STATE_WANDER
	state_before_combat = null
	// Free to stroll again at once - but not out of a wait the goal's own on_success() or on_give_up() asked for (goal_succeeded(),
	// give_up_goal() put it back after this), nor out of a stay it's in the middle of while it's still in the stay's room (stay_until).
	// Both were thrown away here: a bartender back behind the bar for a minute or three was off on a stroll the same second, 90 times of 133
	// in four shifts, and walked back by its duty (Bot Shift night29, goals/bartender.dm start_bar_stay()).
	next_wander_time = world.time
	if(world.time < stay_until && stay_spot && owner && get_area(owner) == get_area(stay_spot))
		next_wander_time = stay_until
	tidy_hands_at = world.time + rand(15, 50) //what the job needed in hand goes away a moment after (tidy_hands(), bot_human.dm)

	if(suspended_goal)
		current_goal = suspended_goal
		current_strategy = suspended_strategy
		current_step_index = suspended_step_index
		suspended_goal = null
		suspended_strategy = null
		suspended_step_index = 0
		state = BOT_STATE_GOAL
		bot_log(src, "resuming [current_goal.type] after fetching tools (target: [current_goal.target] @ [bot_coord(get_turf(current_goal.target))])")
		update_gait()
		resume_goal()
		return
	update_gait()

/// Walks instead of running for as long as the goal in hand asks it to (bot_goal.careful), and back to a run after.
/datum/bot_brain/proc/update_gait()
	if(QDELETED(owner)) //gave up because there's no body left to walk with: an explosion, say
		return
	var/should_walk = !!current_goal?.careful
	if(should_walk != (owner.m_intent == MOVE_INTENT_WALK) && (should_walk || walking_for_goal))
		owner.toggle_move_intent()
	walking_for_goal = should_walk

/datum/bot_brain/proc/resume_goal()
	if(!current_goal || !current_strategy)
		state = BOT_STATE_WANDER
		return
	if(!current_strategy.is_feasible(src))
		try_next_strategy()
		return
	run_current_step()

/// One tick of BOT_STATE_GOAL. A bot on an errand isn't seated, and a goal nothing is driving is failed: a walk that hasn't changed tile for 20 s with no door,
/// route search or click to account for it, or a step that isn't a walk and has been quiet for three minutes. Bot Shift called both a freeze (a chemist stood
/// thirteen minutes, two runs running, 2026-10-04).
/datum/bot_brain/proc/handle_goal()
	if(owner.buckled)
		owner.buckled.unbuckle_mob(owner, force = TRUE)
	// A goal that nothing is driving any more. A walk can end while its goal is parked for a tool fetch
	// (suspend_goal_for(), bot_items.dm - the fetch's search yields, and the old walk gives up at a locked door
	// in the meantime): the failure is reported to a brain with no goal, so to nobody, and the goal comes back
	// with a "walk there" step no walk belongs to - or doesn't come back at all. Either way the bot stood where
	// it was for the rest of the shift (Bot Shift, 2026-10-04: a chemist frozen for 13 minutes, two runs running).
	// The same thing can leave the walk on record with nothing moving it (the step chain that was driving it bowed
	// out as "replaced"), so a walk that hasn't changed tile in 20 seconds counts too - while it's actually working
	// on a door, searching for a route or mid-click it's excused, and a bot that was knocked down starts the clock again.
	var/turf/here = get_turf(owner)
	if(here != goal_progress_turf || world.time > goal_last_handled + 2 SECONDS)
		goal_progress_turf = here
		goal_progress_time = world.time
	goal_last_handled = world.time
	var/datum/bot_step/step = (current_strategy && current_step_index && current_step_index <= length(current_strategy.steps)) ? current_strategy.steps[current_step_index] : null
	// A step of clicks whose chain has stopped (a timer's call that found the bot elsewhere for a moment, say) is taken up again after half a
	// minute, not left three minutes for the check below to fail it.
	if(step == goal_watch_step && istype(step, /datum/bot_step/paced))
		var/datum/bot_step/paced/P = step
		if(P.clicks_lost())
			bot_log(src, "[step.type]'s clicks stopped [round((world.time - P.click_due) / 10)] s ago[P.in_click ? ", one asleep mid-click" : ""] - taking them up again")
			bot_tally("paced clicks taken up again")
			INVOKE_ASYNC(P, TYPE_PROC_REF(/datum/bot_step/paced, pick_up_clicks), src)
			return
	// A step that isn't a walk has nothing below to notice it has died - whatever was meant to finish it (a timer
	// chain, a callback, a proc that runtimed) is gone and the bot stands there for good. Long enough that nothing
	// legitimate looks like it: three minutes on the one step, the last ninety seconds of them without the bot
	// moving, clicking or being in the middle of anything (the same clock Bot Shift calls a freeze by).
	if(step != goal_watch_step)
		goal_watch_step = step
		goal_watch_since = world.time
	else if(step && !step.waits_on_walk && world.time > goal_watch_since + 3 MINUTES && world.time > telemetry_last_activity + 90 SECONDS && !repathing && !busy_clearing)
		bot_log(src, "[current_goal?.type] has gone quiet on [step.type] - counting that step as failed")
		goal_watch_since = world.time
		stop_pursuit()
		advance_goal_step(FALSE)
		return
	var/stalled = !current_goal || (step?.waits_on_walk && (!pursuing_kind || world.time > goal_progress_time + 20 SECONDS))
	if(!stalled || goal_chain_pending || repathing || busy_clearing || world.time < mid_click_until)
		goal_stalled_since = 0
		return
	if(!goal_stalled_since)
		goal_stalled_since = world.time
		return
	if(world.time < goal_stalled_since + 3 SECONDS)
		return
	goal_stalled_since = 0
	goal_progress_time = world.time
	if(!current_goal)
		bot_log(src, "still set on a goal that's gone - back to my rounds")
		state = BOT_STATE_WANDER
		return
	// Stopped by a beast it fought on the way (mind_fauna()): on with the walk. A miner kiting a goliath on its way in from the ash had the
	// walk given up, went the long way round and burned (Bot Shift batch real_b106_miner run4, Drew Halvorsen).
	if(step?.waits_on_walk && world.time < fauna_stopped_walk_at + 10 SECONDS && current_goal.target && pursue(current_goal.target, "goal", force = TRUE))
		fauna_stopped_walk_at = -1 MINUTES
		bot_log(src, "on with the walk to [current_goal.target] after the beast")
		return
	// The walk it tried can drop the goal. A miner fighting a legion on its way to the shuttle had it go, and this read a goal that was gone
	// (Bot Shift n1213d run4, Blake Ferreira).
	if(!current_goal)
		return
	// Something it stopped for on the way ended the walk: a dropped RPED or its ID card picked back up. The walk's still to be done, so it sets
	// off again, once. The whole job was given up for it, the sleeper it was off to upgrade a few tiles further on (Bot Shift night_base run4,
	// Drew Halvorsen; and now and then the gym's engineer whose ID falls at the APC).
	var/datum/bot_step/move_to/walk = step
	if(istype(walk) && !walk.set_off_again && !pursuing_kind)
		walk.set_off_again = TRUE
		bot_log(src, "stopped on the way to [walk.step_target || current_goal.target] - setting off again")
		run_current_step()
		return
	bot_log(src, "[current_goal.type] has stalled with nothing walking it - counting that step as failed")
	stop_pursuit()
	advance_goal_step(FALSE)

/// What a person would actually take out of a locker: the specific thing they came for, or - on a
/// general "grab something useful" trip - loose tools they don't already have. Never a whole
/// toolbox as a side-grab (it fills a hand for the rest of the trip).
/proc/bot_wants_from_locker(datum/bot_brain/bot, obj/item/I, needed_type)
	if(needed_type)
		return istype(I, needed_type)
	if(istype(I, /obj/item/storage/toolbox))
		return FALSE
	return !bot.already_carries_matching_tool(I)

#undef BOT_GIVE_UP_REST_CAP
