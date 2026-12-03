// Tesla engine setup: a Station Engineer/CE assembles and powers the particle
// accelerator, wires up the tesla emitters, brings the containment field generators
// online, and wrenches down the tesla coils/grounding rods - the full round-start
// checklist a real engineer works through, in the order requested.
//
// All of this bypasses attackby()/Topic()/interact() (which expect a real tool item and
// a do_after, or a real `usr`) in favor of setting the same construction-state/anchored
// vars those tool interactions would ultimately set, then calling the same internal
// procs the UI itself calls (part_scan(), toggle_power(), turn_on(), connect_to_network())
// - identical approach to the cryo/sleeper/thermomachine/chem_dispenser work elsewhere
// in this system (see treat_patient.dm, synthesize_medicine.dm).
//
// Construction-state defines (PA_CONSTRUCTION_*, EMITTER_*, FG_*) are #undef'd at the
// end of their own source files (particle_control.dm, emitter.dm, field_generator.dm),
// so they're NOT safely referenceable by name from a file compiled after them - their
// literal values are hardcoded below instead, each labelled with the macro name they
// correspond to (confirmed via source read, not assumed from general SS13 knowledge).
//
// Entry points: try_engineering_round() (bot_brain.dm's idle check, every 5-15 s, for a Station Engineer or the Chief Engineer) assigns the first goal in
// its checklist that has anything to do, and every goal's on_success() chains the next with continue_engineering_round(). /datum/bot_duty/engine_alarm (urgent,
// interrupts) answers emitters down on a running engine. The SMES set-up and containment_steady() (the accelerator waits for the field) are the end of the file.

/// How long an emitter-down call on the engineering channel is still heard of.
#define BOT_EMITTERS_DOWN_HEARD (3 MINUTES)
/// How long an engine part an engineer couldn't get at is let be before it's tried again (1-2 minutes).
#define BOT_ENGINE_PART_REST rand(1 MINUTES, 2 MINUTES)
/// How far from its console the accelerator's parts lie.
#define BOT_PA_RANGE 4
/// How near the tesla's cage a ball counts as caged.
#define BOT_TESLA_CAGE_RANGE 10
/// How far an engineer sees for itself that an emitter's off.
#define BOT_EMITTER_SIGHT 7
/// How far from the crystal a rad collector counts as the engine's own grid.
#define BOT_SM_GRID_RANGE 8

/// Station Engineer or Chief Engineer (the same test as is_power_engineer_job(), engineer_gear.dm).
/datum/bot_brain/proc/is_engineer_job()
	var/role = work_role()
	return role == "Station Engineer" || role == "Chief Engineer"

#define BOT_ENGINE_REACH 100
#define BOT_ENGINE_LOCAL_REACH 40

/// REF()s of stray singularity generators an engineer has already dragged clear of the engine - nobody's business again
/// (find_singularity_generator_to_remove()). One list for the whole crew: kept per bot, each engineer in turn went
/// and "removed" the generator the last one had just set down.
GLOBAL_LIST_EMPTY(bot_removed_singularity_generators)

// One engineer per part (bot_goal.exclusive, bot_goals.dm). Three of them used to work the same checklist onto the
// same part: wrenches and buttons toggle, so two finishing one grounding rod in the same second left it loose again
// and two at the shutter button re-opened the shutters, and three hauling on the one stray singularity generator
// blocked each other, gave up, and left it lying in an emitter's line of fire - with the accelerator then switched
// on regardless, which is how a tesla ball got out in a Bot Shift (2026-10-10). The finders pass over a part someone
// else has in hand; find_ready_pa_console() asks them strictly, so the accelerator waits for every one of them.
/datum/bot_goal/assemble_pa_part
	exclusive = TRUE

/// Switching the accelerator on, once everything else is ready (find_ready_pa_console()).
/datum/bot_goal/activate_particle_accelerator
	exclusive = TRUE

/// Anchoring, joining and switching on one of the tesla's emitters.
/datum/bot_goal/activate_tesla_emitter
	exclusive = TRUE

/datum/bot_goal/activate_field_generator
	exclusive = TRUE

/datum/bot_goal/wrench_tesla_coil
	exclusive = TRUE

/datum/bot_goal/wrench_grounding_rod
	exclusive = TRUE

/// Closing the engine's radiation shutters from outside, once the accelerator's live.
/datum/bot_goal/close_engine_shutters
	exclusive = TRUE

/// The nearest particle accelerator console within BOT_ENGINE_REACH.
/datum/bot_brain/proc/find_pa_console()
	var/obj/machinery/particle_accelerator/control_box/best
	var/best_dist
	for(var/obj/machinery/particle_accelerator/control_box/CB as anything in bot_instances_of(/obj/machinery/particle_accelerator/control_box))
		if(CB.z != owner.z)
			continue
		var/dist = get_dist(owner, CB)
		if(dist > BOT_ENGINE_REACH)
			continue
		if(!best || dist < best_dist)
			best = CB
			best_dist = dist
	return best

// The turf to measure the rest of the engine room's components against - the PA
// console if one's known, otherwise just the bot's own position. Used by the PA-part
// finders below (their own parts genuinely cluster around the console) - NOT by the
// emitter/field generator/coil/grounding rod finders, which anchor on the tesla
// generator itself instead (tesla_component_anchor(), below) for a confirmed, concrete
// reason: this station's supermatter engine sits in the SAME area type
// (/area/engine/engineering) as part of the tesla setup and has its own anchored
// emitters, which the PA console's reach used to be wide enough to sweep in as false
// candidates despite sitting 50+ tiles from the actual tesla generator (confirmed via
// the map source - the real tesla emitters sit ~9 tiles from it).
/datum/bot_brain/proc/engine_room_anchor()
	var/obj/machinery/particle_accelerator/control_box/CB = find_pa_console()
	return CB ? get_turf(CB) : get_turf(owner)

// See engine_room_anchor()'s comment above for why this exists as a separate anchor.
/datum/bot_brain/proc/find_tesla_generator()
	for(var/obj/machinery/the_singularitygen/tesla/T as anything in bot_instances_of(/obj/machinery/the_singularitygen/tesla))
		if(T.z == owner.z)
			GLOB.bot_tesla_site = get_turf(T)
			return T
	return null

/// Where the tesla generator stood. Making the ball uses it up, and everything here finds the engine by the generator
/// (tesla_component_anchor()), so from the moment the engine started nobody could find an emitter to look after it.
GLOBAL_VAR(bot_tesla_site)

/// The tesla's cage, while there's a ball in it. Only for looking after the emitters: the rest of the checklist staying blind
/// once the generator's gone is what keeps engineers off the parts of a running engine.
/proc/bot_caged_tesla_site()
	var/turf/site = GLOB.bot_tesla_site
	if(!site)
		return null
	for(var/obj/singularity/energy_ball/ball in GLOB.singularities)
		if(!QDELETED(ball) && ball.z == site.z && get_dist(ball, site) <= BOT_TESLA_CAGE_RANGE)
			return site
	return null

/// An emitter on the running engine that's off or starved, that this engineer would know about. One with no power (no wire under it:
/// one that loses its wire switches itself off and stays off) is on the engine monitor the moment it goes, as the cut cables by the
/// tesla are (repair_cables.dm). One somebody has switched off isn't: it's seen, by an engineer within sight of it, or heard of on
/// the engineering channel (notice_emitters_down()). Every engineer used to know within a tick: a saboteur's click on the tesla's
/// emitters had one shouting about it from Medbay, and in five tries the field never got near failing.
/// With no bot: whether there's any at all. Never for a saboteur (goals/sabotage.dm): an engineer that had switched them off saw
/// them off, and its own engineer's duty switched them back on, ten times over in a minute.
/proc/bot_emitter_trouble(datum/bot_brain/bot)
	if(bot?.saboteur)
		return FALSE
	var/turf/site = bot_caged_tesla_site()
	if(!site)
		return FALSE
	var/heard = GLOB.bot_emitters_down_called && world.time < GLOB.bot_emitters_down_called + BOT_EMITTERS_DOWN_HEARD
	for(var/obj/machinery/power/emitter/anchored/E as anything in bot_instances_of(/obj/machinery/power/emitter/anchored))
		if(E.z != site.z || E.state != 2 || get_dist(site, E) > BOT_ENGINE_LOCAL_REACH) //EMITTER_WELDED
			continue
		if(!E.powernet || !E.powered)
			return TRUE
		if(E.active)
			continue
		if(!bot || heard || (bot.owner.z == E.z && get_dist(bot.owner, E) <= BOT_EMITTER_SIGHT && (E in view(BOT_EMITTER_SIGHT, bot.owner))))
			return TRUE
	return FALSE

/// Emitters down on a running engine: nothing an engineer is doing matters more. The field has seventy seconds in it with all
/// of them gone. Cuts first, since a dead wire won't switch back on, then the emitters themselves.
/datum/bot_duty/engine_alarm
	name = "the emitters are down"
	jobs = list("Station Engineer", "Chief Engineer")
	tier = BOT_DUTY_URGENT
	priority = 60
	interrupts = TRUE
	interval_min = 30
	interval_max = 60

/datum/bot_duty/engine_alarm/should_interrupt(datum/bot_brain/bot)
	// Anything already seeing to it is left to get on with it. Pulling engineers off the SMES for this every two seconds, while
	// the SMES was what was wrong, lost three engines in three tries.
	var/datum/bot_goal/goal = bot.current_goal
	if(!goal || goal.never_rests || istype(goal, /datum/bot_goal/repair_cable) || istype(goal, /datum/bot_goal/activate_tesla_emitter) \
		|| istype(goal, /datum/bot_goal/configure_smes) || istype(goal, /datum/bot_goal/acquire_tool))
		return FALSE
	return bot_emitter_trouble(bot)

/datum/bot_duty/engine_alarm/try_start(datum/bot_brain/bot)
	if(!bot_emitter_trouble(bot))
		return FALSE
	bot.notice_emitters_down() //whoever's seen it says so first, whatever it goes and does about it
	return bot.assign_goal(new /datum/bot_goal/configure_smes()) || bot.try_cable_repair_round() || bot.assign_goal(new /datum/bot_goal/activate_tesla_emitter())

// Returns null, NOT engine_room_anchor(), when the tesla generator can't be found -
// unlike find_incomplete_pa_target() (which genuinely has no other reference point and
// falls back to the console on purpose), every finder anchored on THIS proc exists
// specifically to stay away from the supermatter's own parts, which sit close enough to
// the PA console (~38 tiles, confirmed via the map source) to fall WITHIN
// BOT_ENGINE_LOCAL_REACH of it, while sitting safely outside that same reach of the tesla
// generator itself (~47-53 tiles). Falling back to the console the moment the tesla
// generator goes missing (destroyed by a real in-round tesla event) would silently let
// the supermatter's own emitters/coils/rods back into range - confirmed in-game: a
// Station Engineer bot activated supermatter emitters well into a round, after the real
// tesla generator had stopped existing. Returning null here instead means every proc
// anchored on this one finds nothing at all once the generator's gone, rather than risk
// grabbing the wrong engine's parts.
/datum/bot_brain/proc/tesla_component_anchor()
	var/obj/machinery/the_singularitygen/tesla/T = find_tesla_generator()
	return T ? get_turf(T) : null

