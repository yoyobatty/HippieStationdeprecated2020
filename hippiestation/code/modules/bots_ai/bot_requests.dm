// Calls for help: somebody says "medic to the bar!" on the radio, or "janitor, there's a spill in the hallway",
// or just "doctor, I need help" to one stood next to them - and whoever's job it is answers on the same channel
// and turns up.
//
//  - what was said is read for a trade (a medic, the janitor, an engineer) and for a place. A call with no place
//    in it is answered with "where are you?", unless whoever answers could tell anyway: the caller is stood
//    there saying it, or the call is a medical one and their suit sensors are on (the crew monitor's readout)
//  - the nearest of the right trade who is free takes it, says so, and goes. Something medical is worth
//    dropping everyday work for; a spill waits until the mopping in hand is done
//  - when they get there their ordinary rounds take over (goals/treat_patient.dm, janitor.dm, the engine
//    rounds): the call only decided who to see to first
//  - a bot called by name and asked to come somewhere ("Sam, come to the bar") goes, whatever its job
//  - bots make calls too: one that's hurt and has nothing to patch itself up with asks for a medic, one that
//    walks past a pool of blood mentions it to the janitor
//
// Security has had its own version of this for longer (on_heard_security_call(), goals/security_patrol.dm).
//
// Entry points: heard_call() from on_heard_speech() (bot_chatter.dm) for what's said; call_for() from any goal that needs somebody of another trade;
// maybe_ask_to_be_let_out() from process() (bot_brain.dm) and from the goals that can leave a bot shut in (acquire_tool.dm, disposals.dm,
// evacuate.dm); the answer_call duty (BOT_DUTY_URGENT, it interrupts) picks up a call nobody was free for; bot_forget_deleted_globals() (called from
// bot_brain.dm) sweeps the shared lists. The player's pathway: shout for a medic or the janitor on the radio, with where you are, and whoever's job
// it is says so and comes; stuck behind a door, ask to be let out, or press the door's request button.

/// How long a call stays worth answering.
#define BOT_REQUEST_LIFETIME (3 MINUTES)
/// How long somebody holding a door open for another waits for them to get any nearer before it lets the door go.
#define BOT_HOLD_PATIENCE (12 SECONDS)
/// The same person asking again within this is the same call.
#define BOT_REQUEST_REPEAT (30 SECONDS)
/// How long a call on the radio to open some doors is the call for those doors: anybody else coming to the same trouble within this has heard it
/// and doesn't make it again (call_for()). The same as the time a bot keeps quiet between its own calls.
#define BOT_LET_OUT_ASKED_FOR (2 MINUTES)
/// How soon a bot that held its tongue because the doors had been asked for looks again, in case nobody came.
#define BOT_LET_OUT_RECHECK (30 SECONDS)
/// The furthest a Security door can be from a patient shut in behind Security's doors and still be the door a doctor goes to ask to be let in at
/// (doorstep_nearest()). Any further and it's another part of Security altogether.
#define BOT_DOORSTEP_REACH 15
/// How long after a doctor has told the radio it can't get to somebody the next doctor that can't doesn't say it again.
#define BOT_CANT_REACH_SAID_FOR (10 MINUTES)

/// Open calls (/datum/bot_request), newest last. Expired ones are dropped as new ones are made, and once a minute (bot_forget_deleted_globals()).
GLOBAL_LIST_EMPTY(bot_requests)

/// A brain gone stayed on the requests it had set off for and given up on (failed_by): a hard delete
/datum/bot_brain/Destroy()
	for(var/datum/bot_request/R as anything in GLOB.bot_requests)
		LAZYREMOVE(R.failed_by, src)
	return ..()
/// One of each /datum/bot_request_kind, the most particular first (init_bot_request_kinds()).
GLOBAL_LIST_INIT(bot_request_kinds, init_bot_request_kinds())
/// Words that make a sentence with a trade in it a request for one.
GLOBAL_LIST_INIT(bot_request_words, list("need", "needed", "help", "please", "pls", "plz", "asap", "quick", "quickly", "hurry",
	"come", "send", "urgent", "requesting", "required", "wanted", "can you", "could you", "can someone", "can we get", "get over here"))

/// One of each kind of call (every /datum/bot_request_kind subtype), the most particular first.
/proc/init_bot_request_kinds()
	. = list()
	for(var/path in subtypesof(/datum/bot_request_kind))
		. += new path
	sortTim(., GLOBAL_PROC_REF(cmp_bot_request_precedence))

/// The more particular kinds are read first: "science, can you research stock parts" is a research request before it's a call for
/// upgrades somewhere, which asked where and got nowhere.
/proc/cmp_bot_request_precedence(datum/bot_request_kind/A, datum/bot_request_kind/B)
	return B.precedence - A.precedence

/datum/bot_request_kind
	/// What it's called in the log and the tallies: "medical", "janitor".
	var/name
	/// Job titles that answer it.
	var/list/jobs
	/// Enough by themselves to be a call ("medic!", "man down").
	var/list/strong_words
	/// The trade, which needs something more to be a call for it ("janitor, could you...", "engineer to the bar").
	var/list/role_words
	/// What a bot says on the channel as it takes the call and sets off.
	var/list/ack_lines = list("On my way.", "Coming.", "Be right there.", "On it.")
	/// Said on getting there, to whoever called.
	var/list/arrival_lines
	/// Whether everyday work is dropped for it at once.
	var/urgent = FALSE
	/// Whether whoever answers can see where the caller is from their suit sensors.
	var/reads_sensors = FALSE
	/// What a bot answering it says it's doing.
	var/doing = "answering a call"
	/// Whether the answerer walks to the spot as an errand of its own (answer_call), or only bears it in mind.
	var/walks_there = TRUE
	/// Whether what attend() says is the answer: there's no "On my way." / "Let me see." in front of it. The HoP asked for a new card or for
	/// access said "Let me see." and then "Ok give me a minute and i'll have a card for you" three seconds on, five times in ten minutes
	/// (Bot Shift fin1205c run1, Emery Haldane): two replies to one question.
	var/answers_itself = FALSE
	/// Whether it matters where the caller is (an order at the bar doesn't: the drink goes on the bar).
	var/needs_place = TRUE
	/// Whether it's still answered with the shuttle on its way, while there's time.
	var/during_evacuation = FALSE
	/// Read before kinds with less (init_bot_request_kinds()).
	var/precedence = 0

/// The words that name this kind of call - left out when the same line is read for a place ("I need a doctor"
/// doesn't mean Medbay).
/datum/bot_request_kind/proc/own_words()
	. = list()
	if(role_words)
		. += role_words
	if(strong_words)
		. += strong_words

/// What happens once the answerer is there (or, for a kind that doesn't walk there, once it has taken the call).
/datum/bot_request_kind/proc/attend(datum/bot_brain/bot, datum/bot_request/R)
	return

/// What the bot taking the call says to it.
/datum/bot_request_kind/proc/ack_for(datum/bot_brain/bot, datum/bot_request/R)
	return pick(ack_lines)

/datum/bot_request_kind/medical
	name = "medical"
	jobs = list("Medical Doctor", "Chief Medical Officer", "Paramedic", "Geneticist", "Virologist")
	// "I need heals", "can you heal me" went unheard in the user's round (round-09.55.24): only "need healing" was in.
	strong_words = list("medic", "man down", "need a doctor", "need a doc", "need medical", "im dying", "i'm dying", "bleeding out", "need healing", "paramedic", "need a medic",
		"heal me", "need heals", "need heal", "need a heal", "need healed", "need healed up", "heal pls", "heal please", "patch me up", "need patching up")
	role_words = list("doctor", "doc", "doctors", "medical", "cmo")
	arrival_lines = list("Alright, let's have a look at you.", "Hold still, let me see.", "Where does it hurt?")
	urgent = TRUE
	reads_sensors = TRUE
	doing = "answering a medical call"

/// There: the caller is its patient for two minutes and its medical round (goals/treat_patient.dm) sees to them first. A "mutadone" ask is a pill
/// from Genetics' bottle instead.
/datum/bot_request_kind/medical/attend(datum/bot_brain/bot, datum/bot_request/R)
	// "Anyone got mutadone?" (try_cure_mutation(), goals/self_heal.dm): a pill from Genetics' bottle, not a bandage
	if(R.detail == "mutadone" && bot.bring_mutadone_to(R.caller_ref?.resolve()))
		return
	bot.called_patient = R.caller_ref
	bot.called_patient_until = world.time + 2 MINUTES
	bot.continue_medical_round() //goals/treat_patient.dm

/datum/bot_request_kind/janitor
	name = "janitor"
	jobs = list("Janitor")
	strong_words = list("need a janitor", "janitor needed")
	role_words = list("janitor", "janny", "jannie", "custodian")
	ack_lines = list("On my way.", "I'll get the mop.", "Be there in a minute.", "On it.")
	doing = "going to clean something up"
	walks_there = FALSE //the mop and bucket first: the rounds do that, and go to the mess nearest the spot (pick_mess())

/// Notes the spot for pick_mess() to start from, and a wandering janitor starts its round now.
/datum/bot_request_kind/janitor/attend(datum/bot_brain/bot, datum/bot_request/R)
	bot.janitor_called_to = get_turf(R.place)
	bot.janitor_called_until = world.time + BOT_REQUEST_LIFETIME
	if(bot.state == BOT_STATE_WANDER)
		bot.continue_janitor_round() //goals/janitor.dm

/datum/bot_request_kind/engineer
	name = "engineer"
	jobs = list("Station Engineer", "Chief Engineer", "Atmospheric Technician")
	strong_words = list("hull breach", "breach in", "power is out", "powers out", "power's out", "no power in", "need an engineer", "engineer needed")
	role_words = list("engineer", "engineers", "engie", "engi", "ce", "atmos tech")
	arrival_lines = list("Right, what's the problem?", "What needs fixing?", "Engineering. What's up?")
	doing = "answering a call for an engineer"

/// Starts the engineering round (goals/setup_tesla_engine.dm), which finds the trouble the caller meant.
/datum/bot_request_kind/engineer/attend(datum/bot_brain/bot, datum/bot_request/R)
	bot.continue_engineering_round() //goals/setup_tesla_engine.dm

/// Called by name and asked to come somewhere. Nobody's trade: whoever was named.
/datum/bot_request_kind/summons
	name = "summons"
	strong_words = list("come to", "come over to", "get to", "get over to", "meet me", "need you in", "need you at", "can you come", "could you come")
	ack_lines = list("On my way.", "Sure, coming.", "Be right there.", "Alright, give me a minute.")
	arrival_lines = list("You wanted me?", "Here I am. What's up?", "What did you need?")
	doing = "going to see somebody who asked for me"

