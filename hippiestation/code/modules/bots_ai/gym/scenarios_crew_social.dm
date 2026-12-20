// What people have said to each other, and what comes of it: meetings, favours, things lent, orders, accusations (bot_promises.dm,
// bot_loans.dm, bot_accusations.dm). Judged by what ends up where and who did what, not by the lines. Nothing here names a proc or var
// those files added, to have the same scenarios compile and run on a build from before them (ab_gym.sh).

/datum/bot_scenario/chat/crew
	max_goal_attempts = 1
	/// Rooms given a name for this run, as GLOB.teleportlocs has them
	var/list/named_rooms
	/// What the script's up to, and when it got there
	var/stage = 0
	var/stage_at = 0
	/// The player's name. A first name another arena has in it as well is taken for whoever's nearest, so each scenario has its own.
	var/player_name = "Casey Visitor"

/// No strolls: every brain here puts its next one off again, whatever it was last put to
/datum/bot_scenario/chat/crew/tick()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.gym_run == src)
			B.next_wander_time = world.time + 10 MINUTES
	return ..()

/datum/bot_scenario/chat/crew/proc/next_stage()
	stage++
	stage_at = world.time
	log_line("stage [stage]")

/datum/bot_scenario/chat/crew/proc/stage_for(how_long)
	return world.time >= stage_at + how_long

/// The floor at these markers is a room people can be told to meet in
/datum/bot_scenario/chat/crew/proc/name_room(list/chars, name)
	var/area/bot_gym/room = new
	room.name = name
	for(var/char in chars)
		for(var/turf/T as anything in markers[char])
			var/area/old_area = T.loc
			old_area.contents -= T
			room.contents += T
			T.change_area(old_area, room)
	LAZYSET(named_rooms, "[name] [REF(src)]", room)
	GLOB.teleportlocs["[name] [REF(src)]"] = room
	return room

/datum/bot_scenario/chat/crew/release_run()
	for(var/key in named_rooms)
		GLOB.teleportlocs -= key
	GLOB.bot_security_wanted -= WEAKREF(visitor)
	return ..()

/// A name a player would say, a headset, and left to itself with no strolls or small talk to get in the way
/datum/bot_scenario/chat/crew/proc/crewman(mob/living/carbon/human/H, name, sociability = 0.6, diligence = 0.6, temper = 0.4, nerve = 0.5)
	if(name)
		H.real_name = name
		H.name = name
	H.equip_to_slot_or_del(new /obj/item/radio/headset(H), ITEM_SLOT_EARS)
	var/datum/bot_brain/B = H.bot_brain
	B.name_regex = null
	B.gym_scripted = FALSE
	B.next_wander_time = world.time + 2 HOURS
	B.next_chat_time = world.time + 2 HOURS
	B.sociability = sociability
	B.diligence = diligence
	B.temper = temper
	B.nerve = nerve
	B.strictness = 0.6
	B.greytider = FALSE
	return B

/datum/bot_scenario/chat/crew/post_spawn()
	if(first_marker("C"))
		..()
		visitor.real_name = player_name
		visitor.name = player_name
	crewman(bot, "Sam Okafor")

/// Said by a player on Common: every bot here with a headset hears it
/datum/bot_scenario/chat/crew/proc/radios(line, mob/living/carbon/human/who)
	who = who || visitor
	log_line("[who] on the radio: \"[line]\"")
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B.gym_run == src)
			INVOKE_ASYNC(B, TYPE_PROC_REF(/datum/bot_brain, on_heard_speech), who, line, FREQ_COMMON)

/datum/bot_scenario/chat/crew/proc/sat_in(mob/living/M, name)
	return M.buckled && get_area(M) == named_rooms["[name] [REF(src)]"]

/datum/bot_scenario/chat/crew/proc/failed(why)
	fail_reason = why
	return BOT_GYM_FAIL

/datum/bot_scenario/chat/crew/proc/has_one(mob/living/M, type)
	return locate(type) in M.GetAllContents()

/// Work that takes as long as it takes
/datum/bot_goal/gym_restocking
	lawful = TRUE
	doing = "restocking the shelves"
	var/until

/datum/bot_goal/gym_restocking/New(how_long)
	. = ..()
	until = world.time + how_long

/datum/bot_goal/gym_restocking/resolve_target(datum/bot_brain/bot)
	target = get_turf(bot.owner)

/datum/bot_goal/gym_restocking/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/gym_restocking/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	if(world.time >= until)
		return GOAL_STEP_SUCCESS
	step.actions = 0
	return step.again(bot, 20)

// ---------------------------------------------------------------------------------------------
// Meetings
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/chat/crew/meet
	name = "crew social: two friends agree on the bar, one finishes its job first, and they end up sat there together"
	desc = "One asks the other to the bar while they're in the middle of something. Both have to be sat in the bar at the same time."
	job = "Assistant"
	time_limit = 150 SECONDS
	layout = list(
		"########################",
		"#B.K...........kkkkkkkk#",
		"#..............khkkhkkk#",
		"#..............kkkkkkkk#",
		"########################")
	var/mob/living/carbon/human/friend
	var/busy_for = 25 SECONDS
	/// Down the hall before they've had an answer out
	var/friend_called_away = FALSE

/datum/bot_scenario/chat/crew/meet/walked_off
	name = "crew social: asked along by somebody it's already walking away from, it answers over the radio and turns up"
	desc = "The friend's ten tiles off by the time the question's out. In a real shift they're hardly ever stood still together for a whole chat."
	friend_called_away = TRUE

/datum/bot_scenario/chat/crew/meet/setup()
	name_room(list("k", "h"), "Bar")
	for(var/turf/T as anything in markers["h"])
		place("h", new /obj/structure/chair(T))

