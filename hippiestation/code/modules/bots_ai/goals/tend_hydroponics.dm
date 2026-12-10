// Botany: a Botanist runs the hydroponics bay the way the tgstation Guide to Hydroponics has a
// player do it - plant seeds from the MegaSeed Servitor, keep every tray watered (bucket filled
// at the water tank), fed (E-Z-Nutrient from the NutriMax), weeded (cultivator) and pest-free
// (pest spray), harvest into a plant bag, run produce through the seed extractor to replant, and
// stock the smartfridge the kitchen shares.
//
// One goal is one visit to one tray: gather whatever that tray needs first (each fetch is its
// own small sub-goal, suspended/resumed like acquire_tool), walk over, then tend it one click at
// a time. Each visit chains into the next like the engineering round does, so the bot works down
// the bay; when every tray is fine it delivers what it harvested, then goes about its day.
//
// Everything is done with the item in hand, clicked on the tray/machine the way a player clicks
// (tray attackby(), vending ui_act("vend"), seed extractor attackby(), smartfridge attackby()).
//
// How a Botanist comes to run it: handle_wander() (bot_brain.dm) asks try_botany_round() every five to fifteen seconds while the bot has
// no goal; it picks the neediest tray (pick_tray_to_tend()) and each goal that ends chains the next (continue_botany_round()). The mad
// scientist's projects and the breeding lines (botany_projects.dm, plant_breeding.dm) are asked from the same round. While it has
// another goal (a meal, a call for help, the bag to clear) the round isn't asked. After eight to fourteen visits there is a breather
// (note_tray_visit()), and only a plant that's out of water brings the botanist back from it.
//
// Hands: the bucket in one hand and the bottle in the other for a tray (botany_free_a_hand()); what won't go in the bag or pack goes down
// for good only if it's a crop or an empty glass. Crops lying about the bay are not picked up on a stroll (is_botany_stock()); the plant
// bag is emptied into the smartfridge in one click when nothing in it is an experiment's (load_fridge).

#define BOT_TRAY_WEED_LIMIT 3 //uproot at this many weeds - 5+ starts hurting the plant (hydroponics.dm process())
#define BOT_TRAY_PEST_LIMIT 3 //spray at this many pests - 5+ starts hurting the plant
#define BOT_TRAY_POUR_MARGIN 15 //while at a tray, keep pouring until the water is within this of full
#define BOT_TRAY_TOXIC_LIMIT 30 //flush with water from here - 40+ hurts the plant, and pest spray adds toxin
#define BOT_TRAY_TOXIC_OK 15 //while flushing, keep pouring down to this
#define BOT_TRAY_WATER_LOW 0.5 //water the tray from below this share of its full (the plant starts losing health at 10 units, hydroponics.dm process())
#define BOT_TRAY_NUTRI_LOW 0.3 //feed it from below this share of its full
#define BOT_TRAY_DRY 10 //water at or under this and the plant is already taking damage
#define BOT_TRAY_HURTING 5 //weeds or pests at this many start to hurt the plant (priority 4)
#define BOT_TRAY_TOXIC_HURTING 40 //toxin at this much is already hurting it
#define BOT_BUCKET_POUR 20 //water one pour of the bucket takes: with less in it than this it's refilled before the next tray, and a tank with less isn't worth a trip
#define BOT_BOTANY_SUPPLY_REACH 30 //how far to look for a bucket, vendor, water tank or fridge
#define BOT_BOTANY_BAG_FULL 20 //produce in the bag that sends the bot to the fridge even with trays to tend
#define BOT_BOTANY_SEEDS_KEPT 3 //seed packets it keeps by it: taken back out of the fridge after the bag has been emptied into it
#define BOT_BOTANY_PASS_MIN 8 //tray visits in a round of the bay before a breather: from this many...
#define BOT_BOTANY_PASS_MAX 14 //...to this many
#define BOT_BOTANY_REST_MIN (45 SECONDS) //a breather between rounds of the bay: this long...
#define BOT_BOTANY_REST_MAX (110 SECONDS) //...to this
#define BOT_BOTANY_URGENT 6 //tray_priority() at which a tray is tended through a breather: its plant is already taking damage (no water)

/// Crops the kitchen and bar actually use, from the MegaSeed Servitor's stock - what a botanist
/// plants when nobody has asked for anything in particular.
GLOBAL_LIST_INIT(bot_botany_crops, list(
	/obj/item/seeds/wheat,
	/obj/item/seeds/wheat/rice,
	/obj/item/seeds/tomato,
	/obj/item/seeds/potato,
	/obj/item/seeds/carrot,
	/obj/item/seeds/cabbage,
	/obj/item/seeds/corn,
	/obj/item/seeds/onion,
	/obj/item/seeds/chili,
	/obj/item/seeds/eggplant,
	/obj/item/seeds/soya,
	/obj/item/seeds/sugarcane,
	/obj/item/seeds/pumpkin,
	/obj/item/seeds/watermelon,
	/obj/item/seeds/berry,
	/obj/item/seeds/banana,
	/obj/item/seeds/apple,
	/obj/item/seeds/grape,
	/obj/item/seeds/whitebeet,
))

/datum/bot_brain
	/// When the botany round is next looked at (handle_wander(), bot_brain.dm): every five to fifteen seconds, or sooner when a
	/// project asks (botany_projects.dm).
	var/next_botany_check_time = 0
	/// How many times in a row it found no way to the bay (leave_bay_for_now())
	var/bay_cut_off_times = 0
	/// Tray -> world.time before it's worth another visit (a visit that couldn't fix everything).
	var/list/resting_trays
	/// Supply key ("bucket", "seeds"...) -> world.time before trying to fetch it again.
	var/list/botany_supply_blocked
	/// tray_priority() of what pick_tray_to_tend() last returned.
	var/last_tray_score = 0
	/// Tray visits since its last breather, and how many make a round of the bay (note_tray_visit()).
	var/botany_pass_visits = 0
	/// How many visits make the round it's on (note_tray_visit()), drawn again after each breather.
	var/botany_pass_size = 0
	/// A breather between rounds of the bay: until then only a tray in trouble (BOT_BOTANY_URGENT) takes it from what it's doing.
	var/botany_rest_until = 0
	/// A Bot Gym botanist works without a breather unless its scenario is about that.
	var/gym_botany_rests = FALSE

/// Whether this bot works the hydroponics bay: a Botanist, or one covering for one (work_role(), bot_hopping.dm).
/datum/bot_brain/proc/is_botanist_job()
	return work_role() == "Botanist"

// ---------------------------------------------------------------------------------------------
// The round
// ---------------------------------------------------------------------------------------------

/datum/bot_brain/proc/try_botany_round()
	if(!is_botanist_job())
		return FALSE
	look_at_fridge() //if it's passing the fridge: what's in it is what the line's crop is picked by (goals/plant_breeding.dm)
	// Already busy (a chained continuation arriving after something else took the goal slot):
	// don't plan - the project planner reads the world as it is between goals, and mid-splice
	// the seed it needs is sitting inside the DNA manipulator, not in the bag.
	if(state == BOT_STATE_GOAL && current_goal)
		return FALSE
	var/produce = find_produce_fridge() ? carried_produce_count() : 0 //nowhere to take it, nothing to deliver
	if(produce >= BOT_BOTANY_BAG_FULL && assign_goal(new /datum/bot_goal/stock_produce()))
		return TRUE
	var/obj/machinery/hydroponics/H = pick_tray_to_tend()
	// Shut in (is_shut_in(), bot_doors.dm) where the bay can't be got to: not set off for, given up and looked at again two minutes later. A
	// botanist in the Brig went for the trays and a cultivator that way for twenty minutes (fin1205b run2, Jesse Okafor).
	if(H && is_shut_in() && !can_walk_lawfully_to(H))
		leave_bay_for_now()
		return FALSE
	// After a round of the bay a botanist takes a breather (note_tray_visit()): a tray whose plant is dying still brings it back, the rest waits.
	if(H && world.time < botany_rest_until && last_tray_score < BOT_BOTANY_URGENT)
		H = null
	// A thirsty, ripe or infested tray comes first; a mad scientist's project fits in around that
	// (goals/botany_projects.dm), before the routine top-ups and replanting.
	if(H && last_tray_score >= 3 && assign_goal(new /datum/bot_goal/tend_tray(H)))
		return TRUE
	if(try_botany_project())
		return TRUE
	if(try_breeding_round()) //selective breeding on the lab trays (goals/plant_breeding.dm)
		return TRUE
	if(H && assign_goal(new /datum/bot_goal/tend_tray(H)))
		return TRUE
	// Every tray is fine - take what was harvested to the fridge before doing anything else.
	if(produce && assign_goal(new /datum/bot_goal/stock_produce()))
		return TRUE
	return FALSE

/// Straight on to the next errand when a goal of the round ends, as a player carries on down the bay (continue_goal_chain()).
/datum/bot_brain/proc/continue_botany_round()
	continue_goal_chain(CALLBACK(src, PROC_REF(try_botany_round)))

/// A tray seen to. A botanist went from tray to tray for the whole shift, a hundred visits in ten minutes, never once off to the bar or
/// out for a stroll (batch bm5_ev1: nine of twelve botanists, 70 to 120 visits in ten minutes for the whole 40); a player works the bay
/// in rounds and takes a breather after one. Every so many visits, a minute or two where only a tray in trouble brings it back.
/datum/bot_brain/proc/note_tray_visit()
	if(gym_run && !gym_botany_rests)
		return
	if(!botany_pass_size)
		botany_pass_size = rand(BOT_BOTANY_PASS_MIN, BOT_BOTANY_PASS_MAX)
	if(++botany_pass_visits < botany_pass_size)
		return
	botany_pass_visits = 0
	botany_pass_size = rand(BOT_BOTANY_PASS_MIN, BOT_BOTANY_PASS_MAX)
	botany_rest_until = world.time + rand(BOT_BOTANY_REST_MIN, BOT_BOTANY_REST_MAX)
	bot_log(src, "seen to the bay - a breather")
	bot_tally("botanist breather between rounds")

/// The trays this botanist looks after: the hydroponics bay proper, not the public garden's
/// soil plots or the prison's trays. A Bot Gym bot looks after the trays in its own arena. `any_z`: the bay's trays even when the
/// botanist is on another z-level (the shift report, written with the crew gone on the shuttle).
/datum/bot_brain/proc/is_workplace_tray(obj/machinery/hydroponics/H, any_z = FALSE)
	if(QDELETED(H) || (!any_z && H.z != owner.z) || !H.anchored || (H.stat & BROKEN))
		return FALSE
	var/area/A = get_area(H)
	if(gym_run)
		return A == get_area(owner)
	return istype(A, /area/hydroponics) ? !istype(A, /area/hydroponics/garden) : atlas_area_is(A, "hydroponics", /area/hydroponics, owner.z) //foundation/atlas_rooms.dm

