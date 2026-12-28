// Role-hoppers: a job nobody's doing gets picked up by somebody who wasn't hired for it, healing first.
//
// It's the transfer a player gets. Ask on the radio, leave the ID at the HoP's door, and the HoP carries it to the ID console,
// reassigns it and brings it back. After that the card says Medical Doctor, which is all staff go by, and work_role() says the
// same to everything in here that asks what this bot does. With no HoP to ask, it gets on with what its own ID opens.
//
// The engine isn't anybody's to pick up lightly: only with the power going, and only a very competent bot.

#define BOT_HOP_COMPETENCE 0.8
/// Enough of the station off the mains that somebody ought to go and see why.
#define BOT_HOP_POWER_OUT 0.25
#define BOT_HOP_TRANSFER_WAIT (3 MINUTES)
#define BOT_HOP_REST (10 MINUTES)

/// What can be picked up, the most pressing first, and who's already doing it.
GLOBAL_LIST_INIT(bot_cover_jobs, list(
	"Medical Doctor" = list("Medical Doctor", "Chief Medical Officer", "Paramedic", "Geneticist", "Virologist"),
	"Chemist" = list("Chemist"),
	"Station Engineer" = list("Station Engineer", "Chief Engineer"),
	"Janitor" = list("Janitor"),
	"Botanist" = list("Botanist"),
	"Cook" = list("Cook"),
	"Bartender" = list("Bartender"),
	"Cargo Technician" = list("Cargo Technician", "Quartermaster"),
))

/// The ones done at a post behind a door, and what opens it. The rest are done anywhere on the station: a patient in the hall, a floor to mop.
GLOBAL_LIST_INIT(bot_cover_post_access, list(
	"Chemist" = ACCESS_CHEMISTRY,
	"Botanist" = ACCESS_HYDROPONICS,
	"Cook" = ACCESS_KITCHEN,
	"Bartender" = ACCESS_BAR,
	"Cargo Technician" = ACCESS_CARGO,
))

/// Jobs that run something the whole station leans on: the last one doing it stays put, or it's only moved the hole.
GLOBAL_LIST_INIT(bot_posts_to_keep, list("Medical Doctor", "Chemist", "Station Engineer", "Atmospheric Technician", "Scientist", "Roboticist"))

/// Transfers waiting on the HoP.
GLOBAL_LIST_EMPTY(bot_transfers)

/datum/bot_brain
	/// The job it's picked up, if it's a role-hopper that has.
	var/standing_in_for
	/// The job it's gone to ask for, which is as good as taken: the next one along should look elsewhere.
	var/applying_for
	var/next_hop_time = 0

/// What this bot does for a living, which isn't always what it was hired as.
/datum/bot_brain/proc/work_role()
	return standing_in_for || owner?.mind?.assigned_role //no owner: its body went (kill-mode gym asks after a death)

/proc/bot_job_of(mob/living/carbon/human/H)
	return H.bot_brain ? H.bot_brain.work_role() : H.mind?.assigned_role

/// Somebody else alive and aboard doing one of these jobs.
/proc/bot_on_duty(list/jobs, mob/living/carbon/human/asking)
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H == asking || !H.mind || !bot_fit_to_command(H) || !((bot_job_of(H) in jobs) || (H.bot_brain?.applying_for in jobs)))
			continue
		if(H.bot_brain?.gym_run && asking && get_area(H) != get_area(asking))
			continue
		return TRUE
	return FALSE

/// A good part of the station on its batteries or dark. Bot Gym and drills can say so.
/proc/bot_power_failing()
	if(!isnull(GLOB.bot_power_out_drill))
		return GLOB.bot_power_out_drill
	var/total = 0
	var/out = 0
	for(var/obj/machinery/power/apc/A as anything in GLOB.apcs_list)
		if(!is_station_level(A.z))
			continue
		total++
		if(!A.main_status)
			out++
	return total && out / total >= BOT_HOP_POWER_OUT

/// Says whether the power's failing, whatever the APCs do: a drill's or a Bot Gym scenario's say-so.
GLOBAL_VAR(bot_power_out_drill)

/// Anybody can mop. An engine can go badly wrong, and it's left alone until it has to be seen to.
/datum/bot_brain/proc/may_take_on(job)
	return job != "Station Engineer" || (competence >= BOT_HOP_COMPETENCE && bot_power_failing())

/// Whether its own card gets it to where the job's done (GLOB.bot_cover_post_access).
/datum/bot_brain/proc/card_opens_post(job)
	var/post = GLOB.bot_cover_post_access[job]
	if(!post)
		return TRUE
	var/obj/item/card/id/card = route_card()
	return card && (post in card.access)

/// The first job with nobody else on it. Null if that's the one this bot's already doing. `own_card`: only what its own card will do for.
/datum/bot_brain/proc/short_handed_job(own_card = FALSE)
	var/mine = work_role()
	if((mine in GLOB.bot_posts_to_keep) && !bot_on_duty(list(mine), owner))
		return null
	for(var/job in GLOB.bot_cover_jobs)
		if(!may_take_on(job) || (own_card && !card_opens_post(job)))
			continue
		if(!bot_on_duty(GLOB.bot_cover_jobs[job], owner))
			return job == work_role() ? null : job
	return null

/// The card to plan a route by. Doors take the one in the hand or the one worn (allowed()), so it's whichever opens more:
/// somebody else's in the hand, a head doing a transfer say, isn't to shut it in its own office.
/datum/bot_brain/proc/route_card()
	var/obj/item/card/id/held = owner.get_idcard(TRUE)
	var/obj/item/card/id/worn = owner.get_idcard(FALSE)
	if(!held || !worn)
		if(held || worn)
			had_a_card = TRUE
		return held || worn
	had_a_card = TRUE
	return length(worn.access) > length(held.access) ? worn : held

