// Places a person keeps out of without being told: the line of fire of a running emitter, flames, and anywhere near a tesla
// ball or a singularity. A bot already in one can always walk out (bot_steps_into_hazard() only stops it stepping in).
//
// They aren't all the same. Nobody goes near a ball, whatever they're doing: an engineer left inside the containment
// after the ball came up was dusted by it. A beam or a fire only keeps people out on their way about their day: a barman
// strolled through a burning bar to the theatre, and firefighters do have to get to the fire. An engineer
// setting the engine up has to cross them to reach the grounding rods, and with routes kept off the beams for
// everybody the rods went unwrenched, the tesla took out the grid with nothing to earth it, and the fields ran down and
// let it go (setup_tesla_engine.dm says the same of an earlier try).

/// How often the map of them is redrawn, in deciseconds.
#define BOT_HAZARD_REFRESH 30
/// Open space this many tiles off (through what lets air by), with the air rushing out to it, and it gets back from the edge
#define BOT_BREACH_RANGE 3
/// Under this much air on its tile there's no draft left to throw it, in kPa
#define BOT_BREACH_DRAFT_KPA 20
/// How far from a tesla ball or a singularity a bot will go.
#define BOT_HAZARD_BALL_RANGE 4
/// How far an emitter's beam is followed. They're aimed across an engine room, not across the station.
#define BOT_HAZARD_BEAM_RANGE 24
/// How far a slime's reach is flooded out from where it is.
#define BOT_HAZARD_PEN_REACH 6
/// How near a conscious goliath a route may go: its tentacles reach seven tiles, but a bolt from the accelerator reaches three.
#define BOT_HAZARD_GOLIATH_RANGE 3
#define BOT_HAZARD_BEAM 1
#define BOT_HAZARD_BALL 2
/// Flames: nobody walks into them who'd burn there, whatever it's on its way to. A firefighter sprays from outside them (goals/respond_to_fire.dm),
/// and an engineer that walked through a burning engineering bay to fetch an extinguisher and then to mend a cable died of it.
#define BOT_HAZARD_FIRE 3
/// Broken glass: nothing to anybody in shoes, and a cut foot for anybody without (caltrop, shards.dm). Barefoot bots walked straight over it.
#define BOT_HAZARD_GLASS 4
/// Close to a running supermatter: its radiation, for anybody not in a radiation suit or an engineering hardsuit. An assistant, a
/// chemist and a doctor walking through Meta's Engineering died of it, 1300 to 2300 rads apiece, the crystal at 100%.
#define BOT_HAZARD_RADS 5
/// Within a goliath's reach: for anybody with nothing to shoot it with and not in a mech (bot_steps_into_hazard()).
#define BOT_HAZARD_GOLIATH 6
/// In a running tesla ball's reach: it zaps the nearest living thing it can see within seven tiles when no coil or grounding rod is
/// nearer. Like a beam, it keeps bots out on their way about their day but not from work that needs them there (a field generator
/// to switch back on), and one standing in it with nothing to do there walks out (try_escape_zap()). The ball's own ring
/// (BOT_HAZARD_BALL_RANGE) was all there was: a Chief Engineer who had started the tesla floated five tiles from it with nothing to
/// do for most of a minute and was zapped to death, burn 77 (install_check3, 2026-11-30).
#define BOT_HAZARD_ZAP 7
/// A room with a hole in the hull: for a bot that's seen the hole or been told of it (foundation/atlas_seen.dm), on its way about its day
/// with no suit on. Nobody else knows it's there.
#define BOT_HAZARD_SPACED 8
/// The floor of a room with a fire in it, near the flames: for anybody not there to fight it or dressed for it (keeps_out_of_fire_rooms(),
/// goals/respond_to_fire.dm). Flames alone (BOT_HAZARD_FIRE) kept a route off the burning tiles and no more: an engineer on its way to an air
/// alarm was routed through MetaStation's Library, alight behind its glass door, opened the door on it, and burned to death in there
/// (batch atl_final run6).
#define BOT_HAZARD_FIRE_ROOM 9
/// How far from the flames the floor of their room is out of bounds (BOT_HAZARD_FIRE_ROOM): a hallway with a fire at its far end is still walked along
#define BOT_HAZARD_FIRE_ROOM_NEAR 6
/// A room bigger than this with a hole in it (a hallway) is out of bounds only this far round the hole.
#define BOT_HAZARD_SPACED_ROOM 300
#define BOT_HAZARD_SPACED_NEAR 8
/// Where a shuttle is about to land: its ripples, the shimmer on every tile of it from ten seconds before (code/modules/shuttle/ripple.dm,
/// SHUTTLE_RIPPLE_TIME). Whatever is there when it lands is crushed. Nobody steps on to them, whatever they're doing, and anybody on them gets
/// off (try_escape_landing()). An engineer walking through space to Port Engineering on Hippie crossed the cargo shuttle's dock as it came
/// in and was crushed, the body gone (Bot Shift drill_customer run2, Morgan Vance).
#define BOT_HAZARD_LANDING 10
/// How far a tesla ball's zaps reach (tesla_zap(src, 7, ...) in energy_ball.dm process())
#define BOT_HAZARD_ZAP_RANGE 7
/// The crystal's power from which its radiation counts, and how far out it does then: two tiles at 150, five at about 900, six at the most.
/// Not from any power at all: a crystal sits at 1 to 10 from roundstart (Bot Shift's crystal line), and with the whole room round it
/// out of bounds the engineers couldn't get in to start it, 0 of 4 shifts.
#define BOT_HAZARD_RADS_FROM 150
#define BOT_HAZARD_RADS_RANGE(power) clamp(round(sqrt(power) / 6), 2, 6)

/// How long a tile an emitter's beam crossed stays out of bounds. They fire every ten seconds at the slowest.
#define BOT_HAZARD_BEAM_SEEN (30 SECONDS)

/// Turf -> BOT_HAZARD_*, for everywhere a bot won't step into.
GLOBAL_LIST_EMPTY(bot_hazard_turfs)
/// Turf -> when an emitter's beam last crossed it. The engines turn their beams with reflectors (all three maps), and the line
/// drawn out from each muzzle (bot_mark_beam()) stops at the first one: the far side of it was open ground to the bots, and on
/// Meta an engineer a shift strolled on to it and died there. Where a beam has been is where the next one's going.
GLOBAL_LIST_EMPTY(bot_beam_seen)

/obj/item/projectile/beam/emitter/Moved(atom/OldLoc, Dir)
	. = ..()
	if(isturf(loc))
		GLOB.bot_beam_seen[loc] = world.time
		// Out of bounds from the first beam across it, not from the next redraw up to three seconds on. In Box's laser room the
		// beams turn at reflectors two tiles from the muzzle: three engineers each switched an emitter on, strolled on to the
		// turned part of its line inside those seconds and took four beams apiece there before the map had it.
		if(!GLOB.bot_hazard_turfs[loc])
			GLOB.bot_hazard_turfs[loc] = BOT_HAZARD_BEAM
			station_picture_changed(loc)

/// A shuttle's landing ripples (BOT_HAZARD_LANDING), for the hazard map's redraws.
GLOBAL_LIST_EMPTY(bot_landing_ripples)

/// On the map as they come up, not at the next redraw up to three seconds on: the shuttle is ten seconds behind them, and a bot crosses
/// a dock in two.
/obj/effect/abstract/ripple/Initialize(mapload, time_left)
	. = ..()
	GLOB.bot_landing_ripples += src
	if(isturf(loc))
		GLOB.bot_hazard_turfs[loc] = BOT_HAZARD_LANDING
		station_picture_changed(loc)

/obj/effect/abstract/ripple/Destroy()
	GLOB.bot_landing_ripples -= src
	return ..()

/// Having switched an emitter on, it stands where it is and sees where the beam goes before it strolls anywhere: the first shot is
/// a couple of seconds coming, and where that goes past the first reflector isn't known until it's gone there.
/datum/bot_brain/proc/watch_emitter_fire()
	next_wander_time = max(next_wander_time, world.time + 6 SECONDS)
GLOBAL_VAR_INIT(bot_hazards_refresh_at, 0)

/// The bots' route planners ask this once a tile, and on nearly every tile it's two list reads.
/proc/bot_steps_into_hazard(turf/from, turf/T, mob/living/carbon/human/caller)
	var/hazard = GLOB.bot_hazard_turfs[T]
	if(!hazard)
		return FALSE
	// On to a shuttle's landing only from on it, on the way off: not from broken glass or a beam's line
	if(hazard == BOT_HAZARD_LANDING)
		return GLOB.bot_hazard_turfs[from] != BOT_HAZARD_LANDING
	// Getting out of a fire it's alight in, through the flames is the way out. Stood on hot floor with flames all round it, it found no
	// route at all and stood there burning (gym, plasma fire).
	if(hazard == BOT_HAZARD_FIRE && caller.bot_brain?.pursuing_kind == "flames")
		return FALSE
	// Out of any of them anywhere, but not from the floor round a fire into the flames themselves
	var/from_hazard = GLOB.bot_hazard_turfs[from]
	if(from_hazard && !(hazard == BOT_HAZARD_FIRE && from_hazard == BOT_HAZARD_FIRE_ROOM))
		return FALSE
	if(hazard == BOT_HAZARD_FIRE)
		return !caller.bot_brain?.heat_proof()
	if(hazard == BOT_HAZARD_FIRE_ROOM)
		var/datum/bot_brain/walker = caller.bot_brain
		return walker && walker.keeps_out_of_fire_rooms()
	if(hazard == BOT_HAZARD_GLASS)
		return !caller.shoes
	if(hazard == BOT_HAZARD_SPACED)
		var/datum/bot_brain/knows = caller.bot_brain
		return knows && knows.route_danger_in(T.loc) && knows.keeps_off_spaced()
	if(hazard == BOT_HAZARD_RADS)
		if(bot_rad_suited(caller))
			return FALSE
		// Somebody the radiation has shut in walks out through it. Both doors of MetaStation's emitter room are inside the ring
		// round a crystal at full power: an engineer in there when it came up had no way to anywhere, and being shut in may cross a
		// beam (below), which was all there was left to do. Two of them paced the room across the beams until they dropped, five
		// hits each. A few tiles of radiation on the way out is the lesser thing. Not while is_shut_in() is measuring (bot_doors.dm):
		// the ring is what shuts them in.
		var/datum/bot_brain/shut_in = caller.bot_brain
		return !(shut_in?.shut_in_result && !shut_in.measuring_shut_in)
	if(hazard == BOT_HAZARD_GOLIATH)
		// A miner with the accelerator goes to the beast and shoots it, as it always did (goals/mining.dm mind_fauna(), bot_fighting.dm
		// fight_fauna()); a mech is above the tentacles (they take what stands on the tile) and steers clear of the beast its own way
		// (goals/mining_mech.dm). Anybody else goes round: a first-aid-kit fetch went by a goliath at three tiles at 74 health and was
		// stunned and beaten to death (bm_early run1).
		var/datum/bot_brain/walker = caller.bot_brain
		return !walker || !(walker.in_mech() || walker.find_carried_tool(/obj/item/gun/energy/kinetic_accelerator))
	return hazard == BOT_HAZARD_BALL || caller.bot_brain?.pathing_no_tailgating

