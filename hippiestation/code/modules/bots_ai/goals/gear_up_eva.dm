// EVA gearing: suits a bot up in its department's hardsuit (suit + helmet), the correct
// mask for that hardsuit, and an internals tank before doing anything that risks
// exposure to space - the tesla engine setup (setup_tesla_engine.dm) in particular is
// commonly done in a depressurized/exposed room. Runs once per bot (it stops
// re-triggering the moment is_eva_ready() is true).
//
// The lookup table below (hardsuit/mask/preferred-SSU per job) covers every job that
// has a real hardsuit + dedicated suit_storage_unit variant in the base game
// (suit_storage_unit.dm) - not just the three engineering roles - so the mechanism
// itself is correct for any of them (right mask type per hardsuit matters: atmos and
// security/captain hardsuits pair with a gas mask, not the plain breath mask engineering
// and medical use - getting that wrong would have left is_eva_ready() permanently
// false for those jobs). is_eva_job() below is what actually gates who gets
// auto-triggered to gear up - deliberately still just the three engineering roles, the
// only ones with a task that actually goes into space right now. Adding another job to
// that check later is enough to turn this on for it; nothing else needs to change.
GLOBAL_LIST_INIT(bot_eva_loadouts, list(
	// No "boots" entry for Station Engineer/Atmospheric Technician - unlike the Chief
	// Engineer, whose SSU already comes stocked with a pair (free to grab while already
	// raiding it for the hardsuit), theirs would be a whole separate fetch for something
	// they don't need almost all of the time. get_job_boots_type() below still pulls
	// them in dynamically for these two jobs specifically, but only once gravity's
	// actually off - see that proc's comment.
	"Station Engineer" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/engine,
		"mask" = /obj/item/clothing/mask/breath,
		"ssu" = /obj/machinery/suit_storage_unit/engine),
	"Chief Engineer" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/engine/elite,
		"mask" = /obj/item/clothing/mask/breath,
		"ssu" = /obj/machinery/suit_storage_unit/ce,
		"boots" = /obj/item/clothing/shoes/magboots),
	"Atmospheric Technician" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/engine/atmos,
		"mask" = /obj/item/clothing/mask/gas,
		"ssu" = /obj/machinery/suit_storage_unit/atmos),
	"Security Officer" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/security,
		"mask" = /obj/item/clothing/mask/gas/sechailer,
		"ssu" = /obj/machinery/suit_storage_unit/security),
	"Head of Security" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/security/hos,
		"mask" = /obj/item/clothing/mask/gas/sechailer,
		"ssu" = /obj/machinery/suit_storage_unit/hos),
	"Chief Medical Officer" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/medical,
		"mask" = /obj/item/clothing/mask/breath,
		"ssu" = /obj/machinery/suit_storage_unit/cmo),
	"Research Director" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/rd,
		"mask" = /obj/item/clothing/mask/breath,
		"ssu" = /obj/machinery/suit_storage_unit/rd),
	"Shaft Miner" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/mining,
		"mask" = /obj/item/clothing/mask/breath,
		"ssu" = /obj/machinery/suit_storage_unit/mining/eva),
	"Captain" = list(
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/swat/captain,
		"mask" = /obj/item/clothing/mask/gas/sechailer,
		"ssu" = /obj/machinery/suit_storage_unit/captain),
	"Nuclear Operative" = list( //goals/nuke_ops.dm: the infiltrator's units
		"hardsuit" = /obj/item/clothing/suit/space/hardsuit/syndi,
		"mask" = /obj/item/clothing/mask/gas/syndicate,
		"ssu" = /obj/machinery/suit_storage_unit/syndicate),
))

/// Its job's row of GLOB.bot_eva_loadouts (hardsuit, mask, boots, tank...), or null for a job with none.
/datum/bot_brain/proc/get_eva_loadout()
	return GLOB.bot_eva_loadouts[work_role()]

// Deliberately narrower than "every job with a loadout entry above" - see the big
// comment at the top of this file for why.
/// The jobs gear_up_for_eva starts for by itself: the three engineering ones, whose work goes out into space.
/datum/bot_brain/proc/is_eva_job()
	var/role = work_role()
	return role == "Station Engineer" || role == "Chief Engineer" || role == "Atmospheric Technician"

/// The hardsuit its job's loadout wants, or null.
/datum/bot_brain/proc/get_job_hardsuit_type()
	var/list/loadout = get_eva_loadout()
	return loadout ? loadout["hardsuit"] : null

/// The mask its job's loadout wants: a breath mask if the job isn't in the table.
/datum/bot_brain/proc/get_job_mask_type()
	var/list/loadout = get_eva_loadout()
	return loadout ? loadout["mask"] : /obj/item/clothing/mask/breath //sane fallback if a job's missing from the table

// Null (not a fallback type) for any job without a "boots" entry above - unlike the
// hardsuit/mask, going without magboots is a legitimate configuration for a job whose
// EVA work never actually crosses open space, so equip_eva_gear()/is_eva_ready() below
// both treat null as "not required" rather than substituting some default pair.
//
// Station Engineer/Atmospheric Technician have no static "boots" entry (see the loadout
// table above) and, unlike the CE, deliberately get no DYNAMIC one either anymore - this
// used to send them after a plain pair via a world-wide acquire_item_type fetch the
// instant needs_mag_pulse() (below) turned true, which sounded reasonable but doesn't
// match this station's actual access layout: confirmed via the map source, the ONLY loose
// pair of plain (non-CE) magboots anywhere on it sits on a rack in "EVA Storage"
// (area/ai_monitored/storage/eva), behind an airlock req_access-gated to ACCESS_EVA
// (access.dm) - which neither job's access list includes (station_engineer.dm/
// atmospheric_technician.dm; only chief_engineer.dm has it). A real Station Engineer
// player has no legitimate way to get magboots either, then - the CE's own SSU stocking a
// pair for free (loadout table above) is the intended, CE-exclusive perk, not a baseline
// every engineering job eventually reaches. Confirmed in-game as the actual cause of a
// Station Engineer bot stuck looping instead of finishing the tesla checklist a CE bot
// breezed through: is_eva_ready() kept requiring magboots that flat-out don't exist
// anywhere reachable, so equip_eva_gear's fetch kept targeting the same unreachable
// EVA-locked pair, failing, and immediately retrying on the very next next_eva_check_time
// poll (gear_up_eva.dm has no blacklist for a specific failed fetch target the way
// failed_engine_parts does for engine parts) - forever. Since bot_turf_crossable_without_
// boots()/bot_turf_has_pushoff_backup() (bot_pathing_permissive.dm) already let a
// suited-but-bootless bot cross a real, player-reachable space tile via push-off physics
// same as a real player without magboots can, there's no actual survival gap left for
// these two jobs to compensate for by fetching gear they can't get to anyway.
/// The magboots its job's loadout names, or null (only the Chief Engineer's has them: see the note above).
/datum/bot_brain/proc/get_job_boots_type()
	var/list/loadout = get_eva_loadout()
	return loadout ? loadout["boots"] : null