/datum/bot_brain
	/// It has had an ID on it at some point (route_card() saw one): from then on, having none is something it has lost (note_cardless_no_way()).
	/// A Bot Gym bot starts with none and never has been without.
	var/had_a_card = FALSE

/// Its card in its hand, out of the PDA if it's in one. Null if it hasn't got one.
/datum/bot_brain/proc/card_in_hand()
	var/obj/item/card/id/card = owner.get_idcard(FALSE)
	if(!card)
		return null
	if(is_carried(card) && (owner.get_active_held_item() == card || owner.get_inactive_held_item() == card))
		return card
	var/held_before = held_item_count()
	make_hand_free()
	// What went to make room is one input and the card out of the PDA the next, a beat later (hand_beat(), bot_human.dm): the Head of
	// Personnel set down what it held and had its card out in the same instant at the ID console, 65 instant_swaps in a 12-shift batch (bm8a)
	if(held_item_count() < held_before || world.time - telemetry_last_release_time < 2)
		hand_beat()
		if(QDELETED(card) || owner.get_idcard(FALSE) != card)
			return null
	var/obj/item/pda/P = card.loc
	if(istype(P))
		P.id = null
		P.update_icon()
	else
		owner.temporarilyRemoveItemFromInventory(card)
	if(!owner.put_in_hands(card))
		card.forceMove(owner.drop_location())
		return null
	card_out_at = world.time
	return card

/datum/bot_brain
	/// When it last took its card out for a machine (card_in_hand())
	var/card_out_at = -1 MINUTES

/// Back in the PDA it came out of, or on its chest.
/datum/bot_brain/proc/wear_card(obj/item/card/id/card)
	var/obj/item/pda/P = owner.wear_id
	if(istype(P) && !P.id)
		P.id_check(owner, card)
	else if(!istype(P))
		equip_displacing(card, ITEM_SLOT_ID)

/// Its own ID back out of an ID console it was at when something took it off the job (drop_goals(): a red alert), and whatever other card
/// was in with it put down on the floor where it can be fetched again. Bot Shift fin1205c run1, Emery Haldane (HoP): the red alert came with
/// its own card in the console's login slot, and from then on it had no ID: routes planned as "id=none, access=none", no way into its own
/// office to the console, nineteen promises of a new card and none made, "I can't get the door open from in here" in its own office, and four
/// crew asking for a new card every five minutes for the rest of the shift. TRUE if it took its card.
/datum/bot_brain/proc/take_own_card_out_of_console()
	if(QDELETED(owner) || owner.incapacitated())
		return FALSE
	for(var/obj/machinery/computer/card/C in range(1, owner))
		var/obj/item/card/id/mine = C.scan
		if(!mine || mine.registered_name != owner.real_name || !owner.Adjacent(C))
			continue
		var/obj/item/card/id/theirs = C.modify
		if(theirs)
			C.eject_id_modify(owner)
			if(theirs in owner.held_items)
				owner.dropItemToGround(theirs)
		C.eject_id_scan(owner)
		if(mine in owner.held_items)
			wear_card(mine)
		bot_log(src, "took its own ID back out of [C]")
		return TRUE
	return FALSE

/// Starts covering the job: work_role() says it from here, and its duties are worked out again for it. The news is told.
/datum/bot_brain/proc/take_up_job(job)
	standing_in_for = job
	applying_for = null
	duties = null //worked out again, for what it does now
	bot_log(src, "HOPPER: covering [job]")
	bot_tally("jobs covered")
	bot_news("[owner.real_name]'s covering [lowertext(job)] now, nobody else was", owner)

/datum/bot_duty/cover_short_handed
	name = "picking up what's short-handed"
	tier = BOT_DUTY_URGENT
	interval_min = 600
	interval_max = 1200
	priority = -10

/datum/bot_duty/cover_short_handed/applies_to(datum/bot_brain/bot)
	var/role = bot.owner.mind?.assigned_role
	return bot.playstyle == BOT_STYLE_HOPPER && !(role in GLOB.command_positions) && !(role in GLOB.security_positions)

/datum/bot_duty/cover_short_handed/try_start(datum/bot_brain/bot)
	if(world.time < bot.next_hop_time)
		return FALSE
	// Not with no card: a new one first (its lost-ID call), then a transfer. A clown whose card went down with its PDA in a fight took up
	// Cargo with no card at all, and went for supply consoles it had no way to, seven times in seven minutes (fin1205b run7, Pogo).
	if(!bot.route_card())
		return FALSE
	// Not from down on Lavaland or out of a mech, nor the one miner who works the Ripley (goals/mining_mech.dm): the Ripley's pilot took up
	// Chemistry with 99 ore in the box, out on the rock, and the next miner along found no Ripley at the dock (Bot Shift, 2026-11-12)
	if(bot.on_lavaland() || bot.in_mech() || GLOB.bot_mech_miner?.resolve() == bot)
		return FALSE
	if(!bot.gym_run && world.time < SSticker.round_start_time + 5 MINUTES)
		return FALSE //give the place time to fill up and see who's here
	// With nobody to change the card, only what the one it has will do for. Two assistants took up cooking on theirs with the Head of
	// Personnel gone, and set off for a kitchen that doesn't open for them every few minutes for the rest of the shift (Bot Shift night_base
	// run8, Blake Ferreira; run9, Sage Whitlock).
	var/hop = bot_find_hop(bot.owner)
	var/job = bot.short_handed_job(!hop)
	if(!job)
		return FALSE
	bot.next_hop_time = world.time + BOT_HOP_REST
	bot.applying_for = job
	var/datum/bot_goal/job_transfer/ask = new(job)
	if(hop && bot.assign_goal(ask))
		return TRUE
	if(!bot.card_opens_post(job)) //couldn't set off to ask for it: next time
		bot.applying_for = null
		return FALSE
	bot_say(bot.owner, ";Nobody on [job], so I'm covering it.")
	bot.take_up_job(job)
	return TRUE