/// Leaves tray H alone for `duration`: a visit that couldn't fix everything, or couldn't do anything at all.
/datum/bot_brain/proc/rest_tray(obj/machinery/hydroponics/H, duration)
	LAZYSET(resting_trays, H, world.time + duration)

/// Whether tray H is being left alone for now (rest_tray()).
/datum/bot_brain/proc/is_resting_tray(obj/machinery/hydroponics/H)
	var/until = LAZYACCESS(resting_trays, H)
	return until && world.time < until

/// What a tray needs doing, as a list of keys. Thresholds are where a player would step in -
/// before the plant starts losing health (hydroponics.dm process()), not at the first drop.
/datum/bot_brain/proc/tray_needs(obj/machinery/hydroponics/H)
	. = list()
	var/growing = H.myseed && !H.dead
	var/project = is_project_tray(H) //planted by the project, not the ordinary round
	if(H.dead)
		. += "clear"
		if(!project)
			. += "plant"
	else if(H.harvest && !line_awaits_replant(H) && !yield_held(H)) //not a line's plant that's about to be dug out for the new stock, nor one that bears nothing and is waiting on its fix (goals/plant_breeding.dm)
		. += "harvest"
		if(!project && !H.myseed.get_gene(/datum/plant_gene/trait/repeated_harvest))
			. += "plant" //the plant comes out with the harvest - bring seeds for the empty tray
	else if(!H.myseed && !project)
		. += "plant"
	if(H.weedlevel >= BOT_TRAY_WEED_LIMIT)
		. += "weed"
	if(growing)
		if(H.pestlevel >= BOT_TRAY_PEST_LIMIT)
			. += "pests"
		if(H.waterlevel < H.maxwater * BOT_TRAY_WATER_LOW)
			. += "water"
		if(H.nutrilevel < H.maxnutri * BOT_TRAY_NUTRI_LOW || wrong_fertilizer(H))
			. += "feed"
		// Overwatering flushes toxin out (adjustWater() takes a quarter of what's poured off the
		// toxicity, even into a full tray) - the guide's fix, and what pest spray needs after.
		if(H.toxic >= BOT_TRAY_TOXIC_LIMIT)
			. += "flush"
		if(line_boost_for(H)) //a line's tray with something to push its stat in the bag (goals/plant_breeding.dm)
			. += "boost"
	if(length(.) && tray_reserved_by_other(H))
		. -= list("harvest", "plant", "clear") //another botanist's line or project: tended by anybody, but not theirs to harvest, plant or clear

/// How pressing a tray is, from its needs (tray_needs()): 6 a plant with no water (10 or less: already taking damage), 5 ripe or dead,
/// 4 weeds or pests at 5 or more or toxin at 40 or more, 3 water below half, 2 the routine top-ups (feeding, a few weeds or pests, toxin),
/// 1 an empty tray to plant. pick_tray_to_tend() takes the highest, the nearest among equals.
/datum/bot_brain/proc/tray_priority(obj/machinery/hydroponics/H, list/needs)
	. = 0
	if(("harvest" in needs) || ("clear" in needs))
		. = max(., 5)
	if("water" in needs)
		. = max(., H.waterlevel <= BOT_TRAY_DRY ? 6 : 3)
	if(("weed" in needs) || ("pests" in needs))
		. = max(., (H.weedlevel >= BOT_TRAY_HURTING || H.pestlevel >= BOT_TRAY_HURTING) ? 4 : 2)
	if("flush" in needs)
		. = max(., H.toxic >= BOT_TRAY_TOXIC_HURTING ? 4 : 2)
	if(("feed" in needs) || ("boost" in needs))
		. = max(., 2)
	if("plant" in needs)
		. = max(., 1)

/// The most pressing tray, nearest first among equals.
/datum/bot_brain/proc/pick_tray_to_tend()
	var/obj/machinery/hydroponics/best
	var/best_score = 0
	var/best_dist
	var/seeds_available = can_get_seeds()
	for(var/obj/machinery/hydroponics/H as anything in bot_instances_of(/obj/machinery/hydroponics))
		if(!is_workplace_tray(H) || is_resting_tray(H))
			continue
		var/list/needs = tray_needs(H)
		if(!seeds_available)
			needs -= "plant"
		if(!length(needs))
			continue
		var/score = tray_priority(H, needs)
		var/dist = get_dist(owner, H)
		if(!best || score > best_score || (score == best_score && dist < best_dist))
			best = H
			best_score = score
			best_dist = dist
	last_tray_score = best_score
	return best

// ---------------------------------------------------------------------------------------------
// What the bot is carrying
// ---------------------------------------------------------------------------------------------

/// A carried item of item_type, optionally only one that still has something in it.
/datum/bot_brain/proc/carried_botany_item(item_type, need_reagents = FALSE)
	for(var/obj/item/I in owner.GetAllContents())
		if(!istype(I, item_type))
			continue
		if(need_reagents && !I.reagents?.total_volume)
			continue
		return I
	return null

/// The plant bag it has on it (a hand, the belt, the backpack, a pocket), or null.
/datum/bot_brain/proc/carried_plant_bag()
	return carried_botany_item(/obj/item/storage/bag/plants)

/// The crops it's carrying that are for the fridge: what's in the plant bag, and any log or bloom loose about it.
/datum/bot_brain/proc/carried_produce()
	. = list()
	var/obj/item/storage/bag/plants/bag = carried_plant_bag()
	if(bag)
		for(var/obj/item/G in bag)
			if(G.bot_plant_seed()) //food, or a log or a bloom (goals/plant_breeding.dm)
				. += G
	// A log or a boll of cotton it picked up by hand went where put_away() found room (the backpack, as often as the bag).
	for(var/obj/item/grown/G in owner.GetAllContents())
		if(G.bot_is_harvest() && !(G in .))
			. += G

/// Produce in the bag bound for the kitchen fridge.
/datum/bot_brain/proc/carried_produce_count()
	. = 0
	for(var/obj/item/reagent_containers/food/snacks/grown/G as anything in carried_produce())
		if(is_stockable(G))
			.++

/// The seed packets it's carrying, not the plant analyzer's samples.
/datum/bot_brain/proc/carried_seeds()
	. = list()
	for(var/obj/item/seeds/S in owner.GetAllContents())
		if(!istype(S, /obj/item/seeds/sample))
			. += S

/// A nutrient bottle worth using: Robust Harvest first (+30% yield, no mutation - what the kitchen
/// wants), then E-Z-Nutrient (a stat mutation every harvest). Never Left 4 Zed: it caps the yield
/// at one (getYield()).
/datum/bot_brain/proc/carried_fertilizer()
	var/obj/item/reagent_containers/glass/bottle/nutrient/fallback
	for(var/obj/item/reagent_containers/glass/bottle/nutrient/N in owner.GetAllContents())
		if(!N.reagents?.total_volume || istype(N, /obj/item/reagent_containers/glass/bottle/nutrient/l4z))
			continue
		if(istype(N, /obj/item/reagent_containers/glass/bottle/nutrient/rh))
			return N
		fallback = N
	return fallback

/// A mutation tray is fed Left 4 Zed - a species roll every harvest (nutrimentMutation()); once
/// it has turned into what the project wanted, Robust Harvest locks it (no more mutation).
/datum/bot_brain/proc/wanted_mutmod(obj/machinery/hydroponics/H)
	var/role = project_tray_role(H)
	if(role == "breed")
		return line_mutmod(H) //E-Z-Nutrient while the line's being bred, Robust Harvest for the last crop
	if(role == "mutate")
		return 2
	if(role == "grow")
		// A jump in species re-rolls the stats (mutatespecie() -> hardmutate(), yield +-4) and can
		// leave the new plant yielding nothing - locking that in with Robust Harvest would keep it
		// barren for good. E-Z-Nutrient shakes the stats up again every harvest, species and all
		// kept, until it bears.
		return H.myseed.yield <= 0 ? 1 : 0
	return null

/// Whether the plant in H is on the wrong nutrient for what's wanted of it (wanted_mutmod()): a mutation tray on anything but Left 4
/// Zed, a locked species on anything but Robust Harvest.
/datum/bot_brain/proc/wrong_fertilizer(obj/machinery/hydroponics/H)
	var/want = wanted_mutmod(H)
	return !isnull(want) && H.mutmod != want

/// The bottle it carries to feed H with, by what's wanted of the plant (wanted_mutmod()), or the ordinary one: Robust Harvest, else
/// E-Z-Nutrient.
/datum/bot_brain/proc/fertilizer_for(obj/machinery/hydroponics/H)
	switch(wanted_mutmod(H))
		if(2)
			return carried_botany_item(/obj/item/reagent_containers/glass/bottle/nutrient/l4z, TRUE)
		if(1)
			return carried_botany_item(/obj/item/reagent_containers/glass/bottle/nutrient/ez, TRUE)
	return carried_fertilizer()

/// The supply key for the fertilizer tray H wants.
/datum/bot_brain/proc/fertilizer_key_for(obj/machinery/hydroponics/H)
	switch(wanted_mutmod(H))
		if(2)
			return "l4z"
		if(1)
			return "ez"
	return "nutrient"

/// Which fertilizer to go and get: Robust Harvest if the NutriMax still has any.
/datum/bot_brain/proc/preferred_fertilizer_type()
	if(find_botany_vendor(/obj/machinery/vending/hydronutrients, list(/obj/item/reagent_containers/glass/bottle/nutrient/rh)))
		return /obj/item/reagent_containers/glass/bottle/nutrient/rh
	return /obj/item/reagent_containers/glass/bottle/nutrient/ez

/// Whether a thing is of the trade: kept in a hand or the bag, never worn or left lying about (put_away_botany()).
/datum/bot_brain/proc/is_botany_tool(obj/item/I)
	return istype(I, /obj/item/reagent_containers/glass/bucket) || istype(I, /obj/item/storage/bag/plants) \
		|| istype(I, /obj/item/cultivator) || istype(I, /obj/item/reagent_containers/glass/bottle/nutrient) \
		|| istype(I, /obj/item/reagent_containers/spray/pestspray) || istype(I, /obj/item/seeds) \
		|| istype(I, /obj/item/shovel/spade) || istype(I, /obj/item/plant_analyzer) || istype(I, /obj/item/reagent_containers/food/snacks/grown) || istype(I, /obj/item/grown)

