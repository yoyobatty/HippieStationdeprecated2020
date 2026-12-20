// Borrowing and lending, and waiting on an order: the promises (bot_promises.dm) that have a thing in them.
//
//  - "Has anybody got a crowbar going spare?" (ask_where(), bot_knowledge.dm): somebody carrying one they can do without says so, the one
//    who asked walks over, and it's handed across. Both of them remember it. A player can say "I've got one" and lend theirs.
//  - The conscientious bring it back once they're free. The rest forget until they're asked, and a greytider or two has never seen it.
//  - What the owner does about it is up to who they are: ask on the radio, go and stand in front of them, or say nothing and never
//    lend them anything again.
//  - Asked to lend something by a player, the same goes for the player (lend_tool(), bot_chatter.dm).
//  - A dish radioed in from the other end of the station is brought over, and the one who asked waits for it, asks after it, and
//    eats it once it's there (the cook's half is in goals/recipe_engine.dm).

/// How long something's lent for before it's due back
#define BOT_LOAN_TIME (4 MINUTES)
/// After this the owner stops expecting it
#define BOT_LOAN_WRITTEN_OFF (14 MINUTES)
/// Nobody crosses the whole station to borrow a screwdriver
#define BOT_LOAN_REACH 70
/// How long it listens for "I've got one" after asking
#define BOT_LOAN_LISTEN (45 SECONDS)

/// The everyday things people lend each other
GLOBAL_LIST_INIT(bot_lendable, typecacheof(list(
	/obj/item/crowbar, /obj/item/wrench, /obj/item/screwdriver, /obj/item/wirecutters, /obj/item/weldingtool, /obj/item/multitool, /obj/item/flashlight,
	/obj/item/storage/toolbox, /obj/item/storage/firstaid, /obj/item/clothing/gloves/color/yellow, /obj/item/reagent_containers/glass/beaker, /obj/item/scalpel,
	/obj/item/analyzer, /obj/item/t_scanner, /obj/item/healthanalyzer, /obj/item/extinguisher)))

/datum/bot_brain
	/// What it's asked the radio for lately, the oldest first, and until when an "I've got one" is the answer
	var/list/loan_wanted
	var/offers_heard_until = 0
	/// real_name -> what they never gave back
	var/list/kept_from_me
	/// What it's lent or given somebody, as weakrefs -> until when it leaves it be
	var/list/given_away

/// What it has on it of this sort that it could hand somebody, or null
/datum/bot_brain/proc/spare_one(item_type)
	var/obj/item/I = find_carried_tool(item_type)
	if(!I || !is_type_in_typecache(I, GLOB.bot_lendable) || HAS_TRAIT(I, TRAIT_NODROP) || (I in owner.get_equipped_items()) || borrowed(I))
		return null
	return I

/// The promise to bring this back, if it's somebody else's
/datum/bot_brain/proc/borrowed(obj/item/I)
	for(var/datum/bot_promise/P as anything in promises)
		if(P.kind == BOT_PROMISE_RETURN && P.state == BOT_PROMISE_OPEN && P.thing?.resolve() == I)
			return P
	return null

/// What of its own they've still got, by name, or null
/datum/bot_brain/proc/lent_out_to(mob/living/M)
	return promise_with(M, BOT_PROMISE_LENT)?.thing_name

/// Whether it'd lend them one. Its own trade's tools only go to somebody it likes or owes.
/datum/bot_brain/proc/would_lend(mob/living/M, item_type)
	if(trusts_not(M) || LAZYACCESS(kept_from_me, M.real_name) || gone_loud() || promise_with(M, BOT_PROMISE_LENT))
		return FALSE
	if(owes_them(M) || is_friend(M))
		return TRUE
	if(greytider || is_security_job())
		return FALSE
	if(department() == "engineering" && !ispath(item_type, /obj/item/flashlight))
		return FALSE
	if(department() == "medical" && ispath(item_type, /obj/item/storage/firstaid))
		return FALSE
	return gym_run ? sociability >= 0.4 : prob(30 + 60 * sociability)

// ---------------------------------------------------------------------------------------------
// Between bots
// ---------------------------------------------------------------------------------------------

/// It's just asked the radio for one (ask_where(), bot_knowledge.dm). Somebody near enough who has one to spare offers it.
/datum/bot_brain/proc/loan_sought(item_type)
	if(greytider && prob(50)) //it'd sooner just take one
		return FALSE
	if(world.time >= offers_heard_until)
		loan_wanted = null
	LAZYOR(loan_wanted, item_type)
	offers_heard_until = world.time + BOT_LOAN_LISTEN
	var/datum/bot_brain/lender
	var/best_dist
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == src || QDELETED(B.owner) || B.owner.stat != CONSCIOUS || B.owner.z != owner.z || B.gym_run != gym_run || B.logged_off || !B.has_headset())
			continue
		if(B.state == BOT_STATE_COMBAT || B.state == BOT_STATE_ARREST || (B.current_goal && !B.current_goal.lawful))
			continue
		var/dist = get_dist(owner, B.owner)
		if(dist > BOT_LOAN_REACH || (lender && dist >= best_dist) || !B.spare_one(item_type) || !B.would_lend(owner, item_type))
			continue
		lender = B
		best_dist = dist
	if(!lender)
		return FALSE
	bot_tally("loans offered")
	addtimer(CALLBACK(lender, PROC_REF(offer_loan), WEAKREF(owner), item_type), rand(4 SECONDS, 7 SECONDS))
	return TRUE

