// The blob (bot-blob=1 on a Bot Shift, or bot_spawn_blob()): an overmind with the game's own blob antagonist datum, played the way
// players play it, through the same procs its buttons call:
//
//  - The core somewhere out of the way, in maintenance where the blob starts.
//  - The economy first: resource blobs by the core while the points come in, then factories for spores, nodes to reach further.
//  - Every spare point into spreading: at anybody near the edge first, then outwards, the way that's towards the middle of the station.
//
// The crew fight what they can see of it (fight_the_blob(), below): Security and anybody with something heavy in hand go at the
// nearest blob in sight. Its being there keeps the shuttle from being called (SSshuttle's hostile environment), as it does for players.
//
// Entry points: bot_spawn_blob() or become_overmind() (below) makes the overmind and its /datum/bot_blob, which thinks once a second
// (think_loop()). The crew's side is asked by the brain itself: dodge_blob() in every pass of its main loop and fight_the_blob() every three
// seconds (bot_brain.dm); the emitters, the rally and the volunteers below are goals the blob's own send_volunteers() starts.

#define BOT_BLOB_TICK (1 SECONDS)
/// Resource blobs it keeps, before anything else.
#define BOT_BLOB_RESOURCES 3
#define BOT_BLOB_FACTORIES 2
/// Emitters out against a blob at once.
#define BOT_BLOB_EMITTERS 3
/// Clear tiles between an emitter and the blob it's shooting at.
#define BOT_BLOB_EMITTER_GAP_MIN 5
#define BOT_BLOB_EMITTER_GAP_MAX 10
/// None of the blob this near a spot an emitter is set down on, but along its line.
#define BOT_BLOB_EMITTER_CLEAR 4
/// The blob this near an emitter, round its side, and the engineer minding it drags it back.
#define BOT_BLOB_EMITTER_TOO_CLOSE 2
/// How far along its line an emitter does any good.
#define BOT_BLOB_EMITTER_REACH 20
/// Off the score of a spot with no live cable, where a generator has to be brought as well: a second haul.
#define BOT_BLOB_GEN_PENALTY 8
/// Plasma sheets a generator is filled with: an hour and a half at its lowest setting.
#define BOT_BLOB_GEN_SHEETS 10
/// Where a wave of volunteers meets, in tiles off the blob's nearest edge, and fewest to go in together: they go once most are there and
/// this long since the first (BOT_BLOB_RALLY_MIN), or this long after it whoever's there (BOT_BLOB_RALLY_MAX).
#define BOT_BLOB_RALLY_GAP_MIN 6
#define BOT_BLOB_RALLY_GAP_MAX 10
#define BOT_BLOB_RALLY_LEAST 2
#define BOT_BLOB_RALLY_MIN (15 SECONDS)
#define BOT_BLOB_RALLY_MAX (100 SECONDS)

GLOBAL_LIST_EMPTY(bot_blobs)

/// Not before this: when the brain next looks for a blob to fight (bot_brain.dm, every three seconds).
/datum/bot_brain/var/next_blob_check = 0

/// The brain that plays this overmind.
/mob/camera/blob/var/datum/bot_blob/bot_blob

/// An overmind and its core at a blob start (bot-blob=1, or an admin). FALSE if the map has no start.
/proc/bot_spawn_blob()
	var/list/starts = list()
	for(var/obj/effect/landmark/L in GLOB.blobstart)
		starts += get_turf(L)
	for(var/turf/T in GLOB.blobstart)
		starts += T
	if(!length(starts))
		return FALSE
	var/turf/T = pick(starts)
	var/mob/camera/blob/B = new(T, 60) //what the overmind starts with anyway
	B.mind_initialize()
	B.mind.add_antag_datum(/datum/antagonist/blob)
	new /datum/bot_blob(B)
	B.place_blob_core(0, TRUE)
	log_game("BOT BLOB: core at [AREACOORD(B.blob_core)]")
	return TRUE

/// The brain of one blob overmind: one thought a second (think()), and the crew's answer to it (send_volunteers()).
/datum/bot_blob
	/// The overmind it plays.
	var/mob/camera/blob/owner
	/// When it was made: the crew are sent for three minutes on.
	var/started_at = 0
	/// Not before this: when it next sends the crew and logs how it's doing.
	var/next_dispatch = 0
	/// A Bot Gym scenario's: it sends the volunteers itself and the blob does nothing of its own
	var/hands_off = FALSE
	/// The group the latest wave of volunteers is gathering as, until they go in
	var/datum/bot_blob_rally/rally

/// `B`: the overmind it plays; registers it and starts thinking.
/datum/bot_blob/New(mob/camera/blob/B)
	. = ..()
	owner = B
	B.bot_blob = src
	started_at = world.time
	if(!B.hud_used) //a player's comes with their client: the points and the core's health are written on it every change
		B.hud_used = new B.hud_type(B)
	GLOB.bot_blobs += src
	RegisterSignal(B, COMSIG_PARENT_QDELETING, PROC_REF(lost_overmind))
	think_loop()

/// The overmind's gone (killed or deleted): the brain lets go of it and stops.
/datum/bot_blob/proc/lost_overmind()
	SIGNAL_HANDLER
	GLOB.bot_blobs -= src
	if(owner)
		owner.bot_blob = null
	owner = null

/// A think() a second for as long as the overmind lives; an exception in one is logged and the next still comes.
/datum/bot_blob/proc/think_loop()
	set waitfor = FALSE
	while(!QDELETED(owner))
		try
			think()
		catch(var/exception/e)
			log_runtime("BOT BLOB EXCEPTION: [e] at [e.file]:[e.line]")
		sleep(BOT_BLOB_TICK)

/// The core placed first; then the core's health watched, the crew sent for at three minutes and every two after, and the points spent: a special blob if the economy needs one (build()), otherwise a spread (next_spread()).
/datum/bot_blob/proc/think()
	if(hands_off)
		return
	if(!owner.placed)
		owner.place_blob_core(0, TRUE)
		return
	if(QDELETED(owner.blob_core))
		return
	press_a_hurt_core() //goals/blob_tactics.dm
	if(world.time >= started_at + 3 MINUTES && world.time >= next_dispatch) //the core announces itself at three minutes (core.dm): Security gets sent to it
		next_dispatch = world.time + 2 MINUTES
		bot_dispatch_security(get_turf(owner.blob_core), "the blob") //goals/security_tactics.dm
		send_volunteers()
		var/emitters = 0
		var/on_generators = 0
		for(var/obj/machinery/power/emitter/E as anything in bot_instances_of(/obj/machinery/power/emitter))
			if(E.type == /obj/machinery/power/emitter && E.active && E.z == owner.blob_core.z)
				emitters++
				if(E.powernet && (locate(/obj/machinery/power/port_gen) in E.powernet.nodes))
					on_generators++
		log_game("BOT BLOB: [length(owner.blobs_legit)] tiles, [round(owner.blob_points)] points, core [round(owner.blob_core.obj_integrity)]/[owner.blob_core.max_integrity], [emitters] emitters on it, [on_generators] on generators")
	if(build())
		return
	if(owner.blob_points >= BLOB_SPREAD_COST)
		var/turf/T = next_spread()
		if(T)
			owner.forceMove(T) //the overmind's eye goes where it clicks
			owner.expand_blob(T)

/// "Everybody grab a welder and kill the blob": the braver half of the crew, Security with them, up to twelve a wave every two minutes. Anybody without a
/// gun or a welder fetches a welder on the way (arm_for_blob). Engineers take emitters out to it first, nerve or no nerve: that's done from well
/// back. Medical stays to patch them up.
/datum/bot_blob/proc/send_volunteers()
	var/sent = 0
	var/emitters_sent = 0
	var/emitters_out = 0
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(istype(B.current_goal, /datum/bot_goal/blob_emitter) || istype(B.suspended_goal, /datum/bot_goal/blob_emitter))
			emitters_out++
	var/datum/bot_blob_rally/wave = (rally && !rally.released && rally.spot && world.time < rally.made_at + 6 MINUTES) ? rally : null //a group still gathering takes this wave in with it
	var/list/why_not = list()
	var/list/engineers_first = list()
	var/list/the_rest = list()
	for(var/datum/bot_brain/B as anything in shuffle(GLOB.bot_brains.Copy()))
		if(B.work_role() in GLOB.engineering_positions)
			engineers_first += B
		else
			the_rest += B
	for(var/datum/bot_brain/B as anything in engineers_first + the_rest) //the wave used to fill up before an engineer came round
		if(sent >= 12)
			break
		var/mob/living/carbon/human/H = B.owner
		if(QDELETED(H) || H.stat != CONSCIOUS || H.z != owner.blob_core.z || (B.gym_run && get_area(H) != get_area(owner.blob_core)))
			why_not["down or away"]++
			continue
		var/engineer = (B.work_role() in GLOB.engineering_positions)
		if(B.gone_loud() || (B.work_role() in GLOB.medical_positions) || (B.nerve < 0.5 && !B.is_security_job() && !engineer))
			why_not["not the sort"]++
			continue
		var/on_the_blob = istype(B.current_goal, /datum/bot_goal/approach_blob) || istype(B.current_goal, /datum/bot_goal/fight_blob) || istype(B.current_goal, /datum/bot_goal/rally_for_blob)
		if(H.health < H.maxHealth * 0.85 || (on_the_blob && !(engineer && emitters_out < BOT_BLOB_EMITTERS)) \
			|| istype(B.current_goal, /datum/bot_goal/blob_emitter) || istype(B.suspended_goal, /datum/bot_goal/blob_emitter) \
			|| istype(B.current_goal, /datum/bot_goal/open_blast_door) || istype(B.suspended_goal, /datum/bot_goal/open_blast_door))
			why_not["hurt or on it already"]++
			continue
		if(B.state == BOT_STATE_GOAL) //the day's work waits: only the idle went, one or two a wave, most of the crew being in the middle of something
			B.drop_goals("everybody to the blob")
		if(B.state != BOT_STATE_WANDER)
			why_not["fighting or arresting"]++
			continue
		if(engineer && emitters_out < BOT_BLOB_EMITTERS && B.assign_goal(new /datum/bot_goal/blob_emitter()))
			sent++
			emitters_sent++
			emitters_out++
			continue
		if(B.nerve < 0.5 && !B.is_security_job())
			why_not["no emitter for them"]++
			continue
		if(world.time < rush_until) //the bomb's just gone off: into the hole before it grows back
			if(B.assign_goal(new /datum/bot_goal/approach_blob(owner.blob_core)))
				sent++
			else
				why_not["no way there"]++
			continue
		if(!wave)
			wave = new /datum/bot_blob_rally()
			wave.made_at = world.time
			wave.core_ref = REF(owner.blob_core)
			wave.spot = staging_spot(get_turf(H), B)
			rally = wave
		var/datum/bot_goal/going = wave.spot ? new /datum/bot_goal/rally_for_blob(owner.blob_core, wave) : new /datum/bot_goal/approach_blob(owner.blob_core)
		if(B.assign_goal(going))
			sent++
			wave.size++
		else
			why_not["no way there"]++
	var/list/reasons = list()
	for(var/reason in why_not)
		reasons += "[why_not[reason]] [reason]"
	log_game("BOT BLOB: [sent] of the crew went to fight it, [emitters_sent] with emitters; not: [jointext(reasons, ", ")]")

/// To the blob's edge, on its own side of it and as far towards the core as that goes: open floor beside a blob. From there it cuts its
/// way in (hit_blob). It used to make for the open floor nearest the core within ten tiles: once the blob had grown past that nobody was
/// sent anywhere (one volunteer went in the last ten minutes of a round), and the nearest free floor was usually a room the blob had
/// closed round, with no way to it at all.
/datum/bot_goal/approach_blob
	doing = "going to fight the blob"
	/// REF() of the core, not the core: the crew kill it, and a goal still holding it was a hard delete
	var/core_ref

/// `C`: the core it's going at (kept as a REF: the crew kill it).
/datum/bot_goal/approach_blob/New(obj/structure/blob/core/C)
	. = ..()
	core_ref = REF(C)

