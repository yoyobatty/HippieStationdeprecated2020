// How a bot walks: one walk at a time, a route planned for it, and a step taken on a timer.
//
// The player pathway: a person picks somewhere to go, looks for the way, walks it a tile at a time, opens or gets past what's in the way as
// they come to it, goes another way when it can't be got past, and gives up when nothing works. A bot does the same, never faster than a
// person walks and never through anything a person couldn't get through.
//
//  - pursue(target, kind) starts a walk. `kind` says what it's for: "goal" (a goal's move_to step), "wander" (a stroll), "follow" (to
//    or after a person or thing; the walks inside paced steps), "item" (a pick-up on a stroll), "locker", "arrest", "combat", "hand_over",
//    "flames" (out of a hazard, bot_hazards.dm). It's the only way a walk begins.
//  - repath() plans the route (do_repath()), asking a little more of the bot at each pass: a plain route over doors its ID opens; then one
//    through locked doors and windows it could force (not for a stroll or everyday work: pursuit_is_lawful()); then over furniture; then
//    past things it could move (foundation/clear_way.dm). The search is bot_path_to() (bot_pathing_permissive.dm), run by the path engine
//    (bot_path_engine.dm).
//  - step_next_node() takes one step and schedules the next (schedule_step(), run by SSbot_steps): what's in the way first
//    (try_clear_obstruction(), bot_items.dm: doors, windows, people, crates), the floor ahead (mind_the_footing(), bot_hazards.dm), then
//    bot_step_towards(): the Move() a key press makes. A step that doesn't happen is tried again at once a few times (a door finishing
//    opening), then on_stuck_timeout() works out why and plans again; the third time at the same tile the walk is given up.
//  - finish_pursuit() ends a walk and tells the brain (on_pursuit_finished(), bot_brain.dm): the goal's step goes on, or fails.
//  - watch_for_freeze() is the backstop: an errand with no step taken for 90 s is given up, a stroll for 45 s.
// Called from the goals' move_to steps (bot_goals.dm), the wander and fight code (bot_brain.dm, bot_fighting.dm, goals/). The pace of a walk
// (the stops to look round, the step past a corner) is bot_human.dm's walk_pause() and corner_overshoot().

/// Deciseconds a walk waits before looking again when the next tile is somebody else's for the moment (the one it was swapped off, in the way
/// of what it's hauling) or it can't move yet: a wait, not being stuck.
#define BOT_STEP_WAIT 5
/// The same while floating with nothing to push off (float_without_a_hold(), bot_hazards.dm).
#define BOT_STEP_FLOAT_WAIT 8
/// How soon a step that didn't happen is tried again, up to BOT_QUICK_STEP_RETRIES times (bot_human.dm): a door finishing its opening animation.
#define BOT_STEP_RETRY 2
/// After those, how long before on_stuck_timeout() looks into why it isn't moving.
#define BOT_STUCK_CHECK 10
/// How long a walk with no way there is taken as still having none, from the same tile by the same rules (do_repath())
#define BOT_NO_PATH_MEMO (5 SECONDS)

/datum/bot_brain
	var/list/current_path
	var/pursuing_kind
	var/atom/pursue_target
	/// One more for each walk pursue() begins. A walk given up at something in its way, and another begun to the same place from inside that
	/// step (a stroll's next pick, the same spot), read as the same walk by its kind and target: the step went on, found the old route gone,
	/// and ended the new walk as arrived (do_step_next_node()), the stroll's search left with no target (Bot Shift blockers5, 13 in 12 shifts).
	var/pursuit_serial = 0
	var/stuck_timer_id // a step too far off for SSbot_steps' ring goes on a timer (schedule_step())
	/// SSbot_steps' tick for its next walk step, 0 for none (schedule_step(), subsystem/bot_steps.dm)
	var/step_due = 0
	/// Set: that step is on_stuck_timeout(this) rather than step_next_node()
	var/turf/step_stuck_node
	// Read by bot_can_astar_pass_permissive() (bot_pathing_permissive.dm) - repath()
	// toggles this around its two permissive passes so climbing over furniture is only
	// ever chosen when there's truly no other way through, not just because it's
	// shorter than walking around.
	var/pathing_allow_climb = TRUE
	/// Until when this bot stays where it is because somebody asked it to (hold_still_for()).
	var/stand_still_until = 0
	/// REF() of the person it's stood waiting on to move out of its way (person_hold()), so it says so once
	var/person_held_for
	/// world.time while a walk is being ended for somebody stood in the way, for on_pursuit_finished() (bot_brain.dm): not the room's fault
	var/person_in_the_way_at = 0
	// Set around the climbing pass when it's run for a stroll or an everyday errand (a bot hemmed in by
	// furniture, see is_hemmed_in()): over a table, yes - through a locked door or a window, still no.
	var/pathing_climb_only = FALSE
	// Set only around the "smash through tables" pathing pass (needs a strong weapon).
	var/pathing_allow_smash_tables = FALSE
	// Climbing a structure moves the bot in the STRUCTURE's own facing direction
	// (obj/structure/proc/do_climb()), not toward wherever the path actually wants to
	// go, and crossing one tile of furniture takes two separate climb_structure() calls
	// (climb onto it, then climb off) - each a ~2s do_mob() channel that can outlast a
	// single stuck-timeout window. That combination can leave a bot re-climbing the same
	// tile indefinitely without ever converging on progress. These track repeated
	// stuck-timeouts at the exact same node so that loop gets cut short instead of
	// running forever - see on_stuck_timeout().
	var/turf/last_stuck_turf
	var/stuck_repeat_count = 0
	// Tracks repeated failures to clear the SAME blocking object (a door that keeps
	// failing to hack, etc) - turf-identity tracking above isn't reliable for this:
	// repath() can legitimately produce a slightly different current_path each retry
	// (e.g. bot_reachable_permissive's pass 2 "succeeding" toward the same unhackable
	// door every time) even though the actual obstacle never changes, which let a
	// pursuit stuck on one un-clearable object loop indefinitely instead of ever
	// hitting the turf-based repeat cutoff - see try_clear_obstruction()'s
	// handle_blocker_failure() (bot_items.dm).
	var/atom/last_failed_blocker
	var/failed_blocker_count = 0
	// Same idea as failed_areas (bot_brain.dm) but per-obstacle instead of per-area:
	// handle_blocker_failure() giving up on one door only means THAT pursuit stops
	// walking into it - the count resets on every fresh pursue() (bot_movement.dm), so
	// without this, a brand new pursuit (the goal's next strategy, or just ordinary
	// wandering afterward) that happens to route through the exact same currently-
	// unhackable door would cheerfully walk back into it and grind through the same
	// 3-4 failed attempts again. This makes that avoidance persist for a while, the
	// same way failed_areas does for whole areas.
	var/list/failed_blockers
	// Set by repath() right before it gives up, so callers of on_pursuit_finished()
	// (bot_brain.dm) can log WHY a pursuit failed, not just that it did - see
	// bot_log_verbose() below.
	var/last_path_fail_reason
	/// What the last walk found no way to, till a way to anything is found (no_way_to())
	var/last_no_path_ref //REF(): not a hold on something that may be deleted
	/// The walks just found to have no way, by start tile and rules -> until when that's taken as still so (do_repath())
	var/list/no_path_memo
	// Set while step_next_node() is inside try_clear_obstruction() (bot_items.dm), which
	// can yield for real time - clear_one_blocker() -> climb_structure() runs a ~2s
	// do_mob() channel, and seek_tool_for_obstacle() can suspend the current pursuit
	// and start a brand new one (going to fetch a missing tool) from several calls
	// deep inside that same yield. Both mean current_path/pursuing_kind/pursue_target
	// can change out from under the outer step_next_node() call while it's still
	// suspended waiting for try_clear_obstruction() to return. pursue() checks this to
	// defer a nested pursuit's repath() to next tick instead of racing the outer call,
	// and step_next_node() checks pursuing_kind/pursue_target against what it started
	// with to detect exactly that replacement and bail out cleanly - see both procs.
	var/busy_clearing = FALSE
	// Guards repath() itself against re-entrancy - see repath()'s comment.
	var/repathing = FALSE
	/// When the route search in progress began: one going on for half a minute has died under itself (repath()).
	var/repath_started_at = 0
	// Set by do_repath() when a NEW pursuit replaced the one it was computing a route for
	// while it was yielding inside the pathfinder - see repath().
	var/repath_superseded = FALSE

/datum/bot_brain
	/// Where it was, and since when, for watch_for_freeze().
	var/turf/freeze_watch_turf
	var/freeze_watch_since = 0
	/// When watch_for_freeze() last looked
	var/freeze_watch_last = 0

/// On its way somewhere for an errand and not a step taken in a minute and a half: whatever's gone wrong under it, a person would
/// have given up and done something else long since. Bots stood for six and ten minutes on one walk (the user: "standing or
/// pacing"), the move to it never finishing and never failing. Not while it's held, cuffed, down, seated or being dragged.
/datum/bot_brain/proc/watch_for_freeze()
	var/turf/here = get_turf(owner)
	var/errand = state == BOT_STATE_GOAL && current_goal
	// A walk with no errand behind it, a stroll or a friend's walk: it stood on one tile for four minutes with a route to somewhere, in
	// wander with no goal for this to look at (Micah Pemberton, play1114b run7)
	var/stroll = state == BOT_STATE_WANDER && !current_goal
	// Not looked at for a while (a gym bot between goals doesn't look, nor one held up above this in process()): the clock starts again
	// here, not from a walk that ended long before on the same tile. A Security Officer's next go at a prisoner was given up a second
	// into it as "hasn't moved in 92s", 88 of them stood between goals (gym, night 2026-12-06).
	var/looked_lately = world.time - freeze_watch_last <= 10 SECONDS
	freeze_watch_last = world.time
	if(!looked_lately || here != freeze_watch_turf || !pursuing_kind || !(errand || stroll))
		freeze_watch_turf = here
		freeze_watch_since = world.time
		return
	if(world.time - freeze_watch_since < (errand ? 90 SECONDS : 45 SECONDS) || owner.incapacitated() || owner.handcuffed || owner.buckled || owner.pulledby)
		return
	if(!errand)
		if(world.time < stand_still_until) //it was asked to stay put
			return
		bot_log(src, "hasn't moved in [round((world.time - freeze_watch_since) / 10)]s on a walk to [pursue_target] - dropping it")
		bot_tally("unfroze a stroll")
		freeze_watch_since = world.time
		busy_clearing = FALSE
		repathing = FALSE
		stop_pursuit()
		next_wander_time = world.time + rand(3 SECONDS, 8 SECONDS)
		return
	bot_log(src, "hasn't moved in [round((world.time - freeze_watch_since) / 10)]s on its way to [pursue_target] for [current_goal.type] - giving that up")
	bot_tally("unfroze")
	freeze_watch_since = world.time
	busy_clearing = FALSE //whatever it was waiting on in there has long since stopped mattering
	repathing = FALSE
	stop_pursuit()
	give_up_goal()

/// Whether it's on a walk and moving along it, not told to stand still: somebody who'll be out of the way in a moment, or swaps places with whoever
/// walks into it.
/datum/bot_brain/proc/is_walking_on()
	return pursuing_kind && length(current_path) && world.time >= stand_still_until

/// Whether the walk in progress keeps to where the bot is allowed to go: a stroll, keeping up with someone it's
/// tagging along with (bot_chatter.dm), or everyday work (bot_goal.lawful).
/datum/bot_brain/proc/pursuit_is_lawful()
	// A greytider that hacked its way somewhere it has no access to gets back out the same way. One cook got into maintenance on a raid
	// and spent the rest of the shift in there, giving up 24 dishes at the end of the route search for want of a door its ID opened.
	if(greytider && stray_without_access())
		return FALSE
	if(pursuing_kind == "wander" || pursuing_kind == "follow" || pursuing_kind == "item" || pursuing_kind == "locker") //a scientist once hacked the kitchen door for a bottle of enzyme
		return TRUE
	return pursuing_kind == "goal" && current_goal?.lawful

/datum/bot_brain
	/// Places an everyday errand lately found no way into -> until when errands there are let be (no_way_in_lately()).
	var/list/no_way_into
	/// The same places -> how long that was (note_no_way_in() makes the next one longer)
	var/list/no_way_into_rest

/// What a place is, for no_way_into: the room, but not maintenance (one area in pieces, doors between them) nor the room it's in
/// (a way it can't get across its own room is something in the way, not a locked door). A Bot Gym arena is all one room: the tile.
/datum/bot_brain/proc/no_way_key(atom/A)
	var/turf/T = get_turf(A)
	if(!T)
		return null
	if(gym_run)
		return T
	var/area/where = T.loc
	if(istype(where, /area/maintenance) || where == get_area(owner))
		return null
	return where

/// An everyday errand found no way there: errands in the same room are let be for two minutes. Turning each one down after a few
/// tries only rested that one thing, and a room is full of them: a botanist cut off from Hydroponics by bad air went for one tray
/// after another and gave up 76 times, an engineer outside Engineering 72 times on the supermatter's kit.
/// The same room again soon after its rest ran out: twice as long, to eight minutes. A cook cut off from the kitchen by a breach went back to
/// cooking as each two minutes ran out, gave up again at once, and again, seven times in 18 minutes (Bot Shift blockers9 run6, Bailey Rourke;
/// run2, Corey Ishikawa, shut in by a fire).
/datum/bot_brain/var/list/no_way_fire_rest

/datum/bot_brain/proc/note_no_way_in(atom/destination)
	note_cardless_no_way()
	var/key = no_way_key(destination)
	if(!key)
		return
	var/rest = 2 MINUTES
	var/last_until = LAZYACCESS(no_way_into, key)
	if(last_until)
		if(world.time < last_until)
			return //let be already
		if(world.time < last_until + 3 MINUTES)
			rest = min((LAZYACCESS(no_way_into_rest, key) || 2 MINUTES) * 2, 8 MINUTES)
	// Flames about it or the place (the hazard map, bot_hazards.dm): out in seconds where there's nothing to feed them, and nothing to do
	// with the place. An engineer whose techfab caught fire by the RPED found no way back to it, and the tile was let be two minutes, the
	// rest of the gym's run (night 2026-12-06). 20 s, and the next rest there no longer for it.
	if(bot_fire_about(owner) || bot_fire_about(destination))
		// If it happens again soon after with the fire still going, the rest doubles each time, up to two minutes. An engineer found no way
		// to the same alert console every twenty seconds for five minutes while the fire burned on (Bot Shift night7 run10, Charlie Vasquez).
		var/fire_rest = 20 SECONDS
		if(last_until && world.time < last_until + 1 MINUTES)
			fire_rest = min((LAZYACCESS(no_way_fire_rest, key) || 20 SECONDS) * 2, 2 MINUTES)
		LAZYSET(no_way_fire_rest, key, fire_rest)
		LAZYSET(no_way_into, key, world.time + fire_rest)
		if(!LAZYACCESS(no_way_into_rest, key))
			LAZYSET(no_way_into_rest, key, 1 MINUTES)
		return
	LAZYSET(no_way_into, key, world.time + rest)
	LAZYSET(no_way_into_rest, key, rest)