/// Whether a flame on T sets the air alight: the plasma or tritium and oxygen hotspot_expose() wants (LINDA_fire.dm).
/proc/bot_flame_would_catch(turf/T)
	var/datum/gas_mixture/air = T?.return_air()
	var/list/gases = air?.moles
	if(!gases || (gases[/datum/gas/oxygen] || 0) < 0.5)
		return FALSE
	return (gases[/datum/gas/plasma] || 0) > 0.5 || (gases[/datum/gas/tritium] || 0) > 0.5

/// Flames on the hazard map within `range` of A: a way they shut is open again in seconds where there's nothing to feed them.
/proc/bot_fire_about(atom/A, range = 4)
	var/turf/center = get_turf(A)
	if(!center)
		return FALSE
	for(var/turf/T as anything in RANGE_TURFS(range, center))
		if(GLOB.bot_hazard_turfs[T] == BOT_HAZARD_FIRE)
			return TRUE
	return FALSE

/// Dressed for radiation: the radiation suit. Not the engineering hardsuit: its armour takes three quarters of a dose off its wearer, but
/// what they've got on comes out contaminated all the same. Engineers going back in to reload the collectors at 1500 power carried it out
/// on their suits, and Medbay, treating them, was where Box's crew died of radiation, 4 to 15 a shift. Only to save a crystal in bad air
/// does it do (goes_in_hardsuit(), goals/setup_supermatter.dm).
/proc/bot_rad_suited(mob/living/carbon/human/H)
	if(istype(H.wear_suit, /obj/item/clothing/suit/radiation))
		return TRUE
	return H.bot_brain && world.time < H.bot_brain.hardsuit_in_rads_until && bot_rad_hardsuit(H.wear_suit)

/// Whether the station's crystal is running hard enough to have radiation round it that the routes keep out of.
/proc/bot_crystal_rads_out()
	var/obj/machinery/power/supermatter_crystal/crystal = GLOB.main_supermatter_engine
	return !QDELETED(crystal) && crystal.power >= BOT_HAZARD_RADS_FROM

/// Where a running crystal's radiation reaches (bot_refresh_hazards()).
/proc/bot_in_crystal_rads(atom/A)
	var/turf/T = get_turf(A)
	return T && GLOB.bot_hazard_turfs[T] == BOT_HAZARD_RADS

/// Redraws GLOB.bot_hazard_turfs (turf -> BOT_HAZARD_*) from what's live now: emitter beams, tesla balls and their reach, singularities, a running crystal's radiation, wormholes, fires, broken glass, slimes' reach, goliaths. Every BOT_HAZARD_REFRESH.
/proc/bot_refresh_hazards()
	GLOB.bot_hazards_refresh_at = world.time + BOT_HAZARD_REFRESH
	var/list/hazards = list()
	for(var/obj/machinery/power/emitter/E as anything in bot_instances_of(/obj/machinery/power/emitter))
		if(E.active && !QDELETED(E))
			bot_mark_beam(hazards, E)
	for(var/turf/T as anything in GLOB.bot_beam_seen)
		if(world.time > GLOB.bot_beam_seen[T] + BOT_HAZARD_BEAM_SEEN)
			GLOB.bot_beam_seen -= T
		else
			hazards[T] = BOT_HAZARD_BEAM
	for(var/obj/singularity/energy_ball/E in GLOB.singularities) // what it can see, as its zaps go by sight: not through a wall
		if(isturf(E.loc))
			for(var/turf/T in view(BOT_HAZARD_ZAP_RANGE, E))
				if(!hazards[T])
					hazards[T] = BOT_HAZARD_ZAP
	for(var/obj/singularity/S as anything in GLOB.singularities)
		for(var/turf/T as anything in RANGE_TURFS(BOT_HAZARD_BALL_RANGE, S))
			hazards[T] = BOT_HAZARD_BALL
	if(length(GLOB.singularities))
		bot_notice_loose_engine() //goals/sabotage_engine.dm
	// A supermatter crystal dusts whatever touches it, lit or not.
	var/obj/machinery/power/supermatter_crystal/crystal = GLOB.main_supermatter_engine
	if(!QDELETED(crystal))
		if(crystal.power >= BOT_HAZARD_RADS_FROM)
			for(var/turf/T as anything in RANGE_TURFS(BOT_HAZARD_RADS_RANGE(crystal.power), crystal))
				hazards[T] = BOT_HAZARD_RADS
		for(var/turf/T as anything in RANGE_TURFS(1, crystal))
			hazards[T] = BOT_HAZARD_BALL
	// Wormholes (the random event): a step into one lands you anywhere, space included. People go round them. In a midround batch
	// (mid1110) the two shifts with wormholes lost 18 and 14 of the crew, eleven of them in space.
	for(var/obj/effect/portal/wormhole/W in GLOB.portals)
		if(isturf(W.loc))
			hazards[W.loc] = BOT_HAZARD_BALL
	var/list/flames = list()
	for(var/obj/effect/hotspot/H as anything in SSair.hotspots)
		var/turf/T = H?.loc
		if(T && !hazards[T])
			hazards[T] = BOT_HAZARD_FIRE
			flames += T
	if(length(flames))
		bot_mark_fire_rooms(hazards, flames)
	for(var/obj/item/shard/S as anything in bot_instances_of(/obj/item/shard))
		var/turf/T = S.loc
		if(isturf(T) && !hazards[T])
			hazards[T] = BOT_HAZARD_GLASS
	for(var/mob/living/simple_animal/slime/S in GLOB.alive_mob_list)
		if(!S.docile && !S.ckey && isturf(S.loc))
			bot_mark_slime_pen(hazards, S)
	// A goliath's reach: nobody with nothing to fight it with takes a route through three tiles of one (bot_steps_into_hazard()). Where a
	// bot's already inside it, it can walk out.
	for(var/mob/living/simple_animal/hostile/asteroid/goliath/G in GLOB.alive_mob_list)
		if(G.stat == CONSCIOUS && isturf(G.loc))
			for(var/turf/T as anything in RANGE_TURFS(BOT_HAZARD_GOLIATH_RANGE, G))
				if(!hazards[T])
					hazards[T] = BOT_HAZARD_GOLIATH
	// The floor of a room with a hole in the hull. Only a bot that knows of the hole keeps out (bot_steps_into_hazard()).
	if(length(GLOB.bot_hull_breaches))
		bot_mark_spaced_rooms(hazards)
	// Where a shuttle's about to land, over whatever else is there
	for(var/obj/effect/abstract/ripple/R as anything in GLOB.bot_landing_ripples)
		if(isturf(R.loc))
			hazards[R.loc] = BOT_HAZARD_LANDING
	station_picture_list_changed(GLOB.bot_hazard_turfs, hazards) // a hazard tile is asked about every search (station_picture.dm)
	GLOB.bot_hazard_turfs = hazards

/// The floor near the flames in each room with a fire in it (BOT_HAZARD_FIRE_ROOM): the room as the atlas has it, so not through a wall or a
/// shut door, and not a burn chamber's. A big fire's every tile isn't looked round: only one in each few, as the next ones over are inside
/// what that one marks but for a tile or two. Only a level the atlas has already: no survey from here.
/proc/bot_mark_fire_rooms(list/hazards, list/flames)
	var/list/looked_round = list()
	for(var/turf/F as anything in flames)
		if(looked_round[F] || !atlas_any(F.z) || bot_fire_meant_to_burn(F))
			continue
		var/datum/atlas_space/S = atlas_space_at(F)
		if(!S)
			continue
		for(var/turf/T as anything in RANGE_TURFS(2, F))
			looked_round[T] = TRUE
		for(var/turf/T as anything in RANGE_TURFS(BOT_HAZARD_FIRE_ROOM_NEAR, F))
			if(!hazards[T] && !T.density && atlas_space_at(T) == S)
				hazards[T] = BOT_HAZARD_FIRE_ROOM

/// The floor of each room with a hole in the hull (GLOB.bot_hull_breaches): a big room's (a hallway's) only round the hole.
/proc/bot_mark_spaced_rooms(list/hazards)
	var/list/done = list()
	var/list/floors = list() //"area z" -> its floor. A hallway with ten holes in it was counted out ten times every refresh.
	for(var/turf/hole as anything in GLOB.bot_hull_breaches)
		if(!isspaceturf(hole))
			continue
		var/area/A = hole.loc
		if(!A || done[A])
			continue
		var/key = "[REF(A)] [hole.z]"
		var/list/floor = floors[key]
		if(!floor)
			floor = list()
			for(var/turf/open/T in A)
				if(T.z == hole.z && !isspaceturf(T))
					floor += T
			floors[key] = floor
		if(length(floor) > BOT_HAZARD_SPACED_ROOM)
			for(var/turf/open/T as anything in RANGE_TURFS(BOT_HAZARD_SPACED_NEAR, hole))
				if(T.loc == A && !isspaceturf(T) && !hazards[T])
					hazards[T] = BOT_HAZARD_SPACED
			continue //another hole in it may be far off: looked at on its own
		done[A] = TRUE
		for(var/turf/T as anything in floor)
			if(!hazards[T])
				hazards[T] = BOT_HAZARD_SPACED

