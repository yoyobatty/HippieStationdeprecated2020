// Ore boxes for the miners on foot. The Ripley's pilot fills the box in its hold (goals/mining_mech.dm), and that's still the best way to
// mine. The rest used to ride the shuttle up with every full satchel, about one trip every three minutes. A player keeps an ore box near
// where they're digging instead, empties the satchel into it and takes the box up at the end of the trip (the user, 2026-12-10).
//
// The outpost has a few ore boxes lying about. With its satchel full, a miner goes to the box it's been filling, or the nearest one nobody
// else has, and clicks it with the satchel (ore_box/attackby()). If the box is more than ten tiles from where it was digging, it pulls the
// box over and leaves it somewhere with room round it, never in a tunnel. Once the box is full or the trip's over, the box gets pulled
// aboard the shuttle and rides up too. At the station it goes on the redemption machine's input, where the machine empties it
// (ore_redemption/process()). Then it's pulled off again, as the machine ignores ore dropped on the floor under a box.

/// How far a miner goes for an ore box with its satchel full.
#define BOT_ORE_BOX_FETCH 40
/// The box is kept within this many tiles of the digging.
#define BOT_ORE_BOX_NEAR 10
/// Ore in the box that's a load worth taking up, four or five satchels.
#define BOT_ORE_BOX_LOAD 200
/// Ore in the box worth pulling back to the shuttle when the trip ends for another reason.
#define BOT_ORE_BOX_WORTH 20
/// How far from the shuttle a box still gets pulled back to it.
#define BOT_ORE_BOX_HAUL 60
/// How long it sticks to satchel trips after a box came to nothing.
#define BOT_ORE_BOX_REST (3 MINUTES)

/// REF(ore box) -> weakref to the miner filling it.
GLOBAL_LIST_EMPTY(bot_ore_box_users)

/datum/bot_brain
	/// The ore box it's filling, a weakref.
	var/datum/weakref/mining_ore_box
	/// Until when it leaves ore boxes alone after one came to nothing.
	var/mining_box_rest_until = 0
	/// Ore it has put in ore boxes this shift.
	var/ores_boxed = 0

/// The miner filling this box, if it's still at it.
/proc/bot_ore_box_user(obj/structure/ore_box/box)
	var/key = REF(box)
	var/datum/weakref/ref = GLOB.bot_ore_box_users[key]
	if(!ref)
		return null
	var/datum/bot_brain/B = ref.resolve()
	if(!B || QDELETED(B.owner) || B.owner.stat == DEAD || B.logged_off || !B.is_miner() || B.mining_ore_box?.resolve() != box)
		GLOB.bot_ore_box_users -= key
		return null
	return B

/// The box this miner has been filling, if it's still on the floor somewhere and nobody else has hold of it.
/datum/bot_brain/proc/my_ore_box()
	var/obj/structure/ore_box/box = mining_ore_box?.resolve()
	if(!box || QDELETED(box) || !isturf(box.loc) || (box.pulledby && box.pulledby != owner))
		return null
	return box

/// Done with the box. Somebody else can have it now.
/datum/bot_brain/proc/let_go_of_ore_box()
	var/obj/structure/ore_box/box = mining_ore_box?.resolve()
	if(box)
		GLOB.bot_ore_box_users -= REF(box)
	mining_ore_box = null

/// Whether a box on this level could take a satchel's ore. It has to be on the floor, not pulled by somebody else, and in the same Bot Gym arena.
/datum/bot_brain/proc/ore_box_usable(obj/structure/ore_box/box)
	if(QDELETED(box) || !isturf(box.loc) || box.z != owner.z)
		return FALSE
	if(box.pulledby && box.pulledby != owner)
		return FALSE
	if(gym_run && get_area(box) != get_area(owner))
		return FALSE
	var/datum/bot_brain/user = bot_ore_box_user(box)
	return !user || user == src