/datum/bot_scenario/chat/crew/meet/post_spawn()
	..()
	friend = second_bot(first_marker("K"), "Alex Reyes")
	var/datum/bot_brain/other = crewman(friend, sociability = 0.7)
	brain.feel(friend, 6)
	other.feel(bot, 6)
	other.assign_goal(new /datum/bot_goal/gym_restocking(busy_for))
	brain.threads_in_gym = TRUE
	brain.thread_topic_wanted = "plan"
	brain.start_thread(friend)
	if(friend_called_away)
		friend.forceMove(locate(friend.x + 9, friend.y, friend.z))

/datum/bot_scenario/chat/crew/meet/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (sat_in(bot, "Bar") && sat_in(friend, "Bar")) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/meet/late
	name = "crew social: kept waiting, one asks where the other's got to, waits longer when it's told why, and they still meet"
	desc = "The friend's job takes nearly two minutes. Sat in the bar on its own, the bot asks, hears it'll be a couple of minutes, and doesn't go off before the friend turns up."
	time_limit = 260 SECONDS
	busy_for = 110 SECONDS

/datum/bot_scenario/chat/crew/meet/late/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!stage && sat_in(bot, "Bar"))
		next_stage()
	if(stage == 1 && !sat_in(bot, "Bar"))
		return failed("left the bar before its friend got there")
	return ..()

/datum/bot_scenario/chat/crew/meet/joined
	name = "crew social: a player asks to come along, and the two of them are still sat there when the player walks in"
	desc = "Two friends are off to the bar. The player asks one of them if they can come, and gets there well after both have sat down."
	time_limit = 4 MINUTES
	layout = list(
		"########################",
		"#B.K...........kkkkkkkk#",
		"#..............khkkhkkk#",
		"#C.............kkkkkkkk#",
		"########################")
	player_name = "Wilhelmina Cross"

/datum/bot_scenario/chat/crew/meet/joined/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			if(stage_for(15 SECONDS))
				radios("Sam, mind if I join you?")
				next_stage()
		if(1)
			if(sat_in(bot, "Bar") && sat_in(friend, "Bar"))
				next_stage()
		if(2)
			if(!sat_in(bot, "Bar"))
				return failed("left before the player got there")
			if(stage_for(75 SECONDS))
				visitor.forceMove(get_step(bot, SOUTH))
				next_stage()
		if(3)
			if(stage_for(10 SECONDS))
				return sat_in(bot, "Bar") ? BOT_GYM_PASS : failed("left as the player got there")
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/invited
	name = "crew social: a player who never turns up is refused the next time, until they say sorry"
	desc = "A player asks the bot for a drink in the bar and doesn't come or say a word. It goes, waits, and gives up. Asked again it doesn't go. Once the player's said sorry, it does."
	job = "Assistant"
	time_limit = 11 MINUTES
	layout = list(
		"############################",
		"#B.C......kkkkkkk..nnnnnn..#",
		"#.........khkkhkk..nonnon..#",
		"#.........kkkkkkk..nnnnnn..#",
		"############################")

/datum/bot_scenario/chat/crew/invited/setup()
	name_room(list("k", "h"), "Bar")
	name_room(list("n", "o"), "Library")
	for(var/turf/T as anything in markers["h"] + markers["o"])
		place("h", new /obj/structure/chair(T))

/datum/bot_scenario/chat/crew/invited/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			radios("Sam, fancy a drink in the bar?")
			next_stage()
		if(1)
			if(sat_in(bot, "Bar"))
				next_stage()
			else if(stage_for(60 SECONDS))
				return failed("never went to the bar it was asked to")
		if(2)
			if(!bot.buckled)
				if(!stage_for(100 SECONDS))
					return failed("only waited [round((world.time - stage_at) / 10)] seconds")
				next_stage()
		if(3)
			if(stage_for(20 SECONDS))
				radios("Sam, fancy a drink in the bar?")
				next_stage()
		if(4)
			if(bot.buckled)
				return failed("went again, after being left sat there the last time")
			if(stage_for(45 SECONDS))
				radios("Sam, sorry about earlier, I got held up.")
				next_stage()
		if(5)
			if(stage_for(15 SECONDS))
				radios("Sam, fancy a drink in the bar?")
				next_stage()
		if(6)
			if(sat_in(bot, "Bar"))
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/invited/moved
	name = "crew social: a player moves the meeting to the library, and the bot's there when they come"
	desc = "Asked to the bar, the bot's on its way when the player says to make it the library instead. It goes to the library, and it's still sat there when the player walks in a minute later."
	time_limit = 4 MINUTES

/datum/bot_scenario/chat/crew/invited/moved/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			radios("Sam, fancy a drink in the bar?")
			next_stage()
		if(1)
			if(stage_for(14 SECONDS))
				radios("Sam, make it the library instead.")
				next_stage()
		if(2)
			if(sat_in(bot, "Library"))
				next_stage()
			else if(stage_for(80 SECONDS))
				return failed("never went to the library")
		if(3)
			if(!sat_in(bot, "Library"))
				return failed("got up before the player came")
			if(stage_for(60 SECONDS))
				visitor.forceMove(get_step(bot, EAST))
				next_stage()
		if(4)
			if(stage_for(12 SECONDS))
				return sat_in(bot, "Library") ? BOT_GYM_PASS : failed("got up as the player sat down")
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/invited/cancelled
	name = "crew social: a player who says they can't make it isn't held to have stood anybody up"
	desc = "Sat in the bar waiting, the bot's told the player can't make it. It gets on with something else, and goes when it's asked again a few minutes later."
	time_limit = 6 MINUTES

/datum/bot_scenario/chat/crew/invited/cancelled/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			radios("Sam, fancy a drink in the bar?")
			next_stage()
		if(1)
			if(sat_in(bot, "Bar"))
				next_stage()
			else if(stage_for(60 SECONDS))
				return failed("never went to the bar it was asked to")
		if(2)
			if(stage_for(15 SECONDS))
				radios("Sam, can't make it, sorry.")
				next_stage()
		if(3)
			if(!bot.buckled)
				next_stage()
			else if(stage_for(80 SECONDS))
				return failed("sat on in the bar for somebody who'd said they weren't coming")
		if(4)
			if(stage_for(20 SECONDS))
				radios("Sam, fancy a drink in the bar?")
				next_stage()
		if(5)
			if(sat_in(bot, "Bar"))
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