/datum/bot_brain/proc/offer_loan(datum/weakref/ref, item_type)
	var/mob/living/carbon/human/M = ref?.resolve()
	var/obj/item/I = spare_one(item_type)
	if(!istype(M) || !M.bot_brain || !(item_type in M.bot_brain.loan_wanted) || !I || QDELETED(owner) || owner.stat != CONSCIOUS)
		return
	var/line = ";" + pick("[M.first_name()], you can borrow mine. I'm in [get_area_name(owner, TRUE)].", "Got \a [I.name] you can borrow, [M.first_name()]. [get_area_name(owner, TRUE)].")
	say_after_typing(line)
	addtimer(CALLBACK(M.bot_brain, PROC_REF(offered_loan), WEAKREF(owner), item_type), bot_typing_time(line) + rand(10, 20))

/// Somebody's said it can borrow theirs: it goes over for it, now or once it's done with what it's on. Either way they're answered: 20 of 25
/// offers in nine shifts got no reply, the one who'd asked being in the middle of something.
/datum/bot_brain/proc/offered_loan(datum/weakref/ref, item_type, ask_until)
	var/mob/living/carbon/human/lender = ref?.resolve()
	if(!istype(lender) || lender.stat == DEAD || QDELETED(owner) || owner.stat != CONSCIOUS || gone_loud())
		return FALSE
	var/near = (lender in view(7, owner))
	if(find_carried_tool(item_type))
		if(!ask_until)
			say_after_typing((near ? "" : ";") + pick("Found one, thanks [lender.first_name()].", "Sorted now, [lender.first_name()]. Cheers though."))
		return FALSE
	offers_heard_until = 0
	if(state == BOT_STATE_WANDER && !current_goal && !goal_chain_pending)
		if(!can_walk_lawfully_to(lender))
			bot_tally("loans not taken up")
			say_after_typing(";" + pick("Can't get in there, [lender.first_name()]. Thanks anyway.", "I'm not allowed in there, [lender.first_name()]. Never mind."))
			return FALSE
		if(assign_goal(new /datum/bot_goal/collect_loan(lender, item_type)))
			if(!ask_until)
				say_after_typing(near ? "Cheers, coming." : ";" + pick("Thanks, [lender.first_name()]. Coming to you.", "Cheers [lender.first_name()], on my way."))
			return TRUE
	if(!ask_until)
		ask_until = world.time + 3 MINUTES
		say_after_typing((near ? "" : ";") + pick("Cheers, [lender.first_name()]. I'll come by in a bit.", "Nice one, [lender.first_name()]. Give me a minute."))
	else if(world.time > ask_until)
		bot_tally("loans not taken up")
		return FALSE
	addtimer(CALLBACK(src, PROC_REF(offered_loan), ref, item_type, ask_until), 4 SECONDS)
	return FALSE

/// Walks over to whoever's lending it one, and picks it up when they put it down.
/datum/bot_goal/collect_loan
	lawful = TRUE
	var/datum/weakref/lender_ref
	var/item_type
	/// A player saying they've got one could mean any of the things it's just asked for
	var/list/wanted
	var/obj/item/lent
	/// A player gets this long with it stood there to put theirs down
	var/wait_until = 0

/datum/bot_goal/collect_loan/New(mob/living/carbon/human/lender, item_type)
	. = ..()
	lender_ref = WEAKREF(lender)
	src.item_type = item_type
	wanted = list(item_type)
	target = lender
	var/obj/item/kind = item_type
	doing = "borrowing \a [initial(kind.name)] off [lender.first_name()]"

/datum/bot_goal/collect_loan/resolve_target(datum/bot_brain/bot)
	target = lender_ref?.resolve()

/datum/bot_goal/collect_loan/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/collect_loan/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/carbon/human/lender = lender_ref?.resolve()
	if(QDELETED(lender) || lender.stat != CONSCIOUS)
		return GOAL_STEP_FAIL
	if(lent)
		if(QDELETED(lent))
			return GOAL_STEP_FAIL
		if(!bot.is_carried(lent))
			return isturf(lent.loc) ? step.fetch(bot, lent) : GOAL_STEP_FAIL
		bot.took_loan(lender, lent)
		return GOAL_STEP_SUCCESS
	if(!H.Adjacent(lender))
		return step.follow(bot, lender)
	bot.stop_pursuit()
	H.face_atom(lender)
	var/datum/bot_brain/B = lender.bot_brain
	if(B)
		lent = B.hand_over_loan(H, item_type)
		return lent ? step.again(bot, 10) : GOAL_STEP_FAIL
	for(var/obj/item/I in range(1, lender))
		if(!isturf(I.loc) || I.anchored)
			continue
		for(var/type in wanted)
			if(istype(I, type))
				lent = I
				return step.again(bot, 5)
	if(!wait_until)
		wait_until = world.time + 25 SECONDS
		var/obj/item/kind = item_type
		bot.say_after_typing(pick("Hey, about that [initial(kind.name)]?", "Can I borrow that [initial(kind.name)], then?"))
	if(world.time > wait_until)
		bot.say_after_typing(pick("Never mind, then.", "Another time."))
		return GOAL_STEP_FAIL
	step.actions-- //stood waiting on them isn't another try
	return step.again(bot, 10)