// Console first, then every physical part within a few tiles of it (the cross-shaped
// layout in particle_accelerator.dm's own header comment) - whichever's still missing
// its wrench+wire+screwdriver assembly (construction_state 3 == PA_CONSTRUCTION_COMPLETE).
/datum/bot_brain/proc/find_incomplete_pa_target()
	var/obj/machinery/particle_accelerator/control_box/CB = find_pa_console()
	if(!CB)
		return null
	if(CB.construction_state < 3)
		return CB
	for(var/obj/structure/particle_accelerator/P in range(BOT_PA_RANGE, CB))
		if(P.construction_state < 3)
			return P
	return null

// A console whose own construction is done, isn't already running, and (per a real
// part_scan()) has every part correctly placed and assembled - AND every other piece of
// the engine is already ready. This ordering is critical, not cosmetic: powering the PA
// before containment is fully up can spawn a tesla ball with nothing in place yet to
// contain it, and having the plain gravitational singularity generator still sitting in
// the beam risks BOTH a tesla ball and a singularity spawning together. The PA is
// therefore only ever considered "ready to power on" once nothing else is left to do.
/datum/bot_brain/proc/find_ready_pa_console()
	var/obj/machinery/particle_accelerator/control_box/CB = find_pa_console()
	if(!CB)
		bot_log_verbose(src, "find_ready_pa_console: no PA console found at all")
		return null
	if(CB.active)
		bot_log_verbose(src, "find_ready_pa_console: [CB] already active")
		return null
	if(CB.construction_state < 3)
		bot_log_verbose(src, "find_ready_pa_console: [CB] construction_state=[CB.construction_state], not complete")
		return null
	for(var/obj/structure/particle_accelerator/P in range(BOT_PA_RANGE, CB))
		if(P.construction_state < 3)
			bot_log_verbose(src, "find_ready_pa_console: [P] construction_state=[P.construction_state], not complete")
			return null
	var/obj/machinery/the_singularitygen/leftover_singgen = find_singularity_generator_to_remove(TRUE)
	if(leftover_singgen)
		bot_log_verbose(src, "find_ready_pa_console: [leftover_singgen] still needs removing")
		return null
	var/obj/machinery/power/emitter/incomplete_emitter = find_incomplete_tesla_emitter(TRUE)
	if(incomplete_emitter)
		bot_log_verbose(src, "find_ready_pa_console: [incomplete_emitter] still needs activating")
		return null
	var/obj/machinery/field/generator/incomplete_fg = find_incomplete_field_generator(TRUE)
	if(incomplete_fg)
		bot_log_verbose(src, "find_ready_pa_console: [incomplete_fg] still needs activating")
		return null
	// A coil or rod that isn't wrenched down doesn't take an arc, it blows up: 85% of the time, with a bang that takes out the
	// parts round it and the cable to the emitters (/obj/machinery/tesla_act()). Every tesla that ever got loose started like
	// that, and they all got started with a part still loose, because a part somebody had given up on used to count as done.
	var/obj/machinery/loose = find_unanchored_tesla_coil(TRUE) || find_unanchored_grounding_rod(TRUE)
	if(loose && !done_waiting_for_cage(loose))
		bot_log_verbose(src, "find_ready_pa_console: [loose] still needs wrenching down")
		return null
	// Everything is switched on - but is the field being held up? Not until the emitters have been firing for a bit
	// and the ring is well charged (containment_steady(), the end of this file).
	if(!containment_steady())
		bot_log_verbose(src, "find_ready_pa_console: the containment field isn't holding steadily yet - not starting the accelerator")
		return null
	return CB

// The plain gravitational singularity spawner, if one's sitting in the same area as the
// PA/engine room - NOT its /tesla subtype, which is the one we actually want the PA
// feeding. Having both in the beam risks spawning a singularity alongside the tesla
// ball, so this one gets permanently dragged out rather than just moved temporarily.
// Distance-based (tesla_component_anchor(), like the emitter/field generator/coil/rod
// finders), NOT a strict get_area(G) == get_area(engine_room_anchor()) match - this map
// tags the tesla setup's own rooms inconsistently (confirmed via the map source: one
// real corner emitter sits in /area/engine/engineering, another in /area/engine/
// port_engineering, and the plain singularity generator's own room is a THIRD tag
// again) - an exact-area requirement anchored on the PA console's own area never
// matched the generator's room at all, so this returned null on every single check,
// permanently blocking the goal from ever running (confirmed in-game: "couldn't find a
// target for remove_singularity_generator" on every cycle from round start).
// GLOB.bot_removed_singularity_generators (top of this file) is checked here too - NOT just
// distance. find_turf_outside_area() (below), the no-storage fallback destination,
// only walks until it crosses the NEAREST area boundary - often just a few tiles, nowhere
// close to BOT_ENGINE_LOCAL_REACH away. Confirmed in-game as an infinite loop: the bot
// "successfully" nudged the same generator a short hop outside its original room, this
// distance check still found it well within reach on the very next scan, grabbed it
// again, nudged it again, forever - "goal succeeded" repeating with zero real progress.
// Distance alone can never distinguish "genuinely still needs removing" from "was just
// removed to a spot that happens to still be within reach" - once a specific generator
// has actually been dragged out once, it stays excluded for the rest of the round
// regardless of where it ends up, the same permanent-once-handled idea as
// known_tool_sources (bot_items.dm) uses for successful tool sources.
/datum/bot_brain/proc/find_singularity_generator_to_remove(strict = FALSE)
	var/turf/anchor = tesla_component_anchor()
	if(!anchor) //tesla generator gone - see tesla_component_anchor()'s comment
		return null
	// "Secure Storage 2" already holds its own spare singularity generator as
	// pre-placed stock. Skip anything whose own bordering door IS the storage door -
	// genuinely nothing left to do with it. Uses poddoor_bordering_area(), NOT
	// find_poddoor_gating() - the latter deliberately skips a door that's currently open
	// ("already open, nothing to do", correct for ITS job of finding an entry door to
	// open), which meant this check went blind the instant the storage door was left
	// open behind an actual delivery - confirmed in-game: right after dragging the real
	// stray generator in, the bot immediately grabbed the spare too, since the storage
	// door being open at that exact moment made it fail to recognize the spare as
	// already-stored at all.
	var/obj/machinery/door/poddoor/storage_door = find_engine_secure_storage()
	for(var/obj/machinery/the_singularitygen/G as anything in bot_instances_of(/obj/machinery/the_singularitygen))
		if(istype(G, /obj/machinery/the_singularitygen/tesla))
			continue //keep this one - it's what the PA is supposed to feed
		if(G.anchored)
			continue //don't touch the one in storage, we set this one anchored as a hack
		if(G.z != owner.z)
			continue
		if(REF(G) in GLOB.bot_removed_singularity_generators)
			continue
		if(get_dist(anchor, G) > BOT_ENGINE_LOCAL_REACH)
			continue //a combat/armory singularity generator elsewhere isn't this bot's business
		if(!strict && (is_failed_engine_part(G) || taken_by_another(G)))
			continue //a real pursuit already failed reaching this one (on_give_up() below), or another engineer has it in hand
		if(storage_door && poddoor_bordering_area(G) == storage_door)
			continue //already sitting in secure storage - pre-placed stock, not a stray part
		return G
	return null

// Walks straight out from `near` in each cardinal direction, one tile at a time, and
// returns the first tile that's crossed into a different area - NOT just any
// unobstructed tile within a radius (orange(12,...) used to pick from anywhere in a
// 12-tile circle, including tiles only reachable via a completely different, possibly
// unconnected route - confirmed in-game: it picked a "plating" tile in a maintenance
// pocket the pathfinder couldn't find any legitimate route to at all). Walking a single
// contiguous line and stopping the instant something blocks it guarantees the result is
// actually connected to `near` by a straight, walkable corridor.
/datum/bot_brain/proc/find_turf_outside_area(area/avoid_area, atom/near)
	var/turf/start = get_turf(near)
	if(!start)
		return null
	for(var/d in GLOB.cardinals)
		var/turf/T = start
		for(var/i in 1 to 10)
			var/turf/next = get_step(T, d)
			if(!next || next.density || isspaceturf(next))
				break //blocked this direction - try the next cardinal
			var/blocked = FALSE
			for(var/atom/movable/AM in next)
				if(AM.density)
					blocked = TRUE
					break
			if(blocked)
				break
			T = next
			if(get_area(T) != avoid_area)
				return T
	return null

// /obj/machinery/power/emitter/anchored specifically, NOT the plain base type - the
// spare/decommissioned emitters sitting in "Secure Storage" (setup_tesla_engine.dm's
// remove_singularity_generator section has the full story on that room) are plain,
// never-anchored /obj/machinery/power/emitter instances, while every real emitter
// actually wired into this engine is mapped as the /anchored subtype. Scanning the
// broader base type used to make the bot discover that distinction the slow way - walk
// there, fail to path, give up - once per spare, every single time a round starts.
// Filtering by type here means it's never even considered a candidate to begin with.
// Range-gated on distance to the tesla generator (anchor) - keeps combat/armory or
// supermatter-side emitters out of consideration entirely - but PICKED by distance to
// the bot's own current position, not to the anchor. The anchor is a single fixed point,
// so every real emitter near it reads as roughly equally "close" to IT regardless of
// where the bot actually is - the old best-by-anchor-distance comparison then just fell
// back to GLOB.machines' arbitrary creation order among near-ties, confirmed in-game as
// the bot bouncing between far corners of the engine room (bottom-middle, then top-right,
// then back) instead of clearing whatever's nearest to it first like a real engineer
// walking the room would.
/datum/bot_brain/proc/find_incomplete_tesla_emitter(strict = FALSE)
	var/turf/anchor = tesla_component_anchor()
	var/running = !anchor
	if(running)
		anchor = bot_caged_tesla_site() //the generator's gone because the engine's going: keep it going
		// and only an emitter this engineer knows is down: one switched off is seen or heard of, not just known (bot_emitter_trouble())
		if(anchor && !strict && !bot_emitter_trouble(src))
			return null
	if(!anchor) //tesla generator gone - see tesla_component_anchor()'s comment
		return null
	var/turf/bot_turf = get_turf(owner)
	var/obj/machinery/power/emitter/best
	var/best_dist
	for(var/obj/machinery/power/emitter/anchored/E as anything in bot_instances_of(/obj/machinery/power/emitter/anchored))
		if(E.z != owner.z)
			continue
		if(E.active && E.state == 2 && !E.locked) //EMITTER_WELDED
			continue //already fully set up
		if(running && !E.powernet)
			continue //no wire under it: it won't switch on until that's fixed
		if(!strict && (is_failed_engine_part(E) || taken_by_another(E)))
			continue //a real pursuit already failed on this one (on_give_up() below), or another engineer has it in hand
		if(get_dist(anchor, E) > BOT_ENGINE_LOCAL_REACH) //stay near the engine room - a combat/armory emitter elsewhere isn't this bot's business
			continue
		var/dist = get_dist(bot_turf, E)
		if(!best || dist < best_dist)
			best = E
			best_dist = dist
	return best

