// "Morgan's a traitor!" over the radio, and what comes of it. A player saying so used to get Morgan an arrest from a hunter, or an officer
// walking over, looking at the wall for eight seconds and calling the place clear. Nobody who knew better said a word.
//
//  - One officer takes it. It goes to Morgan, says who said what, and asks for a look in the bag. Morgan can say yes, no or nothing.
//  - Whoever saw something speaks up: that it was somebody else, that the killer had a mask on, that they saw Morgan with it too, or that
//    Morgan's been sat with them. Friends warn Morgan, or put a word in. What each says is what they've seen or heard (bot_memory.dm).
//  - The officer counts people who'd know, not how often it's been said. A rumour from one person told by three is one person.
//  - A clean bag is called in, and whoever said it isn't believed the next time. Found out right, they're listened to. Whoever stood up for
//    a traitor is remembered for that as well.
//
// A player can be the one who says it, the one it's said about, or anybody with something to add: "Morgan was with me", "never mind, I was
// wrong", "sure, have a look", "no".
//
// Entry points: look_into() from bot_heard_accusation() (bot_asks.dm); inquiry_heard() from on_heard_speech() (bot_chatter.dm).

/// How long somebody has to answer an officer who's asked for a look
#define BOT_INQUIRY_ANSWER_TIME (25 SECONDS)
/// After this nobody's looking into it any more
#define BOT_INQUIRY_LASTS (6 MINUTES)

/// Every accusation being looked into, newest last. Cleared out as they're done.
GLOBAL_LIST_EMPTY(bot_inquiries)

GLOBAL_LIST_INIT(bot_killing_words, list("killed", "murdered", "attacked me", "attacking me"))
GLOBAL_LIST_INIT(bot_vouch_words, list("was with me", "is with me", "been with me", "were with me", "didn't do it", "didnt do it", "is innocent", "is clean", "is fine", "isn't a traitor", "isnt a traitor", "not a traitor", "leave them alone", "leave him alone", "leave her alone"))
GLOBAL_LIST_INIT(bot_retract_words, list("never mind", "nevermind", "nvm", "i was wrong", "my mistake", "just kidding", "jk", "was joking", "false alarm", "made it up", "take it back", "i lied"))
GLOBAL_LIST_INIT(bot_consent_words, list("yes", "yeah", "yep", "sure", "ok", "okay", "go ahead", "fine", "be my guest", "go on", "have a look", "nothing to hide"))
GLOBAL_LIST_INIT(bot_refuse_words, list("no", "nope", "nah", "get a warrant", "got a warrant", "you can't", "you cant", "go away", "piss off", "fuck off", "leave me alone", "never"))

/datum/bot_inquiry
	var/datum/bot_brain/officer
	var/datum/weakref/accused
	var/accused_name
	var/accuser_name
	/// A killing or a fight, not "they're a traitor". A clean bag says nothing about that.
	var/violent = FALSE
	var/started_at
	/// Names of people who say they've seen it for themselves, whoever said it first among them
	var/list/against
	/// Names of people who stood up for them
	var/list/in_favour
	/// What a witness says really happened, if it wasn't the accused
	var/contradicted = FALSE
	/// When the officer asked for a look. 0 until then.
	var/asked_at = 0
	/// What they said to that: TRUE, FALSE, or null for nothing yet
	var/consent
	var/over = FALSE

/datum/bot_inquiry/Destroy()
	GLOB.bot_inquiries -= src
	officer = null
	return ..()

/datum/bot_brain
	/// real_name -> how many times what they've said about somebody turned out to be nothing
	var/list/cried_wolf
	/// real_name -> how many times it turned out to be right
	var/list/proved_right
	/// real_name -> until when it's not going round to ask them again on somebody's tip
	var/list/asked_about

/// The one being looked into about somebody
/proc/bot_inquiry_about(mob/living/M, datum/bot_scenario/run)
	for(var/datum/bot_inquiry/Q as anything in GLOB.bot_inquiries)
		if(QDELETED(Q.officer) || Q.over || world.time > Q.started_at + BOT_INQUIRY_LASTS)
			qdel(Q)
			continue
		if(Q.accused.resolve() == M && Q.officer.gym_run == run)
			return Q
	return null

// ---------------------------------------------------------------------------------------------
// The officer
// ---------------------------------------------------------------------------------------------

/// Who'd know, of the people it's heard this from: first-hand witnesses and whoever first said it, each once. People who've been wrong don't count.
/datum/bot_brain/proc/people_who_say(mob/living/accused)
	. = list()
	for(var/datum/bot_fact/F as anything in facts_about(accused.real_name, list(BOT_FACT_KILLED, BOT_FACT_ATTACKED, BOT_FACT_CONTRABAND, BOT_FACT_CLAIM), TRUE, FALSE))
		if(!F.hops && F.kind != BOT_FACT_CLAIM) //that they wouldn't be searched isn't somebody who's seen something
			. |= owner.real_name
		for(var/name in F.origins)
			if(!LAZYACCESS(cried_wolf, name))
				. |= name