/// The box to empty a full satchel into. Its own if that's near enough, else the nearest one nobody's using. Null means it rides up with
/// the satchel as before.
/datum/bot_brain/proc/ore_box_for_satchel()
	if(world.time < mining_box_rest_until || in_mech())
		return null
	var/turf/here = get_turf(owner)
	if(!here)
		return null
	var/obj/structure/ore_box/mine = my_ore_box()
	if(mine && ore_box_usable(mine) && get_dist(here, mine) <= BOT_ORE_BOX_FETCH)
		return mine
	var/obj/structure/ore_box/best
	var/best_dist
	for(var/obj/structure/ore_box/box as anything in bot_instances_of(/obj/structure/ore_box))
		if(!ore_box_usable(box))
			continue
		var/dist = get_dist(here, box)
		if(dist > BOT_ORE_BOX_FETCH || (best && dist >= best_dist))
			continue
		best = box
		best_dist = dist
	return best

/// The box it's been filling holds a load worth taking up, and it's down here with it.
/datum/bot_brain/proc/ore_box_full()
	var/obj/structure/ore_box/box = my_ore_box()
	return box && box.z == owner.z && bot_ore_count(box) >= BOT_ORE_BOX_LOAD

/// With its satchel full, the ore goes in the box, and the box gets pulled nearer the digging if it's far off. TRUE if it's gone to.
/datum/bot_brain/proc/try_fill_ore_box()
	var/obj/structure/ore_box/box = ore_box_for_satchel()
	if(!box)
		return FALSE
	var/turf/digging = get_turf(owner)
	var/turf/park
	if(get_dist(box, digging) > BOT_ORE_BOX_NEAR)
		park = bot_ore_box_spot(digging)
	if(!assign_goal(new /datum/bot_goal/fill_ore_box(box, park)))
		mining_box_rest_until = world.time + BOT_ORE_BOX_REST
		return FALSE
	return TRUE

/// Heading home from Lavaland with ore in its box, it pulls the box aboard first once the shuttle's in. Not when it's hurt or short of air,
/// and not from too far off. TRUE if it's gone to.
/datum/bot_brain/proc/try_bring_ore_box_home(why)
	var/static/list/box_reasons = list("a full ore box", "been down there long enough", "the shift is ending", "a boss's chest to show off")
	if(!(why in box_reasons) || world.time < mining_box_rest_until)
		return FALSE
	var/obj/structure/ore_box/box = my_ore_box()
	if(!box || box.z != owner.z || bot_ore_count(box) < BOT_ORE_BOX_WORTH || bot_aboard_mining_shuttle(box))
		return FALSE
	if(!bot_mining_shuttle_at("mining_away"))
		return FALSE
	var/turf/aboard = bot_shuttle_parking(box)
	if(!aboard || !ore_box_in_haul_reach(box, aboard, why == "the shift is ending"))
		return FALSE
	if(!assign_goal(new /datum/bot_goal/haul_ore_box(box, aboard)))
		mining_box_rest_until = world.time + BOT_ORE_BOX_REST
		return FALSE
	bot_log(src, "taking [box] up with me, [bot_ore_count(box)] ore in it")
	return TRUE

/// The box near enough the shuttle to pull aboard, and the miner near enough the box to go back for it. Only the miner's distance from the
/// box was counted. Kit Brannigan dug its way 60 tiles off from a box with 185 ore in it, went up with 4 in the satchel, and the box sat out
/// in the wastes for the rest of the shift (Bot Shift night4 run4). With the shift ending there's no time for a long walk back.
/datum/bot_brain/proc/ore_box_in_haul_reach(obj/structure/ore_box/box, turf/aboard, hurry = FALSE)
	return get_dist(box, aboard) <= BOT_ORE_BOX_HAUL && get_dist(owner, box) <= BOT_ORE_BOX_HAUL * (hurry ? 1 : 2)

/// Up at the station, it takes its box to the redemption machine's input and pulls it off again once the machine has emptied it. TRUE if
/// it's gone to.
/datum/bot_brain/proc/try_deliver_ore_box()
	var/obj/structure/ore_box/box = my_ore_box()
	if(!box || box.z != owner.z || world.time < mining_box_rest_until)
		return FALSE
	var/obj/machinery/mineral/ore_redemption/machine = find_orm()
	var/turf/input = machine && get_step(machine, machine.input_dir)
	if(!input)
		return FALSE
	if(!bot_ore_count(box))
		if(box.loc != input)
			let_go_of_ore_box()
			return FALSE
	else if(box.loc != input)
		for(var/atom/movable/AM in input)
			if(AM.density && !ismob(AM))
				// An empty box somebody left there gets pulled off first.
				var/turf/aside = bot_ore_box_left(AM, input) && bot_ore_box_spot(input, input)
				if(aside && assign_goal(new /datum/bot_goal/haul_ore_box(AM, aside)))
					bot_log(src, "[AM] left on [machine]'s input - pulling it off")
					return TRUE
				mining_box_rest_until = world.time + 1 MINUTES //the Ripley's box, which comes off again in a moment
				return FALSE
	if(!assign_goal(new /datum/bot_goal/haul_ore_box(box, input, machine)))
		mining_box_rest_until = world.time + 1 MINUTES
		return FALSE
	return TRUE