/// Puts it down in front of whoever's borrowing it. Hands are all the game has for passing something over.
/datum/bot_brain/proc/hand_over_loan(mob/living/carbon/human/M, item_type)
	var/obj/item/I = spare_one(item_type)
	if(!I || lent_out_to(M) || state == BOT_STATE_COMBAT || owner.incapacitated()) //one thing at a time, said yes to both or not
		return null
	owner.face_atom(M)
	if(!ready_in_hand(I))
		return null
	owner.dropItemToGround(I)
	lend_out(I, M)
	return I

/// Given or lent to somebody: lying at their feet, it isn't there for the taking. A bot that had just brought a player a wrench strolled
/// past nine seconds later and picked it up again.
/datum/bot_brain
	/// A dish it couldn't get to whoever ordered it, to go on the counter (put_order_out())
	var/datum/weakref/order_to_put_out
	var/order_put_out_tries = 0
	var/next_put_out = 0

/// Weak references to things put down for somebody -> list(who it's for, until when). The cook brought an omelette over to Cargo, saw it on the
/// floor a minute later on its stroll, and ate it.
GLOBAL_LIST_EMPTY(bot_set_aside_things)

/proc/bot_set_aside(obj/item/I, mob/living/M)
	for(var/datum/weakref/ref as anything in GLOB.bot_set_aside_things)
		if(GLOB.bot_set_aside_things[ref][2] < world.time || !ref.resolve())
			GLOB.bot_set_aside_things -= ref
	GLOB.bot_set_aside_things[WEAKREF(I)] = list(WEAKREF(M), world.time + 6 MINUTES)

/proc/bot_set_aside_for_another(obj/item/I, mob/living/me)
	if(!length(GLOB.bot_set_aside_things) || !I.weak_reference)
		return FALSE
	var/list/L = GLOB.bot_set_aside_things[I.weak_reference]
	return L && L[2] > world.time && L[1] != me.weak_reference

/datum/bot_brain/proc/not_mine_now(obj/item/I)
	LAZYSET(let_go_of, WEAKREF(I), world.time + 10 MINUTES)
	LAZYSET(given_away, WEAKREF(I), world.time + 10 MINUTES)
	if(length(given_away) > 10)
		given_away.Cut(1, 2)

/// Asked for a lend of something from across the room: it takes it over
/datum/bot_brain/proc/bring_loan(mob/living/carbon/human/M, obj/item/I)
	return istype(M) && state == BOT_STATE_WANDER && !current_goal && !goal_chain_pending && is_type_in_typecache(I, GLOB.bot_lendable) && can_walk_lawfully_to(M) && assign_goal(new /datum/bot_goal/deliver_item/lend(I, M))

/datum/bot_goal/deliver_item/lend
	doing = "lending somebody something"

/datum/bot_goal/deliver_item/lend/on_success(datum/bot_brain/bot)
	. = ..()
	var/mob/living/carbon/human/M = who_ref?.resolve()
	if(M && !QDELETED(thing))
		bot.lend_out(thing, M)

/// What it says handing it over, and what it remembers
/datum/bot_brain/proc/lend_out(obj/item/I, mob/living/M)
	var/datum/bot_promise/P = make_promise(BOT_PROMISE_LENT, M, BOT_LOAN_TIME, BOT_LOAN_WRITTEN_OFF)
	if(!P)
		return
	P.thing = WEAKREF(I)
	P.thing_name = I.name
	P.item_type = I.type
	not_mine_now(I)
	for(var/type in my_kit()) //it'll have this one back. Not off to fetch another the moment it's handed it over
		if(istype(I, type))
			LAZYSET(kit_rests, type, world.time + BOT_LOAN_TIME + 5 MINUTES)
	P.next_chase = P.due + (strictness >= 0.6 ? 1 MINUTES : 3 MINUTES)
	bot_tally("things lent")
	bot_log(src, "PROMISE: lent [M] \the [I]")

/datum/bot_brain/proc/took_loan(mob/living/lender, obj/item/I)
	var/datum/bot_promise/P = make_promise(BOT_PROMISE_RETURN, lender, BOT_LOAN_TIME, BOT_LOAN_WRITTEN_OFF)
	if(!P)
		return
	P.thing = WEAKREF(I)
	P.thing_name = I.name
	P.item_type = I.type
	P.chases = remembers_to_give_back() ? 1 : 0
	loan_wanted = null
	bot_tally("things borrowed")
	bot_log(src, "PROMISE: borrowed [lender]'s [I.name][P.chases ? "" : ", and won't think of it again till it's asked"]")
	say_after_typing(pick("Thanks. I'll bring it back.", "Cheers, [lender.first_name()]. You'll get it back.", "Lifesaver. Back in a bit."))
	feel(lender, 1, "lent me \a [I.name]")
	// Whatever it was it couldn't do without one gets another look
	for(var/datum/bot_duty/D as anything in my_duties(BOT_DUTY_WORK))
		duty_next_check[D] = min(duty_next_check[D], world.time + 5 SECONDS)

/// Whether it brings things back without being asked
/datum/bot_brain/proc/remembers_to_give_back()
	return diligence >= 0.45 && !greytider

// ---------------------------------------------------------------------------------------------
// Getting it back
// ---------------------------------------------------------------------------------------------

