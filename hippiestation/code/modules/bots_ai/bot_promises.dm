// Promises: what a bot has told somebody it'll do, or been told somebody will do for it, kept hold of until it's settled one way or the
// other. "Bar after this?" "Sure." used to send one of the two off alone and leave the other where they stood, and "after this" was
// forgotten in three minutes without a word.
//
//  - Who it's with, what it is, where, when, and how it came out: kept, called off, fell through, stood up.
//  - A meeting is held by both of them. Each finishes what it's on first, goes, waits for the other, asks on the radio whether they're
//    still coming, and gives up after a few minutes. Kept back by something, it goes once that's done, or says it can't make it.
//  - A favour put off or interrupted is gone back to. One it can't manage is passed to somebody who can, or the asker's told.
//  - Things lent, and dishes ordered: bot_loans.dm.
//  - How it came out changes what it does next time: who it'll have a drink with, lend to, drop its work for.
//
// Bots and players alike can be at the other end. What a player can say about one is in promise_talk().
//
// Entry points: make_promise() from wherever one's made (bot_threads.dm, bot_favours.dm, bot_loans.dm); mind_promises() from handle_wander()
// (bot_brain.dm) sets off on whatever's due; promise_heard() from on_heard_speech() (bot_chatter.dm). look_over_promises() runs on its own
// timer while there's one open, so a bot in the middle of something still says it's going to be late.

/// Meeting somebody somewhere
#define BOT_PROMISE_MEET "meet"
/// A favour it said it'd do
#define BOT_PROMISE_FAVOUR "favour"
/// Something of somebody else's it's to bring back (bot_loans.dm)
#define BOT_PROMISE_RETURN "return"
/// Something of its own it's lent out and expects back (bot_loans.dm)
#define BOT_PROMISE_LENT "lent"
/// A dish it's asked the kitchen for (bot_loans.dm)
#define BOT_PROMISE_ORDER "order"

#define BOT_PROMISE_OPEN "open"
#define BOT_PROMISE_KEPT "kept"
#define BOT_PROMISE_CALLED_OFF "called off"
#define BOT_PROMISE_FELL_THROUGH "fell through"
#define BOT_PROMISE_STOOD_UP "stood up"

/// How many it keeps, open and settled. The oldest settled ones go first.
#define BOT_PROMISES_KEPT 10
/// Between one look over the open ones and the next
#define BOT_PROMISE_LOOK (5 SECONDS)
/// How long it waits for somebody at a meeting place, and how much longer once they say they're on their way
#define BOT_MEET_PATIENCE (3 MINUTES)
#define BOT_MEET_EXTRA (2 MINUTES)
/// How long after saying yes it'll still set off
#define BOT_MEET_LATEST (8 MINUTES)
/// Waiting this long, it asks where they are
#define BOT_MEET_ASK_AFTER (50 SECONDS)
/// How long a favour it's said yes to is worth doing
#define BOT_FAVOUR_LATEST (8 MINUTES)
/// How long it holds being stood up against somebody who hasn't said sorry
#define BOT_STOOD_UP_MEMORY (25 MINUTES)

/datum/bot_promise
	var/kind
	var/datum/bot_brain/holder
	/// Who it's with
	var/datum/weakref/who
	var/who_name
	var/state = BOT_PROMISE_OPEN
	/// Why it came out the way it did, in words it can say
	var/why
	var/made
	/// Not before this
	var/due
	/// No use after this
	var/expires
	/// When it came out one way or the other
	var/settled_at = 0
	/// Times it was pulled off it by something else
	var/interrupted = 0
	/// Times it's set off and not got there
	var/tries = 0
	var/next_try = 0

	// A meeting
	var/area/where
	/// When it got there and started waiting. 0 until then.
	var/there_at = 0
	/// On its way
	var/set_off = FALSE
	/// Until when it'll wait
	var/patience_until = 0
	/// Times it's asked the other one where they are
	var/chases = 0
	var/next_chase = 0
	/// Whose idea it was. The first round's on them.
	var/host = FALSE
	/// Times somebody's answer got them more time
	var/extensions = 0

	// A favour
	var/datum/bot_favour/favour
	var/started = FALSE

	// A loan or an order (bot_loans.dm)
	/// They've said they've brought it back
	var/told_its_back = FALSE
	var/datum/weakref/thing
	var/thing_name
	var/item_type

/datum/bot_promise/Destroy()
	if(holder)
		LAZYREMOVE(holder.promises, src)
	holder = null
	where = null
	favour = null
	return ..()

/datum/bot_brain
	/// What it's promised and been promised, oldest first
	var/list/promises
	var/promise_timer
	/// real_name -> when they last stood it up
	var/list/stood_up_by
	/// real_name -> why it owes them one
	var/list/owes
	/// Somebody else is getting its drink at the bar until then
	var/drink_bought_until = 0

/datum/bot_brain/Destroy()
	// A copy, because each promise takes itself off the list and the last one nulls it. QDEL_LIST crashed on that.
	for(var/datum/bot_promise/P as anything in promises?.Copy())
		qdel(P)
	promises = null
	return ..()

/// Takes on a promise to (or from) somebody. One of each kind with the same person at a time.
/datum/bot_brain/proc/make_promise(kind, mob/living/M, due_in = 0, lasts = BOT_MEET_LATEST)
	if(!M)
		return null
	var/datum/bot_promise/P = promise_with(M, kind)
	if(P)
		P.settle(BOT_PROMISE_CALLED_OFF, "something else came up")
	P = new
	P.kind = kind
	P.holder = src
	P.who = WEAKREF(M)
	P.who_name = M.real_name
	P.made = world.time
	P.due = world.time + due_in
	P.expires = P.due + lasts
	LAZYADD(promises, P)
	telemetry_event("promise_made", list("kind" = kind, "with" = P.who_name, "player" = !!M.client))
	if(length(promises) > BOT_PROMISES_KEPT)
		for(var/datum/bot_promise/old as anything in promises)
			if(old.state != BOT_PROMISE_OPEN)
				qdel(old)
				break
	if(length(promises) > BOT_PROMISES_KEPT) //all of them open
		var/datum/bot_promise/oldest = promises[1]
		oldest.settle(BOT_PROMISE_FELL_THROUGH, "too much on")
		qdel(oldest)
	if(!promise_timer)
		promise_timer = addtimer(CALLBACK(src, PROC_REF(look_over_promises)), BOT_PROMISE_LOOK, TIMER_STOPPABLE)
	return P

