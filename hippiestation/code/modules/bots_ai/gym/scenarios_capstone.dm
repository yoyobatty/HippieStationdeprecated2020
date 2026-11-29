// Bot Gym capstones (CAPSTONE_SCOPE_2026-11-29): the hardest things a player pulls off, one scenario each. They're long (minutes of gym
// time) and some only come right one time in a few: the bar for an apex bot is about one in three, as for a good player.

/// Capstone 8: Ambrosia Gaia off the mutation chain (vulgaris, deus, gaia), and on to breeding it for potency 100.
/datum/bot_scenario/botany/project/gaia_capstone
	name = "capstone: an apex mad scientist gets Ambrosia Gaia off the mutation chain and starts breeding it to 100 potency"
	desc = "The MegaSeed, mutation trays, Left 4 Zed and the seed extractor. The botanist works the mutation chain to Ambrosia Gaia, harvests it, and starts a breeding line for potency with 100 as the target."
	layout = list(
		"#############",
		"#B..........#",
		"#.H..H..H...#",
		"#...........#",
		"#.N..M..Z.t.#",
		"#...........#",
		"#.u.K.......#",
		"#############")
	recipe_type = /datum/botany_recipe/ambrosia_gaia
	time_limit = 600 SECONDS
	time_lapse = 10

/datum/bot_scenario/botany/project/gaia_capstone/post_spawn()
	..()
	pack(/obj/item/screwdriver)
	pack(/obj/item/multitool)

/datum/bot_scenario/botany/project/gaia_capstone/botany_check()
	var/datum/botany_line/line = brain.botany_line
	if(line && line.species == /obj/item/seeds/ambrosia/gaia && line.target_value == 100)
		return BOT_GYM_PASS
	return BOT_GYM_PENDING