/// Something it borrowed. `chases` is 0 while it's slipped its mind.
/datum/bot_promise/proc/look_borrowed(mob/living/M)
	var/obj/item/I = thing?.resolve()
	if(!I)
		settle(BOT_PROMISE_FELL_THROUGH, "it's gone")
		own_up(M)
		if(chases)
			tell("[M.first_name()], your [thing_name]'s gone. Sorry, I owe you one.")
			holder.owe(M, "lost their [thing_name]")
		return
	if(world.time > expires)
		settle(BOT_PROMISE_FELL_THROUGH, "never gave it back")

/// Free, and it's remembered it or been asked: takes it back to them.
/datum/bot_promise/proc/take_it_back()
	if(!chases)
		return FALSE
	var/mob/living/carbon/human/M = who.resolve()
	var/obj/item/I = thing?.resolve()
	if(!istype(M) || !I || M.stat == DEAD)
		return FALSE
	next_try = world.time + 30 SECONDS
	if(!holder.is_carried(I))
		// Put down somewhere while it was using it
		if(!isturf(I.loc) || I.z != holder.owner.z || ++tries > 3 || !holder.can_walk_lawfully_to(I))
			bot_log(holder, "PROMISE: [who_name]'s [thing_name] is in [I.loc] now")
			settle(BOT_PROMISE_FELL_THROUGH, "lost it")
			own_up(M)
			tell("[M.first_name()], I've lost your [thing_name]. Sorry, I owe you one.")
			holder.owe(M, "lost their [thing_name]")
			return FALSE
		return holder.assign_goal(new /datum/bot_goal/take_item/exact(I))
	if(++tries > 5)
		settle(BOT_PROMISE_FELL_THROUGH, "couldn't get to them")
		tell("[M.first_name()], can't get to you with your [thing_name]. Come and get it, I'm in [get_area_name(holder.owner, TRUE)].")
		return FALSE
	return holder.assign_goal(new /datum/bot_goal/deliver_item/give_back(I, M))

/// Told it's lost, whoever lent it stops waiting on it. Better than never hearing, and it'll think twice.
/datum/bot_promise/proc/own_up(mob/living/lender)
	var/mob/living/carbon/human/H = lender
	if(!istype(H) || !H.bot_brain)
		return
	var/datum/bot_promise/theirs = H.bot_brain.promise_with(holder.owner, BOT_PROMISE_LENT)
	if(theirs?.settle(BOT_PROMISE_FELL_THROUGH, "they lost it"))
		theirs.holder.feel(holder.owner, -1, "lost my [theirs.thing_name]")

/datum/bot_goal/deliver_item/give_back
	doing = "giving something back"

/// No way to them just now, shut in an office or the like. It tries again later, and says so the once.
/datum/bot_goal/deliver_item/give_back/on_give_up(datum/bot_brain/bot)
	var/mob/living/carbon/human/M = who_ref?.resolve()
	var/datum/bot_promise/P = bot.borrowed(thing)
	if(!P || !M)
		return
	P.next_try = world.time + 2 MINUTES
	if(P.tries <= 1)
		P.tell("Got your [P.thing_name] here, [M.first_name()], but I can't get to you. I'll try again in a bit.")

/datum/bot_goal/deliver_item/give_back/on_success(datum/bot_brain/bot)
	. = ..()
	var/mob/living/carbon/human/M = who_ref?.resolve()
	bot.not_mine_now(thing)
	var/datum/bot_promise/P = bot.borrowed(thing)
	if(!P || !P.settle(BOT_PROMISE_KEPT))
		return
	bot_tally("things given back")
	if(M?.bot_brain)
		M.bot_brain.loan_returned(bot.owner, thing)

/// Its own thing's been set down by it. It picks it up, and thinks the better of whoever brought it back.
/datum/bot_brain/proc/loan_returned(mob/living/M, obj/item/I)
	var/datum/bot_promise/P = promise_with(M, BOT_PROMISE_LENT)
	if(!P?.settle(BOT_PROMISE_KEPT, P.chases ? "after I asked" : null))
		return
	feel(M, P.chases ? 0.5 : 1.5, "brought my [P.thing_name] back")
	LAZYREMOVE(kept_from_me, M.real_name)
	P.tell(P.chases ? pick("About time.", "Thanks. Finally.") : pick("Cheers, [M.first_name()].", "Oh, nice one. Thanks.", "Ta. Any time."))
	pick_up_my_own(WEAKREF(I))

/datum/bot_brain/proc/pick_up_my_own(datum/weakref/ref, tries = 0)
	var/obj/item/I = ref?.resolve()
	if(!I || !isturf(I.loc) || QDELETED(owner) || get_dist(owner, I) > 4 || tries > 8)
		return
	if(state == BOT_STATE_WANDER && !current_goal && !goal_chain_pending && owner.stat == CONSCIOUS)
		if(assign_goal(new /datum/bot_goal/take_item/exact(I)))
			return
	addtimer(CALLBACK(src, PROC_REF(pick_up_my_own), ref, tries + 1), 4 SECONDS)