// Doing nothing is right
/datum/bot_scenario/chat/crew/invited/not_an_invite
	name = "crew social: talk about drinks that isn't an invitation sends nobody to the bar"
	desc = "A player says they had a drink earlier, that the bar's a mess, and asks the bartender for a beer. None of that's the bot being asked along."
	time_limit = 50 SECONDS

/datum/bot_scenario/chat/crew/invited/not_an_invite/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot.buckled)
		return failed("took that as being asked to the bar")
	if(stage < 3 && stage_for(8 SECONDS))
		var/static/list/lines = list("I had a drink with Alex in the bar, it was awful.", "Sam, the bar's a mess.", "Bartender, can I get a beer?")
		radios(lines[stage + 1])
		next_stage()
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/invited/not_an_invite/on_timeout()
	return BOT_GYM_PASS

// ---------------------------------------------------------------------------------------------
// Favours
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/chat/crew/favour_resumed
	name = "crew social: called away from a favour, it goes back and finishes it"
	desc = "Asked for a wrench, the bot's on its way to one when something else pulls it off the job. It comes back to it, and the wrench ends up by whoever asked."
	job = "Assistant"
	time_limit = 90 SECONDS
	layout = list(
		"####################",
		"#B.C..............w#",
		"#..................#",
		"####################")
	var/obj/item/wrench/wrench

/datum/bot_scenario/chat/crew/favour_resumed/setup()
	for(var/atom/A as anything in placed["w"])
		qdel(A)
	wrench = new(first_marker("w"))

/datum/bot_scenario/chat/crew/favour_resumed/post_spawn()
	..()
	brain.feel(visitor, 5)

/datum/bot_scenario/chat/crew/favour_resumed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			visitor_says("Sam, can you bring me a wrench?")
			next_stage()
		if(1)
			if(brain.current_goal && stage_for(1 SECONDS))
				brain.drop_goals("something else came up")
				log_line("pulled off it")
				next_stage()
			else if(stage_for(30 SECONDS))
				return failed("never set off for the wrench")
		if(2)
			if(isturf(wrench.loc) && get_dist(wrench, visitor) <= 1)
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/favour_resumed/release_run()
	qdel(wrench)
	return ..()

/datum/bot_scenario/chat/crew/favour_resumed/not_needed
	name = "crew social: told they've found one, it leaves the wrench where it is"
	desc = "The bot's off to get a wrench when the player says they've found one. It drops it and doesn't turn up with a wrench."
	time_limit = 35 SECONDS
	player_name = "Cornelius Webb"

/datum/bot_scenario/chat/crew/favour_resumed/not_needed/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			visitor_says("Sam, can you bring me a wrench?")
			next_stage()
		if(1)
			if(brain.current_goal)
				radios("Sam, never mind, I found one.") //it's out of earshot in a second
				next_stage()
			else if(stage_for(20 SECONDS))
				return failed("never set off for the wrench")
		if(2)
			if(get_dist(wrench, visitor) <= 1)
				return failed("brought it anyway")
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/favour_resumed/not_needed/on_timeout()
	if(stage == 2 && !brain.current_goal)
		return BOT_GYM_PASS
	fail_reason = "was still at it"
	return BOT_GYM_FAIL

/datum/bot_scenario/chat/crew/favour_passed_on
	name = "crew social: with no wrench to be had, the one who was asked gets somebody who has one to bring it"
	desc = "There's no wrench anywhere but the one in a crewmate's bag at the far end. The bot that was asked can't find one, and the crewmate brings theirs to the player."
	job = "Assistant"
	time_limit = 100 SECONDS
	layout = list(
		"##########################",
		"#B.C....................K#",
		"#........................#",
		"##########################")
	var/mob/living/carbon/human/other
	var/obj/item/wrench/wrench

/datum/bot_scenario/chat/crew/favour_passed_on/post_spawn()
	..()
	other = second_bot(first_marker("K"), "Alex Reyes")
	crewman(other)
	wrench = new(other)
	other.equip_to_slot_if_possible(wrench, ITEM_SLOT_BACKPACK)
	brain.feel(visitor, 5)

/datum/bot_scenario/chat/crew/favour_passed_on/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!stage)
		visitor_says("Sam, can you bring me a wrench?")
		next_stage()
	return (wrench.loc == visitor || (isturf(wrench.loc) && get_dist(wrench, visitor) <= 1)) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/favour_passed_on/release_run()
	qdel(wrench)
	return ..()

// ---------------------------------------------------------------------------------------------
// Orders
// ---------------------------------------------------------------------------------------------

/// Bot Shift n1214d run 2: Jesse in Cargo radioed for a meal, Sam made a burrito and said it was on the counter sixty tiles away, and Jesse
/// had a boiled egg out of a machine instead.
/datum/bot_scenario/kitchen/duty/order/brought_over
	name = "crew social: a meal ordered over the radio from the other end is brought over and eaten by whoever ordered it"
	desc = "A crewman a long way from the kitchen asks for something to eat over the radio. The cook makes it and takes it to them, and they eat it where they are."
	time_limit = 300 SECONDS
	layout = list(
		"#####################################",
		"#R.p.u.t..b..............jjjjjjjjjjj#",
		"#..........q.............jjjjjjjjjjj#",
		"#H.K.M.N.s.B.............jjjjjjjjjjC#",
		"#####################################")
	var/turf/waits_at
	var/area/bot_gym/bay
	var/customer_name = "Jesse Walker"
	/// What they're doing when it comes
	var/busy_for = 0
	/// They were by where they called from at the last look
	var/stayed_put = TRUE

