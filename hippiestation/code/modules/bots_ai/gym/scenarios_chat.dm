// Bot Gym scenarios for talking (bot_chatter.dm). A stand-in crew member with nobody driving it (C)
// does the asking; the bot is given no goal and judged on what it says and does about it.

/datum/bot_scenario/chat
	time_limit = 20 SECONDS
	var/mob/living/carbon/human/visitor

/datum/bot_scenario/chat/issue_goal()
	return

/datum/bot_scenario/chat/post_spawn()
	visitor = stand_in(first_marker("C"), "Casey Visitor")
	visitor.setDir(get_dir(visitor, bot))

/datum/bot_scenario/proc/stand_in(turf/T, name)
	var/mob/living/carbon/human/H = new(T)
	H.real_name = name
	H.name = name
	H.equipOutfit(/datum/outfit/bot_gym)
	return H

/datum/bot_scenario/chat/proc/visitor_says(line)
	if(result != BOT_GYM_PENDING || QDELETED(visitor))
		return
	log_line("visitor: \"[line]\"")
	visitor.say(line)

/// The lines the bot has spoken so far, read back out of its transcript.
/datum/bot_scenario/chat/proc/spoken()
	. = list()
	for(var/line in transcript)
		var/at = findtext(line, "said \"")
		if(!at)
			continue
		var/rest = copytext(line, at + 6)
		. += copytext(rest, 1, findtext(rest, "\""))

// Tonight's full gyms (night 2026-12-05): another arena's alert back to green, and the scientist here said so on the radio before its answer.
/datum/bot_scenario/announcement_elsewhere
	name = "chat: an announcement made for another of the gym's arenas isn't answered on the radio here"
	desc = "The speakers say the alert's back to green a second in and again a second later, as another arena's scenario has them do in a full gym, to a talkative bot with nothing to do. Every arena's bots heard every announcement, and a chat scenario judged by its bot's first line got the comment. Gym bots leave announcements be."
	layout = list(
		"#######",
		"#B....#",
		"#######")
	time_limit = 16 SECONDS

/datum/bot_scenario/announcement_elsewhere/issue_goal()
	return

/datum/bot_scenario/announcement_elsewhere/post_spawn()
	..()
	brain.gym_scripted = FALSE //a scripted bot doesn't comment
	brain.sociability = 1
	// The announcement alone (minor_announce()), as set_security_level() makes it: the alert itself is the server's, every arena's
	for(var/delay in list(1 SECONDS, 2 SECONDS))
		addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(minor_announce), "All threats to the station have passed.", "Attention! Security level lowered to green:"), delay)

/datum/bot_scenario/announcement_elsewhere/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/comments = GLOB.bot_announcement_lines["alert_green"]
	for(var/line in transcript)
		for(var/comment in comments)
			if(findtext(line, "said \";[comment]"))
				fail_reason = "said \";[comment]\""
				return BOT_GYM_FAIL
	return world.time >= start_time + 15 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/asked_what_doing
	name = "chat: says what it's up to when asked by name"
	desc = "A crew member two tiles away asks the bot by its first name what it's doing. It answers the question - not a stock \"you called?\" - after about as long as the answer takes to type."
	layout = list(
		"#######",
		"#B.C..#",
		"#######")
	var/asked_at

/datum/bot_scenario/chat/asked_what_doing/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/chat/asked_what_doing/proc/ask()
	asked_at = world.time
	visitor_says("Hey [bot.first_name()], what are you doing?")

/datum/bot_scenario/chat/asked_what_doing/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(!length(lines))
		return BOT_GYM_PENDING
	if(lines[1] in GLOB.bot_name_called_lines)
		fail_reason = "answered its name but not the question: \"[lines[1]]\""
		return BOT_GYM_FAIL
	if(world.time - asked_at < 5)
		fail_reason = "answered in [(world.time - asked_at) / 10]s - nobody types that fast"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/chat/asked_as_a_pair
	name = "chat: a question put to two of them gets one answer"
	desc = "Two crew stand together and somebody four tiles off asks \"what are you up to?\", naming nobody. The nearer one answers it and the other leaves it to them. The user asked an engineer and an atmos tech just that, and neither said a word."
	layout = list(
		"##########",
		"#bB...C..#",
		"##########")
	time_limit = 15 SECONDS
	var/mob/living/carbon/human/other
	var/asked_at