/// An empty box on the machine's input that nobody's about to take off. Not the Ripley's, with its pilot beside it, nor one a miner's still
/// using.
/proc/bot_ore_box_left(obj/structure/ore_box/box, turf/input)
	if(!istype(box) || box.loc != input || box.pulledby || bot_ore_count(box) || bot_ore_box_user(box))
		return FALSE
	for(var/obj/mecha/M in range(1, input))
		if(M.occupant)
			return FALSE
	return TRUE

// ---------------------------------------------------------------------------------------------
// Where a box can be left
// ---------------------------------------------------------------------------------------------

/// Ground a box can be pulled over or left on.
/proc/bot_open_for_box(turf/T)
	return T && !T.density && !bot_turf_is_deadly(T) && !is_blocked_turf(T, TRUE)

/// Somewhere a box isn't in anybody's way. Open ground with three open sides, no door, conveyor or mining machine on it, nothing dense, not
/// aboard the shuttle. Two of the sides lead somewhere. One that's a tile dug into the rock is a pocket the box would shut.
/proc/bot_ore_box_spot_ok(turf/T)
	if(!bot_open_for_box(T) || bot_machine_under_box(T) || bot_aboard_mining_shuttle(T))
		return FALSE
	var/open = 0
	var/roomy = 0
	for(var/direction in GLOB.cardinals)
		var/turf/side = get_step(T, direction)
		if(bot_open_for_box(side))
			open++
			if(bot_box_room_beyond(side, T))
				roomy++
	return open >= 3 && roomy >= 2

/// A door, a conveyor or a mining machine on the tile. Vents and holopads are fine. With those ruled out too there was nowhere in
/// MetaStation's Cargo Office to pull a box off the ore machine to, and a miner left its box on the input (Bot Shift orebox5 run6).
/proc/bot_machine_under_box(turf/T)
	for(var/obj/machinery/M in T)
		if(istype(M, /obj/machinery/door) || istype(M, /obj/machinery/conveyor) || istype(M, /obj/machinery/mineral))
			return TRUE
	return FALSE

/// Whether there's room to get about from T without going over `past`, more than a pocket the size of a few tiles. `also` counts as
/// open, a tile about to be cleared.
/proc/bot_box_room_beyond(turf/T, turf/past, turf/also)
	var/list/seen = list()
	seen[T] = TRUE
	var/list/queue = list(T)
	var/i = 1
	while(i <= length(queue) && length(queue) < 6)
		var/turf/here = queue[i]
		i++
		for(var/direction in GLOB.cardinals)
			var/turf/next = get_step(here, direction)
			if(!next || next == past || seen[next] || (next != also && !bot_open_for_box(next)))
				continue
			seen[next] = TRUE
			queue += next
	return length(queue) >= 6

/// On T or the next tile over from it, not counting diagonals.
/proc/bot_box_beside(turf/A, turf/T)
	return A == T || (get_dist(A, T) == 1 && (get_dir(A, T) in GLOB.cardinals))