/// Its open promise of a kind (or any kind) with somebody
/datum/bot_brain/proc/promise_with(mob/living/M, kind)
	RETURN_TYPE(/datum/bot_promise)
	for(var/datum/bot_promise/P as anything in promises)
		if(P.state == BOT_PROMISE_OPEN && (!kind || P.kind == kind) && P.who.resolve() == M)
			return P
	return null

/// Every few seconds while there's one open, whatever else it's doing
/datum/bot_brain/proc/look_over_promises()
	promise_timer = null
	if(QDELETED(owner) || gym_frozen)
		return
	var/any = FALSE
	for(var/datum/bot_promise/P as anything in promises?.Copy())
		if(QDELETED(P) || P.state != BOT_PROMISE_OPEN)
			continue
		P.look()
		if(!QDELETED(P) && P.state == BOT_PROMISE_OPEN)
			any = TRUE
	if(any && !promise_timer)
		promise_timer = addtimer(CALLBACK(src, PROC_REF(look_over_promises)), BOT_PROMISE_LOOK, TIMER_STOPPABLE)

/// Between jobs: off to keep the first one that's due. From handle_wander() (bot_brain.dm), ahead of the day's work.
/datum/bot_brain/proc/mind_promises()
	if(gone_loud())
		return FALSE
	if(order_to_put_out && put_order_out()) //bot_loans.dm
		return TRUE
	if(!length(promises))
		return FALSE
	for(var/datum/bot_promise/P as anything in promises.Copy())
		if(P.state == BOT_PROMISE_OPEN && world.time >= P.due && world.time >= P.next_try && P.act())
			return TRUE
	return FALSE

/// How it came out. FALSE if that was settled already.
/datum/bot_promise/proc/settle(how, reason)
	if(state != BOT_PROMISE_OPEN)
		return FALSE
	state = how
	why = reason
	settled_at = world.time
	bot_log(holder, "PROMISE: [kind] with [who_name] [how][reason ? ", [reason]" : ""]")
	holder.telemetry_event("promise", list("kind" = kind, "with" = who_name, "state" = how, "why" = reason, "interrupted" = interrupted, "after" = round((world.time - made) / 10)))
	return TRUE

/datum/bot_promise/proc/look()
	var/mob/living/M = who.resolve()
	if(!M || holder.owner.stat == DEAD)
		if(kind == BOT_PROMISE_MEET)
			bot_tally("meetings ended by a death")
		settle(BOT_PROMISE_FELL_THROUGH, M ? "I died" : "they're gone")
		return
	switch(kind)
		if(BOT_PROMISE_MEET)
			look_meeting(M)
		if(BOT_PROMISE_FAVOUR)
			look_favour(M)
		if(BOT_PROMISE_RETURN)
			look_borrowed(M)
		if(BOT_PROMISE_LENT)
			look_lent(M)
		if(BOT_PROMISE_ORDER)
			look_order(M)

/// Off to see to it. TRUE if it's started on something.
/datum/bot_promise/proc/act()
	switch(kind)
		if(BOT_PROMISE_MEET)
			return go_to_meeting()
		if(BOT_PROMISE_FAVOUR)
			return go_do_favour()
		if(BOT_PROMISE_RETURN)
			return take_it_back()
		if(BOT_PROMISE_LENT)
			return go_and_ask_for_it()
		if(BOT_PROMISE_ORDER)
			return go_and_eat_it()
	return FALSE

/// Says something to whoever the promise is with: out loud if they're in sight, on the radio if not. FALSE if there's no way to tell them.
/datum/bot_promise/proc/tell(line)
	var/mob/living/M = who.resolve()
	if(!M || holder.owner.stat != CONSCIOUS)
		return FALSE
	var/in_sight = (M in view(7, holder.owner))
	if(!in_sight && !holder.has_headset())
		return FALSE
	if(in_sight && !holder.pursuing_kind)
		holder.owner.face_atom(M)
	holder.say_after_typing("[in_sight ? "" : ";"][line]")
	return TRUE

/// What it's in the middle of, to finish "I'm ...". Null if it's free.
/datum/bot_brain/proc/busy_with()
	if(state == BOT_STATE_COMBAT)
		return "in a fight"
	return (suspended_goal || current_goal) ? describe_activity() : null

// ---------------------------------------------------------------------------------------------
// Meetings
// ---------------------------------------------------------------------------------------------

/// Agrees to meet somebody. The other half, if it's a bot, makes its own.
/datum/bot_brain/proc/agree_to_meet(mob/living/M, area/where, due_in = 0, host = FALSE)
	if(!where)
		return null
	var/datum/bot_promise/P = make_promise(BOT_PROMISE_MEET, M, due_in)
	if(!P)
		return null
	P.where = where
	P.host = host
	bot_log(src, "PROMISE: meeting [M.real_name] in [get_area_name(where, TRUE)][due_in ? " in [round(due_in / 600, 0.1)] min" : ""]")
	var/list/asked_along = wants_to_come
	wants_to_come = null
	for(var/datum/weakref/ref as anything in asked_along)
		var/mob/living/other = ref.resolve()
		if(other && other != M && world.time < asked_along[ref])
			agree_to_meet(other, where, due_in)
			bot_tally("players who joined a meeting")
	return P

/datum/bot_brain
	/// People who've asked to come along before it was settled whether anybody was going, as weakrefs -> until when that counts
	var/list/wants_to_come

/// On its way to meet somebody, waiting for them, or sat with them since. Not the time to be planning the next one.
/datum/bot_brain/proc/just_met_up()
	for(var/datum/bot_promise/P as anything in promises)
		if(P.kind == BOT_PROMISE_MEET && (P.state == BOT_PROMISE_OPEN || (P.state == BOT_PROMISE_KEPT && world.time < P.settled_at + 8 MINUTES)))
			return TRUE
	return FALSE