/// Takes the accusation on. The line it says, or null if it's not going to.
/datum/bot_brain/proc/look_into(mob/living/carbon/human/accused, mob/living/accuser, lower_msg)
	var/datum/bot_inquiry/Q = bot_inquiry_about(accused, gym_run)
	if(Q)
		if(!(accuser.real_name in Q.against))
			LAZYADD(Q.against, accuser.real_name)
			bot_log(Q.officer, "INQUIRY: [accuser.real_name] says it about [accused.real_name] as well")
		return Q.officer == src ? pick("You're the second one to say so. Going over now.", "Heard that from somebody else as well.") : null
	var/list/known = people_who_say(accused)
	if(LAZYACCESS(cried_wolf, accuser.real_name) && !length(known))
		bot_tally("accusers not believed a second time")
		bot_log(src, "INQUIRY: not taking [accuser.real_name]'s word for it again")
		return pick("That's what you said last time, [accuser.first_name()]. Got any proof?", "You've wasted my time once already. Bring me something solid.", "Last time that was nothing. Not chasing it again.")
	if(cut_off_from(get_turf(accused)) || !(state == BOT_STATE_WANDER || (state == BOT_STATE_GOAL && current_goal?.lawful)))
		return null
	Q = new
	Q.officer = src
	Q.accused = WEAKREF(accused)
	Q.accused_name = accused.real_name
	Q.accuser_name = accuser.real_name
	Q.violent = bot_text_has_any(lower_msg, GLOB.bot_killing_words)
	Q.started_at = world.time
	Q.against = known | accuser.real_name
	GLOB.bot_inquiries += Q
	if(state == BOT_STATE_GOAL)
		abandon_goals_for_arrest()
	if(!assign_goal(new /datum/bot_goal/look_into(Q, accused)))
		qdel(Q)
		return null
	bot_tally("accusations looked into")
	bot_log(src, "INQUIRY: looking into [accused.real_name], [accuser.real_name] says so")
	addtimer(CALLBACK(Q, TYPE_PROC_REF(/datum/bot_inquiry, people_speak_up)), rand(3 SECONDS, 6 SECONDS))
	addtimer(CALLBACK(Q, TYPE_PROC_REF(/datum/bot_inquiry, friend_warns)), 1 SECONDS)
	if(LAZYACCESS(proved_right, accuser.real_name))
		return pick("You were right last time. Going now.", "Good enough for me, [accuser.first_name()]. Going for a look.")
	return Q.violent ? pick("Going to have a word with [accused.first_name()]. Anybody else see it?", "On my way to [accused.first_name()]. Any witnesses?") : pick("I'll go and ask [accused.first_name()].", "Noted. I'll have a look at [accused.first_name()].")

/// real_name -> when Security last had them in cuffs
GLOBAL_LIST_EMPTY(bot_last_arrested)

/// Told by somebody on the crew what they saw, or heard. Enough to go and ask, if it's somebody's kit or a killing and nobody's asked lately.
/datum/bot_brain/proc/tipped_off(datum/bot_fact/F, datum/bot_brain/teller)
	if(!is_security_job() || !(F.kind in list(BOT_FACT_CONTRABAND, BOT_FACT_KILLED)) || world.time > F.when + 12 MINUTES)
		return
	if(GLOB.bot_last_arrested[F.actor_name] >= F.when) //they've been had for it already
		return
	addtimer(CALLBACK(src, PROC_REF(follow_up), F.actor, teller, F.kind == BOT_FACT_KILLED), rand(8 SECONDS, 14 SECONDS)) //once they've done talking

/datum/bot_brain/proc/follow_up(datum/weakref/ref, datum/bot_brain/teller, violent)
	var/mob/living/carbon/human/M = ref?.resolve()
	if(!istype(M) || M.stat == DEAD || M == owner || QDELETED(teller) || QDELETED(owner) || owner.stat != CONSCIOUS || bot_is_wanted(M) || M.handcuffed || bot_is_officer(M))
		return
	if(bot_is_the_captain(M) || LAZYACCESS(asked_about, M.real_name) > world.time || !(state == BOT_STATE_WANDER || (state == BOT_STATE_GOAL && current_goal?.lawful)))
		return
	var/said = look_into(M, teller.owner, violent ? "killed" : "traitor")
	if(!said)
		return
	LAZYSET(asked_about, M.real_name, world.time + 12 MINUTES)
	bot_tally("tips followed up")
	say_after_typing((teller.owner in view(7, owner)) ? said : ";[said]")