// Standardized per-role stash lookup: every job above already has its own dedicated
// suit_storage_unit subtype in the base game - the CE's own is mapped in their office,
// separate from the general engineering one. Same mechanism, same proc, for every role -
// just a different preferred type per job, pulled from the same table.
/// The suit storage unit made for its job (the Chief Engineer's, the atmos techs'...), or null.
/datum/bot_brain/proc/get_preferred_ssu_type()
	var/list/loadout = get_eva_loadout()
	return loadout ? loadout["ssu"] : null

/// Most storage units find_eva_ssu() asks the way to in one look: each is a route search or several.
#define BOT_EVA_SSU_TRIES 3
/// How far off (tiles) a unit is still worth the trip, and how long one it found no way to is left alone.
#define BOT_EVA_SSU_RANGE 100
#define BOT_EVA_SSU_REST (10 MINUTES)
/// After a failed suit-up the next try waits this long (a random time in it) times the failures in a row, up to BOT_EVA_FAILURES_MAX of them.
#define BOT_EVA_RETRY_MIN (2 MINUTES)
#define BOT_EVA_RETRY_MAX (4 MINUTES)
#define BOT_EVA_FAILURES_MAX 4

/datum/bot_brain
	/// Storage units it found no way to by doors its ID opens: weakref -> when to think of them again (find_eva_ssu()).
	var/list/eva_ssus_out_of_reach
	/// Suiting up given up this many times running (gear_up_for_eva/on_give_up()): each waits longer before the next try.
	var/eva_gearing_failures = 0

// Prefers the job's own dedicated SSU (score 0) over any other one that still has
// something in it (score 1, distance tiebreak) - "the CE prefers their own office"
// falls out of this naturally, since the /ce SSU variant is normally only mapped there.
// Only one it can walk to by doors its ID opens, as a player goes to a unit they can get into. Any unit with anything left in it would
// do before, behind any door: an engineer whose department's units were empty went for the Captain's in the Captain's Quarters, found
// no way in, gave up, and went again a few minutes later, four times over ten minutes and more (giveup_loops.py: 39 of 55
// raid_suit_storage_unit give-ups in three batches were "no path to the floor (Captain's Quarters)").
/// The unit to raid: its job's own first, else any with something left in it, nearest first, and only one it can walk to by doors its ID opens. Null if there's none.
/datum/bot_brain/proc/find_eva_ssu()
	var/preferred = get_preferred_ssu_type()
	var/list/scored = list()
	for(var/obj/machinery/suit_storage_unit/S as anything in bot_instances_of(/obj/machinery/suit_storage_unit))
		if(S.z != owner.z)
			continue
		if(!S.suit && !S.mask && !S.storage)
			continue //empty - nothing left to raid
		var/dist = get_dist(owner, S)
		if(dist > BOT_EVA_SSU_RANGE)
			continue
		if(LAZYACCESS(eva_ssus_out_of_reach, WEAKREF(S)) > world.time)
			continue
		scored[S] = ((preferred && istype(S, preferred)) ? 0 : 1000) + dist
	var/tries = 0
	while(length(scored) && tries < BOT_EVA_SSU_TRIES)
		var/obj/machinery/suit_storage_unit/best
		for(var/obj/machinery/suit_storage_unit/S as anything in scored)
			if(!best || scored[S] < scored[best])
				best = S
		scored -= best
		tries++
		if(can_walk_lawfully_to(best)) //bot_doors.dm
			return best
		LAZYSET(eva_ssus_out_of_reach, WEAKREF(best), world.time + BOT_EVA_SSU_REST)
		bot_log(src, "no way to [best] in [get_area_name(best)] that my ID opens - not that one")
	return null

#undef BOT_EVA_SSU_TRIES
#undef BOT_EVA_SSU_RANGE
#undef BOT_EVA_SSU_REST

// True when the bot's immediate surroundings are hazardous enough that a real engineer
// would actually clip their mag-boots down - no gravity, a hull breach (pressure under
// HAZARD_LOW_PRESSURE, __DEFINES/atmospherics.dm), an active fire tile (active_hotspot,
// LINDA_fire.dm), or standing right next to open space - rather than unconditionally on
// the moment boots are worn. Deliberately disabled that unconditional version: mag-pulse
// carries a real movement penalty (slowdown_active, magboots.dm), so toggling it on in an
// ordinary pressurized, gravity-on room was pure downside for no benefit.
//
// Checks the tile ADJACENT to space too, not just the bot's own tile - is_eva_ready()
// below is what actually gates whether the pathfinder is allowed to route through a real
// space turf at all (can_path_through_space()), re-evaluated fresh before every path
// attempt, but the periodic recheck that notices a hazard appeared (next_eva_check_time,
// bot_brain.dm) only runs every 5-15 real seconds - relying on "am I currently ON a
// hazardous tile" alone would leave a real gap where the bot could already be mid-route
// onto space with mag-pulse still off. Reacting one tile early closes that gap in
// practice, since a bot approaching a room boundary crosses several ordinary tiles first.
/// Whether where it stands calls for the magboots' pulse on: no gravity, a fire, a breach, or space next to it (air_under_threat()).
/datum/bot_brain/proc/needs_mag_pulse()
	var/turf/T = get_turf(owner)
	if(!T)
		return FALSE
	if(!owner.has_gravity())
		return TRUE
	return air_under_threat()