// F.anchored required, NOT just F.active - the same "Secure Storage" spare-parts
// problem the emitter finder solved via its /anchored SUBTYPE (see that proc's comment)
// applies here too, just with a plain var instead of a subtype: every REAL field
// generator is pre-anchored via its own map override (anchored=1, state=2 - confirmed
// via the map source), while the spares sitting in storage have neither set. Without
// this check, an unanchored spare read as just as "incomplete" as an unanchored real
// one (this finder used to treat "not yet active" as the only signal), and since
// distance alone doesn't separate them either (storage sits well within ordinary reach
// of the tesla generator, unlike the ~50-tile-distant supermatter case), the round got
// stuck retrying spares and never reached the coils/grounding rods behind them in the
// checklist order.
// Picked by distance to the bot's own position, range-gated on distance to the tesla
// generator - see find_incomplete_tesla_emitter()'s comment above for why (same fix,
// same reason: the anchor is fixed, so "closest to the anchor" barely distinguishes
// between coils/rods/generators clustered tightly around it, leaving the pick to fall
// back to arbitrary GLOB.machines order instead of whichever one the bot could clear
// next without crossing the whole room).
/datum/bot_brain/proc/find_incomplete_field_generator(strict = FALSE)
	var/turf/anchor = tesla_component_anchor()
	if(!anchor) //tesla generator gone - see tesla_component_anchor()'s comment
		return null
	var/turf/bot_turf = get_turf(owner)
	var/obj/machinery/field/generator/best
	var/best_dist
	for(var/obj/machinery/field/generator/F as anything in bot_instances_of(/obj/machinery/field/generator))
		if(F.z != owner.z || F.active || !F.anchored)
			continue
		if(!strict && (is_failed_engine_part(F) || taken_by_another(F)))
			continue
		if(get_dist(anchor, F) > BOT_ENGINE_LOCAL_REACH)
			continue
		var/dist = get_dist(bot_turf, F)
		if(!best || dist < best_dist)
			best = F
			best_dist = dist
	return best

/// Whether A is part of the tesla's engine, rather than the other engine on the map.
/proc/bot_near_tesla(atom/A)
	return GLOB.bot_tesla_site && get_dist(GLOB.bot_tesla_site, A) <= BOT_ENGINE_LOCAL_REACH + 8

/// When the accelerator was first held up for a loose part, this round, and whether that's been said on the radio.
GLOBAL_VAR_INIT(bot_cage_wait_began, 0)
GLOBAL_VAR_INIT(bot_cage_wait_over, FALSE)

/// Whether to stop holding the accelerator back for a loose part. A part nobody can reach mustn't cost the station its engine:
/// the SMES lasts about ten minutes past this point, so after five it goes ahead, knowing what it's doing and saying so.
/datum/bot_brain/proc/done_waiting_for_cage(obj/machinery/loose)
	if(!GLOB.bot_cage_wait_began)
		GLOB.bot_cage_wait_began = world.time
		bot_say(owner, ":e Not starting the accelerator yet, [loose] by the tesla isn't wrenched down. [get_area_name(loose, TRUE)].")
		bot_log(src, "holding the accelerator back: [loose] at [bot_coord(get_turf(loose))] is loose")
	if(world.time < GLOB.bot_cage_wait_began + BOT_CAGE_PATIENCE)
		return FALSE
	if(!GLOB.bot_cage_wait_over)
		GLOB.bot_cage_wait_over = TRUE
		bot_say(owner, ":e Can't wait any longer for [loose], we need the engine. Starting it. Stay clear of it.")
		bot_log(src, "starting the accelerator with [loose] still loose: nobody could get to it")
	return TRUE

/// The nearest tesla coil that isn't wrenched down (strict: ignoring who else has it and what has failed).
/datum/bot_brain/proc/find_unanchored_tesla_coil(strict = FALSE)
	var/turf/anchor = tesla_component_anchor()
	if(!anchor) //tesla generator gone - see tesla_component_anchor()'s comment
		return null
	var/turf/bot_turf = get_turf(owner)
	var/obj/machinery/power/tesla_coil/best
	var/best_dist
	for(var/obj/machinery/power/tesla_coil/TC as anything in bot_instances_of(/obj/machinery/power/tesla_coil))
		if(TC.z != owner.z || TC.anchored)
			continue
		if(!strict && (is_failed_engine_part(TC) || taken_by_another(TC)))
			continue
		if(get_dist(anchor, TC) > BOT_ENGINE_LOCAL_REACH)
			continue
		var/dist = get_dist(bot_turf, TC)
		if(!best || dist < best_dist)
			best = TC
			best_dist = dist
	return best

/// The nearest grounding rod that isn't wrenched down (strict as for the coil).
/datum/bot_brain/proc/find_unanchored_grounding_rod(strict = FALSE)
	var/turf/anchor = tesla_component_anchor()
	if(!anchor) //tesla generator gone - see tesla_component_anchor()'s comment
		return null
	var/turf/bot_turf = get_turf(owner)
	var/obj/machinery/power/grounding_rod/best
	var/best_dist
	for(var/obj/machinery/power/grounding_rod/GR as anything in bot_instances_of(/obj/machinery/power/grounding_rod))
		if(GR.z != owner.z || GR.anchored)
			continue
		if(!strict && (is_failed_engine_part(GR) || taken_by_another(GR)))
			continue
		if(get_dist(anchor, GR) > BOT_ENGINE_LOCAL_REACH)
			continue
		var/dist = get_dist(bot_turf, GR)
		if(!best || dist < best_dist)
			best = GR
			best_dist = dist
	return best

// A poddoor's real, player-facing open mechanism is its matching remote control button
// (a SEPARATE /obj/machinery/button/door object elsewhere, sharing the poddoor's `id`) -
// try_to_activate_door() on a poddoor itself is a deliberate no-op (poddoor.dm), and
// crowbar-prying only works when it's already unpowered. Confirmed in-game: a "Secure
// Storage" poddoor blocking the singularity generator's real drop-off point had exactly
// this button sitting in the ordinary corridor right outside it.
/datum/bot_brain/proc/find_matching_door_button(obj/machinery/door/poddoor/P)
	if(!P || !P.id)
		return null
	var/obj/machinery/button/door/best
	var/best_dist
	for(var/obj/machinery/button/door/B as anything in bot_instances_of(/obj/machinery/button/door))
		if(B.z != owner.z || B.id != P.id)
			continue
		var/dist = get_dist(owner, B)
		if(!best || dist < best_dist)
			best = B
			best_dist = dist
	return best

// Whichever nearby poddoor directly borders the SAME area as `target` - i.e. the door
// actually gating access to wherever `target` sits, as opposed to some OTHER unrelated
// poddoor nearby (this map has two distinct "Secure Storage" rooms near the engine:
// one holds the live singularity generator itself, a separate one holds spare parts -
// conflating them is exactly what left an earlier version of this fix unable to even
// reach the generator to grab it, having only ever learned to open the OTHER door).
// Area equality ALONE is not enough here and was confirmed wrong in-game: a
// station-wide area type like /area/engine/port_engineering is one single area
// instance/object shared by every tile tagged with it, however physically far apart -
// it is NOT guaranteed to be one contiguous region. A poddoor 40+ tiles away near a
// completely unrelated room (the brig/execution chamber, as it happened) can border a
// tile that merely shares the SAME area type by coincidence, and get_area(T) ==
// target_area is blind to that. A real gating door has to be physically close to the
// target too - BOT_ENGINE_LOCAL_REACH (the same cap the emitter/field
// generator/coil/rod/singularity-generator finders use) is the same reasonable bound
// for "close enough to plausibly be this room's own entrance."
/datum/bot_brain/proc/find_poddoor_gating(atom/target)
	var/area/target_area = get_area(target)
	if(!target_area)
		return null
	for(var/obj/machinery/door/poddoor/P as anything in bot_instances_of(/obj/machinery/door/poddoor))
		if(P.z != owner.z || !P.density)
			continue //already open - nothing to do
		if(get_dist(target, P) > BOT_ENGINE_LOCAL_REACH)
			continue //same area type, but nowhere near the target physically
		for(var/d in GLOB.cardinals)
			var/turf/T = get_step(P, d)
			if(T && get_area(T) == target_area)
				return P
	return null

// Same area-matching search as find_poddoor_gating() above, but WITHOUT the "already
// open - nothing to do" skip - that skip is correct for find_poddoor_gating()'s own job
// (which door needs opening to reach this, where an open door means nothing to open),
// but wrong for asking a purely structural question ("which room is this atom in") that
// shouldn't change depending on whether the door happens to be open at query time.
// Confirmed as a real bug: find_singularity_generator_to_remove() reused find_poddoor_
// gating() for exactly this purpose, and the instant a delivery left the storage door
// open behind it, the very next check couldn't recognize that door at all - the spare
// generator already sitting in storage stopped reading as "in storage" and got grabbed
// right back up as if it were a second stray part.
/datum/bot_brain/proc/poddoor_bordering_area(atom/target)
	var/area/target_area = get_area(target)
	if(!target_area)
		return null
	for(var/obj/machinery/door/poddoor/P as anything in bot_instances_of(/obj/machinery/door/poddoor))
		if(P.z != owner.z)
			continue
		if(get_dist(target, P) > BOT_ENGINE_LOCAL_REACH)
			continue
		for(var/d in GLOB.cardinals)
			var/turf/T = get_step(P, d)
			if(T && get_area(T) == target_area)
				return P
	return null

// The poddoor-gated "secure storage" alcove near the engine room - the intended
// drop-off for the stray singularity generator (find_singularity_generator_to_remove(),
// above), not a dead end. Player-facing name convention ("Secure Storage") is the only
// signal available here; scoped to double the ordinary engine-part reach since storage
// tends to sit a bit further out from the core PA/emitter/coil cluster than those parts
// themselves.
/datum/bot_brain/proc/find_engine_secure_storage()
	var/turf/anchor = engine_room_anchor()
	var/obj/machinery/door/poddoor/best
	var/best_dist
	for(var/obj/machinery/door/poddoor/P as anything in bot_instances_of(/obj/machinery/door/poddoor))
		if(P.z != owner.z)
			continue
		if(!findtext(P.name, "storage"))
			continue
		var/dist = get_dist(anchor, P)
		if(dist > BOT_ENGINE_LOCAL_REACH * 2)
			continue
		if(!best || dist < best_dist)
			best = P
			best_dist = dist
	return best