/datum/bot_brain
	/// Everyday errands (goal types) it set off on with no ID on it at all and found no way in -> until when it leaves that kind of errand
	/// alone: a person with no card stops trying every department's doors one after another (note_cardless_no_way()).
	var/list/cardless_rests

/// An everyday errand found no way in, and it has no ID on it at all (not worn, not in a hand, not in a PDA): that kind of errand is let
/// be for five minutes, or until it holds a card again (assign_goal()). A Scientist whose ID was lost at the HoP's desk set off for the
/// Robotics, Core and Experimentor R&D consoles in turn, 13 times in ten minutes, each given up at the first step; every room it had no way
/// into was let be on its own (note_no_way_in()), and there are more rooms than that (Bot Shift fin1205c run1, Devon Whitfield).
/datum/bot_brain/proc/note_cardless_no_way()
	if(!had_a_card || route_card() || !current_goal?.lawful || current_goal.never_rests)
		return
	if(LAZYACCESS(cardless_rests, current_goal.type) > world.time)
		return
	LAZYSET(cardless_rests, current_goal.type, world.time + 5 MINUTES)
	bot_log(src, "no ID on me and no way in for [current_goal.type] - none of that till I've a card")

/// Whether this goal is one it found no way in for while it had no card, and still hasn't one (note_cardless_no_way()).
/datum/bot_brain/proc/cardless_rest_on(datum/bot_goal/goal)
	if(!cardless_rests || !goal.lawful || goal.never_rests || !had_a_card)
		return FALSE
	if(route_card())
		cardless_rests = null //it's got one again
		return FALSE
	return world.time < LAZYACCESS(cardless_rests, goal.type)

/// Whether an everyday errand at A is one it lately found no way into: the room, for two minutes (note_no_way_in()).
/datum/bot_brain/proc/no_way_in_lately(atom/A)
	if(!no_way_into)
		return FALSE
	var/key = no_way_key(A)
	return key && LAZYACCESS(no_way_into, key) > world.time

/datum/bot_brain
	/// A Bot Gym scenario's stand-in for being somewhere its ID has no business (stray_without_access()).
	var/gym_strayed = FALSE

/// Somewhere its ID doesn't let it in or out of: maintenance, with no maintenance access.
/datum/bot_brain/proc/stray_without_access()
	if(gym_run)
		return gym_strayed
	if(!istype(get_area(owner), /area/maintenance))
		return FALSE
	var/obj/item/card/id/card = route_card()
	return !(ACCESS_MAINT_TUNNELS in card?.access)

// precomputed_path: an already-verified route (acquire_tool's is_reachable(),
// goals/acquire_tool.dm, is the current source) to use AS-IS instead of running a
// fresh repath() - see that proc's comment for why a second independent A* search
// isn't guaranteed to agree with the one that already proved this target reachable.
/datum/bot_brain/proc/pursue(atom/target, kind, force = FALSE, list/precomputed_path)
	if(!force && pursuing_kind == kind && pursue_target == target && current_path)
		return TRUE
	var/turf/target_turf = get_turf(target)
	var/turf/owner_turf = get_turf(owner)
	bot_log_verbose(src, "pursue([target] @ [bot_coord(target_turf)], kind=[kind], force=[force]) from [bot_coord(owner_turf)]")
	stop_pursuit()
	if(!target)
		return FALSE
	// Stood in a window's tile (set down there by a swarmer's teleport, find_safe_turf()): the route search reads a full window as shut from
	// every side, so no route starts from it and the errand gives up on its first look. A pane doesn't hold anyone in: off it first, toward
	// where it's going (goals/exploring.dm). Bot Shift batch bm5_after_1 run7: 24 give-ups in 34 minutes from one window tile.
	if(step_out_of_window(target_turf))
		owner_turf = get_turf(owner)
	pursuing_kind = kind
	pursue_target = target
	pursuit_serial++
	haul_load =state == BOT_STATE_GOAL ? owner.pulling : null
	haul_regrabs = 0
	haul_waiting_since = 0
	last_stuck_turf = null
	stuck_repeat_count = 0
	last_failed_blocker = null
	failed_blocker_count = 0

	if(precomputed_path && precomputed_path.len && !busy_clearing && !repathing)
		bot_log_verbose(src, "pursue: reusing already-verified path (skipping a fresh repath())")
		current_path = precomputed_path.Copy()
		last_path_fail_reason = null
		step_next_node()
		return TRUE

	// busy_clearing is TRUE while an OUTER step_next_node() call is inside
	// try_clear_obstruction() (seek_tool_for_obstacle(), bot_items.dm, can call pursue()
	// from there, suspending the current goal to go fetch a tool). repathing is TRUE
	// any time we're anywhere inside an outer do_repath() call on this SAME bot_brain -
	// which covers a second, distinct nesting: do_repath()'s own failure branch calls
	// finish_pursuit(FALSE) synchronously, and THAT can cascade all the way through
	// give_up_goal() -> end_goal() -> resume_goal() -> run_current_step() -> pursue()
	// for a resumed goal, all still nested inside the original do_repath() call (it
	// hasn't returned - it's paused mid-body at the finish_pursuit() call). Either way,
	// current_path/pursuing_kind/pursue_target set above are shared with whichever
	// outer call is still running, and calling repath() synchronously here would just
	// get rejected by repath()'s own reentrancy guard - leaving this new pursuit with
	// no path AND nothing driving it forward (no timer, no registered signal), since a
	// rejected repath() call does neither. Deferring to next tick lets every outer call
	// unwind first, so by the time this runs, it's a clean, ordinary repath().
	// Inside a route search still under way: routed when that search is done (repath()'s end, repath_superseded). A repath() a tick on was
	// turned away if the search hadn't finished by then, as when it ended on arrival at a locker and the click to open it took a moment
	// (human_pause(), bot_human.dm): the walk out of a storeroom whose door had just been opened was left with no route and nothing walking
	// it, the bot stood 24 s till the stall check gave the walk up (gym "let out of a storeroom into Brig Control").
	if(repathing)
		repath_superseded = TRUE
		return TRUE
	if(busy_clearing)
		addtimer(CALLBACK(src, PROC_REF(repath)), 1)
		return TRUE
	return repath()

/// Plans the route for the walk in progress (do_repath()) and takes its first step. TRUE if there's a route. Not twice at once: the search
/// yields, so a second call while one runs is turned away (repathing), and a new walk that began during one is routed when it's done.
/datum/bot_brain/proc/repath()
	// get_path_to()/AStar() (code/__HELPERS/AStar.dm) calls stoplag() internally on
	// every invocation - pathfinding YIELDS, it's never a single synchronous
	// computation. With up to four passes now (direct/adjacent x no-climb/climb),
	// repath() can yield many times across a real multi-tick span, during which some
	// OTHER trigger (a stale stuck-timer, a signal) could call repath() again on this
	// same bot - two overlapping cascades interleaving their pathfinds and clobbering
	// each other's current_path. Guard against that directly, the same way
	// busy_clearing guards step_next_node()'s obstruction-clearing yield.
	if(repathing && world.time > repath_started_at + 30 SECONDS)
		bot_log(src, "a route search has been running since [DisplayTimeText(world.time - repath_started_at)] ago - counting it as dead")
		repathing = FALSE
	if(repathing)
		bot_log_verbose(src, "repath: already repathing, ignoring reentrant call")
		return FALSE
	repathing = TRUE
	repath_started_at = world.time
	repath_superseded = FALSE
	begin_reach_scope() //one flood cache for the whole cascade - see bot_path_to() (bot_pathing_permissive.dm)
	// Whatever runs under the search (an arrival, a pick-up, a goal's next step) can runtime. Uncaught, that left `repathing` set for
	// good, every walk after it was turned away as "already repathing", and the bot never took another step: an assistant shut in
	// Engineering had five doors opened for it and stood where it was for the rest of the shift, a harmonica's runtime the cause.
	try
		. = do_repath()
	catch(var/exception/e)
		bot_log_exception(src, "repath", e)
		. = FALSE
	end_reach_scope()
	repathing = FALSE
	// A new pursue() arrived while this one was still inside the (yielding) pathfinder.
	// Its own repath() was rejected by the guard above, so nobody was going to compute
	// ITS route - and the old computation used to finish anyway and install a path to
	// the OLD destination under the NEW pursuit's name (a bot told to fetch gloves walked
	// to Brig Control, the destination of the wander pursuit it had been computing).
	// do_repath() now discards that stale result; run the current pursuit's own repath.
	if(repath_superseded)
		repath_superseded = FALSE
		if(pursuing_kind && pursue_target)
			return repath()
	return .

/// A new walk replaced the one being routed while the search yielded: the old route is thrown away and repath() runs again for the new
/// walk. Always FALSE, so do_repath() can `return supersede_repath()`.
/datum/bot_brain/proc/supersede_repath()
	bot_log_verbose(src, "repath: pursuit was replaced while pathfinding - discarding the stale route")
	current_path = null
	repath_superseded = TRUE
	return FALSE