/// One call: who wants whom, and where.
/datum/bot_request
	var/datum/bot_request_kind/kind
	var/datum/weakref/caller_ref
	/// Put out on the radio and never got out (bot_radio.dm bot_offer_if_heard()): nobody knows of it to take it up. Kept till it lapses,
	/// so the caller doesn't make it again and again.
	var/unheard = FALSE
	/// Where to go, once that's known: the caller, or the place they named (an /area).
	var/atom/place
	/// When it was made, or last given a place: BOT_REQUEST_LIFETIME counts from here.
	var/made = 0
	/// The frequency it came over, for answering on - null for something said in person.
	var/radio_freq
	/// Shouted by somebody shut in with no radio, for whoever's in earshot (call_out_loud()): as good as urgent to them (free_for_call())
	var/shouted = FALSE
	/// The bot that has taken it; null again once it has given up on it.
	var/datum/bot_brain/taken_by
	/// Somebody has already asked the caller where they are.
	var/asked_where = FALSE
	/// Brains that set off for it and couldn't get there.
	var/list/failed_by
	/// For a summons: the one bot it's meant for.
	var/datum/bot_brain/only_for
	/// What was asked for, for the kinds that are orders (a /datum/bot_drink, a supply pack's type).
	var/detail
	/// Times whoever took it has tried and not managed.
	var/failures = 0

/// Whether it's still worth taking: not run out (BOT_REQUEST_LIFETIME), not a call that never got out over the radio, nobody who can still see to it
/// has it, and nobody has said "on it" (bot_claims.dm).
/datum/bot_request/proc/still_open()
	if(world.time > made + BOT_REQUEST_LIFETIME || unheard)
		return FALSE
	if(taken_by && (QDELETED(taken_by) || QDELETED(taken_by.owner) || taken_by.owner.stat != CONSCIOUS))
		taken_by = null //whoever had it is in no state to see it through
	if(player_claim) //somebody said "on it" (bot_claims.dm)
		var/mob/living/claimer = player_claim.resolve()
		if(claimer && claimer.stat == CONSCIOUS && world.time < claim_until)
			return FALSE
		player_claim = null
	return !taken_by

/// The prefix that puts a line on the channel something was heard on. In person: none.
/proc/bot_radio_prefix(radio_freq)
	if(!radio_freq)
		return ""
	if(radio_freq == FREQ_COMMON)
		return ";"
	var/channel = GLOB.reverseradiochannels["[radio_freq]"]
	var/token = channel ? GLOB.channel_tokens[channel] : null
	return token ? "[token] " : ";"

/// The station area somebody means by what they said, the nearest such to `near` - or null. `not_words` are left
/// out of it: "I need a doctor" doesn't mean Medbay.
/proc/bot_area_named(lower_msg, turf/near, list/not_words)
	var/asked
	for(var/word in GLOB.bot_place_words)
		if((word in not_words) || !bot_text_has_any(lower_msg, list(word)))
			continue
		if(!asked || length(word) > length(asked))
			asked = word
	if(!asked || !near)
		return null
	var/keyword = GLOB.bot_place_words[asked]
	var/area/best
	var/best_dist
	for(var/area_name in GLOB.teleportlocs)
		if(!findtext(area_name, keyword))
			continue
		var/area/AR = GLOB.teleportlocs[area_name]
		var/turf/spot = locate(/turf/open) in AR
		if(!spot || spot.z != near.z)
			continue
		var/dist = get_dist(near, spot)
		if(!best || dist < best_dist)
			best = AR
			best_dist = dist
	return best

/// Which kind of call a line is, if any. Summonses are only looked for in something said to a bot by name.
/proc/bot_request_kind_of(lower_msg, named, turf/near)
	var/list/found = bot_request_kinds_of(lower_msg, named, near)
	return length(found) ? found[1] : null

/// Every kind a line reads as, the most particular first. "Cargo, can we get some glass please?" is a call for Cargo and also, to a bot that's been
/// named, for Mining (glass is a material): the Cargo Technician it was said to heard the first, was none of its business, and answered "Wish I knew."
/proc/bot_request_kinds_of(lower_msg, named, turf/near)
	// Worked out once a tick for each line, place and named-or-not: every bot that hears a call asks this, all in the same tick for
	// a radio line, and it runs every kind's word lists (2026-11-11, a room of spammers: most of the server's time)
	var/static/list/memo = list()
	var/static/memo_time = -1
	if(memo_time != world.time)
		memo = list()
		memo_time = world.time
	var/key = "[named ? 1 : 0]|[near ? "[near.x],[near.y],[near.z]" : ""]|[lower_msg]"
	var/list/known = memo[key]
	if(!isnull(known))
		return known
	. = list()
	for(var/datum/bot_request_kind/K as anything in GLOB.bot_request_kinds)
		if(K.matches(lower_msg, named, near))
			. += K
	memo[key] = .

/// Whether a line is a call of this kind. A summons (no jobs) only counts when said to a bot by name.
/datum/bot_request_kind/proc/matches(lower_msg, named, turf/near)
	// "You need healing", said to a doctor, is about the doctor and not a call for one ("I need", "we need" are)
	if(jobs && bot_text_has_any(lower_msg, list("you need", "you're hurt", "youre hurt", "you look hurt")) && !bot_text_has_any(lower_msg, list("i need", "we need", "someone needs", "somebody needs", "he needs", "she needs", "they need")))
		return FALSE
	if(!jobs)
		return named && bot_text_has_any(lower_msg, strong_words)
	if(bot_text_has_any(lower_msg, strong_words))
		return TRUE
	if(!bot_text_has_any(lower_msg, role_words))
		return FALSE
	return bot_text_has_any(lower_msg, GLOB.bot_request_words) || bot_area_named(lower_msg, near, own_words())

/// Whether a bot hearing this has anything to do with it.
/datum/bot_request_kind/proc/heard_by(datum/bot_brain/bot, named)
	return jobs ? (bot.work_role() in jobs) : named

/// Whether a bot is one of those whose call this is.
/datum/bot_request_kind/proc/answered_by(datum/bot_brain/bot, datum/bot_request/R)
	return bot.work_role() in jobs

/// Where whoever answers walks to: the caller, or somewhere in the place they named.
/datum/bot_request_kind/proc/where_to_go(datum/bot_brain/bot, datum/bot_request/R)
	if(isarea(R.place))
		return bot.nearest_spot_in(R.place)
	return QDELETED(R.place) ? null : R.place

/// Anything more a call of this kind says that whoever answers will want (what was ordered): onto R.detail.
/datum/bot_request_kind/proc/read_details(datum/bot_request/R, lower_msg)
	return

/// A call somebody already has open that a new line from them belongs to.
/proc/bot_open_request_from(mob/living/talker, datum/bot_request_kind/kind)
	for(var/datum/bot_request/R as anything in GLOB.bot_requests)
		if(R.caller_ref?.resolve() != talker || world.time > R.made + BOT_REQUEST_LIFETIME)
			continue
		if(kind ? (R.kind == kind && world.time <= R.made + BOT_REQUEST_REPEAT) : !R.place)
			return R
	return null

/// When the crew's shared lists are next swept for what's been deleted.
GLOBAL_VAR_INIT(bot_globals_forget_time, 0)
/// Keeps the sweep going once the first bot has started it, with no bot left to: after a nuke there wasn't one.
GLOBAL_DATUM(bot_globals_forgetter, /datum/bot_globals_forgetter)

/// Keeps bot_forget_deleted_globals() going once the first bot has run it, with no bot left alive to: after a nuke there wasn't one.
/datum/bot_globals_forgetter/process()
	bot_forget_deleted_globals()

/// The crew's shared lists, once a minute: requests only went when a new one was made, so after a blast the doors one listed stayed
/// held; a door bolted open and blown up stayed its department's.
/proc/bot_forget_deleted_globals()
	if(!GLOB.bot_globals_forgetter)
		GLOB.bot_globals_forgetter = new
		START_PROCESSING(SSprocessing, GLOB.bot_globals_forgetter)
	if(world.time < GLOB.bot_globals_forget_time)
		return
	GLOB.bot_globals_forget_time = world.time + 1 MINUTES
	listclearnulls(GLOB.bot_requests) //one deleted the hard way while still listed
	for(var/datum/bot_request/R as anything in GLOB.bot_requests.Copy())
		if(world.time > R.made + BOT_REQUEST_LIFETIME)
			GLOB.bot_requests -= R
		else
			bot_forget_deleted_in(R)
	for(var/department in GLOB.bot_open_departments.Copy())
		var/datum/door = GLOB.bot_open_departments[department]
		if(QDELETED(door))
			GLOB.bot_open_departments -= department
	for(var/turf/T as anything in GLOB.bot_cable_breaks) // goals/repair_cables.dm
		var/list/info = GLOB.bot_cable_breaks[T]
		var/datum/bot_brain/claimant = info["claim"]
		if(claimant && QDELETED(claimant))
			info["claim"] = null

/// Opens a call from `talker` of this kind, over `radio_freq` (null: in person), at `place`, and drops the expired ones off the list.
/proc/bot_new_request(datum/bot_request_kind/kind, mob/living/talker, radio_freq, atom/place)
	for(var/datum/bot_request/old as anything in GLOB.bot_requests)
		if(world.time > old.made + BOT_REQUEST_LIFETIME)
			GLOB.bot_requests -= old
	var/datum/bot_request/R = new
	R.kind = kind
	R.caller_ref = WEAKREF(talker)
	R.radio_freq = radio_freq
	R.place = place
	R.made = world.time
	GLOB.bot_requests += R
	return R

/// Whether the caller's whereabouts are known without their saying: stood there talking, or on the suit sensors.
/proc/bot_caller_locatable(mob/living/talker, datum/bot_request_kind/kind, radio_freq)
	if(!radio_freq)
		return TRUE
	if(!kind.reads_sensors || !ishuman(talker))
		return FALSE
	var/mob/living/carbon/human/H = talker
	var/obj/item/clothing/under/uniform = H.w_uniform
	return istype(uniform) && uniform.has_sensor > NO_SENSORS && uniform.sensor_mode >= SENSOR_COORDS