/// The nearest place to leave a box by T, up to five steps out over open ground. Never `avoid` itself, and beside it only when there's
/// nowhere else. Null if there's nowhere.
/proc/bot_ore_box_spot(turf/T, turf/avoid)
	if(!T)
		return null
	// MetaStation's ore machine has two open sides. A miner pulled its box off onto one, the Ripley parked on the other and the next miner
	// couldn't get its satchel in (Bot Shift night7 run12, Devon Whitfield).
	var/turf/beside_avoid
	var/list/seen = list()
	seen[T] = TRUE
	var/list/queue = list(T)
	var/list/depth = list(0)
	var/i = 1
	while(i <= length(queue))
		var/turf/here = queue[i]
		var/steps = depth[i]
		i++
		if(here != avoid && bot_ore_box_spot_ok(here))
			if(!avoid || !bot_box_beside(here, avoid))
				return here
			beside_avoid ||= here
		if(steps >= 5)
			continue
		for(var/direction in GLOB.cardinals)
			var/turf/next = get_step(here, direction)
			if(!next || seen[next] || (!bot_open_for_box(next) && next != avoid))
				continue
			seen[next] = TRUE
			queue += next
			depth += steps + 1
	return beside_avoid

/// Back in a pocket or on the belt after use. It only picks ore up where it's worn.
/datum/bot_brain/proc/pocket_ore_satchel(obj/item/storage/bag/ore/bag)
	var/mob/living/carbon/human/H = owner
	if(QDELETED(bag) || !(bag in H.held_items))
		return
	if(!H.equip_to_slot_if_possible(bag, ITEM_SLOT_RPOCKET, FALSE, TRUE, TRUE) && !H.equip_to_slot_if_possible(bag, ITEM_SLOT_LPOCKET, FALSE, TRUE, TRUE))
		H.equip_to_slot_if_possible(bag, ITEM_SLOT_BELT, FALSE, TRUE, TRUE)

// ---------------------------------------------------------------------------------------------
// Filling it
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/fill_ore_box
	lawful = TRUE
	doing = "putting its ore in the ore box"
	var/obj/structure/ore_box/box
	/// Where the box gets left afterwards, nearer the digging. Null leaves it where it is.
	var/turf/park
	/// The satchel's gone in. A pull that fails after that is no reason to stop using boxes.
	var/filled = FALSE

/datum/bot_goal/fill_ore_box/New(obj/structure/ore_box/B, turf/where)
	. = ..()
	box = B
	park = where
	target = B

/datum/bot_goal/fill_ore_box/resolve_target(datum/bot_brain/bot)
	target = bot.ore_box_usable(box) ? box : null

/datum/bot_goal/fill_ore_box/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/mining/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/satchel_into_box(box))
	if(park)
		var/datum/bot_step/move_to/over = new
		over.step_target = park
		S.steps += list(new /datum/bot_step/grab_ore_box(box), over, new /datum/bot_step/paced/park_ore_box(box, park))
	return list(S)

/datum/bot_goal/fill_ore_box/on_success(datum/bot_brain/bot)
	bot.continue_mining_round()

/datum/bot_goal/fill_ore_box/on_give_up(datum/bot_brain/bot)
	if(bot.owner.pulling == box)
		bot.owner.stop_pulling()
	if(filled)
		bot_log(bot, "left [box] where it got to")
		bot.continue_mining_round()
		return
	bot.mining_box_rest_until = world.time + BOT_ORE_BOX_REST
	bot_log(bot, "couldn't get my ore into [box], back to taking the satchel up")

/// The satchel out and clicked on the box, which takes every bit of ore in it, then back where it's worn.
/datum/bot_step/satchel_into_box
	var/obj/structure/ore_box/box

/datum/bot_step/satchel_into_box/New(obj/structure/ore_box/B)
	. = ..()
	box = B

/datum/bot_step/satchel_into_box/execute(datum/bot_brain/bot)
	var/obj/item/storage/bag/ore/bag = bot.ore_satchel()
	if(!bag || QDELETED(box) || !bot.owner.Adjacent(box))
		return GOAL_STEP_FAIL
	var/load = bot.ore_in_satchel()
	if(!bot.use_item_on(bag, box))
		bot.pocket_ore_satchel(bag)
		return GOAL_STEP_FAIL
	var/moved = load - bot.ore_in_satchel()
	bot.pocket_ore_satchel(bag)
	if(moved <= 0)
		return GOAL_STEP_FAIL
	bot.ores_boxed += moved
	bot.let_go_of_ore_box() //a different box from last time
	bot.mining_ore_box = WEAKREF(box)
	GLOB.bot_ore_box_users[REF(box)] = WEAKREF(bot)
	var/datum/bot_goal/fill_ore_box/G = bot.current_goal
	if(istype(G))
		G.filled = TRUE
	bot_tally("satchels emptied into an ore box")
	bot_log(bot, "put [moved] ore in [box] ([bot_ore_count(box)] in it now)")
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Pulling it about
// ---------------------------------------------------------------------------------------------