/// Said over the radio that somebody's got a traitor's kit on them: the nearest officer who's free takes it
/proc/bot_officers_hear_of(datum/bot_brain/teller, mob/living/carbon/human/M)
	if(!teller.has_headset())
		return
	var/datum/bot_brain/best
	for(var/datum/bot_brain/B as anything in GLOB.bot_security_brains)
		if(B == teller || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != M.z || B.gym_run != teller.gym_run || B.logged_off || !B.has_headset() || !B.can_drop_for_call())
			continue
		if(!best || get_dist(B.owner, M) < get_dist(best.owner, M))
			best = B
	if(best)
		addtimer(CALLBACK(best, TYPE_PROC_REF(/datum/bot_brain, follow_up), WEAKREF(M), teller, FALSE), rand(3 SECONDS, 6 SECONDS))

/// Goes to them, says what's been said, asks for a look, and acts on what it finds and who's spoken up.
/datum/bot_goal/look_into
	lawful = TRUE
	var/datum/bot_inquiry/inquiry
	var/datum/weakref/who_ref
	/// When it began going through the bag
	var/looking_since = 0

/datum/bot_goal/look_into/New(datum/bot_inquiry/Q, mob/living/carbon/human/M)
	. = ..()
	inquiry = Q
	who_ref = WEAKREF(M)
	target = M
	doing = "looking into something about [M.first_name()]"

/datum/bot_goal/look_into/resolve_target(datum/bot_brain/bot)
	target = who_ref?.resolve()

/datum/bot_goal/look_into/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/look_into/on_give_up(datum/bot_brain/bot)
	. = ..()
	if(!QDELETED(inquiry))
		bot_tally("accusations not got to the bottom of")
		qdel(inquiry)

/datum/bot_goal/look_into/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/carbon/human/M = who_ref?.resolve()
	if(QDELETED(M) || M.stat == DEAD || QDELETED(inquiry) || inquiry.over)
		return GOAL_STEP_SUCCESS
	if(bot_is_wanted(M)) //somebody saw something worse meanwhile
		inquiry.close("wanted by now")
		return GOAL_STEP_SUCCESS
	if(!H.Adjacent(M))
		if(looking_since || (inquiry.asked_at && world.time > inquiry.asked_at + BOT_INQUIRY_ANSWER_TIME))
			bot.refused_a_look(inquiry, M, TRUE)
			return GOAL_STEP_SUCCESS
		return step.follow(bot, M)
	bot.stop_pursuit()
	H.face_atom(M)
	// Waiting on the bag, and a witness has just said it was somebody else: that's that
	if(!inquiry.asked_at || (inquiry.contradicted && !looking_since))
		// Somebody who saw it says it was somebody else. No call to go through their things.
		if(inquiry.contradicted)
			bot.say_after_typing(pick("[inquiry.accuser_name] says you did it, but I've a witness says it wasn't you. You're alright.", "You've been accused, [M.first_name()], but somebody saw who it was. Sorry to bother you."))
			inquiry.cleared(M)
			return GOAL_STEP_SUCCESS
		if(length(inquiry.in_favour) && bot.strictness < 0.5 && length(inquiry.against) < 2)
			bot.say_after_typing(pick("[english_list(inquiry.in_favour)] spoke up for you. I'll leave it there.", "[inquiry.said_by()] had something to say about you, but [inquiry.in_favour[1]] says you're alright. Carry on."))
			inquiry.close("somebody vouched for them")
			bot_tally("accusations dropped on somebody's word")
			return GOAL_STEP_SUCCESS
		inquiry.asked_at = world.time
		var/line = pick("[M.first_name()], [inquiry.said_by()] say[length(inquiry.against) > 1 ? "" : "s"] [inquiry.what_they_say()]. Mind if I look in your bag?", "[M.first_name()]. [inquiry.said_by()] reckon[length(inquiry.against) > 1 ? "" : "s"] [inquiry.what_they_say()]. Can I have a look at what you're carrying?")
		bot.say_after_typing(line)
		bot_tally("people asked for a look in their bag")
		if(M.bot_brain)
			addtimer(CALLBACK(M.bot_brain, TYPE_PROC_REF(/datum/bot_brain, asked_for_a_look), inquiry), bot_typing_time(line) + rand(10, 25))
		step.actions--
		return step.again(bot, 20)
	step.actions-- //waiting on an answer isn't another try
	if(isnull(inquiry.consent))
		if(world.time < inquiry.asked_at + BOT_INQUIRY_ANSWER_TIME)
			return step.again(bot, 10)
		bot.refused_a_look(inquiry, M, TRUE)
		return GOAL_STEP_SUCCESS
	if(!inquiry.consent)
		bot.refused_a_look(inquiry, M, FALSE)
		return GOAL_STEP_SUCCESS
	if(!looking_since)
		looking_since = world.time
		H.visible_message("<span class='notice'>[H] goes through [M]'s things.</span>", "<span class='notice'>You go through [M]'s things.</span>")
		return step.again(bot, 40)
	if(world.time < looking_since + 4 SECONDS)
		return step.again(bot, 10)
	bot.had_a_look(inquiry, M)
	return GOAL_STEP_SUCCESS

/// Whose word it's on
/datum/bot_inquiry/proc/said_by()
	return length(against) > 1 ? "[length(against)] people" : (accuser_name || "somebody")

