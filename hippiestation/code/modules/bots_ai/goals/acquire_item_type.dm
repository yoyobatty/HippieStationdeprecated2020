// Generic "go get one of these" goal - reusable for any item type, not just the
// curated personal-objective pool below (a real antagonist steal objective could
// reuse this exact goal type with its target item later).
/datum/bot_goal/acquire_item_type
	var/item_type
	/// How many of the nearest it checks it can walk to, lawfully: past that it gives up. Six is plenty for most things; a chemist's
	/// screwdriver (goals/chem_lab.dm) has the nearest ones behind Engineering's and Robotics' doors.
	var/lawful_tries = 6
	/// Only one with nothing in it: a beaker for a fresh brew, not the one somebody left half full on the side
	var/empty_only = FALSE
	/// A stack: only one with at least this many in it. A Chief Engineer after glass for a window (two sheets) picked up the nearest, a
	/// single sheet, and gave the repair up on getting back with it, four windows running (Bot Shift ev1204 run2, Perry Nakata).
	var/min_amount = 0
	/// Only one under a roof that isn't a ruin's: on Lavaland, one in the outpost and not out over the wastes for it.
	var/under_a_roof = FALSE

/// Whether a place to get one is somewhere this bot can stand: assign_goal() (bot_goals.dm) turns down anything in air it can't
/// breathe, and it turned down the whole fetch for the nearest one. A doctor after a scalpel for somebody on the floor was told the
/// nearest was in a room with no air, and never looked at the one on the next table: three of four operations tried went that way.
/// Nor one it's given up on a few times running (note_give_up(), bot_goals.dm): the goal was turned down at that one and nothing else
/// was looked at, so the nearest pair of zipties, in a maintenance room nobody had a way into, stood between a Warden and the next pair.
/// Nor one beyond the tiles it knows it's cut off among (cut_off_from(), bot_brain.dm). A chemist shut in part of Medbay by firelocks went
/// for a first-aid kit, a crowbar, a crate and a syringe gun outside it one after another, and found no way to each (Bot Shift night3 run4,
/// Sam Delacroix).
/datum/bot_goal/acquire_item_type/proc/can_stand_at(datum/bot_brain/bot, atom/source)
	if(bot.give_up_rests && world.time < LAZYACCESS(bot.give_up_rests, "[type] [REF(source)]"))
		return FALSE
	if(!past_doors && bot.cut_off_from(get_turf(source), TRUE))
		return FALSE
	// Hurt past half on Lavaland, nothing out of a ruin or out on the open ground: what lives there finishes off whoever comes in for it. A
	// miner at 23 health went into the winter biodome for a bruise pack it had seen there, and an undead eskimo killed her in two seconds (Bot
	// Shift batch hood_sweep2 run1, Skyler Voss). Another set off 80 tiles across the wastes for a trauma kit and the legions had her on the
	// way (hood_sweep6 run1, Jo Sandoval).
	// One a few steps off is fine. A goliath knocked a miner's pick out of its hand, and it walked off to the outpost for another with its
	// own at its feet (Bot Shift batch real_b106_miner run4, Ollie Strand).
	var/area/source_area = get_area(source)
	if((under_a_roof || bot.owner.health < bot.owner.maxHealth / 2 && bot.on_lavaland()) && (istype(source_area, /area/ruin) || source_area?.outdoors) && get_dist(bot.owner, source) > 3)
		return FALSE
	return braves_bad_air || !bot.in_bad_air(source) || bot.is_eva_ready()

/// No way to the one it went for (do_repath() found none, in a maintenance room its card doesn't open, which the room's "no way in" memory
/// leaves out): that one's let be a couple of minutes and the next look picks another (can_stand_at()). It was picked again until the fourth
/// failure in a row (note_give_up()), each a route search: Harper Nwosu went for one emergency firesuit four times, then the next one four,
/// then the next three (Bot Shift blockers6 run11).
/datum/bot_goal/acquire_item_type/on_give_up(datum/bot_brain/bot)
	if(!target || !bot.no_way_to(target))
		return
	var/key = give_up_key()
	// Twice as long each time running (grown_rest()). MetaStation's box of beakers in Medbay Storage stands on a table with windows on three
	// sides and another table on the fourth, and chemists set off for it every couple of minutes (Bot Shift night2: 30 walks with no way in five shifts).
	var/rest = bot.grown_rest(key, 2 MINUTES)
	if(LAZYACCESS(bot.give_up_rests, key) < world.time + rest) //not cut short if note_give_up() just set a longer one
		LAZYSET(bot.give_up_rests, key, world.time + rest)

/// Whether this one, lying about, is what's wanted. Kinds the game files under the type that nobody would take for one aren't
/// (bot_counts_as(), bot_knowledge.dm).
/datum/bot_goal/acquire_item_type/proc/will_do(obj/item/I)
	if(!bot_counts_as(I.type, item_type))
		return FALSE
	if(min_amount && istype(I, /obj/item/stack))
		var/obj/item/stack/S = I
		if(S.get_amount() < min_amount)
			return FALSE
	return !empty_only || !I.reagents?.total_volume