/// A fire, a breach or space a step away: the air here might not be here for long. Gravity has no say in this one: the
/// generator browning out once used to open every engineer's tank at the same moment, in rooms that were fine, and leave
/// them open until they ran dry.
/datum/bot_brain/proc/air_under_threat()
	var/turf/T = get_turf(owner)
	if(!T)
		return FALSE
	if(istype(T, /turf/open))
		var/turf/open/O = T
		if(O.active_hotspot)
			return TRUE
		var/datum/gas_mixture/environment = O.return_air()
		if(environment && environment.return_pressure() < HAZARD_LOW_PRESSURE)
			return TRUE
	for(var/turf/adjacent in RANGE_TURFS(1, T))
		if(isspaceturf(adjacent))
			return TRUE
	return FALSE

// Suit worn, helmet engaged (suittoggled - see ToggleHelmet(), suits/toggles.dm), the
// job's own mask type on, and an internals tank carried on the body (eva_tank(),
// refill_internals.dm) - its valve is opened and shut as the air around the bot changes.
// can_path_through_space=0 flickering to 1 and back within a handful of seconds in the
// verbose logs (a "gear-up succeeded" moments before a "no path next to space" failure)
// pointed at is_eva_ready() itself flapping, not a one-time gearing failure - but WHICH
// sub-check flaps wasn't visible from outside. Logging the specific reason on every
// FALSE turns that from a guess into a direct read on the next test.
/// EVA storage's sort of suit (not a hardsuit, whose helmet's part of it) with its own helmet on: as good against vacuum.
/datum/bot_brain/proc/in_plain_space_suit()
	var/obj/item/clothing/suit/space/S = owner.wear_suit
	var/obj/item/clothing/head/helmet/space/HM = owner.head
	return istype(S) && !istype(S, /obj/item/clothing/suit/space/hardsuit) && istype(HM) && (S.clothing_flags & STOPSPRESSUREDAMAGE) && (HM.clothing_flags & STOPSPRESSUREDAMAGE)

// is_eva_ready() is asked many times a tick (pathing, gearing up), and logging every FALSE was 136,000 lines in a shift, 13 MB, ten
// of them often in the same millisecond. Now a reason is logged when it's new: when it changes, or after a TRUE, which is logged
// too, so flapping still shows ("FALSE - no internals tank", "TRUE", "FALSE - no internals tank").
#define EVA_NOT_READY(why) if(GLOB.bot_ai_verbose || gym_run) eva_not_ready(why)

/datum/bot_brain
	/// The reason is_eva_ready() last gave for FALSE, if it hasn't said TRUE since: "" when it last said TRUE, null before it's said
	var/eva_unready_logged

/// The log line for is_eva_ready() saying no, once per reason: it's asked on every route check.
/datum/bot_brain/proc/eva_not_ready(why)
	if(why == eva_unready_logged)
		return
	eva_unready_logged = why
	bot_log_verbose_line(src, "is_eva_ready: FALSE - [why]")

/// Whether it's dressed to work in vacuum: a hardsuit or space suit with its helmet on, a mask and a tank breathing, boots that hold. A miner is ready_for_lavaland() instead (goals/mining.dm). Asked on every route search that might cross space, so it only looks.
/// pulse_matters FALSE: boots that are on its feet but not switched the way the surroundings call for still count as ready, since the walk switches them
/// (sync_magpulse(), called from bot_step_towards()) a beat before it leaves the floor. can_path_through_space() asks it so.
/datum/bot_brain/proc/is_eva_ready(pulse_matters = TRUE)
	if(QDELETED(owner))
		return FALSE //its body's gone: asked by a route check that was already under way
	if(is_miner())
		return ready_for_lavaland() //goals/mining.dm: thin air down there, not vacuum
	var/obj/item/clothing/suit/space/hardsuit/suit = owner.wear_suit
	if(!istype(suit) && !in_plain_space_suit())
		EVA_NOT_READY("wear_suit is [owner.wear_suit] (not a hardsuit, nor a space suit with its helmet on)")
		return FALSE
	if(istype(suit) && !suit.suittoggled)
		EVA_NOT_READY("[suit] helmet not toggled")
		return FALSE
	if(istype(suit) && (!(suit.clothing_flags & STOPSPRESSUREDAMAGE) || !(suit.helmet?.clothing_flags & STOPSPRESSUREDAMAGE)))
		EVA_NOT_READY("[suit] is in combat mode") //a syndicate hardsuit's: no good in space like that
		return FALSE
	var/mask_type = get_job_mask_type()
	if(mask_type && !istype(owner.wear_mask, mask_type))
		EVA_NOT_READY("wear_mask is [owner.wear_mask], need [mask_type]")
		return FALSE
	// A tank on the body, where its valve can be reached - not one already open. This used to be "owner.internal
	// is set", which made being ready for space the same thing as breathing from the tank all shift
	// (manage_internals(), refill_internals.dm, opens it when the air calls for it).
	if(!eva_tank())
		EVA_NOT_READY("no internals tank on me")
		return FALSE
	// Wearing magboots alone isn't enough to move purposefully in zero-g - negates_gravity()
	// (magboots.dm) only returns TRUE once the mag-pulse is actually toggled ON. Without
	// this, can_path_through_space() (below) would say "yes, safe to cross space" the
	// moment boots were merely equipped, and the bot would path onto a real space turf
	// and then just drift there uncontrolled - worse than never allowing the crossing at
	// all. Checked against needs_mag_pulse() (above), not just "is it on" - a mismatch in
	// EITHER direction counts as not ready, so a bot that no longer needs it (gravity
	// came back, hazard passed) re-triggers gearing just as readily as one that newly
	// does, and equip_eva_gear's toggle (below) brings it back into sync either way.
	var/boots_type = get_job_boots_type()
	if(boots_type)
		var/obj/item/clothing/shoes/magboots/boots = owner.shoes
		if(!istype(boots, boots_type))
			EVA_NOT_READY("shoes is [owner.shoes], need [boots_type]")
			return FALSE
		if(pulse_matters && boots.magpulse != needs_mag_pulse())
			EVA_NOT_READY("[boots] mag-pulse is [boots.magpulse ? "on" : "off"], needs to be [needs_mag_pulse() ? "on" : "off"]")
			return FALSE
	if(pulse_matters && eva_unready_logged)
		eva_unready_logged = ""
		bot_log_verbose(src, "is_eva_ready: TRUE")
	return TRUE