/datum/bot_inquiry/proc/what_they_say()
	return violent ? "you hurt somebody" : "you're a traitor"

/// The bag's been looked through, with them stood there letting it.
/datum/bot_brain/proc/had_a_look(datum/bot_inquiry/Q, mob/living/carbon/human/M)
	var/obj/item/found
	for(var/obj/item/I in M.GetAllContents())
		if(is_type_in_typecache(I, GLOB.bot_contraband))
			found = I
			break
	if(!found)
		// Nothing in a bag clears somebody two people watched do it
		if(Q.violent && length(Q.against) >= 2 && !length(Q.in_favour))
			file_crime(M, "Assault", "Seen by [english_list(Q.against)].", BOT_CRIME_MAJOR)
			say_after_typing(pick("Nothing on you, but [length(Q.against)] people saw you do it. You're coming with me.", "[english_list(Q.against)] saw you do it, [M.first_name()]. Hands where I can see them."))
			Q.close("[length(Q.against)] people saw it")
			addtimer(CALLBACK(src, PROC_REF(arrest_after_a_look), WEAKREF(M)), 1 SECONDS)
			return
		if(Q.violent)
			say_after_typing(pick("Nothing on you. Can't prove it either way. Stay where I can find you.", "Nothing here. I'll ask around."))
			Q.close("nothing on them")
			return
		say_after_typing(pick("You're clean. Sorry for the bother.", "Nothing here. Thanks for being decent about it, [M.first_name()]."))
		feel(M, 0.5)
		Q.cleared(M)
		return
	bot_log(src, "INQUIRY: found \a [found] on [M.real_name]")
	bot_tally("accusations that were right")
	Q.proved(M, found)
	learn_fact(BOT_FACT_CONTRABAND, M, null, get_area_name(M, TRUE), found.name)
	file_crime(M, "Possession of Contraband", "\A [found] in their bag. [Q.accuser_name] reported it.", BOT_CRIME_MAJOR)
	say_after_typing(pick("And what's this? [capitalize(found.name)]. You're coming with me.", "That's \a [found.name]. Hands where I can see them."))
	addtimer(CALLBACK(src, PROC_REF(arrest_after_a_look), WEAKREF(M)), 1 SECONDS)

/datum/bot_brain/proc/arrest_after_a_look(datum/weakref/ref)
	var/mob/living/carbon/human/M = ref?.resolve()
	if(M && !QDELETED(owner) && owner.stat == CONSCIOUS && state != BOT_STATE_ARREST && state != BOT_STATE_COMBAT)
		begin_arrest(M)

/// They said no, or nothing, or walked off. Two people who'd know is enough to search somebody anyway. One isn't, and it's remembered.
/datum/bot_brain/proc/refused_a_look(datum/bot_inquiry/Q, mob/living/carbon/human/M, said_nothing)
	bot_tally("people who wouldn't be searched")
	bot_log(src, "INQUIRY: [M.real_name] [said_nothing ? "didn't answer" : "said no"], [length(Q.against)] against, [length(Q.in_favour)] for")
	var/enough = length(Q.against) >= 2 || LAZYACCESS(proved_right, Q.accuser_name)
	if(enough && length(Q.in_favour) < length(Q.against))
		file_crime(M, "Suspected Syndicate Activity", "Reported by [english_list(Q.against)]. Wouldn't be searched.", BOT_CRIME_MINOR)
		say_after_typing(length(Q.against) >= 2 ? "[length(Q.against)] people have said so, [M.first_name()]. That wasn't a question." : "[Q.accuser_name] was right last time. Come with me.")
		Q.close("searched whether they like it or not")
		addtimer(CALLBACK(src, PROC_REF(arrest_after_a_look), WEAKREF(M)), 1 SECONDS)
		return
	say_after_typing(said_nothing ? pick("Nothing to say? I'll remember that.", "Suit yourself. I'll be keeping an eye on you.") : pick("You're within your rights. I'll be keeping an eye on you, though.", "Fine. One person's word isn't enough to make you."))
	learn_fact(BOT_FACT_CLAIM, M, null, null, "wouldn't let Security look in their bag", 0)
	Q.close("wouldn't be searched")

// ---------------------------------------------------------------------------------------------
// How it comes out
// ---------------------------------------------------------------------------------------------

/datum/bot_inquiry/proc/close(why)
	if(over)
		return
	over = TRUE
	bot_log(officer, "INQUIRY: [accused_name], [why]")
	officer.telemetry_event("inquiry", list("about" = accused_name, "by" = accuser_name, "result" = why, "against" = length(against), "in_favour" = length(in_favour)))
	QDEL_IN(src, 1 SECONDS)

/// Nothing in it. Called in over the radio, and everybody who hears that knows whose word it was.
/datum/bot_inquiry/proc/cleared(mob/living/carbon/human/M)
	if(over)
		return
	bot_tally("accusations that were nothing")
	var/on_radio = officer.has_headset()
	if(on_radio)
		officer.say_after_typing(";" + (contradicted ? "It wasn't [M.first_name()]. Got a witness." : pick("Checked [M.first_name()], nothing on them. [accuser_name] had it wrong.", "[M.first_name()]'s clean. Looked myself.")))
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == officer || B.owner == M || (on_radio && B.gym_run == officer.gym_run && !QDELETED(B.owner) && B.owner.stat == CONSCIOUS && B.has_headset()))
			B.heard_cleared(M, accuser_name)
	close("nothing in it")