/// Something it's lent out
/datum/bot_promise/proc/look_lent(mob/living/M)
	var/obj/item/I = thing?.resolve()
	if(I && holder.is_carried(I) && world.time > made + 10 SECONDS)
		got_it_back(M)
		return
	if(I && isturf(I.loc) && world.time > made + 30 SECONDS && get_dist(holder.owner, I) <= 2 && (I in view(3, holder.owner)))
		due = world.time //lying there by it: it picks it up (go_and_ask_for_it())
		return
	if(world.time > expires)
		never_got_it_back(M)
		return
	if(world.time < next_chase || !holder.speaks_up_about_it() || chases >= 3)
		return
	next_chase = world.time + 2 MINUTES
	chases++
	var/line = holder.mood_pick(
		list("[M.first_name()], are you done with my [thing_name]?", "Could I have my [thing_name] back when you get a second, [M.first_name()]?"),
		list("[M.first_name()], I need my [thing_name] back.", "You finished with my [thing_name], [M.first_name()]?"),
		list("[M.first_name()]. My [thing_name]. Today, please.", "Oi, [M.first_name()], where's my [thing_name]?"))
	if(!tell(line))
		return
	bot_tally("asked for something back")
	var/mob/living/carbon/human/H = M
	if(istype(H) && H.bot_brain)
		addtimer(CALLBACK(H.bot_brain, TYPE_PROC_REF(/datum/bot_brain, asked_for_it_back), src), bot_typing_time(line) + rand(5, 20))

/// The shy don't ask. They just don't lend them anything again.
/datum/bot_brain/proc/speaks_up_about_it()
	return sociability >= 0.35 || temper >= 0.55

/// Asked once and nothing came of it, the short-tempered go and stand in front of them.
/datum/bot_promise/proc/go_and_ask_for_it()
	var/mob/living/carbon/human/M = who.resolve()
	var/obj/item/I = thing?.resolve()
	if(!istype(M) || !I)
		return FALSE
	if(isturf(I.loc) && I.z == holder.owner.z && get_dist(holder.owner, I) <= (told_its_back ? 30 : 3) && holder.can_walk_lawfully_to(I))
		next_try = world.time + 10 SECONDS
		return holder.assign_goal(new /datum/bot_goal/take_item/exact(I))
	if(!chases || holder.temper < 0.55 || ++tries > 2 || M.z != holder.owner.z || M.stat != CONSCIOUS)
		return FALSE
	next_try = world.time + 2 MINUTES
	if(!holder.can_walk_lawfully_to(M) || !holder.assign_goal(new /datum/bot_goal/want_it_back(src, M)))
		return FALSE
	bot_tally("went round to get something back")
	return TRUE

/// Stands in front of whoever's got its thing until they hand it over, or plainly aren't going to.
/datum/bot_goal/want_it_back
	lawful = TRUE
	var/datum/bot_promise/promise
	var/datum/weakref/who_ref
	var/asked_at = 0

/datum/bot_goal/want_it_back/New(datum/bot_promise/P, mob/living/carbon/human/M)
	. = ..()
	promise = P
	who_ref = WEAKREF(M)
	target = M
	doing = "getting my [P.thing_name] back off [M.first_name()]"

/datum/bot_goal/want_it_back/resolve_target(datum/bot_brain/bot)
	target = who_ref?.resolve()

/datum/bot_goal/want_it_back/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/want_it_back/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/M = who_ref?.resolve()
	var/obj/item/I = promise?.thing?.resolve()
	if(!M || !I || promise.state != BOT_PROMISE_OPEN)
		return GOAL_STEP_SUCCESS
	if(bot.is_carried(I))
		promise.got_it_back(M)
		return GOAL_STEP_SUCCESS
	if(isturf(I.loc) && get_dist(bot.owner, I) <= 3)
		return step.fetch(bot, I)
	if(!bot.owner.Adjacent(M) && !asked_at)
		return step.follow(bot, M)
	bot.stop_pursuit()
	bot.owner.face_atom(M)
	if(!asked_at)
		asked_at = world.time
		bot.say_after_typing(pick("[M.first_name()]. My [promise.thing_name]. Now, please.", "I'll have my [promise.thing_name] back, thanks.", "You've still got my [promise.thing_name]."))
		if(M.bot_brain)
			addtimer(CALLBACK(M.bot_brain, TYPE_PROC_REF(/datum/bot_brain, asked_to_face_for_it), promise), 2 SECONDS)
	if(world.time > asked_at + 20 SECONDS)
		promise.never_got_it_back(M)
		return GOAL_STEP_SUCCESS
	step.actions--
	return step.again(bot, 10)

/datum/bot_promise/proc/got_it_back(mob/living/M)
	if(!settle(BOT_PROMISE_KEPT, chases ? "after I asked" : null))
		return
	bot_tally("things got back")
	holder.feel(M, chases ? 0.5 : 1.5, "gave my [thing_name] back")
	LAZYREMOVE(holder.kept_from_me, who_name)
	if((M in view(7, holder.owner)) && world.time > holder.next_answer_time + 10 SECONDS) //it's only just said thanks otherwise
		tell(chases ? pick("Thank you.", "Right. Thanks.") : pick("Cheers, [M.first_name()].", "Oh, thanks for bringing it back."))