/// Puts a held item away without ever wearing it - a bucket's slot_flags include the head, and
/// equip_to_appropriate_slot() would happily put it there. Seed packets go in the backpack: the
/// plant bag (usually on the belt, first in put_away()'s order) gets emptied into the fridge.
/datum/bot_brain/proc/put_away_botany(obj/item/I)
	if(istype(I, /obj/item/seeds) && (I in owner.held_items))
		// Into the plant bag it has on it (its belt, a hand, a pocket), where a botanist keeps its packets. In the backpack they filled its 21 slots:
		// six shifts' botanists took up 818 packets (batch bm3_pairD, 2026-11-28), and with the bag full the bucket, the nutrient, the cultivator
		// and the plant bag itself went down "for a moment" for each other some 700 times.
		var/obj/item/storage/bag/plants/plant_bag = locate() in owner.contents
		if(plant_bag && plant_bag != I && SEND_SIGNAL(plant_bag, COMSIG_TRY_STORAGE_INSERT, I, owner))
			return TRUE
		var/obj/item/storage/pack = owner.get_item_by_slot(ITEM_SLOT_BACK)
		if(pack && SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_INSERT, I, owner))
			return TRUE
	return put_away(I, allow_equip = !(I.slot_flags & ITEM_SLOT_HEAD))

/// Draws I into the active hand. A hand free for it is used as it is, so a bucket in one hand and a bottle in the other stay there for
/// the watering and the feeding of a tray; only with both hands taken is one put away first, what isn't a botany tool before one that
/// is. It used to put away every other tool in hand before drawing any, so with a full backpack (the usual state of a botanist by the
/// middle of a shift) the bucket went down on the floor for the bottle and the bottle for the bucket: 108 buckets, 94 bottles of
/// nutrient and 65 cultivators set down "for a moment" and walked back to by one botanist in 40 minutes (batch bm5_ev1, run10 Jamie
/// Novak), with an apple held in the other hand for most of the shift.
/datum/bot_brain/proc/botany_ready(obj/item/I)
	botany_free_a_hand(I)
	return ready_in_hand(I, TRUE) //paced: a hand emptied to make room is an input of its own, and the draw the next, a beat later (bot_human.dm)

/// A hand for `wanted`, if there isn't one: with both hands taken and neither holding it, one thing goes away - what was picked up in
/// passing, then a crop in hand (bound for the bag), then whatever's in the other hand. A thing that won't go in the bag or the pack and
/// has no business in a hand is put down for good (leaves_behind_in_the_bay()); a tool that won't go is left to ready_in_hand(), which
/// sets it down for a moment and goes back for it.
/datum/bot_brain/proc/botany_free_a_hand(obj/item/wanted)
	if((wanted in owner.held_items) || hand_free_for_pickup())
		return
	var/obj/item/away
	for(var/obj/item/held in owner.held_items)
		if(!is_botany_tool(held))
			away = held
			break
	if(!away)
		for(var/obj/item/held in owner.held_items)
			if(istype(held, /obj/item/reagent_containers/food/snacks/grown) || istype(held, /obj/item/grown))
				away = held
				break
	away ||= owner.get_inactive_held_item()
	if(away && !put_away_botany(away) && (away in owner.held_items) && leaves_behind_in_the_bay(away))
		drop_in_the_bay(away)

/// Whether there's a crop on the tile it stands on that the plant bag has room for.
/datum/bot_brain/proc/crops_at_feet_for(obj/item/storage/bag/plants/bag)
	for(var/obj/item/reagent_containers/food/snacks/grown/G in get_turf(owner))
		if(SEND_SIGNAL(bag, COMSIG_TRY_STORAGE_CAN_INSERT, G, owner, TRUE))
			return TRUE
	return FALSE

/// What's the bay's, to its botanist: a crop lying about Hydroponics (what fell out of the bag at a harvest, or is left from one). Not
/// something to pocket on a stroll (find_item_goal(), bot_items.dm): a watermelon, a carrot, a wheat sheaf and a pumpkin picked up that way
/// filled a botanist's backpack for the shift (batch bm5_ev1, run10 Jamie Novak: "bag 21/21, 12 things", five of them crops) and an apple
/// in a hand was there for most of it, since only the plant bag's produce is delivered to the fridge (carried_produce()). A crop that
/// falls at its feet while harvesting is picked up into the bag as it harvests (care_for_tray).
/datum/bot_brain/proc/is_botany_stock(obj/item/I)
	if(!istype(I, /obj/item/reagent_containers/food/snacks/grown) && !istype(I, /obj/item/grown))
		return FALSE
	return gym_run ? get_area(I) == get_area(owner) : atlas_area_is(get_area(I), "hydroponics", /area/hydroponics, owner.z)

/// Whether a thing held in the hand has no business there once the bag has no room for it: a crop, or an empty glass or bowl picked up in
/// passing, not a tool of the trade (the bucket, the bottle, the cultivator, the spray), a seed packet, or anything with something in it.
/datum/bot_brain/proc/leaves_behind_in_the_bay(obj/item/I)
	if(istype(I, /obj/item/reagent_containers/food/snacks/grown) || istype(I, /obj/item/grown))
		// An experiment's or a line's produce, or what a project made and keeps for a fight, is worth more than a free hand
		var/obj/item/seeds/sd = I.bot_plant_seed()
		return !(is_line_lot(I) || bot_botany_recipe_of(I) || (sd && bot_seed_is_experimental(sd)))
	if(I.reagents?.total_volume)
		return FALSE //a beaker of mutagen for a project, a drink somebody's carrying: not rubbish
	return !is_botany_tool(I) && (istype(I, /obj/item/reagent_containers/glass/beaker) || istype(I, /obj/item/reagent_containers/food/drinks) || istype(I, /obj/item/reagent_containers/glass/bowl))

/// Down on the floor where it stands, for good: not picked up again on the next stroll (let_go_recently(), bot_human.dm).
/datum/bot_brain/proc/drop_in_the_bay(obj/item/I)
	bot_log(src, "no room for [I] - leaving it here")
	owner.dropItemToGround(I)
	LAZYSET(let_go_of, WEAKREF(I), world.time + 30 MINUTES)

/// Somewhere for it without putting anything else down: a free hand, or room in the bag.
/datum/bot_brain/proc/has_room_for(obj/item/I)
	if(!owner.get_active_held_item() || !owner.get_inactive_held_item())
		return TRUE
	var/obj/item/storage/pack = owner.get_item_by_slot(ITEM_SLOT_BACK)
	return pack && SEND_SIGNAL(pack, COMSIG_TRY_STORAGE_CAN_INSERT, I, owner, TRUE)

/// Picks a loose item up off the floor/table/vendor tray and puts it in the bag.
/datum/bot_brain/proc/take_botany_item(obj/item/I)
	if(!I || QDELETED(I) || !isturf(I.loc) || get_dist(owner, I) > 1)
		return FALSE
	telemetry_action = "pick up [I]"
	human_pause(I)
	telemetry_action = null
	if(QDELETED(I) || !isturf(I.loc) || get_dist(owner, I) > 1)
		return FALSE
	owner.face_atom(I)
	var/held_before = held_item_count()
	botany_free_a_hand(I)
	make_hand_free() //goals/take_item.dm: with its hands full, a bartender paid for a glass and left it on the floor
	// A hand emptied for it is an input of its own, and the pickup the next, a beat later (hand_beat(), bot_human.dm): 183 of the 692
	// instant swaps in four shifts of batch bm5_ev1 were here, a thing put away and the next taken in the same instant
	if(held_item_count() < held_before)
		hand_beat()
		if(QDELETED(I) || !isturf(I.loc) || get_dist(owner, I) > 1)
			return FALSE
		owner.face_atom(I)
	if(!owner.put_in_hands(I))
		return FALSE
	bot_log(src, "picked up [I]")
	if(beat_after_taking(I)) //bot_human.dm: in the hand a beat before it goes in the bag (vending, seeds off the extractor)
		put_away_botany(I)
	return TRUE

/// The carried seed to plant next: whichever crop the bay has least of, so the kitchen gets a mix.
/datum/bot_brain/proc/pick_seed_to_plant()
	var/list/seeds = list()
	for(var/obj/item/seeds/S as anything in carried_seeds())
		if(is_crop_seed(S))
			seeds += S
	if(!length(seeds))
		return null
	if(poppies_wanted()) //bot_collabs.dm
		for(var/obj/item/seeds/poppy/P in seeds)
			return P
	var/list/asked = kitchen_wanted_seeds() //what the kitchen asked Botany for, below
	if(length(asked))
		for(var/obj/item/seeds/S as anything in seeds)
			if(S.type in asked)
				return S
	var/list/growing = botany_crop_counts()
	var/obj/item/seeds/best
	var/best_count
	for(var/obj/item/seeds/S as anything in shuffle(seeds))
		var/count = growing[S.plantname] || 0
		if(!best || count < best_count)
			best = S
			best_count = count
	return best

/// A plain packet of a kitchen crop - what the ordinary round plants, stocks and replants.
/// Mutation stock, gene donors and the experiments themselves are the project's business.
/datum/bot_brain/proc/is_crop_seed(obj/item/seeds/S)
	if(istype(S, /obj/item/seeds/poppy) && poppies_wanted()) //Chemistry's order (bot_collabs.dm)
		return TRUE
	return S && (S.type in GLOB.bot_botany_crops) && !bot_seed_is_experimental(S) && !is_reserved_seed(S)

/// Produce that can go to the kitchen: plain crops, never experiments or weapons.
/datum/bot_brain/proc/is_stockable(obj/item/reagent_containers/food/snacks/grown/G)
	return G.seed && (G.seed.type in GLOB.bot_botany_crops) && !bot_seed_is_experimental(G.seed) && !is_line_lot(G) && !bot_botany_recipe_of(G)

/// plantname -> number of workplace trays growing it.
/datum/bot_brain/proc/botany_crop_counts()
	. = list()
	for(var/obj/machinery/hydroponics/H as anything in bot_instances_of(/obj/machinery/hydroponics))
		if(H.myseed && !H.dead && is_workplace_tray(H))
			.[H.myseed.plantname] = (.[H.myseed.plantname] || 0) + 1

/// How many of the bay's trays have nothing growing in them, or a dead plant.
/datum/bot_brain/proc/empty_workplace_trays()
	. = 0
	for(var/obj/machinery/hydroponics/H as anything in bot_instances_of(/obj/machinery/hydroponics))
		if(is_workplace_tray(H) && (!H.myseed || H.dead))
			.++