/// The floor a slime could get to, which is the floor of its pen if the doors are shut: wherever the air goes, a few tiles out.
/// Scientists stroll round their department, and a stroll into a pen let the slime out to feed: three died of it in one batch,
/// in corridors nowhere near the lab. Nobody opens a pen with a slime in it, feeding and all of it is done from the console.
/proc/bot_mark_slime_pen(list/hazards, mob/living/simple_animal/slime/S)
	var/list/frontier = list(S.loc)
	hazards[S.loc] = BOT_HAZARD_BALL
	for(var/depth in 1 to BOT_HAZARD_PEN_REACH)
		var/list/next = list()
		for(var/turf/open/T as anything in frontier)
			for(var/turf/open/out as anything in T.atmos_adjacent_turfs)
				if(hazards[out] != BOT_HAZARD_BALL)
					hazards[out] = BOT_HAZARD_BALL
					next += out
		frontier = next

/// On a stroll, about to step into a running emitter's line of fire from outside it. The routes keep off the beams, but a route is
/// planned once and walked for as long as it takes, and the map of them is three seconds old at worst: an engineer on Meta switched
/// the supermatter's emitter on, set off on a stroll planned a second later across the line it had just lit, took four beams and
/// went down, in every Meta shift of a batch. So the tile ahead is looked at as it's stepped on to. Only a stroll: somebody setting
/// the engine up has to cross them (the top of this file). And not somebody the beams have shut in, who crosses to get out as the
/// routes let them: two engineers turned back from every way out of Meta's engine room stood in it for the rest of the shift.
/datum/bot_brain/proc/beam_ahead(turf/next)
	if(pursuing_kind != "wander" || (GLOB.bot_hazard_turfs[next] != BOT_HAZARD_BEAM && GLOB.bot_hazard_turfs[next] != BOT_HAZARD_ZAP))
		return FALSE
	var/turf/here = get_turf(owner)
	return here && !GLOB.bot_hazard_turfs[here] && !is_shut_in()

/// How long before an emitter's next shot is due a bot won't step on to its line of fire, on top of the time it takes to get across, and
/// how long after a shot it waits for the beam to be gone down the line (deciseconds). Emitters fire on SSfastprocess, on time.
#define BOT_BEAM_CROSS_BEFORE 5
#define BOT_BEAM_CROSS_AFTER 3
/// The longest it waits at the edge of a line of fire for its moment: then it goes across, as it always did.
#define BOT_BEAM_WAIT_MAX (12 SECONDS)

/datum/bot_brain
	/// The tile on an emitter's line of fire it's waiting to step on to, and since when (beam_wait())
	var/turf/beam_wait_at
	var/beam_wait_since = 0

/// About to step on to a running emitter's line of fire from outside it, on the way to something (a stroll turns back instead:
/// beam_ahead()): it waits at the edge for a shot to go by and crosses behind it, as a person does, not into the next one. The
/// routes to work go across the beams (the top of this file), and engineers setting the tesla up stepped on to them whenever their
/// routes did: 131 beams taken in 60 Bot Shifts (watch1-5), two a shift. TRUE: wait a moment.
/datum/bot_brain/proc/beam_wait(turf/next)
	var/turf/here = get_turf(owner)
	if(!here || !next || GLOB.bot_hazard_turfs[next] != BOT_HAZARD_BEAM || GLOB.bot_hazard_turfs[here])
		beam_wait_at = null //on it, or nowhere near one: the next wait's a new one
		return FALSE
	// The time it takes to get across: the beam tiles in a row on its way, at its pace
	var/tiles = 0
	for(var/turf/T as anything in current_path)
		if(tiles >= 6 || GLOB.bot_hazard_turfs[T] != BOT_HAZARD_BEAM)
			break
		tiles++
	var/across = max(1, tiles) * max(1, owner.movement_delay())
	var/obj/machinery/power/emitter/firing
	for(var/obj/machinery/power/emitter/E as anything in bot_instances_of(/obj/machinery/power/emitter))
		if(QDELETED(E) || !E.active || !E.powered || E.manual || E.z != next.z || !(E.x == next.x || E.y == next.y) || get_dir(E, next) != E.dir || get_dist(E, next) > BOT_HAZARD_BEAM_RANGE)
			continue
		if(world.time < E.last_shot + BOT_BEAM_CROSS_AFTER || world.time + across + BOT_BEAM_CROSS_BEFORE > E.last_shot + E.fire_delay)
			firing = E
			break
	if(!firing)
		beam_wait_at = null
		return FALSE
	// A new wait: at another tile, or one from a walk long since given up. The same tile is crossed again and again on an engine's
	// errands, and a wait's start kept from the last time ran out the next one before it began.
	if(beam_wait_at != next || world.time > beam_wait_since + BOT_BEAM_WAIT_MAX + 3 SECONDS)
		beam_wait_at = next
		beam_wait_since = world.time
		bot_log(src, "waiting at [firing]'s line of fire for a shot to go by")
		bot_tally("waited for a beam to go by")
	return world.time <= beam_wait_since + BOT_BEAM_WAIT_MAX

/// Switches an emitter on or off the way a player's click on it does (emitter/interact()): the log_game, investigate and admin lines
/// that name who did it, and their prints on it. The bots set `active` themselves, and a traitor that switched off all four of the
/// tesla's emitters left nothing in the engine's log but the field failing five minutes on (Bot Shift watch5 run9, Wren Gallagher:
/// the ball got out and took the SMESes and the gravity generator). A lock is no matter to it, as before: the bots unlock the ones they
/// start themselves.
/datum/bot_brain/proc/switch_emitter(obj/machinery/power/emitter/E, on)
	if(QDELETED(E) || E.active == on)
		return TRUE
	var/was_locked = E.locked
	E.locked = FALSE
	E.interact(owner)
	E.locked = was_locked
	if(E.active != on) //not welded down, or no cable under it, where a click does nothing: the switch as the bots had it
		E.active = on
		if(on) //the first shot a full delay off, as interact() has it
			E.shot_number = 0
			E.fire_delay = E.maximum_fire_delay
		E.update_icon()
		E.investigate_log("turned [on ? "ON" : "OFF"] by [key_name(owner)] at [AREACOORD(E)]", INVESTIGATE_SINGULO)
	return E.active == on

/// Whether an emitter's beam crosses this tile: nowhere to stroll to, or stand.
/proc/bot_turf_in_beam(turf/T)
	return GLOB.bot_hazard_turfs[T] == BOT_HAZARD_BEAM

/// Whether a running tesla ball could zap whoever stands here, or it's the ball's own ring: nowhere to stroll to, or stand about in
/proc/bot_turf_in_zap(turf/T)
	var/hazard = GLOB.bot_hazard_turfs[T]
	return hazard == BOT_HAZARD_ZAP || hazard == BOT_HAZARD_BALL

/// Standing in a tesla ball's reach with nothing to do there: out of it, to the nearest floor beyond it, across space if that's where
/// it is (it pushes off and drifts as it would anywhere out there). A bot on its way somewhere, or at work that needs it there, is left
/// to it. In the ball's own ring it always goes: nobody goes near a ball, whatever they're doing.
/datum/bot_brain/proc/try_escape_zap()
	var/turf/here = get_turf(owner)
	var/hazard = here && GLOB.bot_hazard_turfs[here]
	if((hazard != BOT_HAZARD_ZAP && hazard != BOT_HAZARD_BALL) || owner.buckled || owner.incapacitated())
		return FALSE
	if(pursuing_kind == "flames" && pursue_target && !bot_turf_in_zap(get_turf(pursue_target)))
		return TRUE //on its way out
	if(hazard == BOT_HAZARD_ZAP && (state != BOT_STATE_WANDER || current_goal || (pursuing_kind && length(current_path))))
		return FALSE
	var/turf/out = bot_way_out_of_zap(here, src)
	if(!out)
		return FALSE
	if(state == BOT_STATE_GOAL)
		drop_goals("too close to the tesla")
	bot_log(src, "in the tesla's reach at [bot_coord(here)] with nothing to do here - getting out to [bot_coord(out)]")
	bot_tally("got away from the tesla")
	pursue(out, "flames", force = TRUE)
	note_no_way_out(out, here)
	return TRUE

/// Stood where a shuttle's about to land (BOT_HAZARD_LANDING): off it to the nearest floor that isn't, whatever it's doing, as a player
/// steps off the shimmer. Out in space in a suit, the nearest tile of space off it will do.
/datum/bot_brain/proc/try_escape_landing()
	var/turf/here = get_turf(owner)
	if(!here || GLOB.bot_hazard_turfs[here] != BOT_HAZARD_LANDING || owner.buckled || owner.incapacitated())
		return FALSE
	if(pursuing_kind == "flames" && pursue_target && GLOB.bot_hazard_turfs[get_turf(pursue_target)] != BOT_HAZARD_LANDING)
		return TRUE //on its way off
	var/turf/out = bot_way_out_of_zap(here, src, isspaceturf(here))
	if(!out)
		return FALSE
	if(state == BOT_STATE_GOAL)
		drop_goals("a shuttle's coming in where it stands")
	bot_log(src, "a shuttle's about to land on me at [bot_coord(here)] - getting off to [bot_coord(out)]")
	bot_tally("got off a shuttle's landing")
	pursue(out, "flames", force = TRUE)
	note_no_way_out(out, here)
	return TRUE