/// Open floor beside the blob's outer edge on this bot's own side, and as near the core as that goes. Null if the blob or its core are gone.
/datum/bot_goal/approach_blob/resolve_target(datum/bot_brain/bot)
	target = null
	var/obj/structure/blob/core/core = locate(core_ref)
	if(!istype(core))
		return
	var/mob/camera/blob/overmind = core.overmind
	if(QDELETED(core) || !overmind)
		return
	var/turf/here = get_turf(bot.owner)
	var/best_score
	for(var/obj/structure/blob/B as anything in overmind.blobs_legit)
		if(QDELETED(B) || B.z != here.z)
			continue
		for(var/d in GLOB.cardinals)
			var/turf/open/T = get_step(B, d)
			if(!istype(T) || T.density || (locate(/obj/structure/blob) in T))
				continue
			// Its own distance counts double: the blob's outside edge is on its side, and a pocket the blob has closed round is
			// further in from there.
			var/score = get_dist(here, T) * 2 + get_dist(T, core)
			if(isnull(best_score) || score < best_score)
				if(is_blocked_turf(T, TRUE) || bot_in_emitter_fire(T))
					continue
				best_score = score
				target = T

/// Arm for it (mask, analyzer, welder or what the strain wants), then walk.
/datum/bot_goal/approach_blob/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fight_blob/S = new
	S.steps = bot.blob_arming_steps() + new /datum/bot_step/move_to() //goals/blob_tactics.dm: an analyzer, and what the strain wants
	return list(S)

/// What its points go on before spreading: the economy, then spores, then reach.
/datum/bot_blob/proc/build()
	var/resources = 0
	var/factories = 0
	var/nodes = 0
	for(var/obj/structure/blob/B as anything in owner.blobs_legit)
		if(istype(B, /obj/structure/blob/resource))
			resources++
		else if(istype(B, /obj/structure/blob/factory))
			factories++
		else if(istype(B, /obj/structure/blob/node))
			nodes++
	if(resources < BOT_BLOB_RESOURCES + nodes && owner.blob_points >= 40)
		return place_special(40, /obj/structure/blob/resource, 4, TRUE)
	if(factories < BOT_BLOB_FACTORIES + nodes && owner.blob_points >= 60)
		return place_special(60, /obj/structure/blob/factory, 7, TRUE)
	if(length(owner.blobs_legit) > 40 * (nodes + 1) && owner.blob_points >= 50)
		return place_special(50, /obj/structure/blob/node, 5, FALSE)
	return FALSE

/// A normal blob it can turn into that: by the core or a node if it needs one, and not next to another of the same.
/datum/bot_blob/proc/place_special(price, path, near_equals, needs_node)
	var/list/candidates = list()
	for(var/obj/structure/blob/normal/B in owner.blobs_legit)
		if(needs_node && !(locate(/obj/structure/blob/node) in orange(3, B)) && !(locate(/obj/structure/blob/core) in orange(4, B)))
			continue
		var/clash = FALSE
		for(var/obj/structure/blob/L in orange(near_equals, B))
			if(L.type == path)
				clash = TRUE
				break
		if(!clash)
			candidates += B
	if(!length(candidates))
		return FALSE
	var/obj/structure/blob/spot = pick(candidates)
	owner.forceMove(get_turf(spot))
	return !!owner.createSpecial(price, path, near_equals, needs_node, get_turf(spot))

/// Where to spread to: somebody alive by the edge first, otherwise open floor off the edge, the way that's nearest the middle.
/datum/bot_blob/proc/next_spread()
	var/list/edge = list()
	for(var/i in 1 to 40) //a sample of the edge is plenty to choose from
		var/obj/structure/blob/B = pick(owner.blobs_legit)
		if(QDELETED(B))
			continue
		for(var/d in GLOB.cardinals)
			var/turf/T = get_step(B, d)
			if(!T || isspaceturf(T) || T.density || (locate(/obj/structure/blob) in T))
				continue
			for(var/mob/living/L in T)
				if(L.stat != DEAD && !(ROLE_BLOB in L.faction))
					return T //somebody right at the edge
			edge |= T
	if(!length(edge))
		return null
	var/turf/middle = locate(world.maxx / 2, world.maxy / 2, owner.z)
	var/turf/best
	for(var/turf/T as anything in edge)
		if(!best || get_dist(T, middle) < get_dist(best, middle) || prob(20))
			best = T
	return best

// ---------------------------------------------------------------------------------------------
// The crew's side
// ---------------------------------------------------------------------------------------------

/// Off the blob's edge. It reaches out at whoever stands by it, once a second, and that's how the crew died: all 40 in each of three
/// 40-minute shifts, 68 of them in the blob, with its core never touched. A player steps back. Somebody fighting it does that between
/// blows (hit_blob); anybody else gets well away. TRUE if that's what it's doing now.
/datum/bot_brain/proc/dodge_blob()
	var/turf/here = get_turf(owner)
	if(!here || owner.buckled || istype(current_goal, /datum/bot_goal/fight_blob))
		return FALSE
	var/obj/structure/blob/near = locate() in orange(1, here)
	if(!near)
		return FALSE
	var/turf/away = bot_blob_free_step(here)
	if(away)
		owner.Move(away, get_dir(here, away))
	if(istype(current_goal, /datum/bot_goal/blob_emitter) || istype(suspended_goal, /datum/bot_goal/blob_emitter))
		return FALSE //the step back, and on with the emitter
	if(armed_against_blob() && (state == BOT_STATE_GOAL || state == BOT_STATE_WANDER))
		// the step back, then the fight: sent to it, or come across it with something to hit it with
		if(state == BOT_STATE_GOAL)
			drop_goals("the blob's here")
		if(fight_the_blob())
			return TRUE
	if(!istype(current_goal, /datum/bot_goal/run_from))
		bot_tally("backed off the blob")
		run_from(near, "the blob's right there")
	return TRUE

/// Something that does a blob harm: a gun with a killing shot, a welder with fuel in, or something really heavy in hand. A blob takes
/// half of a blow and the whole of a burn, and what the fighters were swinging at it was a seclite, a cap, a multitool and a crowbar:
/// 40-odd tiles a shift against its 400.
/// The strain, once somebody's scanned it (goals/blob_tactics.dm), changes what does: no welder on one burning makes worse, no club on one
/// that lashes out at a blow, an extinguisher on one water hurts. A blob that spreads when burnt is hit with whatever's heavy: an
/// extinguisher (10) does, where 15 was asked of anything else.
/datum/bot_brain/proc/armed_against_blob()
	if(blob_gun() || blob_extinguisher()) //goals/blob_tactics.dm
		return TRUE
	var/tactic = blob_tactic()
	if(!(tactic & BLOB_TACTIC_NO_BURN))
		var/obj/item/weldingtool/W = find_carried_tool(/obj/item/weldingtool)
		if(W && W.get_fuel() > 0)
			return TRUE
	if(tactic & BLOB_TACTIC_NO_BRUTE)
		return FALSE
	if(tactic & BLOB_TACTIC_NO_BURN)
		var/obj/item/extinguisher/E = find_carried_tool(/obj/item/extinguisher)
		if(E)
			return TRUE
	var/obj/item/I = owner.get_active_held_item()
	return I && I.force >= ((tactic & BLOB_TACTIC_NO_BURN) ? 10 : 15)

/// A gun it's carrying that can kill: a laser, an energy gun, something with bullets in. Not a disabler or a taser. Bullets unless the
/// strain lashes out at a blow, lasers unless burning it is a mistake.
/datum/bot_brain/proc/blob_gun()
	var/tactic = blob_tactic()
	for(var/obj/item/gun/G in owner.GetAllContents())
		if(!G.can_shoot())
			continue
		if(istype(G, /obj/item/gun/ballistic) && !(tactic & BLOB_TACTIC_NO_BRUTE))
			return G
		if((istype(G, /obj/item/gun/energy/laser) || istype(G, /obj/item/gun/energy/e_gun)) && !(tactic & BLOB_TACTIC_NO_BURN))
			return G
	return null

/// A welder with fuel in: from the nearest toolbox or locker if it hasn't got one, filled at a tank if it's dry.
/datum/bot_step/ready_welder
	/// Whether it's been for a welder.
	var/fetched = FALSE
	/// Whether it's been to fill it.
	var/filled = FALSE

/// Whether it's armed enough to go on (a welder with five units of fuel).
/datum/bot_step/ready_welder/proc/ready(datum/bot_brain/bot)
	var/obj/item/weldingtool/W = bot.find_carried_tool(/obj/item/weldingtool)
	return W && W.get_fuel() >= 5