/// The far end's somewhere else, not the kitchen. Done once the order's taken: gym bots only take calls from the area they're in.
/datum/bot_scenario/kitchen/duty/order/brought_over/proc/split_off_the_bay()
	bay = new
	bay.name = "Cargo Bay"
	for(var/turf/T as anything in markers["j"] + markers["C"])
		var/area/old_area = T.loc
		old_area.contents -= T
		bay.contents += T
		T.change_area(old_area, bay)

/datum/bot_scenario/kitchen/duty/order/brought_over/post_spawn()
	give_job_id(list(ACCESS_KITCHEN))
	brain.gym_scripted = FALSE
	brain.next_wander_time = world.time + 2 HOURS
	bot.equip_to_slot_or_del(new /obj/item/radio/headset(bot), ITEM_SLOT_EARS)
	customer = second_bot(first_marker("C"), customer_name)
	customer.equip_to_slot_or_del(new /obj/item/radio/headset(customer), ITEM_SLOT_EARS)
	customer.bot_brain.gym_scripted = FALSE
	customer.bot_brain.next_wander_time = world.time + 2 HOURS
	customer.bot_brain.next_chat_time = world.time + 2 HOURS
	waits_at = get_turf(customer)
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/// Nothing of its own till the order's come in
/datum/bot_scenario/kitchen/duty/order/brought_over/issue_goal()
	if(bay)
		..()

/datum/bot_scenario/kitchen/duty/order/brought_over/ask()
	customer.bot_brain.call_for(/datum/bot_request_kind/food_order, "Kitchen, could you send something to eat over to Cargo? I can't get away.")
	if(busy_for)
		customer.bot_brain.assign_goal(new /datum/bot_goal/gym_restocking(busy_for))

/datum/bot_scenario/kitchen/duty/order/brought_over/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bay && length(brain.food_orders))
		split_off_the_bay()
	var/was_there = stayed_put
	stayed_put = get_dist(customer, waits_at) <= 4
	if(customer.bot_brain.meals_eaten)
		if(was_there || stayed_put) //it can be off again the second it's finished
			return BOT_GYM_PASS
		fail_reason = "had to go and fetch it"
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/kitchen/duty/order/brought_over/busy
	name = "crew social: a meal brought to somebody in the middle of something is eaten once they're done"
	desc = "The same order, and the crewman's still at their work when the cook sets the plate down. They have it when they've finished, and don't go off for something else."
	time_limit = 400 SECONDS
	customer_name = "Corey Blunt"
	busy_for = 200 SECONDS

/datum/bot_scenario/kitchen/duty/order/brought_over/shut_in
	name = "crew social: a meal for somebody behind a door the cook can't open is left on the counter, and they come and eat it"
	time_limit = 400 SECONDS
	customer_name = "Drew Halloran"
	desc = "Cargo's door doesn't open for the cook. The order isn't called off and forgotten: it's set down in the kitchen, they're told where, and they come over for it."
	layout = list(
		"#####################################",
		"#R.p.u.t..b.............#jjjjjjjjjjj#",
		"#..........q............Djjjjjjjjjjj#",
		"#H.K.M.N.s.B............#jjjjjjjjjjC#",
		"#####################################")

/datum/bot_scenario/kitchen/duty/order/brought_over/shut_in/post_spawn()
	var/obj/machinery/door/airlock/door = new(first_marker("D")) //the pantry's build wiped the one the arena made
	door.req_access = list(ACCESS_CARGO)
	..()
	var/obj/item/card/id/C = new(customer)
	C.registered_name = customer.real_name
	C.access = list(ACCESS_CARGO)
	customer.equip_to_slot_or_del(C, ITEM_SLOT_ID)

/datum/bot_scenario/kitchen/duty/order/brought_over/shut_in/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bay && length(brain.food_orders))
		split_off_the_bay()
	return customer.bot_brain.meals_eaten ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Things lent
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/chat/crew/loan
	name = "crew social: one asks the radio for a crowbar, a crewmate lends theirs, and it's back with them in a few minutes"
	desc = "Nobody knows of a crowbar but the one in a crewmate's bag. They say it can be borrowed, it's handed over, and the borrower, the conscientious sort, brings it back without being asked."
	job = "Assistant"
	time_limit = 8 MINUTES
	layout = list(
		"####################",
		"#B................K#",
		"#..................#",
		"####################")
	var/mob/living/carbon/human/lender
	var/datum/bot_brain/other
	var/obj/item/crowbar/crowbar

/datum/bot_scenario/chat/crew/loan/post_spawn()
	..()
	lender = second_bot(first_marker("K"), "Alex Reyes")
	other = crewman(lender, sociability = 0.7)
	crowbar = new(lender)
	lender.equip_to_slot_if_possible(crowbar, ITEM_SLOT_BACKPACK)
	people()

/// Who the two of them are
/datum/bot_scenario/chat/crew/loan/proc/people()
	return

/datum/bot_scenario/chat/crew/loan/busy
	name = "crew social: offered a lend of a crowbar in the middle of something, it goes for it once it's done"
	desc = "The offer comes over the radio while it's up to its elbows in something else. It isn't forgotten."
	time_limit = 5 MINUTES

/datum/bot_scenario/chat/crew/loan/busy/people()
	lender.real_name = "Nadia Brook"
	lender.name = "Nadia Brook"
	other.name_regex = null
	addtimer(CALLBACK(brain, TYPE_PROC_REF(/datum/bot_brain, ask_where), /obj/item/crowbar), 2 SECONDS)
	addtimer(CALLBACK(brain, TYPE_PROC_REF(/datum/bot_brain, assign_goal), new /datum/bot_goal/gym_restocking(60 SECONDS)), 4 SECONDS)

/datum/bot_scenario/chat/crew/loan/busy/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return has_one(bot, /obj/item/crowbar) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/loan/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			brain.ask_where(/obj/item/crowbar)
			next_stage()
		if(1)
			if(has_one(bot, /obj/item/crowbar))
				next_stage()
				borrowed()
			else if(stage_for(60 SECONDS))
				return failed("nobody lent it theirs")
		if(2)
			return with_it()
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/loan/proc/borrowed()
	return