/datum/bot_brain
	/// When this bot may next put a call of its own out.
	var/next_call_time = 0
	/// When it may next call for a new ID: its own clock, so a card asked about doesn't keep it from calling anybody else (call_for())
	var/next_new_id_call = 0
	/// Calls for a new ID made in a row without one coming, when the last was, and until when it doesn't ask again because the HoP said it
	/// couldn't make one (call_for()). Bot Shift fin1205c run1: Devon Whitfield, Sasha Brennan and Kai Lindqvist each called for a new ID every five
	/// minutes for the whole shift, six or seven times, with the same words and the HoP saying "Sorry, I couldn't get a card made" or nothing at all.
	var/new_id_asks = 0
	var/new_id_last_ask = 0
	var/no_new_id_until = 0
	/// A patient who called for a medic and this bot answered - seen to first (treat_patient/resolve_target()).
	var/datum/weakref/called_patient
	/// Until when called_patient is who it sees to first.
	var/called_patient_until = 0
	/// Where the janitor was last asked to come, and until when that's worth bearing in mind (pick_mess()).
	var/turf/janitor_called_to
	/// Until when janitor_called_to is where it starts.
	var/janitor_called_until = 0

/// Whether this bot could take a call of this kind right now.
/datum/bot_brain/proc/can_take_call(datum/bot_request/R)
	if(QDELETED(owner) || owner.stat != CONSCIOUS || owner.incapacitated() || R.unheard)
		return FALSE
	// Locked up: a doctor serving time in a cell said "Coming" to a call for a medic, and then "I can't get to you".
	if(owner.handcuffed || owner.bot_life_sentence || is_in_active_cell(owner))
		return FALSE
	if(R.only_for && R.only_for != src)
		return FALSE
	// Whose call it is can cost a route search (let_out/answered_by(): a door of theirs this bot can walk up to), and most of those asked
	// are on an errand that isn't dropped for it. What costs nothing is asked first, and again after, as a route search can take a tick or two.
	if(!R.only_for && (!free_for_call(R) || !R.kind.answered_by(src, R)))
		return FALSE
	if(!free_for_call(R))
		return FALSE
	// Shut in somewhere: nothing it can do from in here but for somebody in here with it. A cook shut in Port Bow Solar Maintenance took two
	// food orders and set off each time for a kitchen it had no way to (Bot Shift ev1204 run1, Jean Kovac).
	if(is_shut_in())
		var/turf/there = get_turf(R.place)
		if(!there || !LAZYACCESS(shut_in_region, there))
			// Not a tile of the room, but one with a machine on it that the room's tiles reach to: a sleeper, a cryo tube, a locker with somebody
			// shut in it. Asked for heals from inside a sleeper in the same shut-in room, nobody in there took it up (Bot Gym, "call: somebody in a
			// sleeper asking for heals gets it run" failing since the shut-in rule: the machine's own tile isn't open floor, so it was never in the region).
			var/within = FALSE
			if(there)
				for(var/turf/beside as anything in get_adjacent_open_turfs(there))
					if(LAZYACCESS(shut_in_region, beside))
						within = TRUE
						break
			if(!within)
				return FALSE
	return TRUE

/// The rest of can_take_call(), none of which costs anything: its own arena, not given up on already, somewhere to go, and free to go.
/datum/bot_brain/proc/free_for_call(datum/bot_request/R)
	if(gym_run)
		var/mob/living/who = R.caller_ref?.resolve()
		if(!who || get_area(who) != get_area(owner))
			return FALSE //a Bot Gym bot only hears its own arena
	if(src in R.failed_by)
		return FALSE
	var/turf/there = get_turf(R.place)
	if(!R.place || (there && there.z != owner.z && !isarea(R.place)))
		return FALSE
	if(bot_staying_aboard(owner) || !EMERGENCY_IDLE_OR_RECALLED)
		if(!R.kind.during_evacuation || !bot_time_to_let_people_out())
			return FALSE //the shuttle comes first
		if(state == BOT_STATE_WANDER || istype(current_goal, /datum/bot_goal/evacuate))
			return TRUE
	if(state == BOT_STATE_WANDER)
		return TRUE
	if(state != BOT_STATE_GOAL || !current_goal || !R.kind.walks_there)
		return state == BOT_STATE_GOAL && !R.kind.walks_there
	// Called for out loud by somebody in earshot (call_out_loud(): shut in with no radio) is as good as urgent: a person asked to their face
	// stops what they're about. An officer at its ID post heard a cook shut in a cell ask for the door twice and stood on (gym, 2026-12-05).
	if(!R.kind.urgent && !R.only_for && !R.shouted)
		return FALSE
	if(R.shouted && !R.kind.urgent && owner.pulling)
		return FALSE //not with somebody in hand to walk somewhere: that first
	// Dropped for it: everyday work, a stroll, a drink. Not somebody else's emergency. Nor the sleeper it's running for somebody. A doctor left a
	// patient in crit in the sleeper for a call from somebody on 87 health, and the patient died in there (Bot Shift night8 run4, Terry Mwangi).
	var/datum/bot_goal/G = suspended_goal || current_goal
	if(istype(G, /datum/bot_goal/answer_call) || istype(G, /datum/bot_goal/revive_patient) || istype(G, /datum/bot_goal/escort_to_sleeper) || istype(G, /datum/bot_goal/treat_patient) || istype(G, /datum/bot_goal/evacuate) || istype(G, /datum/bot_goal/run_sleeper))
		return FALSE
	return G.lawful

/// Takes the call: says so on the channel it came over, and sets off (or bears it in mind).
/datum/bot_brain/proc/take_call(datum/bot_request/R)
	if(R.kind.walks_there)
		if(state == BOT_STATE_GOAL)
			drop_goals("somebody's calling for [R.only_for ? "me" : "a [R.kind.name]"]")
		if(!assign_goal(new /datum/bot_goal/answer_call(R)))
			LAZYOR(R.failed_by, src)
			return FALSE
		// No way there: the walk's first step finds that out inside assign_goal(), and the goal is given up (on_give_up(): "I can't get to you")
		// before it comes back. The call isn't this bot's then: it went on to mark it taken (so nobody else ever came for it, and still_open()
		// said no) and to say "On my way to Secondary Starboard Maintenance for Jamie." a moment after "Can't get in there" (Skyler Voss, Medical
		// Doctor, four times for the one man, Bot Shift fin1205c run12).
		if(src in R.failed_by)
			return FALSE
	R.taken_by = src
	LAZYADD(R.takers, owner.real_name) //goals/team_repairs.dm
	var/mob/living/who = R.caller_ref?.resolve()
	bot_log(src, "taking a [R.kind.name] call from [who || "somebody"] ([isarea(R.place) ? "[R.place]" : get_area_name(R.place, TRUE)])")
	if(who != owner && !R.kind.answers_itself)
		say_ack_after_typing(R, bot_radio_prefix(R.radio_freq) + R.kind.ack_for(src, R)) //bot_claims.dm: not if somebody else has it by then
	if(!R.kind.walks_there)
		R.kind.attend(src, R)
	return TRUE

/// Hands a call to whoever of the right trade is nearest and free. Nobody: it stays open for the first to come free.
/proc/bot_offer_request(datum/bot_request/R)
	if(!R.still_open() || !R.place || R.unheard)
		return
	bot_doctors_note_call(R) //goals/walk_in_clinic.dm
	if(bot_ai_take_request(R)) //the AI first, when it can do it from the core (bot_claims.dm)
		return
	if(R.kind.team_call && ishuman(R.caller_ref?.resolve())) //every free engineer and a couple of helpers (goals/team_repairs.dm). Not for Poly's "breach!"
		bot_offer_team(R)
		return
	var/turf/there = isarea(R.place) ? null : get_turf(R.place)
	var/list/candidates = list() //brain -> how far it is
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(QDELETED(B) || QDELETED(B.owner) || !B.can_take_call(R))
			continue
		candidates[B] = there ? get_dist(B.owner, there) : 0
	// The nearest first. One that finds there's no way to them doesn't take it (take_call() says FALSE): the next nearest is asked, as a
	// doctor with a way in is as good as one without. The nearest used to be the only one asked, and it left the call marked as taken.
	while(length(candidates))
		var/datum/bot_brain/best
		for(var/datum/bot_brain/B as anything in candidates)
			if(!best || candidates[B] < candidates[best])
				best = B
		candidates -= best
		if(QDELETED(best) || QDELETED(best.owner) || !R.still_open())
			continue
		if(best.take_call(R))
			return

/// Something a bot heard that might be a call. TRUE if it was one (answered or not): nothing else to say to it.
/datum/bot_brain/proc/heard_call(mob/living/talker, lower_msg, radio_freq, named)
	var/turf/here = get_turf(talker)
	if(!here)
		return FALSE
	// The answer to "where are you?".
	var/datum/bot_request/waiting = bot_open_request_from(talker, null)
	if(waiting)
		var/area/told = bot_area_named(lower_msg, here, waiting.kind.own_words())
		if(!told)
			return FALSE
		waiting.place = told
		waiting.made = world.time
		bot_offer_request(waiting)
		return TRUE
	var/list/kinds = bot_request_kinds_of(lower_msg, named, here)
	if(!length(kinds))
		return FALSE
	// Only those whose call it is have anything to do with it (and for a summons, only whoever was named). A line that reads as more than one
	// trade's call is the call of the first trade this one is in.
	var/datum/bot_request_kind/kind = kinds[1]
	if(!kind.heard_by(src, named))
		kind = null
		for(var/datum/bot_request_kind/other as anything in kinds)
			if(other.jobs && other.heard_by(src, named))
				kind = other
				break
		if(!kind)
			return FALSE
	var/datum/bot_request/R = bot_open_request_from(talker, kind)
	if(R)
		return TRUE //heard it already (another bot's ears, or the same shout twice)
	var/atom/place = kind.needs_place ? bot_area_named(lower_msg, here, kind.own_words()) : talker
	if(!place && bot_caller_locatable(talker, kind, radio_freq))
		place = talker
	R = bot_new_request(kind, talker, radio_freq, place)
	kind.read_details(R, lower_msg)
	if(!kind.jobs)
		R.only_for = src
	if(!place)
		R.asked_where = TRUE
		say_after_typing(bot_radio_prefix(radio_freq) + pick("Where are you?", "Where?", "Whereabouts?"))
		return TRUE
	// A beat for everyone to have heard it, then the nearest free one answers.
	addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_offer_request), R), rand(8, 20))
	return TRUE