/datum/bot_brain
	/// Ways out of a hazard (try_escape_zap(), try_escape_radiation()) it was sent for from no_way_out_from and found no route to -> until when
	var/list/no_way_out_until
	var/turf/no_way_out_from

/// After the walk out of a hazard to `out` was asked for from `here`: no route, so not that floor again from here for a while.
/datum/bot_brain/proc/note_no_way_out(turf/out, turf/here)
	if(length(current_path) || get_turf(owner) != here)
		return
	if(here != no_way_out_from || LAZYLEN(no_way_out_until) > 30)
		no_way_out_until = null
		no_way_out_from = here
	LAZYSET(no_way_out_until, out, world.time + 20 SECONDS) //as long as a failed search's region is kept (BOT_REGION_FLOOD_TTL)

/// Whether a floor out of a hazard is one it can't get to from where it stands, as far as it knows: a walk there from here found no
/// route a moment ago (note_no_way_out()), or a search that found no way showed it outside the reach of here (known_out_of_reach()).
/datum/bot_brain/proc/no_way_out_to(turf/out)
	if(get_turf(owner) == no_way_out_from && LAZYACCESS(no_way_out_until, out) > world.time)
		return TRUE
	return known_out_of_reach(out)

/// The nearest floor out of every ball's reach (and the crystal's), by the way air goes: through space too, which the floor round a
/// tesla's cage usually is, though it isn't somewhere to stop. With `bot`, passed over: a floor a search of its that found no way, a
/// moment ago, showed it can't get to from here (no_way_out_to()). A Chief Engineer walled in on a tile in the tesla's
/// reach was sent for the same floor every tenth of a second, a route search each time (Bot Shift blockers13 run11, Pat Holloway);
/// with nothing it can get to, it's left for the region's twenty seconds.
/// With `space_ok`, a tile of space will do as well: for one already out there in a suit (try_escape_landing()).
/proc/bot_way_out_of_zap(turf/from, datum/bot_brain/bot, space_ok = FALSE)
	if(!isturf(from))
		return null
	var/list/seen = list()
	seen[from] = TRUE
	var/list/frontier = list(from)
	for(var/depth in 1 to 16)
		var/list/next = list()
		for(var/turf/T as anything in frontier)
			var/list/around = isopenturf(T) ? T:atmos_adjacent_turfs : null
			if(!length(around) && isspaceturf(T)) // space keeps no adjacency to space
				around = list()
				for(var/dir in GLOB.cardinals)
					var/turf/N = get_step(T, dir)
					if(N && !N.density)
						around += N
			for(var/turf/N as anything in around)
				if(seen[N])
					continue
				seen[N] = TRUE
				if(is_blocked_turf(N, TRUE) || bot_turf_is_deadly(N))
					continue
				var/kind = GLOB.bot_hazard_turfs[N]
				// Nor an emitter's line of fire: a tile a beam crosses is marked as the beam, not as the ball's reach, and the nearest
				// floor out was the one in front of the tesla's south emitters. An engineer who'd looked in on the engine walked out on
				// to it and took five beams there over a minute (Bot Shift watch5 run11, Charlie Vasquez).
				if((space_ok || !isspaceturf(N)) && kind != BOT_HAZARD_ZAP && kind != BOT_HAZARD_BALL && kind != BOT_HAZARD_RADS && kind != BOT_HAZARD_BEAM && kind != BOT_HAZARD_LANDING && !bot?.no_way_out_to(N))
					return N
				next += N
		frontier = next
	return null

/// Whether a cyborg's route would step into a line of fire or up to a ball from outside one (goals/silicon.dm). The cyborgs
/// had no such rule: a medical cyborg stood in the supermatter's beam on Meta seeing to somebody who'd been shot there, and
/// took 597 beams in a shift.
/proc/bot_borg_steps_into_hazard(turf/from, turf/T)
	var/hazard = GLOB.bot_hazard_turfs[T]
	return (hazard == BOT_HAZARD_BEAM || hazard == BOT_HAZARD_BALL || hazard == BOT_HAZARD_LANDING) && !GLOB.bot_hazard_turfs[from]

/// Stood in an emitter's line of fire, going nowhere: out of it, to the nearest floor that isn't. Everybody an emitter killed
/// took the first beam walking and the rest standing where it hit them, four or five beams over ten seconds.
/datum/bot_brain/proc/try_step_out_of_beam()
	var/turf/open/here = owner.loc
	if(!istype(here) || GLOB.bot_hazard_turfs[here] != BOT_HAZARD_BEAM || owner.buckled || owner.incapacitated())
		return FALSE
	if(pursuing_kind && length(current_path))
		return FALSE //on its way through
	for(var/turf/open/out as anything in here.atmos_adjacent_turfs)
		if(GLOB.bot_hazard_turfs[out] || isspaceturf(out) || is_blocked_turf(out, TRUE) || bot_sidestep_is_unsafe(here, out))
			continue
		bot_log(src, "stood in an emitter's line of fire at [bot_coord(here)] - out of it")
		bot_tally("stepped out of a beam")
		owner.Move(out, get_dir(here, out))
		return TRUE
	return FALSE

/// The first field generator along `dir` from T within `reach` steps with nothing solid between, as list(generator, steps). Null if there's none.
/proc/bot_field_generator_along(turf/T, dir, reach)
	for(var/steps in 1 to reach)
		T = get_step(T, dir)
		if(!T || T.density)
			return null
		if(GLOB.bot_field_generator_turfs[T])
			var/obj/machinery/field/generator/G = locate() in T
			return G ? list(G, steps) : null
	return null

/// Whether a containment field is up on T, or comes up there once the generators either side of it are both on. That's the line between two of
/// them no more than eight tiles apart (setup_field() in field_generator.dm) with one of them on. With `pending`, two bolted down ones that are
/// both still off count too, for a ring that's being switched on.
/proc/bot_turf_on_field_line(turf/T, pending = FALSE)
	if(GLOB.bot_field_turfs[T])
		return TRUE
	for(var/dir in list(NORTH, EAST))
		var/list/one = bot_field_generator_along(T, dir, 7)
		if(!one)
			continue
		var/list/other = bot_field_generator_along(T, turn(dir, 180), 8 - one[2])
		if(!other)
			continue
		var/obj/machinery/field/generator/first = one[1]
		var/obj/machinery/field/generator/second = other[1]
		if(first.active || second.active || (pending && first.anchored && second.anchored))
			return TRUE
	return FALSE

/// Whether a field generator that's on will shut in whoever stands on T. That's its line (bot_turf_on_field_line()), the generator's own tile, and
/// inside the ring, where every way runs into one of those within eight tiles.
/proc/bot_turf_in_field_ring(turf/T)
	if(!isturf(T) || !length(GLOB.bot_field_generator_turfs))
		return FALSE
	var/near = FALSE
	for(var/obj/machinery/field/generator/G as anything in bot_instances_of(/obj/machinery/field/generator))
		if(!QDELETED(G) && G.active && G.z == T.z && get_dist(G, T) <= 9)
			near = TRUE
			break
	if(!near)
		return FALSE
	// The whole ring once any of it is on. An engineer switched on one side of the singularity's ring, strolled to the line between two
	// generators on the other side that were still off, and stopped there. Another engineer switched those on, the field came up on it
	// and held it there till its tank ran out (Bot Shift night10b run1, Jude Marlowe).
	if(GLOB.bot_field_generator_turfs[T] || bot_turf_on_field_line(T, TRUE))
		return TRUE
	for(var/dir in GLOB.cardinals)
		var/turf/step = T
		var/shut = FALSE
		for(var/i in 1 to 8)
			step = get_step(step, dir)
			if(!step || step.density)
				break
			if(GLOB.bot_field_generator_turfs[step] || bot_turf_on_field_line(step, TRUE))
				shut = TRUE
				break
		if(!shut)
			return FALSE
	return TRUE

/// Stood where a field generator that's on will shut it in (bot_turf_in_field_ring()) with nothing to do there. It walks off to the nearest floor
/// out of the ring. The field comes up about fifteen seconds after the generators at both ends are on, and whoever's on its line is shocked and
/// shut in where they stand. A Chief Engineer switched on the last generator of the tesla's ring, strolled on to its line and stood there. The
/// field came up round it, and it suffocated there when its tank ran out 14 minutes later (Bot Shift night6 run9, Bailey Rourke).
/datum/bot_brain/proc/try_step_off_field_line()
	var/turf/here = get_turf(owner)
	if(!here || owner.buckled || owner.incapacitated() || !bot_turf_in_field_ring(here))
		return FALSE
	if(pursuing_kind == "flames" && pursue_target && !bot_turf_in_field_ring(get_turf(pursue_target)))
		return TRUE //on its way out
	if(state != BOT_STATE_WANDER || current_goal || (pursuing_kind && length(current_path)))
		return FALSE
	var/turf/out = bot_way_out_of_field_ring(here, src)
	if(!out)
		return FALSE
	bot_log(src, "stood where the field generators will shut it in at [bot_coord(here)] - getting out to [bot_coord(out)]")
	bot_tally("got off a field line")
	pursue(out, "flames", force = TRUE)
	note_no_way_out(out, here)
	return TRUE

/// The nearest floor out of every field generator's ring (bot_turf_in_field_ring()), by the way air goes and eight tiles out at most. A floor a
/// search of its showed it can't get to from here a moment ago is passed over (no_way_out_to()).
/proc/bot_way_out_of_field_ring(turf/from, datum/bot_brain/bot)
	var/list/seen = list()
	seen[from] = TRUE
	var/list/frontier = list(from)
	for(var/depth in 1 to 8)
		var/list/next = list()
		for(var/turf/T as anything in frontier)
			var/list/around = isopenturf(T) ? T:atmos_adjacent_turfs : null
			if(!length(around) && isspaceturf(T)) // space keeps no adjacency to space
				around = list()
				for(var/dir in GLOB.cardinals)
					var/turf/N = get_step(T, dir)
					if(N && !N.density)
						around += N
			for(var/turf/N as anything in around)
				if(seen[N])
					continue
				seen[N] = TRUE
				if(is_blocked_turf(N, TRUE) || bot_turf_is_deadly(N))
					continue
				if(!isspaceturf(N) && !GLOB.bot_hazard_turfs[N] && !bot_turf_in_field_ring(N) && !bot?.no_way_out_to(N))
					return N
				next += N
		frontier = next
	return null