/// It isn't coming back. It remembers who had it.
/datum/bot_promise/proc/never_got_it_back(mob/living/M)
	if(!settle(BOT_PROMISE_STOOD_UP, "never got it back"))
		return
	bot_tally("things never given back")
	if(length(holder.kept_from_me) >= 12)
		holder.kept_from_me.Cut(1, 2)
	LAZYSET(holder.kept_from_me, who_name, thing_name)
	holder.feel(M, chases ? -3 : -2, "never gave my [thing_name] back")
	if(holder.speaks_up_about_it())
		tell(pick("Keep it, then. See if I lend you anything again.", "Fine. Last time I lend you anything, [M.first_name()]."))
	else
		bot_log(holder, "PROMISE: says nothing, but [who_name] isn't borrowing anything again")

/// The owner's asked over the radio
/datum/bot_brain/proc/asked_for_it_back(datum/bot_promise/theirs)
	if(QDELETED(theirs) || theirs.state != BOT_PROMISE_OPEN || QDELETED(owner) || owner.stat != CONSCIOUS || !has_headset() || logged_off || gone_loud())
		return
	var/mob/living/lender = theirs.holder.owner
	var/datum/bot_promise/mine = promise_with(lender, BOT_PROMISE_RETURN)
	if(!mine || state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return
	if(holding_out_on(lender))
		say_after_typing(";" + pick("What [mine.thing_name]?", "Don't know what you're on about.", "Never seen it."))
		bot_tally("denied borrowing something")
		return
	mine.chases++
	mine.due = world.time
	mine.next_try = 0
	mine.tries = 0
	mine.expires = max(mine.expires, world.time + 5 MINUTES)
	var/doing = busy_with()
	say_after_typing(";" + (doing ? pick("Oh, right. Once I'm done [doing].", "Yeah, sorry, I'll bring it over. Just [doing].") : pick("Oh damn, forgot. Bringing it now.", "Sorry, coming over with it.")))
	theirs.next_chase = world.time + 3 MINUTES

/// Somebody who keeps what it's lent: a greytider, or a bot that can't stand them
/datum/bot_brain/proc/holding_out_on(mob/living/lender)
	return (greytider && diligence < 0.6 && !is_friend(lender)) || dislikes(lender)

/// The owner's stood in front of it
/datum/bot_brain/proc/asked_to_face_for_it(datum/bot_promise/theirs)
	if(QDELETED(theirs) || QDELETED(owner) || owner.stat != CONSCIOUS)
		return
	var/mob/living/lender = theirs.holder.owner
	var/datum/bot_promise/mine = promise_with(lender, BOT_PROMISE_RETURN)
	var/obj/item/I = mine?.thing?.resolve()
	if(!I || !is_carried(I))
		say_after_typing(pick("I don't have it. Sorry.", "Lost it. My bad."))
		mine?.settle(BOT_PROMISE_FELL_THROUGH, "lost it")
		mine?.own_up(lender)
		owe(lender, "lost their [mine?.thing_name]")
		return
	if(holding_out_on(lender) && nerve >= 0.6)
		say_after_typing(pick("Finders keepers.", "It's mine now.", "Make me."))
		return
	owner.face_atom(lender)
	if(!ready_in_hand(I))
		return
	owner.dropItemToGround(I)
	mine.settle(BOT_PROMISE_KEPT, "when they came for it")
	say_after_typing(pick("Alright, alright. Here.", "Here. Sorry, meant to bring it.", "Yeah, here you go."))

// ---------------------------------------------------------------------------------------------
// Players
// ---------------------------------------------------------------------------------------------

GLOBAL_LIST_INIT(bot_lend_offer_words, list("i've got one", "ive got one", "i got one", "i have one", "borrow mine", "have mine", "use mine", "got one here", "take mine", "here's one", "heres one", "can lend you", "lend you"))

/// What a player says about something lent, or lending it something. Null if it's neither.
/datum/bot_brain/proc/loan_talk(mob/living/talker, lower_msg, radio_freq, to_me)
	// What they say to its asking them for a lend (foundation/another_way.dm)
	var/datum/bot_goal/collect_loan/ask/asking = current_goal
	if(istype(asking) && asking.target == talker)
		var/answer = asking.heard_back(lower_msg)
		if(answer)
			return answer
	// "I've got one", to its asking the radio for something
	if(loan_wanted && world.time < offers_heard_until && bot_text_has_any(lower_msg, GLOB.bot_lend_offer_words))
		if(state != BOT_STATE_WANDER || !can_walk_lawfully_to(talker))
			return pick("Thanks, but I've got something on now.", "Can't get to you, but thanks.")
		offers_heard_until = 0
		// Which of them: the one they've named, or have in their hand, or else the last thing it asked for
		var/meant
		for(var/type in loan_wanted)
			var/obj/item/kind = type
			if((locate(type) in talker.held_items) || findtext(lower_msg, initial(kind.name)))
				meant = type
		var/datum/bot_goal/collect_loan/G = new(talker, meant || loan_wanted[length(loan_wanted)])
		if(!meant)
			G.wanted = loan_wanted.Copy()
		if(!assign_goal(G))
			return null
		bot_tally("loans offered by a player")
		return pick("Cheers, [talker.first_name()]. Coming to you.", "You're a lifesaver. On my way.")
	var/datum/bot_promise/mine = promise_with(talker, BOT_PROMISE_RETURN)
	if(mine)
		if(bot_text_has_any(lower_msg, list("keep it", "you can have it", "it's yours", "its yours", "don't need it back", "dont need it back")))
			mine.settle(BOT_PROMISE_KEPT, "they said to keep it")
			feel(talker, 0.5)
			return pick("Really? Thanks.", "Nice one, cheers.")
		if(bot_text_has_any(lower_msg, list("back", "where's my", "wheres my", "where is my", "give me my", "i need my", "done with", "finished with")) && (findtext(lower_msg, "my") || findtext(lower_msg, "it") || findtext(lower_msg, "the")))
			if(holding_out_on(talker))
				return "What [mine.thing_name]?"
			mine.chases++
			mine.due = world.time
			mine.next_try = 0
			mine.tries = 0
			var/doing = busy_with()
			return doing ? pick("Yeah, soon as I'm done [doing].", "Sorry, yes. Just [doing] first.") : pick("Sure, bringing it over.", "Oh, right. Here.")
	var/datum/bot_promise/lent = promise_with(talker, BOT_PROMISE_LENT)
	if(lent)
		if(bot_text_has_any(lower_msg, list("lost it", "lost your", "broke it", "broke your", "don't have it", "dont have it", "it's gone", "its gone", "got stolen")))
			lent.settle(BOT_PROMISE_FELL_THROUGH, "they said it's lost")
			feel(talker, -0.5)
			return pick("Right. Thanks for saying, at least.", "Great. Well, thanks for telling me.")
		if(bot_text_has_any(lower_msg, list("here's your", "heres your", "your [lowertext(lent.thing_name)]", "have it back", "brought it back", "bringing it back", "here you go", "take it back", "returning")) && !findtext(lower_msg, "?"))
			lent.due = world.time
			lent.next_try = 0
			lent.told_its_back = TRUE
			var/obj/item/I = lent.thing?.resolve()
			if(I && isturf(I.loc) && (I in view(7, owner)) && can_walk_lawfully_to(I))
				if(state == BOT_STATE_WANDER && !current_goal)
					assign_goal(new /datum/bot_goal/take_item/exact(I))
				return pick("Oh, nice. Thanks.", "Cheers.")
			return pick("Just put it down by me.", "Pop it down here, thanks.")
		if(bot_text_has_any(lower_msg, GLOB.bot_promise_delay_words) || bot_text_has_any(lower_msg, list("still using it", "need it a bit", "not done", "bit longer", "still need it")))
			lent.next_chase = world.time + 4 MINUTES
			lent.expires = max(lent.expires, world.time + 8 MINUTES)
			return pick("Alright, no rush.", "Okay, but I do need it back.")
	if(to_me && bot_text_has_any(lower_msg, list("sorry", "my bad")) && LAZYACCESS(kept_from_me, talker.real_name))
		var/thing = kept_from_me[talker.real_name]
		kept_from_me -= talker.real_name
		feel(talker, 1)
		return pick("About my [thing]? Forget it.", "Fine. But I'm counting my [thing]s.")
	return null

// ---------------------------------------------------------------------------------------------
// Waiting on an order
// ---------------------------------------------------------------------------------------------

/// The cook's taken its order (food_order/attend(), goals/recipe_engine.dm): it waits for that.
/datum/bot_brain/proc/expect_order(mob/living/cook)
	var/datum/bot_promise/P = make_promise(BOT_PROMISE_ORDER, cook, 0, 9 MINUTES)
	if(!P)
		return
	P.next_chase = world.time + 4 MINUTES
	meal_retry_time = max(meal_retry_time, world.time + 5 MINUTES)
	bot_tally("orders waited for")

/// Its food's out: set down by it, or on the kitchen's counter.
/datum/bot_brain/proc/order_ready(mob/living/cook, obj/item/dish)
	var/datum/bot_promise/P = promise_with(cook, BOT_PROMISE_ORDER)
	if(P && dish)
		P.thing = WEAKREF(dish)
		P.thing_name = dish.name
		P.expires = world.time + 5 MINUTES
		bot_set_aside(dish, owner)

/// No way to whoever ordered it, behind a door its ID doesn't open. It goes on the counter, they're told, and they come for it when they're free.
/datum/bot_brain/proc/leave_order_out(obj/item/reagent_containers/food/snacks/dish, mob/living/carbon/human/who)
	if(!istype(dish) || !is_carried(dish) || !find_serving_table())
		return FALSE
	who.bot_brain?.order_ready(owner, dish)
	if(has_headset())
		say_after_typing(";Can't get in to you, [who.first_name()]. I'll leave your [dish.name] on the kitchen counter.")
	bot_tally("orders left on the counter for them")
	bot_set_aside(dish, who)
	order_to_put_out = WEAKREF(dish)
	order_put_out_tries = 0
	next_put_out = 0
	return TRUE

/// Before anything else it's got on (mind_promises())
/datum/bot_brain/proc/put_order_out()
	var/obj/item/dish = order_to_put_out.resolve()
	if(!dish || !is_carried(dish) || order_put_out_tries > 6)
		order_to_put_out = null
		return FALSE
	if(world.time < next_put_out)
		return FALSE
	next_put_out = world.time + 20 SECONDS
	order_put_out_tries++
	var/obj/structure/table/counter = find_serving_table()
	return counter && assign_goal(new /datum/bot_goal/put_on_counter(dish, counter))

/datum/bot_goal/put_on_counter
	lawful = TRUE
	doing = "putting an order out"
	var/obj/item/dish
	var/obj/structure/table/counter

/datum/bot_goal/put_on_counter/New(obj/item/dish, obj/structure/table/counter)
	. = ..()
	src.dish = dish
	src.counter = counter
	target = counter

/datum/bot_goal/put_on_counter/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/staged())
	return list(S)

