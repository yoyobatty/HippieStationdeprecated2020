/// A weapon with at least this much force can smash a door or a table (a fire axe is 24 wielded).
#define BOT_STRONG_FORCE 20
/// What it takes a fire axe to hit for when asking whether smashing a door beats hacking it, with the axe not yet in hand.
#define BOT_FIREAXE_FORCE 24
/// A welder with less fuel than this isn't trusted with the job a shielded airlock takes.
#define BOT_STRIP_FUEL 12
/// A door's button just pressed (door_button_pressed_at) is left to take effect, in deciseconds: a second press shuts it again. The blast door's
/// takes longest to move.
#define BOT_SHUTTER_BUTTON_WAIT 30
#define BOT_EXIT_BUTTON_WAIT 20
/// How long an airlock found open on to vacuum is kept clear of in routes (vacuum_doors).
#define BOT_VACUUM_DOOR_REST (2 MINUTES)
/// How long an electrified door that bit it is left alone, for the rest of the shift near enough.
#define BOT_LIVE_DOOR_LEAVE (30 MINUTES)
/// A shut door it is allowed to open that stays shut this long was somebody else's to work, not a refusal.
#define BOT_BUSY_DOOR_PATIENCE (10 SECONDS)
/// Deciseconds it waits out a climb's stun for its grip (MOBILITY_PICKUP) to come back before the tools are picked up.
#define BOT_CLIMB_GRIP_WAIT 30
/// Failures at one obstacle before the walk gives it up (handle_blocker_failure()), and how long it's then kept out of the routes.
#define BOT_BLOCKER_TRIES 3
#define BOT_BLOCKER_REST_MIN (3 MINUTES)
#define BOT_BLOCKER_REST_MAX (6 MINUTES)
/// A person in the way moves on: kept out of the routes only this long.
#define BOT_PERSON_BLOCK_REST (10 SECONDS)
/// Fetches for one goal before it is given up (suspend_goal_for()): a set of tools legitimately takes six.
#define BOT_SUSPEND_LIMIT 15
/// How long after a failed trip for welding fuel, and for a fire axe, it won't set off for either again.
#define BOT_FUEL_RETRY (3 MINUTES)
#define BOT_FIREAXE_RETRY (5 MINUTES)
/// After a tool it couldn't take in passing, how long before it tries to take another.
#define BOT_PASSING_GRAB_REST (15 SECONDS)
/// What it set down for a moment is gone back for within this many tiles, and from this far in sight.
#define BOT_SET_DOWN_RANGE 8
#define BOT_SET_DOWN_SIGHT 5
/// What it couldn't get back to is left lying, and not picked up on a stroll, this long.
#define BOT_LET_GO_REST (10 MINUTES)
/// A thing a stroll set off for and found no way to (a locker behind a window, an item in a room it has no way into) isn't set off for again this long.
#define BOT_STROLL_PICK_REST (3 MINUTES)
/// The same for a locker, which stays where it is. The Warden went back every three minutes to a crate wedged behind MetaStation's portable
/// flashers in Brig Control, five times in a shift (Bot Shift night4 run8).
#define BOT_STROLL_LOCKER_REST (15 MINUTES)
/// Both hands full and nowhere to put either at a stroll's pick-up: nothing more is looked for to pick up this long, while they stay full.
#define BOT_HANDS_FULL_REST (2 MINUTES)
/// A doctor shut out of Security asks on the radio no oftener than this.
#define BOT_KNOCK_REST (30 SECONDS)

// What a bot does with its hands and with what's in its way: clicks, carrying, tools, and getting past doors and the like.
//
// The player pathway: a person reaches for a thing (a click, after a beat), takes it up in a free hand, puts it away on the belt or in the
// bag when the hands are wanted, and at a door that won't open tries the card, the button, the crowbar, the wires (screwdriver and
// multitool), and only then a weapon, if the trouble's real. Pace and hand rules are bot_human.dm's (human_pause(), hand_beat(), ready_in_hand()).
//
// In the order of the file:
//  - clicking and carrying: use_atom(), stow_item(), make_room_for_item(), set_down() and go_back_for_set_down(), is_useful_item() and the
//    stroll's pick-ups (find_item_goal(), try_pickup_target()), use_item_on(), free_hand_for(), lockers (try_open_locker(), shut_my_lockers());
//  - clear_one_blocker(): the one thing in the way of the walk, whatever it is. Doors first (the exit button, the access button, the card
//    in the other hand, an emag, unwelding, then prying, hacking, smashing for the walks that may force things: pursuit_is_lawful()
//    (bot_movement.dm) says which), then crates (foundation/clear_way.dm), tables (climbed), windows and the rest (bot_breach.dm);
//  - the door tools: try_pry_door(), try_safety_release(), medical_kept_out_of() (Medical asks Security to open up, never hacks it),
//    try_hack_door(), strip_airlock_security(), try_smash_door(), equip_insulated_gloves(), equip_welding_eye_protection();
//  - tools: find_carried_tool(), find_or_transform_tool(), can_eventually_provide_tool(), grab_passing_tools(), find_tool_goal() and
//    seek_tool_for_obstacle() (suspend the goal, fetch the tool, resume it: suspend_goal_for());
//  - close_airlock_behind(): a person lets a door shut behind them, some of the time;
//  - try_clear_obstruction(): what step_next_node() (bot_movement.dm) calls before every step. handle_blocker_failure() counts a thing
//    that won't be got past, and past the third try puts it in failed_blockers so the next route keeps clear of it; real_move_blocker()
//    asks the game's own movement code what is in the way, so this can't disagree with what a step would do.
// Called from: bot_movement.dm (every step), the goals' steps (use_item_on(), try_pickup_target()), process() in bot_brain.dm (the hand upkeep).

// /obj/item/clothing/gloves/color/yellow specifically (not its fyellow "budget" sibling
// - that one's siemens_coefficient is randomized at Initialize() and often isn't
// actually 0, so it can't be trusted to reliably stop a shock) - see
// equip_insulated_gloves() (below) for why these need to be in the same "go get this"
// machinery as the real hand tools, even though they're not a tool themselves.
#define BOT_TOOL_ITEM_ROOTS list(\
	/obj/item/crowbar,\
	/obj/item/screwdriver,\
	/obj/item/wrench,\
	/obj/item/wirecutters,\
	/obj/item/weldingtool,\
	/obj/item/multitool,\
	/obj/item/clothing/gloves/color/yellow,\
)
GLOBAL_LIST_INIT(bot_tool_items, typecacheof(BOT_TOOL_ITEM_ROOTS))
/// The root types of bot_tool_items, for bot_instances_of() searches (see bot_registry.dm).
GLOBAL_LIST_INIT(bot_tool_item_roots, BOT_TOOL_ITEM_ROOTS)

GLOBAL_LIST_INIT(bot_useful_items, typecacheof(list(
	/obj/item/card/id,
	/obj/item/pda,
	/obj/item/radio,
	/obj/item/clothing,
	/obj/item/reagent_containers/food,
	/obj/item/crowbar,
	/obj/item/screwdriver,
	/obj/item/wrench,
	/obj/item/wirecutters,
	/obj/item/weldingtool,
	/obj/item/multitool,
)))

/// Whether a player stood where the bot is could click A: not a thing in somebody else's hands or pockets, which Adjacent() lets through. A
/// cook rolled out the dough another cook had just picked up off the table, in the other cook's hands (Bot Shift night2 run10, Shay Okonkwo).
/datum/bot_brain/proc/can_click_on(atom/A)
	for(var/atom/holder = A.loc; holder && !isturf(holder); holder = holder.loc)
		if(ismob(holder))
			return holder == owner
	return TRUE

/// Turns to face A, as a player's click does. face_atom() does nothing for a thing in a box or bag on the table, which has no place of its
/// own. It faces the tile the box is on instead.
/datum/bot_brain/proc/face_for_click(atom/A)
	owner.face_atom((isturf(A) || isturf(A.loc)) ? A : get_turf(A))

/// A bare-hand click on A, as a player does it: a pause for the reaction, turn to face it, then attack_hand(). FALSE if it isn't within reach.
/datum/bot_brain/proc/use_atom(atom/A)
	if(!A || QDELETED(A) || !owner.Adjacent(A) || !can_click_on(A))
		return FALSE
	human_pause(A) //bot_human.dm
	if(QDELETED(A) || !owner.Adjacent(A) || !can_click_on(A))
		return FALSE
	if(beat_after_fresh_pickup() && (QDELETED(A) || !owner.Adjacent(A) || !can_click_on(A)))
		return FALSE
	face_for_click(A) //a player's click always turns them toward what they click
	telemetry_clicked(A) //bot_telemetry.dm
	A.attack_hand(owner)
	return TRUE

/// Something came into its hands this instant (a pickup, a draw, a craft's result, a machine handing a beaker back) and the next click would be
/// in the same one: two inputs in one, the telemetry's instant_click. human_pause() leaves out the reaction for a click on what it clicked last
/// (a cook crafting at a table and then serving on it: 34 in a gym run of the kitchen and botany suites, tools/bot_gym/tell_sources.py), so a
/// beat here. TRUE if it waited: what it was clicking may have gone.
/datum/bot_brain/proc/beat_after_fresh_pickup()
	if(world.time - telemetry_last_pickup_time >= 2)
		return FALSE
	hand_beat() //bot_human.dm
	return TRUE

/datum/bot_brain
	/// What it'll pick off the next pick list a click brings up, by the list's title. A player clicks, reads the list and picks; a bot has
	/// no window, so it knows its pick before the click, and tgui_input_list() (tgui_prompt.dm) gives it that where a mob with no client
	/// would get the list's default.
	var/list/prompt_answers

/// A bare-hand click on A with `answer` ready for the pick list (titled `title`) it brings up: the bar sign's list of names, say.
/datum/bot_brain/proc/use_atom_answering(atom/A, title, answer)
	LAZYSET(prompt_answers, title, answer)
	. = use_atom(A)
	LAZYREMOVE(prompt_answers, title)

/// A bot's answer to a pick list: what it got ready (use_atom_answering()) if that's on the list, by the item or its name; otherwise null.
/proc/bot_prompt_answer(mob/user, title, list/items)
	var/mob/living/carbon/human/H = user
	if(!istype(H) || !H.bot_brain)
		return null
	var/answer = LAZYACCESS(H.bot_brain.prompt_answers, title)
	if(isnull(answer))
		return null
	for(var/item in items)
		if(item == answer || tgui_prompt_item_name(item) == "[answer]")
			return item
	return null

// A real player carrying a whole toolkit doesn't hold all 5 tools in two hands - they
// clip a screwdriver to their belt, drop a multitool in a pocket, etc, via
// equip_to_appropriate_slot() (mob.dm), which works directly on an item wherever it
// currently is (ground, hand, anywhere) and doesn't need it to already be held. This
// used to go through put_in_hands() first and then obj/item/proc/equip_to_best_slot()
// (inventory.dm) - but equip_to_best_slot() HARD REFUSES unless the item is already in
// the mob's ACTIVE hand specifically (`if(src != M.get_active_held_item()) return FALSE`
// at the top of it), so calling it on whichever hand put_in_hands() happened to use
// (often the inactive one) silently did nothing. With only 2 hands and no working path
// to belt/pockets/back, a bot could never actually carry more than 2 tools at once - the
// captain's-office hack alone needs 5. Try the real slot-finder FIRST (no hands needed
// at all), and only fall back to a bare hand if every worn storage slot is full too,
// same as a player who's out of pockets just holds the extra tool instead.
/// Whether putting something away may mean wearing it. Not a bucket: one fits on the head (bucket/equipped()), and whatever's in it
/// goes down the wearer's neck. A janitor wetting its mop had the bucket in the hand it wanted, put it "away" on its head 28 times in a
/// shift, each time with the water it had just fetched, and gave up the mess for want of water 27 times.
/proc/bot_stows_by_wearing(obj/item/I)
	return !istype(I, /obj/item/reagent_containers/glass/bucket)

/// What's loose on the belt slot that would go in I, a belt with room (a toolbelt), so I can go on in its place: null if nothing is, or it
/// wouldn't fit, or I is no belt.
/datum/bot_brain/proc/loose_for_belt(obj/item/I)
	if(!I || !(I.slot_flags & ITEM_SLOT_BELT))
		return null
	var/datum/component/storage/STR = I.GetComponent(/datum/component/storage)
	var/obj/item/loose = owner.get_item_by_slot(ITEM_SLOT_BELT)
	if(!STR || !loose || loose == I || loose.GetComponent(/datum/component/storage) || HAS_TRAIT(loose, TRAIT_NODROP) || !STR.can_be_inserted(loose, TRUE, owner))
		return null
	return loose

/// Puts I away the way a person does: picked up if it's lying here, worn if it's clothing, else into the belt, the bag or a pocket. TRUE if it's carried afterwards. Picking up clothing puts it on: why wear() and ready_in_hand() exist.
/// keep_belt: a belt that would go on but for something loose on the belt slot (loose_for_belt()) stays in hand, for the caller to swap.
/// paced: from code that can sleep (try_pickup_target()), something picked up is put away a beat after it's in the hand (hand_beat()).
/datum/bot_brain/proc/stow_item(obj/item/I, keep_belt = FALSE, keep_card = FALSE, paced = FALSE)
	if(!I || QDELETED(I))
		return FALSE
	// Not already on the bot: pick it up first. A player can't clip something to their belt
	// straight off the floor or out of a locker - it goes through a hand (telemetry caught a
	// wrench and a welder going floor -> belt directly).
	if(I.loc != owner && I.loc?.loc != owner)
		// No hand for it, cuffed, or down: it's left where it is. put_in_hands() with no hand free drops what it's given at the bot's
		// feet, from wherever it was: a bot walking past wirecutters it wanted, its hands and its bag full, dragged them along under it a
		// tile a step, 215 times in a shift, and a cuffed one did the same with a crowbar 415 times.
		if(owner.handcuffed || !(owner.mobility_flags & MOBILITY_PICKUP))
			return FALSE
		use_a_working_hand() //bot_human.dm
		if(!hand_free_for_pickup())
			put_away(owner.get_active_held_item()) //both hands full: put one thing back first, like a person would
		if(!hand_free_for_pickup())
			return FALSE
		var/mob/holder = I.loc
		if(ismob(holder) && !holder.temporarilyRemoveItemFromInventory(I)) // off another person: out of their slot first, or it
			return FALSE // stays in it there as well (a crowbar left on someone's belt while the bot held it, then a hard delete)
		if(!owner.put_in_hands(I))
			return FALSE
		if(QDELETED(I)) // a stack that merged into the one in hand: it's all there now (it went on to put the empty piece away)
			return TRUE
		// Taken up is one input and put away the next, a beat later (beat_after_taking(), bot_human.dm)
		if(paced && !beat_after_taking(I)) // let go of in the beat (knocked down, taken): carried or not, as it is now
			return !QDELETED(I) && (I.loc == owner || I.loc?.loc == owner)
	if(keep_belt && (I in owner.held_items) && loose_for_belt(I))
		return TRUE
	if(bot_stows_by_wearing(I) && owner.equip_to_appropriate_slot(I))
		return TRUE
	if(keep_card && keeps_card_in_hand(I)) //bot_human.dm: picked up, its own card with no jumpsuit to wear it on stays where doors read it
		return TRUE
	// equip_to_appropriate_slot() only WEARS an item into an empty slot - it can't put
	// one into a belt/backpack that's already being worn (mob_can_equip() refuses two
	// things fighting over the same slot). Every tool this AI cares about only declares
	// ITEM_SLOT_BELT as valid (tools.dm), so once anything at all occupies the belt
	// slot, this is the ONLY way a further tool goes anywhere but a hand - a real
	// player drops a loose tool straight into their already-worn toolbelt the same way,
	// they don't take the belt off first. COMSIG_TRY_STORAGE_INSERT (same signal
	// smart_equipbelt(), human/inventory.dm, uses for exactly this) doesn't care where
	// I currently is, so this works whether it's on the ground or already in hand.
	for(var/obj/item/storage/S in list(owner.get_item_by_slot(ITEM_SLOT_BELT), owner.get_item_by_slot(ITEM_SLOT_BACK), owner.get_item_by_slot(ITEM_SLOT_DEX_STORAGE)))
		if(S && SEND_SIGNAL(S, COMSIG_TRY_STORAGE_INSERT, I, owner))
			return TRUE
	// Nowhere to put it, so it stays in the hand it's in. put_in_hands() can't say that: asked about something already
	// held, it drops it if the other hand is full, and lists it in both hands if not. A Chief Engineer with a tool in
	// the other hand picked its bulky hardsuit up, dropped it at its own feet and tried again 1,079 times in a shift.
	if(I in owner.held_items)
		return TRUE
	return owner.put_in_hands(I)

// Same fix as stow_item()'s comment: equip_to_best_slot() only ever worked on the
// ACTIVE hand, so trying to free up the inactive one by "upgrading" it into a slot
// always failed and just dropped it instead. equip_to_appropriate_slot() has no such
// restriction.
/// Frees one of its hands for something it is about to pick up: the other hand's load goes in the bag or a pocket if it will, else it is set down for a moment (set_down()),
/// except what it keeps hold of (a weapon, a tool, a traitor's kit). `wanted` is the errand's own pick-up, which may put a tool down for it.
/datum/bot_brain/proc/make_room_for_item(wanted = FALSE)
	var/obj/item/active = owner.get_active_held_item()
	var/obj/item/inactive = owner.get_inactive_held_item()
	if(!active || !inactive)
		return
	// Its card, its sword and what it's stolen go in the bag or a pocket (stash_stolen(), goals/traitor.dm), and never on the floor for a
	// pickup, wanted or not: the other hand makes the room, or there's none. A traitor with its emag in one hand set its energy sword down
	// "for a moment" to stock up on a flashlight, never had a hand free to go back for it, and the Captain picked it up (round-17.21.40).
	for(var/obj/item/held in list(active, inactive))
		if(traitor_keeps_hold_of(held))
			stash_stolen(held)
	active = owner.get_active_held_item()
	inactive = owner.get_inactive_held_item()
	if(!active || !inactive)
		return
	// The jaunter stays in hand too, and the other hand makes the room (set_down() never puts one down)
	if(istype(inactive, /obj/item/wormhole_jaunter))
		if(istype(active, /obj/item/wormhole_jaunter))
			return
		owner.swap_hand()
		active = owner.get_active_held_item()
		inactive = owner.get_inactive_held_item()
	if(traitor_keeps_hold_of(inactive))
		if(traitor_keeps_hold_of(active))
			return
		owner.swap_hand() //the kit in the active hand, and the other hand's what makes room below
		active = owner.get_active_held_item()
		inactive = owner.get_inactive_held_item()
	if(traitor_keeps_hold_of(active))
		if(!put_away(inactive, allow_equip = FALSE) && (wanted || !bot_keeps_in_hand(inactive)) && !((is_tool_or_toolbox(inactive) || bot_kept_for_work(inactive)) && !wanted))
			set_down(inactive, TRUE)
		return
	// The tank it's breathing from stays in hand, and the other hand makes the room. A miner on Lavaland with its pickaxe in one hand set its
	// oxygen tank down for a first-aid kit, never had a hand free to go back for it and suffocated (Bot Shift night9 run9, Reese Tanaka).
	var/obj/item/breathing = breathing_from(active) ? active : (breathing_from(inactive) ? inactive : null)
	if(breathing)
		var/obj/item/other = breathing == active ? inactive : active
		if(!put_away(other, allow_equip = FALSE) && (wanted || (!bot_keeps_in_hand(other) && !is_tool_or_toolbox(other) && !bot_kept_for_work(other))))
			set_down(other, TRUE)
		return
	// A weapon stays in hand when the other hand holds something that isn't one. A miner with a bruise pack in its other hand set its kinetic
	// accelerator down for a regenerative core, went straight back to its trek without it, and a goliath killed it (Bot Shift n1213a run4,
	// Bailey Rourke).
	if(bot_keeps_in_hand(inactive) && !bot_keeps_in_hand(active))
		owner.swap_hand()
		active = owner.get_active_held_item()
		inactive = owner.get_inactive_held_item()
	if(bot_stows_by_wearing(inactive) && owner.equip_to_appropriate_slot(inactive))
		return
	// A tool already in hand represents real progress toward whatever goal actually
	// needed it (often gathered at real cost - a whole trip, maybe a door hacked open
	// to get it) - it's worth more than whatever opportunistic item is trying to bump
	// it out to make room (this gets called from ordinary wander pickups too, e.g. a
	// welding mask noticed in passing, completely unrelated to any tool-gathering
	// goal). Leave it in hand rather than dropping it on the ground and forgetting
	// about it; the caller's own pickup just won't have anywhere to go this time,
	// which is the right trade-off - a missed opportunistic pickup costs nothing, a
	// silently-abandoned tool costs the whole trip that gathered it.
	if(is_tool_or_toolbox(inactive))
		// The other hand might not be: a scientist with a screwdriver in one and a radiation suit in the other, and a full bag, couldn't take a wrench.
		if(!is_tool_or_toolbox(active))
			if(!put_away(active, allow_equip = FALSE))
				if(bot_kept_for_work(active) && !wanted)
					put_away(inactive, allow_equip = FALSE) //the tool in the bag, if it'll go, rather than the mop on the floor
				else if(wanted || !bot_keeps_in_hand(active))
					set_down(active, TRUE)
			return
		// Both hands tools, and what's being picked up is what the errand is for (`wanted`, pickup_item): one tool goes down for it,
		// and it's back for that after (go_back_for_set_down()). A chemist with a welder and wirecutters in its hands and a full bag
		// couldn't pick up a beaker, so every brew it started failed: 24 times in one shift.
		if(wanted && !put_away(inactive, allow_equip = FALSE))
			set_down(inactive, TRUE)
		return
	if(!put_away(inactive, allow_equip = FALSE))
		if(bot_kept_for_work(inactive) && !wanted)
			put_away(active, allow_equip = FALSE) //the other hand's load in the bag, if it'll go, rather than the mop on the floor
		else if(wanted || !bot_keeps_in_hand(inactive))
			set_down(inactive, TRUE)

/// The tank it breathes from, or one it holds with the valve shut while its mask is on. A botanist in a plasma haze shut the valve in a
/// clean patch, set the tank down for a plant bag, and was out of air in the next room (Bot Shift n1213a run6, Noel Abernathy).
/datum/bot_brain/proc/breathing_from(obj/item/I)
	if(!I)
		return FALSE
	if(I == owner.internal)
		return TRUE
	return istype(I, /obj/item/tank/internals) && owner.wear_mask && (owner.wear_mask.clothing_flags & MASKINTERNALS) && bot_tank_breathable(I)

/// A job's own work kit, kept hold of for a pick-up nothing sent it for (make_room_for_item()): a janitor's mop. It won't go in a bag, and a
/// janitor that set its mop down in Medbay Storage for a burn patch, a crowbar in its other hand, never had a hand free to go back for it:
/// every mess for three minutes after was "nowhere to get a mop" (Bot Shift fin1205b run8, Remy Thackeray).
/proc/bot_kept_for_work(obj/item/I)
	return istype(I, /obj/item/mop)

/// Never put down on the floor to free a hand: a weapon or traitor kit, which anybody could walk off with. The Warden confiscated an
/// energy sword in Engineering, set it down "for a moment" two seconds later to take a crowbar it passed, and went off on a call; the
/// Captain picked it up off the floor (round-13.09.35). Whatever wanted the hand goes without, unless a job needs it (`wanted`): then it's
/// down for a moment and back for after (go_back_for_set_down()), as before.
/proc/bot_keeps_in_hand(obj/item/I)
	// Handcuffs too: an officer with a pair in one hand and something else in the other set them on the floor for each pickup it passed
	// (24 times by five officers in a 40-minute shift), "went out of handcuffs" and walked back for them, and now and then was caught with
	// nothing to cuff somebody with mid-arrest.
	return istype(I, /obj/item/gun) || istype(I, /obj/item/melee) || istype(I, /obj/item/restraints/handcuffs) || is_type_in_typecache(I, GLOB.bot_contraband)