/datum/bot_scenario/chat/asked_as_a_pair/post_spawn()
	..()
	other = second_bot(first_marker("b"), "Riley Pairbot")
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/chat/asked_as_a_pair/proc/ask()
	asked_at = world.time
	visitor_says("What are you up to?")

/datum/bot_scenario/chat/asked_as_a_pair/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(length(lines) > 1)
		fail_reason = "both answered: [english_list(lines)]"
		return BOT_GYM_FAIL
	if(!length(lines) || world.time < asked_at + 8 SECONDS)
		return BOT_GYM_PENDING
	if(!brain.in_conversation_with(visitor))
		fail_reason = "the one further off answered: \"[lines[1]]\""
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/chat/asked_as_a_pair/on_timeout()
	fail_reason = length(spoken()) ? "timed out" : "neither answered"
	return BOT_GYM_FAIL

/datum/bot_scenario/chat/not_meant_for_it
	name = "chat: stays out of talk that isn't for it"
	desc = "Two crew members talk to each other next to the bot, without its name. It doesn't chip in."
	layout = list(
		"#######",
		"#B.CN.#",
		"#######")
	time_limit = 12 SECONDS
	var/mob/living/carbon/human/bystander

/datum/bot_scenario/chat/not_meant_for_it/post_spawn()
	..()
	bystander = stand_in(first_marker("N"), "Robin Bystander")
	visitor.setDir(EAST)
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "I think the engine is running fine now."), 2 SECONDS)
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "Anyway, I should get back to work."), 6 SECONDS)

/datum/bot_scenario/chat/not_meant_for_it/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(length(lines))
		fail_reason = "butted in with \"[lines[1]]\""
		return BOT_GYM_FAIL
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/not_meant_for_it/on_timeout()
	return BOT_GYM_PASS

/datum/bot_scenario/chat/tags_along
	name = "chat: comes along when asked, until thanked"
	desc = "A crew member says \"follow me\" and walks down the corridor. The bot agrees, keeps up, and goes back to its own business when told thanks."
	layout = list(
		"###############",
		"#B.C.........G#",
		"###############")
	time_limit = 40 SECONDS
	var/thanked = FALSE

/datum/bot_scenario/chat/tags_along/post_spawn()
	..()
	gym_after(1 SECONDS, CALLBACK(src, PROC_REF(visitor_says), "Follow me."))
	gym_after(4 SECONDS, CALLBACK(src, PROC_REF(walk_on)))

/datum/bot_scenario/chat/tags_along/proc/walk_on()
	if(result != BOT_GYM_PENDING || QDELETED(visitor))
		return
	if(get_turf(visitor) == first_marker("G"))
		return
	visitor.setDir(EAST)
	step(visitor, EAST)
	gym_after(4, CALLBACK(src, PROC_REF(walk_on)))

/datum/bot_scenario/chat/tags_along/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(get_turf(visitor) != first_marker("G"))
		return BOT_GYM_PENDING
	if(!thanked)
		if(get_dist(bot, visitor) > 2)
			return BOT_GYM_PENDING //still catching up
		if(!istype(brain.current_goal, /datum/bot_goal/tag_along))
			fail_reason = "ended up beside them without ever agreeing to come"
			return BOT_GYM_FAIL
		thanked = TRUE
		visitor.setDir(get_dir(visitor, bot))
		visitor_says("Thanks, that's all.")
		return BOT_GYM_PENDING
	if(brain.state == BOT_STATE_WANDER && !brain.current_goal)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/small_talk
	name = "chat: two bots make small talk"
	desc = "One bot says something to the bot standing next to it, and gets an answer a moment later - one line each, not a stock reply on top."
	layout = list(
		"######",
		"#B.C.#",
		"######")
	var/datum/bot_brain/friend

/datum/bot_scenario/chat/small_talk/post_spawn()
	..()
	friend = new(visitor)
	friend.gym_run = src
	friend.gym_scripted = TRUE
	addtimer(CALLBACK(src, PROC_REF(open_up)), 2 SECONDS)

/datum/bot_scenario/chat/small_talk/proc/open_up()
	if(result == BOT_GYM_PENDING && !QDELETED(visitor))
		brain.make_small_talk(visitor)