/// The route cascade (see the top of the file). With no route in any pass: a look at whether something it could fetch would open the way
/// (try_unlock_route(), bot_breach.dm), then the walk ends with finish_pursuit(FALSE) and last_path_fail_reason says why.
/datum/bot_brain/proc/do_repath()
	var/turf/destination = get_turf(pursue_target)
	if(!destination)
		last_path_fail_reason = "target [pursue_target] has no turf (deleted/moved off-map?)"
		bot_log_verbose(src, "repath abort: [last_path_fail_reason]")
		finish_pursuit(FALSE)
		return FALSE
	if(get_turf(owner) == destination)
		finish_pursuit(TRUE)
		return FALSE

	// An ATOM target (an item, a toolbox, a door, ...) only ever needs adjacency to
	// interact with - use_atom()/use_item_on()/try_pickup_target() all just check
	// owner.Adjacent(), never the bot's exact tile. A bot already standing diagonally
	// next to a toolbox on a table doesn't need to climb up onto the table first any
	// more than a real player would - they'd just reach over and take what they need.
	// This used to only recognize "arrived" by exact-tile match above, so a target
	// merely adjacent (very commonly true right after some other pursuit ends nearby)
	// triggered a full pathfind - and if the only route TO the exact tile required
	// climbing (true for anything sitting on a table), that climb happened for
	// literally no reason. Deliberately excluded for a bare turf target (isturf(
	// pursue_target)) - "wander" pursuits and anything that needs the bot actually ON
	// the destination tile (try_sit_down() et al) still need the real thing, not just
	// "close enough."
	if(!isturf(pursue_target) && owner.Adjacent(pursue_target))
		finish_pursuit(TRUE)
		return FALSE
	if(isitem(pursue_target) && case_windoor_between(get_turf(owner), pursue_target)) //in front of the case it's in: the pickup opens it
		finish_pursuit(TRUE)
		return FALSE

	var/obj/item/card/id/id_card = escort_card() || route_card() //escort_card(): bot_chatter.dm, somebody getting the doors for it
	// The same walk from the same tile by the same rules (reach_rules(): its card, its tools, the doors it has given up on) a moment after a
	// search for it found nothing: nothing has changed, so nothing is searched. Errands that look again every second or so (a drink taken to
	// somebody, a job round, following somebody) searched for the same person behind the same door over and over: 1,947 of the "no path"
	// searches in 12 Bot Shifts (mule3) were one bot's third or more from one tile to one place inside two seconds of the log's clock.
	// Somebody's kept by who they are, not the tile they're on: a janitor in a fight with somebody pacing a cell it couldn't get into searched
	// afresh each step they took, 118 times in a minute of the log's clock (blockers2 run2, Cam Oyelaran).
	var/memo_key = "[isliving(pursue_target) ? REF(pursue_target) : REF(destination)]|[REF(get_turf(owner))]|[pursuing_kind]|[pursuit_is_lawful()]|[isturf(pursue_target)][isliving(pursue_target)]|[reach_rules(FALSE, id_card, !can_path_through_space())]"
	if(LAZYACCESS(no_path_memo, memo_key) > world.time)
		current_path = null
		last_path_fail_reason = "no path found in any pass a moment ago, from here, by the same rules (dist=[get_dist(owner, destination)], area=[get_area_name(destination)])"
		last_no_path_ref = REF(pursue_target)
		bot_log_verbose(src, "no path to [destination] @ [bot_coord(destination)] ([get_area_name(destination)]) - as a moment ago, not searched again")
		if(pursuing_kind == "goal" && pursuit_is_lawful())
			note_no_way_in(destination)
		finish_pursuit(FALSE)
		return FALSE
	// can_path_through_space() (gear_up_eva.dm) logged explicitly here - a "no path"
	// failure right next to a real space tile is ambiguous from the outside otherwise:
	// looks identical whether simulated_only correctly excluded space (gear genuinely
	// missing/lapsed right at this exact repath) or the destination is unreachable for
	// an entirely different reason with space allowed regardless. This line makes that
	// distinction directly readable instead of inferred from surrounding gear-up logs.
	bot_log_verbose(src, "repath: [bot_coord(get_turf(owner))] -> [destination] @ [bot_coord(destination)], id=[id_card ? id_card : "none"], access=[id_card ? english_list(id_card.GetAccess()) : "none"], can_path_through_space=[can_path_through_space()]")

	// Ordering matters here: climbing must be the true last resort, tried only after
	// EVERY non-climbing option - both reaching the exact destination AND just getting
	// adjacent to it - has failed. use_atom()/try_pickup_target() only ever need
	// adjacency, never the exact tile (an item sitting on a table, or in a rack, is
	// reachable by simply standing next to it), so if a no-climb route to some
	// neighboring turf exists, that's always preferable to climbing onto the
	// destination itself.
	//
	// Only ONE adjacent candidate is picked (the closest open cardinal neighbor, by
	// plain distance - no pathfinding involved in the pick itself), not "try every
	// direction". A previous version tried up to 4 directions per tier via a loop that
	// called back into the pathfinder repeatedly; get_path_to() yields internally
	// (stoplag() in AStar.dm) on every call, and that many yields in one repath() call
	// turned out to make hard-to-diagnose interleaving/timing bugs a real risk - a
	// single logged case showed a successful adjacent-turf path apparently being
	// discarded by the very next tier check. One candidate keeps repath() to at most
	// four total pathfind calls (direct/adjacent x no-climb/climb), matching its
	// original pre-adjacency cost.
	// Every open cardinal neighbor, closest first - not just one. pick_adjacent_turf()
	// used to hand back only the single nearest candidate, filtered solely on the
	// TURF's own density - which says nothing about a dense OBJECT sitting on that turf
	// (another table, a rack, ...). An item in the middle of a table cluster often has
	// its nearest "open-looking" neighbor be yet another table tile, which still fails a
	// no-climb pathfind exactly like the destination did - so this fell straight through
	// to climbing even when a genuinely walk-up floor tile existed on another side.
	// Trying every candidate through the real no-climb pathfind (not just the nearest
	// one) before ever considering climbing fixes that: climbing stays the true last
	// resort, not just what happened to be geometrically closest.
	// A mob is reached from where the game lets a hand reach it (Adjacent()), not from any tile beside it: the cow behind its pen's border
	// windows and Ian sat on the HoP's desk windoor were walked up to on the glass side, and the petting failed there every time.
	// The same for a thing on a tile: a crate on a delivery tile whose windoor faces the maintenance side was walked up to there (adjacent_turf_candidates()).
	var/atom/movable/reach_mob = (ismovable(pursue_target) && isturf(pursue_target.loc)) ? pursue_target : null
	var/list/adjacent_candidates = adjacent_turf_candidates(destination, reach_mob)
	bot_log_verbose(src, "adjacent fallback candidates: [adjacent_candidates.len ? english_list(adjacent_candidates) : "none"]")

	var/atom/my_target = pursue_target
	var/my_kind = pursuing_kind

	// For an ATOM target, adjacency is all that's ever needed (see the comment above) -
	// trying it FIRST, before the exact destination tile, matters when the destination
	// is boxed in by other dense objects of the same kind (several tesla emitters/field
	// generators sitting right next to each other, confirmed in-game): a failed
	// exact-tile pathfind there isn't a quick no - AStar still explores extensively
	// before concluding there's no route (maxnodes=300), costing several REAL seconds
	// even though it ultimately finds nothing, while the adjacent-candidate route
	// succeeds almost immediately. That gap (repeatedly ~6-8s per component, confirmed
	// via timestamped logs) was exactly what read as the bot "pausing" after every task.
	// A turf target (isturf(pursue_target) - wander, sit-down, anything that needs the
	// bot actually ON the tile) keeps destination-first, since "adjacent" was never a
	// valid substitute for those to begin with.
	var/try_adjacent_first = !isturf(pursue_target)

	if(try_adjacent_first)
		for(var/turf/candidate in adjacent_candidates)
			current_path = try_path_to_no_climb(candidate, id_card)
			if(pursue_target != my_target || pursuing_kind != my_kind)
				return supersede_repath()
			if(current_path && current_path.len)
				break

	if(!current_path || !current_path.len)
		current_path = try_path_to_no_climb(destination, id_card)
		if(pursue_target != my_target || pursuing_kind != my_kind)
			return supersede_repath()

	if(!try_adjacent_first && (!current_path || !current_path.len))
		for(var/turf/candidate in adjacent_candidates)
			current_path = try_path_to_no_climb(candidate, id_card)
			if(pursue_target != my_target || pursuing_kind != my_kind)
				return supersede_repath()
			if(current_path && current_path.len)
				break

	// A stroll doesn't climb furniture either (see try_path_to_no_climb()) - unless the bot is hemmed in by it: one
	// that went over a table after a tool, on an errand that allowed it, has to be able to come back the same way.
	// A Quartermaster once stood in a corner of Technical Storage behind two tables for six minutes.
	if((!current_path || !current_path.len) && (!pursuit_is_lawful() || is_hemmed_in()))
		bot_log_verbose(src, "no no-climb route at all (direct or adjacent) - trying with climbing allowed")
		if(try_adjacent_first)
			for(var/turf/candidate in adjacent_candidates)
				current_path = try_path_to_climb(candidate, id_card)
				if(pursue_target != my_target || pursuing_kind != my_kind)
					return supersede_repath()
				if(current_path && current_path.len)
					break
		if(!current_path || !current_path.len)
			current_path = try_path_to_climb(destination, id_card)
			if(pursue_target != my_target || pursuing_kind != my_kind)
				return supersede_repath()
		if(!try_adjacent_first && (!current_path || !current_path.len))
			for(var/turf/candidate in adjacent_candidates)
				current_path = try_path_to_climb(candidate, id_card)
				if(pursue_target != my_target || pursuing_kind != my_kind)
					return supersede_repath()
				if(current_path && current_path.len)
					break

	// Still nothing: a way past something in the way that could be moved out of it (foundation/clear_way.dm)
	if((!current_path || !current_path.len) && can_route_through_movables())
		current_path = route_through_movables(destination, adjacent_candidates, try_adjacent_first, id_card)
		if(pursue_target != my_target || pursuing_kind != my_kind)
			return supersede_repath()

	if(!current_path || !current_path.len)
		// No route with what the bot has - would something it could go and get open one?
		// (a welder for a welded door, or in an emergency a weapon lying nearby; bot_breach.dm)
		if(!pursuit_is_lawful() && try_unlock_route(destination, id_card))
			return supersede_repath() //now fetching it; repath() re-plans for that pursuit
		// An apex bot breaking out with only walls between it and there cuts through one (foundation/escape.dm)
		if(breaks_out() && try_cut_way_through(destination))
			return supersede_repath()
		current_path = null
		last_path_fail_reason = "no path found in any pass (dist=[get_dist(owner, destination)], area=[get_area_name(destination)])"
		last_no_path_ref = REF(pursue_target)
		if(LAZYLEN(no_path_memo) > 30)
			no_path_memo.Cut()
		LAZYSET(no_path_memo, memo_key, world.time + BOT_NO_PATH_MEMO)
		bot_log(src, "no path to [destination] @ [bot_coord(get_turf(destination))] ([get_area_name(destination)])")
		if(pursuing_kind == "goal" && pursuit_is_lawful())
			note_no_way_in(destination)
		dump_neighbor_diagnostics(get_turf(owner))
		finish_pursuit(FALSE)
		return FALSE

	// Somebody it gave up on getting past a moment ago (handle_blocker_failure(): a person's few seconds in failed_blockers) still stood on
	// the way. The route search doesn't see people, so the walk went straight back into them: a janitor on its rounds gave up on Ray
	// Dubois, stood in a doorway, and set off the same way into him four more times in as many seconds (Bot Shift blockers7 run1, Sage
	// Whitlock). No way there until they move or the few seconds are up, as a person waits a moment or goes somewhere else.
	// That's a stroll's way: it goes somewhere else. A walk it has to make keeps its route and waits short of them (person_hold()).
	var/mob/living/in_the_way = (pursuing_kind == "wander" || pursuing_kind == "item") && still_in_the_way(current_path)
	if(in_the_way)
		current_path = null
		last_path_fail_reason = "[in_the_way] still in the way"
		last_no_path_ref = REF(pursue_target)
		bot_log(src, "[in_the_way] still in the way to [destination] @ [bot_coord(destination)] - not that way yet")
		person_in_the_way_at = world.time
		finish_pursuit(FALSE)
		person_in_the_way_at = 0
		return FALSE

	last_path_fail_reason = null
	last_no_path_ref = null
	step_next_node()
	return TRUE

/// Somebody it gave up on getting past in the last few seconds (failed_blockers, BOT_PERSON_BLOCK_REST) who still stands on `path`: not
/// the one it's walking to or fighting, never in an arrest, where the chase goes its own way, and in a fight only for the chase itself
/// (person_hold()). Not the station's bots: a MULE given up on rests minutes, drives on, and has its own traffic rules
/// (bot_mule_traffic.dm). Null if there's nobody.
/datum/bot_brain/proc/still_in_the_way(list/path)
	if(!LAZYLEN(failed_blockers) || !length(path) || state == BOT_STATE_ARREST || (state == BOT_STATE_COMBAT && pursuing_kind != "combat") || pursuing_kind == "flames")
		return null
	for(var/mob/living/L in failed_blockers)
		if(failed_blockers[L] <= world.time || L == pursue_target || L == attacker || !isturf(L.loc) || istype(L, /mob/living/simple_animal/bot))
			continue
		if(L.loc in path)
			return L
	return null

/// On a walk it has to make (an errand, after somebody), a step or two short of somebody it gave up on getting past a moment ago who still
/// stands in the way (still_in_the_way()): it waits where it is for them to move, as a person does behind somebody in a narrow hall, till
/// the few seconds it gives them are up (then it walks into them again, and they're asked or gone round). Sent back into them at once, it
/// gave up again at once, every two seconds: an errand used up its tries on a doorman who walked off at six (scenario "an errand's walk
/// stopped by somebody in a one-wide hall waits for them"). Not in danger where it stands, nor on a stroll (do_repath() sends that elsewhere),
/// nor getting away from something (it bumps and tries to get round them, as it did). In a fight, the chase waits as well: it bumped them,
/// gave up and set off into them again, eleven times a second, three of the crowd in a maintenance brawl on the one tile between it and the
/// one it was after (Bot Shift blockers9 run6, Lee Montague).
/datum/bot_brain/proc/person_hold()
	var/static/list/getting_away = typecacheof(list(/datum/bot_goal/run_from, /datum/bot_goal/seek_air, /datum/bot_goal/evacuate, /datum/bot_goal/hide_in_locker))
	if(!LAZYLEN(failed_blockers) || !length(current_path) || pursuing_kind == "wander" || pursuing_kind == "item" || get_urgency() >= BOT_URGENCY_EMERGENCY || is_type_in_typecache(current_goal, getting_away))
		person_held_for = null
		return FALSE
	var/at = current_path.Find(get_turf(owner))
	var/mob/living/L = at < length(current_path) && still_in_the_way(current_path.Copy(at + 1, min(at + 3, length(current_path) + 1)))
	if(!L)
		person_held_for = null
		return FALSE
	if(person_held_for != REF(L))
		person_held_for = REF(L)
		bot_log(src, "waiting for [L] to move out of the way")
	schedule_step(clamp(failed_blockers[L] - world.time, 1, 5))
	return TRUE

/// Whether the last walk to A found no way there (do_repath()), and none has been found to it since: for errands that look again every
/// second or so, to stop asking.
/datum/bot_brain/proc/no_way_to(atom/A)
	return A && last_no_path_ref == REF(A)

// Every open cardinal-adjacent turf to `dest`, closest-to-the-bot first - no
// pathfinding involved, just a density/type check on each of the 4 neighbors (turf AND
// anything dense sitting on it - a neighbor that's itself another table tile is not a
// genuinely open candidate, even though the turf itself isn't dense) and a plain
// distance sort, so this is effectively free to call. See do_repath()'s comment for why
// every candidate gets tried instead of just the nearest.
/// With reach (what's on dest to be reached: a mob, a crate), only the tiles it could be reached from by hand: not across a border window
/// or a shut windoor.
/datum/bot_brain/proc/adjacent_turf_candidates(turf/dest, atom/movable/reach)
	var/list/candidates = list()
	var/list/dists = list()
	// The four straight neighbours, and only with none of those to stand on, the corners it can be reached from (the game's own
	// Adjacent(): across a table, not round a wall). The cautery in Hippie's and Box's Surgery is on the table in the corner, with
	// a table either side of it: a player takes it across the corner, and to a bot there was "no way to it by its own doors", so no
	// operation there could ever have its tools.
	// With neither, a doorway beside it, stood in with the door open, as a player reaches what's only to be reached from there.
	// MetaStation's Medbay delivery tile has plastic flaps and a windoor facing the maintenance side (Cargo's access), a windoor into the
	// storeroom beside it, and an airlock below: a crate the MULE set down there was gone for from maintenance, across the shut windoor,
	// and given up on, every shift, 14 to 27 times a shift (Bot Shift blockers7-9).
	for(var/tier in 0 to (reach ? 2 : 1))
		if(tier && length(candidates))
			break
		var/corners = tier == 1
		var/doorway = tier == 2
		for(var/d in (corners ? GLOB.diagonals : GLOB.cardinals))
			var/turf/neighbor = get_step(dest, d)
			if(!neighbor || neighbor == get_turf(owner))
				continue
			if(neighbor.density || !istype(neighbor, /turf/open))
				continue
			if(isspaceturf(neighbor) && !can_path_through_space() && !bot_turf_crossable_without_boots(neighbor, owner))
				continue //somewhere the bot could stand and still move - the same rule the route search goes by
			if(bot_turf_has_active_field(neighbor))
				continue //an active containment field/generator shocks on every step or bump attempt (bot_pathing_permissive.dm) - never a genuinely open candidate
			var/blocked = FALSE
			var/has_door = FALSE
			for(var/atom/movable/AM in neighbor)
				if(!AM.density)
					continue
				// An airlock it can open, in the doorway tier
				if(doorway && !has_door && istype(AM, /obj/machinery/door/airlock))
					var/obj/machinery/door/airlock/door = AM
					if(!door.locked && !door.welded && door.hasPower() && door.check_access(route_card()))
						has_door = TRUE
						continue
				// Somebody standing there moves, or swaps places. Counted as in the way, a machine with one tile free beside it
				// couldn't be reached while they were: the Booze-O-Mat is one, and a bartender with Pun Pun behind the bar went minutes without a glass.
				var/mob/living/stood_there = AM
				if(!istype(stood_there) || stood_there.buckled)
					blocked = TRUE
					break
			if(blocked || (doorway && !has_door))
				continue
			if(corners && !dest.Adjacent(neighbor) && !(reach && case_windoor_between(neighbor, reach)))
				continue
			if(reach && !neighbor.Adjacent(reach, reach, owner) && !case_windoor_between(neighbor, reach)) //stood here, as the bot would reach for it
				continue
			var/d2 = get_dist(owner, neighbor)
			var/insert_at = candidates.len + 1
			for(var/i in 1 to candidates.len)
				if(d2 < dists[i])
					insert_at = i
					break
			candidates.Insert(insert_at, neighbor)
			dists.Insert(insert_at, d2)
	return candidates

/// A shut windoor its card opens that's all that keeps a hand on T from `reach`: a display case's. MetaStation keeps its first-aid kits in a
/// glass case in Medbay Storage, three tables long, and the only way in is the windoor on the middle table. Returns the windoor.
/datum/bot_brain/proc/case_windoor_between(turf/T, atom/movable/reach)
	var/turf/at = get_turf(reach)
	if(!T || !at || get_dist(T, at) != 1)
		return
	var/obj/item/card/id/card = route_card()
	for(var/d in list(0) + GLOB.cardinals)
		var/turf/C = d ? get_step(at, d) : at
		if(!C || get_dist(T, C) > 1)
			continue
		for(var/obj/machinery/door/window/W in C)
			if(!W.density || W.operating || (W.stat & (NOPOWER|BROKEN)) || !W.check_access(card))
				continue
			// The game's own Adjacent() asked as if it stood open. Nothing sleeps in between, so nothing else ever sees it open.
			W.density = FALSE
			var/reached = T.Adjacent(reach, reach, owner)
			W.density = TRUE
			if(reached)
				return W