/// Follows an emitter's muzzle out to the first thing that would stop its beam.
/proc/bot_mark_beam(list/hazards, obj/machinery/power/emitter/E)
	var/turf/T = get_turf(E)
	for(var/i in 1 to BOT_HAZARD_BEAM_RANGE)
		T = get_step(T, E.dir)
		if(!T || T.density)
			return
		for(var/obj/O in T)
			if(O.density)
				return
		hazards[T] = BOT_HAZARD_BEAM

/// Near a running crystal in nothing against its radiation: out, whatever it was at, the way it gets out of flames (goals/respond_to_fire.dm).
/// An officer who answered a call in Engineering chased a suspect round the supermatter at 1444 power, stuck there for minutes, and died
/// of 3000 rads. The routes keep everybody out of there (bot_steps_into_hazard()), but not whoever's already in it.
/datum/bot_brain/proc/try_escape_radiation()
	var/turf/here = get_turf(owner)
	if(!here || GLOB.bot_hazard_turfs[here] != BOT_HAZARD_RADS || owner.buckled || bot_rad_suited(owner))
		return FALSE
	if(pursuing_kind == "flames" && pursue_target && GLOB.bot_hazard_turfs[get_turf(pursue_target)] != BOT_HAZARD_RADS)
		return TRUE //on its way out
	if(walking_out_of_rads())
		return FALSE
	var/turf/out = bot_way_out_of_rads(here, src)
	if(!out)
		return FALSE
	switch(state)
		if(BOT_STATE_ARREST)
			end_arrest("too close to the crystal")
		if(BOT_STATE_COMBAT)
			disengage_combat("too close to the crystal")
	if(state == BOT_STATE_GOAL)
		drop_goals("too close to the crystal")
	bot_log(src, "too close to the crystal with nothing on against it - getting out to [bot_coord(out)]")
	bot_tally("got away from the crystal")
	pursue(out, "flames", force = TRUE)
	note_no_way_out(out, here)
	return TRUE

/// Its walk takes it out of the radiation within a ring's width (six tiles round a crystal at full power), and none of the rest of the
/// walk is in it. A bot shut in by the ring gets to cross it (bot_pathing_permissive.dm), and it was turned back at the near edge
/// whenever its brain looked before the middle.
/datum/bot_brain/proc/walking_out_of_rads()
	if(!pursuing_kind || !length(current_path))
		return FALSE
	var/in_rads = 0
	var/out = FALSE
	for(var/turf/T as anything in current_path)
		if(GLOB.bot_hazard_turfs[T] == BOT_HAZARD_RADS)
			if(out)
				return FALSE
			if(++in_rads > 12)
				return FALSE
		else
			out = TRUE
	return out

/datum/bot_brain
	var/rads_noted = FALSE

/// The first time a bot's radiation passes what's safe: where it was, what radioactive things are about it, how far the crystal is.
/// For finding where a shift's radiation sickness comes from (Box lost 4 to 15 a shift to it, with nobody near its supermatter).
/datum/bot_brain/proc/note_radiation()
	if(rads_noted || owner.radiation <= RAD_MOB_SAFE)
		return
	rads_noted = TRUE
	var/list/sources = list()
	for(var/atom/movable/A in range(7, owner))
		var/datum/component/radioactive/R = A.GetComponent(/datum/component/radioactive)
		if(R)
			sources += "[A] ([round(R.strength)])"
	var/obj/machinery/power/supermatter_crystal/crystal = GLOB.main_supermatter_engine
	var/crystal_at = (crystal && crystal.z == owner.z) ? "[get_dist(owner, crystal)] tiles from the crystal ([round(crystal.power)] power)" : "no crystal here"
	bot_log(src, "IRRADIATED: [round(owner.radiation)] rads at [bot_coord(get_turf(owner))] in [get_area_name(owner, TRUE)], [crystal_at]; radioactive about: [length(sources) ? english_list(sources) : "nothing"]")
	bot_tally("irradiated")

/// The nearest floor out of the crystal's reach that can be walked to. With `bot`, not one a search of its just showed it can't get to
/// from here (bot_way_out_of_zap()).
/proc/bot_way_out_of_rads(turf/open/from, datum/bot_brain/bot)
	if(!istype(from))
		return null
	var/list/seen = list()
	seen[from] = TRUE
	var/list/frontier = list(from)
	for(var/depth in 1 to 12)
		var/list/next = list()
		for(var/turf/open/T as anything in frontier)
			for(var/turf/open/N as anything in T.atmos_adjacent_turfs)
				if(seen[N])
					continue
				seen[N] = TRUE
				if(isspaceturf(N) || is_blocked_turf(N, TRUE) || bot_turf_is_deadly(N))
					continue
				if(GLOB.bot_hazard_turfs[N] != BOT_HAZARD_RADS && GLOB.bot_hazard_turfs[N] != BOT_HAZARD_BALL && !bot?.no_way_out_to(N))
					return N
				next += N
		frontier = next
	return null


// ---------------------------------------------------------------------------------------------
// Footing
// ---------------------------------------------------------------------------------------------

// Slips (the user, 2026-11-04: aware of them, as a person is, in their own time, and still slipping now and then). A wet floor is walked
// over, since walking doesn't slip you on water (_open.dm handle_slip(), NO_SLIP_WHEN_WALKING). A banana peel, soap, lube or ice puts you
// down walking or not, so that's stepped round, a tile to the side, if there's one free. What's two tiles ahead gets one look, and the
// look doesn't always catch it: less often in a hurry, more often for the careful. Bots ran on to everything, the clown's peels included.

/// Out of a hundred, the chance it sees what's on a tile in time.
#define BOT_FOOTING_SEEN 80
#define BOT_FOOTING_SEEN_HURRIED 55
/// How long one look at a tile stands, seen or missed.
#define BOT_FOOTING_LOOK (30 SECONDS)

/datum/bot_brain
	/// REF(turf) -> until when what it saw (or missed) there stands. Positive: seen. Negative: missed.
	var/list/footing_looks
	/// Walking because of the floor, not because a goal asked it to.
	var/walking_for_footing = FALSE
	/// Set by a Bot Gym scenario: the chance it sees something, instead of the usual.
	var/footing_attention
	/// mind_the_footing() wants the walk to wait a moment (pick_up_in_the_way()). The walk clears it.
	var/footing_wait = FALSE
	/// A peel or a bar of soap it's picking up out of the way (weakref), and until when that's let take.
	var/datum/weakref/slip_pickup
	var/slip_pickup_until = 0

/// What stepping on to T would put it on the floor with, as it's dressed: "wet" (water, which walking over is fine on), "slip" (a peel,
/// soap, lube or ice, which walking won't help with), or null.
/datum/bot_brain/proc/slip_on(turf/T)
	if(!isopenturf(T) || !(owner.status_flags & CANKNOCKDOWN))
		return null
	// Asked of two or three tiles on every step, and nearly every one is dry floor with nothing on it that has a component at all:
	// GetComponent() is only called of what has any (datum_components is null on most things), and the shoes are only looked at
	// once there's something to slip on. The same answers.
	var/datum/component/wet_floor/W = T.datum_components ? T.GetComponent(/datum/component/wet_floor) : null
	if(W && W.highest_strength != TURF_DRY)
		if(W.highest_strength == TURF_WET_WATER)
			return has_noslip_shoes() ? null : "wet" //goals/janitor.dm
		return "slip" //lube and ice: galoshes don't help
	for(var/atom/movable/AM in T)
		if(!AM.datum_components)
			continue
		var/datum/component/slippery/S = AM.GetComponent(/datum/component/slippery)
		if(S)
			if(has_noslip_shoes())
				return null
			return (S.lube_flags & NO_SLIP_WHEN_WALKING) ? "wet" : "slip"
	return null

/// Whether it's seen what's on T in time. One look a tile, so looking again and again doesn't see everything sooner or later.
/datum/bot_brain/proc/sees_footing(turf/T)
	var/key = REF(T)
	var/look = LAZYACCESS(footing_looks, key)
	if(look && abs(look) > world.time)
		return look > 0
	var/chance = footing_attention
	if(isnull(chance))
		var/hurried = state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST || istype(current_goal, /datum/bot_goal/run_from)
		chance = (hurried ? BOT_FOOTING_SEEN_HURRIED : BOT_FOOTING_SEEN) + (is_paranoid() ? 10 : 0) + (owner.m_intent == MOVE_INTENT_WALK ? 10 : 0)
	var/seen = prob(chance)
	LAZYSET(footing_looks, key, seen ? world.time + BOT_FOOTING_LOOK : -(world.time + BOT_FOOTING_LOOK))
	if(seen)
		bot_log_verbose(src, "saw [slip_on(T)] floor at [bot_coord(T)]")
	return seen

/// What it knows is underfoot there without a look: the floor it has just wet itself (a janitor's mopping, goals/janitor.dm). Seen, for
/// `how_long`.
/datum/bot_brain/proc/note_footing(turf/T, how_long)
	if(T)
		LAZYSET(footing_looks, REF(T), world.time + how_long)

/// Slipped: what it slipped on is known to be there now, as anybody who's just gone down on a peel knows. A look at a tile stands 30 s
/// either way, and one that missed the peel had an officer walk a prisoner over the same banana peel four times in three seconds, down
/// each time and the prisoner let go, till it gave up on taking them in (Bot Shift fin1205b run4, Harper Nwosu).
/mob/living/carbon/human/slip(knockdown_amount, obj/O, lube, paralyze, forcedrop)
	. = ..()
	if(. && bot_brain)
		bot_brain.note_footing(get_turf(O) || get_turf(src), 2 MINUTES)