/// Down for a moment, to be picked back up (go_back_for_set_down()): a scientist set the RPED down three times for something else and
/// walked off from it each time.
/datum/bot_brain
	/// Weakref -> when it was last set down to free a hand for a pick-up (set_down())
	var/list/fetch_set_downs

/datum/bot_brain/proc/set_down(obj/item/I, for_fetch = FALSE)
	// Not with no gravity, where it floats off. A Chief Engineer outside the AI satellite set its RPED down to take out a crowbar for an APC,
	// and a moment later it was out of reach. The cell swap failed, twice in two trips (Bot Shift night5 run1, Sam Delacroix).
	if(!owner.has_gravity())
		bot_log_verbose(src, "not setting [I] down here: there's no gravity to keep it")
		return FALSE
	// Never the jaunter. A miner set one down at the station for a hot coco, never had a hand free to go back for it, and went down to
	// Lavaland without it. An ash storm and a goliath killed it there with no way out (Bot Shift batch real_b79_miner run4, Kit Brannigan).
	if(istype(I, /obj/item/wormhole_jaunter))
		bot_log_verbose(src, "not setting [I] down: it's my way out")
		return FALSE
	// Once a minute for a pick-up. A miner with a full bag wanted its accelerator and its scanner, and each fetch set the other one down. It
	// swapped them 45 times and never went back down to Lavaland (Bot Shift, 2026-12-12). Now the second swap's fetch fails.
	if(for_fetch)
		var/datum/weakref/ref = WEAKREF(I)
		var/set_down_at = LAZYACCESS(fetch_set_downs, ref)
		// Never set down counts as never. In a server's first minute world.time - 1 MINUTES is below 0, null passed for it, and nothing could be
		// set down for a pick-up (gym, the miner keeping its tank).
		if(!isnull(set_down_at) && set_down_at > world.time - 1 MINUTES)
			bot_log_verbose(src, "not setting [I] down again: it went down for a pick-up less than a minute ago")
			return FALSE
		if(length(fetch_set_downs) > 20)
			for(var/key in fetch_set_downs.Copy())
				if(fetch_set_downs[key] < world.time - 1 MINUTES)
					fetch_set_downs -= key
		LAZYSET(fetch_set_downs, ref, world.time)
	bot_log(src, "setting [I] down for a moment")
	owner.dropItemToGround(I)
	LAZYADD(set_down_items, I)
	return TRUE

/// A tank bomb that's been set going: its valve open, its timer running, or sitting on the launch driver. Nobody goes back for one of
/// those to tidy it up. A scientist launched the bomb, then went "back for the tank transfer valve" it had set down for a moment earlier
/// in the build (the list wasn't the one the launch cleared), picked it off the driver and carried it into R&D, where it went off and
/// started a fire that killed thirteen (audit batch bm_final2 run8).
/proc/bot_armed_bomb(obj/item/I)
	if(!istype(I, /obj/item/transfer_valve))
		return FALSE
	var/obj/item/transfer_valve/V = I
	if(V.valve_open)
		return TRUE
	var/obj/item/assembly/timer/T = V.attached_device
	if(istype(T) && T.timing)
		return TRUE
	return isturf(V.loc) && (locate(/obj/machinery/mass_driver) in V.loc)

/// Back for what it set down and walked off from, once it's between jobs with a hand free. TRUE while it's on its way or picking it up.
/datum/bot_brain/proc/go_back_for_set_down()
	if(!set_down_items)
		return FALSE
	// A free hand that works. With one arm and that hand full, picking it back up would set down what's in it.
	if(!hand_free_for_pickup())
		return FALSE
	// Sat down, it goes back for it once it's up. A walk started from the chair goes nowhere: a Head of Personnel sat at the desk with a
	// walk back to the banana lamp it had set down, two tiles off, and stood "stuck" in it for 638 s (stuck_walks.py, hands1128_after run1).
	if(owner.buckled)
		return FALSE
	// The one it's already on its way to comes first, in view or not: it knows where it put it. Going for whichever came into view first
	// each step, a botanist with two seed packs down went back and forth between them for over a minute.
	var/list/order = set_down_items.Copy()
	var/obj/item/heading_for = (pursuing_kind == "follow" && (pursue_target in order)) ? pursue_target : null
	if(heading_for)
		order -= heading_for
		order.Insert(1, heading_for)
	for(var/obj/item/I in order.Copy())
		if(QDELETED(I) || !isturf(I.loc) || get_dist(owner, I) > BOT_SET_DOWN_RANGE || bot_armed_bomb(I))
			LAZYREMOVE(set_down_items, I)
			order -= I
			continue
		// Whatever's in reach first: arriving ends the walk, so on the next look nothing says which one it came for
		if(owner.Adjacent(I))
			if(pursue_target == I)
				stop_pursuit()
			LAZYREMOVE(set_down_items, I)
			bot_log(src, "back for [I]")
			INVOKE_ASYNC(src, PROC_REF(take_back), I) //it pauses like a person does: process() can't wait on it
			return TRUE
	for(var/obj/item/I in order)
		if(I != heading_for && !(I in view(BOT_SET_DOWN_SIGHT, owner)))
			continue
		if(pursuing_kind != "follow" || pursue_target != I)
			// Its value on the list is when to try the walk again: one that doesn't start (no way there, in sight across a window) was begun
			// afresh on every look, 24 repaths in two seconds for a cook at the bar with a bowl down in the kitchen (bm5_ev1, run2)
			if(set_down_items[I] > world.time)
				continue
			set_down_items[I] = world.time + 5 SECONDS
			// No way back to it from here (put down on the far side of a door that has shut since, with no ID to open it): a person leaves it
			// there rather than try again ten times a second. Jean Kovac, shut in Hydroponics Storage with no ID, set down a hard cider
			// and tried 354 times in 30 s of wall time (bm5_ev1 run8). It isn't picked up again off the floor on a stroll for a while.
			if(!pursue(I, "follow", force = TRUE) && !pursuing_kind)
				bot_log(src, "can't get back to [I] - leaving it where it is")
				LAZYREMOVE(set_down_items, I)
				LAZYSET(let_go_of, WEAKREF(I), world.time + BOT_LET_GO_REST)
				continue
		return TRUE
	UNSETEMPTY(set_down_items)
	return FALSE

/// Whether a stroll picks I up off the floor: only what its kind is worth carrying and would use (would_take_on_a_stroll()), not what it has a copy of, and not what it left behind lately.
/datum/bot_brain/proc/is_useful_item(obj/item/I)
	if(istype(I) && !I.anchored && wants_slip(I)) //foundation/slips.dm: one kept about it, by the sort to use one
		return TRUE
	// Not what it left behind between jobs for want of room (tidy_away(), bot_human.dm): picked up on the next stroll, it'd be down again after
	if(!istype(I) || I.anchored || !is_type_in_typecache(I, GLOB.bot_useful_items) || already_carries_matching_tool(I) || let_go_recently(I))
		return FALSE
	// Not rubbish (goals/clear_bag.dm), bar a can with something in it: a squashed mouse is a "food" item named "mouse", and an assistant
	// picked one up and set it down again eleven times in a minute in Port Engineering (Bot Shift blockers7 run3, Morgan Vance).
	if(is_type_in_typecache(I, GLOB.bot_bag_rubbish) && !(istype(I, /obj/item/reagent_containers/food/drinks/soda_cans) && I.reagents?.total_volume))
		return FALSE
	// Nor an empty paper cup: a cargo tech took five off a pile on one tile in two seconds, and four bots three or more each
	// (Bot Shift blockers9 run2, Robin Castellanos; 28 cups taken in the batch).
	if(istype(I, /obj/item/reagent_containers/food/drinks/sillycup) && !I.reagents?.total_volume)
		return FALSE
	// Nor somebody else's ID that's spoken for: its owner in sight, or left out for the HoP. A Head of Personnel handed a scientist's card
	// back at the window and took it up again on its next stroll a moment later; the Warden took it off the HoP, and the scientist went the
	// rest of the shift with no ID, trying for an R&D console it had no way into 13 times (Bot Shift fin1205c run1, Devon Whitfield).
	if(bot_card_spoken_for(I, owner))
		return FALSE
	if(bot_served_at_bar(I) || bot_set_aside_for_another(I, owner)) //bot_loans.dm
		return FALSE
	return would_take_on_a_stroll(I)

/// Food or a drink lying in the bar (its tables, its counter): somebody's, served to have there (have_drink, have_meal), not to pocket on a
/// stroll. A cook strolling through the bar took a pitcher of lemonade, a Manhattan, a Creme de Cacao, an orange juice and a tequila the
/// bartender had served, and set them out on the kitchen's prep table as leftovers a minute later, where nobody drinks (Bot Shift night29
/// crew 100, Noel Abernathy). The bartender's own empties are its own goals' (goals/bartender_extras.dm).
/proc/bot_served_at_bar(obj/item/I)
	return istype(I, /obj/item/reagent_containers/food) && isturf(I.loc) && istype(get_area(I), /area/crew_quarters/bar)

/// An ID (or a PDA with one in it) that isn't `me`'s own and has somebody to go to: its owner alive and in sight, or a card left out for the HoP
/// (bot_hopping.dm). A lost one with nobody about is still a find, picked up and given back (about_my_card()).
/proc/bot_card_spoken_for(obj/item/I, mob/living/me)
	var/obj/item/card/id/card = I
	if(istype(I, /obj/item/pda))
		var/obj/item/pda/P = I
		card = P.id
	if(!istype(card) || !card.registered_name || card.registered_name == me.real_name)
		return FALSE
	for(var/datum/bot_transfer/T as anything in GLOB.bot_transfers)
		if(T.card == card && !T.done)
			return TRUE
	for(var/mob/living/carbon/human/H in view(7, me))
		if(H != me && H.stat != DEAD && H.real_name == card.registered_name)
			return TRUE
	return FALSE

/// A radio or a bit of clothing seen on a stroll is only worth picking up if it's one it'd use: a headset with none on, gloves, glasses, a
/// mask, shoes or a tie for an empty slot. Any radio and any clothing were picked up: desk radios, spare headsets, satchels' worth of
/// kit carried between jobs, a hat or a suit held a while and set down again (held_report.py, batch bm3_pairB 2026-11-28: what was taken up
/// between jobs held something 29% of the time between jobs, and the Turing judge's top tell in its most bot-like windows was the active
/// hand full, 59 of 60).
/datum/bot_brain/proc/would_take_on_a_stroll(obj/item/I)
	if(istype(I, /obj/item/radio))
		return istype(I, /obj/item/radio/headset) && !owner.ears
	if(istype(I, /obj/item/clothing))
		var/obj/item/clothing/C = I
		for(var/slot in list(ITEM_SLOT_GLOVES, ITEM_SLOT_EYES, ITEM_SLOT_MASK, ITEM_SLOT_FEET, ITEM_SLOT_NECK))
			if((C.slot_flags & slot) && !owner.get_item_by_slot(slot) && owner.can_equip(C, slot, TRUE))
				return TRUE
		return FALSE
	return TRUE

// Floor items first, then storage: an open closet's contents, or a closed closet
// itself (opened on arrival by try_open_locker(), then re-scanned next wander tick).
/// Something worth picking up within 5-6 tiles on a stroll: a useful item on the floor first, else a shut locker to look in (not a brig's, nor one in a cell in use). Null if there's nothing.
/datum/bot_brain/proc/find_item_goal()
	if(world.time < hands_full_until && !hand_free_for_pickup())
		return null //its hands were full with nowhere to put either a moment ago (stroll_pickup()), and still are
	var/looked = 0
	for(var/obj/item/I in oview(5, owner))
		if(++looked > BOT_GLANCE_ITEMS_MAX)
			break //a pile of thousands: the nearest are looked at, not all of it
		if(isturf(I.loc) && is_useful_item(I) && !is_in_active_cell(I) && !is_kitchen_stock(I)) //goals/cook.dm
			return I
	for(var/obj/structure/closet/C in oview(6, owner))
		if(QDELETED(C) || let_go_recently(C)) //the one it found no way to a moment ago (note_stroll_pick_failed())
			continue
		// A brig locker holds a prisoner's confiscated gear, and anything in an occupied cell is behind a door that
		// should stay shut - nobody wanders in to rummage (an officer used to reopen a cell it had just locked, to loot it).
		if(istype(C, /obj/structure/closet/secure_closet/brig) || is_in_active_cell(C))
			continue
		if(C.opened)
			for(var/obj/item/I in C)
				if(is_useful_item(I))
					return I
		else
			return C
	return null

/// A stroll's walk to an item or a locker (find_item_goal()) ended with no way there: a person doesn't try the same one again a second later.
/// An engineer shut into R&D by a door it couldn't open set off for the same pair of goggles 89 times in two minutes of the log's clock,
/// each a route search for "no path" (Bot Shift fin1205b run10, Dana Petrov); others, nine times for one locker.
/datum/bot_brain/proc/note_stroll_pick_failed(atom/A)
	if(A && !QDELETED(A))
		LAZYSET(let_go_of, WEAKREF(A), world.time + (istype(A, /obj/structure/closet) ? BOT_STROLL_LOCKER_REST : BOT_STROLL_PICK_REST))

/// A stroll's pick-up (find_item_goal()): a hand freed only by putting something away (the belt, the bag, a pocket), never by setting
/// down what it carries. Both hands full and nowhere to put either, it leaves the thing where it is and doesn't come back for it a while
/// (let_go_of). An assistant set down the toolbelt it had just broken into Engineering for, to take a squashed mouse it came across,
/// went back for the belt, set the mouse down for it, and round again eleven times in a minute (Bot Shift blockers7 run3, Morgan Vance).
/// Nor does it go looking for anything else to pick up while its hands stay full (hands_full_until): the "leave it" was per thing, and a
/// doctor went for four paper cups of a pile on one tile in turn, each left (Bot Shift blockers9 run2, Jamie Novak; 82 of the batch's 310
/// "no hand free" came within a few seconds of the same bot's last).
/datum/bot_brain/var/hands_full_until = 0

/// Both hands full and nowhere to put either: nothing more is looked for to pick up for a while (hands_full_until).
/datum/bot_brain/proc/note_hands_full()
	hands_full_until = world.time + BOT_HANDS_FULL_REST

/datum/bot_brain/proc/stroll_pickup(obj/item/I)
	if(!istype(I) || QDELETED(I))
		return FALSE
	if(!hand_free_for_pickup())
		for(var/obj/item/held in list(owner.get_inactive_held_item(), owner.get_active_held_item()))
			if(put_away(held))
				hand_beat() //bot_human.dm: putting it away is a click of its own
				break
	if(!hand_free_for_pickup())
		bot_log(src, "no hand free for [I] - leaving it")
		LAZYSET(let_go_of, WEAKREF(I), world.time + BOT_LET_GO_REST)
		note_hands_full()
		return FALSE
	return try_pickup_target(I)

/// Down with no grip (a shock, a stun) as it reaches for something: it waits to be up, as a player gets up before picking anything up,
/// ten seconds at most (a stop, drop and roll is six). Sleeps; how long it waited, in ds. A flux anomaly's shock had a scientist down by the analyser at its feet, and
/// its three tries at it in a second each failed with no grip, the anomaly given up (gym, 5 of 13 full gyms, night 2026-12-05).
/datum/bot_brain/proc/wait_for_grip()
	. = 0
	while(!QDELETED(owner) && owner.stat == CONSCIOUS && !owner.handcuffed && !(owner.mobility_flags & MOBILITY_PICKUP) && . < 10 SECONDS)
		sleep(2)
		. += 2

/// Picks I up as a player does (a click on it, a free hand made first), one that's wanted displacing what's in the hands. TRUE if it's carried afterwards.
/datum/bot_brain/proc/try_pickup_target(obj/item/I, wanted = FALSE)
	if(!I || QDELETED(I))
		bot_log_verbose(src, "try_pickup_target: [I] is null or deleted")
		return FALSE
	// A supermatter sliver dusts whoever picks it up (theft_tools.dm pickup()): only the kit's tongs take it (take_sliver,
	// goals/traitor_objectives.dm)
	if(istype(I, /obj/item/nuke_core/supermatter_sliver))
		return FALSE
	if(on_another(I))
		bot_log_verbose(src, "try_pickup_target: [I] is on [I.loc]")
		return FALSE
	if(get_dist(owner, get_turf(I)) > 1)
		bot_log_verbose(src, "try_pickup_target: [I] is out of reach ([get_dist(owner, get_turf(I))] tiles)")
		return FALSE
	// In a case behind its shut windoor: opened first, as a player gets at what's in one, and shut again after (case_windoor_between())
	var/obj/machinery/door/window/case_door = wanted && !owner.Adjacent(I) && case_windoor_between(get_turf(owner), I)
	if(case_door)
		bot_log(src, "opening [case_door] for [I]")
		use_atom(case_door) //door.dm try_to_activate_door()
		if(QDELETED(I) || QDELETED(case_door) || case_door.density || !owner.Adjacent(I))
			bot_log(src, "couldn't get at [I] past [case_door]")
			return FALSE
	human_pause(I) //bot_human.dm - one pickup per click, not a handful in the same instant
	if(QDELETED(I))
		return FALSE
	if(on_another(I)) //somebody else picked it up first: a player too late to it misses it
		bot_log(src, "[I.loc] got [I] first")
		return FALSE
	// The pause sleeps, and the bot may have been walked on in the meantime (a new wander leg, the next
	// step of a route) - telemetry caught items being taken from two and three tiles away. Out of reach
	// now means no pickup, the same as a player who clicked too late.
	if(get_dist(owner, get_turf(I)) > 1)
		bot_log_verbose(src, "try_pickup_target: moved out of reach of [I] before picking it up")
		return FALSE
	if(wait_for_grip() && (QDELETED(I) || QDELETED(owner) || on_another(I) || get_dist(owner, get_turf(I)) > 1)) //down: up first
		return FALSE
	if(GLOB.bot_stall_goods[I] && !pays_at_stall(I, wanted)) //goals/hallway_stall.dm
		return FALSE
	owner.face_atom(get_turf(I)) //a player's click always turns them toward what they click
	var/held_before = held_item_count()
	make_room_for_item(wanted)
	// Something put away or set down for it, here or by the caller just before: an input of its own, and the pickup is the next (bot_human.dm)
	if(held_item_count() < held_before || world.time - telemetry_last_release_time < 2)
		hand_beat()
		if(QDELETED(I) || get_dist(owner, get_turf(I)) > 1 || on_another(I))
			return FALSE
		owner.face_atom(get_turf(I))
	// No hand free (both full with tools it keeps hold of, or one arm gone and the other full): stow_item() puts one thing away first, an
	// input of its own as well
	if(I.loc != owner && I.loc?.loc != owner && !owner.handcuffed && (owner.mobility_flags & MOBILITY_PICKUP) && use_a_working_hand() && owner.get_active_held_item() && !hand_free_for_pickup())
		var/obj/item/held = owner.get_active_held_item()
		var/freed = put_away(held)
		// With one arm, make_room_for_item() has no other hand to empty. What it was sent for gets the hand, as it would with two. A Chief
		// Engineer who'd lost an arm held a first-aid kit with its bag full, and every crowbar, flash and flashlight it went for after that
		// failed to pick up, ten minutes of it (Bot Shift night4 run5, Noel Abernathy).
		if(!freed && wanted && !traitor_keeps_hold_of(held))
			set_down(held, TRUE)
			freed = TRUE
		if(freed)
			hand_beat()
			if(QDELETED(I) || get_dist(owner, get_turf(I)) > 1 || on_another(I))
				return FALSE
			owner.face_atom(get_turf(I))
	if(!stow_item(I, keep_belt = TRUE, keep_card = TRUE, paced = TRUE)) //paced: put away a beat after it is in the hand
		bot_log_verbose(src, "try_pickup_target: stow_item([I]) failed - active=[owner.get_active_held_item()], inactive=[owner.get_inactive_held_item()], dist=[get_dist(owner, I)], active_hand_index=[owner.active_hand_index], held_items=[owner.held_items], mobility_pickup=[owner.mobility_flags & MOBILITY_PICKUP], I.loc=[I.loc], I.anchored=[I.anchored], I.item_flags=[I.item_flags]")
		return FALSE
	// A belt with room, and something loose on the belt slot (a tool goes there by itself when there's no belt): the loose thing in the
	// belt, then the belt on, a beat each. stow_item() put the belt in the bag: Bot Shift night28 crew 40's botanist fetched a toolbelt
	// with wirecutters on its belt slot and carried it in its bag for the rest of the shift (3 of the 8 n25 and n28 shifts).
	var/obj/item/loose = (I in owner.held_items) && loose_for_belt(I)
	if(loose)
		hand_beat()
		if(!QDELETED(I) && (I in owner.held_items) && owner.get_item_by_slot(ITEM_SLOT_BELT) == loose && SEND_SIGNAL(I, COMSIG_TRY_STORAGE_INSERT, loose, owner))
			hand_beat()
			if(!QDELETED(I) && (I in owner.held_items) && !owner.get_item_by_slot(ITEM_SLOT_BELT) && owner.equip_to_slot_if_possible(I, ITEM_SLOT_BELT, FALSE, TRUE, TRUE))
				bot_log(src, "put [loose] in [I] and put it on")
		if(!QDELETED(I) && (I in owner.held_items)) //something in the way meanwhile: away as anything else
			stow_item(I)
	LAZYREMOVE(set_down_items, I) //in hand again: where it goes down next is no longer "for a moment"
	tidy_hands_at = max(tidy_hands_at, world.time + rand(20, 50)) //a look at it in hand before it's put away (tidy_hands(), bot_human.dm)
	bot_log(src, "picked up [I]")
	if(case_door && !QDELETED(case_door) && !case_door.density && owner.Adjacent(case_door))
		hand_beat()
		use_atom(case_door)
	return TRUE

/// In somebody else's hands or on them. Taken or put on from there, it leaves their slot still holding it: two engineers grabbed one
/// radiation suit in the same moment, the second took it out of the first one's hand, the first put it on anyway, and both wore it
/// until it burned (batch mule3 run12, "The radiation suit taking damage after deletion" when a blast hit the other).
/datum/bot_brain/proc/on_another(obj/item/I)
	return ismob(I?.loc) && I.loc != owner