/// Who can give a card new access: the HoP, or with none up, the Captain (it takes a card with ACCESS_CHANGE_IDS at the console, which
/// the Captain's has). With neither, nobody asks: four bots left their cards at an empty HoP's office in the first three minutes of a
/// played round.
/proc/bot_find_card_granter(mob/living/carbon/human/asking)
	. = bot_find_hop(asking)
	if(.)
		return
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.mind?.assigned_role != "Captain" || H.stat != CONSCIOUS || !bot_fit_to_command(H))
			continue
		if(H.bot_brain?.gym_run && asking && get_area(H) != get_area(asking))
			continue
		return H

/// The HoP, if there's one up and about.
/proc/bot_find_hop(mob/living/carbon/human/asking)
	for(var/mob/living/carbon/human/H in GLOB.carbon_list)
		if(H.mind?.assigned_role != "Head of Personnel" || H.stat != CONSCIOUS || !bot_fit_to_command(H))
			continue
		if(H.bot_brain?.gym_run && asking && get_area(H) != get_area(asking))
			continue
		return H
	return null

// ---------------------------------------------------------------------------------------------
// Asking
// ---------------------------------------------------------------------------------------------

/// A card left out for the HoP.
/datum/bot_transfer
	var/obj/item/card/id/card
	var/job
	var/mob/living/carbon/human/who
	/// Not a job: access somebody asked the HoP for and was promised (bot_asks.dm), and what it's called.
	var/list/add_access
	var/access_names
	/// Whichever HoP's gone to fetch it.
	var/datum/weakref/taken_by
	var/done = FALSE

/datum/bot_transfer/New(obj/item/card/id/C, title, mob/living/carbon/human/H)
	card = C
	job = title
	who = H
	GLOB.bot_transfers += src
	if(C)
		RegisterSignal(C, COMSIG_PARENT_QDELETING, PROC_REF(gone))
	if(H)
		RegisterSignal(H, COMSIG_PARENT_QDELETING, PROC_REF(gone))

/// Its card or whoever asked is deleted: over, and it lets go of them. Only the asker's own step deleted one, so an asker who
/// died waiting (or one the HoP was promised, which nobody waits on) left it on GLOB.bot_transfers for good, a hard delete for the
/// body and the card. It isn't deleted itself: the steps working on it hold it (deleted, it was a hard delete of its own), and
/// they give up on a transfer with no card or nobody to hand it back to.
/datum/bot_transfer/proc/gone(datum/source)
	SIGNAL_HANDLER
	GLOB.bot_transfers -= src
	if(source == card)
		card = null
	if(source == who)
		who = null

/datum/bot_transfer/Destroy()
	GLOB.bot_transfers -= src
	card = null
	who = null
	return ..()

/// Out to the HoP's door, and a word on the radio.
/datum/bot_goal/job_transfer
	lawful = TRUE
	doing = "asking the HoP for a transfer"
	var/job

/datum/bot_goal/job_transfer/New(title)
	. = ..()
	job = title

/datum/bot_goal/job_transfer/resolve_target(datum/bot_brain/bot)
	target = bot.department_doorstep(null, /area/crew_quarters/heads/hop)
	if(!target && bot.gym_run)
		target = get_turf(bot.owner)

/datum/bot_goal/job_transfer/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/await_transfer(job))
	return list(S)

/datum/bot_goal/job_transfer/on_give_up(datum/bot_brain/bot)
	bot.take_up_job(job) //no way of asking: on with what its own ID opens

/// Card on the floor at the door, and stood over it until it comes back.
/datum/bot_step/paced/await_transfer
	max_clicks = 3
	optional = TRUE
	var/job
	var/datum/bot_transfer/transfer
	var/give_up_at

/datum/bot_step/paced/await_transfer/New(title)
	. = ..()
	job = title

/datum/bot_step/paced/await_transfer/start(datum/bot_brain/bot)
	var/obj/item/card/id/card = bot.card_in_hand()
	if(!card || !bot.owner.dropItemToGround(card))
		bot.take_up_job(job)
		return FALSE
	transfer = new(card, job, bot.owner)
	give_up_at = world.time + BOT_HOP_TRANSFER_WAIT
	bot_say(bot.owner, ";Nobody on [job]. HoP, could I get a transfer? My card's at your door.")
	bot_log(bot, "HOPPER: left [card] for the HoP, for [job]")
	return TRUE

/datum/bot_step/paced/await_transfer/do_click(datum/bot_brain/bot)
	var/obj/item/card/id/card = transfer.card
	if(QDELETED(card))
		return FALSE
	if((transfer.done || world.time > give_up_at) && isturf(card.loc))
		// Back in its hand before it goes, wherever on the floor the card's got to. Two bots walked off from theirs a tile away in a
		// played round, pushed off the spot by another come to wait at the same door, and a doctor spent the shift locked out of Medbay.
		if(!bot.owner.Adjacent(card))
			if(get_dist(bot.owner, card) > 7 || world.time > give_up_at + BOT_HOP_TRANSFER_WAIT)
				return FALSE
			if(bot.pursuing_kind != "follow" || bot.pursue_target != card)
				bot.pursue(card, "follow", force = TRUE)
			wait_for = 1 SECONDS
			return TRUE
		bot.stop_pursuit()
		bot.try_pickup_target(card)
		bot.wear_card(card)
		return FALSE
	if(world.time > give_up_at + BOT_HOP_TRANSFER_WAIT)
		return FALSE
	bot.telemetry_last_activity = world.time //waiting at a door for somebody isn't going quiet
	wait_for = 3 SECONDS
	return TRUE