#undef EVA_NOT_READY

// Same as is_eva_ready() minus the magboots/mag-pulse check - TRUE once suit+helmet+
// mask+tank are all set, regardless of boots. Used by bot_turf_crossable_without_boots()
// (bot_pathing_permissive.dm) to tell "genuinely can't survive out there at all" (no
// hardsuit/tank - space is lethal, no exception should ever apply) apart from "just
// missing the stability magboots give" (survivable, just not smoothly walkable - a real
// player without magboots can still cross by pushing off nearby dense objects,
// get_spacemove_backup()/mob_movement.dm, same mechanic bot_step_towards() already uses,
// bot_movement.dm). No bot_log_verbose here unlike is_eva_ready() - this gets called
// once per candidate turf during pathfinding, not once per readiness check, so logging
// every call would flood the log for no benefit.
/// Suit and helmet, mask and a tank on it, and air to spare: it can live in vacuum, only without the grip magboots give.
/datum/bot_brain/proc/is_space_protected_without_boots()
	if(!space_suited())
		return FALSE
	if(!eva_tank())
		return FALSE
	// Standing in good air on the last quarter of a tank: nobody sets out across space on that (kept up to date
	// once a second by mind_air_supply(), refill_internals.dm, because this runs once per tile in a route search)
	if(low_air_stay_in)
		return FALSE
	return TRUE

/// Suit and helmet sealed, and the mask its job wears: dressed against the vacuum, whatever is left in its tank.
/datum/bot_brain/proc/space_suited()
	var/obj/item/clothing/suit/space/hardsuit/suit = owner.wear_suit
	if(istype(suit) ? !suit.suittoggled : !in_plain_space_suit())
		return FALSE
	var/mask_type = get_job_mask_type()
	if(mask_type && !istype(owner.wear_mask, mask_type))
		return FALSE
	return TRUE

/// Whether its routes may cross open space with something beside it to push off (bot_turf_crossable_without_boots(), the path engine's
/// space_ok): fit for the vacuum (is_space_protected_without_boots()), or suited with its tank empty where it can't breathe already, when
/// the vacuum between it and air costs it nothing more. A Chief Engineer was walled in on a tile by the tesla (a radiation collector set
/// down beside it, a field generator on the other side, space on the two left) with its tank run dry, one tile of space from the floor;
/// every way out crossed space, which an empty tank ruled out, and it suffocated there two minutes later asking for the way out every
/// tenth of a second (Bot Shift blockers13 run11, Pat Holloway).
/datum/bot_brain/proc/may_cross_space()
	if(is_space_protected_without_boots())
		return TRUE
	return space_suited() && !turf_air_is_breathable(get_turf(owner))

// Every get_path_to() call in this module defaults to simulated_only=TRUE (AStar.dm),
// which excludes actual space turfs from pathing UNCONDITIONALLY - regardless of
// whether the bot is suited and breathing from a tank. That's what stranded a fully
// geared-up engineer bot unable to plan a route to the far corners of a tesla engine
// room that's open to space (this file's header comment already called that room type
// out as the reason EVA gearing exists at all) - the gearing goal ran and succeeded,
// but nothing ever told the pathfinder it could now rely on that. Passed as
// `simulated_only = !can_path_through_space(...)` at every get_path_to() call site in
// bot_movement.dm and goals/acquire_tool.dm.
//
// Boots that are worn but not switched to match needs_mag_pulse() yet don't make this FALSE
// (is_eva_ready(FALSE)): confirmed in-game, a CE successfully grabbed the singularity generator
// (remove_singularity_generator, setup_tesla_engine.dm), then failed to path it to storage because
// mag-pulse read off at that exact tile, and the whole goal gave up with a 1-2 minute cooldown
// (on_give_up(), failed_engine_parts) - the very next tick's ordinary eva-gearing check turned
// mag-pulse on one step too late. This used to flip the boots HERE, in the route query: an instant
// click on every look, from any caller, nowhere near a person's pace (bm5 review). A route query
// only looks. The walk flips them: sync_magpulse(), a beat of its own, in bot_step_towards() just
// before the step that leaves the floor, and equip_eva_gear() does it for gearing up.
/// Whether route searches may cross open space: only dressed for it (is_eva_ready(FALSE)) and with a jetpack running (an operative's, one it will switch on). Only looks; the magboots are switched by sync_magpulse().
/datum/bot_brain/proc/can_path_through_space()
	if(!is_eva_ready(FALSE) || (low_air_stay_in && !op_team)) //an operative has nowhere to refill, and the hardsuit's jetpack drinks from the same small tank
		return FALSE
	// Suited up is not the same as able to get about out there. Nothing moves in open space without something
	// to push against - gravity, a wall or girder alongside, a lattice within a tile - or a jetpack
	// (Process_Spacemove(), which bot_step_towards() goes through; magboots don't come into it). Bots were told
	// all of space was open to them the moment they were suited, walked out past the last thing they could push
	// off, and hung there until their air ran out - every route home failed at its first step ("still stuck at
	// space"). So this is only true with a jetpack running. Without one a bot keeps to the space tiles it can
	// actually cross: bot_turf_crossable_without_boots() (bot_pathing_permissive.dm), which is what the route
	// planner applies while this is FALSE.
	var/obj/item/tank/jetpack/jetpack = owner.get_jetpack()
	if(op_team)
		return istype(jetpack) //goals/nuke_ops.dm: switched on a step before space and off again on a floor (op_mind_jetpack()), to make a small tank last
	return istype(jetpack) && jetpack.on