// Item-in-hand-on-atom interaction (emag, brute force, etc.) - melee_attack_chain()
// is the same engine entry point real clicks funnel through, already used by other
// non-player callers in this codebase (telekinesis, cyborgs), so this is precedented
// rather than a novel shortcut - same idea as use_atom() reusing attack_hand().
// harm = TRUE swings in HARM intent: airlocks/closets treat any non-harm click with an
// item as "open/toggle" (door/attackby(), closet/attackby()) and never damage anything,
// so a weapon swing at a door or locker in the default help intent did literally nothing.
/// A click on A with I: I drawn into the active hand first (one beat for the draw, the click the next), a reaction at a new target, turned to face it. TRUE if the click was made. `harm` swings
/// in harm intent (a weapon on a door or a table). Sleeps.
/datum/bot_brain/proc/use_item_on(obj/item/I, atom/A, harm = FALSE)
	if(!I || QDELETED(I) || !A || QDELETED(A) || !owner.Adjacent(A) || !can_click_on(A))
		return FALSE
	human_pause(A) //bot_human.dm
	if(QDELETED(I) || QDELETED(A) || !owner.Adjacent(A) || !can_click_on(A))
		return FALSE
	// Knocked down in the pause (a shock, a stun): a player's click does nothing then (mob/ClickOn(): incapacitated, restraints aside), and
	// this goes straight to the item's attack chain, past that check
	if(owner.incapacitated(ignore_restraints = TRUE))
		return FALSE
	var/drawn = owner.get_active_held_item() != I
	if(!ready_in_hand(I, TRUE)) //drawn into the active hand first, like a player has to
		return FALSE
	// The draw is an input and the click it's for is another: a beat between (bot_human.dm), and a look that it's all still there for it
	if(drawn)
		hand_beat()
		if(QDELETED(I) || QDELETED(A) || !owner.Adjacent(A) || owner.get_active_held_item() != I)
			return FALSE
	// Drawn by the caller in this instant (botany_ready(), say), or something else just came into its hands: still two inputs
	if(beat_after_fresh_pickup() && (QDELETED(I) || QDELETED(A) || !owner.Adjacent(A) || owner.get_active_held_item() != I))
		return FALSE
	if(!can_click_on(A)) //picked up by somebody else in the beats above
		return FALSE
	face_for_click(A)
	telemetry_clicked(A) //bot_telemetry.dm
	var/old_intent = owner.a_intent
	if(harm)
		owner.a_intent = INTENT_HARM
	I.melee_attack_chain(owner, A)
	if(harm && !QDELETED(owner)) //the chain can sleep, and blow the bot up in its hand
		owner.a_intent = old_intent
	return TRUE

// Frees up a hand for `needed` (used right before use_item_on() has to pull something
// out of storage - a full toolkit without a toolbelt genuinely doesn't have enough
// hand+pocket+belt capacity to hold everything at once, see stow_item()'s comment) -
// real storage first via stow_item(), and ONLY if that verifiably didn't actually free
// the hand (checked directly, not by trusting stow_item()'s return - see below) does
// this set the item down on the ground as a guaranteed last resort. Different from
// make_room_for_item()'s refusal to ever drop a tool for an UNRELATED opportunistic
// pickup (bot_items.dm) - that guards against losing a tool somewhere it won't get
// recovered; here the bot is standing right at the door mid-task and will pick it back
// up (put_in_hands() doesn't care whether an item's current loc is the ground or a
// pocket) the moment the sequence needs it again.
//
// Why the verification matters: stow_item()'s own last-resort fallback is
// put_in_hands(), which for an item that's ALREADY occupying that exact hand slot with
// nowhere else to go performs a no-op drop-then-immediately-re-hold IN THE SAME HAND
// (put_in_hand(), inventory.dm, unconditionally displaces whatever's already in the
// target hand_index before placing the new item there - here that's the same item)
// and returns TRUE. Trusting that TRUE used to mean "freed" when it actually meant
// "did nothing" - exactly why a bot with a welder and multitool already filling both
// hands (no toolbelt this run) got stuck unable to ever draw the screwdriver it had
// sitting uselessly in a pocket to open a panel.
/// Makes a hand free for `needed` before it is used: what's in the hands goes in the bag or a pocket (traitor kit to its stash), and is set down only with nowhere to put it (and put in set_down_items to be
/// fetched back). A carried fire axe keeps one hand. Doesn't sleep.
/datum/bot_brain/proc/free_hand_for(obj/item/needed)
	// A carried fire axe stays in ONE hand (unwielded, so the other hand is free) while a
	// tool is used in the other - it used to be stowed/dropped with everything else, so
	// after each door hack or refuel the axe was on the floor and the bot ran off without
	// it. A wielded axe holds both hands, so let go of the second grip first.
	var/obj/item/twohanded/fireaxe/keep_axe
	if(needed)
		for(var/obj/item/twohanded/fireaxe/F in owner.held_items)
			if(F != needed)
				keep_axe = F
				break
	if(keep_axe && keep_axe.wielded)
		keep_axe.unwield(owner, FALSE)
	// Kit to the bag or a pocket first (stash_stolen(), goals/traitor.dm): down on the floor only if there's nowhere at all for it
	for(var/obj/item/held in owner.held_items)
		if(held != needed && traitor_keeps_hold_of(held))
			stash_stolen(held)
	// One hand is all a one-handed thing wants. The other hand free already, it's that one; both full, the hand with a weapon or kit in it
	// (bot_keeps_in_hand()) keeps it and the other is emptied. Both used to be emptied for a screwdriver: a confiscated energy sword in the
	// other hand went down on the floor 35 to 52 times a batch (shift batches play1113a-c), for anybody to pick up.
	var/one_hand = needed && !istype(needed, /obj/item/twohanded) && !keep_axe
	if(one_hand && other_hand_works())
		var/obj/item/first = owner.get_active_held_item()
		var/obj/item/second = owner.get_inactive_held_item()
		if(first && first != needed && (!second || second == needed))
			owner.swap_hand()
			return
		// The tank it breathes from is kept before anything else, a weapon too. A miner with a ritual dagger in one hand and its oxygen tank in
		// the other set the tank down for a moment to draw its accelerator at a watcher, never went back for it, and was stuck on Lavaland
		// with no air for thirty minutes (Bot Shift night3 run9, Wren Gallagher)
		var/breathing = owner.internal
		// And the jaunter (set_down())
		if(first && second && first != needed && second != needed && istype(first, /obj/item/wormhole_jaunter) && !istype(second, /obj/item/wormhole_jaunter) && second != breathing)
			owner.swap_hand()
		else if(first && second && first != needed && second != needed && (first == breathing ? second != breathing : (second != breathing && bot_keeps_in_hand(first) && !bot_keeps_in_hand(second))))
			owner.swap_hand()
	var/obj/item/active = owner.get_active_held_item()
	if(active && active != needed && active != keep_axe)
		stow_item(active)
		if(owner.get_active_held_item() == active && istype(active, /obj/item/wormhole_jaunter))
			bot_log_verbose(src, "not setting [active] down: it's my way out")
		else if(owner.get_active_held_item() == active)
			bot_log(src, "setting [active] down for a moment")
			owner.dropItemToGround(active)
			LAZYADD(set_down_items, active)
	var/obj/item/inactive = owner.get_inactive_held_item()
	if(one_hand && !owner.get_active_held_item())
		return //the hand it needs is free: the other keeps what it has
	if(inactive && inactive != needed && inactive != keep_axe)
		stow_item(inactive)
		if(owner.get_inactive_held_item() == inactive && istype(inactive, /obj/item/wormhole_jaunter))
			bot_log_verbose(src, "not setting [inactive] down: it's my way out")
		else if(owner.get_inactive_held_item() == inactive)
			bot_log(src, "setting [inactive] down for a moment")
			owner.dropItemToGround(inactive)
			LAZYADD(set_down_items, inactive)
	// Kept axe sitting in the active hand: swap hands so the needed item lands in the
	// (now empty) active hand, like a real player switching hands.
	if(keep_axe && owner.get_active_held_item() == keep_axe && needed && !(needed in owner.held_items))
		owner.swap_hand(owner.get_inactive_hand_index())

// "Put this away when I'm done with it" version of free_hand_for()'s verified-stow
// pattern - for callers (strip_airlock_security(), try_hack_door()) that want a tool
// off their hands entirely once finished with it, not freed for one specific
// replacement. Same reasoning: stow_item() alone can report success via a no-op
// drop-then-immediately-re-hold when there's genuinely nowhere else for the item to
// go (no toolbelt, pockets already full) - verify it actually left the hand it was in,
// and set it down for real if not, rather than believing a false "it's put away."
/// Puts away a tool it is done with, and sets it down (set_down_items) only if stowing did not really take it out of the hand.
/datum/bot_brain/proc/stow_or_drop(obj/item/I)
	if(!I || QDELETED(I))
		return
	var/held_active = (owner.get_active_held_item() == I)
	var/held_inactive = (owner.get_inactive_held_item() == I)
	if(!held_active && !held_inactive)
		return //not in a hand at all - already stowed, or already on the ground
	stow_item(I)
	if(owner.get_active_held_item() == I || owner.get_inactive_held_item() == I)
		bot_log(src, "setting [I] down for a moment")
		owner.dropItemToGround(I)
		LAZYADD(set_down_items, I)

/// Opens a locker with a look and a click (open_closet()) and logs it.
/datum/bot_brain/proc/try_open_locker(obj/structure/closet/C)
	if(QDELETED(C))
		return
	bot_log(src, "opening [C]")
	open_closet(C)

// A click on a LOCKED locker only unlocks it (closet/attack_hand(): toggle() fails, so
// it falls through to togglelock()) - a player just clicks a second time to actually
// open it. Clicking only once left every locked-but-accessible locker (security
// lockers especially) unlocked yet still shut - failing any fetch from it, and when
// wandering (try_open_locker() above), walking off and leaving it unlocked. Returns
// whether the closet ended up open.
/// A locker opened with a click, and a second click if the first only unlocked it. TRUE if it ends up open. Sleeps.
/datum/bot_brain/proc/open_closet(obj/structure/closet/C)
	if(C.opened)
		return TRUE
	if(!use_atom(C))
		return FALSE
	if(!C.opened && !C.locked)
		use_atom(C)
	return C.opened //noted to shut after by the closet's open() (bot_knowledge.dm)

/// A locker or crate it opened, to shut again after (shut_my_lockers()): secure ones anywhere, and any in a department or a public room.
/// Maintenance junk is left as found, open or not, as players do.
/datum/bot_brain/proc/note_opened_locker(obj/structure/closet/C)
	if(C.secure || !istype(get_area(C), /area/maintenance))
		LAZYSET(opened_lockers, WEAKREF(C), world.time)
		bot_log_verbose(src, "opened [C]: to shut after")

/datum/bot_brain
	/// Secure lockers it opened (weakref -> when), to shut and lock again once it's done there (shut_my_lockers())
	var/list/opened_lockers

/// A locker it opened (note_opened_locker()), shut again once it's finished at it, and locked if it's a secure one: not while what it's after is still in there, and only from
/// beside it. Bots took what they came for and walked off, and Security's, the heads' and the Warden's lockers stood open all shift for
/// anybody (the user, watching a round, 2026-11-30). Locked as a player does it, by alt-clicking the shut locker (closet togglelock()).
/datum/bot_brain/proc/shut_my_lockers()
	for(var/datum/weakref/ref as anything in opened_lockers)
		var/obj/structure/closet/C = ref.resolve()
		if(QDELETED(C) || !C.opened)
			LAZYREMOVE(opened_lockers, ref)
			continue
		if(world.time < opened_lockers[ref] + 2 SECONDS || owner.incapacitated())
			continue
		var/atom/T = current_goal?.target
		if(T && (T == C || get_turf(T) == get_turf(C)))
			continue //still taking from it
		if(!owner.Adjacent(C))
			if(get_dist(owner, C) > 2)
				LAZYREMOVE(opened_lockers, ref) //gone off: it isn't walked back to, as nobody would mid-errand
			continue
		if(get_turf(C) == get_turf(owner) || (C.density == FALSE && (locate(/mob/living) in get_turf(C))))
			continue //somebody stood in it: no shutting them in
		C.close(owner)
		if(C.secure && !C.opened && !C.locked && C.allowed(owner))
			C.togglelock(owner, TRUE)
		bot_log_verbose(src, "shut [C][C.locked ? " and locked it" : ""]")
		bot_tally("lockers shut behind")
		LAZYREMOVE(opened_lockers, ref)
		return

// Doors open via attack_hand()'s access check, so use_atom() (a bare-hand click) is
// correct for them - but attack_hand() on most other dense structures (windows in
// particular) is flavor-only and never actually breaks them (window/attack_hand()
// just "knocks"). Those need force: a held weapon/tool via use_item_on(), or nothing
// happens - no point endlessly bare-hand-knocking something that can't be knocked down.
// A one-line "why" for whatever the bot is currently doing, meant for exactly the kind
// of moment that used to be confusing to watch live - "hacking Chief Engineer's
// wiring" reads as a bot randomly breaking into an unrelated office unless it's
// obvious that office happens to have a screwdriver the captain's-ID hack still needs.
// Reads pursuing_kind/current_goal/suspended_goal (bot_movement.dm/bot_goals.dm) rather
// than needing every call site to work this out itself.
/// What the walk it is on is for, as a few words for the log line at a door it is forcing.
/datum/bot_brain/proc/describe_pursuit_purpose()
	switch(pursuing_kind)
		if("goal")
			if(!current_goal)
				return "pursuing an unspecified goal"
			if(istype(current_goal, /datum/bot_goal/acquire_fireaxe))
				return suspended_goal ? "need a fire axe for [suspended_goal.type]" : "need a fire axe"
			var/datum/bot_goal/acquire_tool/AT = current_goal
			if(istype(AT) && AT.needed_tool_type)
				return suspended_goal ? "need [AT.needed_tool_type] for [suspended_goal.type]" : "need [AT.needed_tool_type]"
			if(istype(AT))
				return suspended_goal ? "fetching tools for [suspended_goal.type]" : "fetching tools"
			return "working toward [current_goal.type]"
		if("wander")
			return "just wandering"
		if("item", "locker")
			return "grabbing something useful while wandering"
		if("combat")
			return "dealing with [attacker]"
	return "no particular reason"

// True if the CURRENT pursuit is an acquire_tool goal chasing a specific tool type the
// bot already carries - most commonly because grab_passing_tools() (bot_movement.dm)
// picked one up in passing en route to the original target, independently of this
// pursuit's own machinery. Without checking this, the bot would keep committing to
// whatever it takes to reach the ORIGINAL target (hacking through a locked door,
// smashing it, all of it) for something it's already got, having no way to notice the
// trip stopped being necessary partway through.
/// On a fetch for one tool type it now has (picked up in passing): the trip has no point left.
/datum/bot_brain/proc/tool_need_already_satisfied()
	var/datum/bot_goal/acquire_tool/AT = current_goal
	return istype(AT) && AT.needed_tool_type && can_eventually_provide_tool(AT.needed_tool_type)

/// Gets past one thing in the way of the walk, the way a person would, easiest first: a door (its button, the card in the other hand, an emag, prying, hacking, smashing - the lawful walks stop short of forcing),
/// a crate or locker (opened, moved: foundation/clear_way.dm), a table (climbed), anything else only in real danger (bot_breach.dm). TRUE if the way is open or on its way to be; FALSE hands the failure to handle_blocker_failure().
/datum/bot_brain/proc/clear_one_blocker(obj/O)
	// A containment field (containment_field.dm) is resistance_flags = INDESTRUCTIBLE -
	// no weapon this bot could ever carry does anything to it, so falling through to the
	// generic "smash it" branch below just swings uselessly at an unbreakable object,
	// wasting a full obstruction-check cycle (and risking whatever THAT swing itself
	// might trigger) for something that was never going to budge. This only gets hit at
	// all for a field that appeared AFTER the route was planned (bot_reachable_strict()/
	// bot_reachable_permissive(), bot_pathing_permissive.dm, already keep pre-existing
	// fields out of every route from the start) - a field generator warming up mid-walk
	// elsewhere on the SAME pursuit. Failing immediately routes through
	// handle_blocker_failure() like any other genuinely impassable obstacle, which
	// triggers a real reroute around it instead of standing there uselessly bumping it.
	if(istype(O, /obj/machinery/field))
		bot_log(src, "[O] is an active containment field - nothing I can do but go around it")
		return FALSE
	var/obj/structure/tray/tray = O
	if(istype(tray))
		var/obj/structure/bodycontainer/drawer = tray.connected
		if(!bot_tray_goes_back(tray) || !owner.Adjacent(drawer))
			return FALSE
		bot_log(src, "rolling [tray] back into [drawer]")
		use_atom(drawer)
		return tray.loc == drawer
	// A firelock (firedoor.dm) IS an /obj/machinery/door, so without this it fell
	// straight into the generic door branch below - which tries wire-hacking
	// (try_hack_door: pulses WIRE_BOLTS/WIRE_OPEN, airlock-specific wire constants a
	// firedoor's own wire datum doesn't act on) and, failing that, smashing it open with
	// a fire axe - neither of which is how a firedoor actually opens. The real mechanic
	// (desc = "Apply crowbar.") is try_to_crowbar(), which a real player triggers by
	// crowbar-clicking it - confirmed empirically: an engineer bot with a full toolkit
	// but no fire axe stood at a permanently-closed firelock into an intentionally
	// airless engine room "banging on it" (attack_hand()'s only effect on a firedoor)
	// forever, unable to reach 3 of 4 tesla emitters and every tesla coil/grounding rod
	// beyond it.
	var/obj/machinery/door/firedoor/F = O
	if(istype(F))
		if(!F.density)
			return TRUE
		if(F.operating)
			return FALSE
		// Welded: unweld it with a carried welder (bot_breach.dm), or - only when in real
		// danger - break it down. It used to be a flat dead end.
		if(F.welded && !try_unweld(F))
			if(destruction_allowed())
				return try_breach(F)
			return FALSE
		if(firelock_too_hot(F)) //goals/respond_to_fire.dm: it's shut on a fire, or on air too hot for it
			bot_log(src, "there's fire at [F], not opening it")
			return FALSE
		// Hot air past it, and dressed for that heat: on its tank first, the way a person pulls the mask up before opening a door on to
		// heat. The air check shuts the valve as soon as the air round it is breathable, so a bot suited for the heat beyond came to the
		// firelock off its tank; with a click's reaction 0.2-0.4 s (human_limits.dm) it turned back every time (gym "suited and on its tank
		// it pries it and goes", 2026-11-28). firelock_too_hot() counts a mask and a tank to hand as good as on.
		if(!owner.internal && firelock_hot_air(F) && !heat_proof())
			if(!internals_on_for_work())
				bot_log(src, "there's hot air past [F] and I can't get on my tank - not opening it")
				return FALSE
			bot_log(src, "on my tank before opening [F] on to the heat")
		var/obj/item/crowbar/CB = find_or_transform_tool(/obj/item/crowbar)
		if(!CB)
			if(try_safety_release(F)) //a dead firelock has the same hand release
				return TRUE
			bot_log(src, "[F] is closed and I don't have a crowbar to pry it open")
			return FALSE
		bot_log(src, "prying [F] open with [CB]")
		use_tool_on(CB, F) //a help-intent click: door/attackby() routes it to try_to_crowbar()
		return !F.density
	var/obj/machinery/door/D = O
	if(istype(D))
		if(!D.density)
			return TRUE
		if(D.operating)
			return TRUE //mid-animation (opening) - walk in the moment it's passable rather than clicking it again
		if(tool_need_already_satisfied())
			bot_log(src, "already got what I needed for this trip - no point getting through [D]")
			goal_succeeded()
			return TRUE
		if((D.locked || D.welded || !door_opens_for_me(D)) && minor_arrest_at_door(D)) //goals/security_patrol.dm
			return TRUE
		if(!door_opens_for_me(D) && !D.locked && is_security_job() && bot_armory_open_for_security() && bot_is_armory_door(D) && bot_armory_door_keeper_near(D))
			return TRUE //the Warden's holding it: in a moment (goals/security_tactics.dm)
		if(D.locked && press_access_button(D)) //bot_doors.dm: a bolted airlock with an access button beside it (Hippie's Virology)
			return TRUE
		if(!door_opens_for_me(D) && swap_card_into_hand_for(D)) //the key's in the other hand (bot_doors.dm)
			return TRUE
		if(!door_opens_for_me(D) && swipe_door(D)) //a traitor's card (bot_doors.dm)
			return TRUE
		// A welded door no longer has to be smashed or given up on: unweld it first (4s with a
		// carried welder, bot_breach.dm), then the normal open/hack logic below takes over.
		if(D.welded && can_unweld())
			try_unweld(D)
		if((D.locked || D.welded) && pursuit_is_lawful()) //bot_movement.dm
			bot_log(src, "[D] is [D.welded ? "welded shut" : "bolted"] - not mine to force, going another way")
			return FALSE
		if(D.locked || D.welded)
			// The door itself is rarely the actual point - it's just whatever happens
			// to be between the bot and wherever it's actually trying to get to (the
			// captain's ID, a tool it's fetching, ...), which is often NOT obvious from
			// "hacking Chief Engineer's wiring" alone. describe_pursuit_purpose() spells
			// out the reason so this reads as a deliberate step toward something, not a
			// bot randomly breaking into an unrelated office.
			if(should_smash_instead(D))
				bot_log(src, "[D] is locked - my welder's low, so I'll smash it with the axe ([describe_pursuit_purpose()])")
				if(try_smash_door(D))
					return TRUE
			bot_log(src, "[D] is locked - hacking it ([describe_pursuit_purpose()])")
			if(try_hack_door(D))
				return TRUE
			return try_smash_door(D)
		// A dead door: a crowbar pops it straight away, so try that before the slow hand release -
		// clicking it bare-handed would start the 15s safety crank even with a crowbar on the belt.
		if(!istype(D, /obj/machinery/door/window) && !D.hasPower())
			if(try_pry_door(D))
				return TRUE
			if(D.safety_mode)
				return try_safety_release(D)
		// One this bot's ID doesn't open, with a button for it on this side (a department's exit button): that's
		// what gets pressed, not the door (bot_doors.dm).
		// Shut in behind a blast door with its button on this side: the button (bot_doors.dm).
		var/obj/machinery/door/poddoor/shutter = D
		if(istype(shutter) && shut_in_result)
			if(world.time < door_button_pressed_at + BOT_SHUTTER_BUTTON_WAIT)
				return TRUE
			var/obj/machinery/button/door/way_out = shutter_button_in_reach(shutter)
			if(way_out && press_button_for_door(way_out, shutter))
				return TRUE
		var/obj/machinery/door/airlock/tagged = D
		if(istype(tagged) && tagged.id_tag && !door_opens_for_me(tagged))
			if(world.time < door_button_pressed_at + BOT_EXIT_BUTTON_WAIT)
				return TRUE //just pressed it: the door takes a moment, and a second press would shut it again
			var/obj/machinery/button/door/exit_button = door_button_for(tagged, get_turf(owner))
			if(exit_button && press_button_for_door(exit_button, tagged))
				return TRUE
		// Vacuum on the other side (a dock whose shuttle has gone, a breach): nobody opens that without a suit on. The room's air goes
		// out through it and takes whoever's in the doorway with it: a bot was blown off the end of the mining dock that way, the
		// shuttle having just left, and drifted off into space.
		if(istype(D, /obj/machinery/door/airlock) && !is_space_protected_without_boots() && bot_door_opens_on_vacuum(D, get_turf(owner)))
			bot_log(src, "[D] opens on to vacuum - not without a suit")
			LAZYSET(vacuum_doors, D, world.time + BOT_VACUUM_DOOR_REST) //bot_doors.dm: the next route goes another way
			return FALSE
		bot_log(src, "opening [O]")
		// A windoor gets walked into, the way players go through them: that opens it and it shuts itself behind
		// you (open_and_close()). Clicking one (attack_hand() -> try_to_activate_door()) switches autoclose off -
		// so every windoor a bot went through stayed open, a brig cell door with a prisoner behind it included.
		if(istype(D, /obj/machinery/door/window))
			owner.face_atom(D)
			// Async: open_and_close() sleeps through the whole open-wait-close cycle, so calling it directly froze the
			// bot for it and handed back an already re-closed door (read as "access denied"). Opening = let through;
			// the check at the top of this proc walks us in the moment it's passable.
			INVOKE_ASYNC(D, TYPE_PROC_REF(/atom, Bumped), owner)
			if(D.operating || !D.density)
				return TRUE
		else
			// A door takes a moment to reach for, and in a crowd somebody else gets to it first: a second click on
			// a door that has just been opened shuts it again in everybody's face (try_to_activate_door() toggles).
			human_pause(O)
			if(QDELETED(D))
				return FALSE
			if(!owner.Adjacent(D))
				return TRUE //jostled out of reach of it in a crowd: that isn't the door refusing
			if(!D.density || D.operating)
				return TRUE
			owner.face_atom(D)
			telemetry_clicked(D)
			var/burns_before = owner.getFireLoss()
			D.attack_hand(owner)
			// It bit. Nobody puts a hand on an electrified door a second time: this one is left well alone for the
			// rest of the shift, whatever was on the other side of it. (A doctor took three shocks running from the
			// same maintenance door, and died of them.)
			if(!QDELETED(owner) && owner.getFireLoss() >= burns_before + 10)
				bot_log(src, "[D] is electrified - not touching that again")
				LAZYSET(failed_blockers, D, world.time + BOT_LIVE_DOOR_LEAVE)
				if(owner.stat == CONSCIOUS && prob(60))
					bot_say(owner, pick("Ow! That door's live!", "Argh - careful, that door's electrified!", "Who wired that door up?!"))
				finish_pursuit(FALSE)
				return TRUE
		if(!D.density || D.operating)
			LAZYREMOVE(busy_doors, D)
			return TRUE
		// Still shut, though it's one this bot's ID opens: somebody else was working it. It gets a few seconds
		// before that counts as a refusal - in the crush at the shuttle airlocks every other bot used to read a
		// busy door as "access denied" and go off to find tools to hack a public airlock.
		if(door_opens_for_me(D))
			var/since = LAZYACCESS(busy_doors, D)
			if(!since)
				LAZYSET(busy_doors, D, world.time)
				return TRUE
			if(world.time < since + BOT_BUSY_DOOR_PATIENCE)
				return TRUE
			LAZYREMOVE(busy_doors, D)
		// A closed, unbolted, unwelded airlock can still refuse to open via a plain
		// attack_hand() click - access denied (req_access, not bolted, so the
		// D.locked check above never caught it). That used to be silently treated as
		// "handled" regardless of whether it actually opened - which meant a bot with
		// no access but the tools to wire-hack the door never even tried, it just
		// stood in front of a still-closed door thinking the job was done. Fall
		// through to the same wire-hacking path a locked door gets instead - and if
		// THAT can't get through either (missing tools, or nothing to strip a
		// security-shielded door with), a strong enough weapon can just smash it open
		// instead, same as a real intruder without an electrician's patience would.
		//
		// Prying (try_pry_door(), below) is tried FIRST, ahead of both - it's the
		// cleanest option when it applies at all (no do_after on an unpowered door, no
		// destruction, no wire-hacking do_afters), so there's no reason to hack or smash
		// a door a crowbar/jaws-of-life can just pop open outright.
		//
		// None of that on a stroll or an everyday errand, though: a door that won't open for this bot's ID
		// is somewhere it has no business being (pursuit_is_lawful(), bot_movement.dm).
		if(pursuit_is_lawful())
			bot_log(src, "[D] won't open for me - going another way")
			door_refused_for_good(D)
			return FALSE
		if(medical_kept_out_of(D))
			return FALSE
		if(try_pry_door(D))
			return TRUE
		if(should_smash_instead(D))
			bot_log(src, "[D] didn't open - my welder's low, so I'll just smash it with the axe ([describe_pursuit_purpose()])")
			if(try_smash_door(D))
				return TRUE
		bot_log(src, "[D] didn't open - access denied, trying to hack it ([describe_pursuit_purpose()])")
		if(try_hack_door(D))
			return TRUE
		if(try_smash_door(D))
			return TRUE
		door_refused_for_good(D)
		return FALSE
		// Climbing (tables, racks, ...) is a MouseDrop_T (drag-yourself-onto-it) mechanic,
	// not attack_hand() - call the structure's own climb proc directly rather than
	// trying to simulate the drag. But only if the bot isn't already standing on a
	// climbable structure: /obj/structure/table/Move() (and friends) explicitly lets
	// a mover step off a table tile onto ANY neighbor, dense or not, with no climb
	// needed - so once up, walking across several adjacent tables is just ordinary
	// movement. Climbing again here would be a wasted ~2s do_mob() channel per tile.
	var/obj/structure/S = O
	if(istype(S) && S.climbable)
		// Only a table lets somebody stood on a table on to it (table/CanPass()): a crate in the way is climbed like any other. Waved through
		// as a table, an engineer who'd climbed over a toy box and a theatre table to an air alarm stood 8 minutes on the table, walking into
		// the toy box (Bot Shift blockers4 run8, Micah Pemberton).
		if(istype(S, /obj/structure/table) && (locate(/obj/structure/table) in get_turf(owner)))
			return TRUE
		// Armed: smash the table instead of climbing (a climb stuns and drops everything
		// held). Falls through to climbing if the swing does nothing.
		if(istype(S, /obj/structure/table) && has_strong_weapon() && destruction_allowed()) //calm bots climb instead
			var/obj/item/smasher = owner.get_active_held_item()
			if(!smasher || smasher.force < BOT_STRONG_FORCE)
				smasher = ready_fireaxe() || smasher
			if(smasher && smasher.force >= BOT_STRONG_FORCE)
				var/table_integrity = S.obj_integrity
				bot_log(src, "smashing [S] out of the way with [smasher]")
				use_item_on(smasher, S, TRUE)
				if(QDELETED(S) || !S.density || S.obj_integrity < table_integrity)
					return TRUE
				bot_log(src, "[smasher] isn't doing anything to [S] - climbing instead")
		bot_log(src, "climbing over [S]")
		// climb_structure() (structures.dm) stuns the climber for S.climb_stun ticks
		// right after a successful climb - and mob/living/update_mobility() (living.dm)
		// unconditionally calls drop_all_held_items() the instant MOBILITY_USE drops
		// out from a stun, dumping anything in a HAND (not worn - belt/pocket/back
		// items are untouched) straight onto the tile just climbed onto. This is a real
		// engine mechanic (a real player fumbles what's in their hands climbing too),
		// not a bug to route around - but a bot that gathered tools only to leave them
		// behind on a table forever, having no idea it dropped anything, absolutely is
		// one. Recover once the stun (and the MOBILITY_PICKUP it clears) has actually
		// worn off - see recover_dropped_tools().
		// Remember exactly what was in hand - recover_dropped_tools() used to only look for
		// "tool-shaped" items, so a fire axe (not a tool) dropped by the climb stun was
		// simply left behind on the table.
		var/list/held_before = list()
		for(var/obj/item/H in owner.held_items)
			held_before += H
		var/climbed = S.climb_structure(owner)
		// Wait out the climb stun RIGHT HERE and pick everything back up before the bot
		// takes another step. This used to be a delayed timer that gave up if the bot had
		// already wandered off - and the pursuit resumed walking the instant the stun
		// ended, so the timer always found the bot gone and the dropped screwdriver and
		// multitool were simply left on the floor of the captain's office.
		sleep(S.climb_stun + 2)
		var/waited_for_grip = 0
		while(!(owner.mobility_flags & MOBILITY_PICKUP) && waited_for_grip < BOT_CLIMB_GRIP_WAIT)
			sleep(2)
			waited_for_grip += 2
		recover_dropped_tools(get_turf(owner), held_before)
		// Not over it (a windoor on the table shut on its side, somebody stood on it): a failure to get past it like any other, three and the
		// walk is given up (handle_blocker_failure()). Counted as cleared, a Warden put behind Robotics' delivery desk climbed at the table
		// 76 times in 7 minutes, never getting on it (batch atl_after run2, Cam Oyelaran).
		if(!climbed)
			bot_log(src, "couldn't get over [S]")
			return FALSE
		return TRUE
	// A crate or a locker in the way: open, it's no obstacle (an open closet isn't dense), and that's how anybody gets past one. A
	// security officer that had climbed on to a table in a maintenance corner stood there for ten minutes, the crate between it
	// and the way out "cleared" 1528 times by trying to break it, which a calm bot never does.
	var/obj/structure/closet/C = O
	if(istype(C) && !C.opened && !C.locked && !C.welded && C.can_open(owner))
		bot_log(src, "opening [C] to get past it")
		human_pause(C)
		C.open(owner) //noted to shut after by open() (bot_knowledge.dm)
		if(!C.density)
			return TRUE
	// Something that could be moved out of the way (a locked locker, a canister, a fuel tank, a crate behind a crate): pushed along,
	// pulled back into a side passage, climbed (foundation/clear_way.dm).
	if(bot_movable_obstacle(O, owner) && clear_way_past(O))
		return TRUE
	// Anything else physically in the way (window, grille, windoor, machine, crate...): only broken
	// when the bot is in real danger, with the weapon that gets through fastest - carried, lying
	// nearby, or in a wall cabinet. See bot_breach.dm. This used to swing whatever was in hand,
	// calm or not, even when the pairing could never finish the job.
	return try_breach(O)

