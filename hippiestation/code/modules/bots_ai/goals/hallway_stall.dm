// The Assistant's stall (2026-12-20).
//
// Crew ask the radio for things all shift: a flash, a first-aid kit, insulated gloves. An Assistant with nothing on and an eye for money hears
// that, gets hold of a few of them, puts a rack up in the main hallway and sells them back at a markup. It's in it for itself.
//
// Everything's out in the open. The goods lie on the rack, the money's a holochip off the buyer's card, and the Assistant has to stand there.
// Anybody can buy (drop the money on the rack and take the thing), and anybody can just take it, which gets them shouted at. Somebody bringing
// the rack down or walking off with the takings is a bad day's trading.
//
// Entry points: the hallway_stall duty, bot_heard_asked_for() from the asks on the radio (bot_knowledge.dm), and pays_at_stall() from
// try_pickup_target() (bot_items.dm).

/// What sells, and for how much. No wrenches: one put down on a rack takes the rack apart.
GLOBAL_LIST_INIT(bot_stall_prices, list(
	/obj/item/clothing/gloves/color/yellow = 75,
	/obj/item/storage/firstaid = 50,
	/obj/item/assembly/flash/handheld = 40,
	/obj/item/storage/belt/utility = 40,
	/obj/item/restraints/handcuffs = 30,
	/obj/item/multitool = 30,
	/obj/item/weldingtool = 25,
	/obj/item/extinguisher = 20,
	/obj/item/flashlight = 20,
	/obj/item/clothing/mask/gas = 20,
	/obj/item/crowbar = 15,
	/obj/item/screwdriver = 15,
	/obj/item/wirecutters = 15))

/// Things on sale: item -> the stall it's on.
GLOBAL_LIST_EMPTY(bot_stall_goods)
/// The stall that's open or being put together, if there is one. One a station at a time.
GLOBAL_LIST_EMPTY(bot_stalls)

/// How long it bears in mind what somebody asked for.
#define BOT_STALL_ASKS_FOR (25 MINUTES)
/// How many different things it puts out.
#define BOT_STALL_STOCK 4
/// How long it's open, and the rest before it'll do it again.
#define BOT_STALL_OPEN_FOR (7 MINUTES)
#define BOT_STALL_REST (15 MINUTES)
/// Between one shout on the radio about it and the next.
#define BOT_STALL_PITCH_GAP (3 MINUTES)
/// How long somebody who's picked a thing up has to put the money down.
#define BOT_STALL_PAY_WAIT (25 SECONDS)

/datum/bot_stall
	var/datum/bot_brain/keeper
	var/turf/site
	var/obj/structure/rack/rack
	/// What's on sale: item -> price.
	var/list/goods = list()
	/// What's still to be got hold of, as types, and who asked for them: type -> weakref of who, or TRUE.
	var/list/to_get = list()
	/// Somebody who's got a thing and hasn't paid: item -> list(weakref of them, until when they've got, price, when to look first).
	var/list/owed = list()
	/// People it's told the prices to.
	var/list/told = list()
	var/open = FALSE
	var/open_until = 0
	var/next_pitch = 0
	var/next_patter = 0
	var/next_try = 0
	var/give_ups = 0
	var/takings = 0
	var/sold = 0
	var/stolen = 0

/// Nothing's for sale any more, and nothing here holds on to the rack or the goods.
/datum/bot_stall/proc/close()
	open = FALSE
	for(var/obj/item/I as anything in GLOB.bot_stall_goods)
		if(GLOB.bot_stall_goods[I] == src)
			GLOB.bot_stall_goods -= I
	GLOB.bot_stalls -= src
	if(keeper?.stall == src)
		keeper.stall = null
	keeper = null
	rack = null
	goods.Cut()
	owed.Cut()

/datum/bot_brain
	/// Things it's heard people ask for: type -> list(weakref of who, when).
	var/list/heard_asked_for
	/// Its stall, while it has one.
	var/datum/bot_stall/stall
	var/next_stall = 0
	/// The stall it's heard shouted about on the radio, and whether it's had its look round.
	var/datum/bot_stall/stall_heard_of
	var/stall_visited = FALSE

/// What it would fetch on a stall, or 0 if it's nothing anybody buys.
/proc/bot_stall_price(path)
	for(var/kind in GLOB.bot_stall_prices)
		if(ispath(path, kind))
			return GLOB.bot_stall_prices[kind]
	return 0