/// Whether there's something to plant: seeds it carries, or a place to get some (find_seed_source()).
/datum/bot_brain/proc/can_get_seeds()
	if(pick_seed_to_plant())
		return TRUE
	return !!find_seed_source()

/// Where to get seeds: the seed extractor if there's produce in the bag to put through it,
/// otherwise the MegaSeed Servitor. Each route is blocked separately after it fails.
/datum/bot_brain/proc/find_seed_source()
	if(!is_botany_supply_blocked("seed_extractor"))
		for(var/obj/item/reagent_containers/food/snacks/grown/G in carried_produce())
			if(is_stockable(G))
				var/obj/machinery/seed_extractor/E = find_seed_extractor()
				if(E)
					return E
				break
	if(!is_botany_supply_blocked("seed_vendor"))
		return find_botany_vendor(/obj/machinery/vending/hydroseeds, GLOB.bot_botany_crops)
	return null

// ---------------------------------------------------------------------------------------------
// Finding things in the bay
// ---------------------------------------------------------------------------------------------

/datum/bot_brain/proc/botany_in_reach(atom/A)
	if(!A || QDELETED(A) || A.z != owner.z || get_dist(owner, A) > BOT_BOTANY_SUPPLY_REACH)
		return FALSE
	return !gym_run || get_area(A) == get_area(owner) //a Bot Gym bot only uses its own arena's things

/// Nearest working vendor of vendor_type that has any of product_types in stock.
/datum/bot_brain/proc/find_botany_vendor(vendor_type, list/product_types)
	var/obj/machinery/vending/best
	var/best_dist
	// No card with an account on it, no buying from the station's machines (they say "No card found."): a botanist whose ID was at the HoP's
	// desk for a job transfer went to the NutriMax four times in two minutes to be turned down (Bot Shift ev1204 run7, Jean Kovac)
	var/obj/item/card/id/card = owner.get_idcard(TRUE)
	var/can_pay = !!card?.registered_account
	for(var/obj/machinery/vending/V as anything in bot_instances_of(vendor_type))
		if(!botany_in_reach(V) || V.panel_open || (V.stat & (BROKEN|NOPOWER)) || (V.onstation && !can_pay))
			continue
		if(!length(vendor_stock(V, product_types)))
			continue
		var/dist = get_dist(owner, V)
		if(!best || dist < best_dist)
			best = V
			best_dist = dist
	return best

/// The product records of V that stock any of product_types (exact types).
/datum/bot_brain/proc/vendor_stock(obj/machinery/vending/V, list/product_types)
	. = list()
	for(var/datum/data/vending_product/R in V.extended_inventory ? V.product_records + V.hidden_records : V.product_records)
		if(R.amount > 0 && (R.product_path in product_types))
			. += R

/// A loose one lying around the bay (a bucket on the floor, a cultivator on a table) or the
/// vendor that sells it, whichever is closer - a player grabs the bucket by the water tank
/// rather than walking to a machine for a new one.
/datum/bot_brain/proc/find_botany_supply(item_type)
	glance_at_items()
	var/atom/best
	var/best_dist
	for(var/obj/item/I as anything in bot_instances_of(item_type))
		if(!isturf(I.loc) || I.anchored || !botany_in_reach(I) || !knows_of(I)) //what it knows of (bot_knowledge.dm)
			continue
		if(I.reagents && istype(I, /obj/item/reagent_containers/spray) && !I.reagents.total_volume)
			continue //an empty spray bottle is no use
		var/dist = get_dist(owner, I)
		if(!best || dist < best_dist)
			best = I
			best_dist = dist
	var/obj/machinery/vending/V = find_botany_vendor(/obj/machinery/vending/hydronutrients, list(item_type))
	if(V && (!best || get_dist(owner, V) + 2 < best_dist)) //slight preference for the loose one
		best = V
	return best

/// The nearest water tank with water in it, or sink, in reach (BOT_BOTANY_SUPPLY_REACH).
/datum/bot_brain/proc/find_water_source()
	var/atom/best
	var/best_dist
	for(var/obj/structure/reagent_dispensers/watertank/T as anything in bot_instances_of(/obj/structure/reagent_dispensers/watertank))
		if(!botany_in_reach(T) || T.reagents?.get_reagent_amount(/datum/reagent/water) < BOT_BUCKET_POUR)
			continue
		var/dist = get_dist(owner, T)
		if(!best || dist < best_dist)
			best = T
			best_dist = dist
	for(var/obj/structure/sink/S as anything in bot_instances_of(/obj/structure/sink))
		if(!botany_in_reach(S) || S.dispensedreagent != /datum/reagent/water)
			continue
		var/dist = get_dist(owner, S)
		if(!best || dist < best_dist)
			best = S
			best_dist = dist
	return best

/// The plain smartfridge shared with the kitchen (not the chemistry/drinks/extract ones).
/datum/bot_brain/proc/find_produce_fridge()
	var/obj/machinery/smartfridge/best
	var/best_dist
	for(var/obj/machinery/smartfridge/F as anything in bot_instances_of(/obj/machinery/smartfridge))
		if(F.type != /obj/machinery/smartfridge || !botany_in_reach(F) || (F.stat & (BROKEN|NOPOWER)))
			continue
		var/dist = get_dist(owner, F)
		if(!best || dist < best_dist)
			best = F
			best_dist = dist
	return best

/// The nearest seed extractor that works, in reach.
/datum/bot_brain/proc/find_seed_extractor()
	var/list/extractors = list()
	for(var/obj/machinery/seed_extractor/E as anything in bot_instances_of(/obj/machinery/seed_extractor))
		if(!botany_in_reach(E) || (E.stat & (BROKEN|NOPOWER)))
			continue
		extractors[E] = get_dist(owner, E)
	sortTim(extractors, GLOBAL_PROC_REF(cmp_numeric_asc), TRUE)
	// The nearest it can walk to by its own doors. A botanist without its ID set off for the one in Hydroponics and gave it up at the door,
	// 4 times in 3 minutes (Bot Shift night1 run12, Toni Achebe).
	for(var/obj/machinery/seed_extractor/E as anything in extractors)
		if(can_walk_lawfully_to(E))
			return E
	return null

/// Whether supply `key` ("bucket", "seeds", "water"...) failed to be got lately and isn't tried again yet (botany_supply_blocked).
/datum/bot_brain/proc/is_botany_supply_blocked(key)
	var/until = LAZYACCESS(botany_supply_blocked, key)
	return until && world.time < until

// ---------------------------------------------------------------------------------------------
// Vending, replicating /obj/machinery/vending/ui_act("vend") (_vending.dm) against a real ID
// ---------------------------------------------------------------------------------------------

/datum/bot_brain
	/// After a vending machine turned the card down: not tried again till then, unless there's more on the card than there was.
	/// Bot Shifts of 2026-11-28 had 68 refusals in 12 shifts, a quartermaster with 0 credits trying six seed packs in a second.
	var/vend_broke_until = 0
	var/vend_broke_balance = 0

/// What V charges `account` for one of R, the way its vend button works it out (hippiestation/code/modules/vending/_vending.dm).
/datum/bot_brain/proc/vend_price(obj/machinery/vending/V, datum/data/vending_product/R, datum/bank_account/account)
	if((R in V.hidden_records) || (R in V.coin_records))
		return R.custom_premium_price || V.extra_price //contraband costs even staff
	if(account?.account_job && account.account_job.paycheck_department == V.payment_department)
		return 0 //the botanist's own department's machine
	return R.custom_price || V.default_price

/// Presses the vend button for product_path. Returns the dispensed item (on the vendor's tile,
/// where a player picks it up from) or null.
/datum/bot_brain/proc/vend_from(obj/machinery/vending/V, product_path)
	if(QDELETED(V) || V.panel_open || (V.stat & (BROKEN|NOPOWER)) || !owner.Adjacent(V))
		bot_log(src, "couldn't use [V]: [QDELETED(V) ? "gone" : (V.panel_open ? "panel open" : (V.stat & (BROKEN|NOPOWER) ? "broken or unpowered" : "not beside it"))]")
		return null
	var/list/records = vendor_stock(V, list(product_path))
	if(!length(records))
		bot_log(src, "[V] has no [product_path] left")
		return null
	var/datum/data/vending_product/R = records[1]
	// Only for what costs more than is on the card. An assistant turned down for a 42 cr cocoa with 15 cr left wouldn't buy a 10 cr bag of
	// chips after it, and went round six snack machines giving each up in turn (Bot Shift night6 run11, Lane Sorensen).
	if(V.onstation && world.time < vend_broke_until)
		var/obj/item/card/id/card = owner.get_idcard(TRUE)
		var/datum/bank_account/broke = card?.registered_account
		if(broke && broke.account_balance <= vend_broke_balance && vend_price(V, R, broke) > broke.account_balance)
			bot_log(src, "not trying [V] for [R.name]: [broke.account_balance] cr on my card, and it turned me down a moment ago")
			return null //a player whose card was refused doesn't try the next thing on the list straight after
	telemetry_action = "vend [R.name] from [V]"
	human_pause(V)
	telemetry_action = null
	if(QDELETED(V) || !owner.Adjacent(V) || R.amount <= 0)
		bot_log(src, "lost [V] while reaching for it: [QDELETED(V) ? "gone" : (R.amount <= 0 ? "sold out" : "not beside it")]")
		return null
	owner.face_atom(V)
	telemetry_ui_action(V, "vend")
	if(V.onstation)
		var/obj/item/card/id/C = owner.get_idcard(TRUE)
		if(!C || !C.registered_account)
			bot_log(src, "[V] wouldn't sell: [C ? "no account on my card" : "no card"]")
			V.say(C ? "No account found." : "No card found.")
			if(V.icon_deny)
				flick(V.icon_deny, V)
			return null
		var/datum/bank_account/account = C.registered_account
		var/price = vend_price(V, R, account)
		if(price && !account.adjust_money(-price))
			bot_log(src, "can't afford [R.name] from [V] ([price] cr, [account.account_balance] on my card)")
			vend_broke_until = world.time + 5 MINUTES
			vend_broke_balance = account.account_balance
			V.say("You do not possess the funds to purchase [R.name].")
			if(V.icon_deny)
				flick(V.icon_deny, V)
			return null
		var/datum/bank_account/D = SSeconomy.get_dep_account(V.payment_department)
		D?.adjust_money(price)
	if(V.last_shopper != REF(owner) || V.purchase_message_cooldown < world.time)
		V.say("Thank you for shopping with [V]!")
		V.purchase_message_cooldown = world.time + 5 SECONDS
		V.last_shopper = REF(owner)
	V.use_power(5)
	if(V.icon_vend)
		flick(V.icon_vend, V)
	var/obj/item/I = new R.product_path(get_turf(V))
	R.amount--
	bot_log(src, "vended [I] from [V]")
	return I