/// Switches the pulse of the magboots it's wearing to what the surroundings call for (needs_mag_pulse()): a click on the boots' own button,
/// a beat after its last input (hand_beat()). SLEEPS, so for a walk's step or a goal's step, never for a route query. Does nothing without
/// the boots its job's loadout names. Returns TRUE when it switched them (that was this step's input: the caller waits and tries the step again).
/datum/bot_brain/proc/sync_magpulse()
	var/boots_type = get_job_boots_type()
	if(!boots_type || QDELETED(owner))
		return FALSE
	var/obj/item/clothing/shoes/magboots/boots = owner.shoes
	if(!istype(boots, boots_type) || boots.magpulse == needs_mag_pulse())
		return FALSE
	hand_beat()
	// The beat slept: still in those boots, still in need, still on its feet?
	if(QDELETED(owner) || QDELETED(boots) || owner.shoes != boots || owner.incapacitated() || boots.magpulse == needs_mag_pulse())
		return FALSE
	var/pulse_on = needs_mag_pulse()
	telemetry_shortcut("attack_self", boots, null) //telemetry
	boots.attack_self(owner)
	bot_log(src, "[pulse_on ? "activated" : "deactivated"] the mag-pulse traction system on [boots]")
	return TRUE

/datum/bot_brain
	/// A failed gear-up isn't tried again before this. The next look used to be the very next wander tick.
	var/eva_gearing_blocked_until = 0

/// Starts gear_up_for_eva if its job works outside and it isn't dressed for it (and hasn't just failed to get the kit).
/datum/bot_brain/proc/try_eva_gearing_round()
	if(!is_eva_job() || world.time < eva_gearing_blocked_until || is_eva_ready())
		return FALSE
	return assign_goal(new /datum/bot_goal/gear_up_for_eva())

/// After one piece of the kit, on to the next at once, without waiting out the wander pace.
/datum/bot_brain/proc/continue_eva_round()
	continue_goal_chain(CALLBACK(src, PROC_REF(try_eva_gearing_round)))

/// Any hardsuit at all, but not one that would have Security after whoever was wearing it (bot_law.dm).
/datum/bot_goal/acquire_item_type/any_hardsuit
	item_type = /obj/item/clothing/suit/space/hardsuit

/datum/bot_goal/acquire_item_type/any_hardsuit/will_do(obj/item/I)
	return ..() && !is_type_in_typecache(I, GLOB.bot_contraband)

/datum/bot_goal/gear_up_for_eva/resolve_target(datum/bot_brain/bot)
	// Not again until the wait after the last give-up is over, however it's asked for: the repairs that need a suit (repair_hull,
	// repair_damage, team_repairs) send for one directly, past try_eva_gearing_round()'s look at the wait, and went straight back
	// to the storage unit that had just turned them away.
	if(world.time < bot.eva_gearing_blocked_until)
		return
	target = bot.owner //no real "target" atom for this goal - just needs to be non-null so assign_goal() doesn't reject it

/datum/bot_goal/gear_up_for_eva/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/gear_up())

/datum/bot_goal/gear_up_for_eva/on_success(datum/bot_brain/bot)
	bot.eva_gearing_failures = 0
	bot.continue_eva_round()

/// Longer each time running: no suit to be had is likely still none in a few minutes (2-4 minutes, then 4-8, 6-12, 8-16).
/datum/bot_goal/gear_up_for_eva/on_give_up(datum/bot_brain/bot)
	bot.eva_gearing_failures = min(bot.eva_gearing_failures + 1, BOT_EVA_FAILURES_MAX)
	bot.eva_gearing_blocked_until = world.time + rand(BOT_EVA_RETRY_MIN, BOT_EVA_RETRY_MAX) * bot.eva_gearing_failures

/datum/bot_strategy/gear_up/New()
	. = ..()
	steps = list(new /datum/bot_step/equip_eva_gear())

/datum/bot_strategy/gear_up/is_feasible(datum/bot_brain/bot)
	return TRUE

// Re-derives what's still missing from scratch on every call rather than tracking its
// own progress - the same idiom ensure_tools/ensure_wrench use, so a resumed goal after
// a suspended fetch (suspend_goal_for(), bot_items.dm) just naturally picks up from
// wherever gearing actually is instead of needing separate state to track it. Each
// missing piece is fetched via the generic acquire_item_type goal (same one used for
// personal objectives and medical supply restocking) if not already carried, then worn
// immediately - equipping doesn't need a move_to of its own, the bot's already standing
// wherever the fetch left it.
/datum/bot_step/equip_eva_gear
	// One-shot per goal attempt, same idea as ensure_wrench's tried_fetch - a suit
	// storage unit either has what's needed or it doesn't, no point re-checking every
	// single re-entry into this step.
	var/tried_ssu = FALSE
	/// Its own kind of hardsuit wasn't to be had, so it went for any it could lawfully get.
	var/tried_any_hardsuit = FALSE