// Passes 1-2 of the pathfind cascade: a legit (fully unlocked) route, then one
// allowing hacking/breaking through locked doors and windows - but never climbing.
// Kept separate from the climb pass (try_path_to_climb() below) so repath() can
// exhaust every non-climbing option, direct AND adjacent, before climbing is even
// considered - see repath()'s comment for why that ordering matters.
/datum/bot_brain/proc/try_path_to_no_climb(turf/dest, obj/item/card/id/id_card)
	// adjacent = bot_reachable_strict() (bot_pathing_permissive.dm), NOT the engine
	// default reachableTurftest() - same obstruction rules, plus refuses to route
	// through an active containment field/generator, which the default's pure density
	// check can't see (density=FALSE by design - a real player crosses one on purpose).
	// On a stroll or an everyday errand, a door this ID doesn't open isn't walked through just because somebody
	// has left it open (bot_doors.dm) - unless the bot is shut in somewhere, and it's the way out.
	pathing_no_tailgating = pursuit_is_lawful() && !is_shut_in()
	var/list/path = bot_path_to(dest, /turf/proc/Distance_cardinal, /turf/proc/bot_reachable_strict, id_card, !can_path_through_space())
	pathing_no_tailgating = FALSE
	bot_log_verbose(src, "  pass 1 (legit route) to [dest] @ [bot_coord(dest)]: [path ? "[path.len] nodes" : "no path"]")
	// Not back through a room it's just got out of for want of air (goals/refill_internals.dm).
	if(path && path.len && path_crosses_bad_air(path))
		bot_log_verbose(src, "  that way's through somewhere it couldn't breathe - not that way")
		path = null
	if(path && path.len)
		return path
	// Someone out for a stroll who finds the way barred just picks somewhere else - they don't hack a door or
	// smash a window to get to a random spot, and neither does anyone going about their ordinary work. The goals
	// written to get through anything, fetches for them, combat and arrests still get every fallback.
	if(pursuit_is_lawful())
		return path

	// No legitimate (unlocked) route - try again allowing routes through a locked (but
	// unwelded, powered, access-satisfied) airlock or a window it can break, but still
	// NOT through climbable furniture.
	pathing_allow_climb = FALSE
	path = bot_path_to(dest, /turf/proc/bot_weighted_distance, /turf/proc/bot_reachable_permissive, id_card, !can_path_through_space())
	pathing_allow_climb = TRUE
	// dest's own name is ambiguous when an adjacent-turf pass shares the destination's
	// exact turf type (e.g. two carpet tiles both print as "the carpet") - always show
	// coordinates here too, not just in pass 1, so log traces can actually tell which
	// specific turf a given pass/result belongs to.
	bot_log_verbose(src, "  pass 2 (hack/break, no climb) to [dest] @ [bot_coord(dest)]: [path ? "[path.len] nodes" : "no path"]")
	if(path && path.len && path_crosses_bad_air(path))
		path = null
	if(path && path.len)
		bot_log(src, "no open route to [dest] - trying a route through a locked door instead")
		return path

	// Still nothing, and the bot is armed: a real player with an axe just smashes the
	// table in their way rather than clambering over it (a climb stuns and makes them
	// drop what they're holding). Only tried BEFORE the climbing pass, so a bot without a
	// strong weapon still climbs exactly as before.
	if(has_strong_weapon() && destruction_allowed()) //calm bots climb over furniture instead (pass 3)
		pathing_allow_climb = FALSE
		pathing_allow_smash_tables = TRUE
		path = bot_path_to(dest, /turf/proc/bot_weighted_distance, /turf/proc/bot_reachable_permissive, id_card, !can_path_through_space())
		pathing_allow_smash_tables = FALSE
		pathing_allow_climb = TRUE
		bot_log_verbose(src, "  pass 2b (hack/break, smash tables) to [dest] @ [bot_coord(dest)]: [path ? "[path.len] nodes" : "no path"]")
		if(path && path.len)
			bot_log(src, "no clear route to [dest] - planning to smash through furniture with my weapon")
	return path

// Last-resort pass: also allows routing over climbable furniture. Only called once
// try_path_to_no_climb() has failed for BOTH the real destination and every adjacent
// turf (repath()) - a bot should climb a table only when there is truly no other way
// to get close enough, never merely because climbing happens to be shorter.
/datum/bot_brain/proc/try_path_to_climb(turf/dest, obj/item/card/id/id_card)
	pathing_climb_only = pursuit_is_lawful()
	var/list/path = bot_path_to(dest, /turf/proc/bot_weighted_distance, /turf/proc/bot_reachable_permissive, id_card, !can_path_through_space())
	pathing_climb_only = FALSE
	bot_log_verbose(src, "  pass 3 (allow climbing) to [dest] @ [bot_coord(dest)]: [path ? "[path.len] nodes" : "no path"]")
	if(path && path.len && path_crosses_bad_air(path))
		return null
	if(path && path.len)
		bot_log(src, "no route to [dest] without climbing - climbing over furniture instead")
	return path

/// Fewer tiles than this to walk to without climbing or forcing anything, and the bot is hemmed in.
#define BOT_HEMMED_IN_TILES 12

/// Whether the bot is shut in a pocket of floor by furniture: only a handful of tiles it can walk to by the
/// ordinary rules. It got in over a table, and gets out the same way.
/datum/bot_brain/proc/is_hemmed_in()
	var/turf/start = get_turf(owner)
	if(!start)
		return FALSE
	var/obj/item/card/id/id_card = route_card()
	var/simulated_only = !can_path_through_space()
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/at = 1
	while(at <= length(queue))
		var/turf/T = queue[at++]
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || seen[next] || !T.bot_reachable_strict(owner, next, id_card, simulated_only))
				continue
			seen[next] = TRUE
			queue += next
			if(length(queue) >= BOT_HEMMED_IN_TILES)
				return FALSE
	return TRUE

#undef BOT_HEMMED_IN_TILES

// Dumps what's actually on each cardinal-adjacent turf when a pathfind fails
// completely (0 nodes on all three passes) - if a bot's genuinely sealed off from
// every direction, that shows up here directly instead of needing another round trip.
/datum/bot_brain/proc/dump_neighbor_diagnostics(turf/from)
	if(!from)
		return
	for(var/d in GLOB.cardinals)
		var/turf/T = get_step(from, d)
		if(!T)
			bot_log_verbose(src, "neighbor [dir2text(d)]: off-map")
			continue
		var/list/blockers = list()
		for(var/obj/O in T)
			if(O.density)
				blockers += "[O]([O.type])"
		bot_log_verbose(src, "neighbor [dir2text(d)]: [T] @ [bot_coord(T)], density=[T.density], objs=[blockers.len ? english_list(blockers) : "none dense"]")

// Movement is driven entirely by explicit step_towards() calls on our own timer, not
// walk_to(). A real player never goes through walk_to() either - ordinary movement is
// direct per-tick Move() calls from key input, which is exactly what step_towards()
// does. walk_to() is an NPC-convenience wrapper for "keep walking toward X on your
// own", and its internal continuous-stepping state is what was getting desynced by a
// climb's forceMove() (climb_structure()/do_climb(), structures.dm, moves the mob
// outside the normal movement pathway walk_to() expects) - sometimes for a single
// tile, sometimes for the rest of the pursuit. Driving every step ourselves sidesteps
// that fragility entirely: step_towards() has never once failed to move the mob when
// nothing was actually in the way, in any of the cases that came up while chasing this.
// This also means movement no longer depends on COMSIG_MOVABLE_MOVED firing/being
// unsuppressed at the right moment - step_next_node() always knows synchronously
// whether its own step worked, so the whole class of "signal fired while busy_clearing
// suppressed it" timing races doesn't exist anymore. finish_pursuit() below still calls
// walk(owner, 0), harmless, in case anything ever leaves a native walk() directive
// active on the mob from outside this system.
// A real player's own movement is gated by Process_Spacemove() - client/Move()'s input
// handler (mob_movement.dm) calls it before every single step, and in zero-g that's
// what actually performs the "push off a dense neighbor" mechanic
// (get_spacemove_backup(), atoms_movable.dm) letting a player move at all without
// magboots, as long as SOMETHING dense is adjacent. step_towards() (a raw BYOND
// builtin) calls Move() directly and never goes through that gate at all - confirmed
// in-game: a bot standing on an open space tile in the solar array, right next to dense
// solar array structures a real player could push off of, just never moved; plain
// step_towards() calls were silently doing nothing. Calling Process_Spacemove() first,
// exactly like the real input path does, fixes that - it's a no-op returning
// immediately true whenever gravity's actually present (atoms_movable.dm:
// "if(has_gravity(src)): return 1"), so this costs nothing outside actual zero-g.
/datum/bot_brain
	/// Since when its walk has waited behind somebody it would knock into the water (pushes_into_danger()): ten seconds, then the usual
	/// stuck handling (a way round, or the walk given up)
	var/push_wait_since = 0

/// Whether stepping on to `next_node` knocks somebody stood there off dry floor into pool water, or on to lava, a chasm or an open trapdoor.
/// Walking into somebody swaps places only when both are on help intent; otherwise it pushes them a tile on (living.dm MobBump(), then
/// PushAM()). Not its own quarry. A Captain stood at the poolside was pushed in twice by crew fighting a traitor round it, the second time
/// short of breath from the first: it was out cold under the water and drowned (batch atl_after run3, 2026-12-05).
/datum/bot_brain/proc/pushes_into_danger(turf/next_node)
	var/turf/here = get_turf(owner)
	var/dir = get_dir(here, next_node)
	if(!dir || (dir & (dir - 1))) //a diagonal step pushes nobody (MobBump())
		return FALSE
	var/turf/beyond = get_step(next_node, dir)
	if(!beyond || !bot_sidestep_is_unsafe(next_node, beyond))
		return FALSE
	for(var/mob/living/L in next_node)
		if(L == owner || !L.density || L.anchored || L.buckled || !(L.status_flags & CANPUSH))
			continue
		if(L == pursue_target || L == attacker || L == arrest_suspect)
			continue
		if(owner.a_intent == INTENT_HELP && L.a_intent == INTENT_HELP)
			continue //they swap places
		return TRUE
	return FALSE

/datum/bot_brain/proc/bot_step_towards(turf/next_node)
	if(!next_node)
		return FALSE
	// A route is for where the bot was when it was planned. A shuttle that has gone with it aboard leaves every tile of it on another
	// level, and a step "towards" one went straight off the side into hyperspace; the dock a shuttle has left is open space where the
	// route had floor. A shaft miner and an assistant were thrown into deep space off the mining shuttle and died that way, the same
	// minute. The step fails and the walk is planned again from where the bot is.
	var/turf/here = get_turf(owner)
	if(!here || next_node.z != here.z || get_dist(here, next_node) > 1 || bot_turf_is_deadly(get_step(here, get_dir(here, next_node))))
		return FALSE
	// Not on to a goliath's tentacle that's showing either (goals/mining.dm). The walk waits for one in do_step_next_node(), but steps by
	// hand didn't check. A miner that had just stepped off one was put straight back on it by the step back to its way into the rock, and
	// held there for two goliaths (gym, 2026-12-10).
	if((gym_run || on_lavaland()) && bot_tentacle_at(next_node) && !in_mech())
		return FALSE
	if(SSpathfinder.space_type_cache[next_node.type] && !SSpathfinder.space_type_cache[here.type] && !bot_turf_crossable_without_boots(next_node, owner) && !can_path_through_space())
		back_off_from_space(here, next_node)
		return FALSE
	// About to leave the floor for open space: the boots' pulse goes on first, as a click of its own (sync_magpulse(), gear_up_eva.dm;
	// it sleeps for the beat). Route queries used to flip it, instantly, on every look.
	if(SSpathfinder.space_type_cache[next_node.type] && !SSpathfinder.space_type_cache[here.type] && sync_magpulse() && (QDELETED(owner) || get_turf(owner) != here))
		return FALSE //it was moved while it clicked: the walk is planned again from where it is
	// Walking into an airlock opens it (Bumped()): not one with vacuum behind it, without a suit (bot_door_opens_on_vacuum(), bot_items.dm).
	var/obj/machinery/door/airlock/door = locate() in next_node
	if(door && door.density && !is_space_protected_without_boots() && bot_door_opens_on_vacuum(door, here))
		return FALSE
	if(op_team)
		op_mind_jetpack(next_node) //goals/nuke_ops.dm
	// With gravity under it Process_Spacemove() says yes, five procs down, from this same has_gravity(): asked here first. Without
	// gravity it's asked as before.
	if(!owner.has_gravity() && !owner.Process_Spacemove(get_dir(owner, next_node)))
		float_without_a_hold(next_node) //bot_hazards.dm: nothing to push off, so it pushes off, and the walk waits
		return FALSE
	// Somebody dragging something big on the next tile: wait for them, or go round. Walking into them swaps places (living.dm), and
	// what they're dragging can't follow them on to a tile with somebody on it: engineers taking emitters along the central hallway
	// lost hold of them to passers-by eight and ten times a shift.
	for(var/mob/living/L in next_node)
		if(L != owner && L.pulling?.density && !isliving(L.pulling))
			return FALSE
	make_way_through(next_node)
	// Somebody stood on the next tile with something heavy in tow (a crate, a canister, a prisoner on their feet): walking into them
	// swaps places, and what's dragged can't come on to the tile they're now on, so the pull breaks. A crate went that way in a
	// doorway twelve times in twelve shifts, each with somebody stood in it. Round them if there's room; if not, "coming through"
	// and a wait for them to move, as a person dragging a crate would.
	if(owner.pulling?.density)
		var/mob/living/in_way = haul_blocker(next_node)
		if(in_way)
			if(haul_round(next_node))
				return TRUE
			if(!haul_waiting_since)
				haul_waiting_since = world.time
				bot_log(src, "[in_way] is in the way and I've got [owner.pulling] in tow - waiting for them to move")
			coming_through(in_way)
			return FALSE
	haul_waiting_since = 0
	// Put off this very tile a moment ago by somebody walking on to it, and they're still stood there: it's theirs for now, and it waits
	// behind them (do_step_next_node() holds the walk without counting it stuck). Two bots after the one tile (beside a man held for
	// Security, at a newscaster to smash, the spot short of a suspect, the tile at a door that won't open) walked into each other and swapped
	// places (living.dm MobBump()) once a second for as long as it lasted: half of what a 12-shift batch counted as pacing (bugs1112base,
	// 33 of 66). Now they take turns, ten seconds each at most.
	if(yields_tile(next_node))
		return FALSE
	if(pushes_into_danger(next_node))
		if(!push_wait_since || world.time - push_wait_since > 30 SECONDS)
			push_wait_since = world.time
			bot_log(src, "somebody stood at the edge ahead - not walking into them and knocking them in")
		return FALSE
	var/list/stood_there
	if(locate(/mob/living/carbon/human) in next_node)
		for(var/mob/living/carbon/human/stander in next_node)
			if(stander != owner && stander.bot_brain && (stander.mobility_flags & MOBILITY_STAND))
				LAZYADD(stood_there, stander)
	. = step_towards(owner, next_node)
	// Places swapped: whoever's now where this bot was remembers the tile it was put off (yields_tile())
	for(var/mob/living/carbon/human/moved as anything in stood_there)
		if(moved.bot_brain && get_turf(moved) == here && get_turf(owner) == next_node)
			moved.bot_brain.swapped_off_turf = next_node
			moved.bot_brain.swapped_off_until = world.time + 10 SECONDS

/// Waiting with something in tow for somebody to move out of the way (bot_step_towards()): since when. A wait, not being stuck, for
/// HAUL_WAIT; after that it counts as stuck as anything else does.
/datum/bot_brain/var/haul_waiting_since = 0
#define HAUL_WAIT (20 SECONDS)