/datum/bot_goal/put_on_counter/staged_work(datum/bot_brain/bot, datum/bot_step/staged/step)
	if(QDELETED(dish) || QDELETED(counter) || !bot.is_carried(dish))
		return GOAL_STEP_FAIL
	if(!bot.owner.Adjacent(counter))
		return step.go_to(bot, counter)
	if(!bot.ready_in_hand(dish))
		return GOAL_STEP_FAIL
	bot.use_tool_on(dish, counter)
	if(bot.is_carried(dish))
		return ++step.actions > 3 ? GOAL_STEP_FAIL : step.again(bot, 10)
	return GOAL_STEP_SUCCESS

/// There's nothing coming: it finds something else.
/datum/bot_brain/proc/order_off(mob/living/cook, reason)
	var/datum/bot_promise/P = promise_with(cook, BOT_PROMISE_ORDER)
	if(P?.settle(BOT_PROMISE_CALLED_OFF, reason))
		meal_retry_time = 0

/datum/bot_promise/proc/look_order(mob/living/M)
	var/obj/item/dish = thing?.resolve()
	if(istype(holder.current_goal, /datum/bot_goal/have_meal)) //had_its_order() when it's eaten
		return
	if(thing && (!dish || holder.is_carried(dish) || dish.bitecount_of()))
		if(dish && holder.is_carried(dish))
			settle(BOT_PROMISE_KEPT)
			bot_tally("orders that got to whoever asked")
			holder.feel(M, 0.5)
		else
			settle(BOT_PROMISE_FELL_THROUGH, "somebody had it first")
			holder.meal_retry_time = 0
		return
	if(world.time > expires && dish)
		settle(BOT_PROMISE_FELL_THROUGH, "never got round to fetching it")
		holder.meal_retry_time = 0
		return
	if(world.time > expires)
		settle(BOT_PROMISE_STOOD_UP, "the food never came")
		holder.feel(M, -0.5, "never sent my food up")
		holder.meal_retry_time = 0
		return
	if(thing || world.time < next_chase)
		return
	next_chase = world.time + 3 MINUTES
	if(++chases > 1)
		return
	var/line = pick("[M.first_name()], any sign of that food?", "[M.first_name()], did you get my order?")
	if(!tell(line))
		return
	bot_tally("asked after an order")
	var/mob/living/carbon/human/H = M
	if(istype(H) && H.bot_brain)
		addtimer(CALLBACK(H.bot_brain, TYPE_PROC_REF(/datum/bot_brain, asked_after_order), holder), bot_typing_time(line) + rand(5, 20))