/datum/bot_brain/proc/heard_cleared(mob/living/carbon/human/M, accuser_name)
	for(var/datum/bot_fact/F as anything in facts_about(M.real_name, list(BOT_FACT_CLAIM), TRUE, FALSE))
		LAZYREMOVE(F.origins, accuser_name)
		if(!length(F.origins))
			facts -= F.fact_key()
	if(accuser_name == owner.real_name)
		return
	if(length(cried_wolf) >= 12)
		cried_wolf.Cut(1, 2)
	LAZYINITLIST(cried_wolf)
	cried_wolf[accuser_name] = (cried_wolf[accuser_name] || 0) + 1
	var/mob/living/accuser = bot_mob_named(accuser_name)
	if(!accuser)
		return
	if(M == owner)
		feel(accuser, -3, "told everybody I was a traitor")
	else
		feel(accuser, is_friend(M) ? -2 : -0.5, "said [M.first_name()] was a traitor, and it was nothing")
		feel(M, 0.25)

/// They were right. They'll be listened to, and whoever stood up for the accused won't be.
/datum/bot_inquiry/proc/proved(mob/living/carbon/human/M, obj/item/found)
	if(over)
		return
	var/datum/bot_brain/B = officer
	for(var/name in against)
		if(name == B.owner.real_name)
			continue
		LAZYINITLIST(B.proved_right)
		B.proved_right[name] = (B.proved_right[name] || 0) + 1
		LAZYREMOVE(B.cried_wolf, name)
		B.feel(bot_mob_named(name), 1, "was right about [M.first_name()]")
	for(var/name in in_favour)
		LAZYINITLIST(B.cried_wolf)
		B.cried_wolf[name] = (B.cried_wolf[name] || 0) + 1
		B.feel(bot_mob_named(name), -1.5, "stood up for [M.first_name()], who had \a [found.name] on them")
		bot_tally("people who vouched for a traitor")
	if(B.has_headset())
		B.say_after_typing(";" + "[accuser_name] was right about [M.first_name()].")
	close("had \a [found.name] on them")

// ---------------------------------------------------------------------------------------------
// The one it's about
// ---------------------------------------------------------------------------------------------

/// An officer's asked to see in its bag. Somebody with something to hide says no, and so does somebody with a temper or no love for Security.
/datum/bot_brain/proc/asked_for_a_look(datum/bot_inquiry/Q)
	if(QDELETED(Q) || Q.over || QDELETED(owner) || owner.stat != CONSCIOUS || state == BOT_STATE_COMBAT)
		return
	var/mob/living/officer = Q.officer?.owner
	owner.face_atom(officer)
	var/hiding = bot_carrying_contraband(owner)
	var/line
	var/says_yes = FALSE
	if(hiding && nerve >= 0.75)
		// Brazen enough to think it won't look properly
		line = pick("Course. Have a look, nothing to hide.", "Go ahead.")
		says_yes = TRUE
	else if(hiding)
		line = pick("What? No. You can't just go through people's things.", "Got a warrant?", "No. [Q.accuser_name]'s lying.")
	else if(greytider || temper >= 0.75 || dislikes(officer))
		line = pick("No. On whose say so, [Q.accuser_name]'s?", "Get lost. I haven't done anything.", "Not without a warrant you don't.")
	else
		line = pick("What? Sure, go ahead. There's nothing in there.", "[Q.accuser_name] said that? Have a look, then.", "Fine. Make it quick.")
		says_yes = TRUE
	say_after_typing(line)
	addtimer(CALLBACK(Q, TYPE_PROC_REF(/datum/bot_inquiry, answered), says_yes), bot_typing_time(line) + 5)

/datum/bot_inquiry/proc/answered(says_yes)
	if(!over && isnull(consent))
		consent = says_yes

GLOBAL_LIST_INIT(bot_warning_words, list("security's coming", "securitys coming", "security is coming", "sec is coming", "sec's coming", "secs coming", "coming for you", "looking for you", "after you", "on its way to you", "on their way to you", "hide it", "hide your", "ditch it", "get rid of"))

/// Somebody being told Security's on its way to them, with somebody being looked into just now. Not a call for Security.
/proc/bot_is_tip_off(lower_msg)
	return length(GLOB.bot_inquiries) && bot_text_has_any(lower_msg, GLOB.bot_warning_words)

/datum/bot_brain
	/// What it's put out of the way for now, as weakrefs, and the locker they're in
	var/list/stashed
	var/datum/weakref/stashed_in