/// The place somebody's named to it. A Bot Gym arena has its own rooms, and the ones next door aren't meant.
/datum/bot_brain/proc/place_meant(lower_msg)
	if(!gym_run)
		return bot_area_named(lower_msg, get_turf(owner))
	for(var/area_name in GLOB.teleportlocs)
		var/area/A = GLOB.teleportlocs[area_name]
		if(findtext(lower_msg, lowertext(A.name)) && gym_run.in_arena(locate(/turf/open) in A))
			return A
	return null

/// Whether it's a place it could walk into: an assistant isn't let in the Kitchen
/datum/bot_brain/proc/can_get_into(area/A)
	if(A == get_area(owner))
		return TRUE
	var/turf/spot = nearest_spot_in(A)
	return spot && can_walk_lawfully_to(spot)

/datum/bot_promise/proc/place_name()
	return where ? get_area_name(where, TRUE) : "there"

/// The other bot's half of the same meeting
/datum/bot_promise/proc/their_half()
	var/mob/living/carbon/human/M = who.resolve()
	return istype(M) ? M.bot_brain?.promise_with(holder.owner, BOT_PROMISE_MEET) : null

/// Both there: in sight of each other, or in the same room on the station
/datum/bot_promise/proc/together(mob/living/M)
	if(M.stat != CONSCIOUS || M.z != holder.owner.z)
		return FALSE
	if(M in view(7, holder.owner))
		return TRUE
	return !holder.gym_run && get_area(M) == get_area(holder.owner) && get_dist(M, holder.owner) <= 10

/datum/bot_promise/proc/look_meeting(mob/living/M)
	if(there_at)
		if(!still_there())
			// Up for something that couldn't wait. It comes back if there's time.
			there_at = 0
			set_off = FALSE
			interrupted++
			next_try = world.time + (interrupted > 1 ? 40 SECONDS : 10 SECONDS)
			bot_tally("meetings interrupted")
			bot_log(holder, "PROMISE: called away from meeting [who_name], back after if there's time")
			// A Head of Personnel with a queue at the window walked to the bar and back six times in four minutes
			if(interrupted >= 3)
				call_off(M, "they keep needing me at work")
			return
		if(together(M))
			var/datum/bot_promise/theirs = their_half()
			if(theirs && !theirs.there_at)
				return //passing through, or still looking for a seat
			keep_meeting(M)
			return
		if(world.time >= patience_until)
			give_up_waiting(M)
			return
		if(world.time >= next_chase)
			ask_where_they_are(M)
		return
	if(world.time > expires)
		var/doing = holder.busy_with()
		call_off(M, doing ? "I'm still [doing]" : "got held up")

/// Still sat or stood where it's waiting for them
/datum/bot_promise/proc/still_there()
	var/datum/bot_goal/wait_at_meeting/G = holder.current_goal
	if(istype(G) && G.promise == src)
		return TRUE
	return holder.break_until && world.time < holder.break_until && holder.owner.buckled

/// Free, and it's time: off it goes. TRUE if it set off.
/datum/bot_promise/proc/go_to_meeting()
	if(there_at)
		return FALSE
	var/mob/living/M = who.resolve()
	if(!M)
		return FALSE
	if(!holder.quiet_enough_for_a_break())
		call_off(M, "not with all this going on")
		return FALSE
	next_try = world.time + 15 SECONDS
	if(holder.go_on_break(where, M))
		set_off = TRUE
		holder.current_goal?.doing = "off to meet [M.first_name()] in [place_name()]"
		return TRUE
	// Nowhere to sit, so it stands about
	var/turf/spot = holder.nearest_spot_in(where)
	if(spot && holder.can_walk_lawfully_to(spot) && holder.assign_goal(new /datum/bot_goal/wait_at_meeting(src, spot)))
		set_off = TRUE
		return TRUE
	if(++tries >= 3)
		call_off(M, "can't get into [place_name()]")
	return FALSE

/// It's sat down (sit_down_for_break/execute(), bot_hangouts.dm) or stood at the spot. If that's where it's meeting somebody, it waits for them.
/datum/bot_brain/proc/arrived_at_meeting(area/A)
	for(var/datum/bot_promise/P as anything in promises?.Copy())
		if(P.state != BOT_PROMISE_OPEN || P.kind != BOT_PROMISE_MEET || P.where != A || P.there_at)
			continue
		P.there_at = world.time
		P.patience_until = world.time + BOT_MEET_PATIENCE
		P.next_chase = world.time + BOT_MEET_ASK_AFTER
		P.sit_tight()
		if(P.interrupted)
			bot_tally("meetings got back to")
		bot_log(src, "PROMISE: in [P.place_name()], waiting for [P.who_name]")

/// Sat on a break, it stays sat as long as it's waiting
/datum/bot_promise/proc/sit_tight()
	if(holder.break_until)
		holder.break_until = max(holder.break_until, patience_until + 10 SECONDS)
		holder.hangout_until = holder.break_until

/datum/bot_promise/proc/ask_where_they_are(mob/living/M)
	next_chase = world.time + 75 SECONDS
	chases++
	var/them = M.first_name()
	var/line = chases == 1 ? pick("[them], still coming? I'm in [place_name()].", "[them], you on your way? [place_name()].") : pick("[them]? Still here in [place_name()].", "[them], are you coming or not?")
	if(!tell(line))
		return
	bot_tally("asked where they'd got to")
	var/mob/living/carbon/human/H = M
	if(istype(H) && H.bot_brain)
		addtimer(CALLBACK(H.bot_brain, TYPE_PROC_REF(/datum/bot_brain, asked_if_coming), src), bot_typing_time(line) + rand(5, 20))