// "Singularity" is this map's shared id for the engine room's radiation shutters
// (/obj/machinery/door/poddoor/shutters/preopen - starts OPEN, confirmed via the map
// source) and their control buttons (req_access_txt="11", which the Chief Engineer/
// Station Engineer's own ID already satisfies). Pressing a button toggles based on
// current state (/obj/item/assembly/control/activate(), doorcontrol.dm: openclose =
// M.density), so a single press on an open shutter closes it - no need to check which
// specific direction "closed" is.
/datum/bot_brain/proc/find_open_engine_shutter()
	for(var/obj/machinery/door/poddoor/shutters/S as anything in bot_instances_of(/obj/machinery/door/poddoor/shutters))
		if(S.z != owner.z || S.id != "Singularity" || S.density)
			continue //already closed, or a shutter belonging to some other room entirely
		return S
	return null

// Deliberately NOT "nearest to the tesla generator" - confirmed via the map source that
// one of this room's four "Singularity" shutter buttons sits a single tile from the PA
// console itself (the control booth's buttons line the same narrow corridor the console
// stands in), while the other three sit a further 3-5 tiles out. Picking blind-nearest
// could easily land on that one-tile button, putting the bot right next to the
// accelerator exactly when the shutters seal it in - the opposite of what closing them
// is for. A minimum safety radius from the console specifically (not just "far from the
// tesla generator", which the close button already satisfies) rules that one out in
// favor of a farther candidate.
/datum/bot_brain/proc/find_engine_shutter_button()
	var/turf/anchor = tesla_component_anchor()
	if(!anchor) //tesla generator gone - see tesla_component_anchor()'s comment
		return null
	var/obj/machinery/particle_accelerator/control_box/CB = find_pa_console()
	var/obj/machinery/button/door/best
	var/best_dist
	for(var/obj/machinery/button/door/B as anything in bot_instances_of(/obj/machinery/button/door))
		if(B.z != owner.z || B.id != "Singularity")
			continue
		if(CB && get_dist(CB, B) <= 2)
			continue //too close to the console/accelerator itself - not a safe place to be when the shutters close
		var/dist = get_dist(anchor, B)
		if(dist > BOT_ENGINE_LOCAL_REACH * 2) //same generous margin find_engine_secure_storage() uses - shutter controls sit at the room's exits, not its core
			continue
		if(!best || dist < best_dist)
			best = B
			best_dist = dist
	return best

#undef BOT_ENGINE_REACH
#undef BOT_ENGINE_LOCAL_REACH

/// Whether this level has a tesla engine to set up: a particle accelerator's console or its parts, or the tesla generator itself.
/datum/bot_brain/proc/tesla_engine_here()
	var/z = owner?.z
	for(var/obj/machinery/particle_accelerator/control_box/CB as anything in bot_instances_of(/obj/machinery/particle_accelerator/control_box))
		if(CB.z == z)
			return TRUE
	for(var/obj/machinery/the_singularitygen/G as anything in bot_instances_of(/obj/machinery/the_singularitygen))
		if(G.z == z)
			return TRUE
	return FALSE

/// The tesla's checklist in order: the goal for the first part that has anything to do. TRUE if one was set going.
/datum/bot_brain/proc/try_engineering_round()
	if(!is_engineer_job())
		return FALSE
	// No tesla here (MetaStation's engine is a supermatter): the checklist is a dozen goals that each find nothing, every round, every
	// engineer. 4,000 "couldn't find a target" lines a batch (bm5_before_1: 4,049), the last of them close_engine_shutters.
	if(!tesla_engine_here())
		return FALSE
	// Safety-critical order: clear the stray singularity generator and get every piece
	// of containment (emitters, field generators, coils, grounding rods) physically
	// assembled and running FIRST, and only power on the particle accelerator once
	// nothing else is left to do - find_ready_pa_console() itself re-checks every one
	// of these, so even if this list's order ever drifts, the PA still can't go live
	// early. Powering it first, before containment exists, is exactly how a tesla ball
	// gets loose and wrecks the station.
	//
	// Coils/grounding rods BEFORE field generators specifically (not just "somewhere
	// before the PA") - confirmed in-game: once enough field generators are active, the
	// live containment fields between them can fully box in a coil that hasn't been
	// wrenched down yet, and a field never turns itself back off once formed. The bot
	// correctly refuses to walk through a live field (bot_pathing_permissive.dm) rather
	// than risk the shock, which is the right call - but that means an unwrenched coil
	// sealed inside the field ring becomes permanently unreachable for the rest of the
	// round. Coils/rods have no dependency on field generators being active at all
	// (purely physical, wrench-only work), so there's no reason to risk that ordering -
	// only the field generators themselves genuinely need to go after the emitters
	// (they only ever get power from being shot by one).
	if(assign_goal(new /datum/bot_goal/remove_singularity_generator()))
		return TRUE
	// The SMES units next: nothing below holds a tesla unless the emitters have power to fire with (see the end of this file).
	if(assign_goal(new /datum/bot_goal/configure_smes()))
		return TRUE
	if(assign_goal(new /datum/bot_goal/assemble_pa_part()))
		return TRUE
	// Emitters before the coils and rods. Tried the other way round (wrench everything first, then switch on), with
	// routes kept out of a live emitter's line of fire: over 18 engineer-only shifts three engineers died in the
	// engine room (a beam, a containment field, the tesla itself) against about one in forty this way round, and
	// with the beams avoided but this order kept, half the grounding rods couldn't be reached and the ball got
	// loose. Known hazard, left as it was: an engineer now and then walks through an emitter beam.
	if(assign_goal(new /datum/bot_goal/activate_tesla_emitter()))
		return TRUE
	if(assign_goal(new /datum/bot_goal/wrench_tesla_coil()))
		return TRUE
	if(assign_goal(new /datum/bot_goal/wrench_grounding_rod()))
		return TRUE
	if(assign_goal(new /datum/bot_goal/activate_field_generator()))
		return TRUE
	if(assign_goal(new /datum/bot_goal/activate_particle_accelerator()))
		return TRUE
	// Last step, once the PA is actually live: close the radiation shutters behind
	// itself on the way out, same as a real engineer clearing the room and sealing it
	// - see close_engine_shutters below for the full mechanism.
	return assign_goal(new /datum/bot_goal/close_engine_shutters())

// Same immediate-rechain idea as continue_medical_round() (treat_patient.dm) - finish
// one component, go straight to the next instead of waiting out the normal wander pace.
/datum/bot_brain/proc/continue_engineering_round()
	continue_goal_chain(CALLBACK(src, PROC_REF(try_engineering_round)))

// ============================================================
// Particle accelerator assembly - one part (or the console itself) per trip.
// ============================================================

/datum/bot_goal/assemble_pa_part/resolve_target(datum/bot_brain/bot)
	target = bot.find_incomplete_pa_target()

/datum/bot_goal/assemble_pa_part/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/assemble_pa())

/datum/bot_goal/assemble_pa_part/on_success(datum/bot_brain/bot)
	bot.continue_engineering_round()

/datum/bot_strategy/assemble_pa/New()
	. = ..()
	steps = list(new /datum/bot_step/ensure_pa_tools(), new /datum/bot_step/move_to(), new /datum/bot_step/complete_pa_part())

/datum/bot_strategy/assemble_pa/is_feasible(datum/bot_brain/bot)
	return TRUE

// Wrench, screwdriver, and a cable coil are ALL needed to fully assemble a PA part
// (see complete_pa_part below) - fetched once up front, same "check the toolbelt before
// setting off" idea as ensure_tools (acquire_captains_id.dm). Cable coil isn't in
// GLOB.bot_tool_items (it's consumable, not a tool), so pickup_tool_from_target's
// is_tool_or_toolbox() filter would silently skip it if fetched via acquire_tool against
// a closet/toolbox target - acquire_item_type is used for it instead, which grabs the
// exact target item with no such filtering.
/datum/bot_step/ensure_pa_tools/execute(datum/bot_brain/bot)
	// can_eventually_provide_tool() (bot_items.dm), NOT find_carried_tool() directly -
	// wrench/power and screwdriver/power are the SAME physical "hand drill" tool (see
	// that proc's comment), so the bot can never carry both forms at once. Requiring
	// both PRESENT here would be checking for something impossible whenever the CE's
	// actual starting tool is one of the transforming pairs. complete_pa_part()
	// transforms it into whichever specific form each step needs, right when it needs it.
	if(!bot.can_eventually_provide_tool(/obj/item/wrench))
		if(bot.suspend_goal_for(new /datum/bot_goal/acquire_tool(/obj/item/wrench)))
			return GOAL_STEP_PENDING
		return GOAL_STEP_FAIL
	if(!bot.can_eventually_provide_tool(/obj/item/screwdriver))
		if(bot.suspend_goal_for(new /datum/bot_goal/acquire_tool(/obj/item/screwdriver)))
			return GOAL_STEP_PENDING
		return GOAL_STEP_FAIL
	var/obj/item/stack/cable_coil/CC = bot.find_carried_tool(/obj/item/stack/cable_coil)
	if(!CC || CC.get_amount() < 1)
		var/datum/bot_goal/acquire_item_type/coil_goal = new()
		coil_goal.item_type = /obj/item/stack/cable_coil
		if(bot.suspend_goal_for(coil_goal))
			return GOAL_STEP_PENDING
		return GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

// Target is either the control_box or a plain /obj/structure/particle_accelerator
// part - two unrelated type trees that each declare construction_state/anchored
// independently rather than sharing a common typed ancestor for them, so this branches
// on istype() and works with a real typed local in each arm (rather than fighting DM's
// static type inference on a shared untyped var, which infers /atom - and neither
// construction_state nor update_icon() exist on plain /atom - regardless of how the
// var's declared).
//
// Does exactly ONE real construction_state transition per call via use_item_on(), which
// routes through the genuine attackby() (melee_attack_chain(), bot_items.dm) instead of
// setting construction_state/anchored directly - a bot used to jump straight to
// construction_state 3, skipping the wrench->wire->screwdriver sequence a real engineer
// does (and never actually touching the tools at all, an obvious "cheese" watching it
// happen). on_success() (below) requeues continue_engineering_round(), which re-resolves
// the SAME target (still < PA_CONSTRUCTION_COMPLETE) and runs this step again for the
// next transition - three consecutive calls in place, same as three consecutive real
// clicks, no extra travel needed since the bot's already standing there.
/datum/bot_step/complete_pa_part/execute(datum/bot_brain/bot)
	var/atom/target = bot.current_goal?.target
	if(!target || QDELETED(target))
		return GOAL_STEP_FAIL
	if(!istype(target, /obj/machinery/particle_accelerator/control_box) && !istype(target, /obj/structure/particle_accelerator))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(target))
		return GOAL_STEP_FAIL
	var/before_state = target:construction_state
	var/obj/item/tool
	switch(before_state)
		if(0) //PA_CONSTRUCTION_UNSECURED
			tool = bot.find_or_transform_tool(/obj/item/wrench)
		if(1) //PA_CONSTRUCTION_UNWIRED
			tool = bot.find_carried_tool(/obj/item/stack/cable_coil)
		if(2) //PA_CONSTRUCTION_PANEL_OPEN
			tool = bot.find_or_transform_tool(/obj/item/screwdriver)
		else
			return GOAL_STEP_FAIL //already PA_CONSTRUCTION_COMPLETE, or an unrecognized state
	if(!tool)
		return GOAL_STEP_FAIL //ensure_pa_tools should have prevented this, but don't cheese it if it somehow didn't
	bot.use_item_on(tool, target)
	// Checking the real post-call state, not trusting a return value - same pattern as
	// grab_patient/grab_singgen (treat_patient.dm/this file) for procs with no reliable
	// success signal of their own. attackby() silently no-ops (did_something stays
	// FALSE) for reasons use_item_on() can't see from the outside - isinspace() blocking
	// the wrench step, or a cable coil with 0 length left after use(1).
	if(target:construction_state == before_state)
		return GOAL_STEP_FAIL
	bot_log(bot, "worked on [target] (construction_state [before_state] -> [target:construction_state])")
	return GOAL_STEP_SUCCESS