/// Which crops to buy: the ones the bay has least of, a few different kinds per trip.
/datum/bot_brain/proc/choose_crops_to_buy(obj/machinery/vending/V, count)
	. = list()
	var/list/growing = botany_crop_counts()
	var/list/carried = list()
	for(var/obj/item/seeds/S as anything in carried_seeds())
		carried[S.type] = TRUE
	var/list/options = list()
	for(var/datum/data/vending_product/R as anything in shuffle(vendor_stock(V, GLOB.bot_botany_crops)))
		if(carried[R.product_path])
			continue
		var/obj/item/seeds/path = R.product_path
		options[path] = growing[initial(path.plantname)] || 0
	for(var/path in kitchen_wanted_seeds()) //what the kitchen asked Botany for comes first
		if(path in options)
			options[path] = -1
	while(length(.) < count && length(options))
		var/pick
		for(var/path in options)
			if(!pick || options[path] < options[pick])
				pick = path
		. += pick
		options -= pick

// ---------------------------------------------------------------------------------------------
// Tending a tray
// ---------------------------------------------------------------------------------------------

/datum/bot_goal/tend_tray

/datum/bot_goal/tend_tray/New(obj/machinery/hydroponics/H)
	. = ..()
	target = H

/datum/bot_goal/tend_tray/resolve_target(datum/bot_brain/bot)
	return //set in New()

/datum/bot_goal/tend_tray/get_strategies(datum/bot_brain/bot)
	return list(new /datum/bot_strategy/tend_tray())

/datum/bot_goal/tend_tray/on_success(datum/bot_brain/bot)
	bot.bay_cut_off_times = 0
	bot.continue_botany_round()

/datum/bot_goal/tend_tray/on_give_up(datum/bot_brain/bot)
	bot.rest_tray(target, 2 MINUTES)
	// No way to the tray at all (shut in somewhere, its ID lost, just out of the Brig): the whole round waits, not the one tray, as the
	// bay is all behind the same doors. Resting one tray, it went on to the next: a botanist shut in Science's security post gave up 43
	// times in eight minutes, three others 41, 23 and 12 times (Bot Shift blockers8 run4 Terry Mwangi, run1, run8, run11).
	// Not when the tray has nowhere beside it to stand at all (other trays, a locker or a machine on every side): that's the one tray, and
	// the rest of the bay is as open as ever. A generated station's bay with one tray boxed in by the others held its botanist out of the
	// whole bay two minutes at a time, every time the tray came up (the map generator's crew 120 n17 build, 2026-12-05).
	if(bot.no_way_to(target) && length(bot.adjacent_turf_candidates(get_turf(target))))
		var/wait = bot.leave_bay_for_now()
		bot_log(bot, "no way to the bay - leaving the trays for [wait / (1 MINUTES)] minutes")

/// The trays wait 2 minutes, then 4, then 8 while there's still no way to the bay. Two minutes each time, a botanist cut off from Hydroponics by
/// a hallway open to space set off for its trays and gave up 12 times in 25 minutes (Bot Shift night1 run1, Frankie Dunmore).
/datum/bot_brain/proc/leave_bay_for_now()
	. = 2 MINUTES * (2 ** min(bay_cut_off_times, 2))
	bay_cut_off_times++
	next_botany_check_time = max(next_botany_check_time, world.time + .)

/datum/bot_strategy/tend_tray/New()
	. = ..()
	steps = list(new /datum/bot_step/prepare_for_tray(), new /datum/bot_step/move_to(), new /datum/bot_step/paced/care_for_tray())

/datum/bot_strategy/tend_tray/is_feasible(datum/bot_brain/bot)
	var/obj/machinery/hydroponics/H = bot.current_goal?.target
	return istype(H) && !QDELETED(H)

/// The supplies to have on hand before walking over to H, in the order to fetch them.
/datum/bot_brain/proc/visit_supplies(obj/machinery/hydroponics/H)
	. = list()
	var/list/needs = tray_needs(H)
	if(("harvest" in needs) && !carried_plant_bag())
		. += "bag"
	if(("weed" in needs) && !carried_botany_item(/obj/item/cultivator))
		. += "cultivator"
	if(("pests" in needs) && !carried_botany_item(/obj/item/reagent_containers/spray/pestspray, TRUE))
		. += "pestspray"
	if(("water" in needs) || ("flush" in needs))
		var/obj/item/reagent_containers/glass/bucket/B = carried_botany_item(/obj/item/reagent_containers/glass/bucket)
		if(!B)
			. += "bucket"
		if(!B || B.reagents.total_volume < BOT_BUCKET_POUR)
			. += "water"
	if(("feed" in needs) && !fertilizer_for(H))
		. += fertilizer_key_for(H)
	// A ripe crop about to be harvested brings its own seeds (through the extractor) - no need
	// to buy any first.
	if(("plant" in needs) && !pick_seed_to_plant() && !(("harvest" in needs) && find_seed_extractor()))
		. += "seeds"
	var/list/wanted = .
	. = list()
	for(var/key in wanted)
		if(!is_botany_supply_blocked(key))
			. += key

/// The goal that fetches supply `key`, or null if there's no such supply or nothing to do for it (see visit_supplies()).
/datum/bot_brain/proc/botany_supply_goal(key)
	switch(key)
		if("bag")
			return new /datum/bot_goal/botany_supply(/obj/item/storage/bag/plants, key)
		if("cultivator")
			return new /datum/bot_goal/botany_supply(/obj/item/cultivator, key)
		if("pestspray")
			return new /datum/bot_goal/botany_supply(/obj/item/reagent_containers/spray/pestspray, key)
		if("bucket")
			return new /datum/bot_goal/botany_supply(/obj/item/reagent_containers/glass/bucket, key)
		if("nutrient")
			return new /datum/bot_goal/botany_supply(preferred_fertilizer_type(), key)
		if("ez")
			return new /datum/bot_goal/botany_supply(/obj/item/reagent_containers/glass/bottle/nutrient/ez, key)
		if("l4z")
			return new /datum/bot_goal/botany_supply(/obj/item/reagent_containers/glass/bottle/nutrient/l4z, key)
		if("spade")
			return new /datum/bot_goal/botany_supply(/obj/item/shovel/spade, key)
		if("analyzer")
			return new /datum/bot_goal/botany_supply(/obj/item/plant_analyzer, key)
		if("water")
			if(carried_botany_item(/obj/item/reagent_containers/glass/bucket))
				return new /datum/bot_goal/fill_bucket()
		if("seeds")
			return new /datum/bot_goal/get_seeds()
	return null

/// Fetches what the tray needs, one sub-goal at a time. Re-run each time a fetch comes back, so
/// it always works from what the bot actually has now; each supply is only tried once per visit.
/datum/bot_step/prepare_for_tray
	var/list/tried

/datum/bot_step/prepare_for_tray/execute(datum/bot_brain/bot)
	var/obj/machinery/hydroponics/H = bot.current_goal?.target
	if(!istype(H) || QDELETED(H))
		return GOAL_STEP_FAIL
	LAZYINITLIST(tried)
	// Its bag nearly full, it's cleared out between trays (goals/clear_bag.dm), not only in a quiet moment, which a botanist hardly has: with
	// it full, every tool drawn for a tray set the last one down on the floor (batch bm3_openB, 2026-11-28: the bucket 204 times, nutrient
	// bottles 220, the plant bag 49), the bags 21/21 with empty bottles of Robust Harvest and the harvest itself.
	if(!("clear" in tried) && bot.bag_nearly_full() && (!bot.bag_cleared_at || world.time >= bot.bag_cleared_at + 5 MINUTES))
		tried += "clear"
		var/datum/bot_goal/clear_bag/out = bot.clear_bag_goal()
		if(out && bot.suspend_goal_for(out))
			return GOAL_STEP_PENDING
	for(var/key in bot.visit_supplies(H))
		if(key in tried)
			continue
		tried += key
		var/datum/bot_goal/G = bot.botany_supply_goal(key)
		if(G && bot.suspend_goal_for(G))
			return GOAL_STEP_PENDING
	tried = null
	return GOAL_STEP_SUCCESS

/// Base for a step made of separate clicks (watering a tray, filling a bucket, buying several
/// packets of seeds): do_click() makes one click and returns TRUE, or FALSE once there's nothing
/// left to do. Clicks come one per timer tick, paced by human_pause(), never all in one instant.
/datum/bot_step/paced
	var/clicks = 0
	/// Most clicks one run makes before it ends (a bay's worth of watering, say).
	var/max_clicks = 12
	/// Set by do_click() to wait this long for something (a shock wearing off) instead of clicking.
	var/wait_for = 0
	/// TRUE if not getting anywhere shouldn't sink the errand (no seeds worth extracting, say).
	var/optional = FALSE
	/// REF() of the goal the bot was on when the step began, so that a click that wakes after the goal was dropped doesn't act for another.
	var/goal_ref
	/// When the next click is due (its timer's wait), for handle_goal() to see a chain of clicks that has stopped (clicks_lost()).
	var/click_due = 0
	/// In a click now: one can sleep (a pause, a do_after) and isn't stopped, for a minute.
	var/in_click = FALSE
	/// Counts the clicks begun: a click that wakes to find a later one begun (its chain taken up again) lets that one go on alone.
	var/click_gen = 0

/datum/bot_step/paced/execute(datum/bot_brain/bot)
	clicks = 0
	fall_waits = 0 //goals/eat_and_drink.dm
	nudges = 0 //goals/cook.dm
	goal_ref = REF(bot.current_goal)
	click_due = world.time
	if(!start(bot))
		return optional ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
	return next_click(bot)

/// Before the first click: TRUE if it's in place and there's something to do; FALSE ends the step (a failure unless `optional`).
/datum/bot_step/paced/proc/start(datum/bot_brain/bot)
	return TRUE

/// One click: TRUE if it made one (and there may be more), FALSE when there's nothing left to do. It may sleep (human_pause()).
/datum/bot_step/paced/proc/do_click(datum/bot_brain/bot)
	return FALSE

/// After the last click: the step's result (GOAL_STEP_SUCCESS or GOAL_STEP_FAIL).
/datum/bot_step/paced/proc/finish(datum/bot_brain/bot)
	return GOAL_STEP_SUCCESS