/datum/bot_step/paced/await_transfer/finish(datum/bot_brain/bot)
	var/got_it = transfer.done
	bot.check_card_back(transfer.card)
	qdel(transfer)
	transfer = null
	if(!got_it)
		bot_log(bot, "HOPPER: nobody came for the card")
	bot.take_up_job(job)
	return GOAL_STEP_SUCCESS

// ---------------------------------------------------------------------------------------------
// The HoP's end of it
// ---------------------------------------------------------------------------------------------

/datum/bot_duty/job_transfers
	name = "seeing to transfers"
	tier = BOT_DUTY_URGENT
	jobs = list("Head of Personnel", "Captain")
	interval_min = 50
	interval_max = 100
	priority = 15

/datum/bot_duty/job_transfers/try_start(datum/bot_brain/bot)
	if(bot.work_role() == "Captain" && bot_find_hop(bot.owner))
		return FALSE //the HoP's, while there's one on
	if(length(GLOB.bot_new_ids_promised) && bot.find_id_console()) //somebody who's lost their card, promised a new one (below)
		var/list/promise = bot.next_new_id_promise()
		if(promise)
			return bot.assign_goal(new /datum/bot_goal/print_new_id(promise))
	if(length(GLOB.bot_access_pending) && bot.find_id_console()) //a card left on the desk for access it promised (bot_asks.dm)
		var/datum/bot_transfer/promised = bot.find_promised_card()
		if(promised)
			return bot.assign_goal(new /datum/bot_goal/process_transfer(promised))
	for(var/datum/bot_transfer/T as anything in GLOB.bot_transfers)
		if(!T.taken_by?.resolve() && !T.done && isturf(T.card?.loc) && bot.find_id_console() && (!bot.gym_run || get_area(T.card) == get_area(bot.owner)))
			return bot.assign_goal(new /datum/bot_goal/process_transfer(T))
	return FALSE

/// The console that does reassignments, not the departmental ones.
/datum/bot_brain/proc/find_id_console()
	var/obj/machinery/computer/card/best
	for(var/obj/machinery/computer/card/C as anything in bot_instances_of(/obj/machinery/computer/card))
		if(QDELETED(C) || C.z != owner.z || C.target_dept || !C.is_operational() || (gym_run && get_area(C) != get_area(owner)))
			continue
		if(istype(get_area(C), /area/crew_quarters/heads/hop))
			return C
		if(!best || get_dist(owner, C) < get_dist(owner, best))
			best = C
	return best

/// Pick the card up, reassign it, bring it back.
/datum/bot_goal/process_transfer
	lawful = TRUE
	doing = "doing a transfer"
	var/datum/bot_transfer/transfer

/datum/bot_goal/process_transfer/New(datum/bot_transfer/T)
	. = ..()
	transfer = T

/datum/bot_goal/process_transfer/resolve_target(datum/bot_brain/bot)
	if(!QDELETED(transfer) && !QDELETED(transfer.card) && !transfer.done)
		target = bot.find_id_console()

/datum/bot_goal/process_transfer/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	var/datum/bot_step/move_to/back = new
	back.step_target = transfer.who
	S.steps = list(new /datum/bot_step/fetch_transfer_card(transfer), new /datum/bot_step/move_to(), new /datum/bot_step/paced/reassign_card(transfer), back, new /datum/bot_step/hand_back_card(transfer))
	return list(S)

/datum/bot_goal/process_transfer/on_give_up(datum/bot_brain/bot)
	if(!QDELETED(transfer) && !transfer.done)
		transfer.taken_by = null
		if(bot.is_carried(transfer.card)) //back where it can be found
			bot.owner.dropItemToGround(transfer.card)

/datum/bot_step/fetch_transfer_card
	var/datum/bot_transfer/transfer

/datum/bot_step/fetch_transfer_card/New(datum/bot_transfer/T)
	. = ..()
	transfer = T

/datum/bot_step/fetch_transfer_card/execute(datum/bot_brain/bot)
	if(QDELETED(transfer) || QDELETED(transfer.card))
		return GOAL_STEP_FAIL
	if(bot.is_carried(transfer.card))
		bot.put_away(transfer.card) //in the hand, it's the card the doors and the route would go by
		return GOAL_STEP_SUCCESS
	transfer.taken_by = WEAKREF(bot)
	if(isturf(transfer.card.loc) && bot.suspend_goal_for(new /datum/bot_goal/take_item/exact(transfer.card)))
		return GOAL_STEP_PENDING
	return GOAL_STEP_FAIL

/// The console's own buttons (card.dm Topic()): both cards in, log in, assign, both cards out. Whatever they could already open
/// stays on the card: nobody loses the way home.
/datum/bot_step/paced/reassign_card
	max_clicks = 8
	var/datum/bot_transfer/transfer
	var/obj/item/card/id/own

/datum/bot_step/paced/reassign_card/New(datum/bot_transfer/T)
	. = ..()
	transfer = T

/datum/bot_step/paced/reassign_card/start(datum/bot_brain/bot)
	if(!bot.owner.get_idcard(FALSE) && !bot.owner.get_idcard(TRUE))
		bot.take_own_card_out_of_console() //its card left in the console by an earlier try
	own = bot.card_in_hand()
	return !QDELETED(transfer) && !QDELETED(transfer.card) && own && istype(bot.current_goal?.target, /obj/machinery/computer/card)