/// About to step on to `next`: what's underfoot two tiles ahead is looked at. Water ahead, and it walks till it's past. Something that'll
/// put it down anyway, and it takes the tile beside it if one's free and goes on from there. Returns the tile to step on to.
/datum/bot_brain/proc/mind_the_footing(turf/next)
	var/turf/here = get_turf(owner)
	var/turf/after = length(current_path) >= 2 ? current_path[2] : null
	var/wet_ahead = FALSE
	// What's on the next tile is asked once: it was asked again further down, with nothing in between that changes the answer.
	var/next_footing = slip_on(next)
	if(next_footing == "wet" && sees_footing(next))
		wet_ahead = TRUE
	if(after && slip_on(after) == "wet" && sees_footing(after))
		wet_ahead = TRUE
	if(wet_ahead && owner.m_intent != MOVE_INTENT_WALK)
		bot_log(src, "wet floor ahead - walking")
		owner.toggle_move_intent()
		walking_for_footing = TRUE
	else if(!wet_ahead && walking_for_footing && slip_on(here) != "wet")
		walking_for_footing = FALSE
		if(owner.m_intent == MOVE_INTENT_WALK && !walking_for_goal)
			owner.toggle_move_intent()
	if(next_footing != "slip" || !sees_footing(next) || !here)
		return next
	// Round it, a step at a time: aside, along past it, and back on to the route. A diagonal step is two straight ones to this engine
	// (atom/movable/Move()), and the first of them went on to the peel.
	if(!after)
		return null //the slippery tile's where the walk ends (the peel it's come to pick up): it stops beside it
	if(get_dist(next, after) != 1)
		return next
	var/ahead = get_dir(here, next)
	var/obj/item/card/id/id_card = owner.get_idcard(TRUE)
	for(var/side_dir in list(turn(ahead, 90), turn(ahead, -90)))
		var/turf/aside = get_step(here, side_dir)
		var/turf/past = get_step(next, side_dir)
		var/turf/beyond = get_step(after, side_dir)
		if(!aside || !past || !beyond || slip_on(aside) || slip_on(past) || slip_on(beyond))
			continue
		if(!here.bot_reachable_strict(owner, aside, id_card, TRUE) || !aside.bot_reachable_strict(owner, past, id_card, TRUE) || !past.bot_reachable_strict(owner, beyond, id_card, TRUE) || !beyond.bot_reachable_strict(owner, after, id_card, TRUE))
			continue
		bot_log(src, "stepping round the [slip_thing(next)] at [bot_coord(next)]")
		current_path.Cut(1, 2)
		current_path.Insert(1, aside, past, beyond)
		return aside
	pick_up_in_the_way(next)
	return next

/// No way round what's slippery on `next`, a maintenance corridor one tile wide. A peel or a bar of soap is picked up first, as a person
/// does, and the walk waits for it (footing_wait). An officer walking a prisoner went down on the same peel four times in a row, let go of
/// the prisoner each time and gave up taking them in (Bot Shift night2 run1, Alex Reyes). Three seconds at most, then it walks on.
/datum/bot_brain/proc/pick_up_in_the_way(turf/next)
	var/obj/item/thing
	for(var/obj/item/I in next)
		if(!I.anchored && I.w_class <= WEIGHT_CLASS_NORMAL && I.datum_components && I.GetComponent(/datum/component/slippery))
			thing = I
			break
	if(!thing)
		return
	if(slip_pickup?.resolve() == thing)
		if(world.time < slip_pickup_until)
			footing_wait = TRUE //still at it
		return
	if(!hand_free_for_pickup() || owner.incapacitated())
		return
	slip_pickup = WEAKREF(thing)
	slip_pickup_until = world.time + 3 SECONDS
	footing_wait = TRUE
	bot_log(src, "no way round the [thing] at [bot_coord(next)] - picking it up")
	INVOKE_ASYNC(src, PROC_REF(take_up_slip_thing), thing)

/// Picked up and put in the bag (put_away(), bot_human.dm).
/datum/bot_brain/proc/take_up_slip_thing(obj/item/thing)
	if(try_pickup_target(thing) && !QDELETED(thing) && (thing in owner.held_items))
		put_away(thing, allow_equip = FALSE)

/// What's slippery there, for the log.
/datum/bot_brain/proc/slip_thing(turf/T)
	for(var/atom/movable/AM in T)
		if(AM.GetComponent(/datum/component/slippery))
			return AM.name
	return "slippery floor"


// ---------------------------------------------------------------------------------------------
// Breach
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// Not before then: its next step back from a breach, a walk's pace after the last
	var/next_breach_step = 0
	/// When it last logged getting back from one
	var/breach_noted_at = -INFINITY
	/// When a tile gone to space near it last set it looking (bot_breach_alarm()): one alarm a second
	var/breach_alarm_at = -INFINITY

/// A tile just gone to space (the ChangeTurf() hook, goals/repair_hull.dm). A person stood a few tiles off sees the floor go and feels the
/// wind, and gets back within half a second; the brain looks round once a second (SSprocessing), and a short corridor's air is gone in
/// under one. In the g58a A/B (night 2026-12-06) 6 of 7 bots looked just before the floor went, were thrown a tile towards the hole 0.7 s
/// later, and looked again with the air gone and the draft over, a tile from open space. Each bot within BOT_BREACH_RANGE tiles is set
/// to look after a person's reaction time; one alarm a second each, for a bomb's worth of holes at once.
/proc/bot_breach_alarm(turf/T)
	if(istype(T, /turf/open/space/transit))
		return //a shuttle under way
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(QDELETED(B))
			continue
		var/mob/living/M = B.owner
		if(QDELETED(M) || M.z != T.z || get_dist(M, T) > BOT_BREACH_RANGE || world.time < B.breach_alarm_at + 1 SECONDS)
			continue
		B.breach_alarm_at = world.time
		addtimer(CALLBACK(B, TYPE_PROC_REF(/datum/bot_brain, try_get_back_from_breach)), rand(2, 4))

/// How many tiles off the nearest open space is that the air on `start` gets out to (through what lets air by, so not past a window),
/// within `depth` tiles; 0 if none.
/proc/bot_breach_distance(turf/open/start, depth)
	if(!istype(start))
		return 0
	var/list/seen = list()
	seen[start] = TRUE
	var/list/edge = list(start)
	for(var/i in 1 to depth)
		var/list/next = list()
		for(var/turf/open/T as anything in edge)
			for(var/turf/open/A as anything in T.atmos_adjacent_turfs)
				if(seen[A])
					continue
				seen[A] = TRUE
				if(SSpathfinder.space_type_cache[A.type])
					return i
				next += A
		edge = next
	return 0

/// Open space a few tiles off with the room's air rushing out to it, and no suit: the air throws a person stood in the draft out into the
/// hole (experience_pressure_difference(), living.dm), so a person gets back from the edge. A bot that stepped back one tile from a dock gone
/// to space and stood there, its walk given up, was thrown back to the edge by the air half a second later and out with the next push (gym:
/// the floor ahead turns to space, the g54 set, night 2026-12-05). With no walk under way; a step at a walk's pace until it's more than
/// BOT_BREACH_RANGE tiles off, or no tile round it is further.
/datum/bot_brain/proc/try_get_back_from_breach()
	if(QDELETED(owner) || pursuing_kind || world.time < next_breach_step || owner.buckled || !(owner.mobility_flags & MOBILITY_MOVE))
		return FALSE
	var/turf/open/here = get_turf(owner)
	if(!istype(here) || SSpathfinder.space_type_cache[here.type])
		return FALSE //out already: drifting back is try_drift_back()'s
	if(is_space_protected_without_boots())
		return FALSE //suited and on air: the hole's no worse than space (an engineer at a breach it's mending)
	var/mob/living/carbon/human/H = owner
	if(istype(H) && istype(H.shoes, /obj/item/clothing))
		var/obj/item/clothing/S = H.shoes
		if(S.clothing_flags & NOSLIP)
			return FALSE //magboots on: the air doesn't move it (human_movement.dm)
	var/datum/gas_mixture/air = here.return_air()
	if(!air || air.return_pressure() < BOT_BREACH_DRAFT_KPA)
		return FALSE
	// Any open space round it at all, before the search through what lets air by. (Not the turf's excited: with the native engine owning
	// the awake turfs, tile_engine.dm, DM's copy isn't kept, and the reflex never fired in the gym.)
	var/space_round = FALSE
	for(var/turf/T as anything in RANGE_TURFS(BOT_BREACH_RANGE, here))
		if(SSpathfinder.space_type_cache[T.type])
			space_round = TRUE
			break
	if(!space_round)
		return FALSE
	var/hole = bot_breach_distance(here, BOT_BREACH_RANGE)
	if(!hole)
		return FALSE
	var/turf/best
	var/best_off = hole
	for(var/direction in GLOB.cardinals)
		var/turf/open/T = get_step(here, direction)
		if(!istype(T) || T.density || SSpathfinder.space_type_cache[T.type] || is_blocked_turf(T, TRUE) || bot_sidestep_is_unsafe(here, T))
			continue
		var/off = bot_breach_distance(T, BOT_BREACH_RANGE) || BOT_BREACH_RANGE + 1
		if(off > best_off)
			best = T
			best_off = off
	if(!best)
		return FALSE
	if(world.time > breach_noted_at + 10 SECONDS)
		bot_log(src, "open space [hole] tile\s off with the air rushing out to it - getting back from the edge")
		bot_tally("got back from a breach")
	breach_noted_at = world.time
	next_breach_step = world.time + 3
	if(!step_towards(owner, best))
		return FALSE
	if(best_off <= BOT_BREACH_RANGE)
		addtimer(CALLBACK(src, PROC_REF(try_get_back_from_breach)), 3) //on back, a step at a time
	return TRUE

// ---------------------------------------------------------------------------------------------
// Adrift
// ---------------------------------------------------------------------------------------------

