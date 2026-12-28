// Human-like action primitives. Everything a bot does with its hands should go through these, so
// it looks like a person doing it rather than an engine call:
//
//  - human_pause(): clicks come at a human rhythm - a short reaction/aim delay when switching to a
//    new thing, and never faster than a person can click. Measured before this existed: 9 hand
//    drill head swaps in 2.5s, and a hardsuit, mask, magboots and tank grabbed within 2ms.
//  - ready_in_hand(): the tool goes into the ACTIVE hand before it's used, the way a player has to
//    draw it off the belt first. Measured before: the jaws of life used 28 times without ever
//    leaving the belt.
//  - use_tool_on(): a help-intent click with a tool (crowbar/jaws on a door, tank on a canister) -
//    the same click that routes to try_to_crowbar()/attackby() for a player.
//  - face_atom() is called by use_atom()/use_item_on() before every interaction; a player's click
//    always turns them toward what they click.
//
// Telemetry (bot_telemetry.dm) and the Bot Gym report where bots still don't meet these rules.

// The pace itself (between clicks, and turning to a different thing) is in foundation/human_limits.dm, by skill.

/datum/bot_brain
	var/next_click_time = 0
	/// Weak so a clicked thing that then gets destroyed (a smashed window, a squashed mouse) can still be
	/// garbage collected - only ever compared, never used.
	var/datum/weakref/last_click_target
	/// While human_pause() is waiting to click, the bot is reaching for something - handle_wander()
	/// doesn't set off somewhere new until then. A time, not a flag, so it can never get left on.
	var/mid_click_until = 0

/// Waits until a human could plausibly make the next click on `target`. Sleeps - only call from
/// code that can (goal steps, obstruction clearing, pickups), never from pathfinding checks.
/datum/bot_brain/proc/human_pause(atom/target)
	var/wait = next_click_time - world.time
	var/datum/weakref/target_ref = WEAKREF(target)
	if(target_ref != last_click_target)
		wait = max(wait, 0) + reaction_delay() //foundation/human_limits.dm
	if(wait > 0)
		mid_click_until = world.time + wait
		sleep(wait)
	last_click_target = target_ref
	next_click_time = world.time + click_interval()

/// A beat between two inputs of the hands: something put away or set down to make room, and the next thing taken, or the thing drawn and
/// the click it's for. Each is an input of a player's own (a key, a click on the bag, a click on the thing), and a person doesn't make two in
/// one instant: telemetry had a drop and a pickup in the same tick about a thousand times a shift, and the item drawn off a belt or out of a
/// bag clicked on a door in the same one. Sleeps, like human_pause().
/datum/bot_brain/proc/hand_beat()
	var/wait = hand_beat_length()
	mid_click_until = world.time + wait
	sleep(wait)
	next_click_time = max(next_click_time, world.time + click_interval())

/// Before something just taken into a hand is put away: a beat, if the taking was this instant. Taken up (off the floor, out of a
/// machine or a fridge) is one input and put away (a click on the bag) the next; in one instant the thing went into the bag without
/// ever being seen in a hand: 63% of the 11,976 pickups followed by a put-away in a 12-shift batch were under 0.2 s apart (bm8a,
/// tools/bot_gym/hand_gaps.py --pair pickup,unequip). TRUE if it's still in its hands to put away. Sleeps.
/datum/bot_brain/proc/beat_after_taking(obj/item/I)
	if(world.time - telemetry_last_pickup_time >= 2)
		return TRUE
	hand_beat()
	return !QDELETED(I) && (I in owner.held_items)

/// How long a beat is, in ds: 0.2-0.4 s for an apex bot, 0.3-0.6 s below. For a step that waits it out itself (wait_for).
/datum/bot_brain/proc/hand_beat_length()
	return is_apex() ? rand(2, 4) : rand(3, 6)

/// How many things are in its hands.
/datum/bot_brain/proc/held_item_count()
	. = 0
	for(var/obj/item/held in owner.held_items)
		.++