/// Somebody's told it an officer's on the way. With something in its bag it'd rather not show, it puts that in a locker while there's time.
/// One with the nerve for it keeps hold of it and talks its way through (asked_for_a_look()). TRUE if it's off to do that.
/datum/bot_brain/proc/warned(datum/bot_inquiry/Q)
	if(QDELETED(Q) || Q.over || Q.asked_at || nerve >= 0.75 || length(stashed) || !bot_carrying_contraband(owner))
		return FALSE
	if(QDELETED(owner) || owner.incapacitated() || gone_loud() || (state != BOT_STATE_WANDER && state != BOT_STATE_GOAL))
		return FALSE
	if(Q.officer?.owner in view(7, owner))
		return FALSE
	var/obj/structure/closet/best
	for(var/obj/structure/closet/C in view(9, owner))
		if(C.welded || (C.locked && !C.allowed(owner)) || (best && get_dist(owner, best) <= get_dist(owner, C)) || !can_walk_lawfully_to(C))
			continue
		best = C
	if(!best)
		return FALSE
	if(state == BOT_STATE_GOAL)
		drop_goals("Security's on its way")
	if(!assign_goal(new /datum/bot_goal/stash_it(best)))
		return FALSE
	bot_tally("warned, and hid what they had")
	bot_log(src, "INQUIRY: hiding it in [best] before [Q.officer.owner.real_name] gets here")
	return TRUE

/// Into the locker, whatever it wouldn't want found, and back for it once the officer's been and gone
/datum/bot_goal/stash_it
	doing = "putting some things away"
	var/obj/structure/closet/locker

/datum/bot_goal/stash_it/New(obj/structure/closet/C)
	. = ..()
	locker = C
	target = C

/datum/bot_goal/stash_it/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/stash_it/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(QDELETED(locker))
		return GOAL_STEP_FAIL
	if(!H.Adjacent(locker))
		return step.follow(bot, locker, 5)
	bot.stop_pursuit()
	if(!bot.open_closet(locker))
		return GOAL_STEP_FAIL
	for(var/obj/item/I in H.GetAllContents())
		if(!is_type_in_typecache(I, GLOB.bot_contraband))
			continue
		if(++step.actions > 8 || !bot.ready_in_hand(I))
			return GOAL_STEP_FAIL
		bot.use_tool_on(I, locker)
		if(bot.is_carried(I))
			H.dropItemToGround(I)
		LAZYADD(bot.stashed, WEAKREF(I))
		bot.stashed_in = WEAKREF(locker)
		return step.again(bot, 5)
	if(locker.opened)
		locker.close(H)
	addtimer(CALLBACK(bot, TYPE_PROC_REF(/datum/bot_brain, back_for_it)), rand(2 MINUTES, 4 MINUTES))
	return length(bot.stashed) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Goes back for what it hid, when there's no officer about to see
/datum/bot_brain/proc/back_for_it()
	if(QDELETED(owner) || owner.stat == DEAD || !length(stashed))
		return
	var/obj/structure/closet/C = stashed_in?.resolve()
	if(QDELETED(C))
		stashed = null
		return
	var/watched = FALSE
	for(var/mob/living/carbon/human/H in view(7, C))
		if(H != owner && H.stat == CONSCIOUS && bot_is_officer(H))
			watched = TRUE
	if(watched || state != BOT_STATE_WANDER || current_goal || !can_walk_lawfully_to(C) || !assign_goal(new /datum/bot_goal/unstash_it(C)))
		addtimer(CALLBACK(src, PROC_REF(back_for_it)), 30 SECONDS)

/datum/bot_goal/unstash_it
	doing = "getting some things out of a locker"
	var/obj/structure/closet/locker

/datum/bot_goal/unstash_it/New(obj/structure/closet/C)
	. = ..()
	locker = C
	target = C

/datum/bot_goal/unstash_it/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/unstash_it/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	if(QDELETED(locker))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(locker))
		return step.follow(bot, locker, 5)
	bot.stop_pursuit()
	if(!bot.open_closet(locker))
		return GOAL_STEP_FAIL
	for(var/datum/weakref/ref as anything in bot.stashed)
		var/obj/item/I = ref.resolve()
		if(!I || bot.is_carried(I) || !isturf(I.loc) || get_dist(I, locker) > 1)
			LAZYREMOVE(bot.stashed, ref)
			if(!I || !bot.is_carried(I))
				bot_tally("things hidden and gone when they came back")
				bot_log(bot, "INQUIRY: somebody's had it out of [locker]")
			else
				bot_tally("things hidden and got back")
			continue
		return step.fetch(bot, I)
	if(locker.opened)
		locker.close(bot.owner)
	bot.stashed_in = null
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// Everybody else
// ---------------------------------------------------------------------------------------------