/// Puts a call out over the radio for somebody of another trade: says the line, and has it answered like anyone's.
/datum/bot_brain/proc/call_for(kind_type, line, detail)
	// Shut in is asked about on its own clock: one call for a medic used to keep a prisoner let out at the end of their sentence quiet
	// for five minutes about the Brig door they couldn't open, and they bled to death behind it (play5f run6).
	var/let_out = ispath(kind_type, /datum/bot_request_kind/let_out)
	var/new_id = ispath(kind_type, /datum/bot_request_kind/new_id)
	// A call for a new ID goes on its own clock, as being shut in does: one asked for a second before kept a bot from calling Medical about
	// a body it was told of in front of it (gym, night 2026-12-06), and on the station five to twenty minutes of no call for anything. Other
	// calls still hold back an ID call.
	var/wait_until = let_out ? next_let_out_call : (new_id ? max(next_new_id_call, next_call_time) : next_call_time)
	if(world.time < wait_until || gym_scripted || QDELETED(owner) || owner.stat != CONSCIOUS || gone_loud())
		return FALSE
	if(new_id && world.time < no_new_id_until)
		return FALSE //the HoP told it no card could be made: asking again in five minutes was the same question to the same answer
	var/datum/bot_request_kind/kind = locate(kind_type) in GLOB.bot_request_kinds
	if(!kind || bot_open_request_from(owner, kind))
		return FALSE
	// Nobody to hear it: no point saying it.
	var/anyone = !length(kind.jobs)
	for(var/mob/living/carbon/human/H in GLOB.alive_mob_list)
		if(anyone)
			break
		if(H != owner && H.stat == CONSCIOUS && (H.mind?.assigned_role in kind.jobs))
			anyone = TRUE
	if(!anyone)
		return FALSE
	// At a requests console: its button, not the radio (goals/station_requests.dm)
	if(!let_out && try_console_request(kind_type))
		next_call_time = world.time + 5 MINUTES
		return TRUE
	// No radio that works (no headset, or its last call went unanswered: bot_radio.dm): no shouting into it. Shut in, the door's request.
	if(!radio_works())
		if(let_out)
			next_let_out_call = world.time + 1 MINUTES
			return press_door_request() || call_out_loud(kind, line, detail)
		return FALSE
	// Somebody has asked for these doors a moment ago: a person who hears that doesn't ask again. Five officers stood outside one cuffed cook's
	// room each radioed "Kitchen, open up please: I've got Terry Mwangi cuffed in there and my ID won't get me in." every two minutes: twelve
	// calls in five minutes for one door (Bot Shift fin1205c run4). It looks again in half a minute, in case nobody came.
	if(let_out && let_out_already_asked(detail))
		next_let_out_call = world.time + BOT_LET_OUT_RECHECK
		bot_log(src, "somebody has already called about [length(detail)] of those doors: not calling again")
		return FALSE
	if(let_out)
		next_let_out_call = world.time + 2 MINUTES
		next_call_time = max(next_call_time, world.time + 1 MINUTES)
	else if(new_id)
		// Five minutes, then ten, then twenty for each after: somebody who's asked the HoP twice and still hasn't a card stops pestering for a while.
		if(world.time > new_id_last_ask + 30 MINUTES)
			new_id_asks = 0
		next_new_id_call = world.time + 5 MINUTES * (1 << min(new_id_asks, 2))
		new_id_asks++
		new_id_last_ask = world.time
	else
		next_call_time = world.time + 5 MINUTES
	var/datum/bot_request/R = bot_new_request(kind, owner, FREQ_COMMON, kind.walks_there ? owner : get_turf(owner))
	R.detail = detail
	// The prefix is this proc's to add: a line that came with its own went out as ";;Chem, any healing pills going?", and say()
	// takes only the first, so the crew around heard the second one said out loud (2026-11-10).
	if(copytext(line, 1, 2) == ";")
		line = copytext(line, 2)
	var/said_at = world.time
	bot_say(owner, ";[line]")
	bot_log(src, "called for a [kind.name]: \"[line]\"")
	//bot_radio.dm: offered once it's had time to be heard, if it was
	addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_offer_if_heard), R, owner, said_at), rand(25, 50))
	return TRUE

/// Whether somebody else has called on the radio for one of these doors (call_for(), a list of them) within BOT_LET_OUT_ASKED_FOR, and the call
/// got out and hasn't been taken off the books: whoever's coming for it opens them for this bot as well.
/datum/bot_brain/proc/let_out_already_asked(list/doors)
	if(!islist(doors) || !length(doors))
		return FALSE
	for(var/datum/bot_request/R as anything in GLOB.bot_requests)
		if(!istype(R.kind, /datum/bot_request_kind/let_out) || R.unheard || world.time > R.made + BOT_LET_OUT_ASKED_FOR || !islist(R.detail))
			continue
		if(R.caller_ref?.resolve() == owner)
			continue
		for(var/door in doors)
			if(door in R.detail)
				return TRUE
	return FALSE

/// Shut in with no radio and no airlock's request to press (a Brig cell, its headset in the locker with the rest of its things): the call out
/// loud, for whoever's in earshot, and the nearest of them who can take it does. Nobody in earshot: it's said, and nothing's on the books.
/// Ollie Strand, shut in MetaStation's Cell 1 with its headset taken, said nothing for the last 21 minutes of the shift (Bot Shift ev1204 run6).
/datum/bot_brain/proc/call_out_loud(datum/bot_request_kind/kind, line, detail)
	if(copytext(line, 1, 2) == ";")
		line = copytext(line, 2)
	bot_say(owner, line)
	bot_log(src, "no radio: called out loud for a [kind.name]: \"[line]\"")
	var/datum/bot_request/R = bot_new_request(kind, owner, null, owner)
	R.detail = detail
	R.shouted = TRUE
	var/datum/bot_brain/best
	var/best_dist
	for(var/mob/living/carbon/human/H in get_hearers_in_view(7, owner))
		var/datum/bot_brain/B = H.bot_brain
		if(H == owner || !B || QDELETED(B) || !B.can_take_call(R))
			continue
		var/dist = get_dist(H, owner)
		if(!best || dist < best_dist)
			best = B
			best_dist = dist
	if(!best?.take_call(R))
		GLOB.bot_requests -= R //nobody heard it to remember it: asked again in a minute
	return TRUE

// ---------------------------------------------------------------------------------------------
// Picking calls up later
// ---------------------------------------------------------------------------------------------

/// A call nobody was free for when it came in, picked up by the first of the right trade to come free.
/datum/bot_duty/answer_call
	name = "calls for help"
	tier = BOT_DUTY_URGENT
	priority = 60
	interval_min = 30
	interval_max = 60
	interrupts = TRUE

/// The nearest open call this bot could take now, or null.
/datum/bot_duty/answer_call/proc/call_for_bot(datum/bot_brain/bot)
	var/datum/bot_request/best
	var/best_dist
	for(var/datum/bot_request/R as anything in GLOB.bot_requests)
		if(!R.still_open() || !R.place || !bot.can_take_call(R))
			continue
		var/dist = isarea(R.place) ? 0 : get_dist(bot.owner, R.place)
		if(!best || dist < best_dist)
			best = R
			best_dist = dist
	return best

/// Picks up a call nobody was free for when it came in.
/datum/bot_duty/answer_call/try_start(datum/bot_brain/bot)
	if(!length(GLOB.bot_requests))
		return FALSE
	var/datum/bot_request/R = call_for_bot(bot)
	return R ? bot.take_call(R) : FALSE

/// Whether there's an open call to walk to that this bot could take: it drops everyday work for an urgent one.
/datum/bot_duty/answer_call/should_interrupt(datum/bot_brain/bot)
	if(!length(GLOB.bot_requests))
		return FALSE
	var/datum/bot_request/R = call_for_bot(bot)
	return R && R.kind.walks_there

// ---------------------------------------------------------------------------------------------
// Going
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/answer_call
	lawful = TRUE
	var/datum/bot_request/request

/datum/bot_goal/answer_call/New(datum/bot_request/R)
	. = ..()
	request = R
	doing = R.kind.doing

/// Where to go: the caller, or somewhere in the place they named (the kind's where_to_go()).
/datum/bot_goal/answer_call/resolve_target(datum/bot_brain/bot)
	target = request.kind.where_to_go(bot, request)

/// Walk there and attend. For a doctor called to Security's Brig with its doors shut to it: to the nearest door, to ask to be let in first
/// (ask_let_in).
/datum/bot_goal/answer_call/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/answer_call/S = new
	S.steps = list()
	// Somebody kept in the Brig for a doctor (goals/security_medevac.dm): to the Security door nearest them, to be let in. Doctors'
	// IDs don't open it, and a call there used to get "Can't get in there, sorry".
	if(istype(request.kind, /datum/bot_request_kind/medical) && target && bot_department_of(get_area(target)) == "security" && !bot.can_walk_lawfully_to(target))
		var/turf/door_step = bot.doorstep_nearest(target, "security")
		if(door_step)
			var/datum/bot_step/move_to/to_door = new
			to_door.step_target = door_step
			S.steps += list(to_door, new /datum/bot_step/paced/ask_let_in())
	S.steps += list(new /datum/bot_step/move_to(), new /datum/bot_step/attend_call())
	return list(S)