/datum/bot_scenario/chat/small_talk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(length(lines) < 2)
		return BOT_GYM_PENDING
	if(length(lines) > 2)
		fail_reason = "[length(lines)] lines for one exchange: [jointext(lines, " / ")]"
		return BOT_GYM_FAIL
	// Give a stray extra reply a few seconds to turn up before calling it clean.
	if(world.time < start_time + 12 SECONDS)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/chat/asked_about_shuttle
	name = "chat: knows whether the shuttle's been called"
	desc = "Asked about the shuttle, the bot answers from what the shuttle is really doing, not with a stock line. It hasn't been called in the gym."
	layout = list(
		"#######",
		"#B.C..#",
		"#######")

/datum/bot_scenario/chat/asked_about_shuttle/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/chat/asked_about_shuttle/proc/ask()
	visitor_says("[bot.first_name()], has the shuttle been called?")

/datum/bot_scenario/chat/asked_about_shuttle/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in spoken())
		if(findtext(line, "ot called") || findtext(line, "called it") || findtext(line, "Not yet"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/lends_a_tool
	name = "chat: hands over a tool it has when asked"
	desc = "Somebody next to the bot asks if it's got a crowbar, and it has. It gets it out and sets it down for them."
	layout = list(
		"#####",
		"#BC.#",
		"#####")
	var/obj/item/crowbar/bar

/datum/bot_scenario/chat/lends_a_tool/post_spawn()
	..()
	bar = new(bot)
	bot.put_in_hands(bar)
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/chat/lends_a_tool/proc/ask()
	visitor_says("[bot.first_name()], got a crowbar I could borrow?")

/datum/bot_scenario/chat/lends_a_tool/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return isturf(bar.loc) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/where_are_you
	name = "chat: asked where it is, it says - not \"no idea\""
	desc = "Somebody asks the bot by name where it is, and it says the place it's in. The user asked a doctor ten times on the radio where he was, and got \"no idea, sorry\", \"yeah that's me\" and \"not sure where that is\"."
	layout = list(
		"#######",
		"#B.C..#",
		"#######")

/datum/bot_scenario/chat/where_are_you/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "[bot.first_name()], where are you?"), 2 SECONDS)

/datum/bot_scenario/chat/where_are_you/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(!length(lines))
		return BOT_GYM_PENDING
	var/place = get_area_name(bot, TRUE)
	if(findtext(lines[1], place))
		return BOT_GYM_PASS
	fail_reason = "said \"[lines[1]]\", not where it is ([place])"
	return BOT_GYM_FAIL

/datum/bot_scenario/chat/found_your_id
	name = "chat: told its lost ID's been found, it says it's its own and takes it back when it's dropped"
	desc = "The bot has no ID on it. Somebody says they've got its card, and drops it: it says the card's its own, picks it up and puts it on. A doctor whose card was left at the HoP's door answered \"no way\" to that twice."
	layout = list(
		"#######",
		"#B.C..#",
		"#######")
	time_limit = 30 SECONDS
	var/obj/item/card/id/card

/datum/bot_scenario/chat/found_your_id/post_spawn()
	..()
	brain.gym_scripted = FALSE //going back for its card is a duty of its own
	card = new(visitor)
	card.registered_name = bot.real_name
	card.assignment = "Assistant"
	visitor.put_in_hands(card)
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "Hey [bot.first_name()], I got your ID card."), 2 SECONDS)
	addtimer(CALLBACK(src, PROC_REF(drop_it)), 7 SECONDS)

/datum/bot_scenario/chat/found_your_id/proc/drop_it()
	if(QDELETED(visitor) || QDELETED(card) || card.loc != visitor)
		return
	log_line("visitor drops the card")
	visitor.dropItemToGround(card)

/datum/bot_scenario/chat/found_your_id/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return bot.get_idcard(FALSE) == card ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/coords_in_space
	name = "chat: out in space and asked its coordinates, it gives them"
	desc = "Out on a space tile with no gravity, somebody asks it by name for its coords. It answers with the numbers, as it gave them calling for help, not \"couldn't tell you\"."
	// Next to each other: the two space tiles drain the room's air in a second or two, and speech in a vacuum carries one tile (living/say(), "No screams
	// in space"): from two tiles off the question was never heard, and this failed on HEAD whenever the air had gone (since the tile atmos engine).
	layout = list(
		"#######",
		"#.CSBS#",
		"#######")

/datum/bot_scenario/chat/coords_in_space/setup()
	arena_area.has_gravity = FALSE