/// Gets I into the active hand, drawing it from the belt/backpack/pocket or picking it up, using a
/// free hand when there is one instead of stowing things unnecessarily. Returns TRUE on success.
/// paced: from code that can sleep (use_item_on()), a hand emptied to make room is an input of its own and the draw is the next, a beat later
/// (hand_beat()).
/datum/bot_brain/proc/ready_in_hand(obj/item/I, paced = FALSE)
	if(!I || QDELETED(I))
		return FALSE
	if(owner.get_active_held_item() == I)
		return TRUE
	if(owner.get_inactive_held_item() == I)
		owner.swap_hand()
		return owner.get_active_held_item() == I
	// Something the bot isn't carrying can only be taken up from within arm's reach. Without this a doctor
	// storing medicine it had left by the chem master "drew" each patch into its hand from three tiles away.
	var/atom/holder = I.loc
	while(holder && holder != owner && !isturf(holder))
		holder = holder.loc
	if(holder != owner && get_dist(owner, get_turf(I)) > 1)
		bot_log_verbose(src, "ready_in_hand: [I] isn't on me and is out of reach")
		return FALSE
	// On somebody else, worn or held: theirs, as for a pickup (on_another(), bot_items.dm). Taken from there it leaves their slot still
	// holding it. A scientist putting its breath mask back on after a meal took it off the face of the bartender beside it, who had picked
	// it up off the floor; the bartender's slot still held it, and its own next meal "took it off" from 60 tiles away (remote_pickup), the
	// scientist's slot holding it after that (Bot Shift night20 crew 40, Terry Mwangi, Quinn Larsen).
	if(on_another(I))
		bot_log_verbose(src, "ready_in_hand: [I] is on [I.loc], not mine to take")
		return FALSE
	// Something it's wearing comes off into the hand: put_in_hands() on a worn item leaves it in its slot as well, worn and held at once.
	// Picking up a space suit had the game put it straight on (stow_item()), and getting it ready to wear left it in both places.
	if(holder == owner && I.loc == owner && !(I in owner.held_items) && !owner.temporarilyRemoveItemFromInventory(I))
		return FALSE
	use_a_working_hand()
	var/held_before = paced ? held_item_count() : 0
	// Out of something held in one hand (a belt picked up off the floor, a box): that hand keeps hold of it, and the other's the one freed.
	// Freed the other way, a drake hunter set its belt down on the floor to jaunt out, with the jaunter still in it, and died by the drake
	// (Bot Shift route4, Pat Holloway, 2026-12-09).
	var/obj/item/held_holder
	for(var/obj/item/held in owner.held_items)
		if(held != I && (I in held.GetAllContents()))
			held_holder = held
			break
	if(held_holder && owner.get_active_held_item() == held_holder && other_hand_works())
		owner.swap_hand()
	if(owner.get_active_held_item() && !owner.get_inactive_held_item() && other_hand_works())
		owner.swap_hand() //the other hand is free - use it rather than putting something away
	// The tank it breathes from stays in hand, and the other hand's load is what goes (tidy_hands() keeps it too): in the bag, or on the
	// floor, the valve's cut off. A Shaft Miner with its belt and pockets full, its oxygen tank in one hand and a looted spear in the other,
	// put the tank away to draw its pickaxe for each rock on the way to a ruin, couldn't breathe, took it out and opened it again: 408
	// times in one trip (Bot Shift fin1205c run9, Remy Thackeray).
	else if(owner.internal && owner.get_active_held_item() == owner.internal && owner.get_inactive_held_item() && owner.get_inactive_held_item() != I && owner.get_inactive_held_item() != held_holder && other_hand_works())
		owner.swap_hand()
	if(owner.get_active_held_item())
		stow_item(owner.get_active_held_item())
	// Nowhere to put the other hand's load: that goes down for a moment, not the belt the thing's coming out of (free_hand_for() would
	// pick the belt, the other hand's)
	if(held_holder && owner.get_active_held_item() && owner.get_active_held_item() != held_holder && (held_holder in owner.held_items))
		// Not the tank it breathes from. A miner on Lavaland with its webbing in one hand set its oxygen tank down to draw the pickaxe out
		// of the webbing, and ran out of air on the emergency tank (Bot Shift n1213b run3, Lee Montague). The webbing goes down instead,
		// unless the jaunter's in it.
		if(breathing_from(owner.get_active_held_item()))
			var/obj/item/wormhole_jaunter/jaunter = locate() in held_holder.GetAllContents()
			if(jaunter && jaunter != I)
				return FALSE
			owner.swap_hand()
		set_down(owner.get_active_held_item(), TRUE)
	if(owner.get_active_held_item())
		free_hand_for(I) //last resort: the verified stow-or-set-down path
	// Something let go of this instant, here or by the caller (botany_ready() puts the other tools away first, which this didn't count: 57 of 140
	// instant_swaps in a gym run were at the tray, tools/bot_gym/tell_sources.py): the next thing taken is the next input, a beat later
	if(paced && (held_item_count() < held_before || world.time - telemetry_last_release_time < 2))
		hand_beat()
		holder = QDELETED(I) ? null : I.loc
		while(holder && holder != owner && !isturf(holder))
			holder = holder.loc
		if(QDELETED(I) || (holder != owner && get_dist(owner, get_turf(I)) > 1) || on_another(I))
			return FALSE //gone, out of reach by now, or somebody else has it
	// No hand that will take it (both still full, an arm that holds nothing): it stays where it is. put_in_hands() drops what it can't put in
	// a hand at the feet, and a drake hunter's medipen went from its bag to the floor that way, both hands full and badly hurt, the one heal it
	// had gone when it needed it (Bot Shift ground1 run2, Jean Kovac, 2026-12-09).
	var/free_hand = FALSE
	for(var/i in 1 to length(owner.held_items))
		if(owner.can_put_in_hand(I, i))
			free_hand = TRUE
			break
	if(!free_hand)
		bot_log_verbose(src, "ready_in_hand: no hand free to take [I] ([length(owner.get_empty_held_indexes()) ? "hands can't hold anything now (mobility [owner.mobility_flags])" : "holding [english_list(owner.held_items)]"])")
		return FALSE
	if(!owner.put_in_active_hand(I))
		if(!owner.put_in_hands(I))
			return FALSE
		if(owner.get_active_held_item() != I)
			owner.swap_hand()
	LAZYREMOVE(set_down_items, I) //taken up again: it's not something set down for a moment any more (bot_items.dm)
	return owner.get_active_held_item() == I

/datum/bot_brain
	/// After a tool it couldn't take in passing, when it next tries (grab_passing_tools(), bot_items.dm).
	var/next_passing_grab = 0

/// Its own card, held, goes back in the PDA it wears or carries that has none in it: where a player keeps it and where a door reads it
/// (the PDA's GetID()). The ID slot holds the PDA, so a card taken out of it (card_in_hand()) was put away into the bag, where no door
/// or route plan sees it: a Cargo Technician planned its routes "id=none, access=none" on 147 of 208 walks in a shift (bm5_ev1 run7, Avery
/// Solano) and went and fetched its own card off the floor. TRUE if it's in a PDA now.
/datum/bot_brain/proc/card_back_in_pda(obj/item/card/id/card)
	if(!card.registered_name || card.registered_name != owner.real_name)
		return FALSE //somebody else's (a transfer, a confiscation) isn't put in its own PDA
	var/list/pdas = list(owner.wear_id, owner.belt)
	for(var/obj/item/pda/other in owner)
		pdas += other
	for(var/obj/item/pda/P in pdas)
		if(!P.id && P.id_check(owner, card) && card.loc == P)
			bot_log(src, "put [card] back in [P]")
			return TRUE
	return FALSE

/// Whether it has a hand that works with nothing in it.
/datum/bot_brain/proc/hand_free_for_pickup()
	for(var/i in 1 to length(owner.held_items))
		if(!owner.held_items[i] && owner.has_hand_for_held_index(i))
			return TRUE
	return FALSE

/// Whether the hand that isn't active can hold anything: an arm that's been lost, or hurt past use, can't (has_hand_for_held_index()).
/datum/bot_brain/proc/other_hand_works()
	return owner.has_hand_for_held_index(owner.get_inactive_hand_index())

/// The active hand on one that works, if it's on one that doesn't. swap_hand() goes to a hand that isn't there as readily as one that
/// is, and a scientist who'd lost an arm to the experimentor's fireball, switched to it to eat, held a tank transfer valve in the
/// other for the last forty minutes of the shift: everything it went to pick up after that "wouldn't go in its hand" (22 times),
/// and every job that needed a part was given up. A player whose hand isn't there switches back. FALSE with no hand that works.
/datum/bot_brain/proc/use_a_working_hand()
	if(owner.has_active_hand())
		return TRUE
	for(var/i in 1 to length(owner.held_items))
		if(owner.has_hand_for_held_index(i))
			owner.swap_hand(i)
			return owner.has_active_hand()
	return FALSE

/// Its own card, held, with nowhere to wear it: no ID slot without a jumpsuit, and no PDA worn to put it in (card_back_in_pda()). Kept in
/// hand, where a door or a machine reads it (allowed(): the active hand or the ID slot; a door swaps hands for it,
/// swap_card_into_hand_for(), bot_doors.dm). In the bag it opens nothing: a gym engineer whose jumpsuit burnt away picked its ID back up,
/// the pickup put it in the bag, and the APC wouldn't unlock to it (night 2026-12-06). Its PDA with its card in counts too, since a door
/// reads the card through it.
/datum/bot_brain/proc/keeps_card_in_hand(obj/item/I)
	if(!I || !(I in owner.held_items) || owner.wear_id)
		return FALSE
	var/obj/item/card/id/card = I
	if(istype(I, /obj/item/pda))
		var/obj/item/pda/P = I
		card = P.id
	if(!istype(card))
		return FALSE
	return card.registered_name == owner.real_name && !owner.can_equip(I, ITEM_SLOT_ID, TRUE, TRUE)

/// Puts a held item away - an equipment slot, the belt, backpack or pocket storage - never on the
/// floor and never back into a hand. Returns TRUE if it left the hands.
/datum/bot_brain/proc/put_away(obj/item/I, allow_equip = TRUE)
	if(!I || QDELETED(owner) || !(I in owner.held_items))
		return FALSE
	if(istype(I, /obj/item/card/id) && card_back_in_pda(I))
		return TRUE
	if(allow_equip && bot_stows_by_wearing(I) && owner.equip_to_appropriate_slot(I)) //bot_items.dm
		return TRUE
	for(var/obj/item/storage/S in list(owner.get_item_by_slot(ITEM_SLOT_BELT), owner.get_item_by_slot(ITEM_SLOT_BACK), owner.get_item_by_slot(ITEM_SLOT_DEX_STORAGE)))
		if(S && SEND_SIGNAL(S, COMSIG_TRY_STORAGE_INSERT, I, owner))
			return TRUE
	for(var/obj/item/storage/S in owner.held_items) //e.g. wirecutters back into the toolbox in the other hand
		if(S != I && SEND_SIGNAL(S, COMSIG_TRY_STORAGE_INSERT, I, owner))
			return TRUE
	return FALSE

// ---------------------------------------------------------------------------------------------
// Hands between jobs
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// When it next sees to what's in its hands between jobs (tidy_hands()): a moment after a job ends or something's picked up.
	var/tidy_hands_at = 0
	/// What it had no room for and kept in hand anyway (a toolbox, a weapon): weakref -> when to try again, so it isn't tried every second.
	var/list/kept_in_hand
	/// What it had no room for and no use for, and left where it stood: weakref -> until when it isn't picked up again (is_useful_item()).
	var/list/let_go_of
	/// A Bot Gym bot leaves its hands alone between goals unless its scenario is about that.
	var/gym_tidies_hands = FALSE

/// Between jobs, what's in its hands goes back on the belt, in the bag or a pocket, a thing at a time, the way a player presses E or clicks
/// the bag once the job's done: they walk about with their hands empty. Nothing did this, and the Turing judge (tools/bot_gym/turing.py)
/// found the hands the biggest tell: something in a hand for 68-73% of a bot's time between jobs against 42-44% of the player's, and the
/// other hand full 58-65% of it against 30% (held_report.py, batch night1122b_after and two of the player's rounds). Screwdrivers,
/// handcuffs, gas masks, firesuits and a desk lamp went round on strolls for minutes, one for half an hour. What won't fit stays in hand
/// if it's worth keeping (a tool, a weapon, cuffs, a kit, a drink); clothing it isn't wearing and bulky odds and ends are left where it
/// stands. TRUE while it's putting something away.
/datum/bot_brain/proc/tidy_hands()
	if(world.time < tidy_hands_at || world.time < mid_click_until || state != BOT_STATE_WANDER || current_goal || goal_chain_pending)
		return FALSE
	if(!owner.get_active_held_item() && !owner.get_inactive_held_item())
		return FALSE
	if(owner.stat != CONSCIOUS || owner.incapacitated() || owner.handcuffed || gone_loud()) //wanted, it keeps a weapon to hand (stay_armed())
		return FALSE
	var/obj/item/I = next_to_tidy()
	if(!I)
		tidy_hands_at = world.time + 10 SECONDS
		return FALSE
	tidy_hands_at = world.time + hand_beat_length() + 5 //the next one after this one's beat
	INVOKE_ASYNC(src, PROC_REF(tidy_away), I) //it pauses like a person does: process() can't wait on it
	return TRUE

/// The next thing in its hands to see to between jobs, or null if everything there is meant to be held.
/datum/bot_brain/proc/next_to_tidy()
	for(var/obj/item/I in owner.held_items)
		if((I.item_flags & ABSTRACT) || HAS_TRAIT(I, TRAIT_NODROP)) //the other half of something two-handed, an arm blade
			continue
		if(istype(I, /obj/item/twohanded))
			var/obj/item/twohanded/T = I
			if(T.wielded)
				continue
		if(istype(I, /obj/item/flashlight))
			var/obj/item/flashlight/F = I
			// Lighting its way, in the dark (goals/solars.dm). Not in the light: a desk lamp is on from the start (flashlight.dm), and kept
			// for being lit, lamps were carried twice as long between jobs as before this (4.2% of the time, batch hands1128_after).
			if(F.on && in_the_dark())
				continue
		if(istype(I, /obj/item/clothing/head/mob_holder)) //a pet in its arms isn't put in the bag
			continue
		if(keeps_card_in_hand(I)) //its own card with no jumpsuit to wear it on: in hand, where doors read it
			continue
		// The big tank it's breathing from, carried because only a suit's storage takes one: in the bag the valve shuts. A miner put one
		// away, set it down and took it up again five times in a minute (tank_disp2, Devon Whitfield).
		if(I == owner.internal || (istype(I, /obj/item/tank/internals) && I.w_class > WEIGHT_CLASS_SMALL && on_lavaland()))
			continue //and on Lavaland it stays in hand between breaths: tidied away at every door, it was taken out again 828 times in 12 shifts
		if(armed_for_trouble() && worth_going_back_for(I))
			continue //what a tider took up for its spree isn't put away before the spree
		var/datum/weakref/ref = WEAKREF(I)
		if(LAZYACCESS(kept_in_hand, ref) > world.time)
			continue
		return I
	return null

/// How long a spree stays "due" for tidy_hands() (armed_for_trouble()) once its rest is over: a few duty looks, not the rest of the shift when it isn't allowed out.
#define BOT_MISCHIEF_DUE_FOR (1 MINUTES)

/// A greytider whose next spree is due (it has rested, and it's looking for something to swing, or has just found it): arms in hand are the point of
/// the next job, whatever its job's own kit is. The toolbox it took up for the spree was put in the bag or left on a table in the two or three
/// seconds before the spree's goal was assigned (arm_up, goals/greytide.dm).
/datum/bot_brain/proc/armed_for_trouble()
	return greytider && world.time >= next_mischief_time && world.time < next_mischief_time + BOT_MISCHIEF_DUE_FOR

/// What a person with no room for it leaves where they stand rather than carry about: clothing they aren't wearing, a desk lamp, other
/// bulky odds and ends. Not a tool, a weapon, cuffs, a kit, a bag, anything with something in it, or what a job's about.
/datum/bot_brain/proc/leaves_behind(obj/item/I)
	// A desk lamp hits like a weapon (force 10: worth_going_back_for()), and bots take one up to arm themselves (acquire_item_type), but
	// nobody carries a lamp about once the trouble's over.
	if(istype(I, /obj/item/flashlight/lamp))
		return TRUE
	// A toolbox or a toolbelt there's no room for goes the same way, unless its job works out of one (Engineering, Robotics). Taken up
	// for a tool in it or to swing at somebody, it went round in a hand from one job to the next, the bag being full: toolboxes for 5.7%
	// of the time between jobs (batch bm3_setG, 2026-11-28: emergency 2.7%, mechanical 2.2%, electrical 0.8%), a Captain with one for a
	// quarter of the shift, and empty hands are the Turing judge's strongest tell after the walking. Its tools are where it left them
	// (bot_knowledge.dm), for the next job that wants one.
	if((istype(I, /obj/item/storage/toolbox) || istype(I, /obj/item/storage/belt/utility)) && !works_out_of_a_toolbox())
		return TRUE
	// A bowl goes down on a table, leftovers and all. Picked up off the cafeteria floor with no room in the bag, bowls went round in a hand for
	// the rest of the shift, a CMO's for a quarter of it (Bot Shift night8).
	if(istype(I, /obj/item/reagent_containers/glass/bowl))
		return TRUE
	// A backpack water tank is worn or it's no use, and the back has the bag on it. The atmospherics lockers' firefighter tank went round in
	// a hand from the first minute to the last (Bot Shift night_base: seven technicians, the thing held second longest in the batch).
	if(istype(I, /obj/item/watertank))
		return TRUE
	// The RPED fits no bag. Between rounds it lies in the department, where the next one of its people to want it finds it (find_rped()).
	// Kept for being a storage item, it was the thing held longest of all in the same batch, by ten bots for most of a shift each.
	if(istype(I, /obj/item/storage/part_replacer))
		return !length(upgrade_round) && I.w_class > WEIGHT_CLASS_NORMAL && (is_science_job() ? in_science(owner) : is_my_department(get_area(owner)))
	if(worth_going_back_for(I) || bot_keeps_in_hand(I) || traitor_keeps_hold_of(I) || istype(I, /obj/item/storage) || I.reagents?.total_volume)
		return FALSE
	// Nor what came out of a necropolis chest. A miner set the champion's hardsuit it had just taken out of one down on the floor, the bag being
	// full, a few seconds before it would have put it on (Bot Shift night7 run1, Ray Dubois).
	if(bot_chest_loot(I))
		return FALSE
	return istype(I, /obj/item/clothing) || I.w_class >= WEIGHT_CLASS_BULKY

/// Whether its job works out of a toolbox, and keeps one about: Engineering, Robotics.
/datum/bot_brain/proc/works_out_of_a_toolbox()
	return ("engineering" in my_departments()) || work_role() == "Roboticist"

/// Puts one thing away between jobs: an input of its own (a key, a click on the bag), a beat after the last.
/datum/bot_brain/proc/tidy_away(obj/item/I)
	hand_beat()
	if(QDELETED(owner) || QDELETED(I) || !(I in owner.held_items) || state != BOT_STATE_WANDER || current_goal || owner.incapacitated())
		return
	if(istype(I, /obj/item/weldingtool))
		var/obj/item/weldingtool/W = I
		if(W.isOn() && toggle_in_hand(W)) //off before it goes on the belt
			hand_beat()
			if(QDELETED(owner) || QDELETED(I) || !(I in owner.held_items))
				return
	// Clothing goes in the bag, not on: a firesuit picked up in passing isn't something to dress in for a stroll. A desk lamp goes
	// down, not on the belt, where it fits as a flashlight does (slot_flags) and nobody would clip one.
	if(!istype(I, /obj/item/flashlight/lamp) && put_away(I, allow_equip = !istype(I, /obj/item/clothing)))
		bot_log(src, "put [I] away")
		bot_tally("put away between jobs")
		return
	if(!leaves_behind(I))
		LAZYSET(kept_in_hand, WEAKREF(I), world.time + 2 MINUTES) //no room: it carries it, and looks again in a while
		return
	// On a table beside it if there's one, as a person puts a thing down, not the floor
	var/obj/structure/table/beside = locate() in orange(1, owner)
	if(beside && owner.Adjacent(beside))
		use_tool_on(I, beside) //table/attackby(): put down on it
		if(QDELETED(owner) || QDELETED(I))
			return
	bot_log(src, "no room for [I] - leaving it [isturf(I.loc) && I.loc != get_turf(owner) ? "on the table" : "here"]")
	bot_tally("left behind between jobs")
	if(I in owner.held_items)
		owner.dropItemToGround(I)
	LAZYSET(let_go_of, WEAKREF(I), world.time + 30 MINUTES)

/// Whether it left I behind between jobs not long ago (tidy_away()): a stroll doesn't pick it straight back up.
/datum/bot_brain/proc/let_go_recently(obj/item/I)
	if(!let_go_of)
		return FALSE
	var/until = let_go_of[WEAKREF(I)]
	return until && until > world.time

/// A player's help-intent click on `target` with `tool` in hand - crowbar or jaws of life on a door
/// (door/attackby() -> try_to_crowbar()), a tank on a canister, and so on.
/datum/bot_brain/proc/use_tool_on(obj/item/tool, atom/target)
	var/old_intent = owner.a_intent
	owner.a_intent = INTENT_HELP
	. = use_item_on(tool, target)
	if(!QDELETED(owner)) //gibbed while it was at it: the pauses in use_item_on() let the body go, and its brain let go of it ("Cannot modify null.a_intent", gen1116)
		owner.a_intent = old_intent

/// Turns an item in hand on or off (welder, baton, extinguisher safety) the way a player does:
/// in the active hand, then use it in hand.
/datum/bot_brain/proc/toggle_in_hand(obj/item/I)
	// No lighting a welder where the air would catch. An engineer stripping a door's shielding in a plasma leak set the room alight and
	// burned to death in it (Bot Shift night10b run5, Avery Solano).
	if(istype(I, /obj/item/weldingtool))
		var/obj/item/weldingtool/W = I
		if(!W.isOn() && bot_flame_would_catch(get_turf(owner)))
			bot_log(src, "there's plasma in the air here: not lighting [W]")
			return FALSE
	// paced: it sleeps for the click anyway, so a hand emptied for it and the draw are a beat apart (a crowbar put away and the welder
	// drawn in one instant at a shielded airlock: 16 instant_swaps in a 12-shift batch, bm8a)
	if(!ready_in_hand(I, TRUE))
		return FALSE
	human_pause(I)
	if(!ready_in_hand(I, TRUE)) //the pause sleeps, and a fight doesn't wait: an officer's baton could be back on the belt by now
		return FALSE
	telemetry_shortcut("attack_self", I, null)
	I.attack_self(owner)
	return TRUE

// ---------------------------------------------------------------------------------------------
// Walking and idling
// ---------------------------------------------------------------------------------------------

/// Quick 0.2s re-tries after a step fails (a door finishing its animation) before the 1s stuck logic.
#define BOT_QUICK_STEP_RETRIES 5

/datum/bot_brain
	var/quick_step_retries = 0
	var/next_fidget_time = 0
	/// When it next looks round at somebody or turns about while stood waiting (idle_fidget()).
	var/next_look_round_time = 0

/// How long to linger after arriving somewhere while wandering. People hang around where there's
/// someone to talk to or somewhere to sit; they don't stand frozen on an empty tile for 20 seconds
/// (telemetry recorded a 17s freeze in the middle of Engineering). Bots stood or sat still (8 s or more) 39% of the time against the
/// logged player's 29% (Bot Shift batch bm5_after_2, the review's open item), most of the standing at these stops: by somebody now 6-18 s
/// (was 8-25), by a chair 5-15 s (was 6-18).
/datum/bot_brain/proc/wander_dwell_time()
	for(var/mob/living/carbon/human/H in view(4, owner))
		if(H != owner && H.stat == CONSCIOUS)
			return rand(60, 180)
	if(locate(/obj/structure/chair) in range(2, owner))
		return rand(50, 150)
	if(locate(/obj/structure/table) in range(1, owner))
		return rand(40, 120)
	return rand(10, 40)

/// Small signs of life while waiting: look at whoever's nearby or at the door, and never loiter
/// in a doorway.
/datum/bot_brain/proc/idle_fidget()
	if(world.time < next_fidget_time || owner.incapacitated() || owner.buckled)
		return
	next_fidget_time = world.time + rand(15, 50)
	if(swat_passing_mice())
		return
	var/turf/here = get_turf(owner)
	// Not from inside a mech parked in a doorway. The step took a miner out of its Ripley into the closet past it, with the Ripley left
	// in the closet's doorway, and it choked in there (Bot Shift orebox2 run11, Remy Thackeray).
	if(here && !in_mech() && (locate(/obj/machinery/door) in here))
		var/datum/weather/rad_storm/storm = bot_rad_storm(here.z) //goals/rad_storm.dm
		for(var/turf/open/T in get_adjacent_open_turfs(here))
			// In a radiation storm, not out of the doorway into it, nor on to whoever's sheltering just inside: that swaps them into the
			// doorway, and they step off it next. Put on a maintenance door's tile by the next one in, an officer stepped off it on the
			// hallway side and ran back in for shelter, twenty times in one storm (bugs1112base run1). The doorway itself is mostly cover.
			if(storm && (!is_type_in_list(T.loc, storm.protected_areas) || (locate(/mob/living/carbon/human) in T)))
				continue
			// Not off the edge of the golem ship's airlock into the lava. A miner wandering through it stepped out on to the lava and burnt to
			// death (Bot Shift batch real_b110_colossus run3, Jean Kovac).
			if(bot_turf_is_deadly(T) || bot_steps_into_hazard(here, T, owner))
				continue
			if(!T.density && !(locate(/obj/machinery/door) in T) && !is_blocked_turf(T, TRUE))
				step_to(owner, T)
				return
	// A look round every few seconds, not every one or two: a player stood waiting turns to something when it moves or speaks. The
	// Turing judge had bots turning on the spot in 10% of their still seconds against the player's 4% (turing.py slice, 2026-11-28).
	if(world.time < next_look_round_time)
		return
	next_look_round_time = world.time + rand(40, 120)
	var/list/interesting = list()
	for(var/mob/living/carbon/human/H in view(5, owner))
		if(H != owner && H.stat == CONSCIOUS)
			interesting += H
	if(!length(interesting))
		for(var/obj/machinery/door/D in view(4, owner))
			interesting += D
	if(length(interesting) && prob(70))
		owner.face_atom(pick(interesting))
	else if(prob(15))
		owner.setDir(pick(GLOB.cardinals))

// ---------------------------------------------------------------------------------------------
// Walking like a person
// ---------------------------------------------------------------------------------------------
// A person walking somewhere stops for a moment now and then (a look round, at the PDA, at who's about) and runs a step past a corner
// before turning back into it; a bot ran its route tile after tile at full speed. The Turing judge found it in the windows where both
// were mostly on the move (turing.py slice --calm --where "move_frac > 0.6", 2026-11-28): moving stretches of 5.75 s for the player
// against 9 s for bots, 6 brief stops a minute against 4, and the way reversed from one second to the next 20% of the time against 9%.

/// Out of a hundred: how often a turn after a straight run is taken a step late (corner_overshoot()).
#define BOT_OVERSHOOT_CHANCE 15

/datum/bot_brain
	/// Steps to go on a walk before it next stops for a moment (walk_pause()).
	var/steps_to_pause = 0
	/// The way its last step went, and how many in a row went that way (corner_overshoot()).
	var/last_step_dir = 0
	var/straight_steps = 0
	/// Its own BOT_OVERSHOOT_CHANCE, for a gym scenario to set.
	var/overshoot_chance = BOT_OVERSHOOT_CHANCE
	/// A Bot Gym bot walks straight through unless its scenario is about this.
	var/gym_walks_like_people = FALSE

/// Walked to in a hurry: no stops to look round on the way, and no step past a corner.
GLOBAL_LIST_INIT(bot_hurried_goals, typecacheof(list(
	/datum/bot_goal/run_from,
	/datum/bot_goal/respond_to_call,
	/datum/bot_goal/answer_call,
	/datum/bot_goal/treat_patient,
	/datum/bot_goal/escort_to_sleeper,
	/datum/bot_goal/fight_fire,
	/datum/bot_goal/evacuate,
	/datum/bot_goal/shelter_from_storm,
	/datum/bot_goal/seek_air,
	/datum/bot_goal/seek_medbay_healing,
	/datum/bot_goal/search_for,
	/datum/bot_goal/hunt,
	/datum/bot_goal/traitor_kill,
	/datum/bot_goal/hide_in_locker,
)))

/// Out for a stroll or on an everyday errand with nothing to hurry for: where walk_pause() and corner_overshoot() apply. Not running from
/// anybody or to anybody, not in bad air or a fight, not hauling, walking carefully, floating or wanted.
/datum/bot_brain/proc/walking_at_ease()
	if(gym_run && !gym_walks_like_people)
		return FALSE
	if((state != BOT_STATE_WANDER && state != BOT_STATE_GOAL) || (pursuing_kind != "wander" && pursuing_kind != "goal"))
		return FALSE
	if((urgency_override >= 0 ? urgency_override : urgency_known) != BOT_URGENCY_CALM || attacker || gone_loud())
		return FALSE
	if(owner.pulling || owner.pulledby || owner.buckled || owner.m_intent == MOVE_INTENT_WALK || !owner.has_gravity())
		return FALSE
	if(current_goal && (current_goal.never_rests || current_goal.braves_bad_air || current_goal.holds_for_calls || is_type_in_typecache(current_goal, GLOB.bot_hurried_goals)))
		return FALSE
	return TRUE

/// Deciseconds more before the next step (do_step_next_node(), bot_movement.dm): every 40-120 steps of a walk at its ease, a moment stood
/// still (1-2 s), looking at whoever's about. Not in a doorway or right in front of a door: a step more and it's through.
/datum/bot_brain/proc/walk_pause(turf/next_node)
	if(steps_to_pause <= 0)
		steps_to_pause = rand(40, 120)
		return 0
	if(--steps_to_pause > 0)
		return 0
	steps_to_pause = rand(40, 120)
	if(!walking_at_ease())
		return 0
	var/turf/here = get_turf(owner)
	if(!here || (locate(/obj/machinery/door) in here) || (next_node && (locate(/obj/machinery/door) in next_node)))
		steps_to_pause = rand(2, 4)
		return 0
	var/list/people = list()
	for(var/mob/living/carbon/human/H in view(5, owner))
		if(H != owner && H.stat == CONSCIOUS)
			people += H
	if(length(people) && prob(60))
		owner.face_atom(pick(people))
	bot_tally("stopped a moment on a walk")
	. = rand(10, 20)
	bot_log_verbose(src, "stopping a moment on the way ([. / 10] s)")

/// Routes are planned in straight steps, and bots walked every corner square. Over a Bot Shift they took 11 diagonal steps in 131,048
/// (night7 run9), and the logged player went diagonally on 16% of its steps by holding two keys. Where the route turns on open floor in
/// the room it's in, now and then it takes the turn as one step across the corner. Returns the tile after next, or null.
#define BOT_CORNER_CUT_CHANCE 60
/datum/bot_brain/proc/corner_cut(turf/next_node)
	if(length(current_path) < 2 || current_path[1] != next_node || owner.pulling || owner.buckled || state == BOT_STATE_ARREST || !owner.has_gravity())
		return null
	var/turf/here = get_turf(owner)
	var/turf/across = current_path[2]
	if(!here || !istype(across) || across.z != here.z || get_dist(here, across) != 1)
		return null
	var/turn_dir = get_dir(here, across)
	var/straight_dir = get_dir(here, next_node)
	if(!(turn_dir in GLOB.diagonals) || !(straight_dir in GLOB.cardinals) || !prob(BOT_CORNER_CUT_CHANCE))
		return null
	var/area/room = here.loc
	var/turf/other = get_step(here, turn_dir & ~straight_dir)
	if(locate(/obj/machinery/door) in here)
		return null
	for(var/turf/T in list(next_node, other, across))
		if(!isopenturf(T) || isspaceturf(T) || T.loc != room || is_blocked_turf(T, TRUE) || bot_turf_is_deadly(T) || GLOB.bot_hazard_turfs[T] || slip_on(T))
			return null
		if((locate(/mob/living) in T) || (locate(/obj/machinery/door) in T) || bot_tentacle_at(T))
			return null
	// Both tiles round the corner have to be open. Move() may go by either one (atom/movable/Move()).
	for(var/turf/corner in list(next_node, other))
		if(here.LinkBlockedWithAccess(corner, owner, null) || corner.LinkBlockedWithAccess(across, owner, null))
			return null
	return across

/// Now and then, on a walk at its ease, a turn after four or more steps the same way is taken a step late: on past the corner, then back
/// to it and round. Routes cut corners (a diagonal step), so there the corner is the tile the route cuts past, and the step past is beyond
/// it. The tiles to walk before the route goes on, or null. Only open floor in the same room with nobody on it, and not at a door, where
/// a person slows for it anyway.
/datum/bot_brain/proc/corner_overshoot(turf/next_node)
	if(straight_steps < 4 || !(last_step_dir in GLOB.cardinals) || !next_node || length(current_path) < 2 || current_path[1] != next_node)
		return null
	var/turf/here = get_turf(owner)
	if(!here || next_node.z != here.z)
		return null
	var/turn_dir = get_dir(here, next_node)
	var/turf/corner
	if(turn_dir == turn(last_step_dir, 90) || turn_dir == turn(last_step_dir, -90))
		corner = here //a square turn, here
	else if(turn_dir == turn(last_step_dir, 45) || turn_dir == turn(last_step_dir, -45))
		corner = get_step(here, last_step_dir) //a cut corner: round from the tile it cuts past
	else
		return null
	if(!prob(overshoot_chance) || !walking_at_ease())
		return null
	var/turf/past = get_step(corner, last_step_dir)
	for(var/turf/T in list(corner, past))
		if(T == here)
			continue
		if(!istype(T, /turf/open) || get_area(T) != get_area(here) || !is_wanderable_turf(T) || is_blocked_turf(T, TRUE) || (locate(/mob/living) in T) || (locate(/obj/machinery/door) in T))
			return null
	if((locate(/obj/machinery/door) in here) || (locate(/obj/machinery/door) in next_node))
		return null
	if((corner != here && here.LinkBlockedWithAccess(corner, owner, null)) || corner.LinkBlockedWithAccess(past, owner, null))
		return null
	if(corner == here)
		return list(past, here)
	// From the corner, the route's next tile is a straight step round
	if(get_dist(corner, next_node) != 1 || !(get_dir(corner, next_node) in GLOB.cardinals) || corner.LinkBlockedWithAccess(next_node, owner, null))
		return null
	return list(corner, past, corner)

// Turning back on a stroll. Walking, the player turned back from one second to the next 9.5 times a minute against the bots' 3.4
// (turing.py gait, 2026-12-09: the judge's 35 player rounds, Bot Shift fc081208): a stop run a tile past and stepped back to (+3 tiles,
// then -1 and stood), and a change of mind partway (on 4 tiles, back 3 or more). A step past a corner and back (corner_overshoot())
// is over inside a second at a bot's pace and never showed. Only on a stroll handle_wander() picked for its own sake (free_stroll_spot):
// a walk to a chair, a snack machine or a cell has a reason to end where it does, and an errand loses nothing.
// Errands run past their stop too now, less often than strolls. Players do it walking up to a console or a person (the user,
// 2026-12-10). They never change their mind partway.

/// Out of a hundred: how often a stroll's last straight step runs a tile past where it meant to stop (arrival_overshoot()).
#define BOT_ARRIVAL_OVERSHOOT_CHANCE 40
/// Out of a hundred, once a stroll: how often it turns round partway and walks back the way it came (change_of_mind()).
#define BOT_CHANGE_OF_MIND_CHANCE 12
/// How often, out of a hundred, an errand's walk runs a tile past the spot it was making for (arrival_overshoot()).
#define BOT_ERRAND_OVERSHOOT_CHANCE 20

/datum/bot_brain
	/// Its own BOT_ARRIVAL_OVERSHOOT_CHANCE and BOT_CHANGE_OF_MIND_CHANCE, for a gym scenario to set.
	var/arrival_overshoot_chance = BOT_ARRIVAL_OVERSHOOT_CHANCE
	var/change_of_mind_chance = BOT_CHANGE_OF_MIND_CHANCE
	var/errand_overshoot_chance = BOT_ERRAND_OVERSHOOT_CHANCE
	/// Where the stroll under way is to, when handle_wander() picked it for nothing but the walk.
	var/turf/free_stroll_spot
	/// The stroll it has rolled for a change of mind already: once a stroll.
	var/turf/mind_rolled_for
	/// Steps into the stroll it's counting (stroll_counted_for), and the step a change of mind is rolled at.
	var/turf/stroll_counted_for
	var/stroll_steps_seen = 0
	var/mind_after = 0
	/// The tiles it last stepped off, oldest first, a few of them (change_of_mind()).
	var/list/recent_tiles
	/// The tile it has run on to past a stroll's end: it stands there a beat before stepping back.
	var/turf/overshot_to

/// A plain stroll (free_stroll_spot), walked at its ease.
/datum/bot_brain/proc/on_free_stroll()
	return free_stroll_spot && pursuing_kind == "wander" && pursue_target == free_stroll_spot && walking_at_ease()

/// A walk for a goal with nothing to hurry for. A console, a person, something to pick up.
/datum/bot_brain/proc/on_errand_at_ease()
	return pursuing_kind == "goal" && walking_at_ease()

/// A clear tile to step on to and off again on a stroll: open floor it may stroll on, nobody and no door on it, nothing coming down on it.
/datum/bot_brain/proc/clear_to_step_on(turf/T, area/A)
	if(!istype(T, /turf/open) || (A && get_area(T) != A) || !is_wanderable_turf(T) || is_blocked_turf(T, TRUE) || GLOB.bot_hazard_turfs[T])
		return FALSE
	return !(locate(/mob/living) in T) && !(locate(/obj/machinery/door) in T)

/// Now and then a tile past the end of a stroll or an errand and back, when the last two steps or more went straight the same way. The
/// tiles to walk after the walk's end, or null.
/datum/bot_brain/proc/arrival_overshoot(turf/next_node)
	if(length(current_path) != 1 || current_path[1] != next_node || straight_steps < 2 || !(last_step_dir in GLOB.cardinals))
		return null
	var/turf/here = get_turf(owner)
	if(!here || next_node.z != here.z || get_dir(here, next_node) != last_step_dir)
		return null
	var/chance = on_free_stroll() ? arrival_overshoot_chance : (on_errand_at_ease() ? errand_overshoot_chance : 0)
	if(!prob(chance))
		return null
	var/turf/past = get_step(next_node, last_step_dir)
	if(!clear_to_step_on(past, get_area(next_node)) || (locate(/obj/machinery/door) in next_node) || next_node.LinkBlockedWithAccess(past, owner, null))
		return null
	return list(past, next_node)

/// Once a stroll, three steps or more into a straight run with a way still to go: now and then it turns round and walks back the way it
/// came, 3-6 tiles, and the stroll ends there. The tiles back, or null.
/datum/bot_brain/proc/change_of_mind(turf/next_node)
	if(!free_stroll_spot || pursue_target != free_stroll_spot || mind_rolled_for == free_stroll_spot)
		return null
	// Partway, not as it sets off: the first gym run turned round at the third step every time
	if(stroll_counted_for != free_stroll_spot)
		stroll_counted_for = free_stroll_spot
		stroll_steps_seen = 0
		mind_after = rand(3, 12)
	if(++stroll_steps_seen < mind_after || straight_steps < 3 || length(recent_tiles) < 3 || length(current_path) < 4)
		return null
	mind_rolled_for = free_stroll_spot
	if(!prob(change_of_mind_chance) || !on_free_stroll())
		return null
	var/turf/here = get_turf(owner)
	var/list/back = list()
	var/want = rand(3, min(6, length(recent_tiles)))
	var/turf/from = here
	for(var/i in length(recent_tiles) to 1 step -1)
		var/turf/T = recent_tiles[i]
		if(length(back) >= want || T.z != here.z || get_dist(from, T) != 1 || !clear_to_step_on(T) || from.LinkBlockedWithAccess(T, owner, null))
			break
		back += T
		from = T
	return length(back) >= 3 ? back : null

/// Taking something off to put something else on: the old item goes into the bag (through a free
/// hand, like a player), and only onto the floor if there's truly nowhere to put it. Telemetry
/// caught bots dropping their shoes and hard hat on the floor when suiting up.
/datum/bot_brain/proc/swap_out_worn(obj/item/current, obj/item/replacement)
	if(!current || current == replacement)
		return
	// The slot holds something somebody else has on now (taken off this body by a path that never emptied the slot): the slot's emptied
	// and it stays where it is, not pulled off them from across the station (ready_in_hand()'s on_another() story)
	if(on_another(current))
		bot_log_verbose(src, "swap_out_worn: my slot still held [current], which [current.loc] has: left with them")
		owner.temporarilyRemoveItemFromInventory(current, TRUE)
		return
	if(!owner.temporarilyRemoveItemFromInventory(current))
		return
	if(owner.put_in_hands(current) && put_away(current, allow_equip = FALSE)) //into the bag - not straight back onto the body
		return
	if(current in owner.held_items)
		owner.dropItemToGround(current)
	else
		current.forceMove(owner.drop_location())

// ---------------------------------------------------------------------------------------------
// Pests
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	var/next_mouse_swat_time = 0

/// Squash a mouse within reach, the way crew do in passing - mice chew through power cables
/// (goals/repair_cables.dm). A harm-intent click with whatever is in hand, or a punch.
/datum/bot_brain/proc/swat_passing_mice()
	if(world.time < next_mouse_swat_time || state == BOT_STATE_COMBAT)
		return FALSE
	for(var/mob/living/simple_animal/mouse/M in range(1, owner))
		if(M.stat == DEAD || istype(M, /mob/living/simple_animal/mouse/brown/Tom) || !isturf(M.loc))
			continue
		// Asked once there's a mouse in reach: it was asked first, on every step every bot takes, a dozen proc calls to hear "no".
		if(owner.incapacitated())
			return FALSE
		next_mouse_swat_time = world.time + CLICK_CD_MELEE
		human_pause(M)
		if(QDELETED(owner) || QDELETED(M) || M.stat == DEAD || !owner.Adjacent(M)) //the pause sleeps: the body can go in it
			return FALSE
		owner.face_atom(M)
		var/old_intent = owner.a_intent
		owner.a_intent = INTENT_HARM
		var/obj/item/W = owner.get_active_held_item()
		var/swings = 0
		// Keep at it for a few clicks like a person would - a punch can miss or not quite kill it.
		while(swings < 4 && !QDELETED(M) && M.stat != DEAD && owner.Adjacent(M) && !owner.incapacitated())
			if(swings)
				human_pause(M)
			owner.face_atom(M)
			if(W && W.force > 0 && !(W.item_flags & NOBLUDGEON))
				W.melee_attack_chain(owner, M)
			else
				owner.UnarmedAttack(M, TRUE)
			swings++
		if(QDELETED(owner))
			return FALSE //gibbed mid-swat
		owner.a_intent = old_intent
		owner.changeNext_move(CLICK_CD_MELEE)
		telemetry_event("swat_mouse", list("with" = W ? "[W]" : "hands", "swings" = swings, "killed" = M.stat == DEAD))
		if(M.stat == DEAD)
			bot_log(src, "squashed [M]")
		return TRUE
	return FALSE

#undef BOT_MISCHIEF_DUE_FOR