/// One look at the kit and the next piece of it: from the unit first, then what's still missing (suit, mask, tank, boots, helmet) fetched or put on. Works out what's missing afresh each time. SUCCESS once is_eva_ready().
/datum/bot_step/equip_eva_gear/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/suit_type = bot.get_job_hardsuit_type()
	var/mask_type = bot.get_job_mask_type()

	// Try the real place this gear actually lives FIRST - a suit storage unit (a
	// locked cabinet, not a loose floor item) - before falling through to
	// acquire_item_type's plain "on a turf somewhere" search below, which can never
	// find anything still sitting inside one (confirmed in-game: EVA gear fetch failed
	// outright every time, because every piece was inside an SSU the whole time).
	if(!tried_ssu)
		// The bot's own suit at its feet, where a doctor left it after taking it off to get at a wound: picked back up
		// by the fetch further down, not swapped for whatever's in the nearest storage unit.
		var/own_suit_nearby = suit_type && (locate(suit_type) in view(7, H))
		var/missing_suit = suit_type && !own_suit_nearby && !istype(H.wear_suit, /obj/item/clothing/suit/space/hardsuit) && !(locate(suit_type) in H.GetAllContents())
		var/missing_mask = mask_type && !istype(H.wear_mask, mask_type) && !(locate(mask_type) in H.GetAllContents())
		var/missing_tank = !H.internal && !(locate(/obj/item/tank/internals) in H.GetAllContents())
		if(missing_suit || missing_mask || missing_tank)
			tried_ssu = TRUE
			var/obj/machinery/suit_storage_unit/SSU = bot.find_eva_ssu()
			if(SSU)
				var/datum/bot_goal/raid_suit_storage_unit/raid = new()
				raid.ssu = SSU
				if(bot.suspend_goal_for(raid))
					return GOAL_STEP_PENDING

	if(suit_type && !istype(H.wear_suit, suit_type))
		var/obj/item/clothing/suit/space/hardsuit/suit = locate(suit_type) in H.GetAllContents()
		if(!suit && tried_any_hardsuit)
			for(var/obj/item/clothing/suit/space/hardsuit/other in H.GetAllContents())
				if(!is_type_in_typecache(other, GLOB.bot_contraband))
					suit = other
					break
		// Any hardsuit keeps the vacuum out, and that's all is_eva_ready() asks. One already on (the nearest storage
		// unit was somebody else's) stays on unless the bot's own is to hand: a bot sent after its own type here
		// walked past a perfectly good suit on its own back for a whole shift.
		var/own_suit_nearby = !suit && (locate(suit_type) in view(7, H))
		if(!suit && (own_suit_nearby || !istype(H.wear_suit, /obj/item/clothing/suit/space/hardsuit)))
			var/datum/bot_goal/acquire_item_type/sub = new()
			sub.item_type = suit_type
			if(bot.suspend_goal_for(sub))
				return GOAL_STEP_PENDING
			// None of its own kind to be had: Atmospherics' two gone with the techs before it, and the third tech gave up suiting
			// up, 80 times in a batch. Any hardsuit it may take keeps the vacuum out as well (is_eva_ready()), if it isn't one
			// that would have Security after it.
			if(!tried_any_hardsuit)
				tried_any_hardsuit = TRUE
				var/datum/bot_goal/acquire_item_type/any_hardsuit/other = new()
				other.lawful = TRUE
				if(bot.suspend_goal_for(other))
					return GOAL_STEP_PENDING
			bot_log(bot, "no hardsuit reachable to gear up with")
			return GOAL_STEP_FAIL
		// wear() (engineer_gear.dm), not a bare equip: out of the bag or box into a hand first, then on,
		// one piece at a time. Telemetry caught a breath mask going from the box in the backpack straight
		// onto the face.
		if(suit)
			bot.wear(suit, ITEM_SLOT_OCLOTHING)

	if(mask_type && !istype(H.wear_mask, mask_type))
		var/obj/item/clothing/mask/mask = locate(mask_type) in H.GetAllContents()
		if(!mask)
			var/datum/bot_goal/acquire_item_type/sub = new()
			sub.item_type = mask_type
			if(bot.suspend_goal_for(sub))
				return GOAL_STEP_PENDING
			bot_log(bot, "no [mask_type] reachable to gear up with")
			return GOAL_STEP_FAIL
		bot.wear(mask, ITEM_SLOT_MASK)

	if(!bot.eva_tank())
		// Any /obj/item/tank/internals subtype works - which one's "correct" varies by
		// job (plain oxygen for most, the ERT double-tank for response teams, etc), and
		// whatever's actually in that job's SSU storage slot (raid_ssu below) already
		// carries the right one over regardless of subtype.
		var/obj/item/tank/internals/tank = locate(/obj/item/tank/internals) in H.GetAllContents()
		if(!tank)
			var/datum/bot_goal/acquire_item_type/sub = new()
			sub.item_type = /obj/item/tank/internals/oxygen //sane fallback if nothing better's already been carried in via the SSU raid
			if(bot.suspend_goal_for(sub))
				return GOAL_STEP_PENDING
			bot_log(bot, "no internals tank reachable to gear up with")
			return GOAL_STEP_FAIL
		// Not just isturf(tank.loc) - GetAllContents() above also matches a tank sitting
		// ONE LEVEL NESTED inside a worn backpack/belt, whose .loc is that container, not
		// H directly. get_breath_from_internal() (life.dm) nulls owner.internal on the
		// very next life tick whenever internal.loc != src - it does NOT walk into
		// containers, so a merely-carried (not top-level worn/held) tank looked "set" for
		// one instant and then silently reverted, over and over, every single gear-up
		// re-check (confirmed in-game: "opened the valve..." logged repeatedly, seconds
		// apart, with is_eva_ready() reporting "no internal tank set" every time in
		// between - the goal kept "succeeding" at something that never actually stuck).
		// try_pickup_target() (bot_items.dm)/stow_item() relocate correctly regardless of
		// the tank's current loc (ground OR nested in a container) MOST of the time - but
		// stow_item()'s own fallback chain can itself choose to insert into an already-worn
		// backpack/belt (COMSIG_TRY_STORAGE_INSERT) rather than a hand, which reproduces
		// the exact same "nested, not top-level" problem this whole block exists to avoid.
		// put_in_hands() as a last-resort guarantees src == H directly - verified after the
		// fact rather than trusted, same "don't believe a return value, check the real
		// state" pattern the rest of this file already uses (wear_pda_in_id_slot, etc).
		if(tank.loc != H)
			bot.try_pickup_target(tank)
		if(tank.loc != H)
			H.put_in_hands(tank)
		if(tank.loc != H)
			bot_log(bot, "couldn't get [tank] onto myself directly (still in [tank.loc]) - can't open its valve")
			return GOAL_STEP_FAIL
		// Carried where its valve can be reached, and that's all for now: it gets opened where the air isn't
		// breathable and shut again where it is. Opening it here and leaving it open ran every suited bot's
		// tank dry inside ten minutes, indoors - see manage_internals() (refill_internals.dm).
		bot_log(bot, "got [tank] on me ([round(tank.air_contents.return_pressure())] kPa) - keeping its valve shut while there's air to breathe")
		bot.manage_internals()

	// Not in any engineering SSU's storage slot (suit_storage_unit.dm) - always fetched
	// via acquire_item_type, same as a personal objective would. Worn AND mag-pulse
	// toggled on here (magboots.dm's own toggle() verb is what a real player would use -
	// attack_self() is the same proc it calls into) - a suit/mask/tank without working
	// magboots still leaves the bot unable to move once it actually reaches open space,
	// so this isn't optional for a job that has a boots_type at all.
	var/boots_type = bot.get_job_boots_type()
	if(boots_type)
		var/obj/item/clothing/shoes/magboots/boots = H.shoes
		if(!istype(boots, boots_type))
			boots = locate(boots_type) in H.GetAllContents()
			if(!boots)
				var/datum/bot_goal/acquire_item_type/sub = new()
				sub.item_type = boots_type
				if(bot.suspend_goal_for(sub))
					return GOAL_STEP_PENDING
				bot_log(bot, "no magboots reachable to gear up with")
				return GOAL_STEP_FAIL
			bot.wear(boots, ITEM_SLOT_FEET)
		// Only actually toggled when needs_mag_pulse() (above) says the surroundings
		// call for it - not unconditionally the moment boots are worn. Bidirectional:
		// turns back off again once the hazard's gone, same as it turns on for one.
		bot.sync_magpulse() //paced: a beat of its own, not the same instant the boots went on

	if(istype(H.wear_suit, /obj/item/clothing/suit/space/hardsuit))
		var/obj/item/clothing/suit/space/hardsuit/suit = H.wear_suit
		if(!suit.suittoggled)
			// ToggleHelmet() (suits/toggles.dm) hard-refuses whenever H.head is occupied
			// at all - both CE and Station Engineer spawn wearing a hardhat by default
			// (their job outfits), which was never getting out of the way on its own,
			// so this condition just stayed permanently false and the bot got stuck
			// here forever. The hardhat's own "appropriate" slot IS the head slot it's
			// already in, so stow_item() would just leave it there unchanged - simplest
			// fix is to just take it off outright, it's redundant once the hardsuit
			// helmet (better protection anyway) is on.
			if(H.head)
				H.dropItemToGround(H.head)
			if(!H.head)
				suit.ToggleHelmet()
				bot_log(bot, "engaged the hardsuit helmet")
		// A syndicate hardsuit in combat mode (a helmet's own button, hardsuit.dm) keeps nothing out: back to EVA mode, the same button.
		var/obj/item/clothing/head/helmet/space/hardsuit/syndi/syndi_helmet = suit.helmet
		if(suit.suittoggled && istype(syndi_helmet) && !syndi_helmet.on && H.head == syndi_helmet)
			bot.telemetry_shortcut("attack_self", syndi_helmet, null)
			syndi_helmet.attack_self(H)
			bot_log(bot, "switched [suit] to EVA mode")

	return bot.is_eva_ready() ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ============================================================
