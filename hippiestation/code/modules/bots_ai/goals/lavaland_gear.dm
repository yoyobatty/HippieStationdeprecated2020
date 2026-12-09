// End-game gear (2026-12-09, the user's "I want to see bots getting some end game gear"): what comes out of a necropolis chest, off a tendril
// or a boss, put to use the way a miner who got it uses it. Before this a tendril chest's loot went in the bag and stayed there, a hardsuit
// out of one was taken to EVA as a find for the station (spoil_destination(), goals/exploring.dm), and nobody ever wore one.
//
//  - a suit out of a chest with better armour than the one on goes on, the helmet up with it: the berserker, cult and inquisitor hardsuits,
//    the H.E.C.K. suit
//  - a modkit out of a chest (lifesteal) goes on the accelerator, as a bought one does (fit_modkit, goals/megafauna.dm)
//  - the immortality talisman is used when it's going badly: hurt past a quarter with something on it, a player's way out of a fight
//  - what came out of a chest is the finder's: kept, not handed in at a desk (a design disk still goes to Science)
//
// How a bot comes to do this: gear_up_from_loot() is asked by the gear_up duty below (miners and explorers, between jobs), and straight
// after a chest is opened. dying_escape() is asked from mind_fauna() (goals/mining.dm), the miner's look at the beasts round it.

/// Hurt past this share of its health with a beast or a boss on it, the talisman's used
#define BOT_TALISMAN_AT 0.3

/// A thing out of a necropolis chest (the component bot_boss_loot, goals/megafauna.dm, says which)
/proc/bot_chest_loot(obj/item/I)
	return !!I?.GetComponent(/datum/component/bot_boss_loot)

/// How good a suit is to wear out on Lavaland: its melee armour, the blows that kill miners there
/proc/bot_suit_armour(obj/item/clothing/suit/S)
	if(!istype(S))
		return 0
	return S.armor?.melee || 0

/// A suit it carries that beats the one it has on, out of a chest, or null
/datum/bot_brain/proc/better_chest_suit()
	var/worn = bot_suit_armour(owner.wear_suit)
	var/obj/item/clothing/suit/best
	for(var/obj/item/clothing/suit/S in owner.GetAllContents())
		if(S == owner.wear_suit || !bot_chest_loot(S))
			continue
		if(!istype(S, /obj/item/clothing/suit/space/hardsuit) && !istype(S, /obj/item/clothing/suit/space/hostile_environment))
			continue
		var/armour = bot_suit_armour(S)
		if(armour > worn && (!best || armour > bot_suit_armour(best)))
			best = S
	return best

/// One thing done about the end-game gear it carries: a better suit on, or a chest's modkit onto the accelerator. TRUE if it did one.
/datum/bot_brain/proc/gear_up_from_loot()
	if(owner.incapacitated() || owner.stat)
		return FALSE
	var/obj/item/clothing/suit/S = better_chest_suit()
	if(S)
		var/old = owner.wear_suit
		if(wear(S, ITEM_SLOT_OCLOTHING))
			var/obj/item/clothing/suit/space/hardsuit/HS = S
			if(istype(HS) && !HS.suittoggled && !owner.head)
				HS.ToggleHelmet()
			bot_log(src, "LOOT: put on [S] in place of [old || "nothing"]")
			bot_tally("chest suits put on")
			bot_say(owner, pick("Look at this. [S] out of a necropolis chest.", "Trying on [S]. Fits!"))
			return TRUE
	var/obj/item/borg/upgrade/modkit/kit = modkit_to_fit()
	if(kit && bot_chest_loot(kit))
		return assign_goal(new /datum/bot_goal/fit_modkit(kit))
	return FALSE

/// Hurt past BOT_TALISMAN_AT with a beast or a boss on it and the talisman ready: it's used (ten seconds out of the world, nothing touches
/// it). TRUE if it was.
/datum/bot_brain/proc/dying_escape()
	if(owner.stat || owner.health > owner.maxHealth * BOT_TALISMAN_AT)
		return FALSE
	var/obj/item/immortality_talisman/T = find_carried_tool(/obj/item/immortality_talisman)
	if(!T || T.cooldown > world.time)
		return FALSE
	var/danger = FALSE
	for(var/mob/living/simple_animal/hostile/M in view(4, owner))
		if(M.stat == CONSCIOUS && (M.target == owner || get_dist(M, owner) <= 1))
			danger = TRUE
			break
	if(!danger || owner.incapacitated() || !ready_in_hand(T))
		return FALSE
	owner.changeNext_move(CLICK_CD_MELEE)
	bot_log(src, "LOOT: used [T] at [owner.health] health")
	bot_tally("immortality talismans used")
	INVOKE_ASYNC(T, TYPE_PROC_REF(/obj/item, attack_self), owner)
	return TRUE

/datum/bot_duty/gear_up
	name = "putting on end-game gear"
	jobs = list("Shaft Miner")
	tier = BOT_DUTY_WORK
	priority = 25
	interval_min = 100
	interval_max = 300

/// A bot with chest loot it hasn't put to use, between jobs: the suit on, the modkit fitted.
/datum/bot_duty/gear_up/applies_to(datum/bot_brain/bot)
	return ..() || bot.pursuit == BOT_PURSUIT_EXPLORE

/datum/bot_duty/gear_up/try_start(datum/bot_brain/bot)
	if(bot.state != BOT_STATE_WANDER)
		return FALSE
	return bot.gear_up_from_loot()

#undef BOT_TALISMAN_AT

/datum/bot_brain
	/// When it next reaches for a pen against the cold (warm_up_from_frost())
	var/next_frost_pen = 0

/// Frozen by a watcher's blast (it takes the body towards 50 K: basilisk.dm), a survival medipen: its leporazine brings the body back to
/// warm, as a miner does. Nothing did it, and a raider who'd brought down a tendril walked on frozen, its health running out with nobody at it,
/// and died (Bot Shift route4 run1, Shay Okonkwo, 230 burn, two survival pens in her bag). TRUE if it used one.
/datum/bot_brain/proc/warm_up_from_frost()
	if(owner.bodytemperature >= BODYTEMP_COLD_DAMAGE_LIMIT - 20 || world.time < next_frost_pen || owner.incapacitated())
		return FALSE
	if(owner.reagents?.has_reagent(/datum/reagent/medicine/leporazine))
		return FALSE //one in it already, working
	next_frost_pen = world.time + 4 SECONDS
	var/obj/item/reagent_containers/hypospray/medipen/pen
	for(var/obj/item/reagent_containers/hypospray/medipen/P in owner.GetAllContents())
		if(P.reagents?.has_reagent(/datum/reagent/medicine/leporazine))
			pen = P
			break
	if(!pen)
		return FALSE
	if(!ready_in_hand(pen))
		bot_log(src, "FROST: couldn't get [pen] out of [pen.loc] at [round(owner.bodytemperature)] K")
		return FALSE
	next_frost_pen = world.time + 15 SECONDS
	bot_log(src, "FROST: [pen] at [round(owner.bodytemperature)] K, [round(owner.health)] health")
	bot_tally("survival pens used against the cold")
	pen.melee_attack_chain(owner, owner)
	if(!pen.reagents?.total_volume)
		owner.dropItemToGround(pen) //spent
	return TRUE