// ============================================================
// Powering on the assembled PA.
// ============================================================

/datum/bot_goal/activate_particle_accelerator/resolve_target(datum/bot_brain/bot)
	target = bot.find_ready_pa_console()

/datum/bot_goal/activate_particle_accelerator/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/power_up_pa())

/datum/bot_goal/activate_particle_accelerator/on_success(datum/bot_brain/bot)
	bot.continue_engineering_round()

/datum/bot_strategy/power_up_pa/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/power_up_pa())

/datum/bot_strategy/power_up_pa/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_step/power_up_pa/execute(datum/bot_brain/bot)
	var/obj/machinery/particle_accelerator/control_box/CB = bot.current_goal?.target
	if(!CB || QDELETED(CB))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(CB))
		return GOAL_STEP_FAIL
	if(!CB.part_scan()) //re-validates every part's exact position/facing itself - the real assembly check, not duplicated here
		bot_log_verbose(bot, "power_up_pa: part_scan() failed on [CB] - a part must be missing, misaligned, or facing the wrong way")
		return GOAL_STEP_FAIL
	CB.strength = CB.strength_upper_limit
	CB.strength_change()
	if(!CB.active)
		CB.toggle_power()
	CB.update_icon()
	bot_log(bot, "powered on the particle accelerator at strength [CB.strength]")
	return GOAL_STEP_SUCCESS

// ============================================================
// Tesla emitters - anchor, weld, join the powernet, unlock, and switch on.
// ============================================================

/datum/bot_goal/activate_tesla_emitter/resolve_target(datum/bot_brain/bot)
	target = bot.find_incomplete_tesla_emitter()

/datum/bot_goal/activate_tesla_emitter/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/activate_emitter/S = new
	S.steps = bot.emitter_approach_steps(target, lawful) + new /datum/bot_step/activate_emitter()
	return list(S)

/datum/bot_goal/activate_tesla_emitter/on_success(datum/bot_brain/bot)
	bot.continue_engineering_round()

// A pursuit that genuinely fails (not just "no target found") means this exact emitter
// is unreachable regardless of gear/tools - see is_failed_engine_part()'s comment
// (bot_goals.dm) for the real case this fixes: a "Secure Storage" alcove of spare,
// never-wired emitters behind a sealed door, indistinguishable from the real ones by
// find_incomplete_tesla_emitter()'s plain GLOB.machines scan. Without this, the round
// picked the exact same doomed emitter every single retry, forever, and never reached
// field generators/coils/rods behind it in the checklist.
/datum/bot_goal/activate_tesla_emitter/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.failed_engine_parts, target, world.time + BOT_ENGINE_PART_REST)

/datum/bot_strategy/activate_emitter/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/stand_clear_of_emitter(), new /datum/bot_step/activate_emitter())

/// The longest walk, in steps, from the muzzle round to the side of an emitter before it's switched on: a step or two aside, not a lap of the room.
#define BOT_EMITTER_SIDESTEP_MAX 6
/// How far along an emitter's line of fire emitter_line_occupied() looks for somebody.
#define BOT_EMITTER_LINE_LOOK 24

/// Off the tile in front of it before it's switched on: an emitter fires straight out of its muzzle into whoever is
/// there. A Chief Engineer switched one on from that tile, took four beams walking away and died of them.
/// Only to a side the bot can walk to: on Meta the third supermatter emitter's far side is only reachable across the other two
/// emitters' beams. An engineer already at its muzzle set off for that side, found no way, and gave the emitter up with its hand a
/// tile from the switch; the beams then shut the muzzle off too and three engineers retried it every couple of minutes for the rest
/// of the shift (bm5_ev1 run10, Sage Whitlock, Marlow Singh, Drew Halvorsen). With no side to go to it switches it on from the muzzle,
/// if there's a tile off the line of fire to step to the moment it's on (try_step_out_of_beam(), bot_hazards.dm: an emitter fires on
/// its next process, and a bot that has to walk away along the beam takes the burst, as a Chief Engineer did and died). With neither,
/// the emitter is left.
/datum/bot_step/stand_clear_of_emitter/execute(datum/bot_brain/bot)
	var/obj/machinery/power/emitter/E = bot.current_goal?.target
	if(!E || QDELETED(E))
		return GOAL_STEP_FAIL
	var/turf/muzzle = get_step(E, E.dir)
	if(get_turf(bot.owner) != muzzle)
		return GOAL_STEP_SUCCESS
	var/turf/side = bot.emitter_side_to_stand(E, muzzle, bot.current_goal?.lawful, BOT_EMITTER_SIDESTEP_MAX)
	if(side)
		bot.pursue(side, "goal", force = TRUE)
		return GOAL_STEP_PENDING
	if(!bot.muzzle_has_a_way_off(E, muzzle))
		bot_log(bot, "[E]'s muzzle has no way off it but along the beam - leaving it")
		return GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/// Whether a tile beside the muzzle is free to step to out of the line of fire: open, clear, not on the beam's axis and not under another
/// emitter's beam.
/datum/bot_brain/proc/muzzle_has_a_way_off(obj/machinery/power/emitter/E, turf/muzzle)
	for(var/direction in GLOB.cardinals)
		if(direction == E.dir || direction == turn(E.dir, 180))
			continue
		var/turf/open/off = get_step(muzzle, direction)
		if(istype(off) && !isspaceturf(off) && !is_blocked_turf(off, TRUE) && !GLOB.bot_hazard_turfs[off] && !bot_turf_is_deadly(off))
			return TRUE
	return FALSE

/// The tile beside the emitter or behind it (anywhere but its muzzle, where its beam goes first) that's the shortest walk from where this bot
/// stands, off the lines of fire up now. Null if there is none, or none within `max_steps` (0: any distance). `lawful`: whether the walk keeps to
/// the everyday rules (to be kept off live beams, as the goal's own route will be: a goal's get_strategies() runs before it's the current goal).
/datum/bot_brain/proc/emitter_side_to_stand(obj/machinery/power/emitter/E, turf/muzzle, lawful, max_steps = 0)
	var/obj/item/card/id/id_card = owner.get_idcard(TRUE)
	var/best_steps
	begin_reach_scope() //the routes to each side share one flood (bot_path_to(), bot_pathing_permissive.dm)
	for(var/turf/open/beside in get_adjacent_open_turfs(E))
		if(beside == muzzle || is_blocked_turf(beside, TRUE) || GLOB.bot_hazard_turfs[beside])
			continue
		var/steps = 0
		if(beside != get_turf(owner))
			pathing_no_tailgating = lawful && !is_shut_in() //the rules the walk itself will follow (try_path_to_no_climb())
			var/list/path = bot_path_to(beside, /turf/proc/Distance_cardinal, /turf/proc/bot_reachable_strict, id_card, !can_path_through_space())
			pathing_no_tailgating = FALSE
			steps = length(path)
			if(!steps || (max_steps && steps > max_steps))
				continue
		if(isnull(best_steps) || steps < best_steps)
			best_steps = steps
			. = beside
	end_reach_scope()

/// Whether anybody's stood in an emitter's line of fire, the straight run out from its muzzle to the first thing that would stop the beam
/// (as bot_mark_beam() follows it, bot_hazards.dm): the first shots of one switched on go there. The supermatter's emitters are lit one by one
/// by whoever's free, and that one isn't next while there's somebody in front of it, in the room or passing through.
/proc/emitter_line_occupied(obj/machinery/power/emitter/E)
	var/turf/T = get_turf(E)
	for(var/i in 1 to BOT_EMITTER_LINE_LOOK)
		T = get_step(T, E.dir)
		if(!T || T.density)
			return FALSE
		for(var/mob/living/L in T)
			if(L.stat != DEAD)
				return TRUE
		for(var/obj/O in T)
			if(O.density)
				return FALSE
	return FALSE

/// How it goes to an emitter to switch it on or off: to the tile beside it or behind it that it can walk to (emitter_side_to_stand()), not to
/// the nearest tile of the lot, which is the muzzle on the side it comes from. On Meta the engineers went in to the third emitter's muzzle with
/// the other two already firing, and the two beams shut it in (bm5_ev1 run10); behind it is outside the room's beams. Then off the muzzle if it
/// ends up on it.
/datum/bot_brain/proc/emitter_approach_steps(obj/machinery/power/emitter/E, lawful)
	var/datum/bot_step/move_to/walk = new
	walk.step_target = emitter_side_to_stand(E, get_step(E, E.dir), lawful) //null: the nearest tile, as before
	return list(walk, new /datum/bot_step/stand_clear_of_emitter())

/datum/bot_strategy/activate_emitter/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_step/activate_emitter/execute(datum/bot_brain/bot)
	var/obj/machinery/power/emitter/E = bot.current_goal?.target
	if(!E || QDELETED(E))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(E))
		return GOAL_STEP_FAIL
	bot.human_pause(E) //a look at it, and the switch: not in the tick it got there (sm_work() does the same for the supermatter's)
	if(QDELETED(E) || !bot.owner.Adjacent(E))
		return GOAL_STEP_FAIL
	bot.telemetry_ui_action(E, "switch on")
	E.anchored = TRUE
	E.state = 2 //EMITTER_WELDED
	E.connect_to_network()
	E.locked = FALSE
	bot.switch_emitter(E, TRUE) //bot_hazards.dm: as a player's click, logged with their name
	bot_refresh_hazards() //bot_hazards.dm: its line of fire is out of bounds from now, not from the next redraw
	bot.watch_emitter_fire()
	bot_log(bot, "activated [E]")
	return GOAL_STEP_SUCCESS