// Raiding a suit storage unit - walk to it, open it (bypassing the lock the same way
// every other machine in this system is driven: setting state directly rather than
// going through Topic()/ui_act(), which expect a real client), and pull out everything
// inside: suit, helmet, mask, and whatever's in the auxiliary storage slot - magboots,
// a watertank, a geiger counter, a spare tank, whatever that particular SSU variant
// holds (suit_storage_unit.dm's per-job subtypes each put something different there).
// Carried along regardless of type rather than filtered to just tanks - equip_eva_gear
// above only actively puts ON the suit/mask/internals-tank, but there's no reason to
// leave useful department equipment sitting in the cabinet once it's already open.
// ============================================================

/datum/bot_goal/raid_suit_storage_unit
	var/obj/machinery/suit_storage_unit/ssu

/datum/bot_goal/raid_suit_storage_unit/resolve_target(datum/bot_brain/bot)
	if(!ssu || QDELETED(ssu))
		return
	target = ssu

/datum/bot_goal/raid_suit_storage_unit/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/raid_ssu())

/datum/bot_strategy/raid_ssu/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/raid_ssu())

/datum/bot_strategy/raid_ssu/is_feasible(datum/bot_brain/bot)
	return TRUE

/// At the unit: the door open, then a dispense and a pick-up for each piece, a beat apart.
/datum/bot_step/raid_ssu/execute(datum/bot_brain/bot)
	var/obj/machinery/suit_storage_unit/SSU = bot.current_goal?.target
	if(!SSU || QDELETED(SSU))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(SSU))
		return GOAL_STEP_FAIL
	// Done the way a player does it through the unit's panel: open the door, then press
	// "dispense" for one item at a time (each drops onto the unit's tile) and pick it up, at a
	// human click rhythm. This used to reach inside and pull all four items out in the same
	// instant - telemetry recorded the hardsuit, mask, magboots and tank arriving within 2ms.
	// (ui_act() itself refuses to run without an open tgui window, so each panel action's own
	// effect is performed here, one paced click each.)
	bot.human_pause(SSU)
	bot.owner.face_atom(SSU)
	if(!SSU.state_open)
		bot.telemetry_ui_action(SSU, "door")
		SSU.open_machine(0)
		if(SSU.occupant)
			SSU.dump_contents()
		SSU.update_icon()
	var/took_any = FALSE
	for(var/slot in list("suit", "helmet", "mask", "storage"))
		if(QDELETED(SSU) || !SSU.state_open || !bot.owner.Adjacent(SSU))
			break
		var/obj/item/I = SSU.vars[slot]
		if(!I)
			continue
		if(istype(I, /obj/item/watertank) && bot.owner.back) //worn on the back or carried in a hand all shift (leaves_behind(), bot_human.dm)
			continue
		bot.human_pause(SSU)
		if(QDELETED(SSU) || !bot.owner.Adjacent(SSU))
			break //the pause sleeps - still at the unit?
		bot.owner.face_atom(SSU) //back to the panel: picking the last piece up and stowing it turned the bot away
		bot.telemetry_ui_action(SSU, "dispense [slot]")
		SSU.vars[slot] = null
		I.forceMove(SSU.loc) //exactly what the panel's "dispense" button does
		SSU.update_icon()
		if(bot.try_pickup_target(I))
			took_any = TRUE
	bot_log(bot, "took the EVA gear out of [SSU]")
	return took_any ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ============================================================