/// The box pulled to a spot and left on it. With a machine, the spot's the machine's input. It waits for the machine to empty the box,
/// then pulls it off again.
/datum/bot_goal/haul_ore_box
	lawful = TRUE
	doing = "pulling an ore box"
	var/obj/structure/ore_box/box
	var/turf/spot
	var/obj/machinery/mineral/ore_redemption/machine

/datum/bot_goal/haul_ore_box/New(obj/structure/ore_box/B, turf/T, obj/machinery/mineral/ore_redemption/M)
	. = ..()
	box = B
	spot = T
	machine = M
	target = B
	if(machine)
		doing = "taking its ore box to the redemption machine"
	else if(bot_aboard_mining_shuttle(T))
		doing = "pulling its ore box aboard the shuttle"

/datum/bot_goal/haul_ore_box/resolve_target(datum/bot_brain/bot)
	target = (!QDELETED(box) && isturf(box.loc) && (!box.pulledby || box.pulledby == bot.owner)) ? box : null

/datum/bot_goal/haul_ore_box/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/mining/S = new
	S.steps = list()
	if(box.loc != spot)
		var/datum/bot_step/move_to/over = new
		over.step_target = spot
		S.steps += list(new /datum/bot_step/move_to(), new /datum/bot_step/grab_ore_box(box), over, new /datum/bot_step/paced/park_ore_box(box, spot))
	if(machine)
		var/load = bot_ore_count(box)
		if(load) //counted now, as the machine can empty it the moment it's on the input
			S.steps += new /datum/bot_step/paced/ore_box_emptied(box, machine, load)
		// Where it goes off the input is picked once the box is on it. Picked before, the tile the box was still on didn't count as free.
		// A miner found nowhere and left its box on the input (Bot Shift orebox5 run6, Jo Sandoval), and the Ripley pressed against it for
		// three minutes.
		var/datum/bot_step/move_to/off = new
		var/datum/bot_step/paced/park_ore_box/park = new(box, null)
		S.steps += list(new /datum/bot_step/move_to(), new /datum/bot_step/grab_ore_box(box), new /datum/bot_step/ore_box_aside(spot, off, park), off, park)
	return list(S)

/datum/bot_goal/haul_ore_box/on_success(datum/bot_brain/bot)
	if(machine)
		bot.let_go_of_ore_box()
	bot.continue_mining_round()

/datum/bot_goal/haul_ore_box/on_give_up(datum/bot_brain/bot)
	if(bot.owner.pulling == box)
		bot.owner.stop_pulling()
	bot.mining_box_rest_until = world.time + (machine ? 1 MINUTES : BOT_ORE_BOX_REST)
	bot_log(bot, "couldn't get [box] to [bot_coord(spot)]")

/datum/bot_step/grab_ore_box
	var/obj/structure/ore_box/box

/datum/bot_step/grab_ore_box/New(obj/structure/ore_box/B)
	. = ..()
	box = B

/datum/bot_step/grab_ore_box/execute(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(box) || !isturf(box.loc))
		return GOAL_STEP_FAIL
	if(H.pulling == box)
		return GOAL_STEP_SUCCESS
	if(!H.Adjacent(box))
		return GOAL_STEP_FAIL
	bot.human_pause(box)
	if(QDELETED(box) || !H.Adjacent(box))
		return GOAL_STEP_FAIL
	H.face_atom(box)
	bot.telemetry_event("pull", list("target" = "[box]"))
	H.start_pulling(box)
	return H.pulling == box ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Picks the spot off the machine's input for the two steps after it.
/datum/bot_step/ore_box_aside
	var/turf/input
	var/datum/bot_step/move_to/off
	var/datum/bot_step/paced/park_ore_box/park

/datum/bot_step/ore_box_aside/New(turf/T, datum/bot_step/move_to/M, datum/bot_step/paced/park_ore_box/P)
	. = ..()
	input = T
	off = M
	park = P