/// The tile this bot was last swapped off by somebody walking on to it (bot_step_towards()), and until when it leaves it to them while
/// they're stood on it (yields_tile())
/datum/bot_brain/var/turf/swapped_off_turf
/datum/bot_brain/var/swapped_off_until = 0

/// Somebody swapped it off `T` a moment ago and is still stood there, and this isn't a fight: it lets them have it, and waits. A wait, not
/// being stuck (do_step_next_node(), on_stuck_timeout()): it used to count as stuck, reroute the same way and give the walk up.
/datum/bot_brain/proc/yields_tile(turf/T)
	if(!T || T != swapped_off_turf || world.time >= swapped_off_until || state == BOT_STATE_COMBAT)
		return FALSE
	for(var/mob/living/carbon/human/there in T)
		if(there != owner && there.stat == CONSCIOUS && (there.mobility_flags & MOBILITY_STAND))
			return TRUE
	return FALSE

/// Dragging something dense with `person` on the next tile, `next_node`: the walk waits on them (bot_step_towards(), for HAUL_WAIT) and
/// try_clear_obstruction() (bot_items.dm) leaves the wait to it. It counted the wait as three failures to get past them, half a second apart,
/// and gave the walk up a second after "waiting for them to move" (the gym's "engineer hauling an emitter waits for somebody stood in the
/// doorway"; "giving up - can't get past" is what other crew say of Emery Haldane stood waiting with a monkey in tow).
/datum/bot_brain/proc/haul_waits_on(turf/next_node, mob/living/person)
	if(!owner.pulling?.density || haul_blocker(next_node) != person)
		return FALSE
	return !haul_waiting_since || world.time - haul_waiting_since < HAUL_WAIT

/// Waiting on a prisoner being led past, or whoever is leading them (escort_waits_on()): since when, and when they were last in the way.
/datum/bot_brain/var/escort_waiting_since = 0
/datum/bot_brain/var/escort_seen_at = 0
#define BOT_ESCORT_WAIT (10 SECONDS)

/// Somebody leading a prisoner along, or being led, on the next tile: nobody pushes past them (living.dm MobBump()), and they're on their
/// way somewhere. try_clear_obstruction() (bot_items.dm) waits on them for BOT_ESCORT_WAIT, a wait and not a failure to get past; after
/// that they're in the way like anybody stood there. TRUE while it waits.
/datum/bot_brain/proc/escort_waits_on(mob/living/person)
	if(state == BOT_STATE_ARREST && (person == arrest_suspect || person.pulling == arrest_suspect))
		return FALSE //somebody's holding them for it
	if(!bot_escort_in_way(person, owner))
		return FALSE
	if(!escort_waiting_since || world.time - escort_seen_at > 3 SECONDS)
		escort_waiting_since = world.time
		bot_log(src, "[person] [person.pulledby && person.pulledby != owner ? "is being led along by [person.pulledby]" : "is leading [person.pulling] along"] - waiting for them to pass")
	escort_seen_at = world.time
	return world.time - escort_waiting_since < BOT_ESCORT_WAIT

/// step_next_node(), on_stuck_timeout(): still waiting on an escort on `T` (escort_waits_on()).
/datum/bot_brain/proc/escort_holds_up(turf/T)
	if(!T || !escort_waiting_since || world.time - escort_waiting_since >= BOT_ESCORT_WAIT || world.time - escort_seen_at > 3 SECONDS)
		return FALSE
	for(var/mob/living/L in T)
		if(L != owner && bot_escort_in_way(L, owner))
			return TRUE
	return FALSE

/// Stepping out of the way of somebody leading a prisoner (escort_traffic()): who, and till when at most. Who it last stepped aside for,
/// and when that ended: the same one again straight after is waited on as before (escort_waits_on()).
/datum/bot_brain/var/datum/weakref/escort_dodging
/datum/bot_brain/var/escort_dodge_until = 0
/// The tiles it stepped off to get out of their way, the one it stood on when it saw them first: their way on (escort_gone_by())
/datum/bot_brain/var/list/escort_dodge_lane
/datum/bot_brain/var/datum/weakref/escort_dodged
/datum/bot_brain/var/escort_dodged_at = -INFINITY
#define BOT_ESCORT_DODGE_TIME (20 SECONDS)
/// How many tiles of an escort's way on count as "coming this way"
#define BOT_ESCORT_ROUTE 12

/// Before each step of a walk, after mule_traffic(): somebody leading a prisoner coming at it along its way. Nobody gets past them (living.dm
/// MobBump()), and they wait on whoever's in theirs ("coming through", haul_past()). The two waited on each other till the one with nobody in
/// tow gave its walk up, about 50 walks in four batches of twelve shifts (Bot Shift night1 to night4). An officer taking a dying prisoner to
/// Medbay met another officer and his prisoner in a maintenance corridor that way, gave up, and the prisoner died where they were left
/// (night4 run1, Robin Castellanos). It steps out of their way as it does for a MULE (dodge_step(), bot_mule_traffic.dm): to the side, or back
/// down a one-wide corridor till there's room, and waits there till they've gone by. With a prisoner of its own it gives way unless its
/// own is the one in a bad way (escort_gives_way()). TRUE if this step is taken up with it.
/datum/bot_brain/proc/escort_traffic()
	if(!current_path || !current_path.len || state == BOT_STATE_COMBAT || owner.buckled || in_mech())
		return FALSE
	var/turf/here = get_turf(owner)
	if(!here)
		return FALSE
	var/mob/living/leader = escort_dodging?.resolve()
	if(leader)
		if(world.time < escort_dodge_until && !escort_gone_by(leader, here))
			if(escort_route_has(leader, here) || (isliving(owner.pulling) && escort_route_has(leader, get_turf(owner.pulling))))
				escort_dodge_step(leader, here)
			schedule_step(max(2, owner.movement_delay()))
			return TRUE
		escort_dodging = null
		escort_dodge_lane = null
		escort_dodged = WEAKREF(leader)
		escort_dodged_at = world.time
		if(world.time >= escort_dodge_until)
			bot_log(src, "[leader] isn't coming past - on my way")
			escort_dodged_at = world.time + 30 SECONDS //and not again for a while
		else
			bot_log(src, "[leader] has gone past - on my way again")
		return FALSE
	leader = escort_coming_at(here)
	if(!leader || (escort_dodged?.resolve() == leader && world.time < escort_dodged_at + 10 SECONDS) || !escort_gives_way(leader))
		return FALSE
	escort_dodge_lane = list()
	if(!escort_dodge_step(leader, here))
		escort_dodge_lane = null
		return FALSE //nowhere to step to: waited on as before (escort_waits_on())
	escort_dodging = WEAKREF(leader)
	escort_dodge_until = world.time + BOT_ESCORT_DODGE_TIME
	bot_log(src, "stepping out of the way of [leader] and [leader.pulling]")
	schedule_step(max(2, owner.movement_delay()))
	return TRUE

/// Somebody leading a prisoner, or the prisoner, on one of the next two tiles of its way, and the way they're going comes through where it
/// stands. The one leading.
/datum/bot_brain/proc/escort_coming_at(turf/here)
	var/at = current_path.Find(here)
	for(var/i in at + 1 to min(at + 2, length(current_path)))
		var/turf/T = current_path[i]
		if(!(locate(/mob/living) in T))
			continue
		for(var/mob/living/L in T)
			if(L == owner || !bot_escort_in_way(L, owner))
				continue
			var/mob/living/leader = (L.pulledby && L.restrained()) ? L.pulledby : L
			if(leader != owner && leader.stat == CONSCIOUS && escort_route_has(leader, here))
				return leader
	return null

/// Whether `T` is on the next BOT_ESCORT_ROUTE tiles of `leader`'s way: its walk if it's one of the crew on one, else straight ahead of it.
/datum/bot_brain/proc/escort_route_has(mob/living/leader, turf/T)
	var/turf/from = get_turf(leader)
	if(!T || !from || T.z != from.z)
		return FALSE
	var/mob/living/carbon/human/crew = leader
	if(istype(crew) && crew.bot_brain)
		var/list/route = crew.bot_brain.current_path
		if(!length(route))
			return FALSE //not going anywhere
		var/start = max(1, route.Find(from))
		for(var/i in start to min(start + BOT_ESCORT_ROUTE, length(route)))
			if(route[i] == T)
				return TRUE
		return FALSE
	var/turf/ahead = from
	for(var/i in 1 to BOT_ESCORT_ROUTE / 2)
		ahead = get_step(ahead, leader.dir)
		if(!ahead)
			return FALSE
		if(ahead == T)
			return TRUE
	return FALSE

/// They've gone by: down, gone, leading nobody now, or neither they nor their prisoner within a tile and their way not coming back past it.
/// One of the crew stopped short of it isn't (an officer stopped on the way to give its prisoner CPR, the way it was going forgotten while
/// it did): the bot stepped back out in front of it, and had to step aside again when it went on.
/datum/bot_brain/proc/escort_gone_by(mob/living/leader, turf/here)
	if(QDELETED(leader) || leader.stat != CONSCIOUS || !isliving(leader.pulling) || leader.z != here.z)
		return TRUE
	if(get_dist(leader, here) <= 1 || get_dist(leader.pulling, here) <= 1)
		return FALSE
	var/mob/living/carbon/human/crew = leader
	if(istype(crew) && crew.bot_brain && !length(crew.bot_brain.current_path) && get_dist(leader, here) <= BOT_ESCORT_ROUTE)
		return FALSE
	// Not while they're on, or still coming to, the tiles it got off. Asked of the tiles beside it, a bot two tiles down a side passage
	// (with its own prisoner behind it) was "gone by" the moment it got there, and walked back out in front of them.
	var/turf/leader_at = get_turf(leader)
	var/turf/led_at = get_turf(leader.pulling)
	for(var/turf/T as anything in escort_dodge_lane)
		if(T == leader_at || T == led_at || escort_route_has(leader, T))
			return FALSE
	return TRUE

/// Whether it's the one to give way to `leader`: always with nobody in tow. Both leading somebody, the one whose prisoner is down goes first,
/// as a medevac does; else whoever's ref is lower, the same answer from both sides. Hauling a crate or a machine it doesn't (haul_past()).
/datum/bot_brain/proc/escort_gives_way(mob/living/leader)
	if(!owner.pulling)
		return TRUE
	var/mob/living/mine = owner.pulling
	if(!istype(mine))
		return FALSE
	var/mob/living/theirs = leader.pulling
	var/mine_down = mine.stat != CONSCIOUS
	var/theirs_down = istype(theirs) && theirs.stat != CONSCIOUS
	if(mine_down != theirs_down)
		return theirs_down
	var/mob/living/carbon/human/crew = leader
	if(!istype(crew) || !crew.bot_brain)
		return TRUE //somebody who isn't one of the crew won't
	return REF(owner) < REF(leader)

/// A step off `leader`'s way: to the side if there's a tile off it, else back from them (a one-wide corridor: back to where there's room).
/// What it's leading comes along behind (a pull follows on, atom/movable/Move()). TRUE if it stepped.
/datum/bot_brain/proc/escort_dodge_step(mob/living/leader, turf/here)
	if(owner.incapacitated() || !(owner.mobility_flags & MOBILITY_MOVE))
		return FALSE
	var/turf/side
	var/turf/back
	for(var/d in GLOB.cardinals)
		var/turf/T = get_step(here, d)
		if(!T || T.density || is_blocked_turf(T, TRUE) || bot_turf_is_deadly(T))
			continue
		var/mob/living/there = locate() in T
		if(there && there != owner.pulling)
			continue
		if(!escort_route_has(leader, T) && get_dist(T, leader) > 1 && T != get_turf(leader.pulling))
			if(!there) //its own prisoner's tile is only a way back
				side = T
				break
		if(get_dist(T, leader) > get_dist(here, leader) && (!back || get_dist(T, leader) > get_dist(back, leader)))
			back = T
	var/turf/to_tile = side || back
	if(!to_tile)
		return FALSE
	// Back on to its own prisoner's tile: the two swap places, which needs help intent (living.dm MobBump()). step_to() won't walk into them.
	if(owner.pulling && get_turf(owner.pulling) == to_tile)
		owner.a_intent = INTENT_HELP
	owner.set_glide_size(DELAY_TO_GLIDE_SIZE(max(1, owner.movement_delay())))
	step(owner, get_dir(here, to_tile))
	if(get_turf(owner) != to_tile)
		return FALSE
	LAZYOR(escort_dodge_lane, here)
	return TRUE

/// `person` is leading somebody in restraints, or is in restraints and led by somebody other than `me`: MobBump() (living.dm) lets nobody push past.
/proc/bot_escort_in_way(mob/living/person, mob/living/me)
	if(person.pulledby && person.pulledby != me && person.restrained())
		return TRUE
	var/mob/led = person.pulling
	return ismob(led) && led != me && led.restrained()

/// Somebody on the tile who'd be swapped with: on their feet (a body lying there is walked over, and what's dragged follows on)
/datum/bot_brain/proc/haul_blocker(turf/next_node)
	for(var/mob/living/L in next_node)
		if(L != owner && L != owner.pulling && L.density)
			return L

/// "Coming through!", at most once in 30 s, to somebody stood in the way of what it's hauling.
/datum/bot_brain/proc/coming_through(mob/living/in_way)
	if(world.time < next_coming_through)
		return
	next_coming_through = world.time + 30 SECONDS
	owner.face_atom(in_way)
	bot_say(owner, pick("Coming through!", "Mind your back!", "Heavy load, make way.", "Excuse me, coming through."))

/// When the walk last found the floor a few tiles on gone to space and looked for another way (step_next_node())
/datum/bot_brain/var/space_ahead_replan_at = -INFINITY

/// Space where the way on was and no suit: a person steps back from the edge rather than wait on the lip while the air rushes out past
/// them. A bot stood there for its reroute, and the rush of air threw it out into the gap (gym: the floor ahead turns to space).
/datum/bot_brain/proc/back_off_from_space(turf/here, turf/space)
	if(!bot_turf_borders_space(here))
		return
	var/turf/best
	for(var/direction in GLOB.cardinals)
		var/turf/open/T = get_step(here, direction)
		if(!istype(T) || T.density || SSpathfinder.space_type_cache[T.type] || bot_turf_borders_space(T) || is_blocked_turf(T, TRUE) || bot_sidestep_is_unsafe(here, T))
			continue
		if(!best || get_dist(T, space) > get_dist(best, space))
			best = T
	if(best && step_towards(owner, best))
		bot_log(src, "space where the way on was - stepping back from the edge")

/// Whether any of the four tiles beside T is space.
/proc/bot_turf_borders_space(turf/T)
	for(var/direction in GLOB.cardinals)
		var/turf/next = get_step(T, direction)
		if(next && SSpathfinder.space_type_cache[next.type])
			return TRUE
	return FALSE