/datum/bot_scenario/chat/coords_in_space/post_spawn()
	..()
	bot.equip_to_slot_or_del(new /obj/item/clothing/mask/breath(bot), ITEM_SLOT_MASK)
	bot.equip_to_slot_or_del(new /obj/item/clothing/suit/space/eva(bot), ITEM_SLOT_OCLOTHING)
	bot.equip_to_slot_or_del(new /obj/item/clothing/head/helmet/space/eva(bot), ITEM_SLOT_HEAD)
	var/obj/item/tank/internals/emergency_oxygen/T = new(bot)
	bot.equip_to_slot_or_del(T, ITEM_SLOT_SUITSTORE)
	bot.internal = T
	bot.forceMove(first_marker("S")) //the spawn mark is floor
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "[bot.first_name()], coords?"), 2 SECONDS)

/datum/bot_scenario/chat/coords_in_space/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(!length(lines))
		return BOT_GYM_PENDING
	var/turf/T = get_turf(bot)
	var/static/regex/coords = regex("\\d+, \\d+")
	if(coords.Find(lines[1])) //it drifts as it speaks
		return BOT_GYM_PASS
	fail_reason = "said \"[lines[1]]\", not where it is ([T.x], [T.y])"
	return BOT_GYM_FAIL

/datum/bot_scenario/chat/just_its_name
	name = "chat: called by just its name with a question mark, it answers to it"
	desc = "Somebody says \"Sam?\" and nothing else. It answers \"Yeah?\", not \"Hm, not sure, honestly\"."
	layout = list(
		"#######",
		"#B.C..#",
		"#######")

/datum/bot_scenario/chat/just_its_name/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "[bot.first_name()]?"), 2 SECONDS)

/datum/bot_scenario/chat/just_its_name/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/list/lines = spoken()
	if(!length(lines))
		return BOT_GYM_PENDING
	if(lines[1] in GLOB.bot_question_reply_lines)
		fail_reason = "said \"[lines[1]]\" to its own name"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

// bot_talk_more.dm: the user's lines that got nothing or a shrug

/datum/bot_scenario/chat/gives_back_id
	name = "chat: told \"give me back my ID\" while carrying it, it hands it over"
	desc = "The bot has the visitor's ID card in its bag. The visitor says give it back; it sets it down for them. The user's \"give me back my pda\" got \"Mm.\"."
	layout = list(
		"#########",
		"#B.C....#",
		"#########")
	var/obj/item/card/id/card

/datum/bot_scenario/chat/gives_back_id/post_spawn()
	..()
	card = new(bot)
	card.registered_name = visitor.real_name
	SEND_SIGNAL(bot.back, COMSIG_TRY_STORAGE_INSERT, card, null, TRUE, TRUE)
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "give me back my id"), 2 SECONDS)

/datum/bot_scenario/chat/gives_back_id/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return (isturf(card.loc) && get_dist(card, bot) <= 1) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/chat/body_seen
	name = "chat: told somebody's dead with the body in sight, it calls Medical about it"
	desc = "A body on the floor in the room, and somebody says \"she's dead!\". The bot calls Medical to it on the radio. The user's \"she's dead!\" got nothing."
	layout = list(
		"#########",
		"#B.C..d.#",
		"#########")

/datum/bot_scenario/chat/body_seen/post_spawn()
	..()
	brain.gym_scripted = FALSE //call_for() keeps a scripted bot quiet
	var/mob/living/carbon/human/body = stand_in(first_marker("d"), "Robin Deadman")
	body.mind_initialize()
	body.death()
	var/mob/living/carbon/human/doctor = stand_in(first_marker("."), "Medbay Doctor")
	doctor.mind_initialize()
	doctor.mind.assigned_role = "Medical Doctor" //somebody to hear it
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "she's dead!"), 2 SECONDS)

/datum/bot_scenario/chat/body_seen/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	return bot_transcript_said("called for a medical") ? BOT_GYM_PASS : BOT_GYM_PENDING

// The one above failed in g85's full gym: another arena's Head of Personnel heard the bot call for a new ID (a gym bot has no card), and that
// call held back every other for five minutes: told "she's dead!" a second later, it called nobody (night 2026-12-06). Here the HoP's in the
// room, and the ID's asked for first.
/datum/bot_scenario/chat/body_seen/after_id_call
	name = "chat: told somebody's dead a moment after it asked the HoP for a new ID, it still calls Medical"
	desc = "As the one above, with a Head of Personnel in the room and the bot asking for a new ID first: that call is the HoP's, and the body is still called in to Medical."