/// Somebody sat waiting for it has asked whether it's still coming. What it says depends on what it's doing, and the one waiting goes by it.
/datum/bot_brain/proc/asked_if_coming(datum/bot_promise/theirs)
	if(QDELETED(theirs) || theirs.state != BOT_PROMISE_OPEN || QDELETED(owner) || owner.stat != CONSCIOUS || !has_headset() || logged_off || gone_loud())
		return //no answer
	if(state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST)
		return
	var/mob/living/asker = theirs.holder.owner
	var/datum/bot_promise/mine = promise_with(asker, BOT_PROMISE_MEET)
	if(!mine)
		say_after_typing(";" + pick("Can't make it, [asker.first_name()]. Sorry.", "Not going to make it, [asker.first_name()]."))
		theirs.was_called_off("they couldn't make it")
		return
	if(mine.set_off && current_goal && !suspended_goal)
		say_after_typing(";" + pick("On my way.", "Nearly there.", "Two seconds."))
		theirs.give_them_longer(1 MINUTES)
		return
	var/doing = busy_with()
	if(!doing)
		say_after_typing(";" + pick("Coming now.", "On my way, sorry."))
		mine.due = world.time
		mine.next_try = 0
		theirs.give_them_longer(BOT_MEET_EXTRA)
		return
	// Asked a second time and still at it. It isn't going to make it, and says so.
	if(theirs.chases >= 2 && (diligence >= 0.4 || theirs.extensions >= 2))
		mine.call_off(asker, "I'm still [doing]")
		return
	say_after_typing(";" + pick("Give me a couple of minutes, I'm [doing].", "Just [doing], then I'm there.", "Nearly done [doing]. Wait for me."))
	mine.expires = max(mine.expires, world.time + 4 MINUTES)
	theirs.give_them_longer(BOT_MEET_EXTRA)

/datum/bot_promise/proc/give_them_longer(how_long)
	extensions++
	patience_until = max(patience_until, world.time + how_long + 30 SECONDS)
	next_chase = world.time + how_long
	expires = max(expires, patience_until)
	if(there_at)
		sit_tight()
	bot_log(holder, "PROMISE: [who_name] says they're coming, giving them longer")
	bot_tally("waited longer when told why")

/// It can't make it, and says so
/datum/bot_promise/proc/call_off(mob/living/M, reason)
	if(!settle(BOT_PROMISE_CALLED_OFF, reason))
		return
	var/told = M && tell(pick("[M.first_name()], can't make it, [reason]. Sorry.", "Sorry [M.first_name()], going to have to skip it, [reason]."))
	bot_tally(told ? "meetings called off" : "meetings dropped without a word")
	var/mob/living/carbon/human/H = M
	if(told && istype(H) && H.bot_brain)
		var/datum/bot_promise/theirs = H.bot_brain.promise_with(holder.owner, BOT_PROMISE_MEET)
		theirs?.was_called_off(reason)
	if(there_at && holder.break_until)
		holder.break_until = min(holder.break_until, world.time + 20 SECONDS)

/// The other one's said they can't. Somebody who's told isn't stood up: it's hardly put out, and gets on with something else.
/datum/bot_promise/proc/was_called_off(reason)
	var/was_waiting = there_at
	if(!settle(BOT_PROMISE_CALLED_OFF, reason))
		return
	var/mob/living/M = who.resolve()
	holder.feel(M, -0.25)
	if(was_waiting)
		after_no_show(M, TRUE)
	else if(set_off)
		stop_going()

/// On its way to a meeting that isn't happening now
/datum/bot_promise/proc/stop_going()
	if(istype(holder.current_goal, /datum/bot_goal/take_a_break) || istype(holder.current_goal, /datum/bot_goal/wait_at_meeting))
		holder.drop_goals("not meeting [who_name] now")

/// Nobody came and nobody said. It remembers that.
/datum/bot_promise/proc/give_up_waiting(mob/living/M)
	if(!settle(BOT_PROMISE_STOOD_UP, "they never turned up"))
		return
	bot_tally("stood up")
	// Dead or arrested, as far as it's heard: they've an excuse
	if(length(holder.facts_about(who_name, list(BOT_FACT_KILLED, BOT_FACT_DIED, BOT_FACT_ARRESTED), FALSE, TRUE)))
		holder.say_after_typing(pick("Guess they're not coming, then.", "Right. [M.first_name()] won't be coming."))
	else
		holder.feel(M, -2, "stood me up")
		LAZYSET(holder.stood_up_by, who_name, world.time)
		var/them = M.first_name()
		holder.say_after_typing(holder.mood_pick(list("Guess [them] got busy.", "Oh well. Just me, then."), list("[them] isn't coming, then.", "So much for [them]."), list("Thanks for nothing, [them].", "[them] stood me up. Typical.")))
	after_no_show(M, FALSE)

/// Sat there on its own: somebody else who's about gets asked instead, or it goes back to work early.
/datum/bot_promise/proc/after_no_show(mob/living/M, was_told)
	if(holder.ask_somebody_else(M, was_told))
		bot_tally("asked somebody else instead")
		return
	if(holder.break_until)
		holder.break_until = min(holder.break_until, world.time + rand(15 SECONDS, 40 SECONDS))
		holder.hangout_until = holder.break_until
	var/datum/bot_goal/wait_at_meeting/G = holder.current_goal
	if(istype(G))
		G.over = TRUE