/// The bit of corridor outside the department's airlock nearest to A, if there's one within BOT_DOORSTEP_REACH of it. Skyler Voss, a doctor, was
/// called to Elliot Mbeki down in cuffs inside MetaStation's Customs; the way to Customs' own door wasn't one it could plan, so the search took the
/// next Security door it could walk to: Medbay's own checkpoint, forty tiles from Customs. It stood in Medbay Storage radioing "Security, I'm at your
/// door for the prisoner. Let me in?" at a door nobody was behind for 75 seconds, then gave the call up, and went on to the same at other calls
/// (Bot Shift fin1205c run12). A door that far from the patient is nothing to do with them: no door, and the call is given up at once.
/datum/bot_brain/proc/doorstep_nearest(atom/A, department)
	var/list/spots = list()
	for(var/obj/machinery/door/airlock/D as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(QDELETED(D) || D.z != owner.z || istype(D, /obj/machinery/door/airlock/external) || bot_department_of(get_area(D)) != department)
			continue
		if(get_dist(D, A) > BOT_DOORSTEP_REACH)
			continue
		for(var/direction in GLOB.cardinals)
			var/turf/T = get_step(D, direction)
			if(isopenturf(T) && bot_department_of(get_area(T)) != department && !is_blocked_turf(T, TRUE))
				spots[T] = get_dist(D, A)
	for(var/tries in 1 to 4) //nearest first; a route search each
		var/turf/nearest
		for(var/turf/T as anything in spots)
			if(!nearest || spots[T] < spots[nearest])
				nearest = T
		if(!nearest)
			return null
		spots -= nearest
		if(can_walk_lawfully_to(nearest))
			return nearest
	return null

/// At a door it can't open with somebody inside to see to: asks to be let in, and waits for it to open
/datum/bot_step/paced/ask_let_in
	max_clicks = 6
	/// When it stops waiting at the door.
	var/until = 0
	/// When it last asked on the radio.
	var/asked_at = -INFINITY

/datum/bot_step/paced/ask_let_in/start(datum/bot_brain/bot)
	until = world.time + 75 SECONDS
	return TRUE

/// Asks on the radio every 25 seconds, and waits for a door to open.
/datum/bot_step/paced/ask_let_in/do_click(datum/bot_brain/bot)
	if(world.time > until)
		return FALSE
	for(var/obj/machinery/door/airlock/D in range(1, bot.owner))
		if(!D.density)
			return FALSE //open: in
	if(world.time > asked_at + 25 SECONDS)
		asked_at = world.time
		bot.say_after_typing(pick(";Security, I'm at your door for the prisoner. Let me in?", ";Doctor here, at Security's door. Can someone let me in?"))
	wait_for = 10
	return TRUE

/// A door open: it's in on this call, the door held open for it for 20 seconds though its own ID doesn't open it (let_in_door_now(), bot_doors.dm).
/datum/bot_step/paced/ask_let_in/finish(datum/bot_brain/bot)
	for(var/obj/machinery/door/airlock/D in range(1, bot.owner))
		if(!D.density)
			// Held open for it: its way in on this call, for a little, though its own ID doesn't open it (let_in_door_now(), bot_doors.dm).
			// Its lawful route counted a door like that as shut (no tailgating): two doctors at Hippie's Labor Shuttle door found the
			// door open and no way through it, and went (Bot Shift bugs1112base, run5).
			bot.let_in_door = REF(D)
			bot.let_in_until = world.time + 20 SECONDS
			return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// There: the call comes off the list and its kind's attend() sees to what it was for.
/datum/bot_goal/answer_call/on_success(datum/bot_brain/bot)
	GLOB.bot_requests -= request
	request.kind.attend(bot, request)

/// Couldn't get there: says so, and leaves it for somebody who can.
/datum/bot_goal/answer_call/on_give_up(datum/bot_brain/bot)
	LAZYOR(request.failed_by, bot)
	if(request.taken_by == bot)
		request.taken_by = null
	var/mob/living/who = request.caller_ref?.resolve()
	if(who && who != bot.owner)
		// A doctor that can't get to somebody asks for them to be brought out, and whoever can get to them does once they're
		// down (goals/carry_casualty.dm)
		if(istype(request.kind, /datum/bot_request_kind/medical) && ishuman(who) && who.stat != DEAD)
			bot_note_stranded(who)
			// Said once for them: Jamie Novak called every five minutes from Secondary Starboard Maintenance, and the doctor said "I can't get to you.
			// Can somebody bring them out to Medbay?" (or one of the other two ways of saying it) each time, four times in twenty minutes; Remy
			// Thackeray and Frankie Dunmore from the Brig the same (Bot Shift fin1205c run12). Whoever hears it has heard it.
			var/datum/weakref/stranded = WEAKREF(who)
			var/said_at = GLOB.bot_stranded_asked[stranded]
			if(said_at && world.time < said_at + BOT_CANT_REACH_SAID_FOR)
				return
			GLOB.bot_stranded_asked[stranded] = world.time
			bot.say_after_typing(bot_radio_prefix(request.radio_freq) + pick("I can't get to you. Can somebody bring them out to Medbay?", "Can't get in there. Somebody with access, bring them to Medbay?", "No way through to you from here. Can anyone get them out to us?"))
			return
		bot.say_after_typing(bot_radio_prefix(request.radio_freq) + pick("I can't get to you.", "Can't get in there, sorry.", "No way through to you from here."))

/datum/bot_strategy/answer_call/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/// There: a word to whoever called, if they're about.
/datum/bot_step/attend_call/execute(datum/bot_brain/bot)
	var/datum/bot_goal/answer_call/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	var/mob/living/who = G.request.caller_ref?.resolve()
	if(who && who != bot.owner && who.stat == CONSCIOUS && length(G.request.kind.arrival_lines) && (who in view(6, bot.owner)))
		bot.owner.face_atom(who)
		bot_say(bot.owner, pick(G.request.kind.arrival_lines))
	return GOAL_STEP_SUCCESS

/// Somewhere to stand in an area: the open floor nearest the bot that isn't a doorway.
/datum/bot_brain/proc/nearest_spot_in(area/A)
	var/turf/best
	var/best_dist
	for(var/turf/open/T in A)
		if(T.z != owner.z || T.density || is_blocked_turf(T, TRUE) || (locate(/obj/machinery/door) in T))
			continue
		var/dist = get_dist(owner, T)
		if(!best || dist < best_dist)
			best = T
			best_dist = dist
	return best

// ---------------------------------------------------------------------------------------------
// Shut in somewhere
// ---------------------------------------------------------------------------------------------

/// A bot shut in a room its ID doesn't open (it answered a call in there, or followed somebody, and the door has
/// shut): it asks over the radio to be let out, and anybody whose ID opens one of the room's doors comes and opens
/// it. A player saying "can someone let me out" gets the same, with the doors nearest them.
/datum/bot_request_kind/let_out
	name = "locked in"
	jobs = list()
	ack_lines = list("On my way to let you out.", "Hang on, I'll get the door.", "Coming - give me a minute.", "I'll come and open it.")
	// No arrival line: "Door's open." was said on getting there, before the door was tried. A word once it has opened (attend()).
	doing = "going to let somebody out"
	needs_place = FALSE
	during_evacuation = TRUE

/// "Let me out", "open the door", "open genetics": a person asking for a door. Not "is medbay open?", which asks whether it's open for business.
/datum/bot_request_kind/let_out/matches(lower_msg, named, turf/near)
	if(bot_text_has_any(lower_msg, list("let me out", "let me in", "let me into", "let me through", "locked in", "shut in", "stuck in", "trapped in", "open the door", "open this door", "get the door", "door open", "please open", "open please", "open up", "can someone open", "could someone open", "can you open", "could you open", "somebody open", "someone open", "unlock the door", "need in", "need to get in")))
		return TRUE
	// "Open genetics", "genetics, open up": a door and a place in the one line. Not "is medbay open?", which asks whether it's open for business
	// (a doctor took it for somebody wanting a door opened and said nothing).
	if(copytext(lower_msg, 1, 4) == "is " || copytext(lower_msg, 1, 5) == "are " || copytext(lower_msg, 1, 7) == "isn't ")
		return FALSE
	return bot_text_has_any(lower_msg, list("open")) && !!bot_area_named(lower_msg, near)

/// Everybody hears it: whoever has a way to the door takes it (answered_by()).
/datum/bot_request_kind/let_out/heard_by(datum/bot_brain/bot, named)
	return TRUE

/// A person asking: the doors around them that they can't open themselves.
/datum/bot_request_kind/let_out/read_details(datum/bot_request/R, lower_msg)
	var/mob/living/who = R.caller_ref?.resolve()
	if(!who)
		return
	var/list/doors = list()
	for(var/obj/machinery/door/airlock/D in range(12, who))
		if(D.density && !D.allowed(who))
			doors += D
	R.detail = doors

/// How many open tiles there have to be beyond a door, on the side away from whoever's calling, for it to be a way out and not a cupboard.
#define BOT_ROOM_BEYOND_TILES 4

/// Whether there's somewhere to go on the far side of this door from `who`: four tiles of open floor, not a one-tile alcove behind a windoor
/// (the Cargo Bay's "Firefighting equipment", which a colleague opened to let the HoS out of the room, bm5_after_1 run11: the walk out went
/// into the alcove). The room's own door is in the list a call carries.
/proc/bot_room_beyond(obj/machinery/door/D, atom/who)
	var/turf/at = get_turf(D)
	if(!at || !who)
		return TRUE
	var/turf/far
	var/far_dist = -1
	for(var/d in GLOB.cardinals)
		var/turf/T = get_step(at, d)
		if(!T || T.density || !isopenturf(T))
			continue
		var/dist = get_dist(T, who)
		if(dist > far_dist)
			far_dist = dist
			far = T
	if(!far)
		return FALSE
	var/list/queue = list(far)
	var/list/seen = list()
	seen[far] = TRUE
	var/next_up = 1
	while(next_up <= length(queue) && length(queue) < BOT_ROOM_BEYOND_TILES)
		var/turf/T = queue[next_up++]
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || next == at || seen[next] || next.density || !isopenturf(next))
				continue
			seen[next] = TRUE
			queue += next
	return length(queue) >= BOT_ROOM_BEYOND_TILES

/// The door of the caller's room this bot would open: one its ID opens, that it can walk up to, and that leads somewhere (bot_room_beyond()).
/datum/bot_request_kind/let_out/proc/door_for(datum/bot_brain/bot, datum/bot_request/R)
	var/mob/living/who = R.caller_ref?.resolve()
	// Not a prisoner out of their cell, whoever's asking: being booked, or serving with the timer running. An officer let a prisoner out of
	// Cell 3 the moment the timer started, on the call they'd made while being booked (fin1205b run6, Sam Delacroix).
	if(ishuman(who) && (bot.brigged_by_another(who) || bot.is_in_active_cell(who)))
		return null
	for(var/obj/machinery/door/D as anything in R.detail)
		if(!helper_opens(bot, D) || !bot_room_beyond(D, who))
			continue
		// Another door on the same tile, shut as well: a firelock come down under an airlock on an alarm. Opened with it (attend()), or
		// that's no way through. The Captain opened Shared Engineering Storage's airlock for an assistant with the firelock on it still
		// down, and the walk out had no way past it (Bot Shift watch6 run12, Kai Lindqvist; the Bot Watch's shut_in).
		var/blocked = FALSE
		for(var/obj/machinery/door/other in get_turf(D))
			if(other != D && other.density && !helper_opens(bot, other))
				blocked = TRUE
				break
		if(blocked)
			continue
		// By its own doors (strict): shut in itself, a door somebody had left open counted as its way, and was shut by the time it got there.
		// A clown that had broken into Port Engineering said "I've got Rowan's door" and gave it up at the first door, 0.7 s later (Bot
		// Shift blockers5 run3, Uncool Ulrich).
		if(!D.density || bot.can_walk_lawfully_to(D, strict = TRUE))
			return D
	return null