// ============================================================
// Containment field generators - weld, anchor, and turn on. These aren't wired to a
// powernet at all (field_generator.dm has no connect_to_network() call anywhere) - they
// only ever get power from being shot (bullet_act()), so their charge is set directly
// here to the real max (field_generator_max_power == 250) rather than leaving them to
// start at the mapped default and immediately stall out with nothing feeding them.
// ============================================================

/datum/bot_goal/activate_field_generator/resolve_target(datum/bot_brain/bot)
	target = bot.find_incomplete_field_generator()

/datum/bot_goal/activate_field_generator/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/activate_field_gen/plain = new
	var/turf/outside = bot.outer_side_of(target)
	if(!outside)
		return list(plain)
	var/datum/bot_strategy/activate_field_gen/from_outside = new
	var/datum/bot_step/move_to/walk = from_outside.steps[1]
	walk.step_target = outside
	return list(from_outside, plain)

/// The tile beside A furthest from the tesla generator. The fields are about to close round the engine, and an engineer who switched
/// the generators on from the inside of the ring stood in the vacuum in there until its tank ran out: 2 shifts in 5.
/datum/bot_brain/proc/outer_side_of(atom/A)
	var/turf/center = tesla_component_anchor()
	if(!center)
		return null
	var/turf/best
	var/best_dist = get_dist_euclidian(center, A)
	for(var/turf/open/T in orange(1, A))
		if(isspaceturf(T) || is_blocked_turf(T, TRUE))
			continue
		var/dist = get_dist_euclidian(center, T)
		if(dist > best_dist)
			best = T
			best_dist = dist
	return best

/datum/bot_goal/activate_field_generator/on_success(datum/bot_brain/bot)
	bot.continue_engineering_round()

// See activate_tesla_emitter/on_give_up() above - same fix, same reason.
/datum/bot_goal/activate_field_generator/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.failed_engine_parts, target, world.time + BOT_ENGINE_PART_REST)

/datum/bot_strategy/activate_field_gen/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/activate_field_generator())

/datum/bot_strategy/activate_field_gen/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_step/activate_field_generator/execute(datum/bot_brain/bot)
	var/obj/machinery/field/generator/F = bot.current_goal?.target
	if(!F || QDELETED(F))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(F))
		return GOAL_STEP_FAIL
	F.anchored = TRUE
	F.state = 2 //FG_WELDED
	F.power = 250 //field_generator_max_power
	F.turn_on() //async (spawn/sleep chain) - fields form ~1.5s later against whichever neighbors are ALSO already active by then, same as a real multi-generator startup
	bot_log(bot, "activated [F]")
	return GOAL_STEP_SUCCESS

// ensure_wrench (defined once, in treat_patient.dm) is pair-aware - the hand drill in
// either mode satisfies it, and each wrench_* step below transforms it at point of use
// via find_or_transform_tool().

// ============================================================
// Tesla coils - wrench down, which alone joins the powernet here (no separate weld
// step, unlike the emitter/field generator - confirmed in coil.dm, wrenching calls
// connect_to_network() directly).
// ============================================================

/datum/bot_goal/wrench_tesla_coil/resolve_target(datum/bot_brain/bot)
	target = bot.find_unanchored_tesla_coil()

/datum/bot_goal/wrench_tesla_coil/get_strategies(datum/bot_brain/bot)
	var/turf/spot = bot.floor_to_drag_onto(target)
	return list(spot ? new /datum/bot_strategy/drag_then_wrench(target, spot, new /datum/bot_step/wrench_tesla_coil()) : new /datum/bot_strategy/wrench_coil())

/datum/bot_goal/wrench_tesla_coil/on_success(datum/bot_brain/bot)
	bot.continue_engineering_round()

// See activate_tesla_emitter/on_give_up() (above) - same fix, same reason.
/datum/bot_goal/wrench_tesla_coil/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.failed_engine_parts, target, world.time + BOT_ENGINE_PART_REST)

/// A part that isn't on a floor, and the tile of floor beside it to get it onto, or null if it's fine where it is. A wrench won't
/// secure anything to lattice ("needs to be on the floor to be secured!"), and these get shoved off the plating: every wrench on
/// a rod that had ended up out there failed, for as long as anybody kept trying, and that's what left the tesla with a loose one.
/datum/bot_brain/proc/floor_to_drag_onto(obj/machinery/part)
	var/turf/here = get_turf(part)
	if(!here || isfloorturf(here))
		return null
	for(var/d in GLOB.alldirs)
		var/turf/T = get_step(here, d)
		if(isfloorturf(T) && !is_blocked_turf(T, TRUE))
			return T
	return null

/// Over to the floor beside it, take hold of it, and walk off that tile: it comes after, on to the floor. Then the usual wrench.
/datum/bot_strategy/drag_then_wrench/New(obj/machinery/part, turf/spot, datum/bot_step/wrench)
	. = ..()
	var/datum/bot_step/move_to/walk = new
	walk.step_target = spot
	steps = list(new /datum/bot_step/ensure_wrench(), walk, new /datum/bot_step/paced/drag_onto_floor(part, spot), wrench)

/datum/bot_strategy/drag_then_wrench/is_feasible(datum/bot_brain/bot)
	return TRUE

/// Taking hold of a part that's slipped off the plating and walking off the tile so that it comes on to the floor.
/datum/bot_step/paced/drag_onto_floor
	max_clicks = 6
	var/obj/machinery/part
	/// The floor tile it's to come to rest on.
	var/turf/spot

/datum/bot_step/paced/drag_onto_floor/New(obj/machinery/P, turf/S)
	. = ..()
	part = P
	spot = S

/datum/bot_step/paced/drag_onto_floor/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(part) || isfloorturf(get_turf(part)) || H.incapacitated())
		return FALSE
	if(H.pulling != part)
		if(!H.Adjacent(part))
			return FALSE
		bot.human_pause(part)
		if(QDELETED(part) || !H.Adjacent(part))
			return FALSE
		H.face_atom(part)
		bot.telemetry_event("pull", list("target" = "[part]"))
		H.start_pulling(part)
		wait_for = 4
		return H.pulling == part
	for(var/turf/open/T in get_adjacent_open_turfs(spot))
		if(T != get_turf(part) && isfloorturf(T) && !is_blocked_turf(T, TRUE))
			step_to(H, T)
			wait_for = 6
			return TRUE
	return FALSE

/datum/bot_step/paced/drag_onto_floor/finish(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(QDELETED(part) || !isfloorturf(get_turf(part)))
		return GOAL_STEP_FAIL
	bot_log(bot, "dragged [part] back onto the floor")
	return GOAL_STEP_SUCCESS

/datum/bot_strategy/wrench_coil/New()
	. = ..()
	steps = list(new /datum/bot_step/ensure_wrench(), new /datum/bot_step/move_to(), new /datum/bot_step/wrench_tesla_coil())

/datum/bot_strategy/wrench_coil/is_feasible(datum/bot_brain/bot)
	return TRUE

// Real wrench click via use_item_on() -> the actual attackby()/default_unfasten_wrench()
// (coil.dm) - same fix as complete_pa_part()'s (setup_tesla_engine.dm, above): this used
// to jump straight to anchored=TRUE/icon_state without ever touching a wrench, the same
// kind of cheese already fixed for PA assembly. default_unfasten_wrench() sets the exact
// same icon_state and calls connect_to_network() itself, so this isn't a shortcut -
// wrenching is genuinely the only step a coil needs (confirmed in coil.dm: no separate
// weld step, unlike the emitter/field generator).
/datum/bot_step/wrench_tesla_coil/execute(datum/bot_brain/bot)
	var/obj/machinery/power/tesla_coil/TC = bot.current_goal?.target
	if(!TC || QDELETED(TC))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(TC))
		return GOAL_STEP_FAIL
	var/obj/item/wrench = bot.find_or_transform_tool(/obj/item/wrench)
	if(!wrench)
		return GOAL_STEP_FAIL //ensure_wrench should have prevented this, but don't cheese it if it somehow didn't
	var/before_anchored = TC.anchored
	bot.use_item_on(wrench, TC)
	// Checking the real post-call state, not trusting a return value - same pattern as
	// complete_pa_part()/grab_patient/grab_singgen.
	if(TC.anchored == before_anchored)
		return GOAL_STEP_FAIL
	bot_log(bot, "wrenched down [TC]")
	return GOAL_STEP_SUCCESS

// ============================================================
// Grounding rods - wrench down only. Purely passive damage/redirect targets, they
// never join a powernet (no connect_to_network() call anywhere in coil.dm for this type).
// ============================================================

/datum/bot_goal/wrench_grounding_rod/resolve_target(datum/bot_brain/bot)
	target = bot.find_unanchored_grounding_rod()

/datum/bot_goal/wrench_grounding_rod/get_strategies(datum/bot_brain/bot)
	var/turf/spot = bot.floor_to_drag_onto(target)
	return list(spot ? new /datum/bot_strategy/drag_then_wrench(target, spot, new /datum/bot_step/wrench_grounding_rod()) : new /datum/bot_strategy/wrench_rod())

/datum/bot_goal/wrench_grounding_rod/on_success(datum/bot_brain/bot)
	bot.continue_engineering_round()

// See activate_tesla_emitter/on_give_up() (above) - same fix, same reason.
/datum/bot_goal/wrench_grounding_rod/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.failed_engine_parts, target, world.time + BOT_ENGINE_PART_REST)

/datum/bot_strategy/wrench_rod/New()
	. = ..()
	steps = list(new /datum/bot_step/ensure_wrench(), new /datum/bot_step/move_to(), new /datum/bot_step/wrench_grounding_rod())

/datum/bot_strategy/wrench_rod/is_feasible(datum/bot_brain/bot)
	return TRUE

// Real wrench click via use_item_on() - see wrench_tesla_coil/execute()'s comment above,
// same fix, same reason.
/datum/bot_step/wrench_grounding_rod/execute(datum/bot_brain/bot)
	var/obj/machinery/power/grounding_rod/GR = bot.current_goal?.target
	if(!GR || QDELETED(GR))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(GR))
		return GOAL_STEP_FAIL
	var/obj/item/wrench = bot.find_or_transform_tool(/obj/item/wrench)
	if(!wrench)
		return GOAL_STEP_FAIL //ensure_wrench should have prevented this, but don't cheese it if it somehow didn't
	var/before_anchored = GR.anchored
	bot.use_item_on(wrench, GR)
	if(GR.anchored == before_anchored)
		return GOAL_STEP_FAIL
	bot_log(bot, "wrenched down [GR]")
	return GOAL_STEP_SUCCESS

// ============================================================
// Remove the stray gravitational singularity generator from the engine room - keeping
// both it and the tesla variant in the same beam path risks spawning a singularity
// alongside the tesla ball. Dragged out permanently (start_pulling(), same mechanic as
// escorting a patient to a sleeper - see treat_patient.dm), not just nudged aside.
// ============================================================