/// Asks somebody in the room to join it. Returns them if they said yes.
/datum/bot_brain/proc/ask_somebody_else(mob/living/not_them, was_told)
	if(!owner.buckled || sociability < 0.35)
		return null
	for(var/mob/living/carbon/human/H in shuffle(view(6, owner)))
		var/datum/bot_brain/other = H.bot_brain
		if(H == owner || H == not_them || !other || H.stat != CONSCIOUS || dislikes(H) || other.gym_run != gym_run)
			continue
		if(promise_with(H) || other.on_a_break_already() || !other.will_hang_out_with(owner))
			continue
		say_after_typing("[H.first_name()], [was_told || !not_them ? "I'm on my own here" : "[not_them.first_name()] never showed"]. Fancy a sit down?")
		addtimer(CALLBACK(other, PROC_REF(say_after_typing), pick("Go on then.", "Sure.", "Yeah, alright.")), 3 SECONDS)
		var/area/here = get_area(owner)
		agree_to_meet(H, here, 0, TRUE)
		other.agree_to_meet(owner, here)
		arrived_at_meeting(here)
		return H
	return null

/datum/bot_brain/proc/on_a_break_already()
	return owner.buckled && break_until > world.time

/// The two of them there together, as they said they'd be.
/datum/bot_promise/proc/keep_meeting(mob/living/M)
	var/datum/bot_promise/theirs = their_half()
	var/waited = round((world.time - there_at) / 10)
	if(!settle(BOT_PROMISE_KEPT, "waited [waited] s"))
		return
	bot_tally("meetings kept")
	turned_up(M)
	if(theirs)
		theirs.settle(BOT_PROMISE_KEPT, "waited [round((world.time - theirs.there_at) / 10)] s")
		theirs.turned_up(holder.owner)
	tell(extensions || waited > 90 ? pick("There you are. Was about to give up on you.", "Finally. Sit down.") : pick("There you are.", "You made it.", "Hey, [M.first_name()]."))
	// The first round's on whoever owes the other one, or else whoever's idea it was
	var/datum/bot_brain/other = theirs?.holder
	var/datum/bot_brain/buying
	if(holder.owes_them(M))
		buying = holder
	else if(other?.owes_them(holder.owner))
		buying = other
	else if(host)
		buying = holder
	else if(theirs?.host)
		buying = other
	if(buying)
		addtimer(CALLBACK(buying, TYPE_PROC_REF(/datum/bot_brain, buy_a_round), WEAKREF(buying == holder ? M : holder.owner)), rand(4 SECONDS, 8 SECONDS))

/datum/bot_promise/proc/turned_up(mob/living/M)
	holder.feel(M, 1, "turned up when they said they would")
	LAZYREMOVE(holder.stood_up_by, who_name)
	if(holder.break_until)
		holder.break_until = max(holder.break_until, world.time + 2 MINUTES)
		holder.hangout_until = holder.break_until
	holder.next_chat_time = min(holder.next_chat_time, world.time + rand(10 SECONDS, 25 SECONDS))
	var/datum/bot_goal/wait_at_meeting/G = holder.current_goal
	if(istype(G))
		G.over = TRUE

/// Two drinks at the bar, one for each of them. The bartender sets theirs down by them.
/datum/bot_brain/proc/buy_a_round(datum/weakref/friend_ref)
	var/mob/living/carbon/human/friend = friend_ref?.resolve()
	if(!istype(friend) || QDELETED(owner) || owner.stat != CONSCIOUS || friend.stat != CONSCIOUS || get_dist(owner, friend) > 10)
		return FALSE
	var/mob/living/carbon/human/barkeep = barkeep_here()
	if(!barkeep?.bot_brain || barkeep == friend)
		return FALSE
	var/owed = owes_them(friend)
	var/datum/bot_drink/mine = bot_drink_to_order(src)
	var/datum/bot_drink/theirs = friend.bot_brain ? bot_drink_to_order(friend.bot_brain) : mine
	if(!mine || !theirs)
		return FALSE
	say_after_typing("[barkeep.first_name()], [mine == theirs ? "two of the [mine.name]" : "[mine.name] for me and [theirs.name] for [friend.first_name()]"], please. [owed ? "I owe them one." : "On me."]")
	if(owed)
		LAZYREMOVE(owes, friend.real_name)
		bot_tally("debts paid back")
	order_drink_for(barkeep, owner, mine)
	order_drink_for(barkeep, friend, theirs)
	drink_bought_until = world.time + 3 MINUTES
	friend.bot_brain?.drink_bought_until = world.time + 3 MINUTES
	friend.bot_brain?.feel(owner, 0.5)
	bot_tally("rounds bought")
	bot_log(src, "PROMISE: bought [friend] a [theirs.name]")
	return TRUE

/datum/bot_brain/proc/barkeep_here()
	for(var/mob/living/carbon/human/H in view(7, owner))
		if(H != owner && H.stat == CONSCIOUS && H.mind?.assigned_role == "Bartender")
			return H
	return null

/datum/bot_brain/proc/order_drink_for(mob/living/carbon/human/barkeep, mob/living/carbon/human/who, datum/bot_drink/D)
	var/datum/bot_request_kind/kind = locate(/datum/bot_request_kind/bar_order) in GLOB.bot_request_kinds
	if(!kind)
		return
	var/datum/bot_request/R = bot_new_request(kind, who, null, get_turf(who))
	R.detail = D
	R.only_for = barkeep.bot_brain
	addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_offer_request), R), rand(10, 25))

/// Meeting somebody where there's nowhere to sit: it stands there until they come or it's had enough.
/datum/bot_goal/wait_at_meeting
	lawful = TRUE
	off_duty = TRUE
	var/datum/bot_promise/promise
	var/turf/spot
	var/over = FALSE

/datum/bot_goal/wait_at_meeting/New(datum/bot_promise/P, turf/T)
	. = ..()
	promise = P
	spot = T
	var/mob/living/M = P?.who.resolve()
	doing = "meeting [M?.first_name() || "somebody"] in [P?.place_name()]"

/datum/bot_goal/wait_at_meeting/resolve_target(datum/bot_brain/bot)
	target = spot

/datum/bot_goal/wait_at_meeting/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/favour/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/wait_at_meeting())
	return list(S)

/datum/bot_step/paced/wait_at_meeting
	max_clicks = 400

/datum/bot_step/paced/wait_at_meeting/start(datum/bot_brain/bot)
	var/datum/bot_goal/wait_at_meeting/G = bot.current_goal
	if(!istype(G) || QDELETED(G.promise))
		return FALSE
	bot.arrived_at_meeting(G.promise.where)
	return TRUE

/datum/bot_step/paced/wait_at_meeting/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/wait_at_meeting/G = bot.current_goal
	wait_for = 20
	return istype(G) && !G.over && !QDELETED(G.promise) && G.promise.state == BOT_PROMISE_OPEN

/datum/bot_step/paced/wait_at_meeting/finish(datum/bot_brain/bot)
	return GOAL_STEP_SUCCESS

/// Whether it's still sore about being stood up by them
/datum/bot_brain/proc/was_stood_up_by(mob/living/M)
	var/when = LAZYACCESS(stood_up_by, M?.real_name)
	return when && world.time < when + BOT_STOOD_UP_MEMORY

// ---------------------------------------------------------------------------------------------
// Favours
// ---------------------------------------------------------------------------------------------

/datum/bot_favour
	var/datum/bot_promise/promise

/// The favour this goal is doing for somebody, if it is
/datum/bot_goal/proc/favour_of()
	return null

/datum/bot_goal/favour/favour_of()
	return favour

/datum/bot_goal/acquire_item_type/for_someone/favour_of()
	return favour