/datum/bot_step/paced/reassign_card/do_click(datum/bot_brain/bot)
	var/obj/machinery/computer/card/C = bot.current_goal.target
	if(QDELETED(C) || !bot.owner.Adjacent(C) || !transfer.card)
		return FALSE
	if(transfer.done)
		if(!bot.id_console_cards_away_click(C, own, transfer.card))
			return FALSE
		wait_for = rand(4, 8)
		return TRUE
	if(!C.scan)
		return bot.use_item_on(own, C) && C.scan == own
	if(!C.modify)
		return bot.use_item_on(transfer.card, C) && C.modify == transfer.card
	if(C.scan != own || C.modify != transfer.card)
		return FALSE //somebody's using it
	if(!(ACCESS_CHANGE_IDS in own.access))
		return FALSE
	if(transfer.add_access)
		bot.telemetry_ui_action(C, "access")
		C.modify.access |= transfer.add_access
		playsound(C, 'sound/machines/terminal_prompt_confirm.ogg', 50, 0)
		transfer.done = TRUE //the cards come out on the next clicks
		bot_log(bot, "HOP: gave [transfer.who] access to [transfer.access_names]")
		bot.note_paperwork("[transfer.who]: access to [transfer.access_names]") //goals/hop_paperwork.dm
		bot_tally("access given")
		wait_for = rand(4, 8)
		return TRUE
	var/datum/job/J = SSjob.GetJob(transfer.job)
	if(!J)
		return FALSE
	C.modify.access |= J.get_access()
	C.modify.assignment = transfer.job
	if(C.modify.registered_account)
		C.modify.registered_account.account_job = J
	playsound(C, 'sound/machines/terminal_prompt_confirm.ogg', 50, 0)
	transfer.done = TRUE //the cards come out on the next clicks
	bot_log(bot, "HOPPER: made [transfer.who] a [transfer.job]")
	bot.note_paperwork("[transfer.who]: transferred to [transfer.job]") //goals/hop_paperwork.dm
	bot_tally("transfers")
	wait_for = rand(4, 8)
	return TRUE

/datum/bot_step/paced/reassign_card/finish(datum/bot_brain/bot)
	// Cut short (out of reach, out of clicks): both back out, before anything else
	var/obj/machinery/computer/card/C = bot.current_goal?.target
	if(istype(C) && bot.owner.Adjacent(C))
		if(C.modify == transfer?.card)
			C.eject_id_modify(bot.owner)
		if(C.scan == own)
			C.eject_id_scan(bot.owner)
	if(own && own.loc != bot.owner.wear_id)
		bot.wear_card(own)
	if(transfer?.done)
		if(transfer.card && (transfer.card in bot.owner.held_items))
			bot.put_away(transfer.card)
		return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// After the change at the ID console, one move of putting the cards away, as a player clicks them out: the other card out, its own card
/// out, its own card back in its PDA or on its chest, the other card in the bag. TRUE if it made one, FALSE when there's nothing left to do.
/// All four in the tick the change was made were 65 instant_swaps at the console in a 12-shift batch (bm8a).
/datum/bot_brain/proc/id_console_cards_away_click(obj/machinery/computer/card/C, obj/item/card/id/own, obj/item/card/id/other)
	if(other && C.modify == other)
		C.eject_id_modify(owner)
		return TRUE
	if(own && C.scan == own)
		C.eject_id_scan(owner)
		return TRUE
	// A card with nowhere to go stays in hand, and that's the end of the clicks. Each try used to count as a click made, and a HoP with
	// its bag full tried to put the other card away every half second for three minutes, till the goal went quiet and the transfer was
	// given up (14 to 20 times a batch, assess2).
	if(own && (own in owner.held_items))
		wear_card(own)
		return !(own in owner.held_items)
	if(other && (other in owner.held_items))
		return put_away(other)
	return FALSE

/datum/bot_step/hand_back_card
	var/datum/bot_transfer/transfer

/datum/bot_step/hand_back_card/New(datum/bot_transfer/T)
	. = ..()
	transfer = T

/datum/bot_step/hand_back_card/execute(datum/bot_brain/bot)
	if(QDELETED(transfer) || QDELETED(transfer.card) || !transfer.who)
		return GOAL_STEP_SUCCESS //they've gone: it's their loss
	bot.owner.dropItemToGround(transfer.card)
	bot_say(bot.owner, transfer.add_access ? "There you go, [transfer.who.name]. You've got [transfer.access_names] now." : "There you go, [transfer.who.name]. You're a [transfer.job] now.")
	return GOAL_STEP_SUCCESS

#undef BOT_HOP_COMPETENCE
#undef BOT_HOP_POWER_OUT
#undef BOT_HOP_TRANSFER_WAIT
#undef BOT_HOP_REST

// ---------------------------------------------------------------------------------------------
// Its own card
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// Its own ID, known to be lying where it left it (the HoP's door), to go back for (get_my_card_back).
	var/datum/weakref/missing_card
	/// Somebody who said they'd got its ID, and until when it waits for them to bring it.
	var/datum/weakref/card_finder
	var/card_wait_until = 0
	/// Until when it knows the box of spare IDs has no card in it (get_blank_card), and says so to whoever asks for a new one.
	var/out_of_blank_cards_until = 0

/// Its own ID on it: worn, in its PDA or in a hand.
/datum/bot_brain/proc/has_own_card()
	var/obj/item/card/id/worn = owner.get_idcard(FALSE)
	var/obj/item/card/id/held = owner.get_idcard(TRUE)
	return (worn && worn.registered_name == owner.real_name) || (held && held.registered_name == owner.real_name)

/// The wait at the HoP's door over: the card back on it, or noted as missing to go back for.
/datum/bot_brain/proc/check_card_back(obj/item/card/id/card)
	if(!card || QDELETED(card) || is_carried(card))
		return
	missing_card = WEAKREF(card)
	bot_log(src, "left without [card] - it isn't where it was left")