// A crowbar/jaws-of-life PRIES a door open - no access check, no wire-hacking do_after,
// no destruction - the real mechanic behind a door's "Apply crowbar." desc
// (try_to_crowbar(), door.dm/airlock.dm). An UNPOWERED, unlocked, unwelded airlock opens
// for ANY crowbar almost instantly (try_to_crowbar()'s own fallback for a dead door), but
// a POWERED one only yields to a force_opens = TRUE tool specifically - jaws of life
// (/obj/item/crowbar/power, crowbar.dm), not a plain crowbar - via a ~5s forced pry that
// risks a shock if the door happens to be electrified (same risk a real player takes).
// Locked (bolted) or welded doors refuse a crowbar outright regardless of power or tool
// (try_to_crowbar() bails immediately for both, airlock.dm) - not worth even attempting.
/// Pries a door open: a crowbar on a dead door, the jaws of life on a live one (no access check, no wires). TRUE if it opened or is opening. Never a bolted or welded one.
/datum/bot_brain/proc/try_pry_door(obj/machinery/door/D)
	if(D.locked || D.welded)
		return FALSE
	var/obj/item/crowbar/CB
	if(!D.hasPower())
		CB = find_or_transform_tool(/obj/item/crowbar) //dead door - any crowbar will do
	else
		CB = find_or_transform_tool(/obj/item/crowbar/power) //live door - only jaws of life forces it
	if(!CB)
		return FALSE
	bot_log(src, "prying [D] open with [CB] ([describe_pursuit_purpose()])")
	use_tool_on(CB, D) //a help-intent click: door/attackby() routes it to try_to_crowbar()
	. = !D.density || D.operating //operating = the pry worked and it's mid-animation; reading density alone reported that as a failure
	// Out on a ruin an old hand pulls a dead airlock shut again behind it, so the air in there stays in.
	if(. && istype(D, /obj/machinery/door/airlock) && !D.hasPower() && !is_station_level(D.z) && knows_ruin_air())
		door_to_shut = WEAKREF(D)
		door_to_shut_from = get_turf(owner)
		door_to_shut_until = world.time + 15 SECONDS

/datum/bot_brain
	/// A dead airlock on a ruin it pried open, to pull shut once it's through (shut_door_behind()), the side it came from, and how long it'll wait to be through.
	var/datum/weakref/door_to_shut
	var/turf/door_to_shut_from
	var/door_to_shut_until = 0

/// Through the dead airlock it pried open on a ruin: shut it again with the crowbar, from the far side. TRUE if it did.
/datum/bot_brain/proc/shut_door_behind()
	var/obj/machinery/door/airlock/D = door_to_shut?.resolve()
	if(!D || D.locked || D.welded || D.hasPower() || world.time > door_to_shut_until)
		door_to_shut = null
		return FALSE
	if(D.density)
		return FALSE //still swinging open, or somebody shut it already
	var/turf/here = get_turf(owner)
	if(here == get_turf(D) || here == door_to_shut_from || get_dist(here, door_to_shut_from) < 2)
		return FALSE //not through yet
	if(!owner.Adjacent(D))
		door_to_shut = null //went on past it
		return FALSE
	var/obj/item/crowbar/CB = find_or_transform_tool(/obj/item/crowbar)
	door_to_shut = null
	if(!CB)
		return FALSE
	bot_log(src, "pulling [D] shut behind me with [CB] to keep the air in")
	use_tool_on(CB, D)
	return TRUE

// An unpowered door with safety_mode (the arrivals dock airlocks; its examine text advertises "an
// emergency mechanism to open it with just your hands") opens from a plain bare-handed click:
// door/attack_hand() -> try_safety_unlock() -> a 15s do_after, then try_to_crowbar() with no tool.
// Bolted/welded ones refuse at the end of that wait, so the caller rules those out first.
/// Works a dead airlock's emergency release by hand (the arrivals airlocks': a 15 s do_after). TRUE if it opened. Not a live, bolted or welded door.
/datum/bot_brain/proc/try_safety_release(obj/machinery/door/D)
	if(!D.safety_mode || D.hasPower() || !D.density || D.locked || D.welded)
		return FALSE
	bot_log(src, "[D] has no power - working its emergency release by hand ([describe_pursuit_purpose()])")
	use_atom(D) //blocks through the do_after, the same way the wire-hack's do_afters do
	if(!QDELETED(D) && D.density && !D.operating)
		bot_log(src, "couldn't get [D]'s emergency release to open it")
		return FALSE
	return TRUE

// Bolted/welded airlocks don't open via attack_hand() no matter what access you
// have (airlock/open(): `if(operating || welded || locked) return FALSE`) - the real
// fix is wire-hacking: screwdriver the panel open, then pulse WIRE_BOLTS to unbolt
// and WIRE_OPEN to actually open it. wires.pulse(wire, user) is the same proc the
// real wire-panel UI calls per click, so this is the real hack, not a shortcut - it
// just skips needing to know the (possibly randomized) on-screen wire color/position,
// since pulse() takes the wire constant directly. Welded doors have no wire fix.
/datum/bot_brain
	/// When a doctor shut out of Security may next ask on the radio to be let in
	var/next_security_knock = 0

/// Somebody on Security up and about on this level to open a door
/proc/bot_security_standing(z)
	for(var/mob/living/carbon/human/H in GLOB.alive_mob_list)
		if(H.z == z && H.stat == CONSCIOUS && !H.handcuffed && (H.mind?.assigned_role in GLOB.security_positions))
			return TRUE
	return FALSE

/// Medical doesn't break into Security (the user's ruling, 2026-11-10): a doctor asks the AI or Security to open up, and waits. Only with
/// nobody left in Security to open a door does it let itself in. A doctor hacked the Courtroom and the Brig to get at prisoners, and left
/// both doors bolted open behind it.
/datum/bot_brain/proc/medical_kept_out_of(obj/machinery/door/D)
	if(!(work_role() in GLOB.medical_positions))
		return FALSE
	// Not somebody out on its crime or running from Security: the courtesy is a doctor's on a call. A traitor who'd killed the Head of Security
	// in his office and was shut in it (a dead door) "asked to be let in" with a doctor's line at every door out, each one failing a moment
	// later: 91 tool-fetch goals in 3 seconds (bm5_ev1 run9, Wren Gallagher). An undercover one on a doctor's errand, nothing done yet, is
	// still a doctor and still asks.
	if(up_to_no_good() || resists_arrest())
		return FALSE
	var/area/beyond = get_area(get_step(D, get_dir(owner, D))) || get_area(D)
	var/list/needs = list()
	if(islist(D.req_access))
		needs += D.req_access
	if(islist(D.req_one_access))
		needs += D.req_one_access
	// A maintenance door that wants a Brig card isn't Security's door: a doctor knocked on the radio at one in Fore Maintenance (capt1110)
	var/securitys = istype(beyond, /area/security) || istype(beyond, /area/ai_monitored/security)
	if(!securitys && (istype(beyond, /area/maintenance) || (!(ACCESS_SECURITY in needs) && !(ACCESS_BRIG in needs))))
		return FALSE
	if(!bot_security_standing(owner.z))
		return FALSE
	bot_log(src, "[D] is Security's - asking to be let in, not breaking in")
	if(world.time >= next_security_knock)
		next_security_knock = world.time + BOT_KNOCK_REST
		say_after_typing(pick(";AI, could you open the door to [beyond.name]? Doctor here, I've a patient in there.", ";Security, doctor at your door, [beyond.name]. Let me in?"))
	return TRUE

/// Wire-hacks a locked airlock the way a player does: gloves on, the panel open with a screwdriver, a multitool pulsed at the wires (bolts then open), the door held open by dropping its bolts. FALSE with no tools or on a welded door; leaves its tools put away.
/datum/bot_brain/proc/try_hack_door(obj/machinery/door/D)
	if(up_to_no_good())
		owner.bot_broke_in_at = world.time //bot_departments.dm
	if(D.welded)
		bot_log(src, "[D] is welded shut - can't fix that")
		return FALSE
	if(!istype(D, /obj/machinery/door/airlock) || !D.wires)
		bot_log(src, "[D] is locked and I don't know how to hack it")
		return FALSE
	var/obj/machinery/door/airlock/A = D

	// airlock/attackby() (airlock.dm) shocks on ANY interaction with a powered airlock
	// (isElectrified() check right at the top, before any tool-specific logic even
	// runs) - a real electrician puts insulated gloves on before ever touching a live
	// panel, not after getting zapped once. Cheap and harmless if there's nothing to
	// equip or nothing to protect against (unpowered door, or gloves already on).
	equip_insulated_gloves()

	// Command/security-tier airlocks (security_level > 0, set on
	// /obj/machinery/door/airlock/command etc.) armor their wires behind layers of
	// grille/plasteel/metal shielding - the wires aren't reachable at all until that's
	// physically stripped off, in order, each layer with its own specific tool. Do that
	// first if needed; strip_airlock_security() also opens the panel with a screwdriver.
	if(A.security_level)
		if(!strip_airlock_security(A))
			return FALSE

	// find_or_transform_tool(), not find_carried_tool() directly - a screwdriver/power
	// held in its WRENCH form (wrench/power) wouldn't match a plain screwdriver-type
	// locate(), even though it's one attack_self() click away from being one (see
	// GLOB.bot_tool_transform_pairs, bot_items.dm).
	var/obj/item/screwdriver/sd = find_or_transform_tool(/obj/item/screwdriver)
	var/obj/item/multitool/mt = find_carried_tool(/obj/item/multitool)
	if(!sd || !mt)
		bot_log(src, "[A] is locked - need a screwdriver and multitool to hack it")
		return FALSE
	if(!A.panel_open)
		use_item_on(sd, A)
	if(!A.panel_open)
		bot_log(src, "couldn't get [A]'s panel open")
		return FALSE
	bot_log(src, "hacking [A]'s wiring")
	// Actually pick the multitool up and take a moment with it - the wires were pulsed
	// straight from the datum with the multitool never leaving the bot's pocket, so
	// nothing visibly happened and the door just opened.
	// The screwdriver put away and the multitool drawn a beat apart (ready_in_hand() paced), not in one instant: set_door's door work was 34
	// instant_swaps in a 12-shift batch (bm8a)
	if(!ready_in_hand(mt, TRUE))
		bot_log(src, "couldn't get a grip on the multitool")
		return FALSE
	owner.visible_message("<span class='notice'>[owner] pulses [A]'s wires with [mt].</span>", "<span class='notice'>You pulse [A]'s wires with [mt].</span>")
	playsound(A, 'sound/items/screwdriver2.ogg', 40, TRUE)
	if(!do_after(owner, 20, target = A))
		bot_log(src, "got interrupted hacking [A]")
		return FALSE
	// WIRE_BOLTS's pulse handler (datums/wires/airlock.dm) TOGGLES the bolts - `if(!A.
	// locked) A.bolt() else A.unbolt()` - it does NOT unconditionally unbolt. Pulsing
	// it unconditionally here, on a door that was only closed because of a plain
	// access check (locked == FALSE, never actually bolted), WRONGLY engaged the
	// bolts instead - and airlock/open() (airlock.dm) refuses outright whenever
	// `locked` is true (`if(operating || welded || locked) return FALSE`), regardless
	// of the WIRE_OPEN pulse that immediately followed. That's exactly the "shows
	// locked/bolted but the bot walks through anyway" bug: the FIRST hack attempt on
	// an unbolted door accidentally bolted it and failed to open, and only the retry
	// (finding it now genuinely locked) correctly unbolted and opened it - a real
	// state, just reached by a wasted, confusing extra cycle. Only pulse it when the
	// door is ACTUALLY bolted and needs unbolting; never toggle blind.
	if(A.locked)
		A.wires.pulse(WIRE_BOLTS, owner)
	var/was_dense = A.density
	var/was_operating = A.operating
	// Open it through the door's normal open() (what a click on a door with access ends
	// up calling) instead of the WIRE_OPEN pulse handler: the pulse path left the door
	// "operating" with its icon never switched to the opening frames, so it opened with
	// no animation at all. The multitool use itself (held, visible, timed) is unchanged.
	A.open()
	bot_log_verbose(src, "opened [A] ([A.type]): before density=[was_dense] operating=[was_operating]; immediately after: density=[A.density] operating=[A.operating] icon_state=[A.icon_state]")
	// Let the airlock's own open() run its animation/sleeps before doing anything else,
	// and record what actually happened so a "pulsed but nothing visible" report can be
	// checked against real state instead of guessed at.
	sleep(2)
	bot_log_verbose(src, "after open pulse on [A]: was_dense=[was_dense] density=[A.density] operating=[A.operating] locked=[A.locked] powered=[A.hasPower()] open_wire_cut=[A.wires.is_cut(WIRE_OPEN)] emagged=[!!(A.obj_flags & EMAGGED)] icon_state=[A.icon_state]")
	var/waited = 0
	while(A.operating && waited < 20)
		sleep(1)
		waited++
	// Drop the bolts so the door stays open behind us (autoclose can't close a bolted
	// door) - a hacked door that shuts again means hacking it all over again on the way
	// back out, and pulsing WIRE_BOLTS on an OPEN, unbolted door bolts it (the handler
	// toggles).
	if(!A.density && !A.locked && A.hasPower() && !A.wires.is_cut(WIRE_BOLTS))
		bot_log(src, "dropping [A]'s bolts so it stays open")
		A.wires.pulse(WIRE_BOLTS, owner)
	// Screwdriver and multitool are done being useful here - put them away rather
	// than leaving them in hand where they'd contend with (and drop) whatever the
	// NEXT step needs, same reasoning as strip_airlock_security()'s tool handling.
	// stow_or_drop(), not stow_item() directly - see free_hand_for()'s comment for why
	// a bare stow_item() can report success without actually freeing the hand.
	stow_or_drop(sd)
	stow_or_drop(mt)
	recover_set_down_items()
	return TRUE

// A carried welder that's nearly out of fuel - stripping one shielded airlock burns
// roughly 6-8 units, and an empty welder silently blocks every shielded door after it.
/// Whether the welder it carries has less than `threshold` fuel (the default is what stripping a shielded airlock takes).
/datum/bot_brain/proc/welder_needs_fuel(threshold = BOT_STRIP_FUEL)
	var/obj/item/weldingtool/W = find_carried_tool(/obj/item/weldingtool)
	return W && W.get_fuel() < threshold