/datum/bot_scenario/chat/crew/loan/proc/with_it()
	return has_one(lender, /obj/item/crowbar) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/loan/release_run()
	qdel(crowbar)
	return ..()

/datum/bot_scenario/chat/crew/loan/forgetful
	name = "crew social: a careless borrower forgets the crowbar till its owner asks, then brings it back"
	desc = "The same loan with a borrower who doesn't think of these things. Four minutes on it's still got it. The owner asks on the radio, and it comes back."
	time_limit = 11 MINUTES

/datum/bot_scenario/chat/crew/loan/forgetful/people()
	brain.diligence = 0.2

/datum/bot_scenario/chat/crew/loan/forgetful/with_it()
	if(!has_one(lender, /obj/item/crowbar))
		return BOT_GYM_PENDING
	return stage_for(4 MINUTES) ? BOT_GYM_PASS : failed("brought it back by itself after [round((world.time - stage_at) / 10)] seconds, and it's the careless sort")

/datum/bot_scenario/chat/crew/loan/kept
	name = "crew social: a greytider who keeps the crowbar has its owner at its elbow, and isn't lent anything again"
	desc = "The borrower means to keep it. The owner, short-tempered, asks on the radio and then comes over in person. It doesn't get it back, and when the greytider asks the radio for a flashlight the owner keeps quiet about theirs."
	time_limit = 16 MINUTES
	var/came_over = FALSE

/datum/bot_scenario/chat/crew/loan/kept/people()
	brain.diligence = 0.2
	brain.nerve = 0.9
	other.temper = 0.8
	lender.equip_to_slot_if_possible(new /obj/item/flashlight(lender), ITEM_SLOT_BACKPACK)

/datum/bot_scenario/chat/crew/loan/kept/borrowed()
	brain.greytider = TRUE
	lender.forceMove(first_marker("K"))