/// Its own card lying where it can get to it: the one it knows it left, or one it can see.
/datum/bot_brain/proc/my_card_to_fetch()
	if(has_own_card())
		missing_card = null
		return null
	var/obj/item/card/id/card = missing_card?.resolve()
	if(card && isturf(card.loc) && card.z == owner.z && get_dist(owner, card) <= 60 && can_walk_lawfully_to(card))
		return card
	for(var/obj/item/card/id/seen in view(7, owner))
		if(isturf(seen.loc) && seen.registered_name == owner.real_name)
			return seen
	return null

/datum/bot_duty/get_my_card_back
	name = "getting my ID back"
	tier = BOT_DUTY_URGENT
	priority = 40
	interval_min = 30
	interval_max = 60

/datum/bot_duty/get_my_card_back/try_start(datum/bot_brain/bot)
	if(bot.gone_loud()) //goals/robust.dm: no name to keep up
		return FALSE
	if(bot.state == BOT_STATE_WANDER && !bot.owner.incapacitated() && !bot.owner.handcuffed)
		var/obj/item/bagged = bot.own_card_in_bag()
		if(bagged && bot.ready_in_hand(bagged))
			bot_log(bot, "took [bagged] out of the bag, with no jumpsuit to wear it on")
			return FALSE
	var/obj/item/card/id/card = bot.my_card_to_fetch()
	return card ? bot.assign_goal(new /datum/bot_goal/take_item/exact/my_card(card)) : FALSE

/// Its own card in its bag, by itself or in its PDA, with no jumpsuit to wear it on and nothing in hand a door reads. In the bag it opens
/// nothing. A miner jaunted out of a drake fight with its jumpsuit burnt away, put its PDA in the bag with the ID still in it, and sat shut
/// in a maintenance pocket for minutes asking the HoP for a new one (batch assess1 run5, Jo Sandoval).
/datum/bot_brain/proc/own_card_in_bag()
	if(owner.wear_id || owner.w_uniform || route_card())
		return null
	var/list/carried = owner.GetAllContents()
	var/obj/item/found
	for(var/obj/item/pda/P in carried)
		if(P.id?.registered_name == owner.real_name)
			found = P
			break
	if(!found)
		for(var/obj/item/card/id/card in carried)
			if(card.registered_name == owner.real_name && !istype(card.loc, /obj/item/pda))
				found = card
				break
	if(!found || owner.can_equip(found, ITEM_SLOT_ID, TRUE, TRUE)) //one it can wear isn't this
		return null
	return found

/datum/bot_goal/take_item/exact/my_card
	doing = "getting my ID back"

/datum/bot_goal/take_item/exact/my_card/on_success(datum/bot_brain/bot)
	. = ..()
	for(var/obj/item/card/id/card in bot.owner.held_items)
		if(card.registered_name == bot.owner.real_name)
			bot.wear_card(card)
	bot.missing_card = null
	var/mob/living/finder = bot.card_finder?.resolve()
	if(finder && get_dist(bot.owner, finder) <= 7)
		bot_say(bot.owner, pick("Thanks for that!", "Cheers, you're a lifesaver.", "Thank you!"))
	bot.card_finder = null
	bot.card_wait_until = 0

/// Somebody's found an ID and says it's this bot's. Its own missing, it's glad of it, says where it is and waits there for them, or for
/// them to drop it, if they're in sight. With its own on it, it says so.
/datum/bot_brain/proc/about_my_card(mob/living/talker, over_radio)
	if(has_own_card())
		return pick("Not mine, I've got mine.", "Huh? Mine's right here.", "Must be somebody else's, I've got mine on me.")
	card_finder = WEAKREF(talker)
	card_wait_until = world.time + 3 MINUTES
	var/place = get_area_name(owner, TRUE)
	if(!over_radio && get_dist(owner, talker) <= 7)
		return pick("Oh, that's mine! Thanks. Drop it here?", "My ID! Thank you. Can you drop it for me?", "That's mine, thanks! Just put it down, I'll grab it.")
	return pick("Oh, that's mine! I'm in [place], can you bring it?", "My ID! I'm at [place], I'll wait here.", "Thank you! I'm in [place], I'll stay put.")

/// Waiting where it said it would for its card: over to them when they're in sight, stood still otherwise, and over to the card the moment
/// it's on the floor (get_my_card_back). Only between jobs, and only while it hasn't got it back.
/datum/bot_brain/proc/wait_for_my_card()
	if(state != BOT_STATE_WANDER || has_own_card())
		card_wait_until = 0
		return FALSE
	if(my_card_to_fetch())
		return FALSE //the duties see to it
	var/mob/living/finder = card_finder?.resolve()
	if(finder && get_dist(owner, finder) <= 7 && (finder in view(7, owner)))
		if(get_dist(owner, finder) > 1 && (pursuing_kind != "follow" || pursue_target != finder))
			pursue(finder, "follow", force = TRUE)
		return TRUE
	if(pursuing_kind)
		stop_pursuit()
	return TRUE

// ---------------------------------------------------------------------------------------------
// A new card for somebody who's lost theirs
// ---------------------------------------------------------------------------------------------
// The user's Captain lost his ID to a blast (round-01.12.53), went to the HoP's office and said "HOP, I need my ID", "I'm captain",
// "KAI make me a new ID please". The HoP was doing EVA access at the window, told him he shouldn't be in there, and that was all. A HoP
// knows the face against the manifest: a blank from the box of spare IDs (the HoP's locker has two), the console, the name and the job
// on the manifest with that job's access, and back to them with it.

/// Promises of a new card: list(weakref to who, job, until when).
GLOBAL_LIST_EMPTY(bot_new_ids_promised)

/// The job on the manifest for somebody whose face can be seen, whatever card they've got or haven't. Null if nobody can tell who they
/// are, or they aren't on it.
/proc/bot_manifest_job(mob/living/carbon/human/H)
	if(!istype(H) || H.name != H.real_name || !GLOB.data_core)
		return null
	var/datum/data/record/R = find_record("name", H.real_name, GLOB.data_core.general)
	return R?.fields["rank"]