/// A welder fetched if it has none, filled if it's low (each once, PENDING). FAIL if it still hasn't one.
/datum/bot_step/ready_welder/execute(datum/bot_brain/bot)
	if(ready(bot))
		return GOAL_STEP_SUCCESS
	var/obj/item/weldingtool/W = bot.find_carried_tool(/obj/item/weldingtool)
	if(W && !filled)
		filled = TRUE
		bot_log(bot, "filling [W] for the blob")
		return bot.suspend_goal_for(new /datum/bot_goal/acquire_fuel()) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	if(!W && !fetched)
		fetched = TRUE
		bot_log(bot, "getting a welder for the blob")
		return bot.suspend_goal_for(new /datum/bot_goal/acquire_tool(/obj/item/weldingtool)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	return GOAL_STEP_FAIL

/// What a volunteer without a gun or a welder goes and gets first: a welder. There's one in every toolbox, and nothing an ordinary
/// crewman can carry does a blob more harm.
/datum/bot_step/ready_welder/arm_for_blob

/// Armed against this blob, by its strain (armed_against_blob()).
/datum/bot_step/ready_welder/arm_for_blob/ready(datum/bot_brain/bot)
	return bot.armed_against_blob()

/// A step off the blob's edge: to a tile with no blob by it if there is one, otherwise the one furthest from what's there.
/proc/bot_blob_free_step(turf/here)
	var/turf/best
	var/best_near
	for(var/d in GLOB.alldirs)
		var/turf/T = get_step(here, d)
		if(!T || T.density || isspaceturf(T) || is_blocked_turf(T, TRUE) || (locate(/obj/structure/blob) in T))
			continue
		var/near = 0
		for(var/obj/structure/blob/B in orange(1, T))
			near++
		if(isnull(best_near) || near < best_near)
			best = T
			best_near = near
	return best

/// REF() of a bit of blob -> till when it's out of reach from where this bot was: seen, but nothing between it and the bot but walls
/datum/bot_brain/var/list/blob_out_of_reach

/// A walk to the bit of B's blob nearest this bot that it can get beside: the core's walled in by its own, so not the core itself. TRUE
/// if it's on its way.
/datum/bot_brain/proc/walk_round_to_blob(obj/structure/blob/B)
	var/list/near = list()
	for(var/obj/structure/blob/other in range(8, owner))
		if(other.overmind == B.overmind)
			near[other] = get_dist(owner, other) + get_dist(other, B) / 2
	for(var/i in 1 to 3)
		var/obj/structure/blob/best
		for(var/obj/structure/blob/other as anything in near)
			if(!best || near[other] < near[best])
				best = other
		if(!best)
			return FALSE
		near -= best
		if(pursue(best, "follow", force = TRUE))
			return TRUE
	return FALSE

/// The nearest bit of blob in sight, for anybody who'd fight it: Security, and anybody with something to hit it with.
/datum/bot_brain/proc/fight_the_blob()
	if(!length(GLOB.bot_blobs) || gone_loud() || owner.incapacitated() || owner.health < owner.maxHealth * 0.8)
		return FALSE
	if(!armed_against_blob())
		return FALSE
	if(LAZYLEN(blob_out_of_reach) > 30)
		for(var/ref in blob_out_of_reach.Copy())
			if(blob_out_of_reach[ref] <= world.time)
				blob_out_of_reach -= ref
	// What a player goes for: the core, which ends it, then the nodes and factories that keep it growing, then whatever's nearest.
	var/obj/structure/blob/best
	var/best_score
	for(var/obj/structure/blob/B in view(BOT_SIGHT_RANGE, owner))
		if(LAZYACCESS(blob_out_of_reach, REF(B)) > world.time) //seen through a window or over a wall, and no way to it from here (hit_blob)
			continue
		var/obj/structure/blob/core/core = B.overmind?.blob_core
		// The way in: whatever in sight is nearest the core, as well as near. Chopping at the nearest edge did nothing, the blob grows it
		// straight back; hit_blob() cuts through what's in between.
		var/score = core ? get_dist(B, core) + get_dist(owner, B) / 2 : get_dist(owner, B)
		if(bot_in_emitter_fire(get_turf(B))) //an emitter has that one, and whoever went for it would be stood in its line
			score += 20
		if(istype(B, /obj/structure/blob/core))
			score -= 30
		else if(istype(B, /obj/structure/blob/node) || istype(B, /obj/structure/blob/factory))
			score -= 12
		else if(istype(B, /obj/structure/blob/resource))
			score -= 6
		if(!best || score < best_score)
			best = B
			best_score = score
	if(!best)
		return FALSE
	return assign_goal(new /datum/bot_goal/fight_blob(best))

/datum/bot_goal/fight_blob
	doing = "fighting the blob"
	/// The bit of blob it's hitting.
	var/obj/structure/blob/blob

/// `B`: the bit of blob.
/datum/bot_goal/fight_blob/New(obj/structure/blob/B)
	. = ..()
	blob = B

/// That bit, while it's there.
/datum/bot_goal/fight_blob/resolve_target(datum/bot_brain/bot)
	target = QDELETED(blob) ? null : blob

/// The mask on where the air's bad, then the fight.
/datum/bot_goal/fight_blob/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fight_blob/S = new
	// The mask on first, where the air's bad: on_internals (goals/blob_tactics.dm) let it start the fight there, and without this it
	// started with no mask, dropped it for "can't breathe here", and took it up again, 13 times in a row (hollow_goals.py).
	S.steps = list(new /datum/bot_step/kit_up_for_air(), new /datum/bot_step/paced/hit_blob())
	return list(S)

/// While there's something to hit.
/datum/bot_strategy/fight_blob/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// From range with a gun if it has one, else walk up and hit it, until it's gone or it isn't getting anywhere. Never stood at its edge:
/// it reaches out at whoever's there once a second. A gun keeps a tile between, a club or a welder hits and steps back.
/datum/bot_step/paced/hit_blob
	max_clicks = 40
	/// Swung at it last click: this one's the step back
	var/swung = FALSE
	/// Walks round what's in the way of the straight step
	var/walks = 0

/// One action a look: away from it when hurt or in an emitter's line; the strain scanned; a shot or a spray from a tile back; a way through the blob to the core; a blow, then a step back off the edge.
/datum/bot_step/paced/hit_blob/do_click(datum/bot_brain/bot)
	var/obj/structure/blob/B = bot.current_goal?.target
	if(QDELETED(B) || bot.owner.incapacitated())
		return FALSE
	// Off while there's a hit or two left in it. A blob reaches out for about 36 at a time, twice in a second if it's saved up for it: at
	// half health a welder at the core went 99 to 27 in that second, fell beside it, and nobody got to it. Away from it, not just a step.
	if(bot.owner.health < bot.owner.maxHealth * 0.75)
		var/turf/out = bot_blob_free_step(get_turf(bot.owner))
		if(out)
			bot.owner.Move(out, get_dir(bot.owner, out))
		bot_tally("backed off the blob hurt")
		return FALSE
	var/turf/here = get_turf(bot.owner)
	if(bot_in_emitter_fire(here)) //out of an emitter's line before anything
		for(var/d in GLOB.alldirs)
			var/turf/T = get_step(here, d)
			if(T && !T.density && !is_blocked_turf(T, TRUE) && !(locate(/obj/structure/blob) in T) && !bot_in_emitter_fire(T) && bot.owner.Move(T, d))
				wait_for = 3
				clicks++
				return TRUE
	var/at_the_edge = !!(locate(/obj/structure/blob) in orange(1, here))
	if(swung && at_the_edge)
		swung = FALSE
		var/turf/back = bot_blob_free_step(here)
		if(back)
			bot.owner.Move(back, get_dir(here, back))
		wait_for = 4
		clicks++
		return TRUE
	swung = FALSE
	if(bot.owner.Adjacent(B) && bot.scan_blob(B)) //goals/blob_tactics.dm: what it is, before the first blow
		wait_for = CLICK_CD_MELEE
		return TRUE
	var/tactic = bot.blob_tactic()
	var/obj/item/gun/G
	if(!(tactic & BLOB_TACTIC_NO_BURN))
		G = bot.ready_lethal_gun() //goals/security_tactics.dm: a disabler's beam does nothing to it, and that's what an officer drew first
	if(!G)
		G = bot.blob_gun() //bullets, the strain allowing
	// An extinguisher on a blob water hurts: from a tile or two back, like a gun.
	var/obj/item/extinguisher/hose = bot.blob_extinguisher()
	if(!G && hose && get_dist(bot.owner, B) <= 3)
		if(at_the_edge)
			var/turf/back = bot_blob_free_step(here)
			if(back && bot.owner.Move(back, get_dir(here, back)))
				wait_for = 3
				clicks++
				return TRUE
		if(get_dist(bot.owner, B) > 1 && bot.spray_blob(B, hose))
			wait_for = CLICK_CD_RANGE
			return TRUE
	if(G && G.can_shoot() && at_the_edge) //a tile back, then shoot
		var/turf/back = bot_blob_free_step(here)
		if(back && bot.owner.Move(back, get_dir(here, back)))
			wait_for = 3
			clicks++
			return TRUE
	if(G && G.can_shoot() && get_dist(bot.owner, B) > 1 && bot.ready_in_hand(G))
		bot.owner.face_atom(B)
		bot.owner.a_intent = INTENT_HARM
		INVOKE_ASYNC(G, TYPE_PROC_REF(/obj/item/gun, afterattack), B, bot.owner, FALSE, null)
		wait_for = max(CLICK_CD_RANGE, G.fire_delay)
		return TRUE
	if(!bot.owner.Adjacent(B))
		if(bot.pursuing_kind == "follow" && istype(bot.pursue_target, /obj/structure/blob)) //walking round to it: on till it's beside some of the blob
			var/obj/structure/blob/reached = locate() in orange(1, here)
			if(!reached || !bot.owner.Adjacent(reached))
				wait_for = 5
				return TRUE
			bot.stop_pursuit()
		var/turf/next = get_step_towards(bot.owner, B)
		var/obj/structure/blob/in_the_way = next && (locate(/obj/structure/blob) in next)
		if(in_the_way)
			B = in_the_way //cutting a way through to the core: it used to stop at the first blob between, and the core was never reached
		else if(!next || bot_in_emitter_fire(next) || !bot.owner.Move(next, get_dir(bot.owner, next)))
			// The straight step's a wall, a window or one of the others in the group. It used to give up there, and the next look round
			// picked the same core again: hundreds of goes a shift a few tiles from it, every one ending at once, the core never touched.
			// The bit of blob beside it if there is one, that's the way through; otherwise a walk round, as far towards it as it goes.
			var/obj/structure/blob/beside = locate() in orange(1, here)
			if(beside && bot.owner.Adjacent(beside))
				B = beside
			else if(walks < 3 && bot.walk_round_to_blob(B))
				walks++
				wait_for = 5
				return TRUE
			else
				LAZYSET(bot.blob_out_of_reach, REF(bot.current_goal?.target), world.time + 30 SECONDS)
				return FALSE
		else
			wait_for = 3
			return TRUE
	var/obj/item/weapon = (tactic & BLOB_TACTIC_NO_BURN) ? null : bot.blob_welder()
	if(!weapon && (tactic & BLOB_TACTIC_NO_BRUTE))
		return FALSE //nothing it'll take a blow from without hitting back: welders and lasers only
	if(!weapon && (tactic & BLOB_TACTIC_NO_BURN))
		var/obj/item/extinguisher/E = bot.find_carried_tool(/obj/item/extinguisher)
		if(E && bot.ready_in_hand(E))
			weapon = E
	if(!weapon)
		bot.reach_for_weapon() //bot_fighting.dm: the best thing it's got, in hand
		weapon = bot.owner.get_active_held_item()
		if(weapon && (tactic & BLOB_TACTIC_NO_BURN) && weapon.damtype == BURN)
			weapon = null
	bot.owner.face_atom(B)
	bot.owner.a_intent = INTENT_HARM
	if(weapon)
		bot.use_item_on(weapon, B, harm = TRUE)
	else
		bot.owner.UnarmedAttack(B)
	bot.owner.changeNext_move(CLICK_CD_MELEE)
	wait_for = CLICK_CD_MELEE
	swung = TRUE
	return TRUE

/// Stops the walk and puts a lit welder out. Always SUCCESS: the next look picks again.
/datum/bot_step/paced/hit_blob/finish(datum/bot_brain/bot)
	if(bot.pursuing_kind == "follow" && istype(bot.pursue_target, /obj/structure/blob))
		bot.stop_pursuit()
	var/obj/item/weldingtool/W = bot.find_carried_tool(/obj/item/weldingtool)
	if(W?.isOn() && (W in bot.owner.held_items))
		bot.toggle_in_hand(W) //not left burning in its hand to set the next plasma leak off
	return GOAL_STEP_SUCCESS

/// A lit welder, if it's carrying one with fuel in. A blob takes the whole of a burn and only half a club's blow (a shield blob a
/// quarter): a rod did two and a half to the shields round the core, a lit welder fifteen.
/datum/bot_brain/proc/blob_welder()
	var/obj/item/weldingtool/W = find_carried_tool(/obj/item/weldingtool)
	if(!W || W.get_fuel() <= 0 || !ready_in_hand(W))
		return null
	if(!W.isOn())
		toggle_in_hand(W)
	return W.isOn() ? W : null


// ---------------------------------------------------------------------------------------------
// Emitters on the blob
// ---------------------------------------------------------------------------------------------
//
// What engineers do about a blob: a spare emitter out of Secure Storage, dragged over, set down a good way back with its line running
// into the blob, turned to face it, wrenched, welded and switched on. A shot is thirty burn, which a blob takes whole: one kills a
// plain blob, five a shield, every two to ten seconds, with nobody standing at the edge. The blob takes an emitter the moment it grows
// on to it, and it grows every way at once while the beam only keeps it off the one, so the emitter goes a long way back with none of
// the blob to its sides, on a cable that has power, and the engineer stays by it, out of its line, and drags it back when the blob
// comes round the side, the power goes, or there's nothing left in front of it.

/// "x,y,z" -> when a spot an emitter couldn't be set down on is worth trying again
/datum/bot_brain/var/list/blob_spots_failed

/// An engineer taking a spare emitter out to the blob: freed, hauled to a spot a good way back, aimed, wrenched, welded, powered and minded.
/datum/bot_goal/blob_emitter
	lawful = TRUE
	exclusive = TRUE
	doing = "setting an emitter on the blob"
	/// REF() of the emitter to take if it still can: the one this engineer has out already
	var/prefer_ref
	/// Where the emitter goes.
	var/turf/spot
	/// The way it faces there.
	var/aim
	/// Why the engineer is moving it again, or null
	var/again
	/// Times it's gone back for the emitter after letting go of it on the way
	var/regrabs = 0
	/// Where a generator goes, beside a spot with no live cable: both get a cable laid, and the generator's brought after the emitter
	var/turf/gen_spot

/// `E`: the emitter it already has out (null for a fresh one from storage).
/datum/bot_goal/blob_emitter/New(obj/machinery/power/emitter/E)
	. = ..()
	if(E)
		prefer_ref = REF(E)

/// The emitter to take and the spot, aim and generator tile for it; null with none.
/datum/bot_goal/blob_emitter/resolve_target(datum/bot_brain/bot)
	target = null
	if(!length(GLOB.blob_cores))
		return
	var/obj/machinery/power/emitter/E = bot.spare_emitter_for_blob(prefer_ref)
	var/list/where = E ? bot.blob_emitter_spot(E) : null
	if(!where)
		return
	spot = where[1]
	aim = where[2]
	gen_spot = where[3]
	target = E

/// The whole job, a step each (see the comment above).
/datum/bot_goal/blob_emitter/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fight_blob/S = new
	S.steps = list(new /datum/bot_step/ensure_wrench(), new /datum/bot_step/ready_welder(), new /datum/bot_step/ready_for_wiring(), new /datum/bot_step/open_emitter_storage(), \
		new /datum/bot_step/move_to(), new /datum/bot_step/free_emitter(), new /datum/bot_step/move_to/ahead_of_emitter(), new /datum/bot_step/sm_take_hold(), \
		new /datum/bot_step/move_to/emitter_spot(), new /datum/bot_step/wire_emitter_spot(), new /datum/bot_step/set_down_emitter(), new /datum/bot_step/paced/aim_emitter(), \
		new /datum/bot_step/secure_emitter(), new /datum/bot_step/fuel_for_generator(), new /datum/bot_step/power_emitter(), new /datum/bot_step/paced/mind_emitter())
	return list(S)

/// Whether the spot it's making for still does: nothing set down on it, none of the blob near but in front, some still in its line, and
/// power to be had there.
/datum/bot_goal/blob_emitter/proc/spot_holds()
	if(!spot || is_blocked_turf(spot, TRUE) || (locate(/obj/structure/blob) in orange(BOT_BLOB_EMITTER_CLEAR, spot)) || !bot_emitter_line_worth(spot, aim))
		return FALSE
	if(!gen_spot)
		return bot_live_cable(spot)
	return bot_wire_alone(spot, gen_spot) && bot_generator_tile_ok(gen_spot, spot, aim, target)

/// A fresh spot, from wherever it's got to.
/datum/bot_goal/blob_emitter/proc/new_spot(datum/bot_brain/bot)
	var/list/where = bot.blob_emitter_spot(target)
	if(!where)
		return FALSE
	spot = where[1]
	aim = where[2]
	gen_spot = where[3]
	return TRUE

/// If it's moving the emitter again (`again`), on to a new spot.
/datum/bot_goal/blob_emitter/on_success(datum/bot_brain/bot)
	if(again && !QDELETED(target))
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, set_emitter_on_blob), target), loud_too = TRUE)