// Picks the NEAREST reachable-looking candidate on the bot's own z-level, not just the
// first match world// happens to iterate to. A plain "first in world" scan used to
// hand back whatever instance of the type was created first/earliest in memory,
// regardless of where that was - confirmed in-game repeatedly sending a bot after the
// exact same beaker sitting on a completely different z-level (CentCom/away
// storage), which can never path there and fails every single time. Distance is still
// a cheap proxy, not a real reachability check (that's what the actual pathfind in
// do_repath() is for) - but same-z + nearest first means a genuinely reachable local
// item is tried before a farther/off-map one of the same type.
/// One it knows is in C that will do (will_do()). An anesthetic tank counted as a tank to breathe from, and a bot on a ruin took one out
/// of a crate as its fresh tank (Bot Shift n1214b run1, Riley Osei).
/datum/bot_goal/acquire_item_type/proc/known_inside(datum/bot_brain/bot, atom/C)
	for(var/obj/item/I in C)
		if(istype(I, item_type) && bot.knows_of(I) && will_do(I))
			return I
	return null

/datum/bot_goal/acquire_item_type/resolve_target(datum/bot_brain/bot)
	// only what it knows of: where things are kept, or where it saw them (bot_knowledge.dm). A look round first, as anybody does.
	bot.glance_at_items()
	if(lawful)
		target = nearest_lawful_source(bot)
		return
	var/obj/item/best
	var/best_dist
	for(var/obj/item/I as anything in bot_instances_of(item_type))
		if(!isturf(I.loc) || I.anchored || bot.on_a_shuttle_without_me(I) || !bot.knows_of(I) || !will_do(I) || !can_stand_at(bot, I))
			continue //already held/worn/bagged, or fixed in place - not freely takeable
		var/turf/T = I.loc
		if(T.z != bot.owner.z)
			continue
		var/dist = get_dist(bot.owner, I)
		if(!best || dist < best_dist)
			best = I
			best_dist = dist
	if(best)
		target = best
		return

	// Nothing loose anywhere - try a closet/locker instead. Several item_types this goal
	// is used for round-start (an internals tank stored in suit storage, say) commonly
	// exist ONLY inside a locker, never as a loose floor item at all - without this tier
	// the loose-item scan above would come up empty and the whole goal would just fail,
	// even with several right there behind a door.
	var/obj/structure/closet/best_closet
	var/best_closet_dist
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet))
		if(QDELETED(C) || !isturf(C.loc) || C.z != bot.owner.z || bot.on_a_shuttle_without_me(C))
			continue
		if(C.secure && C.locked && !C.allowed(bot.owner))
			continue //can't open it anyway - not a real candidate
		if(!known_inside(bot, C) || !can_stand_at(bot, C))
			continue
		var/dist = get_dist(bot.owner, C)
		if(!best_closet || dist < best_closet_dist)
			best_closet = C
			best_closet_dist = dist
	target = best_closet
	// or a machine that sells them, if that's nearer (bot_knowledge.dm)
	var/list/vendors = bot.vendors_selling(item_type)
	for(var/obj/machinery/vending/V as anything in vendors)
		if(!can_stand_at(bot, V))
			continue
		if(!target || vendors[V] < best_closet_dist)
			target = V
			best_closet_dist = vendors[V]
	if(!target)
		bot_log(bot, "knows of no [item_type] to get (bot_knowledge.dm)")
		bot.ask_where(item_type) //"anyone seen one?" (bot_knowledge.dm)

/// For an everyday fetch (`lawful`): the nearest one this bot can simply walk up to - loose, or in a locker it may
/// open. The nearest as the crow flies is as often as not on somebody else's desk, behind a door this bot has no
/// business opening.
/// `quietly`: only having a look, so nobody's asked on the radio.
/datum/bot_goal/acquire_item_type/proc/nearest_lawful_source(datum/bot_brain/bot, quietly = FALSE)
	var/list/found = known_sources(bot)
	var/tries = 0
	var/known = length(found)
	while(length(found) && tries++ < lawful_tries)
		var/atom/nearest
		for(var/atom/A as anything in found)
			if(!nearest || found[A] < found[nearest])
				nearest = A
		found -= nearest
		if(bot.can_walk_lawfully_to(nearest))
			return nearest
		// The others on that tile go with it: the search said there's no way to any of them. Six of the Quartermaster's sixteen
		// tries were six stacks on Robotics' one table (Bot Shift night28 crew 80).
		var/turf/searched = get_turf(nearest)
		var/list/same_tile = list()
		for(var/atom/A as anything in found)
			if(get_turf(A) == searched)
				same_tile += A
		found -= same_tile
	if(quietly)
		return null
	// Which it was: nothing known of at all, or known and behind somebody else's door
	bot_log(bot, "knows of no [item_type] to get, lawfully (bot_knowledge.dm) - [known ? "[known] known of, and no way to the nearest [min(tries, lawful_tries)] places by its own doors" : "none known of"]")
	bot.ask_where(item_type) //"anyone seen one?" (bot_knowledge.dm)
	return null