/// The goal: the stray singularity generator dragged out of the engine room, to Secure Storage if that can be opened.
/datum/bot_goal/remove_singularity_generator
	exclusive = TRUE
	/// Where it's left, when there's no storage to put it in.
	var/turf/destination
	// Two DISTINCT poddoor-gated rooms exist near this engine, confirmed via the map's
	// own key legend - "Secure Storage" (id-matched button/door pair) holds the LIVE
	// singularity generator itself, "Secure Storage 2" (a separate id-matched pair)
	// holds spare/decommissioned parts and is where the removed generator gets dragged
	// to. Conflating them (an earlier version of this fix only ever opened the second
	// one) is exactly what left the bot unable to even reach the generator to grab it -
	// find_poddoor_gating(G) below finds whichever door actually borders the
	// GENERATOR's own room, independent of name, while find_engine_secure_storage()
	// finds the (different) drop-off room by name.
	var/obj/machinery/door/poddoor/entry_door
	/// The button that opens the generator's own room.
	var/obj/machinery/button/door/entry_button
	// The drop-off point and its matching button, if either exists near this engine room
	// - see find_engine_secure_storage()/find_matching_door_button() above. Both null
	// falls back to the old "just drag it clear of the engine room" behavior via plain
	// `destination`.
	var/obj/machinery/door/poddoor/storage_door
	/// The button that opens the storage it's taken to.
	var/obj/machinery/button/door/storage_button

/datum/bot_goal/remove_singularity_generator/resolve_target(datum/bot_brain/bot)
	var/obj/machinery/the_singularitygen/G = bot.find_singularity_generator_to_remove()
	if(!G)
		return

	entry_door = bot.find_poddoor_gating(G)
	entry_button = entry_door ? bot.find_matching_door_button(entry_door) : null
	if(entry_door && !entry_button)
		return //sealed in with no way to open it at all - nothing this goal can do

	storage_door = bot.find_engine_secure_storage()
	if(storage_door == entry_door)
		storage_door = null //don't drag it right back into the room it just came out of
	storage_button = storage_door ? bot.find_matching_door_button(storage_door) : null
	if(!storage_door || !storage_button)
		// No (other) secure storage found nearby, or nothing to open it with - fall back
		// to the original behavior (drag it clear of the engine room) rather than
		// failing the whole goal outright. The exact drop-off spot matters far less than
		// getting the singularity generator out of the particle accelerator's beam.
		storage_door = null
		storage_button = null
		var/area/engine_area = get_area(G)
		destination = bot.find_turf_outside_area(engine_area, G)
		if(!destination)
			return //nothing usable at all - let assign_goal() report "no target" honestly

	target = G

/datum/bot_goal/remove_singularity_generator/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/remove_singgen(entry_door, entry_button, storage_door, storage_button, destination))

/datum/bot_goal/remove_singularity_generator/on_success(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(target)
		GLOB.bot_removed_singularity_generators |= REF(target) // by REF(): one blown up was held here, a hard delete
	bot.continue_engineering_round()

// This goal has only ever ONE possible target (unlike the emitter/coil/rod finders,
// which pick from several candidates) - without this, an unreachable singularity
// generator was retried by try_engineering_round() EVERY single cycle forever (it's
// tried first, ahead of everything else in the checklist), with no cooldown or
// blacklist to ever let the round move past it - confirmed in-game: 7 identical
// failures to the same turf inside 90 seconds, blocking PA assembly/emitters entirely.
/datum/bot_goal/remove_singularity_generator/on_give_up(datum/bot_brain/bot)
	bot.owner.stop_pulling()
	if(target)
		LAZYSET(bot.failed_engine_parts, target, world.time + BOT_ENGINE_PART_REST)

/// The route: the doors opened and the generator taken, in as many phases as the doors need.
/datum/bot_strategy/remove_singgen
	var/obj/machinery/door/poddoor/entry_door
	var/obj/machinery/door/poddoor/storage_door
	/// Where it's left, when there's no storage.
	var/turf/destination

// Builds up to 4 phases, each only included if actually needed:
// 1. (entry_door set) unlock the way IN to the generator's own room
// 2. always: walk to the generator, grab it
// 3. (storage_door set) unlock the way IN to the drop-off room
// 4. deliver it - either a precomputed plain turf (destination set, the no-storage
//    fallback), or a lazily-computed one inside storage (move_to_storage, only once
//    storage_door is confirmed open - see that step's own comment for why it can't be
//    precomputed the same way).
/datum/bot_strategy/remove_singgen/New(obj/machinery/door/poddoor/entry_P, obj/machinery/button/door/entry_B, obj/machinery/door/poddoor/storage_P, obj/machinery/button/door/storage_B, turf/T)
	. = ..()
	entry_door = entry_P
	storage_door = storage_P
	destination = T
	steps = list()
	// .density, not just "was a door/button found" - the button TOGGLES rather than
	// only ever opening (doorcontrol.dm's activate(): openclose = M.density), so
	// pressing an ALREADY-open door's button CLOSES it instead. Confirmed as the actual
	// cause of a real failure: a second singularity generator's storage_door was the
	// exact same "Secure Storage 2" door a PREVIOUS delivery had already propped open -
	// pressing it again right before move_to_storage() shut it in the bot's own path,
	// which then correctly (if confusingly) reported the door closed and failed.
	if(entry_P && entry_B && entry_P.density)
		var/datum/bot_step/move_to/to_entry_button = new()
		to_entry_button.step_target = entry_B
		var/datum/bot_step/press_door_button/press_entry = new()
		press_entry.step_target = entry_B
		press_entry.for_door = entry_P
		steps += list(to_entry_button, press_entry)
	steps += list(new /datum/bot_step/move_to(), new /datum/bot_step/grab_singgen()) //default target = goal.target (the generator)
	if(storage_P && storage_B && storage_P.density)
		var/datum/bot_step/move_to/to_storage_button = new()
		to_storage_button.step_target = storage_B
		var/datum/bot_step/press_door_button/press_storage = new()
		press_storage.step_target = storage_B
		press_storage.for_door = storage_P
		steps += list(to_storage_button, press_storage, new /datum/bot_step/move_to_storage(storage_P))
	else if(storage_P)
		steps += list(new /datum/bot_step/move_to_storage(storage_P)) //already open - no need to press anything, just walk in
	else
		var/datum/bot_step/move_to/to_dest = new()
		to_dest.step_target = T
		steps += list(to_dest)
	steps += list(new /datum/bot_step/release_singgen())

/datum/bot_strategy/remove_singgen/is_feasible(datum/bot_brain/bot)
	if(storage_door)
		return TRUE //move_to_storage computes its own destination once the door's open
	return destination && !QDELETED(destination)

/datum/bot_step/grab_singgen/execute(datum/bot_brain/bot)
	var/obj/machinery/the_singularitygen/G = bot.current_goal?.target
	if(!G || QDELETED(G))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(G))
		return GOAL_STEP_FAIL
	if(bot.owner.pulling == G)
		return GOAL_STEP_SUCCESS
	bot.owner.start_pulling(G)
	// /mob/living/start_pulling() (living.dm) has no explicit "return TRUE" on success -
	// same gotcha fixed in grab_patient (treat_patient.dm); check the real post-call
	// state instead of trusting the return value.
	return (bot.owner.pulling == G) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/datum/bot_step/release_singgen/execute(datum/bot_brain/bot)
	var/obj/machinery/the_singularitygen/G = bot.current_goal?.target
	if(!G || QDELETED(G))
		return GOAL_STEP_FAIL
	bot.owner.stop_pulling()
	bot_log(bot, "moved [G] out of the engine room, clear of the particle accelerator's beam - left it @ [bot_coord(get_turf(G))]")
	return GOAL_STEP_SUCCESS

// ============================================================
// Same idea as remove_singgen above, but the drop-off is behind a poddoor - press its
// matching remote button first (press_door_button), then compute the actual destination
// turf INSIDE storage only once the door is confirmed open (move_to_storage) rather than
// upfront, since find_turf_outside_area()'s walk-line is itself blocked by the poddoor's
// own density right up until then.
// ============================================================

/// Pressing a door's button to open it (and not when the door's open already: the button toggles).
/datum/bot_step/press_door_button
	var/atom/step_target
	/// The door this press is meant to open, where that's known. The button toggles, and the plan was made when the
	/// bot set off: if somebody (another engineer, on the other generator) has opened the door since, pressing
	/// would shut it - on the bot's own way in, or behind it once it's inside.
	var/obj/machinery/door/for_door

/datum/bot_step/press_door_button/execute(datum/bot_brain/bot)
	var/atom/T = step_target || bot.current_goal?.target
	if(!T || QDELETED(T))
		return GOAL_STEP_FAIL
	if(for_door && !QDELETED(for_door) && (!for_door.density || for_door.operating))
		bot_log(bot, "[for_door] is open already - leaving [T] alone")
		return GOAL_STEP_SUCCESS
	if(!bot.owner.Adjacent(T))
		return GOAL_STEP_FAIL
	bot.use_atom(T)
	bot_log(bot, "pressed [T]")
	return GOAL_STEP_SUCCESS

/// Once the storage door's open: walk to the far side of it and drop the generator in.
/datum/bot_step/move_to_storage
	var/obj/machinery/door/poddoor/door

/datum/bot_step/move_to_storage/New(obj/machinery/door/poddoor/P)
	. = ..()
	door = P

/datum/bot_step/move_to_storage/execute(datum/bot_brain/bot)
	if(!door || QDELETED(door))
		return GOAL_STEP_FAIL
	// The button press (previous step) opens the door asynchronously (INVOKE_ASYNC,
	// doorcontrol.dm) - it doesn't block until the open animation actually finishes, so
	// density can still read TRUE for a moment right after pressing. A short wait here
	// (well under the animation itself) avoids reading that transient state as failure.
	sleep(10)
	if(door.density)
		return GOAL_STEP_FAIL
	// NOT find_turf_outside_area() (used by the no-storage fallback) - that walks until
	// the AREA changes, but this map's storage interior shares the exact same area as
	// the corridor right outside its own door (confirmed via the map source: "Secure
	// Storage 2"'s tiles are /area/engine/port_engineering, same as everything around
	// it), so that walk would never find a boundary to stop at and always return null.
	//
	// The door's own tile alone left the generator sitting right at the threshold, not
	// genuinely inside the room - confirmed in-game ("doesn't put it properly into the
	// storage room"). Instead, walk up to 3 tiles past the door in whichever cardinal
	// direction goes FARTHEST from the bot's current position (still on the corridor
	// side, since the door was just opened from there) - that's reliably the direction
	// leading INTO the room rather than back the way the bot came, without needing to
	// know the room's layout or detect any area boundary at all.
	var/turf/door_turf = get_turf(door)
	if(!door_turf)
		return GOAL_STEP_FAIL
	var/turf/dest = door_turf
	var/best_dist = get_dist(bot.owner, door_turf)
	for(var/d in GLOB.cardinals)
		var/turf/T = door_turf
		for(var/i in 1 to 3)
			var/turf/next = get_step(T, d)
			if(!next || next.density || isspaceturf(next) || !istype(next, /turf/open))
				break
			var/blocked = FALSE
			for(var/atom/movable/AM in next)
				if(AM.density)
					blocked = TRUE
					break
			if(blocked)
				break
			T = next
		if(T != door_turf && get_dist(bot.owner, T) > best_dist)
			dest = T
			best_dist = get_dist(bot.owner, T)
	bot.pursue(dest, "goal", force = TRUE)
	return GOAL_STEP_PENDING