/// Whoever saw something, or is sat with them, or likes them: at most three, the ones who'd know first. Each says what it knows and no more.
/datum/bot_inquiry/proc/people_speak_up()
	if(over || QDELETED(officer))
		return
	var/mob/living/carbon/human/M = accused.resolve()
	if(!M)
		return
	var/list/first = list()
	var/list/then = list()
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == officer || B.owner == M || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.gym_run != officer.gym_run || B.logged_off || B.gone_loud() || B.state == BOT_STATE_COMBAT)
			continue
		if(!B.has_headset() && !(B.owner in view(7, officer.owner)))
			continue
		var/list/says = B.what_it_has_to_say(src, M)
		if(!says || says["side"] == "warning") //friend_warns()
			continue
		if(says["saw"])
			first[B] = says
		else
			then[B] = says
	var/wait = 0
	var/spoken = 0
	for(var/datum/bot_brain/B as anything in first + then)
		if(++spoken > 3)
			break
		addtimer(CALLBACK(src, PROC_REF(speaks_up), B, first[B] || then[B]), wait)
		wait += rand(3 SECONDS, 6 SECONDS)

/// A friend stood next to them says so straight away. By the time anybody's had a think about it the officer's there.
/datum/bot_inquiry/proc/friend_warns()
	if(over || QDELETED(officer))
		return
	var/mob/living/carbon/human/M = accused.resolve()
	if(!M)
		return
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == officer || B.owner == M || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.gym_run != officer.gym_run || B.logged_off || B.gone_loud() || B.state == BOT_STATE_COMBAT || !B.has_headset())
			continue
		var/list/says = B.what_it_has_to_say(src, M)
		if(says && says["side"] == "warning")
			speaks_up(B, says)
			return

/datum/bot_inquiry/proc/speaks_up(datum/bot_brain/B, list/says)
	if(over || QDELETED(B) || QDELETED(B.owner) || B.owner.stat != CONSCIOUS)
		return
	var/near = (officer.owner in view(7, B.owner))
	var/line = (near || says["side"] == "warning" ? "" : ";") + says["line"]
	B.say_after_typing(line)
	addtimer(CALLBACK(src, PROC_REF(heard_out), B, says), bot_typing_time(line) + 5)

/// What the officer makes of it, once it's been said
/datum/bot_inquiry/proc/heard_out(datum/bot_brain/B, list/says)
	if(over || QDELETED(officer) || QDELETED(B) || QDELETED(B.owner) || B.owner.stat != CONSCIOUS)
		return
	switch(says["side"])
		if("for")
			LAZYOR(in_favour, B.owner.real_name)
			bot_tally("people who spoke up for the accused")
		if("against")
			LAZYOR(against, B.owner.real_name)
			bot_tally("witnesses who backed an accusation up")
		if("somebody else")
			contradicted = TRUE
			bot_tally("witnesses who said it was somebody else")
		if("mask")
			bot_tally("witnesses who only saw a mask")
		if("warning")
			bot_tally("friends warned they'd been accused")
			var/mob/living/carbon/human/M = accused.resolve()
			M?.bot_brain?.warned(src)
	var/datum/bot_fact/F = says["fact"]
	if(F)
		B.told_fact(F, officer.owner)
	var/mob/living/carbon/human/doer = F?.actor?.resolve()
	if(says["side"] == "somebody else" && istype(doer) && doer.stat != DEAD && !bot_is_wanted(doer))
		// Arrested on a witness's word. Murder is kill on sight, and that takes more than somebody saying so on the radio.
		officer.file_crime(doer, "Assault", "[B.owner.real_name] saw them kill [F.victim_name] in [F.place].", BOT_CRIME_MAJOR)
		bot_tally("people arrested on a witness's word")
		addtimer(CALLBACK(officer, TYPE_PROC_REF(/datum/bot_brain, arrest_after_a_look), WEAKREF(doer)), 10 SECONDS)
	bot_log(officer, "INQUIRY: [B.owner.real_name] spoke up ([says["side"]])")