/// It's said it'll do this, now or after what it's on. Kept until it's done, dropped or fallen through.
/datum/bot_brain/proc/promise_favour(datum/bot_favour/F)
	if(F.promise)
		return F.promise
	var/datum/bot_promise/P = make_promise(BOT_PROMISE_FAVOUR, F.asker?.resolve(), 0, BOT_FAVOUR_LATEST)
	if(P)
		P.favour = F
		F.promise = P
		bot_tally("favours taken on")
	return P

/datum/bot_brain/proc/doing_favour(datum/bot_favour/F)
	if(goal_chain_pending)
		return TRUE
	return (current_goal && current_goal.favour_of() == F) || (suspended_goal && suspended_goal.favour_of() == F)

/datum/bot_promise/proc/look_favour(mob/living/M)
	if(started && !holder.doing_favour(favour))
		started = FALSE
		interrupted++
		next_try = world.time + 5 SECONDS
		bot_tally("favours interrupted")
		bot_log(holder, "PROMISE: pulled off [who_name]'s favour, back to it after")
	if(world.time > expires && !started)
		var/doing = holder.busy_with()
		fell_through(doing ? "I'm still [doing]" : "didn't get to it")

/// Free: back to the favour it put off, or was pulled off.
/datum/bot_promise/proc/go_do_favour()
	if(started || holder.state != BOT_STATE_WANDER || holder.current_goal)
		return FALSE
	next_try = world.time + 10 SECONDS
	if(++tries > 4)
		fell_through("kept getting pulled away")
		return FALSE
	var/line = holder.start_favour(favour)
	if(state != BOT_PROMISE_OPEN)
		return FALSE
	if(!line)
		fell_through(favour.kind == "fetch" ? "couldn't find \a [favour.item_name]" : "can't get there")
		return FALSE
	if(interrupted)
		bot_tally("favours got back to")
		line = pick("Right, where was I. Coming, [favour.asker_name].", "Back on it, [favour.asker_name].")
	tell(line)
	return TRUE

/// Done what was asked
/datum/bot_brain/proc/favour_done(datum/bot_favour/F)
	var/datum/bot_promise/P = F?.promise
	if(!P?.settle(BOT_PROMISE_KEPT))
		return
	bot_tally("favour done")
	bot_log(src, "did [F.asker_name] a favour: [F.kind][F.place_name ? " to [F.place_name]" : ""][F.item_name ? ", \a [F.item_name]" : ""]")
	var/mob/living/carbon/human/M = F.asker?.resolve()
	if(!M)
		return
	if(owes_them(M))
		LAZYREMOVE(owes, M.real_name)
		bot_tally("debts paid back")
	if(istype(M))
		M.bot_brain?.helped_by(owner, 1.5, "did me a favour")

/// Can't do it after all. Somebody else who can is asked to, and whoever asked is told either way.
/datum/bot_promise/proc/fell_through(reason)
	var/datum/bot_favour/F = favour
	if(!settle(BOT_PROMISE_FELL_THROUGH, reason))
		return
	var/mob/living/M = who.resolve()
	if(!M || M.stat == DEAD)
		return
	if(F.kind == "fetch")
		var/datum/bot_brain/other = holder.somebody_with(F.item_type, M)
		if(other)
			holder.say_after_typing(";Couldn't find \a [F.item_name]. Anybody got one? [F.asker_name] needs it in [get_area_name(M, TRUE)].")
			bot_tally("favours passed on")
			bot_log(holder, "PROMISE: passed [who_name]'s favour on to [other.owner]")
			addtimer(CALLBACK(other, TYPE_PROC_REF(/datum/bot_brain, take_over_favour), F, WEAKREF(holder.owner)), 5 SECONDS)
			return
	bot_tally(tell(pick("Sorry [F.asker_name], [reason].", "[F.asker_name], no luck. [capitalize(reason)].")) ? "favours fallen through and said so" : "favours dropped without a word")

/// Somebody with one of these on them who'd give it up for M, the nearest to them
/datum/bot_brain/proc/somebody_with(item_type, mob/living/M)
	var/datum/bot_brain/best
	var/best_dist
	if(!has_headset())
		return null
	for(var/datum/bot_brain/B as anything in GLOB.bot_brains)
		if(B == src || QDELETED(B.owner) || B.owner == M || B.owner.stat != CONSCIOUS || B.owner.z != M.z || B.gym_run != gym_run || B.logged_off || !B.has_headset() || B.gone_loud())
			continue
		if(B.state == BOT_STATE_COMBAT || B.state == BOT_STATE_ARREST || (B.current_goal && !B.current_goal.lawful) || !B.spare_one(item_type) || B.trusts_not(M))
			continue
		var/dist = get_dist(B.owner, M)
		if(!best || dist < best_dist)
			best = B
			best_dist = dist
	return best

/// Asked over the radio to see to a favour somebody else couldn't
/datum/bot_brain/proc/take_over_favour(datum/bot_favour/F, datum/weakref/from)
	var/mob/living/asker = F?.asker?.resolve()
	if(!asker || QDELETED(owner) || owner.stat != CONSCIOUS)
		return
	var/datum/bot_favour/mine = new
	mine.kind = "fetch"
	mine.asker = F.asker
	mine.asker_name = F.asker_name
	mine.item_type = F.item_type
	mine.item_name = F.item_name
	mine.asked_at = world.time
	promise_favour(mine)
	feel(from?.resolve(), 0.25)
	say_after_typing(";" + (state == BOT_STATE_WANDER ? pick("Yeah, I've got one. On my way, [F.asker_name].", "Got one here. Bringing it, [F.asker_name].") : pick("I've got one. Give me a minute, [F.asker_name].", "Yeah, once I'm done here.")))

// ---------------------------------------------------------------------------------------------
// Owing somebody one
// ---------------------------------------------------------------------------------------------

/// Somebody's done it a good turn: the next thing they ask, it does, and the next drink's on it.
/datum/bot_brain/proc/owe(mob/living/M, why)
	if(!M?.real_name || M == owner || LAZYACCESS(owes, M.real_name))
		return
	if(length(owes) >= 12)
		owes.Cut(1, 2)
	LAZYSET(owes, M.real_name, why)