/// Somebody on the next tile who isn't a fight: places are only swapped with both on help intent (living.dm), and a bot that had been
/// shooting stayed on harm. Two operatives holding by the nuke stood in the infiltrator's doorway, and the one with the disk was stuck
/// four tiles from it until it gave up. It goes on help, and a bot there that isn't fighting does too, as a teammate would at "coming through".
/datum/bot_brain/proc/make_way_through(turf/next_node)
	if(owner.pulling?.density)
		haul_past(next_node)
	if(state == BOT_STATE_COMBAT || owner.a_intent == INTENT_HELP && !(locate(/mob/living/carbon/human) in next_node))
		return
	for(var/mob/living/carbon/human/H in next_node)
		if(H == owner || H == pursue_target)
			return
		if((H == attacker || H.bot_brain?.attacker == owner) && !H.restrained()) //a prisoner in cuffs is no fight: moved past like anybody (swaps_past_prisoner(), bot_items.dm)
			return
		owner.a_intent = INTENT_HELP
		if(H.bot_brain && H.bot_brain.state != BOT_STATE_COMBAT)
			H.a_intent = INTENT_HELP

/datum/bot_brain/var/next_coming_through = 0

/// Dragging something big (an emitter, a canister) with somebody stood in the way. A swap of places (living.dm) leaves what's dragged
/// behind, as there's somebody now on the tile it was to follow on to, and the pull breaks: an engineer taking an emitter to the blob
/// lost it on the same crewman three times running. "Coming through" - a bot that's there steps aside off the way, as a crewmate would.
/// Never into the pool, lava or a chasm (bot_sidestep_is_unsafe()): an officer leading a prisoner up the poolside stepped the Head of
/// Security aside into the water, and it drowned (batch atl_final run5).
/datum/bot_brain/proc/haul_past(turf/next_node)
	var/turf/here = get_turf(owner)
	var/turf/behind = get_turf(owner.pulling)
	var/turf/after = length(current_path) >= 2 ? current_path[2] : null
	for(var/mob/living/carbon/human/H in next_node)
		if(H == owner || !H.bot_brain || H.bot_brain.state == BOT_STATE_COMBAT || H.incapacitated() || H.buckled || H.pulledby || H.pulling)
			continue
		for(var/d in GLOB.alldirs)
			var/turf/T = get_step(next_node, d)
			if(!T || T == here || T == behind || T == after || T.density || isspaceturf(T) || is_blocked_turf(T) || bot_sidestep_is_unsafe(next_node, T))
				continue
			if(H.Move(T, d))
				coming_through(H)
				break
	// A pet doesn't step aside at "coming through", and the wait on it ran the walk out: the Head of Security's pug, sat in the one way
	// out of Hippie's HoS office, held up officers walking a trespasser out 17 times in three batches of twelve shifts, each escort given
	// up as stalled and the prisoner left there in cuffs for the next officer to try (bugs1112b run1, run5, run7; bugs1112a run1;
	// bugs1112base run5, run11). Somebody with their hands full nudges it aside with a foot: off the way if there's room, or on along it
	// ahead of them, to be nudged off it at the next go.
	var/mob/living/pet
	for(var/mob/living/L in next_node)
		if(bot_nudgeable(L))
			pet = L
			break
	if(!pet)
		return
	var/list/off_the_way = list()
	var/list/along_it = list()
	for(var/d in GLOB.alldirs)
		var/turf/T = get_step(next_node, d)
		if(!T || T == here || T == behind || T.density || isspaceturf(T) || is_blocked_turf(T) || bot_sidestep_is_unsafe(next_node, T))
			continue
		if(current_path && (T in current_path))
			along_it += T
		else
			off_the_way += T
	for(var/turf/T as anything in off_the_way + along_it)
		if(pet.Move(T, get_dir(next_node, T)))
			owner.face_atom(pet)
			bot_log(src, "nudging [pet] out of the way with [owner.pulling] in tow")
			return

/// A small animal on its own feet that somebody walking through nudges aside with a foot: a pet, a mouse. Not a hostile one, nor a bot (a
/// MULE isn't shifted that way), nor one held, buckled or dragging something.
/proc/bot_nudgeable(mob/living/L)
	if(!istype(L) || iscarbon(L) || issilicon(L) || L.stat != CONSCIOUS || !L.density || L.mob_size > MOB_SIZE_SMALL)
		return FALSE
	if(L.anchored || L.buckled || L.pulledby || L.pulling || L.has_buckled_mobs())
		return FALSE
	return !istype(L, /mob/living/simple_animal/hostile) && !istype(L, /mob/living/simple_animal/bot)

/// Dragging something big with somebody still stood on the next tile, who didn't step aside (a player, somebody busy): round them, on to
/// a free tile that's next to where the way goes after them. Swapping places with them leaves what's dragged behind.
/datum/bot_brain/proc/haul_round(turf/next_node)
	var/turf/here = get_turf(owner)
	var/turf/behind = get_turf(owner.pulling)
	var/turf/after = length(current_path) >= 2 ? current_path[2] : null
	if(!after)
		return FALSE
	for(var/turf/T in orange(1, here))
		if(T == next_node || T == behind || get_dist(T, after) > 1 || T.density || isspaceturf(T) || is_blocked_turf(T) || bot_sidestep_is_unsafe(here, T))
			continue
		if(owner.Move(T, get_dir(here, T)))
			if(current_path[1] == next_node)
				current_path.Cut(1, 2)
			return TRUE
	return FALSE

/// A bot's pull that it didn't end itself goes in the log with what ended it. Pulls came to nothing with no line at all, and the give-up
/// that followed was put down to whatever had been said before. The proc that let go is read off the call stack (caller); a bot
/// letting go itself is a bot proc calling stop_pulling() directly, and isn't logged.
/mob/living/carbon/human/stop_pulling()
	if(bot_brain && pulling)
		bot_brain.pull_ended(pulling, caller)
	return ..()

/// What a goal's walk set off dragging (pursue()); the walk stops if it's lost on the way and can't be got back (do_step_next_node())
/datum/bot_brain/var/atom/movable/haul_load

/// How many times a walk goes back for what it was dragging and lost, and how far back it will turn for it
#define BOT_HAUL_REGRABS 3
#define BOT_HAUL_REGRAB_RANGE 3
/// How many times this walk has gone back for its load (pursue() starts it again from nothing)
/datum/bot_brain/var/haul_regrabs = 0

/// What it was dragging came loose on the way (bumped in a crowd, a swap of places, a door in between: the pull holds only while what's
/// dragged can follow on to the tile just left) and is lying close behind: it turns round, takes hold again and goes on, as a person does,
/// where it used to count the walk as failed and the goal with it. A geneticist taking a monkey out of the pen lost hold five times in a
/// minute and gave the job up each time (bm5_ev1 run9, Emery Haldane), and picked another monkey, and lost that one. A few tries a walk, a
/// few tiles. Sleeps (it walks back at its own pace, and the grab is a click). TRUE if it has hold of it again.
/datum/bot_brain/proc/go_back_for_load(atom/movable/lost)
	if(haul_regrabs >= BOT_HAUL_REGRABS || QDELETED(lost) || QDELETED(owner) || !isturf(lost.loc) || lost.z != owner.z || lost.anchored)
		return FALSE
	if(get_dist(owner, lost) > BOT_HAUL_REGRAB_RANGE || owner.incapacitated() || !isturf(owner.loc) || state == BOT_STATE_COMBAT)
		return FALSE
	haul_regrabs++
	bot_log(src, "let go of [lost], [get_dist(owner, lost)] tiles back - going back for it")
	busy_clearing = TRUE
	. = FALSE
	var/tries = 0
	var/door_waits = 0
	var/clicked = FALSE
	var/serial = pursuit_serial
	while(tries++ < 6)
		// A new walk only waits a tick on busy_clearing (pursue()) and then walks the bot too, so this one stops as soon as there is one.
		if(QDELETED(owner) || QDELETED(lost) || !isturf(lost.loc) || owner.incapacitated() || state == BOT_STATE_COMBAT || pursuit_serial != serial)
			break
		if(owner.Adjacent(lost))
			human_pause(lost)
			if(QDELETED(lost) || !owner.Adjacent(lost) || pursuit_serial != serial)
				continue
			owner.face_atom(lost)
			owner.start_pulling(lost)
			if(owner.pulling == lost)
				haul_load = lost
				. = TRUE
			break
		var/turf/toward = get_step_towards(owner, lost)
		if(!toward || !bot_step_towards(toward))
			// A shut door between them (a holding cell's windoor that shut on the prisoner being led out, two seconds after it opened): opened,
			// as a player clicks it, and waited for, not a try spent. The tries were gone in the second it takes to open, and the walk given up
			// (gym, night 2026-12-06).
			var/obj/machinery/door/shut = toward ? door_between(toward) : null
			if(shut && door_waits < 10)
				if(!clicked && !shut.operating)
					clicked = TRUE
					INVOKE_ASYNC(src, PROC_REF(use_atom), shut)
				door_waits++
				tries--
			// Round whatever's on the tile straight back. In a pen full of monkeys another monkey stood by the one left behind, and the geneticist
			// tried that one tile till its tries ran out and gave the job up, three times in five minutes (Bot Shift night4 run7, Jude Marlowe).
			else if(toward && side_step_toward(lost, toward))
				sleep(max(1, owner.movement_delay()))
				continue
			sleep(BOT_STEP_RETRY)
			continue
		sleep(max(1, owner.movement_delay()))
	busy_clearing = FALSE
	if(QDELETED(owner))
		return FALSE

/// A step on to another tile beside it that's nearer A than it is, not the blocked one. TRUE if it took one.
/datum/bot_brain/proc/side_step_toward(atom/A, turf/blocked)
	var/turf/here = get_turf(owner)
	var/dist = get_dist(here, A)
	for(var/turf/T in orange(1, here))
		if(T == blocked || get_dist(T, A) >= dist)
			continue
		if(bot_step_towards(T))
			return TRUE
	return FALSE

/// A shut door between its tile and the next one (a windoor on the edge between, or a door on the next tile), or null: go_back_for_load()
/// opens it.
/datum/bot_brain/proc/door_between(turf/next)
	var/turf/here = get_turf(owner)
	for(var/obj/machinery/door/window/W in here)
		if(W.density && W.dir == get_dir(here, next))
			return W
	for(var/obj/machinery/door/D in next)
		if(!D.density || (istype(D, /obj/machinery/door/window) && D.dir != get_dir(next, here)))
			continue
		return D
	return null

/// Called when this bot's hold on AM ended by anything but its own hand (stop_pulling() above). Works out why from the call stack, and logs it
/// a moment later (report_pull_lost()).
/datum/bot_brain/proc/pull_ended(atom/movable/AM, callee/from)
	var/callee/first = from
	if(!first)
		return
	var/first_proc = "[first.proc]"
	// Its own hand: a bot proc letting go, or taking hold of something else.
	if(findtext(first_proc, "/bot_") || findtext(first_proc, "/start_pulling") && first.src == owner && findtext("[first.caller?.proc]", "/bot_"))
		if(AM == haul_load)
			haul_load = null
		return
	var/cause
	var/dist = get_dist(owner, AM)
	switch(copytext(first_proc, findlasttext(first_proc, "/") + 1))
		if("start_pulling")
			cause = "taken off it by [first.src]"
		if("update_mobility")
			cause = "knocked down"
		if("PushAM")
			cause = "walked into it"
		if("check_pulling", "Move_Pulled", "Move")
			if(AM.anchored || AM.move_resist > owner.move_force)
				cause = "it's fixed down"
			else if(!isturf(owner.loc))
				cause = "inside [owner.loc]"
			else if(dist > 1)
				cause = "left behind, [dist] tiles back"
	if(!cause)
		var/list/chain = list()
		var/callee/c = first
		while(c && length(chain) < 3)
			var/p = "[c.proc]"
			chain += copytext(p, findlasttext(p, "/") + 1)
			c = c.caller
		cause = "let go in [jointext(chain, " < ")]"
	var/list/near = list()
	for(var/mob/living/L in range(1, AM))
		if(L != owner && L != AM)
			near += "[L]"
	// Reported a moment later: a move that lets go (forceMove() into the sleeper, on to the operating table) does so before the thing
	// has gone anywhere, so where it ends up is only known after.
	addtimer(CALLBACK(src, PROC_REF(report_pull_lost), AM, cause, near), 1)

/// The log line and telemetry event for a pull that came to nothing: what let go, and who was by it. Nothing for a thing that was put in a
/// machine, buckled, or taken hold of again.
/datum/bot_brain/proc/report_pull_lost(atom/movable/AM, cause, list/near)
	if(QDELETED(AM) || QDELETED(owner))
		return
	var/mob/M = AM
	var/atom/buckled_to = ismob(M) ? M.buckled : null
	if(!isturf(AM.loc) || buckled_to || owner.pulling == AM)
		bot_log_verbose(src, "let go of [AM]: [isturf(AM.loc) ? (buckled_to ? "buckled to [buckled_to]" : "held again") : "into [AM.loc]"]")
		return
	bot_log(src, "lost hold of [AM]: [cause][length(near) ? " ([english_list(near)] by it)" : ""]")
	telemetry_event("pull_lost", list("target" = "[AM]", "cause" = cause, "by" = length(near)))

// step_next_node() re-invokes itself via addtimer to keep walking (see its own
// comment) - previously that self-perpetuation went through on_pursuit_moved(), which
// wrapped it in try/catch specifically so a crash wouldn't silently kill the whole
// movement chain forever (nothing else would ever reschedule it). Keep that same
// protection here now that step_next_node() reschedules itself directly.
/// The walk's next step `delay` deciseconds from now: step_next_node(), or on_stuck_timeout(stuck_node). One at a time, as the timer it
/// replaces was (stuck_timer_id): this one replaces any step already waiting. SSbot_steps runs it (subsystem/bot_steps.dm).
/datum/bot_brain/proc/schedule_step(delay, turf/stuck_node)
	cancel_step()
	step_stuck_node = stuck_node
	if(SSbot_steps.schedule(src, delay))
		return
	if(stuck_node)
		stuck_timer_id = addtimer(CALLBACK(src, PROC_REF(on_stuck_timeout), stuck_node), delay, TIMER_STOPPABLE)
	else
		stuck_timer_id = addtimer(CALLBACK(src, PROC_REF(step_next_node)), delay, TIMER_STOPPABLE)

/// Drops the next step waiting to be taken (SSbot_steps' or the timer's).
/datum/bot_brain/proc/cancel_step()
	step_due = 0
	if(stuck_timer_id)
		deltimer(stuck_timer_id)
		stuck_timer_id = null

/// SSbot_steps: the step is due. Not waited for: a step can yield (try_clear_obstruction()), as it could under the timer's InvokeAsync().
/datum/bot_brain/proc/run_scheduled_step()
	set waitfor = FALSE
	var/turf/node = step_stuck_node
	if(node)
		step_stuck_node = null
		on_stuck_timeout(node)
	else
		step_next_node()