/// Lets go of it; an emitter it never reached is left alone a while, a spot that failed with it in hand is struck off for five minutes.
/datum/bot_goal/blob_emitter/on_give_up(datum/bot_brain/bot)
	if(bot.owner.pulling == target)
		bot.owner.stop_pulling()
	if(QDELETED(target))
		return
	if(get_dist(bot.owner, target) > 1) //never got to it
		LAZYSET(bot.failed_engine_parts, target, world.time + rand(1200, 2400))
	else if(spot)
		LAZYSET(bot.blob_spots_failed, "[spot.x],[spot.y],[spot.z]", world.time + 5 MINUTES)

/// Another go with `E`, from where it stands.
/datum/bot_brain/proc/set_emitter_on_blob(obj/machinery/power/emitter/E)
	return assign_goal(new /datum/bot_goal/blob_emitter(E))

/// An emitter nobody's using that an engineer could take to the blob: a spare out of storage, or one already out against it and switched
/// off. Never the engine's own (the /anchored ones at the crystal and the tesla) or the prototype turret. The nearest one this engineer can
/// get at: the spares are kept behind Secure Storage's blast doors, whose button is in the Chief Engineer's office on most maps. With
/// only those left and no way to open them, it asks over the radio (bot_ask_for_storage()).
/datum/bot_brain/proc/spare_emitter_for_blob(prefer_ref)
	var/obj/machinery/power/emitter/E = prefer_ref ? locate(prefer_ref) : null
	if(istype(E) && spare_emitter(E, TRUE))
		return E
	var/turf/here = get_turf(owner)
	var/list/by_dist = list()
	for(var/obj/machinery/power/emitter/candidate as anything in bot_instances_of(/obj/machinery/power/emitter))
		if(spare_emitter(candidate))
			by_dist[candidate] = get_dist(here, candidate)
	var/list/gates_tried = list() //REF(blast door) -> whether this engineer can open it
	var/obj/machinery/door/poddoor/shut_gate
	while(length(by_dist))
		E = null
		for(var/obj/machinery/power/emitter/candidate as anything in by_dist)
			if(!E || by_dist[candidate] < by_dist[E])
				E = candidate
		by_dist -= E
		var/obj/machinery/door/poddoor/gate = bot_emitter_gate(E)
		if(!gate)
			return E
		var/key = REF(gate)
		if(isnull(gates_tried[key]))
			gates_tried[key] = !!blast_door_button_for(gate)
		if(gates_tried[key])
			return E
		shut_gate = shut_gate || gate
	if(shut_gate)
		bot_ask_for_storage(shut_gate, src)
	return null

/// An emitter nobody's using (or, with `mine`, one this engineer's got out already), not the engine's own, with a side to take hold from.
/datum/bot_brain/proc/spare_emitter(obj/machinery/power/emitter/E, mine = FALSE)
	if(QDELETED(E) || E.type != /obj/machinery/power/emitter || E.z != owner.z || !isturf(E.loc) || (E.stat & BROKEN) || E.locked)
		return FALSE
	if(E.active && !mine)
		return FALSE
	return !is_failed_engine_part(E) && !taken_by_another(E) && bot_emitter_has_free_side(E)

/// Somewhere to stand beside it and take hold. Secure Storage packs them in with the field generators: on Box only the front one has a
/// free side, and an engineer sent for the nearest got as far as the doors with no way to it. Taking the front one out frees the next.
/proc/bot_emitter_has_free_side(atom/movable/E)
	for(var/d in GLOB.cardinals)
		var/turf/T = get_step(E, d)
		if(T && !T.density && !isspaceturf(T) && !is_blocked_turf(T, TRUE))
			return TRUE
	return FALSE

/// TRUE if an emitter's beam goes on through T: not a wall, and nothing there a beam stops at. Glass, grilles and tables let it by.
/proc/bot_beam_passes(turf/T)
	if(!T || T.density)
		return FALSE
	for(var/obj/O in T)
		if(O.density && !istype(O, /obj/structure/blob) && !istype(O, /obj/structure/window) && !istype(O, /obj/structure/grille) && !istype(O, /obj/structure/table))
			return FALSE
	return TRUE

/// What an emitter at T facing `aim` would shoot at: the blob along its line, the core and the nodes most. 0 if none of it is in reach.
/proc/bot_emitter_line_worth(turf/T, aim)
	. = 0
	for(var/i in 1 to BOT_BLOB_EMITTER_REACH)
		T = get_step(T, aim)
		if(!bot_beam_passes(T))
			return
		var/obj/structure/blob/B = locate() in T
		if(istype(B, /obj/structure/blob/core))
			. += 25
		else if(istype(B, /obj/structure/blob/node) || istype(B, /obj/structure/blob/factory))
			. += 8
		else if(B)
			. += istype(B, /obj/structure/blob/resource) ? 4 : 1

/// TRUE if T is in front of an emitter that's on: anywhere along its line, walls or no. Nobody who knows what one is stands there.
/proc/bot_in_emitter_fire(turf/T)
	if(!T)
		return FALSE
	for(var/obj/machinery/power/emitter/E as anything in bot_instances_of(/obj/machinery/power/emitter))
		if(E.active && !QDELETED(E) && E.z == T.z && (E.x == T.x || E.y == T.y) && get_dist(E, T) <= BOT_BLOB_EMITTER_REACH && get_dir(E, T) == E.dir)
			return TRUE
	return FALSE

/// TRUE if there's a cable on T an emitter would join (what get_cable_node() picks, without its update_icon(): this asks it of a lot of
/// floor) and there's power on it.
/proc/bot_live_cable(turf/T)
	var/bridged = locate(/obj/structure/cable_bridge) in T
	for(var/obj/structure/cable/C in T)
		if(C.cable_layer == CABLE_LAYER_2 || bridged)
			return C.powernet?.avail >= 1000
	return FALSE

/// TRUE if a cable could be laid on T by hand: bare plating, or floor whose tiles a crowbar takes up.
/proc/bot_can_wire(turf/T)
	if(!isfloorturf(T) || !T.can_have_cabling())
		return FALSE
	return !T.intact || !(istype(T, /turf/open/floor/engine) || istype(T, /turf/open/floor/clockwork) || istype(T, /turf/open/floor/grass))

/// The cable on T an emitter or a generator would join (the yellow layer), or null.
/proc/bot_cable_on(turf/T)
	for(var/obj/structure/cable/C in T)
		if(C.cable_layer == CABLE_LAYER_2)
			return C
	return null

/// TRUE if a cable laid on T would be a circuit of its own with the one at `with`: no cable on it or beside it but a stub of one or two,
/// what's been laid there already. The station's cable runs to every APC on it, and those take everything a generator makes to charge,
/// dead grid or no.
/proc/bot_wire_alone(turf/T, turf/with)
	if(!bot_can_wire(T))
		return FALSE
	var/list/round_it = list(T)
	for(var/d in GLOB.cardinals)
		round_it += get_step(T, d)
	for(var/turf/N in round_it)
		if(N == with)
			continue
		var/obj/structure/cable/C = bot_cable_on(N)
		if(C && (!C.powernet || length(C.powernet.cables) > 2))
			return FALSE
	return TRUE

/// TRUE if T has nothing on it in the way but mobs and `ignore`.
/proc/bot_tile_free(turf/T, atom/movable/ignore)
	if(!T || T.density || isspaceturf(T))
		return FALSE
	for(var/atom/movable/A in T)
		if(A.density && A != ignore && !ismob(A))
			return FALSE
	return TRUE

/// Where a generator could go beside an emitter at T facing `aim`: to one side first, then behind, never in front, and never `not_here`
/// (where the emitter's stood while it's dragged in). `ignore` is the emitter.
/proc/bot_generator_tile(turf/T, aim, atom/movable/ignore, turf/not_here)
	for(var/d in list(turn(aim, 90), turn(aim, -90), turn(aim, 180)))
		var/turf/G = get_step(T, d)
		if(G != not_here && bot_generator_tile_ok(G, T, aim, ignore))
			return G
	return null

/// G will do for a generator beside an emitter at T: wireable with T and nothing else, out of any emitter's line, the blob not right
/// by it, and room round it to come on to it with the generator in tow and step off again.
/proc/bot_generator_tile_ok(turf/G, turf/T, aim, atom/movable/ignore)
	if(!bot_tile_free(G, ignore) || (locate(/obj/machinery/door) in G) || !bot_wire_alone(G, T) || bot_in_emitter_fire(G))
		return FALSE
	if(locate(/obj/structure/blob) in orange(BOT_BLOB_EMITTER_TOO_CLOSE, G))
		return FALSE
	var/room = 0
	for(var/d in GLOB.cardinals)
		var/turf/N = get_step(G, d)
		if(N != T && isopenturf(N) && bot_tile_free(N, ignore) && !(locate(/obj/structure/blob) in N))
			room++
	return room >= 2

/// TRUE if there's power enough on E's cable for it to fire.
/proc/bot_emitter_has_power(obj/machinery/power/emitter/E)
	return E.powernet && E.powernet.avail >= E.active_power_usage