/datum/bot_request_kind/new_id
	name = "new ID"
	jobs = list("Head of Personnel")
	strong_words = list("new id", "new card", "need id", "need an id", "need my id", "lost my id", "lost id", "id is missing", "id's missing", "my id's gone", "my id is gone",
		"replacement id", "spare id", "make me an id", "make me a new id", "print me an id", "id back")
	ack_lines = list("Hang on.", "Sure, one sec.", "Let me see.")
	walks_there = FALSE
	needs_place = FALSE
	answers_itself = TRUE //consider_new_id() always says something: "Hang on." in front of "No problem, a new card coming up." was two answers
	doing = "seeing to a new ID"
	precedence = 2 //before "access": "new id with engineering access" is a new card first

/datum/bot_request_kind/new_id/attend(datum/bot_brain/bot, datum/bot_request/R)
	bot.consider_new_id(R.caller_ref?.resolve(), R.radio_freq)

/// Asked for a new card. The face against the manifest, as a HoP checks it: nobody gets a card in a name that isn't theirs.
/datum/bot_brain/proc/consider_new_id(mob/living/carbon/human/who, radio_freq)
	if(!istype(who))
		return
	var/prefix = bot_radio_prefix(radio_freq)
	talking_to(who)
	if(who.name != who.real_name)
		say_after_typing(prefix + pick("Who's asking? I can't see your face.", "Show me your face first.", "I can't make a card for somebody I can't see."))
		return
	if(bot_is_wanted(who))
		say_after_typing(prefix + pick("You're wanted by Security. Sort that out first.", "Not while Security's after you."))
		return
	var/obj/item/card/id/worn = who.get_idcard(FALSE)
	if(worn?.registered_name == who.real_name)
		say_after_typing(prefix + pick("You've got one on you.", "That's your card right there.", "You're wearing it."))
		return
	var/job = bot_manifest_job(who)
	if(!job || !SSjob.GetJob(job))
		say_after_typing(prefix + pick("You're not on the manifest.", "I can't find you on the manifest.", "There's no record of you."))
		return
	for(var/list/promise as anything in GLOB.bot_new_ids_promised)
		var/datum/weakref/ref = promise[1]
		if(ref.resolve() == who)
			say_after_typing(prefix + pick("I'm on it.", "Working on it.", "Yeah, yeah, it's coming."))
			return
	// It went to the box of spares not long ago and there was no card in it: no promise to make, and nobody to say it to twice. The HoP in
	// Bot Shift fin1205c run5 (Elliot Mbeki) promised five new cards, made two, and then fetched the empty box and said "Sorry, I couldn't get
	// a card made" to every one after.
	if(world.time < out_of_blank_cards_until)
		say_after_typing(prefix + pick("I'm out of blank cards, sorry.", "No spare cards left, I'm afraid.", "The box is empty, I can't make you one."))
		if(who.bot_brain)
			who.bot_brain.no_new_id_until = world.time + 15 MINUTES
		return
	GLOB.bot_new_ids_promised += list(list(WEAKREF(who), job, world.time + 5 MINUTES, WEAKREF(src)))
	bot_log(src, "promised [who] a new [job] ID")
	say_after_typing(prefix + pick("Right, [who.first_name()]. I'll print you a new one.", "No problem, a new [job] card coming up.", "Okay, give me a minute and I'll have a card for you."))

/// The first promise still worth keeping that's this bot's to keep (it made it, or whoever did is gone), taken off the list.
/datum/bot_brain/proc/next_new_id_promise()
	for(var/list/promise as anything in GLOB.bot_new_ids_promised.Copy())
		var/datum/weakref/ref = promise[1]
		var/mob/living/carbon/human/who = ref.resolve()
		if(!who || who.stat == DEAD || world.time > promise[3])
			GLOB.bot_new_ids_promised -= list(promise)
			continue
		var/datum/weakref/promiser_ref = promise[4]
		var/datum/bot_brain/promiser = promiser_ref?.resolve()
		if(promiser != src && promiser && !QDELETED(promiser.owner) && promiser.owner.stat == CONSCIOUS)
			continue
		if(gym_run && get_area(who) != get_area(owner))
			continue
		GLOB.bot_new_ids_promised -= list(promise)
		return promise
	return null

/datum/bot_goal/print_new_id
	lawful = TRUE
	doing = "printing somebody a new ID"
	var/datum/weakref/who_ref
	var/job
	/// The blank it's making into theirs
	var/obj/item/card/id/blank

/datum/bot_goal/print_new_id/New(list/promise)
	. = ..()
	who_ref = promise[1]
	job = promise[2]

/datum/bot_goal/print_new_id/Destroy()
	blank = null
	return ..()

/datum/bot_goal/print_new_id/resolve_target(datum/bot_brain/bot)
	if(who_ref?.resolve())
		target = bot.find_id_console()