// Out in space with nothing to push off and no jetpack running: an engineer crossing a gap by the walls pushed off into the open, drifted
// for thirteen minutes and ran out of air. A player throws something the other way and rides the push back (carbon.dm throw_item(),
// newtonian_move()): the least use to it first, the ID, the tank, the jetpack and a gun never. With nothing left to throw, it calls for help.

/datum/bot_brain
	var/next_drift_throw = 0
	var/next_drift_call = 0
	/// When it called for help out there; it says so once it's back in, and answers asked about it (bot_chatter.dm adrift_answer())
	var/drift_called_for_help = 0
	var/drift_back_at = -INFINITY

/// Adrift in space with no gravity and nothing to push off: switches a jetpack on, or throws the least useful thing it carries away from the nearest ground to drift back, or calls for help with nothing to throw.
/datum/bot_brain/proc/try_drift_back()
	var/turf/here = get_turf(owner)
	if(drift_called_for_help && here && !isspaceturf(here))
		drift_called_for_help = 0
		drift_back_at = world.time
		bot_log(src, "made it back in after calling for help")
		bot_say(owner, ";[pick("Never mind, I've made it back in. Thanks!", "All good, I made it back inside.", "Made it back in on my own, no need to come out.")]")
	if(!isspaceturf(here) || owner.has_gravity() || owner.incapacitated() || world.time < next_drift_throw)
		return FALSE
	if(owner.Process_Spacemove(0))
		return try_out_of_space_pocket() //something to push off, or a jetpack under it
	// A jetpack with gas in it is the way back: switched on if it's off, never called for. Process_Spacemove(0) above only counts one
	// with its stabilizers on, so an explorer flying to a ruin on one, between moves at the edge of the level, radioed "Anybody with a
	// jetpack?" with one on its back, and somebody went out looking for it.
	var/obj/item/tank/jetpack/J = worn_jetpack()
	if(J && bot_jetpack_fuel(J) > 0.02)
		if(!J.on)
			J.turn_on(owner)
			bot_log(src, "adrift - switched the jetpack on")
		return FALSE
	var/turf/ground = nearest_solid_ground()
	if(!ground)
		return FALSE
	var/toward = get_dir(here, ground)
	if(owner.inertia_dir && (owner.inertia_dir & toward))
		return FALSE //on its way already: the drift carries it
	next_drift_throw = world.time + 2 SECONDS
	var/obj/item/I = throwaway_item()
	if(!I)
		if(world.time >= next_drift_call)
			next_drift_call = world.time + 1 MINUTES
			drift_called_for_help = world.time
			bot_log(src, "adrift with nothing to throw - calling for help")
			bot_say(owner, ";Help! I'm adrift out in space at [here.x], [here.y], nothing to push off from. Anybody with a jetpack?")
		return FALSE
	if(!ready_in_hand(I))
		return FALSE
	var/turf/away = get_ranged_target_turf(owner, turn(toward, 180), 5)
	bot_log(src, "adrift - throwing [I] the other way to push back towards [bot_coord(ground)]")
	bot_tally("threw something to drift back")
	owner.face_atom(away)
	owner.throw_item(away)
	return TRUE

/datum/bot_brain
	var/next_pocket_check = 0

/// Out in space shut in by windows and grilles, with no way out that isn't through one: breaks out toward the nearest floor. A jaunter set
/// a hunter down in a gap between the AI satellite's windows, and it stood there for a minute and died of the cold (Bot Shift, 2026-12-12).
/// Route searches don't plan through glass on a stroll (bot_movement.dm), and it had nowhere to be but home.
/datum/bot_brain/proc/try_out_of_space_pocket()
	if(world.time < next_pocket_check)
		return FALSE
	next_pocket_check = world.time + 1 SECONDS
	var/turf/here = get_turf(owner)
	var/list/pocket = list()
	pocket[here] = TRUE
	var/list/edge = list(here)
	while(length(edge))
		var/turf/T = edge[edge.len]
		edge.len--
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || next.density || pocket[next] || T.LinkBlockedWithAccess(next, owner, null))
				continue
			if(!isspaceturf(next) || length(pocket) >= 12)
				// The floor right beside it, with the vacuum hurting it (not an engineer at work out there suited up): onto it
				if(T == here && !isspaceturf(next) && get_urgency() >= BOT_URGENCY_PANIC && (!pursuing_kind || pursuing_kind == "wander"))
					bot_log(src, "out in space with the floor right there: onto it at [bot_coord(next)]")
					step_towards(owner, next)
					return TRUE
				// Not shut in, but the floor's more than a step off and routes don't go through space. It pushes off what it's beside and drifts
				// there. A jaunter set a hunter down two tiles off the hull with a wall at its corner, and it stood there until the cold killed it
				// (Remy Thackeray, Bot Shift batch real_b124_drake run3).
				if(!is_space_protected_without_boots() && (!pursuing_kind || pursuing_kind == "wander" || get_urgency() >= BOT_URGENCY_PANIC))
					var/turf/ground = nearest_solid_ground()
					if(ground && ground != here && !(owner.inertia_dir && (owner.inertia_dir & get_dir(here, ground))))
						bot_log(src, "out in space with something to push off: pushing off towards [bot_coord(ground)]")
						bot_tally("pushed off to drift back")
						step_towards(owner, ground)
						return TRUE
				return FALSE //a way out on foot, or room enough to push off and drift
			pocket[next] = TRUE
			edge += next
	var/obj/best
	var/best_score
	for(var/turf/T as anything in pocket)
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || next.density || pocket[next])
				continue
			var/obj/O = space_pocket_blocker(T, next, d)
			if(!O || !choose_breach_weapon(O, TRUE))
				continue
			// A live grille shocks whoever hits it. A miner jaunted out of a fight at 11 health, landed by the Gateway's grilles and died on
			// the first swing (Bot Shift n1213b run2, Jesse Okafor). Glass first, and badly hurt it calls for help instead.
			var/live = bot_grille_live(O) && !owner_insulated()
			if(live && owner.health < 60)
				continue
			var/score = get_dist(here, T) + (isspaceturf(next) ? 10 : 0) + (live ? 20 : 0)
			if(!best || score < best_score)
				best = O
				best_score = score
	if(!best)
		if(world.time >= next_drift_call)
			next_drift_call = world.time + 1 MINUTES
			drift_called_for_help = world.time
			bot_log(src, "shut in out in space with nothing to break out with - calling for help")
			bot_say(owner, ";Help! I'm stuck out in space at [here.x], [here.y], windows all round me. Anybody?")
		return FALSE
	if(!owner.Adjacent(best))
		return FALSE //across the pocket: the walk there is an ordinary step
	bot_log(src, "shut in out in space at [bot_coord(here)]: breaking out through [best]")
	bot_tally("broke out of a pocket in space")
	next_pocket_check = world.time + CLICK_CD_MELEE
	return try_breach(best)

/// A grille with power under it: hitting it can shock (grille.dm shock()).
/proc/bot_grille_live(obj/structure/grille/G)
	if(!istype(G) || !G.anchored || G.broken)
		return FALSE
	for(var/obj/structure/cable/C in get_turf(G))
		if(C.powernet?.avail > 0)
			return TRUE
	return FALSE

/// Wearing gloves a shock doesn't get through.
/datum/bot_brain/proc/owner_insulated()
	var/obj/item/clothing/gloves/G = owner.gloves
	return istype(G) && G.siemens_coefficient <= 0

/// The window, windoor or grille in the way from T to next, the next tile `d` of it. Null if it's something else.
/datum/bot_brain/proc/space_pocket_blocker(turf/T, turf/next, d)
	for(var/obj/structure/window/W in T)
		if(!W.CanAStarPass(null, d))
			return W
	for(var/obj/machinery/door/window/W in T)
		if(!W.CanAStarPass(null, d))
			return W
	for(var/obj/O in next)
		if(O.density && !O.CanAStarPass(null, turn(d, 180), owner))
			if(istype(O, /obj/structure/window) || istype(O, /obj/structure/grille) || istype(O, /obj/machinery/door/window))
				return O
			return null
	return null

/// The nearest ground in sight to make for: floor, a lattice or a catwalk, somewhere to stand; a wall if that's all there is (it can push
/// off along one). The middle of the level if there's nothing.
/datum/bot_brain/proc/nearest_solid_ground()
	var/turf/here = get_turf(owner)
	var/turf/best
	var/best_score
	for(var/turf/T in view(10, owner))
		if(isspaceturf(T) && !(locate(/obj/structure/lattice) in T))
			continue
		var/score = get_dist_euclidian(here, T) + (T.density ? 20 : 0) //standing room beats a wall that's nearer; straight at it beats the diagonal
		if(!best || score < best_score)
			best = T
			best_score = score
	return best || locate(world.maxx / 2, world.maxy / 2, here.z)

/// What it would part with to push off: rubbish, paper and food first, then anything small, tools last. Never its ID or PDA, the tank it
/// breathes from, a jetpack, a gun, a bag, or what its goal is about.
/datum/bot_brain/proc/throwaway_item(max_rank = 5, careful = FALSE)
	var/list/carried = list()
	for(var/obj/item/I in owner.held_items)
		carried += I
	var/obj/item/storage/bag = owner.back
	if(istype(bag))
		for(var/obj/item/I in bag.contents)
			carried += I
	var/obj/item/best
	var/best_rank = 99
	for(var/obj/item/I as anything in carried)
		if(HAS_TRAIT(I, TRAIT_NODROP) || (I.item_flags & ABSTRACT) || istype(I, /obj/item/card/id) || istype(I, /obj/item/pda) || istype(I, /obj/item/tank) || istype(I, /obj/item/gun) || istype(I, /obj/item/storage) || I == current_goal?.target)
			continue
		var/rank = 5
		if(istype(I, /obj/item/trash) || istype(I, /obj/item/paper) || istype(I, /obj/item/reagent_containers/food) || istype(I, /obj/item/toy) || istype(I, /obj/item/toy/crayon))
			rank = 1
		else if(I.w_class <= WEIGHT_CLASS_SMALL && !is_tool_or_toolbox(I))
			rank = 2
		else if(!is_tool_or_toolbox(I))
			rank = 3
		if(careful && (I.force >= 5 || istype(I, /obj/item/restraints) || istype(I, /obj/item/melee) || istype(I, /obj/item/assembly/flash) || istype(I, /obj/item/modular_computer)))
			continue //what it fights and arrests with isn't what it parts with to push off a wall
		if(rank < best_rank && rank <= max_rank)
			best = I
			best_rank = rank
	return best