// Back inside, the EVA gear off. A player in a soft EVA suit, a radiation suit or a bomb suit takes it off once they're back in
// air they can breathe with nothing out there to go back to, and turns off their magboots: each of them slows every step. Bots
// kept them on to the end of the shift, and plodded about the station at half pace or less (round-14.43.45: a cargo technician
// and an assistant in EVA suits, a scientist in a radiation suit, an engineer on magboots, after a rad storm). A hardsuit or
// armour is somebody's choice to wear, and stays on.
// ============================================================

/// The slow suit it has on that's only for out there, if any
/datum/bot_brain/proc/slow_gear_suit()
	var/obj/item/clothing/suit/S = owner.wear_suit
	if(!istype(S) || S.slowdown <= 0)
		return null
	if(istype(S, /obj/item/clothing/suit/space/hardsuit))
		return null
	if(istype(S, /obj/item/clothing/suit/space) || istype(S, /obj/item/clothing/suit/radiation) || istype(S, /obj/item/clothing/suit/bomb_suit))
		return S
	return null

/datum/bot_duty/eva_gear_off
	name = "taking the EVA gear off"
	interval_min = 60
	interval_max = 120

/// Back inside in air it can breathe, with no hole to patch: starts take_eva_gear_off() for a slow EVA suit and the magboots' pulse. TRUE if it started.
/datum/bot_duty/eva_gear_off/try_start(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/turf/T = get_turf(H)
	if(!T || (!is_station_level(T.z) && !bot.gym_run) || H.incapacitated() || bot.state == BOT_STATE_COMBAT)
		return FALSE
	if(bot.current_goal?.braves_bad_air || bot.current_goal?.on_internals || bot.suspended_goal?.braves_bad_air || bot.suspended_goal?.on_internals)
		return FALSE
	if(!bot.air_is_breathable() || bot.air_under_threat() || bot_rad_storm(T.z))
		return FALSE
	// A hole it could patch is something out there to go back to: the suit stays on. Taken off in the second before the patch duty's turn,
	// the suit lay at its feet, the next errand found "no suit to be had" and gave the hole up (the gym's "a helpful assistant patches a
	// hole in the hull" failed 6 runs in 10 on that race)
	if(length(GLOB.bot_hull_breaches) && world.time >= bot.hull_work_blocked_until && bot_duty_of(/datum/bot_duty/patch_hull)?.applies_to(bot))
		return FALSE
	if(bot.needs_suit_for_unfinished()) //foundation/another_way.dm
		return FALSE
	var/obj/item/clothing/shoes/magboots/boots = H.shoes
	var/pulse_to_switch_off = istype(boots) && boots.magpulse && H.has_gravity()
	if(!pulse_to_switch_off && !bot.slow_gear_suit())
		return FALSE
	INVOKE_ASYNC(bot, TYPE_PROC_REF(/datum/bot_brain, take_eva_gear_off)) //one input at a time, as a person does it: process() can't wait on it
	return TRUE

/// The boots' pulse off, then the helmet, the tank in the suit's storage and the suit, each a beat (hand_beat()) after the one before; it
/// was all four in one instant. Sleeps: started with INVOKE_ASYNC by the eva_gear_off duty, which looked at the air first and is looked at
/// again after every beat, since the bot may have been pushed out into the middle of something in the meantime.
/datum/bot_brain/proc/take_eva_gear_off()
	var/mob/living/carbon/human/H = owner
	var/obj/item/clothing/shoes/magboots/boots = H.shoes
	if(istype(boots) && boots.magpulse && H.has_gravity())
		hand_beat()
		if(!eva_gear_off_still_fine() || H.shoes != boots || !boots.magpulse)
			return
		boots.attack_self(H)
		bot_log(src, "back inside - magboots off")
	var/obj/item/clothing/suit/S = slow_gear_suit()
	if(!S)
		return
	var/obj/item/clothing/head/helmet = H.head
	if(istype(helmet, /obj/item/clothing/head/helmet/space) || istype(helmet, /obj/item/clothing/head/radiation) || istype(helmet, /obj/item/clothing/head/bomb_hood))
		hand_beat()
		if(!eva_gear_off_still_fine())
			return
		swap_out_worn(helmet, null)
	if(H.s_store) //the tank in its storage would go on the floor with it
		hand_beat()
		if(!eva_gear_off_still_fine())
			return
		swap_out_worn(H.s_store, null)
	hand_beat()
	if(!eva_gear_off_still_fine() || H.wear_suit != S)
		return
	swap_out_worn(S, null)
	bot_log(src, "back inside with nothing out there - took off [S]")

/// Still in air it can breathe, on its feet and not in a fight, after a beat of taking the EVA gear off (take_eva_gear_off()): the gear stays on if not.
/datum/bot_brain/proc/eva_gear_off_still_fine()
	return !QDELETED(owner) && owner.stat == CONSCIOUS && !owner.incapacitated() && state != BOT_STATE_COMBAT && air_is_breathable() && !air_under_threat()

#undef BOT_EVA_RETRY_MIN
#undef BOT_EVA_RETRY_MAX
#undef BOT_EVA_FAILURES_MAX