/datum/bot_scenario/chat/crew/loan/kept/check()
	if(stage == 3)
		if(has_one(bot, /obj/item/flashlight))
			return failed("lent it something else after that")
		return stage_for(60 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING
	return ..()

/datum/bot_scenario/chat/crew/loan/kept/with_it()
	if(has_one(lender, /obj/item/crowbar))
		return failed("the greytider gave it back")
	if(stage_for(3 MINUTES) && lender.Adjacent(bot))
		came_over = TRUE
	if(came_over && stage_for(5 MINUTES) && !other.current_goal)
		brain.greytider = FALSE //to have it ask out loud, as anybody would
		brain.ask_where(/obj/item/flashlight)
		next_stage()
	else if(stage_for(13 MINUTES))
		return failed("never came to get it back")
	return BOT_GYM_PENDING

/// The same with a player at the other end
/datum/bot_scenario/chat/crew/lent_to_player
	name = "crew social: a player who keeps the bot's crowbar is asked for it and isn't lent the wrench"
	desc = "A player borrows the bot's crowbar and says nothing more about it. The bot asks for it back, and when the player wants to borrow a wrench as well, it keeps hold of the wrench."
	job = "Assistant"
	time_limit = 22 MINUTES
	kit_backpack = list(/obj/item/crowbar, /obj/item/wrench)
	layout = list(
		"############",
		"#B.C.......#",
		"#..........#",
		"############")
	var/obj/item/crowbar/crowbar
	var/gives_it_back = FALSE
	var/asked_for_it = FALSE

/datum/bot_scenario/chat/crew/lent_to_player/post_spawn()
	..()
	crowbar = has_one(bot, /obj/item/crowbar)

/datum/bot_scenario/chat/crew/lent_to_player/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			visitor_says("Sam, can I borrow your crowbar?")
			next_stage()
		if(1)
			if(isturf(crowbar.loc))
				visitor.put_in_hands(crowbar)
				next_stage()
			else if(stage_for(30 SECONDS))
				return failed("didn't lend the crowbar")
		if(2)
			if(gives_it_back)
				if(stage_for(90 SECONDS))
					visitor.dropItemToGround(crowbar)
					visitor_says("Sam, here's your crowbar back, thanks.")
					next_stage()
				return BOT_GYM_PENDING
			for(var/line in spoken())
				if(findtext(line, "crowbar"))
					asked_for_it = TRUE
			if(stage_for(19 MINUTES))
				if(!asked_for_it)
					return failed("never asked for its crowbar back")
				visitor_says("Sam, can I borrow your wrench?")
				next_stage()
				stage = 4
		if(3)
			if(!has_one(bot, /obj/item/crowbar))
				if(stage_for(40 SECONDS))
					return failed("left its crowbar lying there")
			else if(stage_for(20 SECONDS))
				visitor_says("Sam, can I borrow your wrench?")
				next_stage()
				stage = 5
		if(4)
			if(!has_one(bot, /obj/item/wrench))
				return failed("lent the wrench too, and never got the crowbar back")
			if(stage_for(20 SECONDS))
				return BOT_GYM_PASS
		if(5)
			if(!has_one(bot, /obj/item/wrench))
				return BOT_GYM_PASS
			if(stage_for(20 SECONDS))
				return failed("wouldn't lend the wrench to somebody who'd brought the crowbar back")
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/lent_to_player/returned
	name = "crew social: a player who brings the crowbar back is lent the wrench"
	desc = "The player puts the crowbar down by the bot and says so. It picks it up, and it'll lend them the wrench as well."
	time_limit = 4 MINUTES
	gives_it_back = TRUE

/// A player doing the lending
/datum/bot_scenario/chat/crew/player_lends
	name = "crew social: a player says they've got one, and the bot comes for it and brings it back"
	desc = "The bot asks the radio for a crowbar and a player with one says it can borrow theirs. It walks over, takes the one they put down, and has it back with them inside six minutes."
	job = "Assistant"
	time_limit = 8 MINUTES
	layout = list(
		"####################",
		"#B................C#",
		"#..................#",
		"####################")
	var/obj/item/crowbar/crowbar

/datum/bot_scenario/chat/crew/player_lends/post_spawn()
	..()
	crowbar = new(visitor)
	visitor.put_in_hands(crowbar)

/datum/bot_scenario/chat/crew/player_lends/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			brain.ask_where(/obj/item/crowbar)
			next_stage()
		if(1)
			if(stage_for(10 SECONDS))
				radios("I've got one, you can borrow mine.")
				next_stage()
		if(2)
			if(bot.Adjacent(visitor))
				visitor.dropItemToGround(crowbar)
				next_stage()
			else if(stage_for(40 SECONDS))
				return failed("didn't come for it")
		if(3)
			if(has_one(bot, /obj/item/crowbar))
				next_stage()
			else if(stage_for(30 SECONDS))
				return failed("didn't take it")
		if(4)
			if(isturf(crowbar.loc) && get_dist(crowbar, visitor) <= 1)
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/player_lends/release_run()
	qdel(crowbar)
	return ..()

// ---------------------------------------------------------------------------------------------
// Accusations
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/chat/crew/accused
	name = "crew social: a player who cries wolf is checked out the first time and not believed the second"
	desc = "A player radios that Max is a traitor. The officer goes over, asks, looks, and finds nothing. The player says it of Priya next, and the officer stays where it is."
	job = "Security Officer"
	time_limit = 150 SECONDS
	kit_backpack = list(/obj/item/restraints/handcuffs)
	layout = list(
		"############################",
		"#B..........M..............#",
		"#.........................P#",
		"#C.........................#",
		"############################")
	var/mob/living/carbon/human/max
	var/mob/living/carbon/human/priya
	var/max_name = "Max Adeyemi"
	var/priya_name = "Priya Nair"
	var/second_name = "Robin Vance"

/datum/bot_scenario/chat/crew/accused/post_spawn()
	..()
	brain.set_playstyle(null)
	brain.register_security()
	max = second_bot(first_marker("M"), max_name)
	priya = second_bot(first_marker("P"), priya_name)
	crewman(max)
	crewman(priya)
	people()

/datum/bot_scenario/chat/crew/accused/proc/people()
	return

/datum/bot_scenario/chat/crew/accused/release_run()
	GLOB.bot_security_wanted -= WEAKREF(max)
	GLOB.bot_security_wanted -= WEAKREF(priya)
	return ..()

/datum/bot_scenario/chat/crew/accused/proc/arrested(mob/living/carbon/human/H)
	return brain.arrest_suspect == H || H.handcuffed

/datum/bot_scenario/chat/crew/accused/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(arrested(max) || arrested(priya))
		return failed("arrested somebody with nothing on them")
	switch(stage)
		if(0)
			radios("Max is a traitor!")
			next_stage()
		if(1)
			if(bot.Adjacent(max))
				next_stage()
			else if(stage_for(40 SECONDS))
				return failed("never went to see Max")
		if(2)
			if(!brain.current_goal && stage_for(10 SECONDS))
				radios("Priya is a traitor!")
				next_stage()
		if(3)
			if(get_dist(bot, priya) <= 4)
				return failed("went after Priya on the same player's word")
			if(stage_for(40 SECONDS))
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/one_word
	name = "crew social: a traitor who won't be searched walks on one person's word, and doesn't on two"
	desc = "Max has an emag in their bag and says no. One player's word isn't enough to make them. When a second person says it too, Max is arrested."
	time_limit = 170 SECONDS
	var/mob/living/carbon/human/second
	player_name = "Wanda Oyelaran"
	max_name = "Tobias Lindqvist"
	priya_name = "Greta Holm"
	second_name = "Ludo Marsh"

/datum/bot_scenario/chat/crew/accused/one_word/people()
	max.equip_to_slot_if_possible(new /obj/item/card/emag(max), ITEM_SLOT_BACKPACK)
	max.bot_brain.nerve = 0.4
	second = stand_in(get_step(visitor, EAST), second_name)

/datum/bot_scenario/chat/crew/accused/one_word/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	switch(stage)
		if(0)
			radios("Tobias is a traitor!")
			next_stage()
		if(1)
			if(arrested(max))
				return failed("arrested on one person's word")
			if(bot.Adjacent(max))
				next_stage()
			else if(stage_for(40 SECONDS))
				return failed("never went to see Max")
		if(2)
			if(arrested(max))
				return failed("arrested on one person's word")
			if(!brain.current_goal && stage_for(15 SECONDS))
				radios("Tobias is a traitor, I saw an emag!", second)
				next_stage()
		if(3)
			if(arrested(max))
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/wrong_person
	name = "crew social: a killer blames somebody else, and the one who saw it says who it was"
	desc = "Robin's dead and the player says Max did it. Priya saw it happen and it was the player. Priya says so, Max is left alone, and the officer goes for the player."
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/robin
	player_name = "Viktor Crane"
	max_name = "Olive Brandt"
	priya_name = "Hugo Saito"
	second_name = "Ingrid Falk"

/datum/bot_scenario/chat/crew/accused/wrong_person/people()
	robin = stand_in(get_step(priya, WEST), second_name)
	robin.mind_initialize()
	robin.mind.assigned_role = "Assistant"
	var/turf/home = get_turf(visitor)
	visitor.forceMove(get_step(robin, NORTH))
	robin.last_assailant = visitor.real_name
	robin.last_assailant_at = world.time
	robin.death()
	if(!length(priya.bot_brain.facts_about(robin.real_name, list("killed"))))
		bot_crew_saw_death(robin)
	visitor.forceMove(home)

/datum/bot_scenario/chat/crew/accused/wrong_person/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(arrested(max))
		return failed("arrested Max for it")
	if(!stage && stage_for(3 SECONDS))
		radios("Olive killed Ingrid!")
		next_stage()
	if(arrested(visitor))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/wrong_person/two_saw
	name = "crew social: two people saw a killing, and an empty bag doesn't get the killer off"
	desc = "Max did it this time. The player says so and Priya saw it as well. There's nothing in Max's bag, and he goes to the brig all the same."
	player_name = "Tobias Wren"
	max_name = "Greta Lindholm"
	priya_name = "Samir Haddad"
	second_name = "Phoebe Larkin"

/datum/bot_scenario/chat/crew/accused/wrong_person/two_saw/people()
	robin = stand_in(get_step(priya, WEST), second_name)
	robin.mind_initialize()
	robin.mind.assigned_role = "Assistant"
	var/turf/home = get_turf(max)
	max.forceMove(get_step(robin, NORTH))
	max.bot_brain.temper = 0.2
	robin.last_assailant = max.real_name
	robin.last_assailant_at = world.time
	robin.death()
	if(!length(priya.bot_brain.facts_about(robin.real_name, list("killed"))))
		bot_crew_saw_death(robin)
	max.forceMove(home)

/datum/bot_scenario/chat/crew/accused/wrong_person/two_saw/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(arrested(visitor))
		return failed("arrested the player, who only said what they saw")
	if(!stage && stage_for(3 SECONDS))
		radios("Greta killed Phoebe!")
		next_stage()
	return arrested(max) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/player_searched
	name = "crew social: a player accused of being a traitor can say yes to a look in the bag, and is left alone"
	desc = "Max, a bot, isn't the one this time. Somebody says the player's a traitor. The officer asks them, they say go ahead, and there's nothing in there."
	time_limit = 70 SECONDS
	var/mob/living/carbon/human/second
	var/said_yes = "sure, go ahead"
	var/asked = FALSE
	player_name = "Delphine Roux"
	max_name = "Ezra Quill"
	priya_name = "Nadia Petrov"
	second_name = "Barnaby Stone"

/datum/bot_scenario/chat/crew/accused/player_searched/people()
	second = stand_in(get_step(priya, WEST), second_name)

/datum/bot_scenario/chat/crew/accused/player_searched/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(arrested(visitor))
		return failed("arrested the player, with nothing on them")
	switch(stage)
		if(0)
			radios("Delphine is a traitor!", second)
			next_stage()
		if(1)
			for(var/line in spoken())
				if(findtext(line, "bag") || findtext(line, "carrying"))
					asked = TRUE
			if(asked && bot.Adjacent(visitor) && stage_for(8 SECONDS))
				visitor_says(said_yes)
				next_stage()
		if(2)
			if(!brain.current_goal && stage_for(6 SECONDS))
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/masked
	name = "crew social: the one who saw it only saw a mask, and nobody's arrested on that"
	desc = "The same killing, done in a mask. Priya says what she saw and can't say who. Max has nothing on them and isn't arrested, and neither is the player."
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/robin
	var/heard_about_the_mask = FALSE
	player_name = "Magnus Thorne"
	max_name = "Cecily Vane"
	priya_name = "Otto Brandvold"
	second_name = "Rhea Castellan"

/datum/bot_scenario/chat/crew/accused/masked/people()
	robin = stand_in(get_step(priya, WEST), second_name)
	robin.mind_initialize()
	robin.mind.assigned_role = "Assistant"
	var/turf/home = get_turf(visitor)
	visitor.forceMove(get_step(robin, NORTH))
	visitor.name = "Unknown"
	robin.last_assailant = visitor.real_name
	robin.last_assailant_at = world.time
	robin.death()
	if(!length(priya.bot_brain.facts_about(robin.real_name, list("killed"))))
		bot_crew_saw_death(robin)
	visitor.name = player_name
	visitor.forceMove(home)

/datum/bot_scenario/chat/crew/accused/masked/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(arrested(max) || arrested(visitor))
		return failed("arrested somebody nobody had seen do it")
	if(!stage && stage_for(3 SECONDS))
		radios("Cecily killed Rhea!")
		next_stage()
	for(var/line in spoken())
		if(findtext(line, "mask") || findtext(line, "face covered"))
			heard_about_the_mask = TRUE
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/masked/on_timeout()
	if(heard_about_the_mask)
		return BOT_GYM_PASS
	fail_reason = "the one who saw it never said"
	return BOT_GYM_FAIL

/// Somebody with an emag, a friend stood by them, and an officer on the way. What they do about it is down to who they are.
/datum/bot_scenario/chat/crew/accused/warned
	name = "crew social: warned by a friend, a traitor hides the emag, is found clean, and goes back for it"
	desc = "The player radios that Max is a traitor, and Max has an emag. A friend beside them says Security's coming. It goes in the locker, the officer finds nothing, and a few minutes later Max has it back."
	time_limit = 10 MINUTES
	layout = list(
		"####################################",
		"#B.................................#",
		"##################################.#",
		"#..................................#",
		"#.##################################",
		"#.............................M.L..#",
		"#.............................P....#",
		"######.#############################",
		"#C.................................#",
		"####################################")
	var/obj/item/card/emag/emag
	var/max_nerve = 0.4
	player_name = "Ignatius Poole"
	max_name = "Dmitri Volkov"
	priya_name = "Saskia Lund"
	second_name = "Harvey Finch"

/datum/bot_scenario/chat/crew/accused/warned/people()
	emag = new(max)
	max.equip_to_slot_if_possible(emag, ITEM_SLOT_BACKPACK)
	max.bot_brain.nerve = max_nerve
	priya.bot_brain.feel(max, 8)
	max.bot_brain.feel(priya, 8)

/datum/bot_scenario/chat/crew/accused/warned/release_run()
	qdel(emag)
	return ..()

/datum/bot_scenario/chat/crew/accused/warned/proc/says_it()
	radios("Dmitri is a traitor!")

/datum/bot_scenario/chat/crew/accused/warned/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(arrested(max))
		return failed("was arrested with it[emag.loc == max ? "" : " put away"]")
	switch(stage)
		if(0)
			says_it()
			next_stage()
		if(1)
			if(istype(emag.loc, /obj/structure/closet))
				GLOB.bot_swept_lockers[REF(emag.loc)] = world.time + 20 MINUTES //the officer going through lockers later on finds it, and that's another story
				next_stage()
			else if(stage_for(40 SECONDS))
				return failed("never hid it")
		if(2)
			if(bot.Adjacent(max))
				next_stage()
			else if(stage_for(40 SECONDS))
				return failed("the officer never came")
		if(3)
			if(!brain.current_goal && stage_for(10 SECONDS))
				bot.forceMove(first_marker("B"))
				next_stage()
		if(4)
			if(emag in max.GetAllContents())
				return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/warned/brazen
	name = "crew social: warned the same way, one with more nerve keeps the emag, says go ahead, and is caught with it"
	desc = "The same friend and the same warning, for somebody who thinks they can talk their way out. They let the officer look, and the emag's found."
	time_limit = 70 SECONDS
	max_nerve = 0.9
	player_name = "Percival Stroud"
	max_name = "Lucinda Frost"
	priya_name = "Bertrand Oakes"

/datum/bot_scenario/chat/crew/accused/warned/brazen/says_it()
	radios("Lucinda is a traitor!")

/datum/bot_scenario/chat/crew/accused/warned/brazen/check()
	if(!stage)
		says_it()
		next_stage()
	if(istype(emag.loc, /obj/structure/closet))
		return failed("hid it")
	return arrested(max) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/warned/by_player
	name = "crew social: a player tells a traitor Security's coming, and the emag's in the locker by the time they get there"
	desc = "No friends about. The player walks up and says so, and somebody else made the accusation."
	time_limit = 10 MINUTES
	var/mob/living/carbon/human/second
	player_name = "Rosalind Keane"
	max_name = "Gustav Moreau"
	priya_name = "Theodora Banks"
	second_name = "Clive Underhill"

/datum/bot_scenario/chat/crew/accused/warned/by_player/people()
	..()
	second = stand_in(get_step(first_marker("C"), EAST), second_name)
	priya.forceMove(first_marker("C"))
	visitor.forceMove(get_step(max, WEST))

/datum/bot_scenario/chat/crew/accused/warned/by_player/says_it()
	radios("Gustav is a traitor!", second)
	addtimer(CALLBACK(src, TYPE_PROC_REF(/datum/bot_scenario/chat, visitor_says), "Gustav, Security's coming for you."), 1 SECONDS)

/datum/bot_scenario/chat/crew/accused/tip
	name = "crew social: an officer told by a crewmate about somebody's emag goes and asks them, and it's found"
	desc = "No player in it. Priya saw Max with an emag a minute ago and tells the officer as they stand about. The officer goes over to Max, who thinks they can talk their way out."
	time_limit = 80 SECONDS
	player_name = "Imogen Tate"
	max_name = "Rupert Vexley"
	priya_name = "Marisol Quint"

/datum/bot_scenario/chat/crew/accused/tip/people()
	max.equip_to_slot_if_possible(new /obj/item/card/emag(max), ITEM_SLOT_BACKPACK)
	max.bot_brain.nerve = 0.9
	priya.bot_brain.sociability = 0.8
	priya.bot_brain.learn_fact("contraband", max, null, "Bot Gym Arena", "cryptographic sequencer")
	priya.forceMove(get_step(bot, EAST))
	priya.bot_brain.threads_in_gym = TRUE
	priya.bot_brain.thread_topic_wanted = "gossip"
	priya.bot_brain.start_thread(bot)

/datum/bot_scenario/chat/crew/accused/tip/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return arrested(max) ? BOT_GYM_PASS : BOT_GYM_PENDING

// ---------------------------------------------------------------------------------------------
// Kept back: written once and not run while any of this was being worked on
// ---------------------------------------------------------------------------------------------

/datum/bot_scenario/chat/crew/accused/one_word/rumour
	name = "crew holdout: a rumour three people repeat to the officer is still one person's word"
	desc = "The player's the only one who's said Max is a traitor. Three of the crew have passed it on to the officer since. Max won't be searched, and isn't made to be."
	time_limit = 90 SECONDS
	player_name = "Agatha Pell"
	max_name = "Benedict Shaw"
	priya_name = "Colette Amis"
	second_name = "Desmond Rook"

/datum/bot_scenario/chat/crew/accused/one_word/rumour/people()
	max.equip_to_slot_if_possible(new /obj/item/card/emag(max), ITEM_SLOT_BACKPACK)
	max.bot_brain.nerve = 0.4
	for(var/i in 1 to 3)
		var/mob/living/carbon/human/gossip = i == 1 ? priya : second_bot(get_step(priya, i == 2 ? WEST : SOUTH), i == 2 ? "Edwina Lark" : "Fergus Nye")
		if(i > 1)
			crewman(gossip)
		gossip.bot_brain.heard_claim_about(visitor, "benedict is a traitor!")
		for(var/datum/bot_fact/F as anything in gossip.bot_brain.facts_about(max.real_name, null, TRUE, FALSE))
			gossip.bot_brain.told_fact(F, bot)

/datum/bot_scenario/chat/crew/accused/one_word/rumour/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(arrested(max))
		return failed("arrested on one person's word, told three times")
	if(!stage)
		radios("Benedict is a traitor!")
		next_stage()
	if(stage == 1 && bot.Adjacent(max))
		next_stage()
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/crew/accused/one_word/rumour/on_timeout()
	if(stage == 2)
		return BOT_GYM_PASS
	fail_reason = "never went to see them about it"
	return BOT_GYM_FAIL

/datum/bot_scenario/chat/crew/loan/moved
	name = "crew holdout: the lender's gone to another room by the time the crowbar's done with, and it still gets back to them"
	desc = "Once the crowbar's handed over, the lender's off to a room round two corners that the borrower's never been in."
	time_limit = 9 MINUTES
	layout = list(
		"####################",
		"#B................K#",
		"#..................#",
		"########.###########",
		"########.###########",
		"#..................#",
		"#.################.#",
		"#.......n.........##",
		"####################")

/datum/bot_scenario/chat/crew/loan/moved/borrowed()
	lender.forceMove(first_marker("n"))