/// Makes the next click, then waits its turn on a timer (a beat of one to three ticks, or `wait_for`) before the one after; ends the
/// step with finish() when there are no more.
/datum/bot_step/paced/proc/next_click(datum/bot_brain/bot)
	wait_for = 0
	// Down (in crit, stunned, out cold, cuffed): no click till it's up, a look again each second. Bot Shift night28 crew 100: a test on the
	// experimentor threw the scientist to -30 health, and a tenth of a second later the timer's click ejected the capacitor from the floor.
	if(!QDELETED(bot?.owner) && bot.owner.incapacitated())
		click_due = world.time + 1 SECONDS
		addtimer(CALLBACK(src, PROC_REF(continue_clicks), bot), 1 SECONDS)
		return GOAL_STEP_PENDING
	// No click while it's gone back for the tank it breathes from (try_recover_knocked_item(), bot_reflexes.dm).
	if(!QDELETED(bot?.owner) && bot.taking_back_air())
		click_due = world.time + 5
		addtimer(CALLBACK(src, PROC_REF(continue_clicks), bot), 5)
		return GOAL_STEP_PENDING
	var/clicked = FALSE
	// A runtime in whatever the click touched (game code included) ends this step as a failure -
	// left uncaught it killed the timer chain and froze the bot mid-goal for good.
	in_click = TRUE
	var/gen = ++click_gen
	try
		clicked = clicks < max_clicks && do_click(bot)
	catch(var/exception/e)
		bot_log_exception(bot, "[type]/do_click", e)
		clicked = FALSE
	if(gen != click_gen)
		bot_log(bot, "[type]: a click woke after its clicks were taken up again - letting them go on")
		return GOAL_STEP_PENDING //not this chain's to end or carry on
	in_click = FALSE
	click_due = world.time + (wait_for || 3)
	if(QDELETED(bot?.owner))
		return GOAL_STEP_FAIL //the body went in a click's pause: nothing to finish with, and advance_goal_step() lets it be (bot_goals.dm)
	if(clicked)
		if(wait_for)
			addtimer(CALLBACK(src, PROC_REF(continue_clicks), bot), wait_for)
			return GOAL_STEP_PENDING
		clicks++
		addtimer(CALLBACK(src, PROC_REF(continue_clicks), bot), rand(1, 3))
		return GOAL_STEP_PENDING
	. = finish(bot)
	if(optional)
		. = GOAL_STEP_SUCCESS
	// Done with it: what was deleted under it is let go of (bot_brain.dm). The barricade a bot had just broken up for planks and the
	// boiled egg it had just eaten were each a hard delete, held by the step that finished them off.
	bot_forget_deleted_in(src)

/// Whether its clicks have stopped: none made for half a minute past when the next was due, and none going on. Bot Shift fire1207: a HoP stood
/// at the ID console three minutes, four times in a shift, with the access given and the other card in hand, no click coming, until
/// handle_goal() counted the step as failed and gave the transfer up.
/// A click asleep a minute past when it was due counts too: Bot Shift fc081208 had HoPs stand three minutes with the cards just out of the
/// console in their hands, mid-click, five times in a batch.
/datum/bot_step/paced/proc/clicks_lost()
	return click_due && world.time > click_due + (in_click ? 60 SECONDS : 30 SECONDS)

/// The clicks taken up again from where they stopped (handle_goal(), bot_goals.dm), as the bot it is now on this step of this goal.
/datum/bot_step/paced/proc/pick_up_clicks(datum/bot_brain/bot)
	click_due = world.time
	in_click = FALSE
	goal_ref = REF(bot.current_goal)
	continue_clicks(bot)

/// The timer's call after a click: carries on if the step is still the one the bot is on.
/datum/bot_step/paced/proc/continue_clicks(datum/bot_brain/bot)
	if(QDELETED(bot) || QDELETED(bot.owner) || bot.state != BOT_STATE_GOAL || !bot.on_this_step(src) || REF(bot.current_goal) != goal_ref)
		return //goal moved on while we were waiting - don't act on stale state
	var/result = next_click(bot)
	if(result != GOAL_STEP_PENDING)
		// A click can take a moment (a search for a mark, a pause), long enough for an urgent duty to drop the goal and start another; the step's
		// end then isn't the new goal's. Fin1205b run3, Blake Ferreira, a stalk dropped for a walk: the next step, the strike, began under the
		// walk_up_to goal ("undefined proc or verb victim()", "undefined variable sword").
		if(QDELETED(bot) || REF(bot.current_goal) != goal_ref)
			return
		bot.advance_goal_step(result == GOAL_STEP_SUCCESS)

/// Everything the tray needs, most urgent first, with whatever the bot has on it.
/datum/bot_step/paced/care_for_tray
	max_clicks = 16
	var/obj/machinery/hydroponics/tray
	/// Whether it has harvested this visit (what fell on the floor is then gathered up).
	var/harvested = FALSE
	/// Whether it has poured its mutagen on this tray already this visit.
	var/poured_mutagen = FALSE
	/// Whether it has gathered up the crops at its feet with the plant bag this visit.
	var/gathered = FALSE

/datum/bot_step/paced/care_for_tray/start(datum/bot_brain/bot)
	tray = bot.current_goal?.target
	harvested = FALSE
	poured_mutagen = FALSE
	gathered = FALSE
	return istype(tray) && !QDELETED(tray) && bot.owner.Adjacent(tray)

/datum/bot_step/paced/care_for_tray/do_click(datum/bot_brain/bot)
	if(QDELETED(tray) || !bot.owner.Adjacent(tray))
		return FALSE
	var/turf/here = get_turf(bot.owner)
	// Picked by hand (no plant bag): gather up what fell at our feet, as much as there's room for. With both hands full and the
	// bag full it used to pick each one up and set the last one down: thirteen pumpkins, one after another, ending where they
	// started. The rest stay by the tray for the plant bag.
	if(harvested && !bot.carried_plant_bag())
		var/obj/item/reagent_containers/food/snacks/grown/G = locate() in here
		if(G && bot.has_room_for(G))
			return bot.take_botany_item(G)
	// What isn't food (tower-cap logs, cotton, blooms) the plant bag's harvest leaves on the floor, whatever the bot holds: it picks those
	// up itself, a piece at a time, into the bag, the way a player does (hydroponics.dm attackby(): the bag only takes the food).
	if(harvested)
		for(var/obj/item/grown/loose in here)
			if(loose.bot_is_harvest() && bot.has_room_for(loose))
				return bot.take_botany_item(loose)
	var/plant = tray.myseed?.plantname
	var/theirs = bot.tray_reserved_by_other(tray) //another botanist's line or project: watered and fed, but not ours to harvest, plant or clear
	if(tray.dead && !theirs)
		bot_log(bot, "pulling the dead [plant] out of [tray]")
		return bot.use_atom(tray)
	if(tray.harvest && tray.myseed && !theirs && !bot.line_awaits_replant(tray))
		if(bot.line_needs_scan(tray)) //a line's tray is read with the plant analyzer before it's harvested (goals/plant_breeding.dm)
			return bot.line_scan(tray)
		if(bot.project_needs_scan(tray)) //and so is a project's mutant, in case it bears nothing
			return bot.project_scan(tray)
		var/list/yield_fix = bot.yield_fix_for(tray)
		if(yield_fix)
			return bot.pour_yield_fix(yield_fix, tray)
		if(bot.yield_held(tray))
			return FALSE //waiting on a beaker of diethylamine from Chemistry (goals/plant_breeding.dm)
		harvested = TRUE
		var/obj/item/storage/bag/plants/bag = bot.carried_plant_bag()
		var/list/line_before = bot.is_line_tray(tray) ? bot.line_produce_held() : null
		bot_log(bot, "harvesting the [plant][bag ? "" : " by hand"]")
		. = bag ? bot.botany_use(bag, tray) : bot.use_atom(tray)
		if(line_before)
			bot.line_note_harvest(tray, line_before)
		return .
	var/obj/item/cultivator/C = bot.carried_botany_item(/obj/item/cultivator)
	if(C && tray.weedlevel > 0 && (tray.weedlevel >= BOT_TRAY_WEED_LIMIT || !tray.myseed))
		bot_log(bot, "uprooting the weeds in [tray]")
		return bot.botany_use(C, tray)
	if(!tray.myseed)
		if(bot.is_project_tray(tray) || theirs)
			return FALSE //the project replants its own trays
		var/obj/item/seeds/S = bot.pick_seed_to_plant()
		if(!S)
			return FALSE
		bot_log(bot, "planting [S.plantname] in [tray]")
		var/asked_for = (S.type in bot.kitchen_wanted_seeds())
		. = bot.botany_use(S, tray)
		if(. && asked_for && tray.myseed)
			bot.answer_kitchen_want(S)
		return .
	var/obj/item/reagent_containers/spray/pestspray/P = bot.carried_botany_item(/obj/item/reagent_containers/spray/pestspray, TRUE)
	if(P && tray.pestlevel >= 2)
		bot_log(bot, "spraying the pests on the [plant]")
		return bot.botany_use(P, tray)
	var/obj/item/reagent_containers/glass/bucket/B = bot.carried_botany_item(/obj/item/reagent_containers/glass/bucket, TRUE)
	if(B && tray.waterlevel <= tray.maxwater - BOT_TRAY_POUR_MARGIN)
		bot_log(bot, "watering the [plant] ([tray.waterlevel]/[tray.maxwater])")
		return bot.botany_use(B, tray)
	if(B && tray.toxic >= BOT_TRAY_TOXIC_OK)
		bot_log(bot, "flushing the toxins out of [tray] with water ([tray.toxic]/100)")
		return bot.botany_use(B, tray)
	var/list/boost = bot.line_boost_for(tray)
	if(boost)
		return bot.line_pour_boost(boost, tray)
	var/obj/item/reagent_containers/glass/bottle/nutrient/N = bot.fertilizer_for(tray)
	if(N && (tray.nutrilevel <= tray.maxnutri / 2 || bot.wrong_fertilizer(tray)))
		if(bot.is_line_tray(tray))
			bot_log(bot, "feeding the [plant] with [N] ([tray.nutrilevel]/[tray.maxnutri]) - [bot.botany_line.final ? "the last crop of the line: no more mutation, and a bigger harvest" : "it mutates every harvest on that, and the best gets bred on"]")
		else if(bot.wanted_mutmod(tray) == 1 && tray.mutmod != 1)
			bot_log(bot, "the [plant] isn't bearing anything - switching it to [N] to shake its stats up")
		else
			bot_log(bot, "feeding the [plant] with [N] ([tray.nutrilevel]/[tray.maxnutri])")
		return bot.botany_use(N, tray)
	if(!poured_mutagen && bot.project_tray_role(tray) == "mutate")
		var/obj/item/reagent_containers/M = bot.carried_mutagen()
		if(M)
			poured_mutagen = TRUE
			return bot.pour_mutagen(M, tray)
	// What's lying at its feet from a harvest the bag had no room for, or from somebody else's: one click of the plant bag on the tray gathers
	// whatever crops are on the tile it stands on (hydroponics.dm attackby()), as a player cleans up before moving on. Crops lying about the
	// bay are not picked up on a stroll (is_botany_stock()), so this is how they're collected. The click is attack_hand() on the tray first,
	// which harvests a ripe plant and clears a dead one: only at a tray with neither (another botanist's ripe tray is theirs to harvest).
	if(!gathered)
		gathered = TRUE
		var/obj/item/storage/bag/plants/gather_bag = bot.carried_plant_bag()
		if(gather_bag && !tray.harvest && !tray.dead && bot.crops_at_feet_for(gather_bag))
			bot_log(bot, "gathering up what's lying at my feet")
			return bot.botany_use(gather_bag, tray)
	return FALSE