/datum/bot_brain/proc/owes_them(mob/living/M)
	return !!LAZYACCESS(owes, M?.real_name)

// ---------------------------------------------------------------------------------------------
// Talking about one
// ---------------------------------------------------------------------------------------------

GLOBAL_LIST_INIT(bot_promise_cancel_words, list("cancel", "can't make it", "cant make it", "cannot make it", "never mind", "nevermind", "nvm", "forget it", "forget about it", "not coming", "another time", "call it off", "rain check", "can't come", "cant come", "something came up"))
GLOBAL_LIST_INIT(bot_promise_status_words, list("still coming", "you coming", "where are you", "where r u", "where you at", "hurry up", "on your way", "how long", "any luck", "what's taking", "whats taking", "still on", "are we still"))
GLOBAL_LIST_INIT(bot_promise_delay_words, list("running late", "be late", "gonna be late", "five minutes", "5 minutes", "5 min", "5 mins", "a minute", "few minutes", "two minutes", "2 minutes", "on my way", "omw", "coming", "wait for me", "be right there", "brt", "held up", "hang on", "save me a seat", "nearly there", "almost there"))
GLOBAL_LIST_INIT(bot_promise_move_words, list("instead", "make it", "let's do", "lets do", "meet in", "meet at", "meet me", "change", "actually", "rather", "how about"))
GLOBAL_LIST_INIT(bot_invite_words, list("bar after", "drink after", "a drink", "drinks later", "drink later", "take a break", "a break", "hang out", "grab a bite", "lunch together", "sit down with me", "meet me", "meet up", "join me"))
GLOBAL_LIST_INIT(bot_invite_openers, list("fancy", "want to", "wanna", "let's", "lets", "up for", "how about", "bar after", "drink after", "drinks later", "drink later", "meet me", "meet up", "join me", "want a", "care for", "come for", "grab a", "i'll buy you", "ill buy you"))
GLOBAL_LIST_INIT(bot_join_words, list("can i come", "me too", "count me in", "i'll come", "ill come", "mind if i join", "mind if i come", "can i join", "room for one more"))
GLOBAL_LIST_INIT(bot_found_one_words, list("found one", "got one", "found it", "got it now", "don't need", "dont need", "no need", "sorted", "have one now"))

/// Something said to it, or by somebody it has a promise with: answered here if it's about that. TRUE if it was.
/datum/bot_brain/proc/promise_heard(mob/living/talker, lower_msg, radio_freq, named)
	var/to_me = named || (!radio_freq && is_spoken_to_by(talker))
	if(!to_me && !promise_with(talker) && world.time > offers_heard_until)
		return FALSE
	// "Never mind" a second after asking is heard, whatever it's in the middle of typing
	if(world.time < next_answer_time && !(promise_with(talker) && (bot_text_has_any(lower_msg, GLOB.bot_promise_cancel_words) || bot_text_has_any(lower_msg, GLOB.bot_found_one_words))))
		return FALSE
	var/line = promise_talk(talker, lower_msg, radio_freq, to_me)
	if(!line)
		return FALSE
	next_answer_time = world.time + 1 SECONDS
	talking_to(talker)
	if(!radio_freq && !pursuing_kind)
		owner.face_atom(talker)
	say_after_typing(bot_radio_prefix(radio_freq) + line)
	return TRUE

/datum/bot_brain/proc/promise_talk(mob/living/talker, lower_msg, radio_freq, to_me)
	var/line
	var/datum/bot_promise/meeting = promise_with(talker, BOT_PROMISE_MEET)
	if(meeting)
		line = meeting.talk_about_meeting(talker, lower_msg)
		if(line)
			return line
	var/datum/bot_promise/favour = promise_with(talker, BOT_PROMISE_FAVOUR)
	if(favour)
		line = favour.talk_about_favour(talker, lower_msg)
		if(line)
			return line
	line = loan_talk(talker, lower_msg, radio_freq, to_me) //bot_loans.dm
	if(line)
		return line
	if(!to_me)
		return null
	if(was_stood_up_by(talker) && bot_text_has_any(lower_msg, list("sorry", "my bad", "apologies", "i got held up", "i forgot", "didn't mean")))
		LAZYREMOVE(stood_up_by, talker.real_name)
		feel(talker, 1.25)
		bot_tally("apologies for standing somebody up")
		return mood_pick(list("It's fine. Next time just say.", "Don't worry about it."), list("Alright. Just say so next time.", "Fine. You owe me a drink."), list("Whatever. Don't do it again.", "Hm. Fine."))
	if(!meeting && bot_text_has_any(lower_msg, GLOB.bot_join_words))
		return let_join(talker)
	if(!meeting && bot_text_has_any(lower_msg, GLOB.bot_invite_words) && bot_text_has_any(lower_msg, GLOB.bot_invite_openers))
		return invited_by(talker, lower_msg)
	return null

/// "Can I come?" to somebody who's meeting somebody: they're expected too from now on.
/datum/bot_brain/proc/let_join(mob/living/talker)
	for(var/datum/bot_promise/P as anything in promises)
		if(P.kind != BOT_PROMISE_MEET || P.state != BOT_PROMISE_OPEN)
			continue
		if(dislikes(talker) || was_stood_up_by(talker))
			return pick("It's a private thing.", "Rather you didn't.")
		var/datum/bot_promise/mine = agree_to_meet(talker, P.where, max(0, P.due - world.time))
		mine.there_at = P.there_at
		mine.set_off = P.set_off
		mine.patience_until = world.time + BOT_MEET_PATIENCE
		mine.next_chase = world.time + BOT_MEET_ASK_AFTER
		mine.sit_tight()
		bot_tally("players who joined a meeting")
		return "Course. [P.place_name()][P.there_at ? ", I'm here already" : ", in a bit"]."
	return null