/// One step of the walk, on schedule_step()'s timer. A runtime in it plans the walk again, or fails the goal's step, instead of leaving
/// the walk dead: nothing else would ever take its next step.
/datum/bot_brain/proc/step_next_node()
	if(QDELETED(owner)) //gone while this timer was waiting
		return
	try
		do_step_next_node()
	catch(var/exception/e)
		bot_log_exception(src, "step_next_node", e)
		if(QDELETED(owner))
			return //the body's gone: nothing to re-plan a walk for, and repath() would only read the null owner again
		if(pursuing_kind)
			repath() //self-heal: never let a crash here leave the pursuit permanently dead
		else if(state == BOT_STATE_GOAL && current_goal)
			// The walk itself had ended; what crashed was the goal's next step, run from finish_pursuit(). Nothing
			// would ever run that step again (a doctor stood over its patient for the rest of the shift after a
			// runtime in the game's strip code) - count it as failed, so the goal retries or gives up.
			try
				advance_goal_step(FALSE)
			catch(var/exception/again)
				bot_log_exception(src, "step_next_node/advance_goal_step", again)
				give_up_goal()

/// What step_next_node() does: the things that hold a walk (down or stunned, told to stand still, swimming, something it was hauling lost),
/// then what's in the way, the floor ahead, the pool, the pace of a stroll, and the step itself with the next one scheduled.
/datum/bot_brain/proc/do_step_next_node()
	// Out cold, stunned or held in a neck grab. A player's keys do nothing then (client/Move() checks MOBILITY_MOVE), but
	// this timer isn't a key press, step_towards() goes straight to Move(), and process() has stopped so nobody ends the
	// walk: an atmos tech walked round a kitchen at -80 health and crowbarred a firelock. It waits where it is, and carries
	// on if it comes round.
	if(!(owner.mobility_flags & MOBILITY_MOVE))
		cancel_step()
		schedule_step(BOT_STEP_WAIT)
		return
	// Through a ruin's dead airlock it pried open: pulled shut before the next step takes it out of reach (shut_door_behind(), bot_items.dm).
	if(door_to_shut && shut_door_behind())
		schedule_step(BOT_STEP_WAIT)
		return
	// Held by somebody: what client/Process_Grab() does to a player's key press. Cuffed and led, a step goes nowhere; held harder than a
	// tug on the arm, a step is a go at pulling free. A cuffed bartender an officer was leading to the Brig walked off on the stroll it had
	// been on when the cuffs went on (process() stops for the cuffs, this timer didn't), shook off six officers in turn and sat down on
	// a chair in the Brig hall each time it got loose (Bot Shift blockers13 run8, Jean Kovac: 5 of the batch's 6 brig_prisoner loops).
	var/mob/living/holder = owner.pulledby
	if(holder && !(holder == owner.pulling && holder.grab_state == GRAB_PASSIVE))
		if(owner.restrained(ignore_grab = TRUE))
			bot_log(src, "held by [holder] in cuffs - my walk ends here")
			stop_pursuit()
			return
		if(holder.grab_state > GRAB_PASSIVE && owner.resist_grab(TRUE))
			schedule_step(BOT_STEP_WAIT)
			return
	// Cuffed with nobody holding it, its own stroll ends too: process() has stopped for the cuffs, and only this timer was still going,
	// picking stroll after stroll as each one ended (try_next_wander_candidate()).
	if(owner.handcuffed && (pursuing_kind == "wander" || pursuing_kind == "item" || pursuing_kind == "locker"))
		stop_pursuit()
		return
	// Asked to hold still (a doctor coming over to it, goals/treat_patient.dm): the walk waits where it is.
	if(world.time < stand_still_until && state != BOT_STATE_COMBAT && state != BOT_STATE_ARREST)
		schedule_step(max(2, stand_still_until - world.time))
		return
	// An officer at a door it won't break in by for something minor (minor_arrest_at_door(), goals/security_patrol.dm): stood there, not
	// walking into it again every step.
	if(state == BOT_STATE_ARREST && world.time < minor_door_wait_until)
		schedule_step(max(2, minor_door_wait_until - world.time))
		return
	// A MULE on the move ahead of it or coming at it (bot_mule_traffic.dm): walked behind, or stepped out of the way of
	if(mule_traffic())
		return
	// Somebody leading a prisoner coming at it: out of their way (escort_traffic())
	if(escort_traffic())
		return
	// Short of a room whose AI turrets are on (goals/silicon_ai_turrets.dm): held there for the AI to turn them off, not walked into
	if(turret_hold())
		return
	// Somebody it couldn't get past a moment ago still stood a step or two ahead: waited on, not walked into again at once
	if(person_hold())
		return
	// Climbing out of a pool (pool_main.dm) needs a dedicated ~2 second do_mob()
	// channel (try_escape_pool(), bot_items.dm, called every process() tick while
	// still swimming), and a do_mob() channel cancels the instant the user's state
	// changes mid-channel. This movement timer chain keeps running on its own separate
	// schedule regardless of swimming state, and every step_towards() attempt it fired
	// counted as exactly that kind of disruption - restarting the climb-out from
	// scratch every single time, forever, which is why a bot could fall in a pool and
	// never actually get back out. Defer entirely until back on dry land; nothing about
	// the path is lost by waiting, it's still sitting in current_path untouched. Not when it's in after somebody (bot_may_jump_in(),
	// bot_pathing_permissive.dm): it wades on to them, and only climbs out once it's done.
	if(owner.swimming && !(bot_may_jump_in(owner) && !owner.lying && owner.getOxyLoss() < 30))
		schedule_step(max(1, owner.movement_delay()))
		return
	// Dragging something that's come loose behind (somebody stood in its way, it caught on a corner): a player notices and goes back
	// for it. An engineer hauling an emitter to the blob used to walk the rest of the way with nothing in tow.
	var/datum/bot_step/hauling_step = (state == BOT_STATE_GOAL && current_strategy && current_step_index <= length(current_strategy.steps)) ? current_strategy.steps[current_step_index] : null
	if(hauling_step?.hauling && current_goal?.target && owner.pulling != current_goal.target)
		bot_log(src, "let go of [current_goal.target] on the way")
		stop_pursuit()
		hauling_step.lost_hold(src)
		return
	// The same for any goal's walk that set off with something in tow (pursue()): a crate, a prisoner, a body. It walked the rest of
	// the way with nothing, and the step at the end failed there instead ("lost them somewhere on the way over").
	if(hauling_step && haul_load && owner.pulling != haul_load)
		var/atom/movable/lost = haul_load
		haul_load = null
		var/serial = pursuit_serial
		var/got_it = go_back_for_load(lost)
		if(QDELETED(owner))
			return
		if(pursuit_serial != serial)
			// Another walk began while it went back. That walk carries on by itself. This one used to stop it, and tell a step it was
			// done with that it had let go.
			bot_tally("walks begun while it went back for its load")
			return
		if(got_it)
			schedule_step(BOT_STEP_WAIT) //hold of it again: on from where it is (the way is found again if it's off it)
			return
		bot_log(src, "let go of [lost] on the way - the walk stops here")
		stop_pursuit()
		hauling_step.lost_hold(src)
		return
	// Carried along its own way (a conveyor, a shove the right way): on from where it is now.
	var/turf/here = get_turf(owner)
	var/at = current_path ? current_path.Find(here) : 0
	if(at)
		current_path.Cut(1, at + 1)
	if(!current_path || !current_path.len)
		finish_pursuit(TRUE)
		return
	var/turf/next_node = current_path[1]
	// Knocked off it (shoved, slipped, pulled, thrown, or the arrivals shuttle moving under it): the next step isn't beside
	// it any more, and a step can't get there. It went on pushing at it until it counted itself stuck and gave up - 141 of
	// the 267 "still stuck" give-ups in a three-shift batch, half of Security's calls answered never. A person looks
	// where they are and finds the way again.
	if(here && (next_node.z != here.z || get_dist(here, next_node) > 1))
		bot_log(src, "off the way I was going ([next_node.z == here.z ? "[get_dist(here, next_node)] tiles" : "another level"] from the next step) - finding the way again")
		// The old route goes, as pursue() drops it: do_repath() only searches when there's none, and kept this one.
		current_path = null
		cancel_step()
		if(repathing)
			addtimer(CALLBACK(src, PROC_REF(repath)), 1) //as pursue() does with one already under way
		else
			repath()
		return
	// The floor further on gone to space since the route was planned (a shuttle leaving its dock, a bomb), with no suit: a person sees it go
	// and stops short, not walk on up to the lip with the air rushing out past them. In a full gym's crowd the route came 1.5 s late and the
	// floor went at the bot's first step; it walked four tiles up to the edge in 0.6 s and the air threw it out (the g58 full gym, night
	// 2026-12-06). The next tile is bot_step_towards()'s (back_off_from_space()); this looks at the three after it, once a second at most.
	if(here && length(current_path) >= 2 && !SSpathfinder.space_type_cache[here.type] && world.time >= space_ahead_replan_at + 1 SECONDS)
		for(var/i in 2 to min(4, length(current_path)))
			var/turf/ahead = current_path[i]
			if(!SSpathfinder.space_type_cache[ahead.type] || bot_turf_crossable_without_boots(ahead, owner))
				continue
			if(can_path_through_space())
				break
			bot_log(src, "the way on has gone to space [i] tiles ahead - finding another")
			space_ahead_replan_at = world.time
			current_path = null
			cancel_step()
			if(repathing)
				addtimer(CALLBACK(src, PROC_REF(repath)), 1)
			else
				repath()
			return
	// Not on to the mining shuttle while its engines start. A miner walked aboard the moment another sent it off, was in its doorway as it
	// left and went out into the transit space (Bot Shift batch hood_sweep5 run3, Quinn Larsen). It waits off it, as somebody who heard
	// the console say "Shuttle departing" does.
	// Back from its door too. Waiting on the tile beside it, two miners were blown out into space when it went and left the dock open (Bot
	// Shift batches real_b79_bubblegum run2 and real_b79_colossus run4, Corey Ishikawa and Marlow Singh).
	if(here && bot_mining_shuttle_leaving() && !bot_aboard_mining_shuttle(here) && (bot_aboard_mining_shuttle(next_node) || bot_near_mining_shuttle(next_node)))
		if(bot_near_mining_shuttle(here) || (locate(/obj/machinery/door) in here))
			for(var/turf/back in list(get_step(here, get_dir(next_node, here))) + get_adjacent_open_turfs(here))
				if(!bot_near_mining_shuttle(back) && !bot_aboard_mining_shuttle(back) && !(locate(/obj/machinery/door) in back) && !is_blocked_turf(back, TRUE) && !bot_turf_is_deadly(back))
					owner.Move(back, get_dir(here, back))
					break
		bot_log_verbose(src, "the mining shuttle's leaving - waiting off it")
		schedule_step(10)
		return
	// One step in four, and the last: every step of every walk was two thirds of the trace (96,000 lines, each its text built and written, in a
	// 25-minute shift of 30 bots: 1.42 trace lines a step, 0.84 now), and logread's readers leave them out as noise. Where the bot was is in the
	// telemetry samples as well.
	if(current_path.len % 4 == 1)
		bot_log_verbose(src, "step_next_node: [here] -> [next_node] @ ([next_node.x],[next_node.y],[next_node.z]), [current_path.len] nodes left") //bot_coord() written out and the turf found above
	// try_clear_obstruction() (bot_items.dm) checks against the real movement engine
	// itself before touching anything, and can yield for real time (climbing a
	// structure).
	var/expected_kind = pursuing_kind
	var/atom/expected_target = pursue_target
	var/expected_serial = pursuit_serial
	var/turf/before_clear = get_turf(owner)
	busy_clearing = TRUE
	// In soft crit it can drag itself along, but it can't use a tool on anything in its way.
	if(!owner.incapacitated(ignore_restraints = TRUE))
		weld_shut_behind() //foundation/tactics.dm: running from somebody, the door it's just come through
		try_clear_obstruction()
	busy_clearing = FALSE
	if(QDELETED(owner))
		return //gone while clearing the way (it can yield): a nuke's blast gibbed one mid-step
	var/moved_during_clear = (get_turf(owner) != before_clear)

	// try_clear_obstruction() can, several calls deep (handle_blocker_failure() ->
	// seek_tool_for_obstacle(), bot_items.dm), suspend the CURRENT pursuit and start a
	// brand new one for a different target (e.g. going to fetch a missing tool) -
	// current_path/pursuing_kind/pursue_target are shared with that new pursuit. If
	// they no longer match what this call started with, this pursuit has been replaced
	// out from under us: current_path now belongs to (or is being asynchronously set
	// up for, see pursue()'s busy_clearing deferral) that new pursuit, not this one.
	// Touching it here - even just to check whether it's empty - would misread the new
	// pursuit's in-progress state as this one having instantly arrived. Bail out
	// entirely and let the new pursuit's own machinery drive it.
	if(pursuit_serial != expected_serial || pursuing_kind != expected_kind || pursue_target != expected_target)
		bot_log_verbose(src, "step_next_node: pursuit was replaced during obstruction-clearing (now [pursuing_kind]/[pursue_target]) - abandoning this call")
		return

	// The yield above may have let the bot's own movement (e.g. a climb) advance
	// current_path - so re-derive next_node fresh rather than trusting what was
	// captured before the yield.
	while(current_path && current_path.len && current_path[1] == get_turf(owner))
		current_path.Cut(1, 2)
	if(!current_path || !current_path.len)
		finish_pursuit(TRUE)
		return
	next_node = current_path[1]

	cancel_step()

	// try_clear_obstruction() itself already moved the bot this cycle (a climb) - don't
	// ALSO take a step_towards() step in the same synchronous instant on top of that.
	// Mechanically harmless (both are real, valid single-tile moves), but with zero
	// delay between "climb animation ends" and "already took another full step", it
	// visibly reads as teleporting 2 tiles at once instead of two separate, paced
	// steps. Just schedule the next real step after the normal per-tile delay, same as
	// every other step gets, instead of taking it immediately.
	if(moved_during_clear)
		schedule_step(max(1, owner.movement_delay()))
		return

	// Getting away with somebody on its heels: a peel or a bar of soap down in their path, a step at a time (foundation/slips.dm)
	var/datum/bot_goal/run_from/running = current_goal
	if(istype(running))
		var/mob/living/chaser = running.foe_ref?.resolve()
		if(isliving(chaser))
			try_slip_trap(chaser)
	next_node = mind_the_footing(next_node) //bot_hazards.dm
	if(footing_wait)
		footing_wait = FALSE
		schedule_step(5)
		return
	if(!next_node)
		finish_pursuit(TRUE) //beside it is as good as on it
		return
	// Into another room: a look into it first, as anybody does from the door. Its look round comes every few seconds, and a bot that
	// opened an airlock on to a room open to space was in the room before it saw the hole, and walked on through (gym "atlas: the short
	// way is through a room it can see is open to space").
	if(length(GLOB.bot_hull_breaches) && next_node.loc != get_area(owner))
		look_for_danger_signs() //foundation/atlas_seen.dm: one that sees a hole on the way drops this route and plans another
		if(!current_path)
			return
	// An emitter that's come on across the way since this stroll was planned (bot_hazards.dm): it isn't worth it, and the
	// next one's planned with the beam on the map.
	if(beam_ahead(next_node))
		bot_log(src, "an emitter's firing across the way ahead - not going that way")
		bot_tally("kept out of a beam")
		finish_pursuit(FALSE)
		return
	// On to a running emitter's line of fire on the way to something: behind a shot, not into the next one (bot_hazards.dm)
	if(beam_wait(next_node))
		schedule_step(2)
		return
	// A shuttle coming in across the way ahead (its ripples, BOT_HAZARD_LANDING, bot_hazards.dm): the route was planned before they came up.
	// The way's found again, round them. Not from on them: that's the way off (try_escape_landing()).
	if(GLOB.bot_hazard_turfs[next_node] == BOT_HAZARD_LANDING && GLOB.bot_hazard_turfs[get_turf(owner)] != BOT_HAZARD_LANDING)
		bot_log(src, "a shuttle's coming in on the way ahead at [bot_coord(next_node)] - finding a way round")
		bot_tally("kept off a shuttle's landing")
		current_path = null
		cancel_step()
		if(repathing)
			addtimer(CALLBACK(src, PROC_REF(repath)), 1)
		else
			repath()
		return
	// A goliath's tentacle showing on the next tile (goals/mining.dm): the walk waits for it to let go, a few deciseconds at a time. A miner
	// that had stepped off one went straight back on to the one beside it on the way to its seam and was held, and beaten to death (bm_final
	// run2). It waits when it's stood on one too. A step from one on to the next gets it held all the same, and dodge_tentacles() looks
	// for a free tile to step to (gym, 2026-12-10). A mech never waits, they can't hold one.
	if((gym_run || on_lavaland()) && bot_tentacle_at(next_node) && !in_mech())
		schedule_step(3)
		return
	// Into the water off dry floor (bot_steps_into_pool(), bot_pathing_permissive.dm): only if it may go in now (bot_may_jump_in()), not
	// because it could when the route was planned. An officer that had climbed out short of breath was walked straight back in by the
	// route it fell in on, and drowned (bugs1112base run1). Whatever drives the walk decides again (handle_arrest(), handle_combat()): round
	// to the side, and a wait there for its breath (poolside_instead(), bot_items.dm).
	if(bot_steps_into_pool(get_turf(owner), next_node))
		if(!bot_may_jump_in(owner))
			bot_log(src, "not going into the water like this")
			if(pursuing_kind == "arrest" || pursuing_kind == "combat")
				stop_pursuit()
			else
				finish_pursuit(FALSE)
			return
		// In after them, it lowers itself in off the side, two seconds stood still (pool_main.dm MouseDrop_T()), as somebody who knows the
		// pool does. Walking in is a fall, a mouthful of water and six seconds on its back under it: 33 and 39 of suffocation in a shift,
		// past where it climbs out again (try_escape_pool(), bot_items.dm), so it never reached anybody in the water that way.
		if(!owner.swimming && owner.has_gravity())
			bot_log(src, "lowering myself into the pool after [pursue_target]")
			var/list/route = current_path
			busy_clearing = TRUE
			next_node.MouseDrop_T(owner, owner)
			busy_clearing = FALSE
			if(QDELETED(owner) || current_path != route)
				return //gone, or the walk was planned again while it was at it: that one drives it
			schedule_step(max(1, owner.movement_delay()))
			return
	// Now and then on a walk at its ease, a step past the corner before turning (corner_overshoot(), bot_human.dm). The route is its own
	// copy from here on, so nothing cached under it changes.
	var/list/late_turn = corner_overshoot(next_node)
	if(late_turn)
		current_path = current_path.Copy()
		current_path.Insert(1, late_turn) //a list's tiles go in, not the list
		next_node = late_turn[1]
		bot_tally("ran a step past a corner")
	// On a stroll, now and then a turn back: a change of mind partway, or a tile past the stop and back to it (change_of_mind(),
	// arrival_overshoot(), bot_human.dm).
	else
		var/list/turn_back = change_of_mind(next_node)
		if(turn_back)
			current_path = turn_back
			next_node = turn_back[1]
			bot_tally("turned back on a stroll")
			bot_log_verbose(src, "changed my mind - back the way I came ([length(turn_back)] tiles)")
		else
			var/list/past_stop = arrival_overshoot(next_node)
			if(past_stop)
				current_path = current_path.Copy()
				current_path += past_stop
				overshot_to = past_stop[1]
				bot_tally(pursuing_kind == "goal" ? "walked a tile past an errand's stop" : "walked a tile past where it meant to stop")
	// A turn on open floor taken across the corner (corner_cut(), bot_human.dm). It takes as long as a player's diagonal step.
	var/turf/corner_skipped
	if(!late_turn)
		var/turf/across = corner_cut(next_node)
		if(across)
			corner_skipped = next_node
			current_path = current_path.Copy()
			current_path.Cut(1, 2)
			next_node = across
			bot_tally("cut a corner")
	var/turf/left_turf = get_turf(owner)
	// The glide covers the tile in the time to the next step, as client/Move() sets it for a player. Left at 8, a bot walking (wet
	// floor, a careful goal) or slowed (hurt, hauling) darted across each tile in a tenth of a second and stood for the rest.
	var/delay = max(1, owner.movement_delay())
	if(corner_skipped)
		delay *= DIAGONAL_MOVE_COST
	owner.set_glide_size(DELAY_TO_GLIDE_SIZE(delay))
	var/stepped_on = bot_step_towards(next_node)
	if(!stepped_on && corner_skipped && !QDELETED(owner) && get_turf(owner) == left_turf)
		current_path.Insert(1, corner_skipped) //round the corner the way the route went, next time
		next_node = corner_skipped
	if(stepped_on)
		quick_step_retries = 0
		last_stuck_turf = null
		stuck_repeat_count = 0
		last_failed_blocker = null
		failed_blocker_count = 0
		// A goal-driven pursuit (move_to) only ever cleared BLOCKING obstructions in
		// its own path - it never looked at anything else, so a bot walking straight
		// through a tool storage room it wasn't specifically targeting (just passing
		// through en route to its actual target) completely ignored a tool sitting
		// right there even while still missing that exact type. Real players notice
		// and grab that in passing; check every tile advanced during a goal pursuit,
		// not just at the pre-picked destination - see grab_passing_tools() (bot_items.dm).
		grab_passing_tools()
		swat_passing_mice() //bot_human.dm - crew squash mice in passing (they chew cables)
		// Either can take a moment (a reach, a few swings), and a tool picked up can finish the errand. If this walk was ended or
		// replaced in that moment, the rest of this step isn't its to take.
		if(QDELETED(owner))
			return
		if(pursuit_serial != expected_serial || pursuing_kind != expected_kind || pursue_target != expected_target)
			bot_tally("walks ended or replaced while it grabbed or swatted something in passing")
			return
		// Same idea, security-flavored - see close_airlock_behind()'s own comment.
		close_airlock_behind(left_turf)
		var/stepped = get_dir(left_turf, get_turf(owner))
		straight_steps = stepped == last_step_dir ? straight_steps + 1 : 1
		last_step_dir = stepped
		LAZYADD(recent_tiles, left_turf) //change_of_mind(), bot_human.dm: the way back
		if(length(recent_tiles) > 8)
			recent_tiles.Cut(1, 2)
		// Run on past a stroll's stop (arrival_overshoot()): a beat stood there, as a person catches it, before the step back
		var/beat = 0
		if(overshot_to)
			if(get_turf(owner) == overshot_to)
				beat = rand(2, 4)
				overshot_to = null
			else if(!(overshot_to in current_path))
				overshot_to = null //the walk went another way
		// Re-invoke ourselves after a normal per-tile delay, same pacing walk_to()'s
		// Lag parameter used to provide, just driven explicitly instead of trusted to
		// its own internal continuation. Now and then on a walk at its ease, a moment stood still first (walk_pause(), bot_human.dm).
		schedule_step(delay + beat + walk_pause(length(current_path) >= 2 ? current_path[2] : null)) //[1] is the tile it's just stepped on to
		draw_on_the_way() //bot_items.dm
		remote_door_ahead() //bot_departments.dm
	else if(haul_waiting_since && world.time - haul_waiting_since < HAUL_WAIT)
		schedule_step(BOT_STEP_WAIT) //somebody in the way of what's in tow: wait on them
	else if(yields_tile(next_node))
		schedule_step(BOT_STEP_WAIT) //letting somebody have the tile it was just swapped off (bot_step_towards()): a wait, not stuck
	else if(escort_holds_up(next_node))
		schedule_step(BOT_STEP_WAIT) //a prisoner being led past (escort_waits_on()): a wait, not stuck
	else if(push_wait_since && world.time - push_wait_since < 10 SECONDS && pushes_into_danger(next_node))
		schedule_step(BOT_STEP_WAIT) //somebody it would knock into the water (pushes_into_danger()): a wait for them to move, not stuck
	else if(world.time < floating_until)
		schedule_step(BOT_STEP_FLOAT_WAIT) //floating with nothing to push off (float_without_a_hold(), bot_hazards.dm): a wait, not stuck
	else if(quick_step_retries < BOT_QUICK_STEP_RETRIES)
		// Didn't move this attempt - usually a door still finishing its opening animation.
		// Step through the moment it's passable, like a person walking into it, instead of
		// standing still for a full second (telemetry: most mid-route stops were exactly this).
		quick_step_retries++
		schedule_step(BOT_STEP_RETRY)
	else
		// Still not moving after ~1s of quick retries: on_stuck_timeout()'s repeat-counting/
		// give-up logic takes over.
		quick_step_retries = 0
		schedule_step(BOT_STUCK_CHECK, next_node)