// Hack-vs-smash decision for a door that refused to open. Smashing is only possible when
// the carried weapon clears the door's damage_deflection (the wielded fire axe's 24 beats
// a plain airlock's 21 but never a reinforced one's 30), and it's preferred over the
// hack when the hack would be costly: a shielded airlock's strip burns welding fuel, so
// with the welder low it's better to just axe a smashable door than to trek to a tank.
/// Whether to smash a door that won't open rather than hack it: only with a weapon that gets through the door's armour, and when there is nothing to hack it with or the welder is too low to strip a shielded one.
/datum/bot_brain/proc/should_smash_instead(obj/machinery/door/D)
	if(!has_strong_weapon())
		return FALSE
	var/weapon_force = BOT_FIREAXE_FORCE //the axe it would take up
	var/obj/item/held = owner.get_active_held_item()
	if(held && held.force >= BOT_STRONG_FORCE)
		weapon_force = held.force
	if(weapon_force < D.damage_deflection)
		return FALSE
	var/obj/machinery/door/airlock/A = D
	if(!istype(A) || !A.wires)
		return TRUE //nothing to hack it with anyway
	if(A.security_level && welder_needs_fuel(BOT_STRIP_FUEL))
		return TRUE
	return FALSE

// True if the bot carries everything strip_airlock_security() needs for shielded airlocks.
// The welder must actually have fuel: a route planned through shielded doors with an
// empty welder is what sent the bot toward the fuel tank THROUGH the Bridge doors it
// couldn't strip.
// can_eventually_provide_tool() (below) for wirecutters/crowbar specifically, not
// find_carried_tool() - they're the SAME physical "jaws of life" tool (crowbar/power
// <-> wirecutters/power, see GLOB.bot_tool_transform_pairs), so the bot can never carry
// both forms at once. Requiring both PRESENT here would be checking for something
// impossible whenever the CE's actual tool is the transforming pair.
/// Whether it has, or can make, everything strip_airlock_security() needs, and a welder with fuel in it.
/datum/bot_brain/proc/can_strip_security()
	var/obj/item/weldingtool/W = find_carried_tool(/obj/item/weldingtool)
	return can_eventually_provide_tool(/obj/item/screwdriver) && can_eventually_provide_tool(/obj/item/wirecutters) 		&& W && W.get_fuel() >= 6 && can_eventually_provide_tool(/obj/item/crowbar)

// Items free_hand_for()/stow_or_drop() had to set on the ground because there was nowhere
// to stow them (a bulky fire axe won't fit a backpack). Nothing ever went back for them -
// the bot hacked a door with the axe set down beside it, walked off, and later stood at
// the captain's locker "holding nothing". Pick up whatever is still lying within reach.
/// Picks back up what it set down within reach for a job (free_hand_for(), stow_or_drop()) and gets the axe wielded again. Sleeps.
/datum/bot_brain/proc/recover_set_down_items()
	if(!set_down_items || !set_down_items.len)
		return
	for(var/obj/item/I in set_down_items.Copy())
		if(QDELETED(I) || !isturf(I.loc))
			LAZYREMOVE(set_down_items, I)
			continue
		if(get_turf(owner) != I.loc && !owner.Adjacent(I))
			continue
		if(try_pickup_target(I)) //sleeps, and another call can have emptied the list by the time it's back
			LAZYREMOVE(set_down_items, I)
			bot_log(src, "picked [I] back up")
	UNSETEMPTY(set_down_items)
	if(has_strong_weapon())
		ready_fireaxe()

// True if the bot is already holding something that can smash a door/locker (force>=20
// in a hand) or is carrying a fire axe it could wield.
/// A weapon in a hand that could smash a door (force BOT_STRONG_FORCE or more) or a fire axe it carries.
/datum/bot_brain/proc/has_strong_weapon()
	var/obj/item/A = owner.get_active_held_item()
	var/obj/item/B = owner.get_inactive_held_item()
	if((A && A.force >= BOT_STRONG_FORCE) || (B && B.force >= BOT_STRONG_FORCE))
		return TRUE
	return !!find_carried_tool(/obj/item/twohanded/fireaxe)

/datum/bot_brain
	/// Route searches as if it carried a screwdriver and a multitool: a raid picks what to break in for before it fetches them (could_break_in_to(), bot_departments.dm)
	var/pathing_assume_hack_kit = FALSE
	/// What it could force a shut door with (update_door_means()), worked out once a tick and goal: the route searches ask at every door
	var/door_means_time = -1
	var/datum/bot_goal/door_means_goal
	var/door_means_hack = FALSE
	var/door_means_strip = FALSE
	var/door_means_pry = FALSE
	var/door_means_emag = FALSE
	var/door_means_force = 0

/// What it carries that forces a door its ID doesn't open: the wires (screwdriver and multitool; the shielding kit for a command door), the jaws
/// of life, a traitor's card, and the heaviest thing it could swing (try_smash_door()).
/datum/bot_brain/proc/update_door_means()
	if(door_means_time == world.time && door_means_goal == current_goal)
		return
	door_means_time = world.time
	door_means_goal = current_goal
	door_means_hack = can_eventually_provide_tool(/obj/item/screwdriver) && !!find_carried_tool(/obj/item/multitool)
	door_means_strip = can_strip_security()
	door_means_pry = can_eventually_provide_tool(/obj/item/crowbar/power)
	door_means_emag = !!emag_for_doors()
	var/force = 0
	for(var/obj/item/I in owner.held_items)
		if(I.force >= BOT_STRONG_FORCE)
			force = max(force, I.force)
	if(find_carried_tool(/obj/item/twohanded/fireaxe))
		force = max(force, BOT_FIREAXE_FORCE)
	door_means_force = force

/// The means it has, for reach_rules(): a route found with one set doesn't hold for another.
/datum/bot_brain/proc/door_forcing_key()
	if(QDELETED(owner))
		return ""
	update_door_means()
	return "[pathing_assume_hack_kit][door_means_hack][door_means_strip][door_means_pry][door_means_emag][door_means_force]"

/// Whether a shut, powered, unbolted airlock that its ID doesn't open could be got through when it gets there on a walk off the books
/// (clear_one_blocker()): a button or the armory (the door's own CanAStarPass(), bot_doors.dm), the jaws of life, a traitor's card, the wires
/// (the shielding stripped first on a command door), or something heavy enough to break it. The route search off the books
/// (bot_reachable_permissive()) planned through every such door without asking, and walked bots across the station to doors they had nothing
/// to open with, where they gave up at the first buzz (door_refused_for_good()): 257 of the 474 door give-ups in 12 Bot Shifts (mule3),
/// "nothing strong enough in hand to smash" Engineering Maintenance, Power Storage, the Brig.
/datum/bot_brain/proc/could_force_door(obj/machinery/door/airlock/A, ID, to_dir)
	if(A.CanAStarPass(ID, to_dir, owner))
		return TRUE
	update_door_means()
	if(door_means_pry)
		return TRUE
	if(door_means_emag && !(A.obj_flags & EMAGGED) && (!istype(A, /obj/machinery/door/airlock/external) || op_team))
		return TRUE
	if(A.wires && (door_means_hack || pathing_assume_hack_kit) && (!A.security_level || door_means_strip))
		return TRUE
	return door_means_force >= max(BOT_STRONG_FORCE, A.damage_deflection)

// Gets a carried fire axe into the ACTIVE hand and two-hand wielded (force 24; unwielded
// it's only 5, useless for smashing). wield() (twohanded.dm) needs the other hand empty.
// Anything that stows/holds other tools afterwards (use_item_on() frees hands) can
// unwield it, so callers about to swing call this again rather than assuming it stuck.
// Returns the wielded axe, or null if there's none carried / it couldn't be wielded.
/// Gets a carried two-hander (the fire axe) into the active hand, wielded, the other hand clear. Returns it wielded, or null if it couldn't.
/datum/bot_brain/proc/ready_fireaxe(obj/item/twohanded/F)
	if(!F) //any other two-hander it's given (a spear, goals/crafting.dm) is wielded the same way
		F = find_carried_tool(/obj/item/twohanded/fireaxe)
	if(!F || QDELETED(F))
		return null
	if(F.wielded && owner.get_active_held_item() == F)
		return F
	// Start from a known state: axe unwielded (releases the second grip / offhand item).
	if(F.wielded)
		F.unwield(owner, FALSE)
	// Clear everything ELSE out of the hands one item at a time with the verified
	// stow-or-set-down (stow_or_drop() tracks what it drops so it gets picked up again).
	for(var/obj/item/I in owner.held_items)
		if(I != F && !istype(I, /obj/item/twohanded/offhand))
			stow_or_drop(I)
	// Get the axe itself into a hand. put_in_hand() never clears the slot an item was
	// already equipped in (same trap as the PDA on the belt slot), so take it off first.
	if(!(F in owner.held_items))
		if(F.loc == owner)
			owner.temporarilyRemoveItemFromInventory(F, TRUE)
		if(!owner.put_in_hands(F))
			bot_log_verbose(src, "ready_fireaxe: couldn't get [F] into a hand (loc=[F.loc])")
			return null
	// It has to be in the ACTIVE hand to be swung.
	if(owner.get_active_held_item() != F)
		owner.swap_hand(owner.get_held_index_of_item(F))
	if(owner.get_inactive_held_item() && !istype(owner.get_inactive_held_item(), /obj/item/twohanded/offhand))
		stow_or_drop(owner.get_inactive_held_item())
	if(!F.wielded)
		F.wield(owner)
	if(!F.wielded)
		bot_log_verbose(src, "ready_fireaxe: couldn't wield [F] (active=[owner.get_active_held_item()], inactive=[owner.get_inactive_held_item()], arms=[owner.get_num_arms()])")
	return F.wielded ? F : null

// Last resort for a door that can't be wire-hacked through (no tools, or a
// security-shielded door the bot can't fully strip) - just smash it, the same generic
// verified-progress pattern clear_one_blocker() already uses for windows/other
// obstacles: one swing per call (naturally repeats on the next obstruction check as
// movement retries), only claims success if obj_integrity actually dropped or the door
// gave way, so a weapon that can't hurt it gets routed through handle_blocker_failure()'s
// real blacklist instead of endlessly bashing something that'll never budge. force>=20
// matches brute_force's own threshold for the captain's locker itself (attack_until_
// broken, acquire_captains_id.dm) - a fireaxe and similar are well above that.
/// One swing at a door with a strong weapon (the axe is got ready first). TRUE if the door took damage or gave way; a weapon that does nothing is a failure for handle_blocker_failure().
/datum/bot_brain/proc/try_smash_door(obj/machinery/door/D)
	var/obj/item/weapon = owner.get_active_held_item() || owner.get_inactive_held_item()
	if(!weapon || weapon.force < BOT_STRONG_FORCE)
		weapon = ready_fireaxe() || weapon
	if(!weapon || weapon.force < BOT_STRONG_FORCE)
		bot_log(src, "nothing strong enough in hand to smash [D] (holding [weapon ? weapon : "nothing"])")
		return FALSE
	var/integrity_before = D.obj_integrity
	bot_log(src, "smashing through [D] with [weapon]")
	use_item_on(weapon, D, TRUE)
	if(QDELETED(D) || !D.density || D.obj_integrity < integrity_before)
		stuck_repeat_count = 0
		last_stuck_turf = null
		failed_blocker_count = 0
		return TRUE
	bot_log(src, "[weapon] isn't doing anything to [D]")
	return FALSE

// See clear_one_blocker()'s climb branch: a climb can drop everything held in hand
// (not worn) right onto the tile just climbed onto, via the engine's own
// stun-clears-MOBILITY_USE-clears-held-items chain. Scheduled to fire once climb_stun
// has actually worn off, so MOBILITY_PICKUP is back before trying to pick anything up.
/// After a climb's stun dropped what was in its hands on the far side: picks the tools and what it held back up off the tile it landed on, and gets the axe wielded again.
/datum/bot_brain/proc/recover_dropped_tools(turf/where, list/held_before)
	if(!where || QDELETED(owner) || !(owner.mobility_flags & MOBILITY_PICKUP))
		return
	// Only bother if the bot is still there (or right next to it) - if it's already
	// moved on by the time this fires, whatever's on that tile isn't worth a detour;
	// on_stuck_timeout()/try_clear_obstruction() will pick up anything genuinely in the
	// way later, and find_tool_goal() will find it again during ordinary wandering.
	if(get_turf(owner) != where && !owner.Adjacent(where))
		return
	for(var/obj/item/I in where)
		if(!(I in held_before) && !is_tool_or_toolbox(I))
			continue
		if(try_pickup_target(I))
			bot_log(src, "picking [I] back up after climbing")
	// A dropped fire axe comes back unwielded (force 5) - get it back into a two-handed
	// grip so the next door/locker swing isn't wasted.
	if(has_strong_weapon())
		ready_fireaxe()

// Strips a shielded airlock's security layers in the exact order/tool a real player
// needs (code/game/machinery/doors/airlock.dm's attackby() security_level switch):
// wirecutters slice the outer grille, welder burns through each plasteel/metal layer,
// crowbar pries off each sliced layer - alternating welder/crowbar twice for the
// full PLASTEEL tier. wires.pulse() itself doesn't actually check security_level (it's
// only enforced through the UI's attempt_wire_interaction() gate), so this could be
// skipped outright - deliberately not doing that: the goal is a bot that hacks a door
// the way a real player physically would, not one that exploits an engine shortcut.
/// Takes a shielded airlock's layers off in the order its tools go (wirecutters, welder, crowbar), the welder lit for it and put out after. TRUE once none is left. Leaves its tools put away.
/datum/bot_brain/proc/strip_airlock_security(obj/machinery/door/airlock/A)
	var/obj/item/weldingtool/wt = find_carried_tool(/obj/item/weldingtool)
	// NOT pre-fetched fixed locals for screwdriver/crowbar/wirecutters, unlike wt above -
	// screwdriver/power and wrench/power are ALSO the same physical tool as each other
	// (just a different pair than crowbar/wirecutters), so the guard below has to ask
	// "could I produce a screwdriver" rather than "do I already have one", and the panel
	// step needs the actual transform performed right before it's used, not assumed from
	// a stale pre-fetch. crowbar/wirecutters themselves are looked up fresh inside the
	// loop instead of as fixed locals - the loop needs to actively SWITCH which form
	// it's in partway through (layers 2/4 need the crowbar head, layer 6 needs the
	// wirecutters head), and a fixed reference grabbed once up front would go stale the
	// instant the tool transforms into the other form (attack_self() qdel()s the old
	// object).
	if(!can_eventually_provide_tool(/obj/item/screwdriver) || !wt || !can_eventually_provide_tool(/obj/item/wirecutters) || !can_eventually_provide_tool(/obj/item/crowbar))
		bot_log(src, "[A]'s wiring is shielded - need a screwdriver, wirecutters, welder and crowbar to strip it")
		return FALSE
	if(!wt.get_fuel())
		bot_log(src, "[A]'s wiring is shielded - my welder is out of fuel")
		return FALSE

	if(!A.panel_open)
		use_item_on(find_or_transform_tool(/obj/item/screwdriver), A)
	if(!A.panel_open)
		bot_log(src, "couldn't get [A]'s panel open")
		return FALSE

	equip_welding_eye_protection()

	// Every TOOL_WELDER branch in attackby() (airlock.dm) gates on tool_start_check(),
	// which requires isOn() - a welder that's still switched off just silently does
	// nothing (no message, no progress, no error) when clicked, which is exactly the
	// "shielding never budges" stall this used to hit. attack_self() is the same
	// toggle a real player's click activates - switch it on once before starting, not
	// before every individual cut, same as a person would. The actual multi-second
	// "wait for it to finish" already happens for free: use_tool() (items.dm) blocks
	// on do_after() internally, so a normal synchronous call here already waits out the
	// full weld before returning - nothing extra needed for that part.
	if(!wt.isOn())
		toggle_in_hand(wt)
	if(!wt.isOn())
		bot_log(src, "couldn't get [wt] lit - is it out of fuel?")
		return FALSE

	bot_log(src, "stripping [A]'s security shielding")
	bot_log_verbose(src, "strip_airlock_security: security_level=[A.security_level], panel_open=[A.panel_open], welder fuel=[wt.get_fuel()], gloves=[owner.gloves] (siemens=[owner.gloves ? "[owner.gloves:siemens_coefficient]" : "none"])")
	// airlock.dm's AIRLOCK_SECURITY_* defines are #undef'd at the end of that file (its
	// own convention for every local define), so they're not visible here - these are
	// the same values by their meaning, per that file's attackby() security_level
	// switch and its own comment table: 1=metal(welder), 2=plasteel inner sliced
	// (crowbar), 3=plasteel inner(welder), 4=plasteel outer sliced(crowbar),
	// 5=plasteel outer(welder), 6=plasteel/max security(wirecutters, then repeats
	// down through 5-1 as each layer comes off).
	var/stall_guard = 0
	while(A.security_level && stall_guard < 8)
		stall_guard++
		var/before_level = A.security_level
		var/obj/item/needed
		switch(A.security_level)
			if(1, 3, 5) // metal, or a plasteel layer with its outer slice already cut - weld it
				needed = wt
			if(2, 4) // a plasteel layer already welded through - crowbar the sliced piece off
				needed = find_or_transform_tool(/obj/item/crowbar)
			if(6) // max security - cut the outer grille first
				needed = find_or_transform_tool(/obj/item/wirecutters)
		// This sequence rotates through THREE different tools (weld, pry, cut) across
		// its steps - use_item_on() (bot_items.dm) already frees a hand for whichever
		// one this step actually needs before pulling it out, verifying the hand
		// genuinely came free (real storage, or a real ground-drop as last resort)
		// rather than trusting a stow that silently no-op'd because there was nowhere
		// to put it - see free_hand_for()'s comment for exactly what that used to break.
		use_item_on(needed, A)
		if(A.security_level == before_level)
			// airlock/attackby() (airlock.dm) can also shock on a powered-door
			// interaction (isElectrified() check right at the top, and again
			// specifically for the PLASTEEL grille cut) - a shock that lands stuns the
			// bot, and a stun clears MOBILITY_USE, dropping everything held in hand
			// (living.dm's update_mobility(), same mechanic climbing hits - see
			// recover_dropped_tools()). Insulated gloves (equip_insulated_gloves())
			// should prevent that, but this still checks for it directly rather than
			// assuming - a transient setback like that is worth a retry, not giving up
			// the whole job over one bad tick.
			if(owner.IsStun() || owner.IsKnockdown() || owner.stat != CONSCIOUS)
				bot_log(src, "got knocked around trying to strip [A]'s shielding - will try again")
			else
				bot_log(src, "couldn't strip any more of [A]'s shielding")
			if(wt.isOn())
				toggle_in_hand(wt)
			// Put EVERYTHING away, not just the welder - whichever of wt/(the jaws tool,
			// in whichever of its two forms) is currently in hand from this attempt
			// would otherwise sit there and immediately contend with the next tool
			// try_hack_door()'s screwdriver/multitool step needs right after this
			// returns, same hand-contention problem this whole proc already exists to
			// avoid mid-loop. stow_or_drop() (not stow_item() directly) because a bare
			// stow_item() can report "success" without actually freeing anything - see
			// free_hand_for()'s comment for why. Only one of crowbar/wirecutters is ever
			// actually carried at a time now (see the loop above), so only one of these
			// two calls will ever find anything to do.
			stow_or_drop(wt)
			stow_or_drop(find_carried_tool(/obj/item/wirecutters))
			stow_or_drop(find_carried_tool(/obj/item/crowbar))
			return FALSE
	// Switch it back off and put everything away properly when done, same as a real
	// player would rather than walking around with a lit torch (burning fuel for no
	// reason) or a fistful of tools they're finished with - and, critically, a stowed
	// tool (belt/pocket) can't be knocked out of a hand by a LATER stun the way one
	// left sitting in hand could, and won't contend with whatever try_hack_door()'s
	// screwdriver/multitool step needs a free hand for right after this returns.
	if(wt.isOn())
		toggle_in_hand(wt)
	stow_or_drop(wt)
	stow_or_drop(find_carried_tool(/obj/item/wirecutters))
	stow_or_drop(find_carried_tool(/obj/item/crowbar))
	if(A.security_level)
		bot_log(src, "giving up stripping [A]'s shielding - taking too many attempts")
		return FALSE
	bot_log(src, "[A]'s shielding is stripped")
	return TRUE

// Equips W into `slot`, displacing whatever's already there first if it isn't W itself.
// equip_to_slot_if_possible() (mob.dm) refuses outright the instant the target slot is
// occupied at all (mob_can_equip() fails) - it never unequips the incumbent, because a
// real click-driven equip always goes hand-first. Every slot this AI puts something
// into can plausibly start occupied already (default job-outfit shoes sitting in FEET
// before magboots, a starting mask, a starting glove, wear_id itself) - silently
// no-opping on ALL of those is exactly what left a bot fully "gathering" EVA gear in
// its logs while its feet stayed in plain shoes the whole time, with is_eva_ready()
// (gear_up_eva.dm) never turning true and no error anywhere to say why. Generalizes the
// one-off pattern equip_insulated_gloves() and wear_pda_in_id_slot() (below) each used
// to reinvent for their own single slot - every equip in this module should go through
// this instead of calling equip_to_slot_if_possible() directly.
/// Puts W on in `slot`, what was in that slot going in the bag first. Every equip goes through this: equip_to_slot_if_possible() refuses a slot that's taken.
/datum/bot_brain/proc/equip_displacing(obj/item/W, slot)
	if(on_another(W))
		return FALSE
	swap_out_worn(owner.get_item_by_slot(slot), W) //bot_human.dm - into the bag, not onto the floor
	return owner.equip_to_slot_if_possible(W, slot, FALSE, TRUE, TRUE)

// Frees up the ID slot for the toolbelt fetch onward - not a tool itself, just good
// housekeeping a real crewmember does once, early. /obj/item/pda/GetID() returns
// whatever ID is inserted into it, and get_idcard() (human_helpers.dm) already checks
// wear_id.GetID() as one of its lookup tiers - so a PDA worn in the ID slot with a card
// inside it is already a fully-supported, transparent stand-in everywhere access gets
// checked, no special-casing needed on this AI's end. Paced across two ticks (insert,
// pause, then wear) rather than both in the same instant, matching how every other
// multi-action sequence in this file reads as a person doing one thing at a time
// instead of an instant swap.
/// Puts its own ID card into a PDA it carries to save a hand's worth of room; the PDA goes on the ID slot a click later (wear_pda_in_id_slot()). TRUE if it started.
/datum/bot_brain/proc/consolidate_id_into_pda()
	var/obj/item/card/id/id_card = owner.get_idcard(TRUE)
	if(!id_card || istype(id_card.loc, /obj/item/pda))
		return FALSE //no card carried, or already done
	// Not the card it's just got out for a machine. A miner's went into its PDA between the clicks at the mining vendor, the buy failed,
	// and it went down to Lavaland with no jaunter (Bot Shift batch real_b89_hierophant run2, Alex Reyes).
	if(world.time < card_out_at + 10 SECONDS && (id_card in owner.held_items))
		return FALSE
	if(id_card.registered_name != owner.real_name)
		return FALSE //somebody else's in its hand: the HoP's PDA swallowed a cargo technician's card left for an access change (bm3_setK run2),
		//the console then never found it, and the technician went the rest of the shift locked out of the cargo bay
	var/obj/item/pda/pda = locate(/obj/item/pda) in owner
	if(!pda || pda.id)
		return FALSE //no PDA carried, or its slot's already got a card in it
	bot_log(src, "putting [id_card] into [pda] to save space")
	if(!pda.id_check(owner, id_card))
		return FALSE
	addtimer(CALLBACK(src, PROC_REF(wear_pda_in_id_slot), pda), CLICK_CD_MELEE)
	return TRUE