/// Whether this bot could get door D open for somebody: its ID or its tools, and the state the door's in (door_for()).
/datum/bot_request_kind/let_out/proc/helper_opens(datum/bot_brain/bot, obj/machinery/door/D)
	if(QDELETED(D))
		return FALSE
	// A firelock come down on an alarm (maybe_ask_to_be_let_out()): anybody with a crowbar on them pries it, power or none
	// (try_to_crowbar()), not into a fire
	var/obj/machinery/door/firedoor/F = D
	if(istype(F))
		return !F.density || (!F.welded && bot.can_eventually_provide_tool(/obj/item/crowbar) && !bot.firelock_too_hot(F))
	if(!D.hasPower() || !D.allowed(bot.owner))
		return FALSE
	var/obj/machinery/door/airlock/A = D
	// Bolted, welded, or emagged and shut: an emagged airlock never opens again (open(), airlock.dm). Xenobiology's outer door, after a
	// traitor's card: four bots came to open it 30 times for the two shut in there, each said "Door's open." at a shut door (Bot
	// Shift fixes_after_1202 run4). Bolted and cycled from an access button this ID works (Virology): opened from the button (attend()).
	if(istype(A) && (A.welded || (A.density && (A.obj_flags & EMAGGED))))
		return FALSE
	if(istype(A) && A.locked && !(A.density && bot_access_button_for(A, bot.owner.get_idcard(TRUE), null)))
		return FALSE
	return TRUE

/// Anybody but the caller, on their level, with one of the doors round them that its ID opens and it can walk up to.
/datum/bot_request_kind/let_out/answered_by(datum/bot_brain/bot, datum/bot_request/R)
	var/mob/living/who = R.caller_ref?.resolve()
	if(!who || who == bot.owner || who.z != bot.owner.z || get_dist(who, bot.owner) > 120)
		return FALSE
	return !!door_for(bot, R)

/datum/bot_request_kind/let_out/where_to_go(datum/bot_brain/bot, datum/bot_request/R)
	return door_for(bot, R)

/// At the door: open it, and whoever is inside gets the word.
/datum/bot_request_kind/let_out/attend(datum/bot_brain/bot, datum/bot_request/R)
	var/obj/machinery/door/D = door_for(bot, R) //an airlock, or a cell's door
	var/mob/living/carbon/human/who = R.caller_ref?.resolve()
	if(!D || !bot.owner.Adjacent(D))
		return
	// The other door on its tile first, a firelock down under the airlock: one of the two left shut is no way through (door_for())
	for(var/obj/machinery/door/other in get_turf(D))
		if(other != D && other.density && !other.operating && !open_for(bot, other, who))
			return
	if(!open_for(bot, D, who))
		return
	bot_log(bot, "opened [D] to let [who || "somebody"] out")
	if(who && who != bot.owner && who.stat == CONSCIOUS && (who in view(6, bot.owner)))
		bot.owner.face_atom(who)
		bot_say(bot.owner, pick("There you go.", "Out you come.", "Door's open."))
	// And holds it: an airlock shuts again after fifteen seconds, and from the far end of Engineering that's not long enough.
	if(who && !QDELETED(D) && get_dist(who, D) > 1 && istype(D, /obj/machinery/door/airlock))
		bot.continue_goal_chain(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, hold_door_for), D, who))
	// They head for it while it's open. Whatever they were at in there can wait: they asked to be let out, and nothing in there
	// was getting done (an assistant on a walk that had died under it never got the word, five doors opened for it).
	var/datum/bot_brain/theirs = istype(who) ? who.bot_brain : null
	if(theirs?.current_goal?.let_in_on_errand)
		return //stood at the door on an errand of its own (a repair, goals/repair_damage.dm): it goes in by itself, the errand and all
	if(theirs && theirs.state != BOT_STATE_COMBAT && theirs.state != BOT_STATE_ARREST && !QDELETED(D))
		var/list/inside = theirs.shut_in_region
		if(!inside && istype(D, /obj/machinery/door/window))
			inside = bot_cell_region_of(D) //a cell's own tiles: the flood isn't sure to have had them down as shut in
		if(inside) //not back in while the door's open, if it's shut in still on the far side (try_next_wander_candidate(), bot_brain.dm)
			theirs.let_out_of = inside
			theirs.let_out_of_until = world.time + 3 MINUTES
			theirs.let_out_at = world.time
		if(theirs.current_goal)
			theirs.drop_goals("the door's open")
		// Through that door may be only a lobby with another pair of doors beyond it (both Brigs'): it looks again once it's through and
		// asks for the next door then, not two minutes later. Released prisoners stood in the Brig lobby for a minute and more between the
		// inner doors and the outer (bugs1112base). Not when the door leads only somewhere else shut in (a desk booth, a holding cell): a
		// quick second call there only brings somebody back to open the same dead end.
		if(inside && theirs.door_towards_a_hallway(list(D)))
			theirs.next_shut_in_look = world.time + 10 SECONDS
			theirs.next_let_out_call = min(theirs.next_let_out_call, world.time + 10 SECONDS)
		theirs.shut_in_checked_at = -1000
		// What it found the last time it looked for a way out is kept for twenty seconds (region_floods, bot_pathing_permissive.dm): no way
		// to anywhere outside the room. Told the door's open, it asked again, was told there's no way to the far side of the door stood
		// open in front of it, and gave the walk up in the same tick: 130 of 546 walks out of a door opened for somebody in twelve shifts
		// (Bot Shift bugs1112base), the helper left holding the door and the same call made again a minute or two later. The door's
		// open: that's forgotten.
		theirs.region_floods = null
		var/turf/out_to
		for(var/d in GLOB.cardinals) //the side of the door they aren't on: they can be anywhere in a big room
			var/turf/outside = get_step(D, d)
			if(!isopenturf(outside) || outside.density || LAZYACCESS(inside, outside))
				continue
			if(!is_blocked_turf(outside, TRUE)) //floor to stand on, not the window beside the door (Patient Room A, run2)
				out_to = outside
				break
			if(!out_to) //a second door or a table there: walked up to as before, if nothing better turns up
				out_to = outside
		if(out_to)
			if(istype(D, /obj/machinery/door/window))
				// A windoor takes a second to swing open: a walk set off now has no route through it, and gives up
				addtimer(CALLBACK(theirs, TYPE_PROC_REF(/datum/bot_brain, walk_out_through_door), out_to), 1.5 SECONDS)
			else
				// The door is open, and not one its ID opens: the way out for a bot that's shut in, and for nobody else. Whether it's shut in is
				// answered by the look at its room, kept 70 s when it was a wide one (a room over 60 tiles: the Armory, Engineering, the Brig,
				// Xenobiology) and a quick one without it, and with the door open the quick look finds the room open: no longer shut in, so no
				// way through a door that isn't its own, and the walk gave up in the same moment, 65 of the 241 let outs in batch bm5_after_1
				// (a colleague arriving after the 70 s found it so, and the bot stood on in the room). The door that was opened for it is its way out.
				var/datum/bot_goal/walk_up_to/walk_out = new(out_to)
				walk_out.let_in_on_errand = TRUE //bot_doors.dm
				theirs.let_in_door = REF(D)
				theirs.let_in_until = world.time + 20 SECONDS
				theirs.assign_goal(walk_out)

/// Opens door D for `who` at the door, the way the door opens: FALSE if it didn't (attend() above).
/datum/bot_request_kind/let_out/proc/open_for(datum/bot_brain/bot, obj/machinery/door/D, mob/living/who)
	if(!D.density || D.operating)
		return TRUE
	var/obj/machinery/door/airlock/bolted = D
	if(istype(D, /obj/machinery/door/window))
		// Left open: a windoor shuts again two seconds after it's walked into, and somebody at the back of a cell can't get out in that
		INVOKE_ASYNC(D, TYPE_PROC_REF(/obj/machinery/door/window, open))
	else if(istype(D, /obj/machinery/door/firedoor))
		// Pried with its crowbar, as on its own way through one (clear_one_blocker(), bot_items.dm: hot air past it looked at first)
		if(!bot.clear_one_blocker(D) && !QDELETED(D) && D.density && !D.operating)
			bot_log(bot, "couldn't get [D] open - can't let [who || "somebody"] out that way")
			return FALSE
	else if(istype(bolted) && bolted.locked)
		// Bolted, and cycled from its access button or the console beside it (Virology): the button, as a player presses it. The
		// controller opens it a moment later.
		if(!bot.press_access_button(bolted))
			bot_log(bot, "can't get at the button for [D] - can't let [who || "somebody"] out that way")
			return FALSE
	else
		bot.use_atom(D)
		// Shut still, and not on its way open: it hasn't opened, whatever the ID says. Not a word that it's open, nor a hold of a
		// shut door (Bot Shift fixes_after_1202 run4: "Door's open." 30 times at Xenobiology's sealed outer door).
		if(!QDELETED(D) && D.density && !D.operating)
			bot_log(bot, "[D] won't open - can't let [who || "somebody"] out that way")
			return FALSE
	return TRUE

/// Out through a door that's been opened for it, a moment after (see attend() above): what its look round in the meantime found with the door
/// still shut is forgotten, as it is at the time of the opening, or the walk gives up on it ("no route", from the cache).
/datum/bot_brain/proc/walk_out_through_door(turf/out_to)
	if(QDELETED(owner) || owner.stat != CONSCIOUS)
		return
	region_floods = null
	shut_in_checked_at = -1000
	pursue(out_to, "follow", force = TRUE) //a walk of its own, as for a prisoner let out: no goal's lawful route to plan round a door it has no ID for

/// The tiles of the cell this door is the door of (turf -> TRUE), or null if it's not a cell's
/proc/bot_cell_region_of(obj/machinery/door/window/D)
	for(var/obj/machinery/door_timer/T as anything in GLOB.bot_brig_cell_interiors)
		if(!(D in T.targets))
			continue
		var/list/region = list()
		for(var/turf/I in GLOB.bot_brig_cell_interiors[T])
			region[I] = TRUE
		return region
	return null

/// Takes up holding the door it has just opened open for `who` (chained on from let_out/attend()).
/datum/bot_brain/proc/hold_door_for(obj/machinery/door/airlock/D, mob/living/who)
	return assign_goal(new /datum/bot_goal/hold_door(D, who))

/// Stood at a door it has opened for somebody, opening it again when it shuts, until they're through or it's been the best part of a minute.
/datum/bot_goal/hold_door
	lawful = TRUE
	doing = "holding a door for somebody"
	var/datum/weakref/for_ref

/datum/bot_goal/hold_door/New(obj/machinery/door/airlock/D, mob/living/who)
	. = ..()
	target = D
	for_ref = WEAKREF(who)

/datum/bot_goal/hold_door/resolve_target(datum/bot_brain/bot)
	if(QDELETED(target))
		target = null

/datum/bot_goal/hold_door/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/robotics/S = new
	S.steps = list(new /datum/bot_step/paced/hold_door())
	return list(S)