/// Every place it knows of that it could get one from, whether or not there's a way there -> how far off
/datum/bot_goal/acquire_item_type/proc/known_sources(datum/bot_brain/bot)
	var/list/found = list()
	var/obj/item/card/id/card = bot.route_card()
	for(var/obj/item/I as anything in bot_instances_of(item_type))
		if(QDELETED(I) || !isturf(I.loc) || I.anchored || I.z != bot.owner.z || bot.on_a_shuttle_without_me(I) || !bot.knows_of(I) || !will_do(I) || !can_stand_at(bot, I))
			continue
		found[I] = get_dist(bot.owner, I) + foreign_room_penalty(card, I)
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet))
		if(QDELETED(C) || !isturf(C.loc) || C.z != bot.owner.z || bot.on_a_shuttle_without_me(C))
			continue
		if(C.secure && C.locked && !C.allowed(bot.owner))
			continue
		if(!known_inside(bot, C) || !can_stand_at(bot, C))
			continue
		found[C] = get_dist(bot.owner, C) + 3 + foreign_room_penalty(card, C) //a loose one is less bother than rummaging
	var/list/vendors = bot.vendors_selling(item_type) //or buy one (bot_knowledge.dm)
	for(var/obj/machinery/vending/V as anything in vendors)
		if(can_stand_at(bot, V))
			found[V] = vendors[V] + foreign_room_penalty(card, V)
	return found

/// How much further off a source counts when it's in a room none of whose own doors opens to the bot's card: those are tried after the
/// rooms it may walk into, not first. The nearest stacks of metal to Cargo's autolathe lay in the AI satellite, Engineering, the bar and
/// Xenobiology, and the Quartermaster's sixteen tries ran out before the Auxiliary Tool Storage's (Bot Shift night28 crew 80). A room
/// with no door of its own (its doors stand in the hall's area) isn't counted against.
/datum/bot_goal/acquire_item_type/proc/foreign_room_penalty(obj/item/card/id/card, atom/source)
	var/area/A = get_area(source)
	return (A && !bot_card_opens_area(card, A)) ? 300 : 0

/// On a shuttle it isn't aboard, which could leave with it before it gets there: Cargo's own aside, which is Cargo's to unload. An assistant
/// just off the arrival shuttle went back aboard for its first-aid kit as it left, and the dock decompressed round them.
/datum/bot_brain/proc/on_a_shuttle_without_me(atom/A)
	var/area/where = get_area(A)
	return istype(where, /area/shuttle) && !istype(where, /area/shuttle/supply) && where != get_area(owner)

/datum/bot_goal/acquire_item_type/get_strategies(datum/bot_brain/bot)
	if(istype(target, /obj/structure/closet))
		return list(new /datum/bot_strategy/grab_item_from_locker(item_type))
	if(istype(target, /obj/machinery/vending))
		return list(new /datum/bot_strategy/buy_item(item_type))
	return list(new /datum/bot_strategy/grab_item())

/datum/bot_strategy/grab_item/New()
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/pickup_item())

/datum/bot_strategy/grab_item/is_feasible(datum/bot_brain/bot)
	return TRUE

/datum/bot_strategy/grab_item_from_locker/New(item_type)
	. = ..()
	steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/interact(), new /datum/bot_step/pickup_from_target(item_type))

/datum/bot_strategy/grab_item_from_locker/is_feasible(datum/bot_brain/bot)
	return TRUE

// Personal objectives: occasionally, instead of just wandering, a bot decides it
// wants something specific - mirrors how a real player invents their own little
// goals mid-round rather than only reacting to what's directly in front of them.
GLOBAL_LIST_INIT(bot_personal_objective_lines, list(
	list(/obj/item/clothing/gloves/color/yellow, "I could use some insulated gloves.", "Nice, got some insulated gloves."),
	list(/obj/item/crowbar, "I should grab a crowbar.", "Got a crowbar."),
	list(/obj/item/screwdriver, "I need a screwdriver.", "Found a screwdriver."),
	list(/obj/item/flashlight, "Could use a flashlight.", "Got a flashlight."),
	list(/obj/item/extinguisher, "I should grab a fire extinguisher, just in case.", "Got a fire extinguisher."),
))

/// Sets it a small thing of its own to get (GLOB.bot_personal_objective_lines): insulated gloves, a crowbar, a screwdriver, a flashlight, an extinguisher. The same walk and pick-up as any errand.
/datum/bot_brain/proc/try_personal_objective()
	var/list/line = pick(GLOB.bot_personal_objective_lines)
	var/datum/bot_goal/acquire_item_type/goal = new()
	goal.item_type = line[1]
	goal.flavor_success = line[3]
	// A whim, not a mission: one it can walk to, or it lets the idea go. These used to be fetched through whatever
	// was in the way - a clown after a screwdriver went in through maintenance, ended up shut in the Toxins lab
	// with no way to open its doors from inside, and was still there when the evacuation shuttle left.
	goal.lawful = TRUE
	if(!assign_goal(goal))
		return FALSE
	if(someone_to_talk_to()) //bot_chatter.dm. Said to nobody, "I need a screwdriver." was a tell (Bot Shift gait1209: 26 times).
		bot_say(owner, line[2])
	return TRUE