/datum/bot_scenario/chat/body_seen/after_id_call/post_spawn()
	..()
	var/list/floors = markers["."]
	var/mob/living/carbon/human/hop = stand_in(floors[length(floors)], "Pat Personnel")
	hop.mind_initialize()
	hop.mind.assigned_role = "Head of Personnel" //somebody to hear the ID call
	call(brain, "call_for")(/datum/bot_request_kind/new_id, "HoP, I've lost my ID and I need a new one printed.")

/datum/bot_scenario/chat/body_seen/after_id_call/check()
	if(!bot_transcript_said("called for a new ID"))
		if(world.time > start_time + 3 SECONDS)
			fail_reason = "SETUP: the bot never called for a new ID (nothing tested)"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	return ..()

// The user's Captain round (2026-11-10): twenty killed, and "who's alive?" and "who's killing everyone?" on Common got no answer.

/// Three bodies, all last hurt by the visitor
/datum/bot_scenario/chat/massacre
	layout = list(
		"##########",
		"#B.C..123#",
		"##########")

/datum/bot_scenario/chat/massacre/post_spawn()
	..()
	visitor.mind_initialize()
	visitor.mind.assigned_role = "Captain"
	for(var/n in 1 to 3)
		var/mob/living/carbon/human/body = stand_in(first_marker("[n]"), "Body [n]")
		body.mind_initialize()
		body.mind.assigned_role = "Assistant"
		body.last_assailant = visitor.real_name
		body.death()
	if("bot_body_counts_at" in GLOB.vars) //by name: a build without the fix has no such thing
		GLOB.vars["bot_body_counts_at"] = 0

/datum/bot_scenario/chat/massacre/killer_asks
	name = "chat: the killer asks who's killing everyone, and is told \"you are\""
	desc = "Three bodies lie in the room, all last hurt by the visitor, who asks \"who's killing everyone?\". The bot tells them it's them."

/datum/bot_scenario/chat/massacre/killer_asks/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "who's killing everyone?"), 2 SECONDS)

/datum/bot_scenario/chat/massacre/killer_asks/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in spoken())
		var/lower = lowertext(line)
		if(findtext(lower, "you"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/chat/who_alive
	name = "chat: asked \"who's alive?\", it says it is, and where"
	desc = "A crew member asks \"who's alive?\". The bot answers that it is, and where it is."
	layout = list(
		"#######",
		"#B.C..#",
		"#######")

/datum/bot_scenario/chat/who_alive/post_spawn()
	..()
	addtimer(CALLBACK(src, PROC_REF(visitor_says), "who's alive?"), 2 SECONDS)

/datum/bot_scenario/chat/who_alive/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/where = lowertext(get_area_name(bot, TRUE))
	for(var/line in spoken())
		if(findtext(lowertext(line), where))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING


/// Bot Shift night2 run10, Jesse Okafor: another miner's kinetic bolt hit it for nothing, a goliath killed it a couple of minutes later, and its ghost said
/// "well lane killed me".
/datum/bot_scenario/ghost_blame
	name = "chat: a bot hit by somebody, then killed by a beast, doesn't blame the somebody"
	desc = "A crewman's hit lands on it, then a goliath's. How it died, as its ghost tells it, names nobody. The other way round, the crewman's hit last, it names the crewman."
	job = "Shaft Miner"
	time_limit = 5 SECONDS
	layout = list(
		"######",
		"#B.CG#",
		"######")
	var/mob/living/carbon/human/crewman
	var/mob/living/simple_animal/hostile/asteroid/goliath/beast

/datum/bot_scenario/ghost_blame/make_goal()
	return null

/datum/bot_scenario/ghost_blame/post_spawn()
	crewman = stand_in(first_marker("C"), "Lane Testman")
	beast = new(first_marker("G"))
	beast.toggle_ai(AI_OFF)

/datum/bot_scenario/ghost_blame/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 1 SECONDS)
		return BOT_GYM_PENDING
	log_combat(crewman, bot, "shot", "the kinetic force")
	log_combat(beast, bot, "attacked")
	var/list/how = brain.how_i_died()
	if(how[2])
		fail_reason = "its ghost would blame [how[2]], with the goliath's hit after theirs"
		return BOT_GYM_FAIL
	log_combat(crewman, bot, "punched")
	how = brain.how_i_died()
	if(how[2] != crewman.real_name)
		fail_reason = "with the crewman's hit last, its ghost would blame [how[2] || "nobody"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/ghost_blame/release_run()
	QDEL_NULL(beast)
	return ..()