/datum/bot_step/paced/care_for_tray/finish(datum/bot_brain/bot)
	for(var/obj/item/held in bot.owner.held_items)
		if(bot.is_botany_tool(held))
			bot.put_away_botany(held)
	// Walked over and couldn't do anything at all (nothing to fix it with): don't come straight
	// back to stare at it - other trays first. A visit that got somewhere but not all the way
	// (the bucket ran dry mid-flush, the harvest emptied the tray) is picked up again next round,
	// like a player going to refill the bucket and coming straight back.
	if(!QDELETED(tray) && !clicks && length(bot.tray_needs(tray)))
		bot.rest_tray(tray, 1 MINUTES)
	bot.note_tray_visit()
	tray = null
	return GOAL_STEP_SUCCESS

/// Pours mutagen into a mutation tray. 50u at once guarantees a new species on this server (the
/// hippie applyChemicals()), so with that much the bottle is set to pour it all - using it in
/// hand cycles the transfer amount, as a player does.
/datum/bot_brain/proc/pour_mutagen(obj/item/reagent_containers/M, obj/machinery/hydroponics/H)
	var/want = M.reagents.get_reagent_amount(/datum/reagent/toxin/mutagen) >= 50 ? 50 : 5
	if(want in M.possible_transfer_amounts)
		for(var/i in 1 to length(M.possible_transfer_amounts))
			if(M.amount_per_transfer_from_this == want || !toggle_in_hand(M))
				break
	bot_log(src, "pouring [M.amount_per_transfer_from_this]u of [M] into the [H.myseed?.plantname]")
	return botany_use(M, H)

/// A help-intent click on target with a botany tool drawn into the hand.
/datum/bot_brain/proc/botany_use(obj/item/I, atom/target)
	if(!botany_ready(I))
		return FALSE
	return use_tool_on(I, target)

// ---------------------------------------------------------------------------------------------
// Fetching supplies
// ---------------------------------------------------------------------------------------------

/// A plant bag, bucket, cultivator, nutrient bottle or pest spray - picked up if one is lying
/// about the bay, bought from the NutriMax otherwise.
/datum/bot_goal/botany_supply
	var/item_type
	/// The supply's name (visit_supplies()): what's blocked for a while (botany_supply_blocked) when it can't be got.
	var/key

/datum/bot_goal/botany_supply/New(item_type, key)
	. = ..()
	src.item_type = item_type
	src.key = key

/datum/bot_goal/botany_supply/resolve_target(datum/bot_brain/bot)
	target = bot.find_botany_supply(item_type)

/datum/bot_goal/botany_supply/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/botany_errand/S = new
	if(istype(target, /obj/machinery/vending))
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/vend_products(list(item_type)))
	else
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/take_target())
	return list(S)

/datum/bot_goal/botany_supply/on_give_up(datum/bot_brain/bot)
	LAZYSET(bot.botany_supply_blocked, key, world.time + 2 MINUTES)

/datum/bot_strategy/botany_errand/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/datum/bot_step/take_target/execute(datum/bot_brain/bot)
	return bot.take_botany_item(bot.current_goal?.target) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Buys each of products in turn: press the button, pick the item up off the vendor's tray.
/datum/bot_step/paced/vend_products
	/// What to buy, a type for each press of the vendor's button.
	var/list/products
	var/list/pending
	/// What the last press put out on the vendor's tray, to pick up on the next click.
	var/obj/item/dispensed
	var/got = 0

/datum/bot_step/paced/vend_products/New(list/products)
	. = ..()
	src.products = products

/datum/bot_step/paced/vend_products/start(datum/bot_brain/bot)
	pending = products.Copy()
	dispensed = null
	got = 0
	return bot.owner.Adjacent(bot.current_goal?.target)

/datum/bot_step/paced/vend_products/do_click(datum/bot_brain/bot)
	if(dispensed)
		var/obj/item/I = dispensed
		dispensed = null
		if(bot.take_botany_item(I))
			got++
		return TRUE
	if(!length(pending))
		return FALSE
	var/path = pending[1]
	pending.Cut(1, 2)
	dispensed = bot.vend_from(bot.current_goal?.target, path)
	return TRUE

/datum/bot_step/paced/vend_products/finish(datum/bot_brain/bot)
	return got ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Fills the carried bucket at the nearest water tank or sink.
/datum/bot_goal/fill_bucket

/datum/bot_goal/fill_bucket/resolve_target(datum/bot_brain/bot)
	target = bot.find_water_source()

/datum/bot_goal/fill_bucket/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/botany_errand/S = new
	S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/fill_bucket())
	return list(S)

/datum/bot_goal/fill_bucket/on_give_up(datum/bot_brain/bot)
	LAZYSET(bot.botany_supply_blocked, "water", world.time + 1 MINUTES)

/// One click per scoop until the bucket is full - the tank gives amount_per_transfer_from_this
/// a click (glass/afterattack()), a sink the same (sink/attackby()).
/datum/bot_step/paced/fill_bucket
	var/obj/item/reagent_containers/glass/bucket/bucket
	var/last_volume = -1

/datum/bot_step/paced/fill_bucket/start(datum/bot_brain/bot)
	bucket = bot.carried_botany_item(/obj/item/reagent_containers/glass/bucket)
	last_volume = -1
	return bucket && bot.owner.Adjacent(bot.current_goal?.target)

/datum/bot_step/paced/fill_bucket/do_click(datum/bot_brain/bot)
	if(QDELETED(bucket) || bucket.reagents.holder_full())
		return FALSE
	if(bucket.reagents.total_volume == last_volume)
		return FALSE //the last scoop didn't add anything - the tank's dry
	last_volume = bucket.reagents.total_volume
	if(clicks == 0)
		bot_log(bot, "filling [bucket] at [bot.current_goal?.target]")
	return bot.botany_use(bucket, bot.current_goal?.target)

/datum/bot_step/paced/fill_bucket/finish(datum/bot_brain/bot)
	var/ok = !QDELETED(bucket) && bucket.reagents.total_volume >= BOT_BUCKET_POUR
	bucket = null
	return ok ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Seeds to plant: out of the seed extractor if there's produce in the bag to put through it,
/// otherwise a few different packets from the MegaSeed Servitor.
/datum/bot_goal/get_seeds

/datum/bot_goal/get_seeds/resolve_target(datum/bot_brain/bot)
	target = bot.find_seed_source()

/datum/bot_goal/get_seeds/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/botany_errand/S = new
	if(istype(target, /obj/machinery/seed_extractor))
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/extract_seeds(target, 1))
	else
		var/count = clamp(bot.empty_workplace_trays(), 1, 4)
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/paced/vend_products(bot.choose_crops_to_buy(target, count)))
	return list(S)

/datum/bot_goal/get_seeds/on_give_up(datum/bot_brain/bot)
	LAZYSET(bot.botany_supply_blocked, istype(target, /obj/machinery/seed_extractor) ? "seed_extractor" : "seed_vendor", world.time + 2 MINUTES)

/// Feeds produce from the bag into the seed extractor, one piece per click, and picks up the
/// seeds it drops on its tile (seedify(), seed_extractor.dm). One piece per crop not already
/// carried as seeds, up to `species` crops.
/datum/bot_step/paced/extract_seeds
	var/obj/machinery/seed_extractor/extractor
	/// How many different crops to make seeds of in one go.
	var/species = 1
	/// Only this species (a project's), instead of any kitchen crop.
	var/only_type
	var/list/queue
	/// The seed packets the extractor has put out, to pick up.
	var/list/fresh_seeds
	var/got = 0

/datum/bot_step/paced/extract_seeds/New(obj/machinery/seed_extractor/E, species)
	. = ..()
	extractor = E
	src.species = species

/datum/bot_step/paced/extract_seeds/start(datum/bot_brain/bot)
	if(QDELETED(extractor) || !bot.owner.Adjacent(extractor))
		return FALSE
	got = 0
	fresh_seeds = list()
	queue = list()
	var/list/have = list()
	for(var/obj/item/seeds/S as anything in bot.carried_seeds())
		if(!only_type || bot_seed_is_plain(S, only_type))
			have[S.plantname] = TRUE
	for(var/obj/item/G in bot.carried_produce())
		if(length(queue) >= species)
			break
		var/obj/item/seeds/sd = G.bot_plant_seed()
		if(!sd || have[sd.plantname])
			continue
		if(only_type ? !bot_seed_is_plain(sd, only_type) : !bot.is_stockable(G))
			continue
		have[sd.plantname] = TRUE
		queue += G
	return length(queue)

/datum/bot_step/paced/extract_seeds/do_click(datum/bot_brain/bot)
	if(QDELETED(extractor) || !bot.owner.Adjacent(extractor))
		return FALSE
	while(length(fresh_seeds))
		var/obj/item/seeds/S = fresh_seeds[1]
		fresh_seeds.Cut(1, 2)
		if(QDELETED(S) || S.loc != extractor.loc)
			continue
		if(bot.take_botany_item(S))
			got++
		return TRUE
	while(length(queue))
		var/obj/item/reagent_containers/food/snacks/grown/G = queue[1]
		queue.Cut(1, 2)
		if(QDELETED(G) || !(G in bot.carried_produce()))
			continue
		var/list/before = list()
		for(var/obj/item/seeds/S in extractor.loc)
			before += S
		bot_log(bot, "putting [G] through [extractor]")
		if(!bot.botany_use(G, extractor))
			continue
		for(var/obj/item/seeds/S in extractor.loc)
			if(!(S in before))
				fresh_seeds += S
		return TRUE
	return FALSE