/// Puts a PDA with an ID in it on the ID slot, out of the hand it was in (consolidate_id_into_pda()).
/datum/bot_brain/proc/wear_pda_in_id_slot(obj/item/pda/pda)
	if(QDELETED(pda) || QDELETED(owner) || !pda.id)
		return //something changed its mind in the meantime (id got pulled back out, etc)
	// The PDA can spawn already worn somewhere else entirely (a pocket, or the belt slot
	// itself depending on loadout) - equip_displacing() below only ever clears the
	// TARGET slot (ID), not wherever the item currently sits, so calling it directly on
	// an already-equipped item would leave it DOUBLE-referenced (e.g. owner.belt AND
	// owner.wear_id both pointing at the same PDA at once) - exactly the "still shows up
	// on the belt slot too" bug. Properly unequip it first unless it's already
	// free-standing in a hand or on the ground.
	if(owner.get_active_held_item() != pda && owner.get_inactive_held_item() != pda && !isturf(pda.loc))
		owner.temporarilyRemoveItemFromInventory(pda)
	// Target ITEM_SLOT_ID specifically rather than equip_to_appropriate_slot() (which
	// tries a whole priority list, and a PDA also declares ITEM_SLOT_BELT valid) - and
	// verify against wear_id directly below rather than trusting a return value, so this
	// can't silently claim success after landing on the belt instead.
	equip_displacing(pda, ITEM_SLOT_ID)
	if(owner.wear_id == pda)
		bot_log(src, "wearing [pda] in my ID slot")
	else
		bot_log(src, "couldn't get [pda] onto my ID slot (currently in [pda.loc] - wear_id is [owner.wear_id])")

// A welder flashes the user's eyes every use (weldingtool.dm's tool_start_check()) -
// a real player wears goggles/a welding mask first. Non-blocking: if the bot isn't
// carrying eye protection, it just welds unprotected rather than giving up the hack.
/// Puts on welding goggles or a welding mask it carries before the welder is lit. Welds without if it has none.
/datum/bot_brain/proc/equip_welding_eye_protection()
	if(owner.get_eye_protection() > 0)
		return
	var/obj/item/protection = locate(/obj/item/clothing/glasses/welding) in owner
	if(!protection)
		protection = locate(/obj/item/clothing/head/welding) in owner
	if(protection)
		bot_log(src, "putting on [protection] before welding")
		// equip_to_best_slot() (inventory.dm) only works on the mob's ACTIVE held
		// item (same restriction find_carried_tool()'s comment covers) - if these
		// goggles are sitting in a pocket rather than in-hand, that call silently did
		// nothing. equip_to_appropriate_slot() has no such requirement.
		owner.equip_to_appropriate_slot(protection)

// airlock/attackby() (airlock.dm) shocks on ANY interaction with a powered airlock
// before any tool-specific logic even runs (isElectrified() check right at the top),
// and calls it out again specifically when cutting the PLASTEEL layer's grille with
// wirecutters. electrocute_mob() (power.dm) skips the shock entirely if the wearer's
// gloves have siemens_coefficient == 0 - insulated gloves - so put a pair on before any
// hands-on interaction with a locked airlock, exactly like a real electrician would
// before ever touching a live panel. Non-blocking, same philosophy as the welding
// goggles above: if none are carried, it just risks the shock rather than giving up.
/// Puts on insulated gloves it carries before it touches a live airlock's panel. Takes the shock if it has none.
/datum/bot_brain/proc/equip_insulated_gloves()
	if(owner.gloves)
		var/obj/item/clothing/gloves/G = owner.gloves
		if(G.siemens_coefficient <= 0)
			return //already wearing something insulated
	var/obj/item/clothing/gloves/gloves = find_carried_tool(/obj/item/clothing/gloves/color/yellow) || find_carried_tool(/obj/item/clothing/gloves/chief_engineer)
	if(!gloves)
		return
	bot_log(src, "putting on [gloves] before touching live wiring")
	equip_displacing(gloves, ITEM_SLOT_GLOVES)

/// Open space or next to no air on a side of this door other than the one the bot is on.
/proc/bot_door_opens_on_vacuum(obj/machinery/door/D, turf/from)
	var/turf/doorway = get_turf(D)
	if(!doorway)
		return FALSE
	for(var/d in GLOB.cardinals)
		var/turf/open/T = get_step(doorway, d)
		if(!istype(T) || T == from)
			continue
		if(isspaceturf(T))
			return TRUE
		if(T.seal_shut())
			continue //another shut door's tile: it shares air with one side at most (door_seals.dm), so no vacuum comes in through it - at worst a pocket hanging off this doorway
		var/datum/gas_mixture/air = T.return_air()
		if(air && air.return_pressure() < HAZARD_LOW_PRESSURE)
			return TRUE
	return FALSE

// `locate(type) in owner` only ever searches owner's DIRECT contents - one level. That
// was fine when a tool could only ever end up loose in a hand or worn directly, but
// stow_item() (above) now also deposits tools into a worn toolbelt/backpack via
// COMSIG_TRY_STORAGE_INSERT - one level deeper than owner's own contents - so a tool
// genuinely on the bot, just inside its toolbelt, was invisible to every "do I have X"
// check in this file, ensure_tools (acquire_captains_id.dm), and pick_reachable()
// (goals/acquire_tool.dm). That's what caused a bot to visibly pick up every missing
// tool and then immediately report them all still missing - it wasn't lying, it just
// wasn't looking inside its own belt. Checks owner directly first (the common case,
// no extra cost), then one level into any storage container on the mob.
/// What each kind of job had it take out at the spot: goal type -> item type (note_drawn_at_work()).
/datum/bot_brain/var/list/tool_for_job
/// The goal it last took a tool out on the way for (draw_on_the_way()), once a walk.
/datum/bot_brain/var/datum/bot_goal/drew_on_the_way_for

/// Something taken out of the bag or off the belt at the job's spot. The next job of the kind, it comes out on the way (draw_on_the_way()).
/datum/bot_brain/proc/note_drawn_at_work(obj/item/I, from_where)
	if(!current_goal || pursuing_kind || !(findtext(from_where, "carried:") == 1 || from_where == "worn"))
		return
	if(istype(I, /obj/item/clothing) || istype(I, /obj/item/card) || istype(I, /obj/item/reagent_containers/food))
		return
	var/turf/there = get_turf(current_goal.target)
	if(!there || get_dist(owner, there) > 1)
		return
	LAZYSET(tool_for_job, current_goal.type, I.type)

/// Walking to a job, a few tiles short of it, the tool that kind of job wanted last time comes out of the bag. A player has the
/// screwdriver out before reaching the APC. Taken out at the spot, every tool a bot used came out in the same still moment as the work,
/// and the Turing judge's top tell was hands that never changed on the move (item_changes_per_min, player 2, bots 0; batch night8).
/datum/bot_brain/proc/draw_on_the_way()
	if(pursuing_kind != "goal" || !current_goal || drew_on_the_way_for == current_goal || !LAZYLEN(tool_for_job))
		return
	var/tool_type = tool_for_job[current_goal.type]
	var/turf/there = get_turf(current_goal.target)
	if(!tool_type || !there || there.z != owner.z)
		return
	var/dist = get_dist(owner, there)
	// About a second out. It walks on through the beat the draw takes, and from five tiles the screwdriver came out at the spot (gym).
	if(dist < 2 || dist > 8)
		return
	drew_on_the_way_for = current_goal
	if(!walking_at_ease() || world.time < mid_click_until || owner.incapacitated() || (owner.get_active_held_item() && owner.get_inactive_held_item()))
		return
	var/obj/item/I = find_carried_tool(tool_type)
	if(I && !(I in owner.held_items))
		INVOKE_ASYNC(src, PROC_REF(take_out_on_the_way), I, current_goal)

/// The draw itself: a beat, as a click takes, and the walk goes on meanwhile.
/datum/bot_brain/proc/take_out_on_the_way(obj/item/I, datum/bot_goal/G)
	hand_beat()
	if(QDELETED(owner) || QDELETED(I) || current_goal != G || (I in owner.held_items) || owner.incapacitated())
		return
	if(owner.get_active_held_item() && owner.get_inactive_held_item())
		return
	if(ready_in_hand(I))
		bot_log(src, "took [I] out on the way")
		bot_tally("took a tool out on the way")

/// A tool of this type on it, or one layer into a worn bag or belt. Null if none.
/datum/bot_brain/proc/find_carried_tool(tool_type)
	if(ispath(tool_type, /obj/item/gun/energy/kinetic_accelerator))
		return best_carried_ka(tool_type)
	var/obj/item/I = locate(tool_type) in owner
	if(I)
		return I
	for(var/obj/item/storage/S in owner)
		I = locate(tool_type) in S
		if(I)
			return I
	return null

/// Of the accelerators it carries, the one with the most mods on. A hunter that took the blood-drunk miner's own accelerator as loot went by
/// that bare one after, and wouldn't hunt again "without a damage mod" (Bot Shift, 2026-12-12).
/datum/bot_brain/proc/best_carried_ka(tool_type)
	var/obj/item/gun/energy/kinetic_accelerator/best
	var/list/places = list(owner)
	for(var/obj/item/storage/S in owner)
		places += S
	for(var/atom/place as anything in places)
		for(var/obj/item/gun/energy/kinetic_accelerator/K in place)
			if(istype(K, tool_type) && (!best || length(K.modkits) > length(best.modkits)))
				best = K
	return best

// The CE's default "hand drill"/"jaws of life" tools are TRANSFORMING tools, not
// separate physical items - attack_self() on any of these four (the same proc a real
// player's click triggers) deletes it and spawns its PAIR in the user's hand instead
// (confirmed via source: screwdriver/power <-> wrench/power in screwdriver.dm/wrench.dm,
// crowbar/power <-> wirecutters/power in crowbar.dm/wirecutters.dm - each pair cycles
// back and forth). A bot carrying just a screwdriver/power already effectively carries a
// wrench too, one click away - fetching an entirely separate physical wrench while
// already holding the tool that BECOMES one is a wasted trip a real engineer wouldn't
// make.
GLOBAL_LIST_INIT(bot_tool_transform_pairs, list(
	/obj/item/screwdriver/power = /obj/item/wrench/power,
	/obj/item/wrench/power = /obj/item/screwdriver/power,
	/obj/item/crowbar/power = /obj/item/wirecutters/power,
	/obj/item/wirecutters/power = /obj/item/crowbar/power,
))

// Like find_carried_tool(), but if the bot doesn't carry `tool_type` directly, also
// checks whether it carries that type's transform-pair counterpart (see
// GLOB.bot_tool_transform_pairs above) and transforms it via attack_self() first.
/// find_carried_tool(), or else the other head of a transforming tool (the jaws of life, the hand drill) switched over to the type wanted. Null if neither.
/datum/bot_brain/proc/find_or_transform_tool(tool_type)
	var/obj/item/direct = find_carried_tool(tool_type)
	if(direct)
		return direct
	for(var/from_type in GLOB.bot_tool_transform_pairs)
		// ispath(), not != - every real caller passes the plain base type (/obj/item/
		// wrench), while the map's values are the specific /power subtype
		// (/obj/item/wrench/power). A bare equality check between those two never
		// matched, at all, for any caller in this codebase - confirmed in-game as a CE
		// bot stuck permanently looping on assemble_pa_part (ensure_pa_tools kept
		// concluding its hand drill "wasn't" a wrench, sent it after a separate physical
		// one that didn't exist, gave up, and immediately retried forever) and separately
		// fetching a spare wirecutters/wrench it already effectively carried. ispath(A, B)
		// is true when A is B or a SUBTYPE of B, which is what this was always meant to
		// check.
		if(!ispath(GLOB.bot_tool_transform_pairs[from_type], tool_type))
			continue
		var/obj/item/carried = find_carried_tool(from_type)
		if(!carried)
			continue
		// attack_self() spawns the new head on the FLOOR, qdel()s the old one, then
		// put_in_active_hand()s the new one - which silently fails if the active hand is
		// busy (the cable coil still held from wiring the previous PA step, say), leaving
		// the swapped tool on the ground. Confirmed in-game: the CE's hand drill landed on
		// the floor between the PA console's wiring and screwdriver steps, failing the step
		// and making the bot give up and wander off. Get the drill into a hand, with the
		// others cleared, before swapping heads - same verified pattern as use_item_on().
		if(!(carried in owner.held_items))
			free_hand_for(carried)
			if(!owner.put_in_hands(carried))
				bot_log(src, "couldn't get [carried] into a hand to switch heads")
				return null
		else if(owner.get_active_held_item() != carried)
			free_hand_for(carried)
		var/turf/drop_turf = get_turf(owner)
		bot_log(src, "transforming [carried] to switch heads")
		toggle_in_hand(carried)
		// `carried` is now deleted - look the result up fresh instead of trusting it.
		var/obj/item/result = find_carried_tool(tool_type)
		if(!result)
			// Belt-and-braces: if the new head still ended up on the floor, pick it back up.
			result = locate(tool_type) in drop_turf
			if(result && owner.put_in_hands(result))
				bot_log(src, "picked the swapped [result] back up off the floor")
			else
				result = null
		return result
	return null

// A pure check, unlike find_or_transform_tool() above - never actually transforms
// anything. Used by pre-checks (ensure_pa_tools, below) that need to know "will I be
// ABLE to produce this tool later" without committing to a specific form yet - a bot
// holding just a screwdriver/power satisfies BOTH the wrench and the screwdriver
// requirement (it's the same physical tool), so a check that required both forms
// PRESENT AT ONCE would be checking for something that can never be true.
/// Whether it has the tool, or one whose other head is that tool. Changes nothing.
/datum/bot_brain/proc/can_eventually_provide_tool(tool_type)
	if(find_carried_tool(tool_type))
		return TRUE
	for(var/from_type in GLOB.bot_tool_transform_pairs)
		// ispath(), not == - see find_or_transform_tool()'s comment above for why a bare
		// equality never actually matched any real caller's plain base type.
		if(ispath(GLOB.bot_tool_transform_pairs[from_type], tool_type) && find_carried_tool(from_type))
			return TRUE
	return FALSE

/// A tool a job reaches for, or a toolbox (what may hold one).
/datum/bot_brain/proc/is_tool_or_toolbox(obj/item/I)
	return istype(I) && !I.anchored && (istype(I, /obj/item/storage/toolbox) || is_type_in_typecache(I, GLOB.bot_tool_items))

// True if I is a tool type the bot can already produce - one screwdriver is exactly as
// useful as two, so nothing should ever pick up a second. can_eventually_provide_tool(),
// not find_carried_tool(): a CE carrying the jaws of life in crowbar mode already has
// wirecutters one attack_self() away, and the hand drill covers screwdriver AND wrench -
// a plain type lookup missed that and sent the CE after loose wirecutters/wrenches it
// never needed. Wrench is included for the same reason (the drill covers it).
GLOBAL_LIST_INIT(bot_single_copy_tools, list(
	/obj/item/screwdriver,
	/obj/item/wrench,
	/obj/item/wirecutters,
	/obj/item/weldingtool,
	/obj/item/crowbar,
	/obj/item/multitool,
	/obj/item/clothing/gloves/color/yellow,
))

/// Whether I is a kind of tool it has one of already or can come by (GLOB.bot_single_copy_tools): not picked up a second time.
/datum/bot_brain/proc/already_carries_matching_tool(obj/item/I)
	for(var/tool_type in GLOB.bot_single_copy_tools)
		if(istype(I, tool_type))
			return can_eventually_provide_tool(tool_type)
	return FALSE

// Called every tile a goal-driven pursuit (move_to) advances - see bot_movement.dm's
// do_step_next_node(). Grabs a loose tool right next to the bot's path ONLY if it's a
// type the captain's-ID hack still needs and the bot doesn't already have one - this is
// deliberately narrow (not "grab anything useful," that's what ordinary wandering
// already does) so it doesn't turn every goal pursuit into a scavenger hunt, just stops
// the bot marching past the exact thing it's short on because it happened to be in a
// room it was only passing through rather than the one pre-picked target.
//
// Strictly "already adjacent, right now" - this used to also try a single bonus
// step_towards() at something merely within 2 tiles, to catch a tool just off the exact
// path. That step has NO obstruction-awareness at all (unlike every other movement in
// this codebase, which goes through try_clear_obstruction()/climbing logic) - a tool
// sitting on a table, the single most common place for one to be in a tool storage
// room, needs a climb to reach if the bot isn't already on a table, and a bare
// step_towards() just silently fails against that. Since this runs on EVERY successful
// main-path step, and the "still not adjacent" condition never resolved on its own, it
// re-issued that same doomed step_towards() call every single tick forever - the exact
// "walked into tool storage and just stood there with endless footsteps" bug. Catching
// something merely nearby properly would need the same real obstruction-clearing/climb
// handling try_clear_obstruction() already does, not a raw step - not worth the
// complexity for a passing-by nicety, so this stays limited to what's already in reach.
/// Whether I would go where put_away() puts things, without moving it: worn in a free slot that takes it (a pocket, the belt), on the
/// belt, in the bag or pocket storage, or into a box in its hands.
/datum/bot_brain/proc/room_to_put_away(obj/item/I)
	if(bot_stows_by_wearing(I))
		var/list/slots = I.slot_equipment_priority || list(ITEM_SLOT_BACK, ITEM_SLOT_ID, ITEM_SLOT_ICLOTHING, ITEM_SLOT_OCLOTHING, ITEM_SLOT_MASK, ITEM_SLOT_HEAD, ITEM_SLOT_NECK, ITEM_SLOT_FEET, ITEM_SLOT_GLOVES, ITEM_SLOT_EARS, ITEM_SLOT_EYES, ITEM_SLOT_BELT, ITEM_SLOT_SUITSTORE, ITEM_SLOT_LPOCKET, ITEM_SLOT_RPOCKET, ITEM_SLOT_DEX_STORAGE) //as /mob/proc/equip_to_appropriate_slot()
		for(var/slot in slots)
			if(owner.can_equip(I, slot, TRUE, TRUE))
				return TRUE
	for(var/obj/item/storage/S in list(owner.get_item_by_slot(ITEM_SLOT_BELT), owner.get_item_by_slot(ITEM_SLOT_BACK), owner.get_item_by_slot(ITEM_SLOT_DEX_STORAGE)) + owner.held_items)
		if(S == I)
			continue
		var/datum/component/storage/STR = S.GetComponent(/datum/component/storage)
		if(STR?.can_be_inserted(I, TRUE, owner))
			return TRUE
	return FALSE

/// On a goal's walk, once a step: takes a tool it is short on that lies in reach of the path, one at a time. Only the types the captain's-ID job needs.
/datum/bot_brain/proc/grab_passing_tools()
	if(state != BOT_STATE_GOAL || world.time < next_passing_grab)
		return
	// Only the tools it's short on, looked up per tile with locate() (native code). This walked every item in oview(1) and asked
	// Adjacent() of each before checking its type, and Adjacent() walks the item's whole tile: past a pile of 2600 things
	// (2026-11-11, ash drakes on clown corpses) one step cost 4 s. One tool a step: the next step picks up the next.
	var/list/tool_types = GLOB.captains_id_required_tools
	for(var/turf/T as anything in RANGE_TURFS(1, owner))
		if(!(locate(/obj/item) in T))
			continue // no item on it at all, as on most tiles: one look for the tile, not one for each of the six tools (every one an item)
		for(var/tool_type in tool_types)
			var/obj/item/I = locate(tool_type) in T // a toolbox is never one of these: loose tools only, no unpacking in passing
			if(!I || I.anchored || can_eventually_provide_tool(tool_type) || !owner.Adjacent(I))
				continue
			// Both hands full and nothing that'll go away: it's left where it lies, unless it's the tool the errand is for. Making room meant
			// setting down what was in the other hand (make_room_for_item()), and on an errand that's what the errand is carrying. A cook with
			// a full bag set a tool down to pick up an ear of corn, took the tool back in passing on the next step and left the corn, got to
			// the microwave with nothing to put in it, and gave up the dish it was making 20 times in one shift; plates went down on the floor
			// on the way to the counter the same way. Its own tool is gone back for once the job's done (go_back_for_set_down()). Sent for
			// this very tool (acquire_tool), it takes it here as before: the other hand's load goes down for it here or at the box it was
			// walking to, and the trip ends here.
			var/datum/bot_goal/acquire_tool/after_tool = current_goal
			var/is_the_errand = istype(after_tool) && after_tool.needed_tool_type && istype(I, after_tool.needed_tool_type)
			// Nowhere to put it away (the belt, the bag, pockets, a box in hand all full): left where it lies, unless it's the errand. Taken,
			// tidy_hands() keeps a tool in hand: Bot Shift night28 crew 40's botanist, its bag full, took a screwdriver in passing and
			// carried it in one hand for the rest of the shift, juggling its bucket and plant bag in the other (44 times set down for a
			// moment), and its harvest never reached the fridge.
			if(!is_the_errand && !room_to_put_away(I))
				next_passing_grab = world.time + BOT_PASSING_GRAB_REST
				return
			if(!is_the_errand && !hand_free_for_pickup() && !put_away(owner.get_inactive_held_item()) && !put_away(owner.get_active_held_item(), allow_equip = FALSE))
				next_passing_grab = world.time + BOT_PASSING_GRAB_REST
				return
			if(!try_pickup_target(I))
				next_passing_grab = world.time + BOT_PASSING_GRAB_REST //nowhere to put it: not again every step, with a pause each time to reach for it
				return
			bot_log(src, "grabbed [I] in passing")
			if(tool_need_already_satisfied())
				bot_log(src, "that's what I was going for - no need to go any further")
				goal_succeeded()
			return

// Real security etiquette, not just a courtesy - a solid airlock left open behind a bot
// is exactly what lets an unauthorized tailgater slip through right after it without
// ever badging in themselves. Checked against the tile the bot just LEFT (passed in by
// step_next_node(), bot_movement.dm), not wherever it's standing now, so the door closes
// on an empty tile instead of the bot's own body. Not gated on BOT_STATE_GOAL like
// grab_passing_tools() above - closing up behind yourself is a habit, not just something
// that matters while busy with a specific task.
//
// A PUBLIC glass airlock is the only real exemption - you can already see whoever's
// coming through one, AND it doesn't restrict anything anyway (check_access_list(),
// access.dm: no req_access/req_one_access at all means anyone can walk through
// regardless), so there's genuinely nothing to protect there, and a bot slamming shut
// every glass door on an open public hallway on principle would just be obnoxious. A
// glass airlock that DOES require access still gets closed - being able to see through
// it doesn't stop an unauthorized tailgater from walking through it right behind the
// bot before it shuts, same as a solid one.
//
// Airlocks with cyclelinkeddir set are skipped entirely, glass or not - a cyclelinked
// pair (try_to_activate_door(), airlock.dm - see that override's own comment) already
// closes the OTHER side of the pair the instant the bot opens either one, which is
// exactly this same "don't leave the pair open" job already being done via a different,
// more precise mechanism (it knows which specific door pairs with which). Closing THIS
// door on top of that would just be redundant at best, or race the cyclelink's own
// close at worst.
//
// close() itself (airlock.dm) already refuses to shut on top of anyone still standing
// in the doorway (the safe check, same as a normal autoclose) - no need to duplicate
// that here, just let it handle the "someone's still there" case on its own.
/// A door it has just come through is shut a moment after, now and then (door_close_chance()): `T` is the tile it came off. Not a public glass airlock, a cycling one, or with something in tow.
/datum/bot_brain/proc/close_airlock_behind(turf/T)
	if(!T)
		return
	note_door_passed(T) //foundation/tactics.dm: running from somebody, it may weld it shut behind it
	// Dragging something (a prisoner, a body, a crate) - it's still coming through this door, so leave it open.
	if(owner.pulling)
		return
	var/obj/machinery/door/airlock/A = locate() in T
	if(!istype(A) || A.density || A.operating || A.welded || A.cyclelinkeddir)
		return
	if(A.glass && !LAZYLEN(A.req_access) && !LAZYLEN(A.req_one_access))
		return //public glass airlock - the one real exemption
	// Not every door, and not the instant it's through (the user, 2026-11-13: every bot shut every airlock behind it at once). A
	// department's door from maintenance nearly always, so nobody gets in that way on its back; between maintenance and a hallway
	// hardly ever; a department's front door or one between departments now and then. The door shuts itself in a while anyway.
	var/chance = door_close_chance(T)
	bot_tally("doors through: [last_door_sides]")
	if(!prob(chance))
		return
	bot_tally("doors shut behind: [last_door_sides]")
	addtimer(CALLBACK(src, PROC_REF(close_airlock_later), A), rand(3, 8)) //the moment it takes to turn round and press it