/// The step to expected_node hasn't happened a second after it was tried (BOT_STUCK_CHECK). Works out why (down, a door, somebody in the way),
/// tries once more, and plans the route again; the third time at the same node the walk is given up.
/datum/bot_brain/proc/on_stuck_timeout(turf/expected_node)
	if(!current_path || !current_path.len || current_path[1] != expected_node)
		return
	if(repathing)
		return //a repath() is already mid-flight (it yields internally) - let it finish rather than racing it

	// Diagnostic: kept from when walk_to() was still in the picture - status effects
	// (stun, etc) that stop movement without anything being physically in the way
	// wouldn't otherwise show up anywhere. Still useful if a step ever fails for a
	// reason unrelated to pathing/obstructions.
	bot_log_verbose(src, "stuck-diagnostic: owner @ [bot_coord(get_turf(owner))], stat=[owner.stat], mobility_flags=[owner.mobility_flags], stunned=[owner.IsStun()], knockdown=[owner.IsKnockdown()], move_delay=[owner.movement_delay()], pulledby=[owner.pulledby], buckled=[owner.buckled]")

	// Genuinely can't move right now (e.g. climb_stun's Stun() right after climbing a
	// structure) - repath()ing or counting this against the give-up threshold is
	// pointless, the bot isn't going anywhere until this clears regardless of what the
	// path looks like. Just check back shortly without touching stuck_repeat_count.
	if(owner.IsStun() || owner.IsKnockdown() || owner.stat != CONSCIOUS || owner.swimming)
		bot_log_verbose(src, "still incapacitated - deferring stuck-check instead of repathing")
		schedule_step(BOT_STUCK_CHECK, expected_node)
		return

	// Just came out of being incapacitated (a climb_stun is the common case) - if that
	// stun dropped anything (living.dm's update_mobility(), see recover_dropped_tools()'s
	// comment in bot_items.dm), THIS is the exact moment MOBILITY_PICKUP comes back, so
	// grab it back before moving another step away from it. recover_dropped_tools() used
	// to only be reached via a separately-scheduled addtimer racing against this same
	// "stun just cleared" moment - whichever fired first won, and the bot's own retry
	// below often won that race and walked off leaving a tool behind on the table,
	// needing a whole separate fetch trip later. Calling it directly, synchronously,
	// right here removes the race entirely: this IS the moment recovery needs to happen.
	recover_dropped_tools(get_turf(owner))

	// Letting somebody have the tile it was just swapped off (yields_tile()): a wait, not being stuck, and not a reason to reroute
	if(yields_tile(expected_node) || escort_holds_up(expected_node))
		schedule_step(BOT_STEP_WAIT)
		return
	// A MULE that came on to the tile as it stepped (bot_mule_traffic.dm): the same wait or step aside, not being stuck
	if(mule_traffic())
		return
	if(escort_traffic())
		return

	// Fully mobile per every check above, yet the last attempt still didn't move it -
	// try again directly; this alone resolves most single-step misses (seen right
	// after a climb) without needing to fall through to obstruction-clearing/give-up.
	if(bot_step_towards(expected_node))
		bot_log_verbose(src, "step_towards() retry worked, continuing")
		last_stuck_turf = null
		stuck_repeat_count = 0
		schedule_step(max(1, owner.movement_delay()))
		return

	if(expected_node == last_stuck_turf)
		stuck_repeat_count++
	else
		last_stuck_turf = expected_node
		stuck_repeat_count = 1
	if(stuck_repeat_count >= 3)
		last_path_fail_reason = "stuck at [expected_node] @ [bot_coord(expected_node)] [stuck_repeat_count] times in a row"
		bot_log(src, "still stuck at [expected_node] after repeated attempts, giving up")
		last_stuck_turf = null
		stuck_repeat_count = 0
		finish_pursuit(FALSE)
		return

	bot_log(src, "stuck heading to [expected_node], rerouting")
	busy_clearing = TRUE
	try
		if(try_clear_obstruction(stuck = TRUE))
			busy_clearing = FALSE
			return //pursuit was redirected (e.g. toward a tool) - it already repathed itself
	catch(var/exception/e)
		bot_log_exception(src, "on_stuck_timeout/try_clear_obstruction", e)
	busy_clearing = FALSE
	repath() //self-heal: always fall through to a plain repath if the smarter path crashed

/// Ends the walk and tells the brain how it went (on_pursuit_finished(), bot_brain.dm).
/datum/bot_brain/proc/finish_pursuit(success)
	cancel_step()
	walk(owner, 0) //harmless safety net in case anything outside this system left a native walk() directive active
	current_path = null
	var/kind = pursuing_kind
	var/atom/target = pursue_target
	pursuing_kind = null
	pursue_target = null
	on_pursuit_finished(kind, target, success)

/// Ends the walk without telling anybody: for one that's being replaced or dropped, not one that arrived or failed.
/datum/bot_brain/proc/stop_pursuit()
	cancel_step()
	if(!pursuing_kind)
		return
	walk(owner, 0)
	current_path = null
	pursuing_kind = null
	pursue_target = null

#undef HAUL_WAIT
#undef BOT_ESCORT_DODGE_TIME
#undef BOT_ESCORT_ROUTE
#undef BOT_HAUL_REGRABS
#undef BOT_HAUL_REGRAB_RANGE
#undef BOT_STEP_WAIT
#undef BOT_STEP_FLOAT_WAIT
#undef BOT_STEP_RETRY
#undef BOT_STUCK_CHECK
#undef BOT_NO_PATH_MEMO