/// "Sam, fancy a drink?", "bar after this?", "meet me in the kitchen in five minutes". Null if it's something for somebody else to answer.
/datum/bot_brain/proc/invited_by(mob/living/talker, lower_msg)
	var/area/where = place_meant(lower_msg)
	var/minutes = bot_minutes_said(lower_msg)
	if(bot_text_has_any(lower_msg, list("meet me", "meet up")) && !minutes && !bot_text_has_any(lower_msg, list("drink", "break", "eat", "lunch", "later", "after", "bar")))
		return null //"meet me in Cargo" is a call to come now (bot_requests.dm)
	if(findtext(lower_msg, "can i get") || findtext(lower_msg, "can i have"))
		return null //an order
	if(was_stood_up_by(talker))
		bot_tally("invitations refused over being stood up")
		return pick("You stood me up last time. No.", "So I can sit there on my own again? No thanks.", "Last time you didn't even show.")
	if(!quiet_enough_for_a_break())
		return pick("Not with all this going on.", "Now? Not a chance.")
	var/doing = busy_with()
	if(!will_hang_out_with(talker) && !owes_them(talker))
		bot_tally("invitations turned down")
		return doing ? pick("Can't, I'm [doing].", "Too much on, I'm [doing]. Another time.") : no_line()
	where ||= pick_hangout(talker)
	if(!where)
		return pick("Nowhere to go, is there?", "Where, though?")
	if(!can_get_into(where))
		return "I can't get into [get_area_name(where, TRUE)]. Somewhere else?"
	var/datum/bot_promise/P = agree_to_meet(talker, where, minutes * (1 MINUTES))
	bot_tally("meetings agreed with a player")
	if(minutes)
		return "[P.place_name()], [minutes] minute\s. See you there."
	return doing ? pick("Sure. [P.place_name()], once I'm done [doing].", "Yeah, alright. Let me finish [doing]. [P.place_name()].") : pick("Sure, why not. [P.place_name()].", "Go on then. [P.place_name()].", "Yeah, I could do with a break. [P.place_name()].")

/// "in five minutes", "in 10 min": how many, up to 15. 0 if it doesn't say.
/proc/bot_minutes_said(lower_msg)
	var/static/regex/digits = regex("(\\d+) ?(minutes|minute|mins|min)\\b")
	var/static/list/words = list("a couple" = 2, "two min" = 2, "three min" = 3, "a few min" = 3, "five" = 5, "ten" = 10)
	if(digits.Find(lower_msg))
		return clamp(text2num(digits.group[1]), 1, 15)
	for(var/word in words)
		if(findtext(lower_msg, "in [word]") || findtext(lower_msg, "[word] min"))
			return words[word]
	return 0

/// Something a player says about the meeting they've got with it
/datum/bot_promise/proc/talk_about_meeting(mob/living/talker, lower_msg)
	if(bot_text_has_any(lower_msg, GLOB.bot_promise_cancel_words))
		var/was_waiting = there_at
		settle(BOT_PROMISE_CALLED_OFF, "they said they couldn't")
		bot_tally("meetings called off by the player")
		if(was_waiting)
			after_no_show(talker, TRUE)
		else
			stop_going()
		return pick("No worries. Another time.", "Alright, thanks for saying.", "Fair enough. Another time.")
	if(bot_text_has_any(lower_msg, GLOB.bot_promise_status_words))
		if(there_at)
			return pick("I'm here. [place_name()].", "In [place_name()] already. Where are you?")
		if(set_off)
			return pick("On my way.", "Nearly there.")
		var/doing = holder.busy_with()
		return doing ? pick("Yeah, just [doing] first.", "Still on. Let me finish [doing].") : "Yeah, going now."
	// A different place
	if(bot_text_has_any(lower_msg, GLOB.bot_promise_move_words))
		var/area/A = holder.place_meant(lower_msg)
		if(A && !holder.can_get_into(A))
			return "Can't get in there. [place_name()]'s fine."
		if(A)
			where = A
			there_at = 0
			set_off = FALSE
			next_try = 0
			tries = 0
			due = min(due, world.time + bot_minutes_said(lower_msg) * (1 MINUTES))
			expires = max(expires, world.time + BOT_MEET_LATEST)
			holder.break_until = 0
			stop_going()
			bot_tally("meetings moved")
			bot_log(holder, "PROMISE: meeting [who_name] in [place_name()] now")
			return pick("[place_name()] then. See you there.", "Alright, [place_name()].")
	if(!findtext(lower_msg, "?") && bot_text_has_any(lower_msg, GLOB.bot_promise_delay_words))
		give_them_longer(max(bot_minutes_said(lower_msg), 3) * (1 MINUTES))
		return there_at ? pick("Okay, I'll wait.", "Alright. I'll be here.") : pick("No rush.", "Okay. See you there.")
	if(bot_text_has_any(lower_msg, list("where", "which bar", "what place")))
		return there_at ? "[place_name()]. I'm here now." : "[place_name()]."
	if(bot_text_has_any(lower_msg, list("when", "what time")))
		var/left = round((due - world.time) / (1 MINUTES))
		return left >= 1 ? "In about [left] minute\s." : (there_at ? "Now. I'm here." : "Soon as I'm done here.")
	return null

/// Something a player says about the favour they've asked it
/datum/bot_promise/proc/talk_about_favour(mob/living/talker, lower_msg)
	if(bot_text_has_any(lower_msg, GLOB.bot_promise_cancel_words) || (bot_text_has_any(lower_msg, GLOB.bot_found_one_words) && !findtext(lower_msg, "?")))
		settle(BOT_PROMISE_CALLED_OFF, "they don't need it now")
		bot_tally("favours no longer needed")
		if(holder.current_goal?.favour_of() == favour || holder.suspended_goal?.favour_of() == favour)
			holder.drop_goals("[who_name] doesn't need it now")
		return pick("Okay, I'll leave it.", "No problem.", "Alright, good.")
	var/after_the_thing = favour.item_name && findtext(lower_msg, "where") && findtext(lower_msg, lowertext(favour.item_name))
	if(after_the_thing || bot_text_has_any(lower_msg, GLOB.bot_promise_status_words))
		if(started)
			if(favour.kind != "fetch")
				return pick("On it now.", "Coming.")
			return holder.find_carried_tool(favour.item_type) ? pick("Got it, bringing it now.", "On my way with it.") : pick("Still looking for \a [favour.item_name].", "Working on it.")
		var/doing = holder.busy_with()
		return doing ? pick("Haven't forgotten. Just [doing] first.", "After I'm done [doing].") : pick("Going now.", "Next thing I do.")
	return null