/datum/bot_step/paced/hold_door
	max_clicks = 30
	/// The longest it holds the door (45 seconds from start()).
	var/until = 0
	/// The nearest the one it holds it for has been to the door, and when they last got nearer: it waits while they're on their way. 167 of
	/// 366 holds in batch bm5_ev1 stood the whole 45 seconds with nobody coming, for a thief it had let out of Engineering who wandered off.
	var/nearest_they_came = INFINITY
	/// When the one it's holding the door for last got nearer to it.
	var/last_nearer_at = 0

/// Gives itself 45 seconds, and works out which side it holds the door from (see below). Not at all if it isn't beside the door.
/datum/bot_step/paced/hold_door/start(datum/bot_brain/bot)
	until = world.time + 45 SECONDS
	nearest_they_came = INFINITY
	last_nearer_at = world.time
	// The side it holds the door from (bot_door_side(), bot_doors.dm), and the side the one it holds it for comes out on. Whoever comes
	// through changes places with it (living.dm MobBump()) and leaves it stood in the doorway, which bot_door_side() reads as EAST whichever
	// way the door faces: it held on there for the full 45 seconds with them through and beside it, in 195 of 547 holds in a 12-shift batch
	// (bugs1112base). One that came to hold it stood in the doorway keeps to how it was.
	var/turf/doorway = get_turf(bot.current_goal?.target)
	var/turf/here = get_turf(bot.owner)
	held_from = (doorway && here && here != doorway) ? bot_door_side(doorway, here) : null
	return bot.owner.Adjacent(bot.current_goal?.target)

/datum/bot_step/paced/hold_door
	/// The side of the door it holds it from (bot_door_side(), bot_doors.dm), worked out in start(); null reads the side it's on each look.
	var/held_from

/// A look every couple of seconds: they're through (or the time's up, or nobody's coming), or it's in the doorway and steps back, or the door's shut
/// and it opens it again.
/datum/bot_step/paced/hold_door/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/hold_door/G = bot.current_goal
	var/obj/machinery/door/airlock/D = G?.target
	var/mob/living/who = G?.for_ref?.resolve()
	if(!istype(D) || QDELETED(D) || !who || who.stat != CONSCIOUS || world.time > until || !bot.owner.Adjacent(D))
		return FALSE
	var/turf/doorway = get_turf(D)
	var/turf/theirs = get_turf(who)
	var/turf/here = get_turf(bot.owner)
	// Through: off the doorway, close by, and on the side it holds the door from.
	if(theirs != doorway && get_dist(theirs, doorway) <= 2 && bot_door_side(doorway, theirs) == (held_from || bot_door_side(doorway, here)))
		return FALSE
	// Not coming: a person waits a few seconds on somebody who's on their way, not till the door's timer's out on somebody who isn't.
	var/their_distance = get_dist(theirs, doorway)
	if(their_distance < nearest_they_came)
		nearest_they_came = their_distance
		last_nearer_at = world.time
	else if(world.time > last_nearer_at + BOT_HOLD_PATIENCE)
		bot_log(bot, "[who] isn't coming through [D]: letting it go")
		return FALSE
	// Stood in the doorway itself, put there by somebody coming through: back off it to the side it holds the door from. Most doors have a
	// firelock on the same tile, and that shuts on whoever's stood there when an alarm drops it: a Chief Engineer at 10 health, put in a
	// doorway by somebody walking through, held on there for seventeen seconds until the firelock crushed him twice, and died in crit after
	// (bugs1112base run8). Somebody on that tile: it waits for them to move off it, and the airlock won't shut on it meanwhile.
	if(here == doorway && held_from)
		var/turf/back = get_step(doorway, held_from)
		if(back && !back.density && !is_blocked_turf(back))
			bot.bot_step_towards(back)
		wait_for = 5
		return TRUE
	if(D.density && !D.operating && !D.locked && D.hasPower())
		bot.use_atom(D)
	wait_for = 20
	return TRUE

/// The airlocks around the pocket this bot is shut in, which it can't open itself.
/datum/bot_brain/proc/doors_shutting_me_in()
	. = list()
	// In a cell, with its own door (the Brig's access) shut on it: what an officer who's lost its card is shut in by. Found from the cells
	// themselves, not by the flood below, which isn't sure to have a bot in a small room down as shut in at the moment it's asked. Another
	// officer with access opens it (let_out, below); the AI leaves Security's own windoors alone.
	var/turf/here = get_turf(owner)
	for(var/obj/machinery/door_timer/T as anything in GLOB.bot_brig_cell_interiors)
		var/list/inside = GLOB.bot_brig_cell_interiors[T]
		if(!islist(inside) || !(here in inside))
			continue
		var/list/cell_doors = list()
		for(var/obj/machinery/door/window/brigdoor/W in T.targets)
			if(!W.allowed(owner)) //shut, or standing open for a moment (a colleague's just come through) and shutting again in two seconds
				cell_doors += W
		if(length(cell_doors))
			return cell_doors
	if(!is_shut_in() || !shut_in_region)
		return
	var/list/ways_out = list()
	for(var/turf/T as anything in shut_in_region)
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || shut_in_region[next])
				continue
			// Bolted, and cycled from an access button (Virology's two doors, bot_button_worked()): somebody whose ID works the button
			// can open it. Left out, a scientist shut in Virology was let out through the Break Room's door and Isolation A's, inside
			// the lab, five times in twelve minutes (Bot Shift watch3 run11, Quinn Larsen; the Bot Watch's shut_in).
			for(var/obj/machinery/door/airlock/D in next)
				if(D.density && !D.welded && (!D.locked || bot_button_worked(D)) && !(D.obj_flags & EMAGGED)) //an emagged one never opens again: nobody to ask (say_door_is_dead())
					. |= D
					if(istype(get_area(get_step(next, d)), /area/hallway))
						ways_out |= D
	if(length(ways_out)) //and not the door to Brig Control, which only gets it further in
		return ways_out
	// None of them opens straight on to a hallway: both stations' Brigs have a lobby between two pairs of doors. With nothing to choose
	// between them the nearest was opened: the Security Office, the Security Desk four times, the labour shuttle's airlock and the Prison
	// Wing for a cook let out of a cell, who asked ten times in sixteen minutes and never got out (bugs1112base run6). Batch-wide, 12 of
	// some 85 doors opened for somebody calling from the Brig were a Brig door. The door on the shortest way to a hallway goes first,
	// whatever else is shut along it; the rest stay behind it.
	var/obj/machinery/door/airlock/best = door_towards_a_hallway(.)
	if(best)
		. -= best
		. = list(best) + .

/// Of the doors round the pocket this bot's shut in, the one on the shortest way to a hallway, through whatever other airlocks are on
/// the way (those are asked about in their turn). Null with no hallway within reach.
/datum/bot_brain/proc/door_towards_a_hallway(list/doors)
	var/list/first_door = list() //turf -> the door of `doors` the way to it began at
	var/list/queue = list()
	for(var/obj/machinery/door/airlock/D as anything in doors)
		var/turf/at_door = get_turf(D)
		if(!at_door || first_door[at_door])
			continue
		first_door[at_door] = D
		queue += at_door
	var/at = 1
	while(at <= length(queue) && length(queue) < 400)
		var/turf/T = queue[at++]
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!isopenturf(next) || isspaceturf(next) || first_door[next] || LAZYACCESS(shut_in_region, next))
				continue
			var/shut = FALSE
			for(var/atom/movable/AM in next)
				if(!AM.density || ismob(AM))
					continue
				var/obj/machinery/door/airlock/A = AM
				if(istype(A) && !A.welded && (!A.locked || bot_button_worked(A)))
					continue //another one to ask about, when it comes to it
				shut = TRUE
				break
			if(shut)
				continue
			if(istype(next.loc, /area/hallway))
				return first_door[T]
			first_door[next] = first_door[T]
			queue += next
	return null

/// In maintenance with no maintenance access (stray_without_access(), bot_movement.dm), where there's room enough to walk about that it
/// isn't shut in by the measure above: the doors near it out of there that it can walk up to and not open. A greytider hacks its way out
/// (pursuit_is_lawful()); anybody else got in behind somebody and was there for the rest of the shift, every errand given up at the
/// end of the route search. While it waits it counts as shut in, so the door held open for it is one it walks through.
/datum/bot_brain/proc/stray_doors()
	. = list()
	if(greytider || !stray_without_access())
		return
	var/turf/here = get_turf(owner)
	var/list/near = list()
	for(var/obj/machinery/door/airlock/D as anything in bot_instances_of(/obj/machinery/door/airlock))
		if(QDELETED(D) || D.z != here.z || !D.density || D.welded || D.locked || (D.obj_flags & EMAGGED) || !D.hasPower() || D.allowed(owner) || get_dist(here, D) > 15)
			continue
		if(gym_run && get_area(D) != get_area(owner))
			continue
		near[D] = get_dist(here, D)
	var/list/inside = list()
	inside[here] = TRUE
	for(var/tries in 1 to 3) //nearest first, a route search each
		var/obj/machinery/door/airlock/D
		for(var/obj/machinery/door/airlock/A as anything in near)
			if(!D || near[A] < near[D])
				D = A
		if(!D)
			break
		near -= D
		for(var/d in GLOB.cardinals)
			var/turf/mine = get_step(D, d)
			var/turf/out = get_step(D, turn(d, 180))
			if(!isopenturf(mine) || mine.density || !isopenturf(out) || out.density)
				continue
			if(!gym_run && (istype(out.loc, /area/maintenance) || !istype(mine.loc, /area/maintenance)))
				continue //the way out of maintenance, not further in
			if(can_walk_lawfully_to(mine))
				. += D
				inside[mine] = TRUE
				break
	if(length(.))
		shut_in_result = TRUE
		shut_in_region = inside
		shut_in_checked_at = world.time
		shut_in_wide_until = world.time + 70 SECONDS