/datum/bot_step/ore_box_aside/execute(datum/bot_brain/bot)
	var/turf/aside = bot_ore_box_spot(input, input)
	if(!aside)
		bot_log(bot, "nowhere to pull [park.box] off [bot_coord(input)] to")
		return GOAL_STEP_FAIL
	off.step_target = aside
	park.spot = aside
	return GOAL_STEP_SUCCESS

/// Onto the spot. A pull leaves the box a tile behind. The last move is the box's own (Move_Pulled(), as a player drags what they're
/// pulling), and the bot steps off the spot first if it's stood on it.
/datum/bot_step/paced/park_ore_box
	max_clicks = 20
	var/obj/structure/ore_box/box
	var/turf/spot

/datum/bot_step/paced/park_ore_box/New(obj/structure/ore_box/B, turf/T)
	. = ..()
	box = B
	spot = T

/datum/bot_step/paced/park_ore_box/do_click(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(box) || !spot || !isturf(box.loc))
		return FALSE
	if(box.loc == spot)
		if(H.pulling == box)
			H.stop_pulling()
		return FALSE
	if(H.pulling != box)
		if(!H.Adjacent(box))
			return FALSE
		H.face_atom(box)
		H.start_pulling(box)
		clicks++
		wait_for = 4
		return H.pulling == box
	if(get_turf(H) == spot)
		// Off to a side it can get on from without going back over the spot. A miner stepped off into the dead end it had just dug, pulled
		// the box on to the spot behind it and shut itself in (Bot Shift orebox2 run8, Jo Sandoval).
		for(var/direction in GLOB.cardinals)
			var/turf/next = get_step(H, direction)
			if(next != box.loc && bot_open_for_box(next) && bot_box_room_beyond(next, spot, box.loc))
				H.Move(next, direction)
				clicks++
				wait_for = 4
				return TRUE
		return FALSE
	if(box.Adjacent(spot))
		H.Move_Pulled(spot)
		clicks++
		wait_for = 4
		return TRUE
	return FALSE

/datum/bot_step/paced/park_ore_box/finish(datum/bot_brain/bot)
	if(bot.owner.pulling == box)
		bot.owner.stop_pulling()
	if(!QDELETED(box) && box.loc == spot)
		return GOAL_STEP_SUCCESS
	bot_log(bot, "couldn't get [box] onto [bot_coord(spot)]")
	return GOAL_STEP_FAIL

/// Stood by while the redemption machine takes the ore out of the box on its input. It does that every machine tick.
/datum/bot_step/paced/ore_box_emptied
	max_clicks = 15
	var/obj/structure/ore_box/box
	var/obj/machinery/mineral/ore_redemption/machine
	var/load = 0

/datum/bot_step/paced/ore_box_emptied/New(obj/structure/ore_box/B, obj/machinery/mineral/ore_redemption/M, ore)
	. = ..()
	box = B
	machine = M
	load = ore

/datum/bot_step/paced/ore_box_emptied/do_click(datum/bot_brain/bot)
	if(QDELETED(box) || QDELETED(machine) || !bot_ore_count(box))
		return FALSE
	clicks++
	wait_for = 2 SECONDS
	return TRUE

/datum/bot_step/paced/ore_box_emptied/finish(datum/bot_brain/bot)
	var/delivered = QDELETED(box) ? 0 : load - bot_ore_count(box)
	if(delivered <= 0)
		bot_log(bot, "[machine] didn't take the ore out of [box]")
		return GOAL_STEP_FAIL
	bot.ores_delivered += delivered
	bot_tally("ore boxes brought up")
	bot_log(bot, "[delivered] ore from [box] went through [machine]")
	if(delivered >= 50 && !bot.gym_scripted && prob(50))
		bot.say_after_typing(";[pick("Box of ore in the machine, [delivered] of it.", "Just put a box of ore through the machine. [delivered] ore.", "[delivered] ore in the redemption machine, brought up in a box.")]")
	return GOAL_STEP_SUCCESS

#undef BOT_ORE_BOX_FETCH
#undef BOT_ORE_BOX_NEAR
#undef BOT_ORE_BOX_LOAD
#undef BOT_ORE_BOX_WORTH
#undef BOT_ORE_BOX_HAUL
#undef BOT_ORE_BOX_REST