/// Somebody asked the radio for one of these. The Assistants who heard it remember.
/datum/bot_brain/proc/bot_heard_asked_for(mob/living/who, item_type)
	if(work_role() != "Assistant" || who == owner || !bot_stall_price(item_type))
		return
	LAZYSET(heard_asked_for, item_type, list(WEAKREF(who), world.time, 0))

/// The same, for a bot's own question on the radio, which goes out to everybody at once (ask_where(), bot_knowledge.dm).
/datum/bot_brain/proc/tell_sellers_i_want(item_type)
	if(stall)
		return //it's only after one to sell
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B != src && !QDELETED(B.owner) && B.owner.stat == CONSCIOUS && B.owner.z == owner.z && B.gym_run == gym_run && B.has_headset())
			B.bot_heard_asked_for(owner, item_type)

// ---------------------------------------------------------------------------------------------
// Going into business
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/hallway_stall
	name = "selling things in the hallway"
	tier = BOT_DUTY_WORK
	jobs = list("Assistant")
	interval_min = 400
	interval_max = 900
	priority = 2

/datum/bot_duty/hallway_stall/try_start(datum/bot_brain/bot)
	if(bot.owner.incapacitated() || bot.owner.health < 70 || bot_shuttle_boarding() || bot.gone_loud() || bot.station_in_trouble())
		return FALSE
	if(bot.stall)
		return world.time >= bot.stall.next_try && bot.assign_goal(new /datum/bot_goal/hallway_stall(bot.stall))
	if(world.time < bot.next_stall || bot.sociability < 0.3)
		return FALSE
	for(var/datum/bot_stall/other as anything in GLOB.bot_stalls)
		if(QDELETED(other.keeper?.owner) || other.keeper.owner.stat == DEAD || other.keeper.stall != other)
			other.close()
		else if(other.keeper.gym_run == bot.gym_run)
			return FALSE //somebody's beaten it to it
	var/list/wanted = list()
	for(var/path in bot.heard_asked_for)
		var/list/ask = bot.heard_asked_for[path]
		if(world.time > ask[2] + BOT_STALL_ASKS_FOR)
			bot.heard_asked_for -= path
		else if(world.time < ask[3] || length(wanted) >= BOT_STALL_STOCK)
			continue
		else if(bot.knows_where_there_is(path))
			wanted[path] = ask[1]
		else
			ask[3] = world.time + 4 MINUTES //can't get at one. It may come across another by then
	if(!length(wanted))
		return FALSE //nobody's after anything it could lay its hands on
	var/turf/site = bot.stall_site()
	if(!site)
		return FALSE
	var/datum/bot_stall/S = new
	S.keeper = bot
	S.site = site
	S.to_get = wanted.Copy(1, min(length(wanted), BOT_STALL_STOCK) + 1)
	var/list/rest = GLOB.bot_stall_prices.Copy()
	var/looks = 0
	while(length(S.to_get) < BOT_STALL_STOCK && length(rest) && looks < 6)
		var/path = pick(rest)
		rest -= path
		if(S.to_get[path])
			continue
		var/reachable = bot.knows_where_there_is(path)
		if(reachable)
			S.to_get[path] = TRUE
		if(!isnull(reachable))
			looks++
	if(!bot.assign_goal(new /datum/bot_goal/hallway_stall(S)))
		bot.next_stall = world.time + 3 MINUTES
		return FALSE
	bot.stall = S
	GLOB.bot_stalls += S
	var/atom/first = wanted[1]
	bot_log(bot, "STALL: people keep asking for [initial(first.name)] - going to sell some in [get_area_name(site, TRUE)]")
	bot_tally("stall: started")
	bot.telemetry_event("stall_start", list("wanted" = "[first]", "where" = get_area_name(site, TRUE)))
	return TRUE