/datum/bot_goal/print_new_id/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/case_work/S = new
	var/datum/bot_step/move_to/to_them = new
	to_them.step_target = who_ref?.resolve()
	S.steps = list(new /datum/bot_step/get_blank_card(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/make_new_card(), to_them, new /datum/bot_step/hand_new_card())
	return list(S)

/datum/bot_goal/print_new_id/on_give_up(datum/bot_brain/bot)
	var/mob/living/who = who_ref?.resolve()
	if(who && !bot.gym_scripted)
		bot.say_after_typing(pick(";Sorry [who.name], I couldn't get a card made.", ";[who.name], no luck with your new card."))
	var/mob/living/carbon/human/asker = who
	if(istype(asker) && asker.bot_brain)
		asker.bot_brain.no_new_id_until = world.time + 15 MINUTES //told no: it doesn't ask again for a while (call_for())

/// The box of spare IDs, from its locker or wherever it's lying
/datum/bot_goal/acquire_item_type/id_box
	item_type = /obj/item/storage/box/ids

/// A blank card in hand: one it's carrying, one out of a box of spares it's carrying, or the box fetched first.
/datum/bot_step/get_blank_card
	var/fetched = FALSE

/datum/bot_step/get_blank_card/execute(datum/bot_brain/bot)
	var/datum/bot_goal/print_new_id/G = bot.current_goal
	if(!istype(G))
		return GOAL_STEP_FAIL
	for(var/obj/item/card/id/card in bot.owner.GetAllContents())
		if(card.type == /obj/item/card/id && !card.registered_name && !istype(card.loc, /obj/item/storage/box/ids))
			G.blank = card
			bot.put_away(card)
			return GOAL_STEP_SUCCESS
	for(var/obj/item/storage/box/ids/box in bot.owner.GetAllContents())
		var/obj/item/card/id/card = locate(/obj/item/card/id) in box
		if(!card)
			continue
		// The box just taken up, and a card out of it the next move, a beat later: in the same instant it was an instant_swap and a
		// pickup_burst in every new-ID gym run (asks: "lost their ID asks the HoP")
		bot.hand_beat()
		if(QDELETED(card) || QDELETED(box) || card.loc != box || !(box in bot.owner.GetAllContents()))
			return GOAL_STEP_FAIL
		if(SEND_SIGNAL(box, COMSIG_TRY_STORAGE_TAKE, card, bot.owner.drop_location()) && bot.owner.put_in_hands(card))
			G.blank = card
			bot.put_away(card)
			bot.put_away(box)
			return GOAL_STEP_SUCCESS
	if(fetched)
		bot.out_of_blank_cards_until = world.time + 10 MINUTES
		return GOAL_STEP_FAIL //went for the box and came back without one
	fetched = TRUE
	if(bot.suspend_goal_for(new /datum/bot_goal/acquire_item_type/id_box()))
		return GOAL_STEP_PENDING
	return GOAL_STEP_FAIL

/// The console's buttons, as for a transfer: its own card and the blank in, the name and the job typed, both out.
/datum/bot_step/paced/make_new_card
	max_clicks = 8
	var/obj/item/card/id/own
	var/done = FALSE

/datum/bot_step/paced/make_new_card/start(datum/bot_brain/bot)
	var/datum/bot_goal/print_new_id/G = bot.current_goal
	if(!bot.owner.get_idcard(FALSE) && !bot.owner.get_idcard(TRUE))
		bot.take_own_card_out_of_console() //its card left in the console by an earlier try
	own = bot.card_in_hand()
	return istype(G) && !QDELETED(G.blank) && own && istype(G.target, /obj/machinery/computer/card)

/datum/bot_step/paced/make_new_card/do_click(datum/bot_brain/bot)
	var/datum/bot_goal/print_new_id/G = bot.current_goal
	var/obj/machinery/computer/card/C = G?.target
	var/mob/living/carbon/human/who = G?.who_ref?.resolve()
	if(QDELETED(C) || QDELETED(G.blank) || !who || !bot.owner.Adjacent(C))
		return FALSE
	if(done) //the cards out and away a click at a time (id_console_cards_away_click())
		if(!bot.id_console_cards_away_click(C, own, G.blank))
			return FALSE
		wait_for = rand(4, 8)
		return TRUE
	if(!C.scan)
		return bot.use_item_on(own, C) && C.scan == own
	if(!C.modify)
		return bot.use_item_on(G.blank, C) && C.modify == G.blank
	if(C.scan != own || C.modify != G.blank || !(ACCESS_CHANGE_IDS in own.access))
		return FALSE //somebody else's cards in it, or it can't change IDs
	var/datum/job/J = SSjob.GetJob(G.job)
	if(!J)
		return FALSE
	bot.telemetry_ui_action(C, "new card")
	G.blank.registered_name = who.real_name
	G.blank.assignment = G.job
	G.blank.access = J.get_access()
	G.blank.update_label()
	playsound(C, 'sound/machines/terminal_prompt_confirm.ogg', 50, 0)
	done = TRUE //the cards come out on the next clicks
	bot_log(bot, "HOP: made [who] a new [G.job] ID")
	bot_tally("new IDs made")
	wait_for = rand(4, 8)
	return TRUE

/datum/bot_step/paced/make_new_card/finish(datum/bot_brain/bot)
	// Cut short (out of reach, out of clicks): both back out
	var/datum/bot_goal/print_new_id/G = bot.current_goal
	var/obj/machinery/computer/card/C = G?.target
	if(istype(C) && bot.owner.Adjacent(C))
		if(G.blank && C.modify == G.blank)
			C.eject_id_modify(bot.owner)
		if(C.scan == own)
			C.eject_id_scan(bot.owner)
	if(own && own.loc != bot.owner.wear_id)
		bot.wear_card(own)
	if(done)
		if(istype(G) && G.blank && (G.blank in bot.owner.held_items))
			bot.put_away(G.blank)
		return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

/// Into their hands if there's one free, at their feet if not.
/datum/bot_step/hand_new_card/execute(datum/bot_brain/bot)
	var/datum/bot_goal/print_new_id/G = bot.current_goal
	var/mob/living/carbon/human/who = G?.who_ref?.resolve()
	if(!istype(G) || QDELETED(G.blank) || !who)
		return GOAL_STEP_FAIL
	var/obj/item/card/id/card = G.blank
	bot.owner.dropItemToGround(card)
	if(bot.owner.Adjacent(who) && !who.incapacitated())
		who.put_in_hands(card)
	bot_say(bot.owner, pick("Here's your new card, [who.first_name()].", "There you go, [who.name]. New ID.", "All done. Try not to lose this one."))
	return GOAL_STEP_SUCCESS