/// Where an emitter goes against the blob, and which way it faces: a long clear run out from the blob's edge, none of the blob near it
/// but for what's in front, room beside it to work, out of any other emitter's line, and power: a live cable under it, or else floor it
/// can be wired on, with a tile beside it for a generator. The most blob in its line wins, the core or a node in it most of all; then
/// the shortest haul, a live cable before a generator. list(turf, dir, the generator's tile or null), or null.
/datum/bot_brain/proc/blob_emitter_spot(obj/machinery/power/emitter/E)
	var/turf/from = get_turf(E)
	var/list/scores = list()
	var/list/spots = list()
	for(var/obj/structure/blob/core/core as anything in GLOB.blob_cores)
		if(QDELETED(core) || core.z != from.z || !core.overmind)
			continue
		for(var/obj/structure/blob/B as anything in core.overmind.blobs_legit)
			if(QDELETED(B) || B.z != from.z)
				continue
			for(var/d in GLOB.cardinals)
				var/turf/T = get_turf(B)
				for(var/gap in 1 to BOT_BLOB_EMITTER_GAP_MAX)
					T = get_step(T, d)
					if(!bot_beam_passes(T) || (locate(/obj/structure/blob) in T))
						break
					if(gap < BOT_BLOB_EMITTER_GAP_MIN)
						continue
					var/aim = turn(d, 180)
					var/key = "[T.x],[T.y],[aim]"
					if(spots[key] || !isfloorturf(T) || is_blocked_turf(T, TRUE) || (locate(/obj/machinery/door) in T))
						continue
					var/live = bot_live_cable(T)
					if(!live && !bot_wire_alone(T))
						continue
					spots[key] = list(T, aim, live)
					scores[key] = bot_emitter_line_worth(T, aim) * 4 - get_dist(from, T) / 5 - (live ? 0 : BOT_BLOB_GEN_PENALTY)
			CHECK_TICK
	var/list/why_not = list()
	var/walks_checked = 0
	var/generator_to_be_had //worked out the first time a spot needs one
	for(var/tries in 1 to 40)
		var/best_key
		for(var/key in scores)
			if(!best_key || scores[key] > scores[best_key])
				best_key = key
		if(!best_key)
			break
		var/list/where = spots[best_key]
		scores -= best_key
		var/turf/T = where[1]
		var/live = where[3]
		var/turf/gen_at = live ? null : bot_generator_tile(T, where[2], E)
		if(!live && isnull(generator_to_be_had))
			generator_to_be_had = !!generator_for_blob()
		if(LAZYACCESS(blob_spots_failed, "[T.x],[T.y],[T.z]") > world.time)
			why_not["tried"]++
		else if(locate(/obj/structure/blob) in orange(BOT_BLOB_EMITTER_CLEAR, T))
			why_not["blob near"]++
		else if(bot_in_emitter_fire(T))
			why_not["in a line of fire"]++
		else if(bot_emitter_room_beside(T, where[2]) < 2)
			why_not["no room"]++
		else if(!live && !generator_to_be_had)
			why_not["no generator"]++
		else if(!live && !gen_at)
			why_not["nowhere for a generator"]++
		else if(++walks_checked > 3)
			break
		else if(!can_walk_lawfully_to(T)) //maintenance behind a door this engineer's ID doesn't open
			why_not["no way there"]++
			LAZYSET(blob_spots_failed, "[T.x],[T.y],[T.z]", world.time + 5 MINUTES)
		else
			return list(T, where[2], gen_at)
	var/list/reasons = list()
	for(var/reason in why_not)
		reasons += "[why_not[reason]] [reason]"
	bot_log_verbose(src, "no spot for an emitter on the blob: [length(spots)] looked at[length(reasons) ? ", [jointext(reasons, ", ")]" : ""]")
	return null

/// Open floor straight beside T, behind it and to its sides: one for what's dragged on to it to come from, and one to step off on to
/// so it comes on to T. Corners don't count: a step off to one goes round the thing being dragged or a wall, and one of those is in the
/// way. Four engineers in a row stood on a spot in a maintenance corridor with nowhere to step but a corner, and gave up.
/proc/bot_emitter_room_beside(turf/T, aim)
	. = 0
	for(var/d in GLOB.cardinals)
		if(d == aim)
			continue
		var/turf/N = get_step(T, d)
		if(isopenturf(N) && !isspaceturf(N) && !is_blocked_turf(N, TRUE) && !(locate(/obj/structure/blob) in N))
			.++

/// The shut blast door an emitter is kept behind, or null if there's a way to it without one: a few dozen tiles of floor round it, walled
/// in, with a blast door in the walls. Airlocks count as a way through; whether they open for whoever's going is for the route planner.
/proc/bot_emitter_gate(obj/machinery/power/emitter/E)
	var/turf/start = get_turf(E)
	if(!start)
		return null
	var/list/seen = list()
	seen[start] = TRUE
	var/list/queue = list(start)
	var/at = 1
	var/obj/machinery/door/poddoor/gate
	while(at <= length(queue))
		var/turf/T = queue[at++]
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || seen[next])
				continue
			seen[next] = TRUE
			if(next.density || (locate(/obj/structure/window) in next) || (locate(/obj/structure/grille) in next))
				continue
			var/obj/machinery/door/poddoor/P = locate() in next
			if(P?.density)
				gate = gate || P
				continue
			queue += next
			if(length(queue) > 60)
				return null
	return gate

/// A button for that blast door this bot may press and can walk to by doors its own ID opens.
/datum/bot_brain/proc/blast_door_button_for(obj/machinery/door/poddoor/gate)
	if(!gate.id)
		return null
	for(var/obj/machinery/button/door/B as anything in bot_buttons_for_door_id(gate.id))
		if(QDELETED(B) || B.z != gate.z || B.normaldoorcontrol || B.panel_open || (B.stat & (NOPOWER|BROKEN)) || !B.allowed(owner))
			continue
		if(can_walk_lawfully_to(B))
			return B
	return null

/// Blast door id -> when it's worth asking for it to be opened again
GLOBAL_LIST_EMPTY(bot_storage_asked)

/// An engineer after an emitter behind a blast door they can't open asks over the radio, and whoever can opens it: the Chief Engineer,
/// whose office the button is in on most maps, or else the Captain or the Head of Personnel.
/proc/bot_ask_for_storage(obj/machinery/door/poddoor/gate, datum/bot_brain/asker)
	var/key = "[gate.id]"
	if(GLOB.bot_storage_asked[key] > world.time)
		return
	GLOB.bot_storage_asked[key] = world.time + 2 MINUTES
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(istype(B.current_goal, /datum/bot_goal/open_blast_door) || istype(B.suspended_goal, /datum/bot_goal/open_blast_door))
			return //somebody's on their way to it
	var/what = lowertext(gate.name)
	bot_say(asker.owner, ":e [pick("Can somebody open [what]? We need the emitters for the blob.", "Need [what] open for the emitters, the blob's spreading.", "Who can get [what] open? I want an emitter on the blob.")]")
	// The AI first: it works the button from the core, as a player's does when asked. In a blob round (n3_blob) the engineers asked for
	// Secure Storage eight times, no head of staff could get to the button, and not one emitter went out.
	for(var/datum/bot_silicon/ai/A in GLOB.bot_silicons)
		if(QDELETED(A.owner) || A.owner.stat != CONSCIOUS || A.subverted() || (gate.stat & (NOPOWER|BROKEN)) || !length(bot_buttons_for_door_id(gate.id)))
			continue
		A.note("opening [gate] for the emitters")
		addtimer(CALLBACK(A, TYPE_PROC_REF(/datum/bot_silicon, say_it), ":e Opening [what]."), 3 SECONDS)
		addtimer(CALLBACK(gate, TYPE_PROC_REF(/obj/machinery/door/poddoor, open)), 4 SECONDS)
		return
	var/checked = 0
	for(var/job in list("Chief Engineer", "Captain", "Head of Personnel"))
		for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
			if(B == asker || B.work_role() != job || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != gate.z || B.gone_loud())
				continue
			if(++checked > 4)
				return
			var/obj/machinery/button/door/button = B.blast_door_button_for(gate)
			if(!button)
				continue
			if(B.state == BOT_STATE_GOAL)
				B.drop_goals("opening [what] for the emitters")
			if(B.state == BOT_STATE_WANDER && B.assign_goal(new /datum/bot_goal/open_blast_door(button, gate)))
				addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_say), B.owner, ":e [pick("On it, opening [what].", "Opening [what] now.", "Give me a minute, I'll get it open.")]"), rand(2 SECONDS, 5 SECONDS))
				return

/// Over to a blast door's button, and pressed if the door's still shut: Secure Storage, for the emitters in it.
/datum/bot_goal/open_blast_door
	lawful = TRUE
	doing = "opening a blast door"
	/// REF() of the door
	var/gate_ref

/// `B`: the button; `gate`: the door it works.
/datum/bot_goal/open_blast_door/New(obj/machinery/button/door/B, obj/machinery/door/poddoor/gate)
	. = ..()
	target = B
	gate_ref = REF(gate)

/// The button, while the door's still shut.
/datum/bot_goal/open_blast_door/resolve_target(datum/bot_brain/bot)
	var/obj/machinery/door/poddoor/gate = locate(gate_ref)
	if(QDELETED(target) || !istype(gate) || !gate.density)
		target = null

/// A walk and the press.
/datum/bot_goal/open_blast_door/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fight_blob/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/press_blast_door_button())
	return list(S)

/// Tells the blob's brain to send the engineers who were waiting on the door.
/datum/bot_goal/open_blast_door/on_success(datum/bot_brain/bot)
	for(var/datum/bot_blob/BB as anything in GLOB.bot_blobs)
		BB.next_dispatch = min(BB.next_dispatch, world.time + 5 SECONDS) //the engineers who were waiting on it go now

/// The press, then a moment while the door slides up.
/datum/bot_step/paced/press_blast_door_button
	max_clicks = 8
	/// Whether the button's pressed.
	var/pressed = FALSE

/// Not pressed yet.
/datum/bot_step/paced/press_blast_door_button/start(datum/bot_brain/bot)
	pressed = FALSE
	return TRUE

/// The one press, then a wait for the door to go up. FALSE if it's open already or the button's out of reach.
/datum/bot_step/paced/press_blast_door_button/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/open_blast_door/G = bot.current_goal
	var/obj/machinery/door/poddoor/gate = istype(G) ? locate(G.gate_ref) : null
	if(!istype(gate) || !gate.density)
		return FALSE
	if(pressed)
		clicks++
		wait_for = 5
		return TRUE
	var/obj/machinery/button/door/B = G.target
	if(QDELETED(B) || !bot.owner.Adjacent(B))
		return FALSE
	pressed = TRUE
	bot_log(bot, "opening [gate] with [B]")
	bot.press_door_button(B)
	return TRUE

/// SUCCESS if the door's open.
/datum/bot_step/paced/press_blast_door_button/finish(datum/bot_brain/bot)
	var/datum/bot_goal/open_blast_door/G = bot.current_goal
	var/obj/machinery/door/poddoor/gate = istype(G) ? locate(G.gate_ref) : null
	return istype(gate) && !gate.density ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Its emitter's storage opened first, if that's shut and this engineer can work the button: a short errand of its own.
/datum/bot_step/open_emitter_storage
	/// Whether it's been to the button.
	var/tried = FALSE