/// Whether it knows of one of these that it could walk up to: lying about, in a locker it's seen in, or in a machine. Tries the nearest
/// four, and null if it knows of none. Going by what it knew of alone, 11 of the 13 stalls in two Bot Shifts were called off for a first-aid kit behind Medbay's glass.
/datum/bot_brain/proc/knows_where_there_is(path)
	var/datum/bot_goal/acquire_item_type/look = new
	look.item_type = path
	var/obj/item/card/id/card = route_card()
	var/list/found = list()
	for(var/obj/item/I as anything in bot_instances_of(path))
		if(!QDELETED(I) && isturf(I.loc) && !I.anchored && I.z == owner.z && knows_of(I) && (!gym_run || get_area(I) == get_area(owner)))
			found[I] = get_dist(owner, I) + look.foreign_room_penalty(card, I)
	for(var/obj/structure/closet/C as anything in bot_instances_of(/obj/structure/closet))
		if(!QDELETED(C) && isturf(C.loc) && C.z == owner.z && !(C.secure && C.locked && !C.allowed(owner)) && look.known_inside(src, C) && (!gym_run || get_area(C) == get_area(owner)))
			found[C] = get_dist(owner, C) + look.foreign_room_penalty(card, C)
	var/list/vendors = vendors_selling(path)
	for(var/obj/machinery/vending/V as anything in vendors)
		found[V] = vendors[V] + look.foreign_room_penalty(card, V)
	if(!length(found))
		return null
	sortTim(found, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	for(var/i in 1 to min(4, length(found)))
		if(can_walk_lawfully_to(found[i]))
			return TRUE
	return FALSE

/// Where to put it: against a wall in the main hallways, the nearest there is to the middle of the station that it can walk to.
/datum/bot_brain/proc/stall_site()
	var/list/spots = list()
	if(gym_run)
		for(var/turf/open/floor/T in range(30, owner))
			if(hall_spot_ok(T))
				spots[T] = get_dist(T, owner)
	else
		for(var/area_type in list(/area/hallway/primary/central, /area/hallway/primary/fore, /area/hallway/primary/port, /area/hallway/primary/starboard, /area/hallway/primary/aft))
			var/area/A = GLOB.areas_by_type[area_type]
			for(var/turf/open/floor/T in A)
				if(T.z == owner.z && hall_spot_ok(T))
					spots[T] = get_dist(T, owner) + rand(0, 15)
			if(length(spots))
				break
	sortTim(spots, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	var/tries = 0
	for(var/turf/T as anything in spots)
		if(++tries > 4)
			return null
		if(gym_run || can_walk_lawfully_to(T))
			return T
	return null

/datum/bot_goal/hallway_stall
	lawful = TRUE
	doing = "running a stall in the hallway"
	var/datum/bot_stall/stall
	/// What it's after now, the ones it had on it before it went, and how many times it's been.
	var/getting
	var/list/had
	var/trips = 0

/datum/bot_goal/hallway_stall/New(datum/bot_stall/S)
	. = ..()
	stall = S
	target = S.site

/datum/bot_goal/hallway_stall/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/hallway_stall/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	switch(step.stage)
		if("start")
			if(stall.open && !QDELETED(stall.rack)) //called away and back
				step.stage = "back"
				return step.again(bot, 1)
			check_stock(bot)
			step.stage = "stock"
			return step.again(bot, 1)
		if("stock")
			return get_stock(bot, step)
		if("rack")
			if(bot.find_carried_tool(/obj/item/rack_parts))
				step.stage = "walk"
				step.tries = 0
				return step.again(bot, 1)
			if(bot.carried_stack(/obj/item/stack/sheet/metal, 1) && bot.make_from_stack(/obj/item/stack/sheet/metal, /obj/item/rack_parts)) //goals/crafting.dm
				return step.again(bot, 3)
			if(++trips > 3)
				bot_log(bot, "STALL: no metal for a rack")
				return GOAL_STEP_FAIL
			var/datum/bot_goal/acquire_item_type/get = new
			get.item_type = /obj/item/stack/sheet/metal
			get.lawful = TRUE
			get.lawful_tries = 16
			get.doing = "getting some metal for a rack"
			return bot.suspend_goal_for(get) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
		if("walk")
			if(is_blocked_turf(stall.site, TRUE))
				var/turf/other = bot.stall_site()
				if(!other)
					return GOAL_STEP_FAIL
				stall.site = other
				target = other
			if(get_dist(H, stall.site) > 1)
				return step.go_to(bot, stall.site)
			check_stock(bot)
			if(!length(stall.goods))
				bot_log(bot, "STALL: the stock's all gone")
				return GOAL_STEP_FAIL
			step.stage = "build"
			step.tries = 0
			return step.again(bot, 2)
		if("build")
			stall.rack = locate() in stall.site
			if(stall.rack)
				step.stage = "lay"
				step.tries = 0
				return step.again(bot, 3)
			if(++step.tries > 6)
				return GOAL_STEP_FAIL
			if(get_turf(H) != stall.site)
				H.Move(stall.site, get_dir(H, stall.site))
				return step.again(bot, 4)
			var/obj/item/rack_parts/P = bot.find_carried_tool(/obj/item/rack_parts)
			if(!P || !bot.ready_in_hand(P, TRUE))
				return GOAL_STEP_FAIL
			P.attack_self(H) //five seconds
			return step.again(bot, 3)
		if("lay")
			if(get_turf(H) == stall.site)
				step_off(bot)
				return step.again(bot, 4)
			for(var/obj/item/I as anything in stall.goods)
				if(QDELETED(I) || !(I in H.GetAllContents()))
					continue
				if(++step.tries > 20)
					break
				if(bot.ready_in_hand(I, TRUE) && !QDELETED(I) && H.Adjacent(stall.rack))
					H.face_atom(stall.rack)
					bot.use_item_on(I, stall.rack) //down on the rack
				if(get_turf(I) == stall.site && isturf(I.loc))
					GLOB.bot_stall_goods[I] = stall
				return step.again(bot, 4)
			if(!open_up(bot))
				return GOAL_STEP_FAIL
			step.stage = "sell"
			step.tries = 0
			return step.again(bot, 1 SECONDS)
		if("back")
			if(get_dist(H, stall.site) > 1)
				return step.go_to(bot, stall.site)
			step.tries = 0
			step.stage = "sell"
			return step.again(bot, 2)
		if("sell")
			step.actions = 0 //it's open for as long as it's open
			if(QDELETED(stall.rack))
				bot_log(bot, "STALL: the rack's gone")
				bot_tally("stall: rack wrecked")
				if(!bot.gym_scripted)
					bot_say(H, pick("My rack! Who does that?", "Oh come on, that was my whole business."))
				step.stage = "pack"
				return step.again(bot, 1 SECONDS)
			var/obj/item/money = stall.money_about()
			if(money)
				if(!H.Adjacent(money))
					return step.go_to(bot, money)
				// go_to() gives up after six walks, and a busy stall has more than six lots of money to fetch. Two keepers walked off with
				// stock still on the rack (Bot Shift cp9 run3 and run4).
				if(take_money(bot, money))
					step.tries = 0
				return step.again(bot, 1 SECONDS)
			if(!H.Adjacent(stall.rack))
				step.stage = "back"
				return step.again(bot, 1)
			step.tries = 0
			if(mind_the_stall(bot))
				return step.again(bot, 1 SECONDS)
			if(world.time >= stall.open_until || !length(stall.goods) && !length(stall.owed))
				step.stage = "pack"
			return step.again(bot, 2 SECONDS)
		if("pack")
			for(var/obj/item/I as anything in stall.goods)
				if(QDELETED(I) || get_turf(I) != stall.site || ++step.tries > 10)
					stall.goods -= I
					GLOB.bot_stall_goods -= I
					continue
				GLOB.bot_stall_goods -= I
				stall.goods -= I
				bot.try_pickup_target(I, TRUE)
				return step.again(bot, 5)
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// One thing to sell after another: out of its bag if it's got a spare, and otherwise found or bought somewhere. What can't be had is left off.
/datum/bot_goal/hallway_stall/proc/get_stock(datum/bot_brain/bot, datum/bot_step/staged/step)
	if(getting)
		var/obj/item/got = new_one(bot, getting)
		if(got && (got in bot.owner.held_items))
			bot.bag_part(got, stock_types()) //goals/walk_in_clinic.dm
		if(got)
			var/datum/weakref/who = stall.to_get[getting]
			stall.goods[got] = bot_stall_price(got.type)
			bot_log(bot, "STALL: got [got] to sell[istype(who) ? " ([who.resolve()] was after one)" : ""]")
		else if(++trips < 2)
			return fetch_one(bot, step)
		if(!got)
			stall.to_get -= getting
		getting = null
		return step.again(bot, 3)
	for(var/path in stall.to_get)
		var/have = FALSE
		for(var/obj/item/I as anything in stall.goods)
			have = have || istype(I, path)
		if(have)
			continue
		if(!length(stall.goods) && !istype(stall.to_get[path], /datum/weakref))
			bot_log(bot, "STALL: couldn't get any of what they're asking for")
			return GOAL_STEP_FAIL
		getting = path
		trips = 0
		had = ones_on_it(bot, path)
		// Two of a thing in the bag: one of them's for sale
		if(length(had) > 1 && unlisted(bot, path))
			had -= unlisted(bot, path)
			return step.again(bot, 2)
		return fetch_one(bot, step)
	trips = 0
	for(var/path in bot.heard_asked_for) //something it came by on the way round after all
		var/obj/item/spare = unlisted(bot, path)
		if(spare)
			stall.goods[spare] = bot_stall_price(spare.type)
	if(length(stall.goods) < 2)
		bot_log(bot, "STALL: hardly anything to sell")
		return GOAL_STEP_FAIL
	step.stage = "rack"
	return step.again(bot, 3)

/// What it's selling, the way bag_part() wants it.
/datum/bot_goal/hallway_stall/proc/stock_types()
	. = list(list(/obj/item/rack_parts))
	for(var/path in stall.to_get)
		. += list(list(path))

/datum/bot_goal/hallway_stall/proc/fetch_one(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/obj/item/what = getting
	var/datum/bot_goal/acquire_item_type/get = new
	get.item_type = getting
	get.lawful = TRUE
	get.doing = "getting [initial(what.name)] to sell"
	if(bot.suspend_goal_for(get))
		return GOAL_STEP_PENDING
	trips = 2
	return step.again(bot, 3)

/datum/bot_goal/hallway_stall/proc/ones_on_it(datum/bot_brain/bot, path)
	. = list()
	for(var/obj/item/I in bot.owner.GetAllContents())
		if(istype(I, path) && !stall.goods[I])
			. += I

/// The one it's come back with. A gas mask goes straight on its face and a flashlight on its belt when they're picked up, and those are for
/// sale as much as what went in the bag.
/datum/bot_goal/hallway_stall/proc/new_one(datum/bot_brain/bot, path)
	for(var/obj/item/I as anything in ones_on_it(bot, path))
		if(!(I in had))
			return I

/// One of these on it that isn't put by to sell already, a loose one before one that's in something.
/datum/bot_goal/hallway_stall/proc/unlisted(datum/bot_brain/bot, path)
	for(var/obj/item/I in bot.owner.GetAllContents())
		if(istype(I, path) && !stall.goods[I] && !(I in bot.owner.get_equipped_items()) && bot.is_carried(I))
			. = I

/datum/bot_goal/hallway_stall/proc/step_off(datum/bot_brain/bot)
	for(var/turf/open/T in orange(1, stall.site))
		if(!is_blocked_turf(T) && bot.owner.Adjacent(T))
			bot.owner.Move(T, get_dir(bot.owner, T))
			return

// ---------------------------------------------------------------------------------------------
// Selling
// ---------------------------------------------------------------------------------------------

/// Money on the rack, or dropped beside it.
/datum/bot_stall/proc/money_about()
	for(var/turf/T in range(1, site))
		. = locate(/obj/item/holochip) in T
		. = . || locate(/obj/item/stack/spacecash) in T
		if(.)
			return

/datum/bot_stall/proc/price_list()
	var/list/bits = list()
	for(var/obj/item/I as anything in goods)
		if(!QDELETED(I))
			bits += "[I.name] [goods[I]]"
	return english_list(bits)

/// Strikes off what it hasn't got on it any more. Security went through Sam Delacroix's pockets on the way to the stall, and it opened with
/// an empty rack (Bot Shift cp4 run1).
/datum/bot_goal/hallway_stall/proc/check_stock(datum/bot_brain/bot)
	var/list/carried = bot.owner.GetAllContents()
	for(var/obj/item/I as anything in stall.goods)
		if(QDELETED(I) || !(I in carried))
			stall.goods -= I

/// Open for business, if any of it made it on to the rack.
/datum/bot_goal/hallway_stall/proc/open_up(datum/bot_brain/bot)
	for(var/obj/item/I as anything in stall.goods)
		if(QDELETED(I) || get_turf(I) != stall.site || !isturf(I.loc))
			stall.goods -= I
	if(!length(stall.goods))
		return FALSE
	stall.open = TRUE
	stall.open_until = world.time + BOT_STALL_OPEN_FOR
	bot_log(bot, "STALL: open in [get_area_name(stall.site, TRUE)] at [bot_coord(stall.site)] - [stall.price_list()]")
	bot_tally("stall: opened")
	bot.telemetry_event("stall_open", list("goods" = stall.price_list(), "where" = get_area_name(stall.site, TRUE)))
	return TRUE

/// Shouts about it on the radio. Whoever hears knows what there is and where, and whoever asked for one is told it's there.
/datum/bot_goal/hallway_stall/proc/pitch(datum/bot_brain/bot)
	stall.next_pitch = world.time + BOT_STALL_PITCH_GAP
	var/where = get_area_name(stall.site, TRUE)
	var/line = pick("Stall's open in [where]. [capitalize(stall.price_list())] credits. Get it while it's there.", "Selling [stall.price_list()] credits, [where]. No refunds.", "Come to [where] for all your assistant needs. [capitalize(stall.price_list())].")
	var/said_at = world.time
	bot_say(bot.owner, ";[line]")
	if(bot.gym_run)
		stall.pitch_heard()
	else
		bot_radio_then(bot.owner, said_at, CALLBACK(stall, TYPE_PROC_REF(/datum/bot_stall, pitch_heard))) //bot_radio.dm

/datum/bot_stall/proc/pitch_heard()
	if(!open || QDELETED(keeper?.owner))
		return
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == keeper || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != site.z || B.gym_run != keeper.gym_run || !B.has_headset() || B.gone_loud())
			continue
		B.next_stall = max(B.next_stall, world.time + BOT_STALL_REST) //somebody's just done it
		if(B.stall_heard_of != src)
			B.stall_heard_of = src
			B.stall_visited = FALSE
		for(var/obj/item/I as anything in goods)
			if(QDELETED(I))
				continue
			B.note_seen(I, site)
			for(var/path in to_get)
				var/datum/weakref/W = to_get[path]
				if(istype(W) && istype(I, path) && W.resolve() == B.owner)
					to_get[path] = TRUE
					B.told_where(I, site) //bot_knowledge.dm: off it goes, if it's got nothing on

/// A look over the rack: what's gone, who's got it, whether they've paid, the money in, and a word to whoever's about. TRUE if it did something.
/datum/bot_goal/hallway_stall/proc/mind_the_stall(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	for(var/obj/item/I as anything in stall.goods)
		if(QDELETED(I))
			stall.goods -= I
			GLOB.bot_stall_goods -= I
			continue
		if(get_turf(I) == stall.site && isturf(I.loc))
			continue
		var/price = stall.goods[I]
		stall.goods -= I
		GLOB.bot_stall_goods -= I
		if(I in H.GetAllContents())
			continue //took it back itself
		var/mob/living/who = get(I, /mob/living)
		if(!who || who == H || !(who in view(7, H)))
			robbed(bot, null, I)
			return TRUE
		stall.owed[I] = list(WEAKREF(who), world.time + BOT_STALL_PAY_WAIT, price, 0)
		H.face_atom(who)
		if(!bot.gym_scripted)
			bot_say(H, "That's [price] credits[ishuman(who) ? ", [who.first_name()]" : ""]. Money on the rack.")
		return TRUE
	for(var/obj/item/I as anything in stall.owed)
		var/list/debt = stall.owed[I]
		if(world.time < debt[4])
			continue
		if(QDELETED(I) || get_turf(I) == stall.site) //put back
			stall.owed -= I
			if(!QDELETED(I))
				stall.goods[I] = debt[3]
				GLOB.bot_stall_goods[I] = stall
			continue
		if(world.time > debt[2])
			stall.owed -= I
			GLOB.bot_stall_goods -= I
			var/mob/living/holder = get(I, /mob/living)
			robbed(bot, (holder in view(7, H)) ? holder : null, I)
			return TRUE
	if(world.time >= stall.next_pitch && length(stall.goods))
		pitch(bot)
		return TRUE
	if(world.time >= stall.next_patter)
		stall.next_patter = world.time + rand(25, 60) SECONDS
		patter(bot)
		return TRUE
	return FALSE

/// The chip off the rack and into its card.
/datum/bot_goal/hallway_stall/proc/take_money(datum/bot_brain/bot, obj/item/money)
	var/credits = money.get_item_credit_value()
	var/obj/item/card/id/card = bot.owner.get_idcard(FALSE)
	if(!bot.try_pickup_target(money, TRUE))
		return FALSE
	stall.takings += credits
	if(card?.registered_account && !QDELETED(money))
		bot.hand_beat()
		bot.use_item_on(money, card) //cards_ids.dm insert_money()
	// Whoever's had something longest has paid for it
	var/obj/item/paid = length(stall.owed) ? stall.owed[1] : null
	if(paid)
		var/list/debt = stall.owed[paid]
		var/datum/weakref/W = debt[1]
		stall.owed -= paid
		GLOB.bot_stall_goods -= paid
		stall.sold++
		bot_tally("stall: sold")
		bot_log(bot, "STALL: sold [paid] to [W.resolve()] for [credits]")
	else
		bot_log(bot, "STALL: [credits] credits in")
	if(!bot.gym_scripted)
		bot_say(bot.owner, pick("Pleasure doing business.", "Cheers, come again.", "Ta very much.", "Sold!"))
	return TRUE

/datum/bot_goal/hallway_stall/proc/robbed(datum/bot_brain/bot, mob/living/who, obj/item/I)
	stall.stolen++
	bot_tally("stall: something stolen")
	bot_log(bot, "STALL: [who || "somebody"] took [I] and didn't pay")
	if(bot.gym_scripted)
		return
	if(who)
		bot_say(bot.owner, ";[who.real_name] just robbed my stall! [pick("That's my [I.name]!", "Pay up, [who.first_name()].", "Don't sell them anything.")]")
	else
		bot_say(bot.owner, pick("Where's my [I.name] gone?", "Oi! Who took the [I.name]?"))

/// A word to the passers-by, and the prices to a player who's stopped to look.
/datum/bot_goal/hallway_stall/proc/patter(datum/bot_brain/bot)
	var/mob/living/carbon/human/near
	for(var/mob/living/carbon/human/P in oview(4, bot.owner))
		if(P.stat == CONSCIOUS && (!near || P.client))
			near = P
	if(!near || bot.gym_scripted)
		return
	bot.owner.face_atom(near)
	if(near.client && !stall.told[REF(near)])
		stall.told[REF(near)] = TRUE
		bot_say(bot.owner, "[capitalize(stall.price_list())] credits. Put the money on the rack and it's yours.")
		return
	bot_say(bot.owner, pick("Finest goods on the station!", "Slightly used, barely stolen!", "Everything must go!", "You look like somebody who needs [bot_some(stall_pick_name())].", "Cheaper than Cargo, and I'm awake."))

/datum/bot_goal/hallway_stall/proc/stall_pick_name()
	var/obj/item/I = length(stall.goods) ? pick(stall.goods) : null
	return I ? I.name : "thing"

/datum/bot_goal/hallway_stall/on_success(datum/bot_brain/bot)
	var/rack_stood = !QDELETED(stall.rack)
	stall.close()
	bot.next_stall = world.time + BOT_STALL_REST
	bot_log(bot, "STALL: shut - [stall.sold] sold, [stall.stolen] stolen, [stall.takings] credits")
	bot_tally("stall: shut up shop")
	bot.telemetry_event("stall_shut", list("sold" = stall.sold, "stolen" = stall.stolen, "takings" = stall.takings))
	if(bot.gym_scripted)
		return
	if(stall.takings)
		bot.say_after_typing(";" + pick("Stall's shut. [stall.takings] credits for standing in a hallway, I should do this every shift.", "That's me done, [stall.takings] credits up. Who needs a job."))
	else if(rack_stood && !stall.stolen)
		bot_say(bot.owner, pick("Not one customer. Philistines.", "Nobody on this station knows a bargain."))

/datum/bot_goal/hallway_stall/on_give_up(datum/bot_brain/bot)
	stall.give_ups++
	stall.next_try = world.time + 1 MINUTES
	if(stall.give_ups < 3 && length(stall.goods) >= 2)
		return
	bot_log(bot, "STALL: called it off")
	bot_tally("stall: called off")
	stall.close()
	bot.next_stall = world.time + BOT_STALL_REST

// ---------------------------------------------------------------------------------------------
// Buying
// ---------------------------------------------------------------------------------------------

/// From try_pickup_target() (bot_items.dm): something on a stall is paid for first, if there's anybody minding it. FALSE to leave it there.
/datum/bot_brain/proc/pays_at_stall(obj/item/I, wanted)
	var/datum/bot_stall/S = GLOB.bot_stall_goods[I]
	if(S?.keeper == src)
		return wanted //not its own stock, in passing
	if(!S?.open || get_turf(I) != S.site)
		return TRUE
	var/list/debt = S.owed[I]
	if(debt)
		var/datum/weakref/buyer = debt[1]
		return buyer.resolve() == owner //somebody else has paid for it
	if(!wanted && current_goal?.target != I)
		return FALSE //it's only walking past
	var/mob/living/carbon/human/seller = S.keeper?.owner
	if(QDELETED(seller) || seller.stat != CONSCIOUS || !(seller in view(5, owner)))
		bot_log(src, "STALL: nobody minding it - helping myself to [I]")
		return TRUE
	var/price = S.goods[I]
	if(greytider && prob(60))
		bot_log(src, "STALL: not paying [price] for [I]")
		return TRUE
	var/obj/item/card/id/card = owner.get_idcard(TRUE)
	var/datum/bank_account/account = card?.registered_account
	if(!account || account.account_balance < price || !account.adjust_money(-price))
		bot_log(src, "STALL: can't afford [I] ([price] credits)")
		seen_items -= WEAKREF(I)
		LAZYSET(let_go_of, WEAKREF(I), world.time + 10 MINUTES)
		if(!gym_scripted)
			bot_say(owner, pick("[price] credits? You're having a laugh.", "Can't afford that.", "I'll pass."))
		return FALSE
	S.goods -= I
	S.owed[I] = list(WEAKREF(owner), world.time + 1 MINUTES, price, world.time + 10 SECONDS) //it's still on the rack while the money's counted out
	make_hand_free() //goals/take_item.dm
	owner.a_intent = INTENT_HELP //on harm it hits the rack with the chip
	// The money comes off the card as a chip, as a player alt-clicks it out, and goes down on the rack
	var/obj/item/holochip/chip = new(owner.drop_location(), price)
	owner.face_atom(seller)
	hand_beat()
	if(owner.put_in_hands(chip))
		hand_beat()
		if(QDELETED(S.rack) || !use_item_on(chip, S.rack))
			owner.dropItemToGround(chip) //at the rack's foot, then
	// Pulled away before the money was down: back on the card with it, and the thing's still for sale
	if(!QDELETED(chip) && (chip.loc == owner || get_dist(chip, S.site) > 1))
		account.adjust_money(price)
		qdel(chip)
		S.owed -= I
		if(!QDELETED(I))
			S.goods[I] = price
		bot_log(src, "STALL: never got the money down for [I]")
		return FALSE
	bot_log(src, "STALL: bought [I] off [seller] for [price] credits")
	bot_tally("stall: a bot bought something")
	telemetry_event("stall_bought", list("item" = "[I.type]", "price" = price, "from" = seller.real_name))
	return !QDELETED(I) && get_dist(owner, get_turf(I)) <= 1

/// Heard about the stall, nothing much on, and there's something there it hasn't got: it goes and buys one.
/datum/bot_duty/stall_shopping
	name = "having a look at the stall"
	tier = BOT_DUTY_LEISURE
	interval_min = 200
	interval_max = 600

/datum/bot_duty/stall_shopping/try_start(datum/bot_brain/bot)
	var/datum/bot_stall/S = bot.stall_heard_of
	if(!S || bot.stall_visited)
		return FALSE
	if(!S.open || get_dist(bot.owner, S.site) > 60)
		return FALSE
	bot.stall_visited = TRUE //once a stall, whatever comes of it
	if(!prob(30 + 60 * bot.sociability))
		return FALSE
	var/obj/item/card/id/card = bot.owner.get_idcard(TRUE)
	var/balance = card?.registered_account?.account_balance
	for(var/obj/item/I as anything in shuffle(S.goods.Copy()))
		if(QDELETED(I) || S.goods[I] * 2 > balance || bot.taken_by_another(I) || bot.find_carried_tool(bot_stall_kind(I.type)))
			continue
		if(!bot.gym_run && !bot.can_walk_lawfully_to(S.site))
			return FALSE
		var/datum/bot_goal/take_item/exact/buy = new(I)
		buy.exclusive = TRUE
		if(bot.assign_goal(buy))
			bot_log(bot, "STALL: off to buy [I]")
			return TRUE
	return FALSE

/// The kind on the price list a type comes under.
/proc/bot_stall_kind(path)
	for(var/kind in GLOB.bot_stall_prices)
		if(ispath(path, kind))
			return kind
	return path

#undef BOT_STALL_ASKS_FOR
#undef BOT_STALL_STOCK
#undef BOT_STALL_OPEN_FOR
#undef BOT_STALL_REST
#undef BOT_STALL_PITCH_GAP
#undef BOT_STALL_PAY_WAIT