/datum/bot_brain
	/// What the last door it came through joined (door_close_chance()), for the tallies
	var/last_door_sides

/// Shuts the airlock it came through (close_airlock_behind()) a moment after, if it's still near and nothing's holding it.
/datum/bot_brain/proc/close_airlock_later(obj/machinery/door/airlock/A)
	if(QDELETED(src) || QDELETED(owner) || QDELETED(A) || A.density || A.operating || A.welded || owner.pulling)
		return
	if(get_dist(owner, A) > 2)
		return //gone on
	A.close()

/// What's on one side of a door: "maint", "dept" (somewhere only its staff go: bot_staff_of(), bot_witness.dm), "security", or "public"
/proc/bot_door_side_kind(area/A)
	if(!A)
		return "public"
	if(istype(A, /area/maintenance))
		return "maint"
	if(bot_department_of(A) == "security") //bot_departments.dm
		return "security"
	return bot_staff_of(A) ? "dept" : "public"

/// How likely it is to shut the door it's just come through (close_airlock_behind() above), in percent.
/datum/bot_brain/proc/door_close_chance(turf/T)
	var/turf/here = get_turf(owner)
	var/turf/back = get_step(T, get_dir(here, T))
	var/list/sides = list(bot_door_side_kind(get_area(here)), bot_door_side_kind(get_area(back)))
	var/list/sorted = sortList(sides.Copy())
	last_door_sides = sorted.Join("-")
	if(("security" in sides) || (("dept" in sides) && ("maint" in sides)))
		. = 95 //the Brig, or a department's back door: nobody slips in behind it
	else if("maint" in sides)
		. = 10 //maintenance and a hallway: left for the door to see to
	else if(sides[1] == "dept" && sides[2] == "dept")
		. = get_area(here) == get_area(back) ? 25 : 40 //inside a department, or between two
	else if("dept" in sides)
		. = 50 //a department's front door
	else
		. = 10
	if(istype(current_goal, /datum/bot_goal/run_from))
		return 90 //a door shut on whoever's after it (the plan's tier 1 tactics)
	if(. < 95 && is_apex() && state == BOT_STATE_GOAL)
		. *= 0.4 //somewhere to be: it doesn't stop for it
	. *= 0.6 + diligence * 0.4

// Same shape as find_item_goal() (nearby floor items, then nearby closets), just
// filtered to tools/toolboxes and with a wider radius - this is the "already visible"
// tier of acquire_tool's priority search, see goals/acquire_tool.dm.
/// A tool or toolbox in sight, or a locker in sight holding one it knows of (what the map put there, or what it has seen: knows_of()). The stroll's tier of acquire_tool's search.
/datum/bot_brain/proc/find_tool_goal()
	for(var/obj/item/I in oview(9, owner))
		if(isturf(I.loc) && is_tool_or_toolbox(I) && !already_carries_matching_tool(I))
			return I
	for(var/obj/structure/closet/C in oview(9, owner))
		if(QDELETED(C))
			continue
		// A secure, locked closet needs its OWN access check to open (closets.dm),
		// separate from whatever door leads to the room it's in - no point targeting
		// one the ID card was never going to open regardless of getting there.
		if(C.secure && C.locked && !C.allowed(owner))
			continue
		// A closet's `contents` is a normal BYOND container check - it's readable by
		// code regardless of C.opened (that var only gates what a real PLAYER can see/
		// interact with, not what for(var/x in C) can enumerate) - so check what's
		// actually inside before ever committing to this as a tool source. This used
		// to just return ANY closed closet unconditionally (no way to "peek" without
		// opening it, or so it assumed), which sent the bot on a wasted round trip to
		// whatever closet happened to be nearest regardless of whether it held tools,
		// fire extinguishers, or a change of clothes.
		var/has_tool = FALSE
		for(var/obj/item/I in C)
			// istype(I, /obj/item/storage/toolbox) is deliberately NOT excluded here even
			// though a toolbox itself can't be "a duplicate" - already_carries_matching_
			// tool() only ever matches specific tool types, never toolboxes, so this stays
			// correct without extra casing. knows_of(): what was in a shut locker when the map
			// put it there is common knowledge (bot_knowledge.dm); what was put in since isn't
			// known to anybody who hasn't seen it go in or opened it.
			if(is_tool_or_toolbox(I) && !already_carries_matching_tool(I) && knows_of(I))
				has_tool = TRUE
				break
		if(!has_tool)
			continue
		if(C.opened)
			for(var/obj/item/I in C)
				if(is_tool_or_toolbox(I) && !already_carries_matching_tool(I))
					return I
		else
			return C
	return null

// Called when clear_one_blocker() had no weapon/tool to act with. While just wandering,
// this is a plain goal swap. While pursuing a real goal (e.g. hacking into the
// captain's office for the spare ID and coming up short on tools), assign_goal() would
// refuse outright (it won't stack a second goal over an active one) - so the current
// goal/strategy/step position is parked in suspended_goal instead, and end_goal()
// (bot_goals.dm) restores and resumes it once the tool-fetch finishes, whether that
// succeeded or gave up. Without this, a goal pursuit that hit a locked door it lacked
// tools for would just stall/fail right there instead of actually going to get them.
// needed_tool_type: the specific tool type the caller already knows is missing (e.g.
// ensure_tools, acquire_captains_id.dm, checks each required type itself before calling
// this) - passed straight through to acquire_tool so it can prioritize a source that
// actually has it (goals/acquire_tool.dm) instead of just "the nearest tool-shaped
// thing," which could easily be a poor-fit toolbox that "succeeds" without solving
// anything. Left null for callers with no specific type in mind (handle_blocker_failure()
// clearing a generic obstruction), which falls back to the old "grab anything useful"
// priority order.
/// Parks the goal it is on and goes for a tool (acquire_tool); the goal comes back after, whether the fetch worked or not. TRUE if the fetch is on.
/datum/bot_brain/proc/seek_tool_for_obstacle(needed_tool_type)
	return suspend_goal_for(new /datum/bot_goal/acquire_tool(needed_tool_type))

// Generalized version of the suspend/resume dance above - works for ANY sub-goal, not
// just acquire_tool, so the fireaxe-fetch-for-brute-force flow (ensure_weapon,
// acquire_captains_id.dm) can reuse the exact same stack-of-one suspension instead of
// duplicating it. seek_tool_for_obstacle() above is now just this with an acquire_tool
// sub-goal plugged in - every comment/behavior below applied to it unchanged before this
// refactor.
/// Parks the current goal, strategy and step and runs `sub_goal` first; end_goal() brings the parked one back. Between goals it just assigns the sub-goal. FALSE if there is no goal to park,
/// one is parked already, or the sub-goal found no target (nothing is changed then).
/datum/bot_brain/proc/suspend_goal_for(datum/bot_goal/sub_goal)
	if(state == BOT_STATE_WANDER)
		return assign_goal(sub_goal)

	if(state != BOT_STATE_GOAL || !current_goal || suspended_goal)
		return FALSE // already mid sub-goal, or nothing sensible to suspend
	if(riding_sent_shuttle()) //goals/mining.dm
		return FALSE

	goal_suspend_count++
	// This cap exists to stop a genuinely pathological case - the sub-goal itself
	// repeatedly failing on the exact same obstacle the outer goal is also stuck on -
	// not to budget ordinary multi-item gathering. acquire_captains_id alone can
	// legitimately need up to 6 distinct successful fetches (5 tools + a toolbelt), and
	// a real trip often nets fewer than that if a source only had part of what's
	// missing or got blacklisted after a failure - a cap of 3 was hit comfortably
	// before ever finishing a 5-tool set, aborting the whole goal despite steady real
	// progress (see the captains_id_required_tools comment in acquire_captains_id.dm).
	// Every INDIVIDUAL fetch is already bounded on its own terms (acquire_tool's own
	// on_give_up() blacklist, failed_blockers, per-pursuit stuck-timeouts), so this
	// only needs to be high enough to not fire during legitimate multi-item gathering,
	// not tight.
	if(goal_suspend_count > BOT_SUSPEND_LIMIT)
		bot_log(src, "given up too many times trying to get things for [current_goal.type] - giving up")
		goal_suspend_count = 0
		give_up_goal()
		return TRUE

	suspended_goal = current_goal
	suspended_strategy = current_strategy
	suspended_step_index = current_step_index
	current_goal = null
	current_strategy = null
	current_step_index = 0
	state = BOT_STATE_WANDER

	// assign_goal() can run the sub-goal to completion (or give up on it) synchronously,
	// which resumes the suspended goal and nulls suspended_goal before it returns - read
	// its name first (this was the "Cannot read null.type" exception).
	var/suspended_name = "[suspended_goal.type]"
	var/datum/bot_goal/parked = suspended_goal
	if(assign_goal(sub_goal))
		bot_log(src, "need something for [suspended_name] - going to fetch it")
		return TRUE
	// None to be had: some other way of coming by one, with the goal still parked (foundation/another_way.dm)
	if(!current_goal && state == BOT_STATE_WANDER && suspended_goal == parked && another_way_to_item(sub_goal, parked))
		return TRUE

	// Couldn't even find something to go after - put things back exactly as they were.
	// Nothing was actually suspended (no sub-goal is running, there was nowhere to
	// send it), so this shouldn't cost anything from the budget above either - undo
	// the increment, or an optional fetch that simply found nothing (a toolbelt search
	// on a map with no toolbelt, say) would silently eat into the same limited budget
	// real fetches need.
	goal_suspend_count--
	// assign_goal() can sleep (its route search), and something else can take over meanwhile. Another goal begun keeps the bot; the parked
	// one is let go. A fight begun keeps its state, and the goal comes back after it. This used to set GOAL whatever had happened.
	if(current_goal && current_goal != parked)
		bot_log(src, "[suspended_name] was set aside for a fetch, and [current_goal.type] began meanwhile - letting [suspended_name] go")
		suspended_goal = null
		suspended_strategy = null
		suspended_step_index = 0
		return FALSE
	if(suspended_goal)
		current_goal = suspended_goal
		current_strategy = suspended_strategy
		current_step_index = suspended_step_index
	suspended_goal = null
	suspended_strategy = null
	suspended_step_index = 0
	if(state == BOT_STATE_WANDER)
		state = BOT_STATE_GOAL
	else if(state_before_combat == BOT_STATE_WANDER)
		state_before_combat = BOT_STATE_GOAL
	return FALSE

// Getting out of a pool is also a MouseDrop_T mechanic (drag yourself onto an
// adjacent non-pool floor tile) - call it directly on any adjacent dry turf rather
// than needing a ladder specifically, so this works from anywhere in the pool.
/// A reflex: out of the water over an adjacent dry edge, or a step towards the nearest dry floor. Not when it went in after somebody on purpose (bot_may_jump_in()). TRUE if it acted.
/datum/bot_brain/proc/try_escape_pool()
	if(!owner.swimming)
		return FALSE
	// In after somebody, on its feet and breathing fine: it stays in till it's done (bot_may_jump_in(), bot_pathing_permissive.dm). Only
	// while they're in the water too, and while its walk isn't to somewhere dry (a spot short of them, a colleague): that walk waits for it
	// to be out (do_step_next_node(), bot_movement.dm), so it climbs out for it.
	var/mob/living/quarry = state == BOT_STATE_ARREST ? arrest_suspect : attacker
	if((state == BOT_STATE_ARREST || state == BOT_STATE_COMBAT) && !owner.lying && owner.getOxyLoss() < 30 && istype(get_turf(quarry), /turf/open/pool) && (!pursuing_kind || istype(get_turf(pursue_target), /turf/open/pool)))
		return FALSE
	for(var/d in GLOB.cardinals)
		var/turf/open/floor/F = get_step(owner, d)
		if(istype(F) && !istype(F, /turf/open/pool))
			// On its back in the water (a fall knocks anybody down) there's no climbing (pool_main.dm MouseDrop_T()), and a climb takes two
			// seconds: one at a time. A new one started every tick, each logged, while the Head of Security lay there: "climbing out of the
			// pool" ten times a second for six seconds (batch atl_final run5).
			if(owner.lying || world.time < pool_climb_until)
				return TRUE
			pool_climb_until = world.time + 3 SECONDS
			bot_log(src, "climbing out of the pool")
			F.MouseDrop_T(owner, owner)
			pool_climb_until = 0
			return TRUE
	// Out in the middle, with no edge to climb onto: swim toward the nearest dry floor. Doing nothing here used
	// to leave the bot treading water until it drowned (11 of 12 bot deaths in a 42-bot chaos round).
	var/turf/nearest
	var/nearest_dist = INFINITY
	for(var/turf/open/floor/F in view(7, owner))
		if(istype(F, /turf/open/pool))
			continue
		var/d = get_dist(owner, F)
		if(d < nearest_dist)
			nearest = F
			nearest_dist = d
	if(nearest)
		bot_log_verbose(src, "swimming toward the edge of the pool at [bot_coord(nearest)]")
		step_towards(owner, nearest)
		return TRUE
	return FALSE

/datum/bot_brain
	var/next_poolside_note = 0
	/// A climb out of the pool under way (try_escape_pool()): till when no other starts
	var/pool_climb_until = 0

/// Somebody (or somewhere) in the pool, with this bot on the side: whether it goes in for them now (bot_may_jump_in(),
/// bot_pathing_permissive.dm). Null when it does, or when they aren't in the water or it's in already. Otherwise where it waits instead:
/// the dry floor nearest them, or its own tile once it's there. It goes in only after somebody, never for a spot in the water (one short
/// of a man too dangerous to walk up to, where he was last seen), and only with the breath for it: an officer that had climbed out short of
/// breath was walked straight back in, and drowned (bugs1112base run1). Its breath comes back while it waits, and then in it goes. No
/// route is asked for meanwhile, and none fails: five of those gave an arrest up as "can't reach".
/datum/bot_brain/proc/poolside_instead(atom/A)
	var/turf/T = get_turf(A)
	if(!istype(T, /turf/open/pool) || istype(owner.loc, /turf/open/pool))
		return null
	if(isliving(A) && bot_breath_for_the_pool(owner))
		return null
	var/turf/here = get_turf(owner)
	var/turf/side
	var/best
	for(var/turf/open/floor/F in range(5, T))
		if(istype(F, /turf/open/pool) || F.density || is_blocked_turf(F, TRUE))
			continue
		var/taken = FALSE
		for(var/mob/living/carbon/human/H in F)
			if(H != owner)
				taken = TRUE
				break
		if(taken)
			continue
		var/score = get_dist(F, T) * 100 + get_dist(here, F)
		if(!side || score < best)
			side = F
			best = score
	if(side && get_dist(here, side) > 1)
		return side
	if(world.time >= next_poolside_note)
		next_poolside_note = world.time + 10 SECONDS
		bot_log(src, "waiting by the pool for [A] - [isliving(A) ? "short of breath for going in after them" : "not going in the water for that"]")
	return here

// A dense object SOMEWHERE nearby isn't necessarily in the way of anything - a
// non-fulltile ("directional") window only blocks the one direction it faces
// (window/CanPass(): `get_dir(loc, target) == dir` gates its density check), and
// more fundamentally, checking all 4 cardinal neighbors (as this used to) means a
// window on a side the bot has no intention of ever crossing still gets "found."
// The only direction that actually matters is the bot's real next path step - check
// that one specifically, via LinkBlockedWithAccess() (the same real passability check
// the pathfinder itself uses, code/__HELPERS/AStar.dm), not "is anything dense nearby."
/// `stuck`: called because the bot hasn't moved (on_stuck_timeout()), not the look ahead step_next_node() takes before every step.
/datum/bot_brain/proc/try_clear_obstruction(stuck = FALSE)
	if(!current_path || !current_path.len)
		return FALSE
	// From inside an exosuit there are no hands for a door: it opens to the pilot's ID when the exosuit walks into it (mecha/Bump()). This
	// went on to find a door it thought it had to hack, and drove the Ripley off to a tool vendor for a screwdriver (Bot Shift, 2026-11-12).
	if(in_mech())
		// A creature stood on the next tile gets the drill, as a mech cornered by the wildlife does (steer_clear(), goals/mining_mech.dm). A
		// Ripley driving home on Lavaland pressed on a legion stood in its way for three minutes, a give-up and a fresh walk into it every
		// half second (Bot Shift blockers13 run5, Ash Kowalski). Not go_round(): that steps the pilot's own legs, out of the exosuit.
		var/turf/ahead = current_path[1]
		for(var/mob/living/simple_animal/hostile/beast in ahead)
			if(beast.density && beast.stat != DEAD && !("neutral" in beast.faction) && !("station" in beast.faction) && world.time >= owner.next_move) //a click when the last one's done (fight_in_reach())
				bot_log(src, "MECH: [beast] stood in my way at [bot_coord(ahead)] - the drill")
				fight_in_reach(beast)
				break
		return FALSE
	var/turf/here = get_turf(owner)
	var/turf/T = current_path[1]
	if(!here || !T)
		return FALSE

	// Doors need checking unconditionally, before the LinkBlockedWithAccess gate below:
	// CanAStarPass() (what LinkBlockedWithAccess relies on) treats an unlocked,
	// accessible, powered airlock as "not blocked" purely because it CAN be opened -
	// that's correct for planning a route through it, but the door is still physically
	// closed and nothing else ever actually opens it. clear_one_blocker() no-ops
	// instantly if the door's already open, so this is safe to call every step. locate() first: most tiles have no door, and a
	// typed loop steps the VM for every thing on the tile (2026-11-11)
	if(locate(/obj/machinery/door) in T)
		for(var/obj/machinery/door/D in T)
			if(D.density)
				// A windoor or a border firelock shuts one edge of its tile (windowdoor.dm CanPass()): stepped on to from another side, it's
				// not in the way, and leaving by its edge is the next step's (real_move_blocker() below, CheckExit()). Read as shut, the
				// Command Desk's windoor turned back everybody walking along the desk on MetaStation from the open side: "Command Desk won't
				// open for me", 21 walks ended in 12 Bot Shifts (mule3).
				if((D.flags_1 & ON_BORDER_1) && !(get_dir(T, here) & D.dir))
					continue
				bot_log_verbose(src, "obstruction check: door [D] @ [bot_coord(T)] is dense - clearing")
				if(!clear_one_blocker(D))
					return handle_blocker_failure(D)
				return FALSE

	// LinkBlockedWithAccess()/CanAStarPass() (what this used to check) is the
	// PATHFINDER's model of passability, not the real one - a round-trip through this
	// exact bug showed a directional window whose CanAStarPass said "not blocked" for
	// this approach direction, while the real movement engine still refused to let the
	// bot step onto the tile. real_move_blocker() calls the literal procs the movement
	// engine itself uses (CheckExit() on the departure tile's contents, CanPass() on the
	// destination tile's contents, with the same arguments Uncross()/Cross() pass them
	// in code/game/atoms_movable.dm) - so this can't diverge from what actually happens
	// when the bot tries to step there, by construction.
	var/atom/movable/blocker = real_move_blocker(here, T)
	if(!blocker)
		// Only worth a line when the bot is stuck: before every step, nothing in the way is the usual answer, and it was a line a
		// step, 118,000 in a shift, each saying something had stalled the bot when nothing had (2026-11-10).
		if(stuck)
			bot_log_verbose(src, "obstruction check: [here] -> [T] @ [bot_coord(T)] - real engine check found nothing blocking, something else stalled movement")
		return FALSE
	bot_log_verbose(src, "obstruction check: [blocker] ([blocker.type]) actually blocks [here] -> [T] @ [bot_coord(T)] - clearing")
	if(istype(blocker, /obj))
		if(!clear_one_blocker(blocker))
			return handle_blocker_failure(blocker)
		return FALSE
	// A MULE or another of the station's bots stood in a corridor: walked into on help intent, as a player walks into one, and the bump
	// swaps with it or pushes it along (living/MobBump()). It was "nothing bot AI knows how to clear": a MULE parked in a maintenance
	// corridor held a scientist up (w1b run12), and a crate on one never reached Science (bm3_setK run4).
	// A MULE can't be swapped with or pushed (harm intent, MOVE_FORCE_STRONG, no CANPUSH: mulebot.dm): it's a blocker like a locked door,
	// so the route round it is looked for after a try or two rather than walking into it for ever.
	var/mob/living/simple_animal/bot/station_bot = blocker
	if(istype(station_bot) && isturf(station_bot.loc))
		// In a hurry on the wrong side of the law, or in real danger, with something heavy to hand: smashed out of the way (bot_mule_traffic.dm)
		if(istype(station_bot, /mob/living/simple_animal/bot/mulebot) && smash_mule(station_bot))
			return FALSE
		if(istype(station_bot, /mob/living/simple_animal/bot/mulebot) || station_bot.anchored)
			// Room beside it: walked round, as a player walks round a cart stood in a wide hall. One stood still on its way somewhere (finding
			// its route again, or held up) isn't parked to the route search (bot_parked_mule()), so the route went through it, three tries in
			// as many ticks and given up, the Cargo Bay wide open beside it (Bot Shift blockers4 run4, Parker Osei).
			if(station_bot != pursue_target && go_round(station_bot, T))
				return FALSE
			bot_log_verbose(src, "obstruction check: [station_bot] won't be got past - another way round")
			return handle_blocker_failure(station_bot)
		var/old_intent = owner.a_intent
		owner.a_intent = INTENT_HELP
		var/turf/before = get_turf(owner)
		step(owner, get_dir(owner, T))
		owner.a_intent = old_intent
		if(get_turf(owner) != before)
			bot_log_verbose(src, "obstruction check: walked into [station_bot] and swapped with it")
			return FALSE
		return handle_blocker_failure(station_bot)
	// Somebody stood in the way. One of the crew with nothing pressing steps aside for it, as a player does (walked_into_by()); when it
	// can't (fighting, arresting, held, or a one-wide corridor with the queue behind it) it's another way round after three tries. It was "nothing bot AI knows how
	// to clear" and the step was tried for ever: seven of the crew jammed nose to tail in a one-wide maintenance corridor for some 160
	// seconds of the shift, one of them trying the same step 403 times (check batch w2a run6, MetaStation).
	var/mob/living/carbon/human/person = blocker
	if(istype(person) && isturf(person.loc))
		// Dragging something and they stand in the way: the walk waits for them to move (bot_step_towards()), and that wait isn't a failure to get past
		if(haul_waits_on(T, person))
			return FALSE
		// A prisoner being led along, or whoever is leading them: nobody pushes past them (living.dm MobBump()), and they're on their way
		// somewhere. The walk waits for them to pass (escort_waits_on(), bot_movement.dm), as it waits behind somebody hauling. An officer
		// walked into a colleague's prisoner in the Holding Cell's doorway three times in a twentieth of a second and gave up taking his own
		// prisoner to the cells (Bot Shift fin1205b run10, Corey Ishikawa).
		if(escort_waits_on(person))
			return FALSE
		// In a fight or an arrest, held up behind somebody on its own side: it waits there, as the second officer behind a colleague does
		// (scenario "the second officer stops behind a colleague on the spot short of a dangerous man"), no asking them to move
		var/datum/bot_brain/other = person.bot_brain
		var/other_busy = other && (other.state == BOT_STATE_COMBAT || other.state == BOT_STATE_ARREST)
		var/busy = state == BOT_STATE_COMBAT || state == BOT_STATE_ARREST
		if(busy && (other_busy || on_my_side(person)))
			return FALSE
		// Somebody walking on themselves isn't asked to step aside: the two swap places, as people do in a corridor (make_way_through(), bot_movement.dm;
		// living.dm MobBump()). Asked, every pair of crew who met in a hall had one stop and say sorry: 1,600 bumps a shift (bm5_ev1 run8).
		// Not with this one in a fight: it keeps to harm intent (make_way_through()), and a swap is help intent on both sides, so it never came.
		if(other && !other_busy && !busy && other.is_walking_on())
			return FALSE
		// In cuffs with nobody leading them: walked into, they're moved past (living.dm MobBump(): "restrained people in most cases", on
		// help intent, which make_way_through() bot_movement.dm puts on), as a player gets past a prisoner left stood in a doorway. They
		// were walked into three times and given up on: an officer that had lost hold of a cuffed rioter in a cell door gave up on its
		// way out past him eight times in a second (Bot Shift blockers4 run6, Drew Halvorsen).
		if(state != BOT_STATE_COMBAT && person != pursue_target && swaps_past_prisoner(person, T))
			return FALSE
		// Room to go round them: a step beside them, as a player walks round somebody stood in a hall
		if(person != pursue_target && person != attacker && go_round(person, T))
			return FALSE
		if(other && !other_busy)
			var/turf/was = get_turf(person)
			other.walked_into_by(owner) //bot_chatter.dm: a step aside, if it has nothing pressing
			if(get_turf(person) != was)
				return FALSE
		person_in_the_way_at = world.time //on_pursuit_finished(), bot_brain.dm: a stroll given up here isn't its room's fault
		. = handle_blocker_failure(person)
		person_in_the_way_at = 0
		if(LAZYACCESS(failed_blockers, person))
			LAZYSET(failed_blockers, person, world.time + BOT_PERSON_BLOCK_REST) //a person moves on: a few seconds, not the minutes a locked door gets
		return
	// Some other creature in the way that the walk into it didn't swap with or push along (living/MobBump(): a pet on help intent swaps, a
	// hostile one is on harm intent). It was "nothing bot AI knows how to clear" and the step was tried for ever: an exploring cook stood
	// 502 seconds in the doorway of a space ruin, Kitty Den, its Cat Surgeon stood still in the way (Bot Shift blockers2 run7, Alex Reyes).
	var/mob/living/creature = blocker
	if(istype(creature) && isturf(creature.loc))
		// A monster walked up to goes for whoever it is, as it does a player (goals/monster_response.dm). Its AI was parked: nobody's client on
		// its level when it last looked (AI_Z_OFF). The bot crew getting to its level wakes it now (wake_parked_creatures(), goals/ghost_roles.dm);
		// this is for one parked anyway.
		// Woken, the fight is the ordinary one, gone for by whoever would go for a monster, or come to them when it comes at them.
		if(bot_is_monster(creature))
			if(bot_wake_creature(creature))
				bot_log(src, "MONSTER: [creature] stood in my way at [bot_coord(T)] - it's woken up")
			if(takes_on_monster())
				bot_log(src, "MONSTER: going for [creature], it's in my way")
				on_attacked(creature, "stepped in", null)
				return FALSE
		// Dragging something with a creature in the way: the walk waits for it to move (bot_step_towards()), as for a person above. Counted
		// as three failures in a fifteenth of a second, a geneticist with a monkey in tow gave up on the DNA scanner every time another monkey of
		// the pen stood on the tile in front of it: 33 give-ups of research_genes in 12 Bot Shifts (bm8a, Toni Achebe run5).
		else if(haul_waits_on(T, creature))
			return FALSE
		// A legion's skull dies to one blow and comes after the bot whichever way it goes. It gets swatted, or gone round, and the walk
		// waits on it. Counted as a blocker, three bumps into one in half a second ended a miner's run from the legions, and it stood
		// swatting skulls until they killed it (gym, 2026-12-10).
		else if(istype(creature, /mob/living/simple_animal/hostile/asteroid/hivelordbrood))
			if(!swat_skull())
				go_round(creature, T)
			return FALSE
		else if(creature != pursue_target && go_round(creature, T)) //not past a monster: it's woken, and it's given way to
			return FALSE
		. = handle_blocker_failure(creature)
		if(LAZYACCESS(failed_blockers, creature))
			LAZYSET(failed_blockers, creature, world.time + BOT_PERSON_BLOCK_REST) //a creature wanders off too
		return
	bot_log_verbose(src, "obstruction check: blocker [blocker] isn't an /obj - nothing bot AI knows how to clear")
	return FALSE