/// It's eaten what was brought over or left for it. A muffin's gone in a bite, with nothing left to tell by.
/datum/bot_brain/proc/had_its_order()
	for(var/datum/bot_promise/P as anything in promises)
		if(P.kind == BOT_PROMISE_ORDER && P.state == BOT_PROMISE_OPEN && P.thing)
			var/mob/living/cook = P.who.resolve()
			P.settle(BOT_PROMISE_KEPT)
			bot_tally("orders that got to whoever asked")
			feel(cook, 0.5)
			return

/obj/item/proc/bitecount_of()
	return 0

/obj/item/reagent_containers/food/snacks/bitecount_of()
	return bitecount

/// Somebody's asking where their food is
/datum/bot_brain/proc/asked_after_order(datum/bot_brain/asker)
	if(QDELETED(owner) || owner.stat != CONSCIOUS || QDELETED(asker) || !has_headset())
		return
	for(var/i in 1 to length(food_orders))
		var/datum/bot_request/R = food_orders[i]
		if(R.caller_ref?.resolve() == asker.owner)
			if(R.failures)
				say_after_typing(";" + pick("Still trying, [asker.owner.first_name()]. We're short in here, grab something from a machine if you're starving.", "Not yet, [asker.owner.first_name()]. Haven't got what I need for it, I'll have another go."))
				return
			say_after_typing(";" + (i == 1 ? pick("Next one out, [asker.owner.first_name()].", "Nearly there, [asker.owner.first_name()].") : "Got [i - 1] ahead of you, [asker.owner.first_name()]. It's coming."))
			return
	var/datum/bot_promise/P = asker.promise_with(owner, BOT_PROMISE_ORDER)
	if(P?.thing)
		return
	say_after_typing(";" + pick("Couldn't get that one made, [asker.owner.first_name()]. Sorry.", "No luck with yours, [asker.owner.first_name()], sorry."))
	asker.order_off(owner, "the cook couldn't make it")

/// Its food's there and it's free: it sits down to it, or goes and gets it.
/datum/bot_promise/proc/go_and_eat_it()
	var/obj/item/reagent_containers/food/snacks/dish = thing?.resolve()
	if(!istype(dish) || !isturf(dish.loc) || dish.z != holder.owner.z || !holder.is_edible_now(dish))
		return FALSE
	next_try = world.time + 30 SECONDS
	if(++tries > 3 || !holder.can_walk_lawfully_to(dish))
		return FALSE
	var/datum/bot_goal/have_meal/G = new
	G.given = dish
	return holder.assign_goal(G)