// ============================================================
// Close the radiation shutters on the way out, once the PA is live - see
// find_open_engine_shutter()/find_engine_shutter_button() above for the mechanism.
// ============================================================

/datum/bot_goal/close_engine_shutters/resolve_target(datum/bot_brain/bot)
	// The PA must actually be ACTIVE first, not just "no target" for activate_particle_
	// accelerator - try_engineering_round() falls through to the NEXT goal in its list
	// the instant one goal fails to find a target, so without this check, a round where
	// the PA wasn't ready yet (assemble_pa_part/emitters/etc still not fully done) fell
	// straight through into closing the shutters instead, confirmed in-game: the bot
	// sealed the room before ever powering the accelerator on at all.
	var/obj/machinery/particle_accelerator/control_box/CB = bot.find_pa_console()
	if(!CB || !CB.active)
		return
	if(!bot.find_open_engine_shutter())
		return //nothing open left to close - goal correctly finds no target
	target = bot.find_engine_shutter_button()

/datum/bot_goal/close_engine_shutters/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/close_shutters())

/datum/bot_goal/close_engine_shutters/on_success(datum/bot_brain/bot)
	bot.continue_engineering_round()

// Blacklisted on failure like every other engine part goal (bot_goals.dm) - a button
// with no genuine route to it shouldn't be retried every single cycle either.
/datum/bot_goal/close_engine_shutters/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.failed_engine_parts, target, world.time + BOT_ENGINE_PART_REST)

/datum/bot_strategy/close_shutters/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/press_door_button())

/datum/bot_strategy/close_shutters/is_feasible(datum/bot_brain/bot)
	return TRUE

// ============================================================
// Power for the containment: the engineering SMES units, and not starting the accelerator
// until the field is actually being held up.
//
// A field generator runs on what the emitters shoot into it, and the emitters only fire
// while there's power to spare on the station grid. At the start of a shift there isn't:
// the engineering SMES units come set to let out 50 kW each, and every APC on the station
// charging its cell takes the lot. Measured over a run of Bot Shifts (2026-10-10): the grid
// sat at 250 kW offered against 250 kW taken from 0:45 until the tesla itself came on, the
// emitters dark throughout, and the field generators (switched on full, see
// activate_field_generator above) ran down to nothing in two minutes - sometimes after the
// ball had started feeding power back, and sometimes half a minute before, which let it
// out. 4 loose teslas in 9 shifts.
//
// So, as an engineer does at the start of a shift: SMES input and output to maximum, first
// thing; and the accelerator stays off until the emitters have been firing steadily and
// the ring is well charged.
// ============================================================

#define BOT_SMES_REACH 60
/// The furthest any map's engine SMES is from its crystal is Box's, 25 tiles.
#define BOT_SMES_CRYSTAL_REACH 30
/// The same 40 tiles round the tesla generator the part finders above keep to (BOT_ENGINE_LOCAL_REACH, #undef'd by here).
#define BOT_CONTAINMENT_REACH 40
/// How long the emitters have to have been seen firing, check after check, before the accelerator goes on.
#define BOT_CONTAINMENT_STEADY_TIME (20 SECONDS)
/// The least the field generators can be holding between them, as a share of full, for the accelerator to go on.
/// With all four emitters firing the ring settles at a little under half, so this has to sit below that: at 0.7 the
/// accelerator only ever went on if an engineer happened to look in the first minute after the ring was switched on.
#define BOT_CONTAINMENT_MIN_CHARGE 0.35

/datum/bot_brain
	/// world.time the containment was first seen holding up (containment_holding()) without a lapse since.
	var/containment_steady_since = 0

/// An engineering SMES still on its round-start settings.
/// The grid a supermatter's collectors feed. An SMES charging from anything else is running off the main grid. The ones
/// round the crystal: Delta has a second set up by its tesla room, on a grid that goes nowhere.
/datum/bot_brain/proc/engine_side_grid()
	var/obj/machinery/power/supermatter_crystal/crystal = station_crystal()
	if(!crystal)
		return null
	for(var/obj/machinery/power/rad_collector/C in orange(BOT_SM_GRID_RANGE, crystal))
		if(C.anchored && C.powernet)
			return C.powernet
	return null

/// Wires that used to cross now join wherever a map still has two cables on a tile, and on Endo that puts an SMES's input
/// on the grid it feeds. Charging then takes everything spare on that grid and the emitters get nothing, so it's left to
/// fill from what the station doesn't use.
/datum/bot_brain/proc/smes_feeds_itself(obj/machinery/power/smes/S)
	return S.terminal && S.terminal.powernet == S.powernet

/// The nearest SMES of the engine's that isn't yet charging and discharging at its top rate.
/datum/bot_brain/proc/find_unset_engine_smes()
	// On a map with no tesla there's nothing to stay near, so it's the SMES the collectors feed. This used to give up
	// without an anchor: a supermatter map's SMES stayed on 50 kW out, and Endo lost a third of its APCs by the half hour
	// with its SMES still a third full. Then it took every one on the level: Donut has three more by the solars and the
	// gravity generator, on the main grid, and turning their input up drained the engine's into them until the lights went.
	// By what it's wired to and not its type: Delta's crystal feeds two plain ones. And near the crystal, because on Endo
	// the whole station is one grid, which had engineers setting off for the AI satellite's over and over.
	var/turf/anchor = tesla_component_anchor() || get_turf(find_pa_console())
	var/datum/powernet/engine_side = anchor ? null : engine_side_grid()
	var/obj/machinery/power/smes/best
	var/best_dist
	for(var/obj/machinery/power/smes/S as anything in bot_instances_of(/obj/machinery/power/smes))
		if(S.z != owner.z || (S.stat & BROKEN) || S.panel_open || (anchor && get_dist(anchor, S) > BOT_SMES_REACH))
			continue
		if(engine_side ? (S.terminal?.powernet != engine_side || get_dist(GLOB.main_supermatter_engine, S) > BOT_SMES_CRYSTAL_REACH) : !istype(S, /obj/machinery/power/smes/engineering))
			continue
		var/input_set = smes_feeds_itself(S) ? !S.input_attempt : (S.input_attempt && S.input_level >= S.input_level_max)
		if(input_set && S.output_attempt && S.output_level >= S.output_level_max)
			continue
		if(is_failed_engine_part(S) || taken_by_another(S))
			continue
		var/dist = get_dist(owner, S)
		if(!best || dist < best_dist)
			best = S
			best_dist = dist
	return best

/// The goal: an engine SMES to full input and output, as the panel's buttons do it.
/datum/bot_goal/configure_smes
	exclusive = TRUE
	doing = "setting up the SMES"

/datum/bot_goal/configure_smes/resolve_target(datum/bot_brain/bot)
	target = bot.find_unset_engine_smes()

/datum/bot_goal/configure_smes/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/configure_smes/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/configure_smes())
	return list(S)

/datum/bot_goal/configure_smes/on_success(datum/bot_brain/bot)
	bot.continue_engineering_round()

/datum/bot_goal/configure_smes/on_give_up(datum/bot_brain/bot)
	if(target)
		LAZYSET(bot.failed_engine_parts, target, world.time + BOT_ENGINE_PART_REST)

/datum/bot_strategy/configure_smes/is_feasible(datum/bot_brain/bot)
	return TRUE

/// The SMES panel's own buttons (smes.dm ui_act()): charging on, input to max, output on, output to max - one press at a time.
/datum/bot_step/configure_smes/execute(datum/bot_brain/bot)
	var/obj/machinery/power/smes/S = bot.current_goal?.target
	if(!S || QDELETED(S) || !bot.owner.Adjacent(S))
		return GOAL_STEP_FAIL
	for(var/setting in list("input", "output"))
		bot.human_pause(S)
		if(QDELETED(S) || !bot.owner.Adjacent(S))
			return GOAL_STEP_FAIL
		bot.owner.face_atom(S)
		bot.telemetry_ui_action(S, "[setting] to max")
		if(setting == "input")
			S.input_attempt = !bot.smes_feeds_itself(S)
			S.input_level = S.input_level_max
		else
			S.output_attempt = TRUE
			S.output_level = S.output_level_max
		S.log_smes(bot.owner)
		S.update_icon()
	bot_log(bot, "set [S] to charge and discharge at full rate ([S.input_level] W in, [S.output_level] W out)")
	return GOAL_STEP_SUCCESS

/// Whether the containment field is being held up right now, not merely switched on: every field generator round
/// the engine online, the ring well charged between them, and every emitter firing.
/datum/bot_brain/proc/containment_holding()
	var/turf/anchor = tesla_component_anchor()
	if(!anchor)
		return FALSE
	var/held = 0
	var/generators = 0
	for(var/obj/machinery/field/generator/F as anything in bot_instances_of(/obj/machinery/field/generator))
		if(F.z != owner.z || !F.anchored || get_dist(anchor, F) > BOT_CONTAINMENT_REACH)
			continue
		if(F.active != 2) //FG_ONLINE
			return FALSE
		generators++
		held += F.power
	if(!generators || held < generators * 250 * BOT_CONTAINMENT_MIN_CHARGE) //field_generator_max_power
		return FALSE
	for(var/obj/machinery/power/emitter/anchored/E as anything in bot_instances_of(/obj/machinery/power/emitter/anchored))
		if(E.z != owner.z || get_dist(anchor, E) > BOT_CONTAINMENT_REACH)
			continue
		if(!E.active || !E.powered)
			return FALSE
	return TRUE

/// containment_holding(), and has been every time this engineer has looked for a little while - a grid with only just
/// enough on it has the emitters cutting in and out.
/datum/bot_brain/proc/containment_steady()
	if(!containment_holding())
		containment_steady_since = 0
		return FALSE
	if(!containment_steady_since)
		containment_steady_since = world.time
	return world.time - containment_steady_since >= BOT_CONTAINMENT_STEADY_TIME

#undef BOT_SMES_REACH
#undef BOT_SMES_CRYSTAL_REACH
#undef BOT_CONTAINMENT_REACH
#undef BOT_CONTAINMENT_STEADY_TIME
#undef BOT_CONTAINMENT_MIN_CHARGE
#undef BOT_EMITTER_SIDESTEP_MAX
#undef BOT_EMITTER_LINE_LOOK
#undef BOT_EMITTERS_DOWN_HEARD
#undef BOT_ENGINE_PART_REST
#undef BOT_PA_RANGE
#undef BOT_TESLA_CAGE_RANGE
#undef BOT_EMITTER_SIGHT
#undef BOT_SM_GRID_RANGE