/// Whether a step on to `T` swaps places with `person`, in cuffs (living.dm MobBump()): nobody else leading them, nor them leading
/// anybody in cuffs, nobody buckled, and a straight step (no swap mid-diagonal).
/datum/bot_brain/proc/swaps_past_prisoner(mob/living/carbon/human/person, turf/T)
	if(!person.restrained() || person.buckled || person.has_buckled_mobs() || owner.buckled)
		return FALSE
	if(person.pulledby && person.pulledby != owner)
		return FALSE
	var/mob/led = person.pulling
	if(ismob(led) && led.restrained())
		return FALSE
	if(HAS_TRAIT(person, TRAIT_NOMOBSWAP) || HAS_TRAIT(owner, TRAIT_NOMOBSWAP) || person.move_resist > owner.move_force)
		return FALSE
	return (get_dir(get_turf(owner), T) in GLOB.cardinals) && get_dist(owner, T) == 1

/// Whether a step from one tile to the next one, straight or diagonal, can be made with `shut` (somebody's tile) in the way. A diagonal step
/// is two straight ones, by either corner (atom/movable/Move()): one corner that's open and gets it there will do.
/datum/bot_brain/proc/step_goes(turf/from, turf/dest, turf/shut)
	if(!from || !dest || dest.density || get_dist(from, dest) != 1)
		return FALSE
	if(from.x == dest.x || from.y == dest.y)
		return !real_move_blocker(from, dest)
	for(var/turf/corner in list(locate(dest.x, from.y, from.z), locate(from.x, dest.y, from.z)))
		if(corner != shut && !corner.density && !real_move_blocker(from, corner) && !real_move_blocker(corner, dest) && !bot_turf_is_deadly(corner))
			return TRUE
	return FALSE

/// A step on to the tile beside it, straight or diagonal. Move() takes a diagonal by its north or south tile whenever it can step there
/// (atom/movable/Move()), and lava counts. A miner stepping off a goliath's tentacle went through the lava beside it that way and burned
/// (Bot Shift night7 run3, Kai Lindqvist). When that tile is deadly it goes by the other one, a step at a time. TRUE if it got there.
/datum/bot_brain/proc/step_on_to(turf/dest)
	var/turf/here = get_turf(owner)
	if(!here || !dest)
		return FALSE
	if(here.x != dest.x && here.y != dest.y)
		var/turf/first = locate(here.x, dest.y, here.z)
		if(first && bot_turf_is_deadly(first))
			var/turf/other = locate(dest.x, here.y, here.z)
			if(!other || bot_turf_is_deadly(other) || !owner.Move(other, get_dir(here, other)) || get_turf(owner) != other)
				return FALSE
			owner.Move(dest, get_dir(other, dest))
			return get_turf(owner) == dest
	owner.Move(dest, get_dir(here, dest))
	return get_turf(owner) == dest

/// A step round somebody (or some creature) stood on the next tile of the walk: onto a free tile beside the bot that's next to where the
/// way goes on after them, and that tile dropped from the route. Routes don't keep off people (the station picture has none in it), so
/// one stood still in a hall was walked into, asked to move, and given up on after three tries, wide hall or not: 650 of the 918
/// give-ups of 12 Bot Shifts were somebody in the way (blockers3), most of them standing still. TRUE if it stepped.
/datum/bot_brain/proc/go_round(mob/living/blocker, turf/T)
	if(owner.pulling || owner.buckled || length(current_path) < 2 || current_path[1] != T)
		return FALSE //something in tow goes where the bot went (haul_waits_on()); T the last tile is where it's going, nothing to go round to
	var/turf/here = get_turf(owner)
	var/turf/best = round_tile(here, T, current_path[2])
	if(!best)
		return FALSE
	if(!step_on_to(best))
		return FALSE
	bot_log_verbose(src, "obstruction check: round [blocker] at [bot_coord(T)], by [bot_coord(best)]")
	// The step can end the walk (a goal finishing on the move), and current_path is gone by then (Bot Shift n1214d run6, Reese Tanaka)
	if(!current_path)
		return TRUE
	current_path.Cut(1, 2) //their tile: the next step is the one after it, beside the bot now (or the tile it's on)
	if(length(current_path) && current_path[1] == best)
		current_path.Cut(1, 2)
	return TRUE

/// The free tile beside `here` to go round `T` (the tile somebody stands on) by, next to `after`, the walk's tile after theirs: null when
/// there's no room. A straight step if there's one, on to `after` itself if it can.
/datum/bot_brain/proc/round_tile(turf/here, turf/T, turf/after)
	if(!here || !T || !after || after.z != here.z || get_dist(T, after) > 1)
		return null
	var/best_score
	for(var/turf/open/S in orange(1, here))
		if(S == T || get_dist(S, after) > 1 || S.density || (isspaceturf(S) && !isspaceturf(here)) || is_blocked_turf(S, TRUE) || bot_sidestep_is_unsafe(here, S) || (locate(/mob/living) in S))
			continue
		// Both steps real ones, their tile shut: beside somebody stood in a doorway the way on is a diagonal into it, a wall at one corner
		// and them at the other, and a bot that went round to there stood stuck against both (gym "let out of a room with a lobby")
		if(!step_goes(here, S, T) || (S != after && !step_goes(S, after, T)))
			continue
		var/score = get_dist(S, after) * 10 + (get_dir(here, S) in GLOB.diagonals)
		if(!. || score < best_score)
			. = S
			best_score = score


// clear_one_blocker() failing doesn't necessarily mean the pursuit is doomed - it might
// just need a tool the bot doesn't have yet, which seek_tool_for_obstacle() can go
// fetch. But if the SAME object keeps failing (most often: already mid a tool-fetch
// for a DIFFERENT goal, so seek_tool_for_obstacle() correctly refuses to nest another
// one - see its comment in bot_items.dm), naive repath()-and-retry can loop
// indefinitely: repath() can legitimately produce a slightly different path each call
// even though the actual obstacle never changes (e.g. bot_reachable_permissive's
// hack/break pass "succeeding" toward the same unhackable door every time), so the
// turf-identity stuck_repeat_count in bot_movement.dm doesn't reliably catch it. This
// tracks failures against the blocking object itself instead, and ends the pursuit
// outright once it's clearly not going anywhere.
// True for the tesla engine/atmos pump checklist goals specifically - see the comment
// inside handle_blocker_failure() below for why these, and only these, skip the tool-
// fetching/fire-axe escalation on a blocked obstacle. activate_particle_accelerator and
// close_engine_shutters are deliberately NOT included here - each has exactly one real
// target (the one PA console, the one set of shutters), no interchangeable alternative
// to fall back on, so a tool-fetch detour there is still the right call same as it is
// for acquire_captains_id's one specific ID.
/// The tesla and atmos checklist goals, which have several targets that will do: a blocked door on the way to one means another target, not a trip for tools.
/datum/bot_brain/proc/is_replaceable_target_goal()
	return istype(current_goal, /datum/bot_goal/remove_singularity_generator) \
		|| istype(current_goal, /datum/bot_goal/assemble_pa_part) \
		|| istype(current_goal, /datum/bot_goal/activate_tesla_emitter) \
		|| istype(current_goal, /datum/bot_goal/wrench_tesla_coil) \
		|| istype(current_goal, /datum/bot_goal/wrench_grounding_rod) \
		|| istype(current_goal, /datum/bot_goal/activate_field_generator) \
		|| istype(current_goal, /datum/bot_goal/activate_atmos_pump)

/// A door that's turned it down with nothing it can do about it (no access, nothing to pry, hack or smash it with): the next failure on it
/// gives up on it, as a player gives up after one buzz. It took three goes in the same tick before, each one the door's access-denied
/// buzz: 352 of those runs in 12 Bot Shifts (bm3_setK/L), 66 of them at Medbay's doors.
/datum/bot_brain/proc/door_refused_for_good(obj/machinery/door/D)
	last_failed_blocker = D
	failed_blocker_count = max(failed_blocker_count, 2)

/// Counts a failure to get past `blocker`. The third on the same one ends the walk and puts it in failed_blockers for 3-6 minutes (the route searches keep clear); sooner, a tool it lacks may be fetched (seek_tool_for_obstacle()). TRUE once the walk has ended.
/datum/bot_brain/proc/handle_blocker_failure(atom/blocker)
	// This used to try seek_tool_for_obstacle() FIRST, unconditionally, and only track
	// failed_blocker_count/give up once THAT also failed - but seek_tool_for_obstacle()
	// "succeeds" almost every time (the generic no-specific-type case will happily fetch
	// ANY nearby tool-shaped thing that isn't a captains_id_required_tools duplicate,
	// see acquire_tool.dm), which reset the counter back to 0 on every single attempt.
	// For an obstacle that was NEVER a tool problem to begin with (a door type
	// try_hack_door() structurally can't hack at all, say) that meant failed_blocker_
	// count could never actually reach its cap - the bot would fetch an irrelevant tool,
	// come back, fail again exactly the same way, fetch ANOTHER irrelevant tool, forever,
	// never recognizing the real problem was never about tools. Count every failure
	// against this blocker FIRST, then only spend one of the limited remaining attempts
	// on a tool-fetch detour - so a genuinely unfixable obstacle still gets blacklisted
	// within a bounded number of tries instead of looping forever.
	if(blocker == last_failed_blocker)
		failed_blocker_count++
	else
		last_failed_blocker = blocker
		failed_blocker_count = 1
	if(failed_blocker_count >= BOT_BLOCKER_TRIES)
		last_path_fail_reason = "couldn't get past [blocker] after repeated attempts"
		bot_log(src, "giving up - can't get past [blocker]")
		LAZYSET(failed_blockers, blocker, world.time + rand(BOT_BLOCKER_REST_MIN, BOT_BLOCKER_REST_MAX))
		last_failed_blocker = null
		failed_blocker_count = 0
		finish_pursuit(FALSE)
		return TRUE //pursuit ended - don't let the caller repath() into the same wall again

	// The tesla engine/atmos pump checklist goals each pick the NEAREST unfinished part
	// fresh every cycle (find_unanchored_grounding_rod() and friends, setup_tesla_
	// engine.dm/setup_atmospherics.dm) - there are several interchangeable targets of
	// the same kind (6 tesla coils, 7 grounding rods, ...), so a blocked door on the
	// route to ONE of them is never worth a whole tool-fetching or fire-axe side quest.
	// This goal type already has its own cooldown blacklist for exactly this
	// (failed_engine_parts/is_failed_engine_part(), on_give_up()) - giving up on just
	// THIS target (the failed_blocker_count cap above, or the plain repath failure this
	// returns to) lets the very next cycle pick a different, currently-reachable part
	// instead, same as a real engineer would skip a locked-up rod and come back to it
	// later rather than making everyone wait while they cross the station for an axe.
	// Confirmed in-game: a bot mid-grounding-rod-checklist got pulled a huge distance
	// off course fetching an axe for one locked door, eating the rest of the round, with
	// 6 other reachable rods sitting right there the whole time. The cheap stuff try_
	// pry_door()/try_hack_door()/try_smash_door() already tried with whatever's
	// currently in hand (clear_one_blocker(), above) still happens as normal either way
	// - only the FETCH escalation below is skipped for this goal category.
	if(is_replaceable_target_goal())
		return FALSE

	// A stroll or an everyday errand stops at "it won't open for me" (pursuit_is_lawful(), bot_movement.dm): no
	// going for tools to hack it, and no fire axe. An engineer on its way out of Medbay once fetched the Bridge's
	// fire axe for the foyer doors.
	if(pursuit_is_lawful())
		return FALSE
	// Nor is there time to go and fetch anything with the shuttle waiting: what's already in the bag, or another door.
	if(istype(current_goal, /datum/bot_goal/evacuate))
		return FALSE

	// Out of welding fuel is fixable at the nearest fuel tank - do that before anything
	// more drastic, and before "smash it instead".
	if(state == BOT_STATE_GOAL && istype(blocker, /obj/machinery/door) && world.time >= fuel_retry_time && welder_needs_fuel())
		fuel_retry_time = world.time + BOT_FUEL_RETRY
		bot_log(src, "my welder is nearly out of fuel - going to refill it")
		if(suspend_goal_for(new /datum/bot_goal/acquire_fuel()))
			return TRUE

	// A firedoor can NEVER be opened by smashing it, whatever else is true of it - its own
	// obstacle-clearing path (clear_one_blocker(), above) only ever tries crowbar-prying
	// (try_to_crowbar(), firedoor.dm's real mechanic - there's no "damage it open"
	// fallback for a firelock at all, unlike an airlock). Confirmed in-game: a bot sent
	// clear across the station to fetch a fire axe for a firedoor in its way, which then
	// did precisely nothing once it got back, since clear_one_blocker()'s firedoor branch
	// never even looks at what's in its hands besides a crowbar. Seek a crowbar instead -
	// jaws of life (crowbar/power) works exactly as well, find_or_transform_tool()
	// already accepts either form of that pair.
	// Welded shut and no usable welder: go get one (bot_breach.dm unwelds it on the way back).
	var/obj/machinery/door/welded_door = blocker
	if(istype(welded_door) && welded_door.welded && !can_unweld())
		if(seek_tool_for_obstacle(/obj/item/weldingtool))
			return TRUE

	if(istype(blocker, /obj/machinery/door/firedoor))
		if(!can_eventually_provide_tool(/obj/item/crowbar))
			if(seek_tool_for_obstacle(/obj/item/crowbar))
				return TRUE
		return FALSE

	// Only a DOOR can be a missing-tools problem, and only if a specific tool is actually
	// missing. This used to fetch "whatever useful tools" after ANY failed obstacle - so a
	// bot carrying the full kit and a fire axe, whose swing did nothing to a filing
	// cabinet in its way, turned around and walked out of the Bridge (hacking its way back
	// through) to a toolbox in Primary Tool Storage. Fetch the specific missing tool, or
	// nothing.
	//
	// Checked BEFORE the fire-axe fallback below, not after - confirmed in-game: an
	// engineer bot mid-tesla-checklist hit a locked door, was still missing a hacking
	// tool, but the fire-axe branch ran FIRST (it only checks has_strong_weapon(), not
	// whether hacking was ever actually tried with a complete kit) and sent it clear
	// across the station to Atmospherics for a fire axe cabinet - a huge detour that ate
	// the rest of the round instead of just finishing the screwdriver/wirecutters/crowbar
	// kit it was one tool short of. Smashing should be the last resort once hacking is
	// genuinely not an option (a complete kit that still can't get through - a security-
	// shielded door it can't strip, say), not the first thing tried just because nothing's
	// currently in hand.
	if(istype(blocker, /obj/machinery/door))
		var/list/kit = (state == BOT_STATE_GOAL) ? GLOB.captains_id_required_tools : list(/obj/item/screwdriver, /obj/item/multitool)
		for(var/tool_type in kit)
			if(!can_eventually_provide_tool(tool_type))
				if(seek_tool_for_obstacle(tool_type))
					return TRUE
				break

	// A door that can't be hacked (missing/depleted tools, shielding it can't strip) can
	// still be smashed with a fire axe - a real intruder would grab the one from the
	// nearest cabinet (unlocked with a multitool). Only mid-goal, only with a multitool
	// to open the cabinet, and only once per cooldown so it can't loop.
	if(state == BOT_STATE_GOAL && istype(blocker, /obj/machinery/door) && world.time >= fireaxe_retry_time 		&& !has_strong_weapon() && find_carried_tool(/obj/item/multitool))
		fireaxe_retry_time = world.time + BOT_FIREAXE_RETRY
		bot_log(src, "can't get through [blocker] - going for a fire axe to smash it")
		if(suspend_goal_for(new /datum/bot_goal/acquire_fireaxe()))
			return TRUE
	return FALSE

// Faithfully replicates what the real movement engine does when a mover steps from
// `here` to `T` (code/game/atoms_movable.dm): every movable on the departure tile gets
// Uncross() -> CheckExit(mover, T), and every movable on the destination tile gets
// Cross() -> CanPass(mover, mover.loc) (Cross() literally calls
// `CanPass(AM, AM.loc, TRUE)` - AM.loc is still `here` at that point). Returns the
// first thing that would actually refuse the move, or null if nothing would.
/// The first thing that would refuse a step from `here` to `T`, asked of the game's own CheckExit() and CanPass() so it can't disagree with a real step. Null if nothing would.
/datum/bot_brain/proc/real_move_blocker(turf/here, turf/T)
	if(!here || !T)
		return null
	// What's under the floor (lighting, cables, pipes: no_cross_checks, hippiestation/code/game/atoms_movable.dm) never has a say,
	// and turf/Enter() and turf/Exit() don't ask it either: half of what's on a tile, a proc call apiece before every step.
	var/standing_here = owner.loc == here
	for(var/atom/movable/AM in here)
		if(AM == owner || AM.no_cross_checks)
			continue
		// A window's CheckExit() reads the way out from where the mover stands (get_dir(O.loc, target), window.dm), right for the step
		// it's about to take and wrong for one asked about from a tile it isn't on (the step after the next, step_goes()): the glass on
		// the east side of Hydroponics' cow pen corner read as open, so the way round a cow in the pen's windoor went out through it, and
		// the bot stood stuck against the glass and gave up, 24 times (Bot Shift blockers5 run1, Jo Sandoval). An edge thing is read
		// from its own tile then, as a step from there would find it.
		if(!standing_here && (AM.flags_1 & ON_BORDER_1))
			if(AM.density && get_dir(here, T) == AM.dir && !(owner.pass_flags & PASSGLASS))
				return AM
			continue
		if(!AM.CheckExit(owner, T))
			return AM
	for(var/atom/movable/AM in T)
		if(AM == owner || AM.no_cross_checks)
			continue
		if(!AM.CanPass(owner, here))
			return AM
	return null

#undef BOT_STRONG_FORCE
#undef BOT_FIREAXE_FORCE
#undef BOT_STRIP_FUEL
#undef BOT_SHUTTER_BUTTON_WAIT
#undef BOT_EXIT_BUTTON_WAIT
#undef BOT_VACUUM_DOOR_REST
#undef BOT_LIVE_DOOR_LEAVE
#undef BOT_BUSY_DOOR_PATIENCE
#undef BOT_CLIMB_GRIP_WAIT
#undef BOT_BLOCKER_TRIES
#undef BOT_BLOCKER_REST_MIN
#undef BOT_BLOCKER_REST_MAX
#undef BOT_PERSON_BLOCK_REST
#undef BOT_SUSPEND_LIMIT
#undef BOT_FUEL_RETRY
#undef BOT_FIREAXE_RETRY
#undef BOT_PASSING_GRAB_REST
#undef BOT_SET_DOWN_RANGE
#undef BOT_SET_DOWN_SIGHT
#undef BOT_LET_GO_REST
#undef BOT_STROLL_PICK_REST
#undef BOT_STROLL_LOCKER_REST
#undef BOT_HANDS_FULL_REST
#undef BOT_KNOCK_REST