/datum/bot_step/paced/extract_seeds/finish(datum/bot_brain/bot)
	queue = null
	fresh_seeds = null
	return got ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

// ---------------------------------------------------------------------------------------------
// Delivering the harvest
// ---------------------------------------------------------------------------------------------

/// Empties the plant bag into the smartfridge the kitchen shares - after keeping back seeds of
/// what was harvested at the seed extractor, if the bot has none left to replant with.
/datum/bot_goal/stock_produce
	var/obj/machinery/seed_extractor/extractor

/datum/bot_goal/stock_produce/resolve_target(datum/bot_brain/bot)
	target = bot.find_produce_fridge()
	if(length(bot.carried_seeds()) < 3)
		extractor = bot.find_seed_extractor()

/datum/bot_goal/stock_produce/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/botany_errand/S = new
	S.steps = list()
	if(extractor)
		var/datum/bot_step/move_to/to_extractor = new
		to_extractor.step_target = extractor
		S.steps += to_extractor
		var/datum/bot_step/paced/extract_seeds/extract = new(extractor, 2)
		extract.optional = TRUE
		S.steps += extract
	S.steps += new /datum/bot_step/move_to()
	S.steps += new /datum/bot_step/paced/load_fridge()
	return list(S)

/datum/bot_goal/stock_produce/on_success(datum/bot_brain/bot)
	bot.continue_botany_round()

/datum/bot_goal/stock_produce/on_give_up(datum/bot_brain/bot)
	bot.next_botany_check_time = world.time + 1 MINUTES //nowhere to put it right now

/// Empties the bag into the fridge in one go (the fridge takes what the bag holds of crops, seed packets and blooms: smartfridge/attackby()),
/// as a player does, when nothing in it is an experiment's or a line's (fridge_takes_the_bag()); then takes a few seed packets back
/// out of the fridge to replant with. With an experiment's produce in the bag the crops go in by hand, one at a time. That was every
/// bag with a seed packet in it, which is most of them: a botanist stood at the fridge for four minutes taking sixty apples out of the bag
/// and into the fridge, one at a time (batch bm5_ev1: run3 Ash Kowalski, run4 Jude Marlowe, run8 Elliot Mbeki, 44 to 66 pickups each).
/datum/bot_step/paced/load_fridge
	max_clicks = 30
	/// How much produce was in the bag when it began, so the step can tell it emptied some.
	var/before = 0
	/// The whole bag has gone in.
	var/dumped = FALSE

/datum/bot_step/paced/load_fridge/start(datum/bot_brain/bot)
	before = bot.carried_produce_count()
	dumped = FALSE
	var/obj/machinery/smartfridge/F = bot.current_goal?.target
	return istype(F) && bot.carried_plant_bag() && bot.owner.Adjacent(F)

/datum/bot_step/paced/load_fridge/do_click(datum/bot_brain/bot)
	var/obj/machinery/smartfridge/F = bot.current_goal?.target
	var/obj/item/storage/bag/plants/bag = bot.carried_plant_bag()
	if(!bag || QDELETED(F) || !bot.owner.Adjacent(F))
		return FALSE
	if(dumped)
		return bot.take_seeds_back_from(F)
	if(!bot.carried_produce_count())
		return FALSE
	if(bot.fridge_takes_the_bag(F, bag))
		dumped = TRUE
		bot_log(bot, "stocking [F] with [before] piece\s of produce")
		return bot.botany_use(bag, F)
	for(var/obj/item/reagent_containers/food/snacks/grown/G in bag)
		if(bot.is_stockable(G))
			return bot.botany_use(G, F)
	return FALSE

/datum/bot_step/paced/load_fridge/finish(datum/bot_brain/bot)
	var/obj/item/storage/bag/plants/bag = bot.carried_plant_bag()
	if(bag)
		bot.put_away_botany(bag)
	bot.look_at_fridge() //it's standing in front of it, and has just filled it
	return (!before || bot.carried_produce_count() < before) ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// Whether the plant bag can go into the fridge whole: everything in it that the fridge would take is a crop for the kitchen, a plain
/// crop's seed packet or a harvest nobody has plans for. Not an experiment's or a line's produce, nor a project's seeds or a line's
/// stock (which the ordinary round doesn't plant: is_reserved_seed()).
/datum/bot_brain/proc/fridge_takes_the_bag(obj/machinery/smartfridge/F, obj/item/storage/bag/plants/bag)
	for(var/obj/item/I in bag)
		if(!F.accept_check(I))
			continue
		var/obj/item/reagent_containers/food/snacks/grown/G = I
		if(istype(G))
			if(!is_stockable(G))
				return FALSE
		else if(istype(I, /obj/item/seeds))
			if(!is_crop_seed(I))
				return FALSE
		else
			var/obj/item/grown/loose = I
			if(!istype(loose) || !loose.bot_is_harvest() || is_line_lot(loose) || bot_seed_is_experimental(loose.seed) || bot_botany_recipe_of(loose))
				return FALSE
	return TRUE

/// A few different crops' seed packets out of the fridge once the bag has gone in, so the next replant isn't a trip to the vendor: the
/// packet of a crop the bay has least of, one at a time, with the fridge's own "release one" button (smartfridge/ui_act()). TRUE for a click.
/datum/bot_brain/proc/take_seeds_back_from(obj/machinery/smartfridge/F)
	if(length(carried_seeds()) >= BOT_BOTANY_SEEDS_KEPT)
		return FALSE
	var/list/have = list()
	for(var/obj/item/seeds/S as anything in carried_seeds())
		have[S.plantname] = TRUE
	var/list/growing = botany_crop_counts()
	var/obj/item/seeds/best
	var/best_count
	for(var/obj/item/seeds/S in F)
		if(have[S.plantname] || !is_crop_seed(S))
			continue
		var/count = growing[S.plantname] || 0
		if(!best || count < best_count)
			best = S
			best_count = count
	if(!best)
		return FALSE
	human_pause(F)
	if(QDELETED(F) || QDELETED(best) || best.loc != F || !owner.Adjacent(F))
		return FALSE
	var/held_before = held_item_count()
	make_hand_free()
	if(held_item_count() < held_before) //a hand emptied for it is an input of its own, and the button the next (hand_beat(), bot_human.dm)
		hand_beat()
		if(QDELETED(F) || QDELETED(best) || best.loc != F || !owner.Adjacent(F))
			return FALSE
	owner.face_atom(F)
	telemetry_ui_action(F, "release [best.name]")
	if(!owner.put_in_hands(best))
		return FALSE
	F.update_icon()
	bot_log(src, "took a pack of [best.plantname] seeds back out of [F]")
	if(beat_after_taking(best)) //bot_human.dm
		put_away_botany(best)
	return TRUE

#undef BOT_TRAY_WEED_LIMIT
#undef BOT_TRAY_PEST_LIMIT
#undef BOT_TRAY_POUR_MARGIN
#undef BOT_TRAY_TOXIC_LIMIT
#undef BOT_TRAY_TOXIC_OK
#undef BOT_TRAY_WATER_LOW
#undef BOT_TRAY_NUTRI_LOW
#undef BOT_TRAY_DRY
#undef BOT_TRAY_HURTING
#undef BOT_TRAY_TOXIC_HURTING
#undef BOT_BUCKET_POUR
#undef BOT_BOTANY_SUPPLY_REACH
#undef BOT_BOTANY_BAG_FULL
#undef BOT_BOTANY_SEEDS_KEPT
#undef BOT_BOTANY_PASS_MIN
#undef BOT_BOTANY_PASS_MAX
#undef BOT_BOTANY_REST_MIN
#undef BOT_BOTANY_REST_MAX
#undef BOT_BOTANY_URGENT

/// Whether this step is the one the bot's on: the strategy may have moved on, or been swapped for a shorter one, while a click
/// waited on its timer (an index past the end was a runtime: a job round's stops, in a shift where the crew came and went).
/datum/bot_brain/proc/on_this_step(datum/bot_step/S)
	var/list/steps = current_strategy?.steps
	return steps && current_step_index >= 1 && current_step_index <= length(steps) && steps[current_step_index] == S

// ---------------------------------------------------------------------------------------------
// What the kitchen's asked for
// ---------------------------------------------------------------------------------------------
// A cook with an order it can't make for want of a crop asks Botany over the radio (goals/recipe_engine.dm engine_ask_botany(): "Botany, is
// there any tomato going for the kitchen?") and it's kept in GLOB.bot_kitchen_wants. Nothing on Botany's side listened: the botanist planted
// whatever it had least of, and the cook asked again ten minutes later. A botanist with a headset on, that heard it, plants the crop in its
// next empty tray (buying the packet first if it has none), says so, and the ask lapses after twenty minutes or once a tray's growing it.

/datum/bot_brain
	/// The kitchen's asks it's answered: crop path -> when.
	var/list/kitchen_wants_answered

/// The seed packets of crops the kitchen asked Botany for over the radio in the last twenty minutes that no workplace tray is growing yet:
/// what a botanist with a headset on heard.
/datum/bot_brain/proc/kitchen_wanted_seeds()
	. = list()
	if(!length(GLOB.bot_kitchen_wants) || !istype(owner.ears, /obj/item/radio/headset) || owner.stat != CONSCIOUS)
		return
	var/list/growing
	for(var/crop in GLOB.bot_kitchen_wants)
		if(world.time > GLOB.bot_kitchen_wants[crop] + 20 MINUTES)
			continue
		for(var/seed_type in GLOB.bot_botany_crops)
			var/obj/item/seeds/S = seed_type
			if(!ispath(initial(S.product), crop))
				continue
			growing = growing || botany_crop_counts()
			if(!growing[initial(S.plantname)])
				. += seed_type
			break

/// Planted for the kitchen: said on the radio, once an ask.
/datum/bot_brain/proc/answer_kitchen_want(obj/item/seeds/S)
	for(var/crop in GLOB.bot_kitchen_wants)
		if(!ispath(S.product, crop))
			continue
		if(LAZYACCESS(kitchen_wants_answered, crop) >= GLOB.bot_kitchen_wants[crop])
			return
		LAZYSET(kitchen_wants_answered, crop, world.time)
		bot_log(src, "planted [S.plantname] for the kitchen")
		bot_tally("kitchen ask planted")
		if(prob(40 + 50 * sociability))
			var/crop_name = lowertext(S.plantname)
			say_after_typing(";" + bot_fresh_pick(src, list("[capitalize(crop_name)] going in for the kitchen.", "Planting [crop_name] for you, kitchen.", "Got some [crop_name] in, kitchen - give it a bit.")))
		return