/// Shut in, with a door somebody else could open: asks to be let out. Now and then - not for the first minute, in
/// case whoever it followed in comes back out.
/datum/bot_brain/proc/maybe_ask_to_be_let_out()
	if(gym_scripted && !gym_asks_out)
		return FALSE
	if(world.time < next_let_out_call || owner.stat != CONSCIOUS || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return FALSE
	if(owner.handcuffed || owner.bot_life_sentence || is_in_active_cell(owner) || (!is_station_level(owner.z) && !gym_asks_out))
		return FALSE //there on purpose, as far as anybody else is concerned (a Bot Gym arena isn't on a station level: a scenario about being shut in sets gym_asks_out)
	// Being booked: uncuffed in the cell a moment before the officer starts the timer. "I can't get the door open from in here" went out
	// then, and another officer came and let the prisoner out of Cell 3 (fin1205b run6, Sam Delacroix).
	if(brigged_by_another(owner))
		return FALSE
	// On its way out by itself: over to a firelock to pry, or after a crowbar to pry one with (try_pry_my_way_out(), goals/acquire_tool.dm).
	// Not a call on the radio for somebody to come and open up as well: the next look round came while it walked over to the firelock,
	// and "I can't get the door open from in here" went out with the crowbar in its hand (gym "with a crowbar in its pocket").
	var/datum/bot_goal/acquire_tool/fetch = current_goal
	if(istype(current_goal, /datum/bot_goal/pry_out) || (istype(fetch) && ispath(fetch.needed_tool_type, /obj/item/crowbar)))
		return FALSE
	// Being walked out of the Brig by an officer, or about to be (see_out, goals/security_custody.dm), or following somebody anywhere: they've the
	// doors, not a call for somebody else to come and open up.
	if(istype(current_goal, /datum/bot_goal/tag_along) || bot_being_seen_out(owner))
		return FALSE
	// Sheltering from a radiation storm (goals/rad_storm.dm): in maintenance on purpose till it's passed. Four sheltering bots asked
	// on the radio to be let out into it, and two were (round-14.43.45).
	var/datum/weather/rad_storm/storm = bot_rad_storm(owner.z)
	if(storm && !out_in_rads(storm))
		return FALSE
	// Not shoved through while it's at work at what its goal is about. A miner had just paid for a scanner, the look came between the purchase
	// and the pickup, and it shoved the crate along a tile and left the scanner on the floor (gym "buying at the vendor in a room it can't get
	// out of", 5 to 9 runs in 10, 2026-12-10).
	var/at_work = state == BOT_STATE_GOAL && current_goal?.target && owner.Adjacent(current_goal.target)
	if(!at_work && is_shut_in(TRUE) && shove_aside_what_shuts_me_in())
		return TRUE
	// A blast door shutting it in with its button in the room: a person presses the button before shouting for somebody to come. The walk finds it
	// anyway once it wants out (shutter_button_in_reach(), bot_doors.dm), but only after the call: the HoS shut the Bridge doors on himself at the start
	// of run6 (bm5_ev1), called "Anyone near Bridge? I can't get the door open from in here" and was off to the button half a second later.
	var/list/shutter = shutter_to_press()
	if(shutter && press_button_for_door(shutter[1], shutter[2]))
		bot_tally("shut in: pressed the button")
		return TRUE
	var/list/doors = doors_shutting_me_in()
	// Not the door back into the room it was let out of a moment ago (kept_out_of(), bot_brain.dm)
	for(var/obj/machinery/door/D as anything in doors.Copy())
		if(kept_out_of(D))
			doors -= D
	// Broke in where it is: out the way it came in, not a call for somebody to open up (break_out_the_way_it_came(), goals/greytide.dm)
	if(length(doors) && broke_in_lately())
		return break_out_the_way_it_came(doors)
	// A firelock down on it: a crowbar of its own first, the one in its pocket or one fetched (goals/acquire_tool.dm), before any call
	var/obj/machinery/door/firedoor/firelock = firelock_shutting_me_in()
	if(firelock && try_pry_my_way_out(TRUE))
		return TRUE
	if(!length(doors))
		doors = stray_doors()
		if(length(doors))
			var/stuck_in = get_area_name(owner, TRUE)
			return call_for(/datum/bot_request_kind/let_out, pick("I'm stuck in [stuck_in] with no maintenance access - could somebody let me out?", "Can somebody open up for me? I'm in [stuck_in] and my ID won't get me out.", "Anyone near [stuck_in]? I've no access to get out of here."), doors)
	// With no crowbar to be had, the firelock goes in the call with the airlocks, for somebody with one (let_out/door_for()). The Warden
	// went into MetaStation's Virology airlock for air with its outer door stood open, and the firelock on that door came down behind him;
	// the call named only the inner airlock, whose console is in the lab nobody can get into but through that airlock: 21 calls in 25
	// minutes, nobody to take one (Bot Shift watch6 run4, Nico Faulkner, the Bot Watch's shut_in). Not one down on air nobody can
	// breathe (firelock_safe_to_pry()): that's holding back a breach.
	if(firelock && firelock_safe_to_pry(firelock))
		doors |= firelock
	if(!length(doors))
		return try_pry_my_way_out() || say_door_is_dead() //goals/acquire_tool.dm: a firelock down on it is nothing to ask for, it wants a crowbar
	var/where = get_area_name(owner, TRUE)
	return call_for(/datum/bot_request_kind/let_out, pick("Can somebody let me out of [where]? Door won't open for me.", "I'm shut in [where] - could someone get the door?", "Anyone near [where]? I can't get the door open from in here."), doors)

/// Shut in by an airlock nobody's ID opens (emagged, or bolted with no power): nobody to ask to open it, but a person says so on the radio
/// now and then, for Engineering, rather than walk about the room without a word. One voice a door, every ten minutes. Two scientists shut
/// in Xenobiology by a traitor's emag called to be let out, and four bots came to "open" the dead door 30 times in the last 26 minutes of
/// the shift (Bot Shift fixes_after_1202 run4). TRUE if it said so.
/datum/bot_brain/proc/say_door_is_dead()
	if(!shut_in_result || !shut_in_region)
		return FALSE
	var/obj/machinery/door/airlock/dead
	for(var/turf/T as anything in shut_in_region)
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || shut_in_region[next])
				continue
			for(var/obj/machinery/door/airlock/D in next)
				if(D.density && !D.welded && ((D.obj_flags & EMAGGED) || (D.locked && !D.hasPower())))
					dead = D
					break
			if(dead)
				break
		if(dead)
			break
	if(!dead || world.time < dead.bot_dead_door_called_until)
		return FALSE
	dead.bot_dead_door_called_until = world.time + 10 MINUTES
	var/where = get_area_name(owner, TRUE)
	bot_log(src, "shut in behind [dead], which won't open for anybody: saying so on the radio")
	bot_tally("shut in: called about a dead door")
	say_after_typing(pick(";I'm shut in [where] - the door's dead, it won't open. Can Engineering take a look?", ";Anyone from Engineering near [where]? The door's dead and I can't get out.", ";Stuck in [where], the door won't open for anything. Engineering?"))
	return TRUE

/// When somebody shut in behind this dead door may next say so on the radio (say_door_is_dead(), bot_requests.dm).
/obj/machinery/door/airlock/var/bot_dead_door_called_until = 0

/// A blast door or shutter round the pocket it's shut in, whose button it can reach from inside with its ID: list(button, door), or null.
/datum/bot_brain/proc/shutter_to_press()
	if(!shut_in_region)
		return null
	for(var/turf/T as anything in shut_in_region)
		for(var/d in GLOB.cardinals)
			var/turf/next = get_step(T, d)
			if(!next || shut_in_region[next])
				continue
			for(var/obj/machinery/door/poddoor/P in next)
				if(!P.density)
					continue
				var/obj/machinery/button/door/B = shutter_button_in_reach(P) //bot_doors.dm
				if(B)
					return list(B, P)
	return null

/// Shut in by something that isn't bolted down, a person leans on it: it's the same walk into it that pushes anything.
/// A Chief Engineer's drag of the singularity generator failed in its own office doorway, and it stood behind the
/// thing for the rest of the shift, asking nobody for anything because there was no door to ask about.
/datum/bot_brain/proc/shove_aside_what_shuts_me_in()
	var/turf/here = get_turf(owner)
	for(var/dir in GLOB.cardinals)
		var/turf/next = get_step(here, dir)
		var/turf/beyond = next && get_step(next, dir)
		// Nothing in the way of it on the far side either. An easel with something behind it was shoved 30 times in 3 minutes and never
		// moved (Bot Shift n1213e run6, Vic Sorrento in Art Supply Storage).
		if(!beyond || next.density || beyond.density || is_blocked_turf(beyond, TRUE))
			continue
		for(var/atom/movable/A in next)
			if(!A.density || A.anchored || ismob(A) || LAZYACCESS(shoved_no_good, A) > world.time)
				continue
			bot_log(src, "shoving [A] out of the way")
			step(owner, dir)
			if(A.loc == next)
				LAZYSET(shoved_no_good, A, world.time + 1 MINUTES)
				bot_log(src, "[A] won't budge")
			return TRUE
	return FALSE

/datum/bot_brain
	/// Things it shoved that didn't move -> until when it leaves them be (shove_aside_what_shuts_me_in())
	var/list/shoved_no_good

/datum/bot_brain
	/// A Bot Gym bot keeps quiet about being shut in unless its scenario is about that.
	var/gym_asks_out = FALSE
	/// When it next works out whether it's shut in.
	var/next_shut_in_look = 0
	/// When it may next ask to be let out: apart from its other calls (call_for())
	var/next_let_out_call = 0

// ---------------------------------------------------------------------------------------------
// Calls bots make
// ---------------------------------------------------------------------------------------------

/// Hurt, and nothing to hand to do anything about it: asks for a medic, the way anyone would before limping off to
/// Medbay. Not for a scratch.
/datum/bot_brain/proc/maybe_call_medic()
	if(is_medical_job() || owner.health > owner.maxHealth * 0.6 || !prob(40 + 40 * sociability))
		return FALSE
	var/where = get_area_name(owner, TRUE)
	return call_for(/datum/bot_request_kind/medical, pick("Could use a medic in [where].", "Need a doctor in [where], I'm hurt.", "Medic to [where], please."))

/// Walking past something that wants mopping up: mentions it to the janitor, now and then.
/datum/bot_brain/proc/maybe_report_mess()
	if(work_role() == "Janitor" || world.time < next_call_time || !prob(30 * sociability))
		return FALSE
	for(var/obj/effect/decal/cleanable/C in view(4, owner))
		if(!bot_is_mess(C) || bot_mess_priority(C) < 2)
			continue
		var/area/A = get_area(C)
		if(findtext(A.name, "Maintenance"))
			continue
		return call_for(/datum/bot_request_kind/janitor, pick("Janitor, there's a mess in [A.name].", "Could we get the janitor to [A.name]? It's a state.", "Janitor needed in [A.name]."))
	return FALSE

#undef BOT_REQUEST_LIFETIME
#undef BOT_REQUEST_REPEAT
#undef BOT_LET_OUT_ASKED_FOR
#undef BOT_LET_OUT_RECHECK
#undef BOT_DOORSTEP_REACH
#undef BOT_CANT_REACH_SAID_FOR
#undef BOT_HOLD_PATIENCE
#undef BOT_ROOM_BEYOND_TILES