/// SUCCESS with no gate in the way; otherwise one errand to the button (PENDING), and no second.
/datum/bot_step/open_emitter_storage/execute(datum/bot_brain/bot)
	var/obj/machinery/power/emitter/E = bot.current_goal?.target
	if(QDELETED(E))
		return GOAL_STEP_FAIL
	var/obj/machinery/door/poddoor/gate = bot_emitter_gate(E)
	if(!gate)
		return GOAL_STEP_SUCCESS
	if(tried)
		return GOAL_STEP_FAIL
	tried = TRUE
	var/obj/machinery/button/door/B = bot.blast_door_button_for(gate)
	if(!B)
		return GOAL_STEP_FAIL
	return bot.suspend_goal_for(new /datum/bot_goal/open_blast_door(B, gate)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL

/// Switched off, cut free and unwrenched, if it's set up somewhere already.
/datum/bot_step/free_emitter/execute(datum/bot_brain/bot)
	var/obj/machinery/power/emitter/E = bot.current_goal?.target
	if(QDELETED(E) || !bot.owner.Adjacent(E))
		return GOAL_STEP_FAIL
	if(E.active)
		bot.use_atom(E)
		if(QDELETED(E) || E.active)
			return GOAL_STEP_FAIL
	if(E.state == 2) //EMITTER_WELDED
		var/obj/item/weldingtool/W = bot.blob_welder()
		if(!W)
			return GOAL_STEP_FAIL
		bot.use_item_on(W, E)
		if(W.isOn() && (W in bot.owner.held_items))
			bot.toggle_in_hand(W)
		if(QDELETED(E) || E.state == 2)
			return GOAL_STEP_FAIL
	if(E.anchored)
		var/obj/item/wrench = bot.find_or_transform_tool(/obj/item/wrench)
		if(!wrench)
			return GOAL_STEP_FAIL
		bot.use_item_on(wrench, E)
		if(QDELETED(E) || E.anchored)
			return GOAL_STEP_FAIL
		bot_log(bot, "freed [E] to move it")
	return GOAL_STEP_SUCCESS

/// Round to the side of it the way to the spot goes, before taking hold, so it comes along behind. Stood the wrong side, the walk set
/// off through it: the bot stepped round it, the pull broke, and it went the rest of the way with nothing in tow.
/datum/bot_step/move_to/ahead_of_emitter/execute(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	var/obj/machinery/power/emitter/E = G?.target
	if(!istype(G) || QDELETED(E))
		return GOAL_STEP_FAIL
	var/turf/here = get_turf(bot.owner)
	var/turf/at = get_turf(E)
	var/list/path = bot.bot_path_to(G.spot, /turf/proc/Distance_cardinal, /turf/proc/bot_reachable_strict, bot.route_card(), !bot.can_path_through_space())
	var/turf/ahead
	for(var/i in 1 to min(length(path), 6))
		var/turf/T = path[i]
		if(T != here && T != at && get_dist(T, at) <= 1)
			ahead = T
	if(!ahead)
		return GOAL_STEP_SUCCESS //already on the side it goes
	step_target = ahead
	return ..()

/// To the spot, dragging it. If the blob has got near the spot on the way, or its line has emptied, a fresh one from here.
/datum/bot_step/move_to/emitter_spot
	hauling = TRUE

/// Back for it: over to it, round to the side the way goes, and take hold again. Three times, then it's given up.
/datum/bot_step/move_to/emitter_spot/lost_hold(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	if(!istype(G) || QDELETED(G.target) || ++G.regrabs > 3)
		return ..()
	var/list/steps = bot.current_strategy.steps
	for(var/i = steps.Find(src) - 1, i >= 1, i--)
		var/datum/bot_step/S = steps[i]
		if(S.type == /datum/bot_step/move_to) //the walk over to it
			bot.current_step_index = i
			bot.run_current_step()
			return
	return ..()

/// A look at the spot as it goes: a fresh one if the blob's moved or its line's emptied.
/datum/bot_step/move_to/emitter_spot/execute(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	if(!istype(G) || QDELETED(G.target) || bot.owner.pulling != G.target)
		return GOAL_STEP_FAIL
	if(!G.spot_holds())
		if(!G.new_spot(bot))
			return GOAL_STEP_FAIL
		bot_log(bot, "the blob's moved - a new spot for [G.target] at [bot_coord(G.spot)]")
	step_target = G.spot
	return ..()

/// Standing on the spot with it in tow: a step to the side, and it comes on to the spot. A step to the side and not on in front, where
/// it's about to shoot.
/datum/bot_step/set_down_emitter/execute(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	var/mob/living/carbon/human/H = bot.owner
	var/obj/machinery/power/emitter/E = G?.target
	if(!istype(G) || QDELETED(E) || H.pulling != E)
		return GOAL_STEP_FAIL
	var/turf/here = get_turf(H)
	if(here == G.spot)
		var/turf/muzzle = G.aim ? get_step(here, G.aim) : null
		var/turf/behind = get_turf(E)
		var/stepped = FALSE
		for(var/d in GLOB.alldirs) //the cardinals first
			var/turf/T = get_step(here, d)
			if(!T || T == muzzle || T == behind || isspaceturf(T) || T.density || is_blocked_turf(T, TRUE) || (locate(/obj/structure/blob) in T) || bot_in_emitter_fire(T))
				continue
			if(H.Move(T, d))
				stepped = TRUE
				break
		if(!stepped)
			bot_log(bot, "nowhere to step off [bot_coord(here)] to leave [E] there")
			H.stop_pulling()
			return GOAL_STEP_FAIL
	H.stop_pulling()
	if(QDELETED(E) || get_turf(E) != G.spot)
		bot_log(bot, "[E] didn't end up on [bot_coord(G.spot)]")
		return GOAL_STEP_FAIL
	bot_log(bot, "set [E] down at [bot_coord(G.spot)][G.aim ? " to face [dir2text(G.aim)]" : ""]")
	return GOAL_STEP_SUCCESS

/// Turned to face the blob: an alt-click turns it a quarter clockwise.
/datum/bot_step/paced/aim_emitter
	max_clicks = 8
	/// Whether it's stepped round to the emitter's side.
	var/stepped_round = FALSE

/// Not stepped round yet.
/datum/bot_step/paced/aim_emitter/start(datum/bot_brain/bot)
	stepped_round = FALSE
	return TRUE

/// An alt-click turns it a quarter; a step round to its side first if the way off the spot left it out of reach.
/datum/bot_step/paced/aim_emitter/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	var/obj/machinery/power/emitter/E = G?.target
	if(!istype(G) || QDELETED(E) || E.dir == G.aim || E.anchored)
		return FALSE
	if(!bot.owner.Adjacent(E)) //the step off the spot went round a corner from it
		if(stepped_round || !bot.step_beside_emitter(E, G.aim))
			bot_log(bot, "can't get at [E] to turn it")
			return FALSE
		stepped_round = TRUE
		clicks++
		wait_for = 3
		return TRUE
	bot.human_pause(E)
	if(QDELETED(E) || !bot.owner.Adjacent(E))
		return FALSE
	bot.owner.face_atom(E)
	bot.telemetry_clicked(E)
	E.AltClick(bot.owner)
	return TRUE

/// A step on to a tile to the side of or behind an emitter, from next to that tile. Never the one in front of it.
/datum/bot_brain/proc/step_beside_emitter(obj/machinery/power/emitter/E, aim)
	var/turf/here = get_turf(owner)
	var/turf/muzzle = get_step(E, aim)
	for(var/d in GLOB.cardinals)
		var/turf/T = get_step(E, d)
		if(!T || T == muzzle || T.density || is_blocked_turf(T, TRUE) || get_dist(here, T) != 1)
			continue
		if(owner.Move(T, get_dir(here, T)))
			return TRUE
	return FALSE

/// SUCCESS if it faces the blob.
/datum/bot_step/paced/aim_emitter/finish(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	var/obj/machinery/power/emitter/E = G?.target
	return istype(G) && !QDELETED(E) && E.dir == G.aim ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Wrenched, welded and switched on.
/datum/bot_step/secure_emitter/execute(datum/bot_brain/bot)
	var/obj/machinery/power/emitter/E = bot.current_goal?.target
	if(QDELETED(E) || !bot.owner.Adjacent(E))
		return GOAL_STEP_FAIL
	if(!E.anchored)
		var/obj/item/wrench = bot.find_or_transform_tool(/obj/item/wrench)
		if(!wrench)
			return GOAL_STEP_FAIL
		bot.use_item_on(wrench, E)
		if(QDELETED(E) || !E.anchored)
			bot_log(bot, "couldn't wrench [E] down")
			return GOAL_STEP_FAIL
	if(E.state != 2) //EMITTER_WELDED
		var/obj/item/weldingtool/W = bot.blob_welder()
		if(!W)
			return GOAL_STEP_FAIL
		bot.use_item_on(W, E)
		if(W.isOn() && (W in bot.owner.held_items))
			bot.toggle_in_hand(W)
		if(QDELETED(E) || E.state != 2)
			bot_log(bot, "couldn't weld [E] down")
			return GOAL_STEP_FAIL
	if(!E.powernet)
		bot_log(bot, "[E] has no cable to run on")
		return GOAL_STEP_FAIL
	if(!E.active)
		bot.use_atom(E)
	if(QDELETED(E) || !E.active)
		bot_log(bot, "couldn't switch [E] on")
		return GOAL_STEP_FAIL
	bot_log(bot, "switched [E] on at the blob")
	bot_tally("emitter on the blob")
	return GOAL_STEP_SUCCESS

/// Beside it, out of its line, looking every two seconds: off and back with it when the blob comes round its side, the power's gone, or
/// there's been nothing in front of it for a while. Left running if this engineer gets hurt, or after eight minutes of it.
/datum/bot_step/paced/mind_emitter
	max_clicks = 240
	/// Looks in a row with nothing in front of the emitter.
	var/empty_looks = 0
	/// Looks in a row with no power.
	var/dark_looks = 0

/// Counters at nothing.
/datum/bot_step/paced/mind_emitter/start(datum/bot_brain/bot)
	empty_looks = 0
	dark_looks = 0
	return TRUE

/// A look every two seconds: it moves the emitter again if the blob's come round its side, nothing's in front of it or the power's gone; stays beside it out of its line otherwise. FALSE ends the watch.
/datum/bot_step/paced/mind_emitter/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	var/obj/machinery/power/emitter/E = G?.target
	var/mob/living/carbon/human/H = bot.owner
	if(!istype(G))
		return FALSE
	if(QDELETED(E))
		bot_tally("emitter lost to the blob")
		return FALSE
	if(!E.active || H.incapacitated() || H.health < H.maxHealth * 0.5)
		return FALSE
	var/turf/T = get_turf(E)
	for(var/obj/structure/blob/B in orange(BOT_BLOB_EMITTER_TOO_CLOSE, T))
		if(get_dir(E, B) != E.dir || (B.x != E.x && B.y != E.y))
			G.again = "the blob's come round the side"
			break
	empty_looks = bot_emitter_line_worth(T, E.dir) ? 0 : empty_looks + 1
	dark_looks = E.powered ? 0 : dark_looks + 1
	if(!G.again && empty_looks >= 8)
		G.again = "nothing in front of it"
	if(!G.again && dark_looks >= 5)
		G.again = "no power"
	if(G.again)
		bot_log(bot, "moving [E]: [G.again]")
		bot_tally("emitter moved: [G.again]")
		return FALSE
	clicks++
	wait_for = 2 SECONDS
	if(get_dist(H, E) > 1 || bot_in_emitter_fire(get_turf(H))) //back beside it, out of the line
		for(var/turf/open/N in orange(1, T))
			if(get_dist(H, N) == 1 && !is_blocked_turf(N, TRUE) && !(locate(/obj/structure/blob) in N) && !bot_in_emitter_fire(N))
				H.Move(N, get_dir(H, N))
				break
	return TRUE

/// Always SUCCESS: the watch ended one way or another.
/datum/bot_step/paced/mind_emitter/finish(datum/bot_brain/bot)
	return GOAL_STEP_SUCCESS


// ---------------------------------------------------------------------------------------------
// Generators for emitters
// ---------------------------------------------------------------------------------------------
//
// Where there's no live cable in reach of the blob (the blob's eaten the SMES, or there was never any cable there), the engineer wires the
// spot up itself: the floor tiles up on the spot and on the tile beside it, a cable laid on each, the emitter set up on the one, and a
// P.A.C.M.A.N. brought for the other, fuelled with plasma out of engineering's crate, wrenched down and started. The two cables make a
// circuit of their own: on the station's, every APC charging off it takes the generator's power first.

/// When there's no plasma to be had for a generator, as far as this engineer knows
/datum/bot_brain/var/blob_no_fuel_until = 0

/// A crowbar for the floor tiles and a coil of cable, for a spot that has to be wired up: the engineer's belt has both.
/datum/bot_step/ready_for_wiring
	/// Whether it's been for a crowbar.
	var/fetched_crowbar = FALSE
	/// Whether it's been for cable.
	var/fetched_cable = FALSE

/// For a spot with no live cable: a crowbar and a coil of cable fetched (once each) before setting off.
/datum/bot_step/ready_for_wiring/execute(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	if(!istype(G) || !G.gen_spot)
		return GOAL_STEP_SUCCESS
	if(!bot.can_eventually_provide_tool(/obj/item/crowbar))
		if(fetched_crowbar)
			return GOAL_STEP_FAIL
		fetched_crowbar = TRUE
		return bot.seek_tool_for_obstacle(/obj/item/crowbar) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	var/obj/item/stack/cable_coil/coil = bot.find_carried_tool(/obj/item/stack/cable_coil)
	if(!coil || coil.get_amount() < 2)
		if(fetched_cable)
			return GOAL_STEP_FAIL
		fetched_cable = TRUE
		var/datum/bot_goal/acquire_item_type/fetch = new
		fetch.item_type = /obj/item/stack/cable_coil
		fetch.lawful = TRUE
		return bot.suspend_goal_for(fetch) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/// Stood on the spot with the emitter in tow, where there's no live cable: a cable laid there and on the generator's tile beside it. If
/// the emitter came in over the generator's tile, another side.
/datum/bot_step/wire_emitter_spot/execute(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	if(!istype(G) || QDELETED(G.target))
		return GOAL_STEP_FAIL
	if(!G.gen_spot)
		return GOAL_STEP_SUCCESS
	var/turf/behind = get_turf(G.target)
	if(behind == G.gen_spot)
		G.gen_spot = bot_generator_tile(G.spot, G.aim, G.target, behind)
		if(!G.gen_spot)
			bot_log(bot, "nowhere beside [bot_coord(G.spot)] for a generator")
			return GOAL_STEP_FAIL
	for(var/turf/T in list(G.spot, G.gen_spot))
		if(!bot.lay_cable_on(T))
			bot_log(bot, "couldn't lay cable at [bot_coord(T)]")
			return GOAL_STEP_FAIL
	bot_log(bot, "laid cable at [bot_coord(G.spot)] for [G.target], and beside it for a generator")
	return GOAL_STEP_SUCCESS

/// A cable laid on T by hand: the floor tile prised up with a crowbar if there is one, then the coil used on the bare plating, on the
/// yellow layer emitters and generators take their power from. TRUE once there's one there.
/datum/bot_brain/proc/lay_cable_on(turf/T)
	if(bot_cable_on(T))
		return TRUE
	if(get_dist(owner, T) > 1)
		bot_log(src, "[bot_coord(T)] is out of reach from [bot_coord(owner)]")
		return FALSE
	if(!bot_can_wire(T))
		bot_log(src, "can't wire [T] ([T.type])")
		return FALSE
	if(T.intact)
		var/obj/item/crowbar/C = find_or_transform_tool(/obj/item/crowbar)
		if(!C)
			bot_log(src, "no crowbar for the floor tile")
			return FALSE
		use_tool_on(C, T)
		if(T.intact)
			bot_log(src, "the floor tile at [bot_coord(T)] didn't come up ([T.type])")
			return FALSE
	var/obj/item/stack/cable_coil/coil = find_carried_tool(/obj/item/stack/cable_coil)
	if(!coil || !ready_in_hand(coil))
		bot_log(src, coil ? "couldn't get [coil] in hand" : "no cable left")
		return FALSE
	set_coil_layer(coil, /obj/structure/cable)
	use_tool_on(coil, T)
	if(!bot_cable_on(T))
		bot_log(src, "the cable didn't go down at [bot_coord(T)] ([T.type], coil [QDELETED(coil) ? "used up" : "[coil.get_amount()] left, in [coil.loc]"])")
		return FALSE
	return TRUE

/// Plasma for the generator, if the one there is to bring has too little in it: out of engineering's crate, as a rule. Ten sheets taken
/// and the rest put back for the next engineer.
/datum/bot_step/fuel_for_generator
	/// Whether it's been for plasma.
	var/fetched = FALSE

/// For a generator that needs it: plasma fetched once (PENDING), then ten sheets taken and the rest put back in the crate.
/datum/bot_step/fuel_for_generator/execute(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	if(!istype(G) || !G.gen_spot || QDELETED(G.target) || bot_emitter_has_power(G.target))
		return GOAL_STEP_SUCCESS
	var/obj/item/stack/sheet/mineral/plasma/S = bot.find_carried_tool(/obj/item/stack/sheet/mineral/plasma)
	if(S)
		if(fetched)
			bot.take_what_fuel_is_needed(S)
		return GOAL_STEP_SUCCESS
	var/obj/machinery/power/port_gen/pacman/P = bot.generator_for_blob()
	if(!P || P.sheets >= BOT_BLOB_GEN_SHEETS / 2)
		return GOAL_STEP_SUCCESS //none to be had (power_emitter says so), or it's fuelled
	if(fetched)
		bot_log(bot, "no plasma to be had for a generator")
		bot.blob_no_fuel_until = world.time + 5 MINUTES
		return GOAL_STEP_SUCCESS
	fetched = TRUE
	bot_log(bot, "getting plasma for a generator")
	var/datum/bot_goal/acquire_item_type/fetch = new
	fetch.item_type = /obj/item/stack/sheet/mineral/plasma
	fetch.lawful = TRUE
	return bot.suspend_goal_for(fetch) ? GOAL_STEP_PENDING : GOAL_STEP_SUCCESS

/// The sheets a generator wants split off the stack (the stack's alt-click), and the rest put back in the crate it came out of.
/datum/bot_brain/proc/take_what_fuel_is_needed(obj/item/stack/S)
	if(S.get_amount() <= BOT_BLOB_GEN_SHEETS)
		return
	var/obj/structure/closet/crate
	for(var/obj/structure/closet/C in orange(1, owner))
		if(C.opened)
			crate = C
			break
	if(!crate || !ready_in_hand(S))
		return
	var/obj/item/other = owner.get_inactive_held_item()
	if(other)
		stow_or_drop(other)
	human_pause(S)
	if(QDELETED(S) || owner.get_inactive_held_item() || owner.get_active_held_item() != S)
		return
	telemetry_event("split", list("item" = "[S]", "amount" = BOT_BLOB_GEN_SHEETS))
	var/obj/item/stack/taken = S.change_stack(owner, BOT_BLOB_GEN_SHEETS)
	if(!taken)
		return
	use_item_on(S, crate)
	stow_item(taken)
	bot_log(src, "took [BOT_BLOB_GEN_SHEETS] sheets of plasma, the rest back in [crate]")

/// No live cable at the spot: a generator brought and started beside it (an errand of its own, blob_emitter/generator). Without one,
/// mind_emitter finds there's no power and takes the emitter somewhere there is.
/datum/bot_step/power_emitter
	/// Whether it's brought a generator.
	var/tried = FALSE

/// With no power at the spot, a generator brought as an errand of its own (once). SUCCESS either way: no power is the minder's to notice.
/datum/bot_step/power_emitter/execute(datum/bot_brain/bot)
	var/datum/bot_goal/blob_emitter/G = bot.current_goal
	if(!istype(G) || QDELETED(G.target))
		return GOAL_STEP_FAIL
	if(!G.gen_spot || tried || bot_emitter_has_power(G.target))
		return GOAL_STEP_SUCCESS
	var/obj/machinery/power/port_gen/pacman/P = bot.generator_for_blob()
	if(!P)
		bot_log(bot, "no generator to be had for [G.target]")
		return GOAL_STEP_SUCCESS
	if(P.sheets < 1 && !bot.find_carried_tool(P.sheet_path))
		bot_log(bot, "no plasma for [P]")
		return GOAL_STEP_SUCCESS
	tried = TRUE
	return bot.suspend_goal_for(new /datum/bot_goal/blob_emitter/generator(P, G.target, G.gen_spot)) ? GOAL_STEP_PENDING : GOAL_STEP_SUCCESS

/// A P.A.C.M.A.N. this engineer could bring to an emitter: one standing about, or one left running beside an emitter that's since been
/// moved on. The nearest it can walk to. With no plasma found lately, only one with some in it.
/datum/bot_brain/proc/generator_for_blob(prefer_ref)
	var/obj/machinery/power/port_gen/pacman/P = prefer_ref ? locate(prefer_ref) : null
	if(istype(P) && spare_generator(P))
		return P
	var/turf/here = get_turf(owner)
	var/list/by_dist = list()
	for(var/obj/machinery/power/port_gen/pacman/candidate as anything in bot_instances_of(/obj/machinery/power/port_gen/pacman))
		if(spare_generator(candidate))
			by_dist[candidate] = get_dist(here, candidate)
	for(var/tries in 1 to 3)
		P = null
		for(var/obj/machinery/power/port_gen/pacman/candidate as anything in by_dist)
			if(!P || by_dist[candidate] < by_dist[P])
				P = candidate
		if(!P)
			return null
		by_dist -= P
		if(can_walk_lawfully_to(P))
			return P
	return null

/// A P.A.C.M.A.N. nobody's using (or one left running on a stub of cable), with fuel if plasma's short, and a side to take hold from.
/datum/bot_brain/proc/spare_generator(obj/machinery/power/port_gen/pacman/P)
	if(QDELETED(P) || P.type != /obj/machinery/power/port_gen/pacman || P.z != owner.z || !isturf(P.loc) || (P.stat & BROKEN))
		return FALSE
	if(P.active && !bot_generator_left_running(P))
		return FALSE
	if(blob_no_fuel_until > world.time && P.sheets < 1)
		return FALSE
	return !is_failed_engine_part(P) && !taken_by_another(P) && bot_emitter_has_free_side(P)

/// TRUE if a running generator is on a stub of cable with no emitter on it any more: one brought out to an emitter that's been moved on
/// since. One on the station's cable is somebody's backup power.
/proc/bot_generator_left_running(obj/machinery/power/port_gen/P)
	if(!P.powernet)
		return TRUE
	if(length(P.powernet.cables) > 2)
		return FALSE
	return !(locate(/obj/machinery/power/emitter) in P.powernet.nodes)

/// Bringing a P.A.C.M.A.N. to an emitter set up where there was no live cable: dragged on to the wired tile beside it, wrenched down,
/// fuelled and started. The emitter's own hauling steps, with the generator in tow.
/datum/bot_goal/blob_emitter/generator
	doing = "bringing a generator to an emitter"
	/// REF() of the emitter it's for
	var/emitter_ref

/// `P`: the generator; `E`: the emitter it's for; `G`: its tile.
/datum/bot_goal/blob_emitter/generator/New(obj/machinery/power/port_gen/pacman/P, obj/machinery/power/emitter/E, turf/G)
	. = ..(P) //prefer_ref: the one picked for it
	emitter_ref = REF(E)
	spot = G

/// The generator, while its tile still serves the emitter.
/datum/bot_goal/blob_emitter/generator/resolve_target(datum/bot_brain/bot)
	target = null
	if(spot_holds())
		target = bot.generator_for_blob(prefer_ref)

/// Ready it, haul it to its tile, set it down, start it.
/datum/bot_goal/blob_emitter/generator/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fight_blob/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/ready_generator(), new /datum/bot_step/move_to/ahead_of_emitter(), new /datum/bot_step/sm_take_hold(), \
		new /datum/bot_step/move_to/emitter_spot(), new /datum/bot_step/set_down_emitter(), new /datum/bot_step/start_generator())
	return list(S)

/// Whether the generator's tile still serves the emitter.
/datum/bot_goal/blob_emitter/generator/spot_holds()
	var/obj/machinery/power/emitter/E = locate(emitter_ref)
	return istype(E) && !QDELETED(E) && bot_generator_tile_ok(spot, get_turf(E), E.dir, target)

/// It has no other spot: FALSE.
/datum/bot_goal/blob_emitter/generator/new_spot(datum/bot_brain/bot)
	return FALSE

/// Nothing more.
/datum/bot_goal/blob_emitter/generator/on_success(datum/bot_brain/bot)
	return

/// Lets go; the generator's left alone a while.
/datum/bot_goal/blob_emitter/generator/on_give_up(datum/bot_brain/bot)
	if(bot.owner.pulling == target)
		bot.owner.stop_pulling()
	if(!QDELETED(target))
		LAZYSET(bot.failed_engine_parts, target, world.time + rand(1200, 2400))

/// Switched off and unwrenched if it's running somewhere, and filled with the plasma brought for it.
/datum/bot_step/ready_generator/execute(datum/bot_brain/bot)
	var/obj/machinery/power/port_gen/pacman/P = bot.current_goal?.target
	if(!istype(P) || QDELETED(P) || !bot.owner.Adjacent(P))
		return GOAL_STEP_FAIL
	if(P.active)
		bot.switch_generator(P)
		if(QDELETED(P) || P.active)
			return GOAL_STEP_FAIL
	if(P.anchored)
		var/obj/item/wrench = bot.find_or_transform_tool(/obj/item/wrench)
		if(!wrench)
			return GOAL_STEP_FAIL
		bot.use_item_on(wrench, P)
		if(QDELETED(P) || P.anchored)
			return GOAL_STEP_FAIL
		bot_log(bot, "unwrenched [P] to move it")
	bot.fuel_generator(P)
	if(!P.HasFuel())
		bot_log(bot, "no fuel for [P]")
		return GOAL_STEP_FAIL
	return GOAL_STEP_SUCCESS

/// On the tile beside the emitter: wrenched down on to the cable there, and started.
/datum/bot_step/start_generator/execute(datum/bot_brain/bot)
	var/obj/machinery/power/port_gen/pacman/P = bot.current_goal?.target
	if(!istype(P) || QDELETED(P) || !bot.owner.Adjacent(P))
		return GOAL_STEP_FAIL
	if(!P.anchored)
		var/obj/item/wrench = bot.find_or_transform_tool(/obj/item/wrench)
		if(!wrench)
			return GOAL_STEP_FAIL
		bot.use_item_on(wrench, P)
		if(QDELETED(P) || !P.anchored)
			bot_log(bot, "couldn't wrench [P] down")
			return GOAL_STEP_FAIL
	if(!P.powernet)
		bot_log(bot, "[P] isn't on the cable")
		return GOAL_STEP_FAIL
	bot.fuel_generator(P)
	if(!P.active)
		bot.switch_generator(P)
	if(QDELETED(P) || !P.active)
		bot_log(bot, "couldn't start [P]")
		return GOAL_STEP_FAIL
	bot_log(bot, "started [P] beside the emitter")
	bot_tally("generator on an emitter")
	return GOAL_STEP_SUCCESS

/// The generator's panel (port_gen.dm, ui_act "toggle_power"): on if it's off, off if it's on.
/datum/bot_brain/proc/switch_generator(obj/machinery/power/port_gen/pacman/P)
	human_pause(P)
	if(QDELETED(P) || !owner.Adjacent(P))
		return
	owner.face_atom(P)
	telemetry_ui_action(P, "toggle_power")
	P.TogglePower()

/// Plasma carried, into the generator if it's low.
/datum/bot_brain/proc/fuel_generator(obj/machinery/power/port_gen/pacman/P)
	if(P.sheets >= BOT_BLOB_GEN_SHEETS / 2)
		return
	var/obj/item/stack/S = find_carried_tool(P.sheet_path)
	if(!S)
		return
	bot_log(src, "filling [P] with [S.get_amount()] sheets of plasma")
	use_item_on(S, P)

// ---------------------------------------------------------------------------------------------
// The armory, and going in together
// ---------------------------------------------------------------------------------------------
//
// A player's answer to a blob is burn from a distance, and a crowd: the Warden opens the armory and the officers take lasers (a blob
// takes a laser's whole burn and half a club's blow), and the crew gather somewhere well back and go in together, not one at a time as
// each finishes what it was doing. The first shift of these (2026-11-21) had the armory shut the whole time (a blob wasn't a suit or a
// killer, so nobody authorised it) and the volunteers each walked straight to the edge on their own.

/// Set when the core makes its announcement, three minutes in (core.dm): from then on the whole station has been told.
/obj/structure/blob/core/var/bot_announced = FALSE

/// The core's announcement (three minutes in) is when the crew are told: bot_blob_alert() counts it.
/obj/structure/blob/core/generate_announcement()
	bot_announced = TRUE
	return ..()

/// The core of a blob the crew have been told of, still standing, aboard: Security's armory is open for it as for a nanosuit. In the
/// Bot Gym only a core in the asking bot's own arena counts, and no core off the station level does.
/proc/bot_blob_alert(datum/bot_brain/asking)
	for(var/obj/structure/blob/core/core as anything in GLOB.blob_cores)
		if(QDELETED(core) || !core.bot_announced)
			continue
		if(asking?.gym_run)
			if(get_area(core) != get_area(asking.owner))
				continue
		else if(!is_station_level(core.z))
			continue
		return core
	return null

/// A wave of volunteers on the way to a blob, and where they meet: a spot well back from its edge. They go in once most of them are
/// there, or a while after the first got there, whoever's still on the way going straight in behind.
/datum/bot_blob_rally
	/// Where the group meets.
	var/turf/spot
	/// When it was made: it lasts six minutes.
	var/made_at = 0
	/// How many were sent, and how many have got to the spot
	var/size = 0
	/// How many have got there.
	var/arrived = 0
	/// When the first got there.
	var/first_in = 0
	/// Whether the group's gone in.
	var/released = FALSE

/// One more volunteer at the spot; the first starts the clock.
/datum/bot_blob_rally/proc/arrive()
	if(!arrived)
		first_in = world.time
	arrived++

/// TRUE once the group goes in.
/datum/bot_blob_rally/proc/ready()
	if(released)
		return TRUE
	if(!arrived || bot_blob_bomb_pending(core_ref)) //a bomb on its way to it, or set (goals/blob_tactics.dm): in after it's gone off
		return FALSE
	var/need = max(BOT_BLOB_RALLY_LEAST, CEILING(size * 0.7, 1))
	if((arrived >= need && world.time >= first_in + BOT_BLOB_RALLY_MIN) || world.time >= first_in + BOT_BLOB_RALLY_MAX)
		released = TRUE
		log_game("BOT BLOB: the group goes in, [arrived] of [size] there, [round((world.time - first_in) / 10)] s after the first")
	return released

/// Open floor six to ten tiles off the blob's nearest edge to `from`, none of the blob within five of it, and as near to `from` as that
/// goes: where the crew gather. Null if there's nowhere.
/datum/bot_blob/proc/staging_spot(turf/from, datum/bot_brain/asker)
	var/turf/edge
	var/nearest
	for(var/obj/structure/blob/B as anything in owner.blobs_legit)
		if(QDELETED(B) || B.z != from.z)
			continue
		var/d = get_dist(from, B)
		if(isnull(nearest) || d < nearest)
			nearest = d
			edge = get_turf(B)
	if(!edge)
		return null
	var/list/scored = list()
	for(var/turf/open/floor/T in range(BOT_BLOB_RALLY_GAP_MAX, edge))
		var/gap = get_dist(T, edge)
		if(gap < BOT_BLOB_RALLY_GAP_MIN || T.density || (asker && !asker.turf_air_is_breathable(T)) || is_blocked_turf(T, TRUE) || (locate(/obj/structure/blob) in range(BOT_BLOB_RALLY_GAP_MIN - 1, T)))
			continue
		scored[T] = get_dist(from, T) + abs(gap - (BOT_BLOB_RALLY_GAP_MIN + 1)) * 2
	// One it can walk to, by doors it opens: the best-scored was often in a room behind a locked door (Toxins, the Kitchen's cold room),
	// and every volunteer sent there gave the wave up on the way, 59 times in twelve shifts.
	for(var/tries in 1 to 5)
		var/turf/best
		for(var/turf/T as anything in scored)
			if(!best || scored[T] < scored[best])
				best = T
		if(!best)
			return null
		if(!asker || asker.can_walk_lawfully_to(best))
			return best
		scored -= best
		for(var/turf/T as anything in scored.Copy()) //nor the rest of that room
			if(get_area(T) == get_area(best))
				scored -= T
	return null

/// To the group's spot, armed, and then in with the rest.
/datum/bot_goal/rally_for_blob
	doing = "gathering to go at the blob"
	/// The wave it's with.
	var/datum/bot_blob_rally/rally
	/// REF() of the core, as for approach_blob
	var/core_ref

/// `C`: the core; `R`: the wave's rally.
/datum/bot_goal/rally_for_blob/New(obj/structure/blob/core/C, datum/bot_blob_rally/R)
	. = ..()
	core_ref = REF(C)
	rally = R

/// The wave's meeting spot, while the core's there.
/datum/bot_goal/rally_for_blob/resolve_target(datum/bot_brain/bot)
	target = null
	var/obj/structure/blob/core/core = locate(core_ref)
	if(!istype(core) || QDELETED(core) || !rally?.spot)
		return
	target = rally.spot

/// Arm, walk to the spot, wait for the rest.
/datum/bot_goal/rally_for_blob/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/fight_blob/S = new
	S.steps = bot.blob_arming_steps() + list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/wait_for_group())
	return list(S)

/// Straight in with the group: go_at_the_blob().
/datum/bot_goal/rally_for_blob/on_success(datum/bot_brain/bot)
	bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, go_at_the_blob), core_ref), loud_too = TRUE)

/// The approach goal for a core by its REF, if it's still there.
/datum/bot_brain/proc/go_at_the_blob(core_ref)
	var/obj/structure/blob/core/core = locate(core_ref)
	if(!istype(core) || QDELETED(core))
		return FALSE
	return assign_goal(new /datum/bot_goal/approach_blob(core))

/// Stands at the spot until the rest are there, or the rally's time is up.
/datum/bot_step/paced/wait_for_group
	max_clicks = 10
	/// Whether it's been counted at the spot.
	var/counted = FALSE
	/// When it stops waiting.
	var/until = 0

/// Counts it at the spot (once) and sets how long it'll wait.
/datum/bot_step/paced/wait_for_group/start(datum/bot_brain/bot)
	var/datum/bot_goal/rally_for_blob/G = bot.current_goal
	if(!istype(G) || !G.rally)
		return FALSE
	if(!counted)
		counted = TRUE
		G.rally.arrive()
	until = world.time + BOT_BLOB_RALLY_MAX + 30 SECONDS
	return TRUE

/// A look every two seconds until the group goes in (rally.ready()), the blob's grown on to it, or the time's up. FALSE then.
/datum/bot_step/paced/wait_for_group/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/rally_for_blob/G = bot.current_goal
	if(istype(G) && bot_blob_bomb_pending(G.core_ref))
		until = max(until, world.time + 30 SECONDS) //waited out: the bomb's the group's way in
	if(!istype(G) || !G.rally || world.time >= until || G.rally.ready())
		return FALSE
	if(locate(/obj/structure/blob) in range(BOT_BLOB_RALLY_GAP_MIN - 3, bot.owner)) //it's grown on to them: in, there's no waiting here
		G.rally.released = TRUE
		return FALSE
	wait_for = 20
	return TRUE

#undef BOT_BLOB_TICK
#undef BOT_BLOB_RESOURCES
#undef BOT_BLOB_FACTORIES
#undef BOT_BLOB_EMITTERS
#undef BOT_BLOB_EMITTER_GAP_MIN
#undef BOT_BLOB_EMITTER_GAP_MAX
#undef BOT_BLOB_EMITTER_CLEAR
#undef BOT_BLOB_EMITTER_TOO_CLOSE
#undef BOT_BLOB_EMITTER_REACH
#undef BOT_BLOB_GEN_PENALTY
#undef BOT_BLOB_GEN_SHEETS
#undef BOT_BLOB_RALLY_GAP_MIN
#undef BOT_BLOB_RALLY_GAP_MAX
#undef BOT_BLOB_RALLY_LEAST
#undef BOT_BLOB_RALLY_MIN
#undef BOT_BLOB_RALLY_MAX

/// Blob rounds: the mode turns the picked crew member into an overmind by handing over its key (transform_procs.dm). A bot's goes nowhere, so
/// the overmind came out with no mind, no blob antagonist and nobody playing it: the mode's post_setup() stopped on "Cannot modify
/// null.name", and the camera wrote "null.healths" to the runtime log 340 times a round with no HUD (live round n0_blob, 2026-11-10).
/// A bot's mind goes over instead, and the bot blob plays it.
/mob/living/carbon/human/become_overmind(starting_points = 60)
	if(!mind || !bot_brain) //a bot has a key of its own (bot_identity.dm) but no client, and setting that on the camera moves nothing
		return ..()
	var/mob/camera/blob/B = new /mob/camera/blob(get_turf(src), starting_points)
	mind.transfer_to(B)
	if(!B.mind.has_antag_datum(/datum/antagonist/blob))
		B.mind.add_antag_datum(/datum/antagonist/blob)
	new /datum/bot_blob(B)
	log_game("BOT BLOB: [B.mind.name] is the blob, from the round's pick")
	qdel(src)
	return B

/// The mode counts its antagonists still going among living mobs with a client (game_mode.dm check_finished()). An overmind is a camera
/// and a bot's has no client, so a blob round with a bot blob ended 0.6 s after it started (live round n2_blob). A bot blob with its core
/// still standing, or not yet placed, keeps it going; the blob's win and its death end it as they would.
/datum/game_mode/blob/check_finished(force_ending)
	if(!force_ending && !station_was_nuked && SSshuttle.emergency?.mode != SHUTTLE_ENDGAME)
		for(var/datum/bot_blob/B as anything in GLOB.bot_blobs)
			if(!QDELETED(B.owner) && (!B.owner.placed || !QDELETED(B.owner.blob_core)))
				return FALSE
	return ..()