// ---------------------------------------------------------------------------------------------
// Floating in a room with no gravity
// ---------------------------------------------------------------------------------------------
// The gravity generator went offline in seven of twenty-four shifts of two batches, and a bot in a room with no gravity and nothing dense
// beside it can't take a step (Process_Spacemove(), bot_step_towards()): it tried anyway, "stuck heading to the floor, rerouting" five
// hundred times, gave the errand up and took the next, for eighteen minutes at a stretch. In those seven shifts the crew spent 30,000
// seconds on an errand with a route and not a step to it (tools/bot_gym/stuck_walks.py); in the other seventeen, a thousand.
// A player floats too, and does what comes to hand: throws something the other way, to push off towards where they're going, and says so
// on the radio if there's nothing to throw. Strolling, there's nothing worth throwing things about for: it stays where it is.

/datum/bot_brain
	/// Until when it counts itself floating with nothing to push off: the walk waits (do_step_next_node()), it isn't stuck.
	var/floating_until = 0
	var/next_float_call = 0

/// A step that can't be taken for want of anything to push off from (bot_step_towards()). Pushes off towards `toward` with something
/// it can spare, if the walk's for something; drifts on its own once it has.
/datum/bot_brain/proc/float_without_a_hold(turf/toward)
	floating_until = world.time + 3 SECONDS
	if(owner.inertia_dir || world.time < next_drift_throw || owner.incapacitated())
		return //drifting already, or it pushed off a moment ago
	if(pursuing_kind == "wander" || pursuing_kind == "item" || pursuing_kind == "locker")
		stop_pursuit()
		next_wander_time = max(next_wander_time, world.time + rand(15, 40) SECONDS)
		return //a stroll isn't worth the trouble
	var/turf/here = get_turf(owner)
	if(!here || !toward)
		return
	next_drift_throw = world.time + 3 SECONDS
	var/obj/item/I = throwaway_item(3, TRUE) //not a tool, nor what it fights or arrests with: it'd want that again
	if(!I)
		if(world.time >= next_float_call)
			next_float_call = world.time + 3 MINUTES
			bot_log(src, "floating with nothing to push off and nothing to throw - calling for help")
			bot_say(owner, ";[pick("No gravity and I'm floating in the middle of [get_area_name(owner, TRUE)] with nothing to push off.", "Anybody got magboots? I'm stuck floating in [get_area_name(owner, TRUE)], no gravity.")]")
		return
	if(!ready_in_hand(I))
		return
	var/toward_dir = get_dir(here, toward)
	var/turf/away = get_ranged_target_turf(owner, turn(toward_dir, 180), 5)
	bot_log(src, "floating with nothing to push off - throwing [I] the other way, towards [bot_coord(toward)]")
	bot_tally("pushed off in zero-g")
	owner.face_atom(away)
	owner.throw_item(away)
	owner.setDir(toward_dir)

// ---------------------------------------------------------------------------------------------
// A machine that sizzles
// ---------------------------------------------------------------------------------------------
// Hippie's machines malfunction (machinery/_machinery.dm malfunction_act(), "scientist cremation": a techfab or mech fabricator, one print in
// forty or so): it sizzles and sparks, and a second and a half later most of the tiles within four of it are alight. A person who sees it
// goes. The warning calls bot_notice_sizzle(), and every bot that can see the machine from within that reach (and isn't in a fight) steps out
// of its sight for a few seconds, then carries on with what it was doing.

/// How far the fire reaches from the machine, in tiles (the range() in malfunction_act()).
#define BOT_SIZZLE_REACH 4
/// How far it keeps: the fire's reach and the hot air round the edge of it.
#define BOT_SIZZLE_KEEP 6
/// How long it keeps out of the machine's reach: the warning and the second and a half to the fire, and the fire burning down.
#define BOT_SIZZLE_WAIT (6 SECONDS)

/// When the sizzle it's keeping clear of burns out, and the machine it came from.
/datum/bot_brain/var/sizzle_until = 0
/datum/bot_brain/var/datum/weakref/sizzle_source
/// Where it went, in a room with nowhere out of the machine's sight close by: as far from it as the room goes (bot_way_out_of_sizzle())
/datum/bot_brain/var/turf/sizzle_spot

/// Called at a machine's malfunction warning: the bots who can see it.
/proc/bot_notice_sizzle(obj/machinery/M)
	for(var/mob/living/carbon/human/H in view(BOT_SIZZLE_REACH, M))
		H.bot_brain?.note_sizzle(M)

/datum/bot_brain/proc/note_sizzle(obj/machinery/M)
	if(QDELETED(M) || state == BOT_STATE_COMBAT || owner.stat || owner.incapacitated())
		return
	sizzle_until = world.time + BOT_SIZZLE_WAIT
	sizzle_source = WEAKREF(M)
	bot_log(src, "[M] sizzles and sparks within its reach - getting out of the way of the fire")
	addtimer(CALLBACK(src, PROC_REF(try_step_from_sizzle)), 2) //a person's reaction: it doesn't wait for its next turn at things (a second and a half is all there is)

/// Out of the sizzling machine's sight, then still, until the fire's gone. Not an errand: before everything but the other ways of getting out of
/// harm's way, and given up if it's in a fight. A goal in hand is dropped, as in the tesla's reach (try_escape_zap()): its steps would take
/// it back to the machine; the errand is taken up again when the fire's out.
/datum/bot_brain/proc/try_step_from_sizzle()
	if(!sizzle_until)
		return FALSE
	var/obj/machinery/M = sizzle_source?.resolve()
	if(world.time >= sizzle_until || QDELETED(M) || owner.buckled || owner.incapacitated() || state == BOT_STATE_COMBAT)
		sizzle_until = 0
		sizzle_source = null
		sizzle_spot = null
		return FALSE
	var/turf/here = get_turf(owner)
	if(!(M in view(BOT_SIZZLE_KEEP, here)) || (here == sizzle_spot && !bot_tile_burns(here)))
		return TRUE //out of its reach, or as far off as the room goes: it stays there until the fire has burnt down
	if(pursuing_kind == "flames" && pursue_target && (pursue_target == sizzle_spot || !(M in view(BOT_SIZZLE_KEEP, get_turf(pursue_target)))))
		return TRUE //on its way out
	var/turf/out = bot_way_out_of_sizzle(here, M)
	if(!out)
		return FALSE
	sizzle_spot = (M in view(BOT_SIZZLE_KEEP, out)) ? out : null
	if(state == BOT_STATE_GOAL)
		drop_goals("a machine sizzling") //the goal's own steps would walk it back to the machine as it goes (it takes the errand up again afterwards)
	bot_tally("stepped out of the way of a sizzling machine")
	pursue(out, "flames", force = TRUE)
	return TRUE

/// The nearest floor the sizzling machine can't be seen from within its reach, the way air goes; in a room with nowhere like that close by,
/// the floor furthest from it, if that's further than where it stands.
/proc/bot_way_out_of_sizzle(turf/open/from, obj/machinery/M)
	var/list/seen = list()
	seen[from] = TRUE
	var/list/frontier = list(from)
	var/turf/open/furthest
	var/furthest_dist = get_dist(from, M)
	for(var/depth in 1 to 8)
		var/list/next = list()
		for(var/turf/open/T as anything in frontier)
			for(var/turf/open/N as anything in T.atmos_adjacent_turfs)
				if(seen[N])
					continue
				seen[N] = TRUE
				if(isspaceturf(N) || is_blocked_turf(N, TRUE))
					continue
				if(!(M in view(BOT_SIZZLE_KEEP, N)) && !bot_tile_burns(N))
					return N
				var/dist = get_dist(N, M)
				if(dist > furthest_dist && !bot_tile_burns(N))
					furthest = N
					furthest_dist = dist
				next += N
		frontier = next
	// Nowhere out of its sight within eight steps (a gym arena, Robotics with its doors shut): it found none, stood at its work beside the
	// exosuit fabricator, caught light and gave the build up, in four of a night's full gyms (night 2026-12-06). As far off as the room goes,
	// past the fire's four tiles where it can.
	return furthest

#undef BOT_SIZZLE_REACH
#undef BOT_SIZZLE_KEEP
#undef BOT_SIZZLE_WAIT

// This file's own defines come off here, at the bottom, whichever part of the file they were for.
#undef BOT_HAZARD_REFRESH
#undef BOT_BEAM_CROSS_BEFORE
#undef BOT_BEAM_CROSS_AFTER
#undef BOT_BEAM_WAIT_MAX
#undef BOT_HAZARD_BEAM_SEEN
#undef BOT_HAZARD_BALL_RANGE
#undef BOT_HAZARD_BEAM_RANGE
#undef BOT_HAZARD_PEN_REACH
#undef BOT_HAZARD_GOLIATH_RANGE
#undef BOT_HAZARD_BEAM
#undef BOT_HAZARD_FIRE
#undef BOT_HAZARD_GLASS
#undef BOT_HAZARD_BALL
#undef BOT_HAZARD_RADS
#undef BOT_HAZARD_GOLIATH
#undef BOT_HAZARD_ZAP
#undef BOT_HAZARD_ZAP_RANGE
#undef BOT_HAZARD_RADS_RANGE
#undef BOT_HAZARD_RADS_FROM
#undef BOT_FOOTING_SEEN
#undef BOT_FOOTING_SEEN_HURRIED
#undef BOT_FOOTING_LOOK
#undef BOT_BREACH_RANGE
#undef BOT_BREACH_DRAFT_KPA