/// What it knows about this: list("side", "line", "saw", "fact"), or null if that's nothing, or it keeps it to itself.
/datum/bot_brain/proc/what_it_has_to_say(datum/bot_inquiry/Q, mob/living/carbon/human/M)
	var/them = M.first_name()
	if(Q.violent)
		for(var/datum/bot_fact/F as anything in facts_about(null, list(BOT_FACT_KILLED)))
			if(F.hops || world.time > F.when + 15 MINUTES)
				continue
			if(F.actor_name == M.real_name)
				if(is_friend(M) || snitch_shy(Q.officer.owner) || !tells_things())
					return null
				return list("side" = "against", "line" = "I saw it. [F.actor_name] killed [F.victim_name] in [F.place].", "saw" = TRUE, "fact" = F)
			if(!F.actor)
				if(snitch_shy(Q.officer.owner))
					return null
				return list("side" = "mask", "line" = pick("I saw that. Whoever it was had a mask on, couldn't tell you who.", "Saw it happen in [F.place], but they had their face covered."), "saw" = TRUE)
			if(snitch_shy(Q.officer.owner) || is_friend(F.actor.resolve()))
				return null
			return list("side" = "somebody else", "line" = "That wasn't [them]. I saw it, it was [F.actor_name].", "saw" = TRUE, "fact" = F)
	else
		for(var/datum/bot_fact/F as anything in facts_about(M.real_name, list(BOT_FACT_CONTRABAND), TRUE, FALSE))
			if(F.hops || is_friend(M) || snitch_shy(Q.officer.owner) || !tells_things())
				continue
			return list("side" = "against", "line" = "I saw [them] with \a [F.detail], in [F.place].", "saw" = TRUE, "fact" = F)
	if(dislikes(M))
		return null
	var/seen_it = length(facts_about(M.real_name, list(BOT_FACT_CONTRABAND, BOT_FACT_KILLED), TRUE, FALSE))
	if(kept_company_with(M) && (!seen_it || is_friend(M)))
		return list("side" = "for", "line" = pick("[them]'s been with me. Hasn't done anything.", "[them]'s sat right here with me, what are you on about?"))
	if(!is_friend(M) || sociability < 0.35)
		return null //likes them well enough, and stays out of it
	if(LAZYACCESS(cried_wolf, Q.accuser_name) || temper >= 0.6)
		return list("side" = "for", "line" = pick("[them]? No chance. I know [them].", "Leave it out, [Q.accuser_name]. [them]'s sound."))
	// Told to their face. Over the radio the officer hears it as well.
	if(!(M in view(7, owner)) || (Q.officer.owner in view(7, owner)))
		return null
	return list("side" = "warning", "line" = pick("[them], Security's coming for you.", "[them], Security's on its way."))

/// With them now and for a bit before: a drink together, a favour, a meeting they both turned up to
/datum/bot_brain/proc/kept_company_with(mob/living/M)
	if(!(M in view(7, owner)))
		return FALSE
	for(var/datum/bot_promise/P as anything in promises)
		if(P.state == BOT_PROMISE_KEPT && P.who.resolve() == M && world.time < P.settled_at + 8 MINUTES)
			return TRUE
	return thread && (thread.a.owner == M || thread.b.owner == M)

/// Something a player says while it's being looked into. Only the officer on it answers. TRUE if it was about that.
/datum/bot_brain/proc/inquiry_heard(mob/living/talker, lower_msg, radio_freq)
	if(!length(GLOB.bot_inquiries))
		return FALSE
	for(var/datum/bot_inquiry/Q as anything in GLOB.bot_inquiries)
		if(Q.over)
			continue
		if(Q.accused.resolve() == owner && talker != Q.officer?.owner && talker.real_name != Q.accuser_name && bot_text_has_any(lower_msg, GLOB.bot_warning_words) && (hears_own_name(lower_msg) || (!radio_freq && get_dist(owner, talker) <= 3)))
			feel(talker, 1, "warned me Security was coming")
			if(warned(Q))
				say_after_typing(bot_radio_prefix(radio_freq) + pick("Cheers for the heads up.", "Right. Thanks."))
			else
				say_after_typing(bot_radio_prefix(radio_freq) + pick("Let them come, I've done nothing.", "For what? Fine, whatever."))
			return TRUE
		if(Q.officer != src)
			continue
		var/mob/living/carbon/human/M = Q.accused.resolve()
		if(!M)
			continue
		if(talker.real_name == Q.accuser_name && bot_text_has_any(lower_msg, GLOB.bot_retract_words))
			say_after_typing(bot_radio_prefix(radio_freq) + pick("Right. Don't do that again.", "Then don't say it on the radio."))
			LAZYINITLIST(cried_wolf)
			cried_wolf[talker.real_name] = (cried_wolf[talker.real_name] || 0) + 1
			Q.close("taken back")
			bot_tally("accusations taken back")
			if(istype(current_goal, /datum/bot_goal/look_into))
				drop_goals("they've taken it back")
			return TRUE
		if(talker == M)
			if(!Q.asked_at || !isnull(Q.consent) || get_dist(owner, talker) > 4)
				continue
			if(bot_text_has_any(lower_msg, GLOB.bot_refuse_words))
				Q.consent = FALSE
				return TRUE
			if(bot_text_has_any(lower_msg, GLOB.bot_consent_words))
				Q.consent = TRUE
				return TRUE
			continue
		if(bot_text_has_any(lower_msg, GLOB.bot_vouch_words) && (bot_person_named(lower_msg, talker, list(talker, owner)) == M || !radio_freq))
			if(LAZYACCESS(cried_wolf, talker.real_name))
				say_after_typing(bot_radio_prefix(radio_freq) + pick("Your word's not worth much, [talker.first_name()].", "Coming from you?"))
				return TRUE
			LAZYOR(Q.in_favour, talker.real_name)
			say_after_typing(bot_radio_prefix(radio_freq) + pick("Noted. I'll bear it in mind.", "Alright, [talker.first_name()]. Noted."))
			bot_tally("players who vouched for somebody")
			return TRUE
	return FALSE
