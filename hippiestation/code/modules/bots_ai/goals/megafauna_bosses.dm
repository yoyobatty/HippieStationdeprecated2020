// The bosses past the ash drake, for the megafauna hunt (goals/megafauna.dm): what a hunter reads off each one, and how close it stands.
// The hunt itself (find it, fight from the accelerator's reach, the pen, the way out, the chest) is the drake's; what changes from boss to
// boss is what's coming down and where to be:
//
//  - the colossus: death bolts, 25 brute each through any armour, flying at five tiles a second. A shotgun of six at whoever it's after, a
//    spiral of eighty, the four or eight straight lines, a scatter all round. Nothing on the floor warns of them: the bolts themselves are
//    the tell, and a player sidesteps the line one's on. It walks a tile a second, so two tiles off is safe enough from its blow.
//  - bubblegum: the charge. A red mark where it'll end up, two tiles past whoever it's after, and the wind-up (it stands still, red), then
//    it comes down the line faster than anybody runs: off the line during the wind-up. Its hallucinations charge the same way for less.
//    Whoever stands in blood gets the hands: up out of the pool under them, a fraction of a second before they rend. Out of the blood.

/// world param bot-boss-reads=off: hunters fight these bosses blind to their tells, the drake's read only (the A/B for this file)
GLOBAL_VAR_INIT(bot_boss_reads_off, world.params["bot-boss-reads"] == "off")

/// What the miners call it on the radio and in the log, from its type
/proc/bot_boss_kind(mob/living/M)
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/dragon))
		return "drake"
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/colossus))
		return "colossus"
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/bubblegum))
		return "bubblegum"
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/blood_drunk_miner))
		return "blood-drunk miner"
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/hierophant))
		return "hierophant"
	if(istype(M, /mob/living/simple_animal/hostile/megafauna/legion))
		return "Legion"
	return "megafauna"

/// Whether this is part of a Legion fight: any of Legion's bodies (it splits in two each time it dies, five sizes down) or the skulls they send
/proc/bot_legion_part(mob/living/L)
	return istype(L, /mob/living/simple_animal/hostile/megafauna/legion) || istype(L, /mob/living/simple_animal/hostile/asteroid/hivelordbrood/legion)

/// The Legion body to fight next: the smallest one in sight, then the nearest. A player kills the little ones off first. Picked the other way
/// round, every split doubles what's coming at it, and the last level is sixteen of them sending skulls. This way there are never more than
/// five or so up at once. Null when none is left near.
/datum/bot_goal/megafauna_hunt/proc/next_legion(datum/bot_brain/bot)
	var/mob/living/carbon/human/H = bot.owner
	var/mob/living/simple_animal/hostile/megafauna/legion/best
	for(var/mob/living/simple_animal/hostile/megafauna/legion/L in view(BOT_SIGHT_RANGE + 4, H))
		if(L.stat == DEAD || QDELETED(L))
			continue
		if(!best || L.maxHealth < best.maxHealth || (L.maxHealth == best.maxHealth && get_dist(H, L) < get_dist(H, best)))
			best = L
	return best

/// Each look of a Legion fight: onto the next body when this one's gone or a smaller one's in sight. TRUE if there's one to fight.
/datum/bot_goal/megafauna_hunt/proc/retarget_legion(datum/bot_brain/bot)
	var/mob/living/simple_animal/hostile/megafauna/legion/L = next_legion(bot)
	if(!L)
		return FALSE
	if(L != boss)
		if(QDELETED(boss) || boss.stat == DEAD)
			bot_log_verbose(bot, "MEGAFAUNA: that one's down, on to the next ([L.maxHealth] health) at [bot_coord(get_turf(L))]")
		boss = L
		target = L
		last_boss_d = null
	return TRUE

/datum/bot_goal/megafauna_hunt/proc/boss_word()
	return boss_kind || "megafauna"

/// Whether nothing can touch it now: the drake up in its swoop
/datum/bot_goal/megafauna_hunt/proc/boss_aloft()
	var/mob/living/simple_animal/hostile/megafauna/dragon/D = boss
	return istype(D) && !QDELETED(D) && D.swooping

/// The health share it heals at in this fight (a core, then a pen): past 40 hurt a body slows, and against the colossus a miner that can't
/// keep circling eats the next spread (gym: whole, it circled eight seconds without a hit; slowed at 56 health, three hits in two seconds)
/// The colossus heals sooner. Three of a volley's bolts are 75, and Max Adeyemi walked into the fight at 74 with a core in hand and went down
/// to the first volley (Bot Shift batch real_b124_colossus run1).
/datum/bot_goal/megafauna_hunt/proc/heal_at()
	if(boss_kind == "colossus")
		return 0.8
	return circles_it() ? 0.65 : BOT_MEGAFAUNA_PEN_AT

/// Bubblegum red and fast (blood_enrage(), after it comes up out of the blood): seven seconds of it coming straight in for the melee,
/// and a player backs off for them. Pushed in on, it stood at one tile from it and was torn up (gym, 2026-12-09).
/datum/bot_goal/megafauna_hunt/proc/bubblegum_enraged()
	var/mob/living/simple_animal/hostile/megafauna/bubblegum/B = boss
	return istype(B) && !QDELETED(B) && B.enrage_till > world.time

/// How long a fight goes before it's given up as going nowhere: bubblegum backs off from whoever it's after, and a won fight ran past six
/// minutes (gym: 580 of 2500 left at the six minutes, the miner whole)
/datum/bot_goal/megafauna_hunt/proc/fight_limit()
	return (boss_kind == "bubblegum" || boss_kind == "Legion") ? 10 MINUTES : BOT_MEGAFAUNA_FIGHT_LIMIT

/// How it scores standing `d` tiles off the boss in a fight (best_tile()): never beside it while it can bite, and two off as much as each boss allows.
/// A boss that walks in can bite from two off: on its AI tick it takes its step and then bites whoever's beside it, in the one call
/// (hostile.dm MoveToTarget()), and the miner never gets a look in between. The drake's swings in the gym had that in 6 of 42 (2026-12-12).
/datum/bot_goal/megafauna_hunt/proc/spacing_score(d, aloft)
	if(d <= 1)
		return aloft ? 0 : -80 //up there it bites nothing
	if(d == 3 && bubblegum_enraged())
		return -25
	if(d != 2)
		return 0
	switch(boss_kind)
		if("drake")
			return aloft ? -15 : -70 //its step and its bite, and its breath is on whoever's at two before they can move
		if("colossus")
			return -60 //its step and its blow
		if("hierophant")
			return -25 //at one its 3x3 blast's round whoever's beside it, and at two it blinks in
		if("blood-drunk miner")
			return -25 //its saw is a flurry at one, and it dashes to whoever's at five; three is where the accelerator reaches and it doesn't
		if("bubblegum")
			if(bubblegum_enraged())
				return -60
			return 0 //it keeps five tiles off whoever it's after (retreat_distance): the accelerator's three is a push in, and two is where it lands
		if("Legion")
			var/mob/living/simple_animal/hostile/megafauna/legion/L = boss
			return (istype(L) && L.charging) ? -70 : -5 //it keeps five off as bubblegum does, but spinning it comes straight in
	return -20

/datum/bot_goal/megafauna_hunt
	/// When the colossus's red flash before a spiral was seen, and when the spiral will be over (bot_colossus_judges())
	var/spiral_seen_at = 0
	var/spiral_until = 0

/// The colossus flashes red and says "Judgement." before a spiral (colossus.dm select_spiral_attack()). Every hunt after it within sight
/// takes that in: eight seconds of bolts, one every decisecond, round its sixteen lines. The double one starts a second later.
/proc/bot_colossus_judges(mob/living/simple_animal/hostile/megafauna/colossus/C, double)
	for(var/datum/bot_goal/megafauna_hunt/G as anything in GLOB.bot_megafauna_hunts.Copy())
		if(QDELETED(G.hunter) || G.hunter.current_goal != G)
			GLOB.bot_megafauna_hunts -= G
			continue
		if(G.boss == C && get_dist(G.hunter.owner, C) <= BOT_SIGHT_RANGE + 2)
			G.spiral_seen_at = world.time
			G.spiral_until = world.time + (double ? 9 SECONDS : 8 SECONDS)

/// Whether it's got the spiral in mind now: from a reaction time after the flash till the last bolts are past
/datum/bot_goal/megafauna_hunt/proc/spiral_on()
	return GLOB.bot_boss_reads_off ? FALSE : (world.time >= spiral_seen_at + reaction(hunter) && world.time < spiral_until + 5)

/// How far `T` is from the nearest of the colossus's sixteen spiral lines out from `C`, in tiles. At three tiles out the lines are a tile
/// apart and there's no standing between them. At six it's more than two.
/proc/bot_spiral_gap(turf/T, turf/C)
	var/dx = T.x - C.x
	var/dy = T.y - C.y
	. = sqrt(dx * dx + dy * dy)
	for(var/k in 0 to 15)
		var/a = k * 22.5
		if(dx * sin(a) + dy * cos(a) <= 0)
			continue
		. = min(., abs(dx * cos(a) - dy * sin(a)))

/// How close the colossus gets before the hunter backs off from it ahead of everything but its bolts. With range mods it shoots from five
/// tiles or more and has no need to be in at three.
/datum/bot_goal/megafauna_hunt/proc/colossus_too_close(reach)
	return reach >= 5 ? 3 : 2

/// Which way round the colossus the hunter circles: 1 one way, -1 the other (boss_move_score()), and how many looks it's found no way on that way
/datum/bot_goal/megafauna_hunt/var/orbit = 1
/datum/bot_goal/megafauna_hunt/var/orbit_stuck = 0

/// What else a boss's fight scores for a tile, on top of the spacing: the colossus's bolts go where the miner was when it fired, five tiles a
/// second, and its shotgun's six spread a tile and a half either side at three tiles. A miner circling it one way keeps ahead of its aim: two
/// tiles on by the time they get there. Stepping back and forth across the aim, the next shot comes where it steps back to (gym: a sidestep
/// put a miner into the rest of the spread, 75 at once). So round it at the accelerator's reach, one way, never standing.
/datum/bot_goal/megafauna_hunt/proc/boss_move_score(turf/T, turf/here, d, reach)
	// Bubblegum keeps five tiles off whoever it's after, and the accelerator reaches three: a hunter that waits for it to come stands at five
	// for minutes, the two of them looking at each other (gym: ten minutes and 41 shots, 1060 of 2500 left). No shot for a few seconds and
	// nothing coming: in at it.
	// The drake: out at the accelerator's reach. It walks at whoever it's after, so a miner holding at reach has a step in hand when it
	// comes on, and its breath takes longer to get there. With two range mods (reach five) the miner still stood at two and three, where 20
	// of its 26 fire hits were (gym, 2026-12-12).
	if(boss_kind == "drake")
		return boss_aloft() ? 0 : min(d, reach) * 5
	// Legion: away from every body of it that's spinning, as far as the room allows, and not beside any of them
	if(boss_kind == "Legion")
		var/spun = FALSE
		. = 0
		for(var/mob/living/simple_animal/hostile/megafauna/legion/L in range(7, T))
			if(L.stat == DEAD)
				continue
			var/off = get_dist(T, L)
			if(L.charging)
				spun = TRUE
				. += min(off, 6) * 6
			if(off <= 1)
				. -= 60
		if(spun)
			return
	// Not stood still in blood: its hands come up under the tile the miner was on when it reached for them, and rend four deciseconds
	// later (bubblegum.dm bloodsmack()). A step in that time and they rend nothing. In blood, those smacks were most of what hurt the
	// hunter (gym, 2026-12-12).
	. = . || 0
	if(boss_kind == "bubblegum" && T == here && bot_bloody_turf(here))
		. -= 15
	if(boss_kind == "bubblegum" || boss_kind == "Legion")
		if(world.time > max(last_shot_at, fight_started) + 3 SECONDS && !bubblegum_enraged() && d >= 2)
			return . + (get_dist(here, boss) - d) * 15
		return .
	if(!circles_it())
		return 0
	. = 0
	// Off its eight lines: the colossus's volleys go out along them (dir_shots(), the cardinals then the diagonals), and from three
	// tiles a bolt's there in under three deciseconds, past dodging. The tiles between the lines are where a player circles it.
	if(boss_kind == "colossus")
		var/turf/C = get_turf(boss)
		var/lx = abs(T.x - C.x)
		var/ly = abs(T.y - C.y)
		if(!lx || !ly || lx == ly)
			. -= 20
		// Its blast is six bolts aimed at the tile the miner's on as it fires, there in half a second from five tiles. Stood still, the
		// miner took all of one for 75 (gym, 2026-12-12).
		if(T == here)
			. -= 15
	// Not where there's no stepping aside, a one-wide tunnel running at it. A miner kept its distance by backing into the tunnel it came in
	// by, and every shot down the tunnel hit it (gym, 2026-12-10: three hits in seven seconds on one row).
	var/toward = get_dir(T, get_turf(boss))
	if(toward)
		var/aside = 0
		for(var/side_dir in list(turn(toward, 90), turn(toward, -90)))
			var/turf/side = get_step(T, side_dir)
			if(side && !side.density && !is_blocked_turf(side, TRUE) && !bot_turf_is_deadly(side))
				aside++
		if(!aside)
			. -= 40
		else if(aside == 1)
			. -= 10
	// A spiral coming or going on: out to six or seven tiles and between its lines, as a player backs off when it flashes red. At the
	// accelerator's three tiles its lines are a tile apart and nowhere is off them.
	if(boss_kind == "colossus" && spiral_on())
		var/turf/C = get_turf(boss)
		var/gap = bot_spiral_gap(T, C)
		var/far = get_dist(T, C)
		. += min(far, 7) * 10 - max(far - 7, 0) * 15
		if(gap < 1)
			. -= 30
		else if(gap < 1.5)
			. -= 10
		return
	// Never in closer than its reach, bolts or none. Dodging a full air of them with only the lines counted, miners drifted in to two and three
	// tiles, where one blast is four bolts at once from too close to see (gym b23: all 4 deaths).
	if(d < reach)
		. -= (reach - d) * 15
	// The air full of its bolts (a spiral, a volley of eight, the random scatter): standing in a gap between the lines beats walking across
	// them, so no circling now. Not for the shotgun's six: those come at where it stands, and stopping for them is the hit
	if(bolts_up >= 8)
		return
	if(T == here)
		return . - 25
	if(d == reach)
		. += 6
	// Which way round this step goes: the cross product of here-from-it and the step
	var/turf/B = get_turf(boss)
	var/cross = (here.x - B.x) * (T.y - here.y) - (here.y - B.y) * (T.x - here.x)
	if(cross * orbit > 0)
		. += 14
	else if(cross * orbit < 0)
		. -= 6

/// How long a bolt takes over a tile, from how far the ones it's watched went between looks: the bolt's own speed var says two
/// deciseconds and they flew one (gym r12: 0.86-0.89 ds a tile over 140-470 tiles), so it's read off them as a player sees them fly
/datum/bot_goal/megafauna_hunt/proc/bolt_tile_time(obj/item/projectile/P, fx, fy)
	if(!bolt_seen)
		bolt_seen = list()
	var/key = REF(P)
	var/list/was = bolt_seen[key]
	if(was && world.time > was[3])
		var/moved = sqrt((fx - was[1]) ** 2 + (fy - was[2]) ** 2)
		if(moved >= 1)
			var/seen = (world.time - was[3]) / moved
			bolt_speed_seen = bolt_speed_seen ? bolt_speed_seen * 0.8 + seen * 0.2 : seen
	bolt_seen[key] = list(fx, fy, world.time)
	if(length(bolt_seen) > 200)
		bolt_seen.Cut(1, 101)
	return clamp(bolt_speed_seen || 1, 0.3, 4)

/datum/bot_goal/megafauna_hunt
	/// Bolt -> list(x, y, time) where it was last seen (bolt_tile_time())
	var/list/bolt_seen
	/// Deciseconds a tile its bolts have been seen to fly at
	var/bolt_speed_seen = 0
	/// How many of its bolts were in the air at the last look
	var/bolts_up = 0

/// The bosses that shoot where the miner stands (the colossus's bolts, the blood-drunk miner's accelerator): circled, never stood by
/datum/bot_goal/megafauna_hunt/proc/circles_it()
	return boss_kind == "colossus" || boss_kind == "blood-drunk miner"

/// After the fight's step: no way on round it the way it's going (a wall, the room's end) for a few looks, the other way round
/datum/bot_goal/megafauna_hunt/proc/note_orbit(turf/was, turf/now)
	if(!circles_it() || QDELETED(boss))
		return
	var/turf/B = get_turf(boss)
	var/cross = (was.x - B.x) * (now.y - was.y) - (was.y - B.y) * (now.x - was.x)
	if(now != was && cross * orbit > 0)
		orbit_stuck = 0
		return
	if(++orbit_stuck >= 3)
		orbit = -orbit
		orbit_stuck = 0

/// How far off it was at the last look of the fight (shot_falls_short())
/datum/bot_goal/megafauna_hunt/var/last_boss_d

/// Whether a shot now would stop short: the accelerator's bolt goes three tiles and no more, and bubblegum backs off to five tiles from
/// whoever it's after (retreat_distance). Shot at the edge of the reach while it backs off, three in four missed (gym: 54 shots, 14 hits).
/datum/bot_goal/megafauna_hunt/proc/shot_falls_short(mob/living/H, reach)
	var/d = get_dist(H, boss)
	. = (boss_kind == "bubblegum" || boss_kind == "Legion") && d >= reach && !isnull(last_boss_d) && d > last_boss_d
	last_boss_d = d

/// Blood bubblegum's hands can come up through (bubblegum.dm get_pools())
/proc/bot_bloody_turf(turf/T)
	for(var/obj/effect/decal/cleanable/C in T)
		if(C.can_bloodcrawl_in())
			return TRUE
	return FALSE

/// The tiles a walk_towards() from `start` to `dest` crosses: a diagonal step while it's off both axes, then straight on. That's how bubblegum
/// and its hallucinations charge, and a straight line drawn from it to where the charge ends missed tiles they went through. A miner
/// dodged off one line on to another's real path and took the hit (gym b23).
/proc/bot_walk_path(turf/start, turf/dest)
	. = list(start)
	var/turf/T = start
	for(var/i in 1 to 30)
		if(T == dest)
			break
		T = get_step(T, get_dir(T, dest))
		if(!T)
			break
		. += T

/// The things a boss brings into its fight with it, that a hunter shoots as part of that fight: bubblegum's slaughterlings and hallucinations
/proc/bot_boss_minion(mob/living/L)
	return istype(L, /mob/living/simple_animal/hostile/asteroid/hivelordbrood/slaughter) || istype(L, /mob/living/simple_animal/hostile/megafauna/bubblegum/hallucination)

/// Adds to `danger` (turf -> hurt) what this boss has coming that the hunter has taken in: bolts in the air and where they'll be in the next
/// second, a charge's line, the hands coming up through the blood. `still` gets the key of each tell it saw, so read_danger() remembers it.
/datum/bot_goal/megafauna_hunt/proc/read_boss_tells(datum/bot_brain/bot, list/danger, list/still)
	var/turf/here = get_turf(bot.owner)
	if(!here || GLOB.bot_boss_reads_off)
		return
	// Bolts in the air: where each one will be in the next second, from where it is and which way it flies, a half tile at a time
	if(circles_it())
		bolts_up = 0
		for(var/obj/item/projectile/P in range(9, here))
			if(!P.fired || P.paused || P.firer != boss)
				continue
			bolts_up++
			still[WEAKREF(P)] = TRUE
			still["seen [REF(P)]"] = TRUE
			if(!taken_in(bot, P))
				continue
			var/fx = P.x + P.pixel_x / world.icon_size
			var/fy = P.y + P.pixel_y / world.icon_size
			var/dx = sin(P.Angle)
			var/dy = cos(P.Angle)
			var/tile_time = bolt_tile_time(P, fx, fy)
			// A quarter tile at a time. At a half, a line across a tile's corner went between two looks, and the bolt hit a miner whose tile it
			// never read as on the line (gym, 2026-12-10: 7 of 18 hits).
			var/turf/last_T
			for(var/i in 0 to 40)
				var/f = i * 0.25
				if(f * tile_time > 10)
					break
				var/turf/T = locate(round(fx + dx * f + 0.5), round(fy + dy * f + 0.5), here.z)
				if(!T || T.density)
					break
				// When it crosses the tile is what counts: soon, and whoever's on it or steps onto it is hit; in most of a second, whoever's
				// there now has stepped on long before (time-blind, it shied off every line a bolt would cross, and stepped onto the ones about to)
				var/t = f * tile_time
				// and its line stays a line: the spiral fires the same sixteen from the same spot for eight seconds, the volleys the same
				// eight, so the far end of a bolt's line is where the next one comes too
				var/hurt = t <= 7 ? P.damage + 30 : 20
				var/list/crossed = list(T)
				// Across a corner the bolt goes by one of the two tiles beside it, the one its line crosses into first. Right at the corner
				// that's the north or south one, as a diagonal Move() goes. Miners standing just south of a south-west bolt's line, where
				// they read nothing coming, were hit there (gym, 2026-12-11).
				if(last_T && last_T.x != T.x && last_T.y != T.y)
					var/x0 = fx + dx * (f - 0.25)
					var/y0 = fy + dy * (f - 0.25)
					var/cross_x = (last_T.x + (T.x > last_T.x ? 0.5 : -0.5) - x0) / (dx * 0.25)
					var/cross_y = (last_T.y + (T.y > last_T.y ? 0.5 : -0.5) - y0) / (dy * 0.25)
					var/turf/by = (cross_y <= cross_x || abs(cross_x - cross_y) < 0.25) ? locate(last_T.x, T.y, here.z) : locate(T.x, last_T.y, here.z)
					if(by && !by.density)
						crossed += by
				last_T = T
				for(var/turf/C as anything in crossed)
					danger[C] = max(danger[C], hurt)
					if(C == here && !tells["seen [REF(P)]"])
						tells["seen [REF(P)]"] = world.time
						bot_log_verbose(bot, "MEGAFAUNA: bolt coming at me, [round(f * tile_time, 0.5)] ds off")
		return
	if(boss_kind == "hierophant")
		read_hierophant(bot, danger, still, here)
		return
	if(boss_kind == "Legion")
		read_legion(bot, danger, still, here)
		return
	if(boss_kind == "bubblegum")
		// The charge, its own and its hallucinations': the line from it to where it'll stop, from the wind-up on
		for(var/mob/living/simple_animal/hostile/megafauna/bubblegum/B in range(12, here))
			if(!B.charging || !B.charge_to)
				continue
			var/key = "[REF(B)] [B.charge_to.x],[B.charge_to.y]"
			still[key] = TRUE
			if(!taken_in_key(bot, key))
				continue
			// A hallucination tramples for 15 against its 30. At 35 a line of one weighed less than keeping its range did, and they were the most
			// of what hurt (gym b34: 44 a fight).
			var/hurt = istype(B, /mob/living/simple_animal/hostile/megafauna/bubblegum/hallucination) ? 60 : 70
			for(var/turf/T in bot_walk_path(get_turf(B), B.charge_to))
				danger[T] = max(danger[T], hurt)
				// It doesn't keep to the line exactly (walk_towards() cuts the corners): the tiles beside it count a bit
				for(var/turf/N in range(1, T))
					danger[N] = max(danger[N], round(hurt / 3))
		// The hands up out of the blood under someone: off that tile
		for(var/obj/effect/temp_visual/bubblegum_hands/E in range(4, here))
			still[WEAKREF(E)] = TRUE
			if(taken_in(bot, E))
				var/turf/T = get_turf(E)
				danger[T] = max(danger[T], 45)
		// Standing in blood is asking for the hands: a little worse than dry ground. Not more: at 24 the hunter kept off the blood and
		// into its charges, and won 3 of 16 against 7 of 14 (gym, 2026-12-12). Only while it's alive: dead, the arena's all blood and
		// nothing reaches up out of it, and the loot step waits off any tile that's a danger (gym r7: stepped about for ever by its chest)
		if(QDELETED(boss) || boss.stat == DEAD)
			return
		for(var/turf/T in range(2, here))
			for(var/obj/effect/decal/cleanable/C in T)
				if(C.can_bloodcrawl_in())
					danger[T] = max(danger[T], 12)
					break

/// As taken_in(), for a tell that isn't one object (a charge: the boss and where it's going)
/datum/bot_goal/megafauna_hunt/proc/taken_in_key(datum/bot_brain/bot, key)
	var/first = tells[key]
	if(!first)
		tells[key] = world.time
		return reaction(bot) <= 0
	return world.time - first >= reaction(bot)

/// The loot of a boss that drops it loose instead of in a chest (the blood-drunk miner's cleaving saw and accelerator): picked up where it
/// fell, up to four things of the types it drops. Then home with it, as with a chest.
/datum/bot_goal/megafauna_hunt/proc/take_loose_loot(datum/bot_brain/bot, datum/bot_step/staged/step)
	var/mob/living/carbon/human/H = bot.owner
	if(H.incapacitated())
		return step.again(bot, 5)
	if(!loot_got)
		loot_got = list()
	var/obj/item/next
	for(var/obj/item/I in range(2, fell_at))
		if(!isturf(I.loc) || I.anchored || (REF(I) in loot_taken))
			continue
		for(var/path in boss_loot)
			if(istype(I, path))
				next = I
				break
		if(next)
			break
	// The hierophant's death burst runs before its club drops: what's not down yet is waited for a few seconds, off the blasts of the burst.
	// With the club down already, it waits while the blasts are still going off near it. A hunter walked to the club through them and went
	// from 74 health to crit in a second (Bot Shift batch real_b113_hierophant run4, Rowan Kessler).
	if(!length(loot_got) && world.time < down_at + 15 SECONDS)
		var/list/near = read_danger(bot)
		if(next ? length(near) : world.time < down_at + 4 SECONDS)
			if(near[get_turf(H)])
				walk_one(bot, best_tile(bot, near, 1))
			else if(next && bot.pursue_target == next)
				bot.stop_pursuit()
			return step.again(bot, 1)
	if(next && length(loot_got) < 4)
		if(!H.Adjacent(next))
			// Still getting nearer, it keeps at it: a hunter that went off for air after the hierophant came back from sixty tiles off and
			// gave up on its club after twenty seconds of the walk (Bot Shift, 2026-12-12)
			var/dist = get_dist(H, next)
			if(dist < loot_nearest)
				loot_nearest = dist
				step.tries = 0
			if(++step.tries > 40)
				bot_log(bot, "MEGAFAUNA: can't get to [next]")
				next = null
			else
				if(bot.pursue_target != next)
					bot.pursue(next, "follow", force = TRUE)
				return step.again(bot, 5)
		if(next)
			bot.stop_pursuit()
			if(bot.try_pickup_target(next, TRUE))
				bot.stow_item(next) //the saw's too big for the bag: it stays in hand, and a hand on the floor's never taken twice
				loot_got += next.name
				LAZYADD(loot_taken, REF(next))
				LAZYADD(bot.spoils, WEAKREF(next))
				next.AddComponent(/datum/component/bot_boss_loot, boss_name)
				return step.again(bot, 5)
			if(++take_tries <= 5)
				return step.again(bot, 1 SECONDS)
	bot.megafauna_loot_home = TRUE
	bot_log(bot, "CAPSTONE: [boss_name]'s loot taken: [length(loot_got) ? english_list(loot_got) : "nothing I could carry"]")
	bot.telemetry_event("capstone", list("what" = "megafauna loot", "boss" = boss_name, "loot" = english_list(loot_got)))
	bot_tally("megafauna loot taken")
	bot_say(H, pick(";Got the [boss_word()]'s [length(loot_got) ? loot_got[1] : "gear"]. Heading home.", ";[capitalize(boss_word())]'s down. Coming back up."))
	step.stage = "gather"
	return step.again(bot, 1 SECONDS)

/// The hierophant's tells. Every hurt it does is a vortex blast, and a blast glows on its tile for six deciseconds before it goes off, so a
/// blast seen is a tile to be off (and stay off: one going off burns whoever steps onto it). Before the cross blasts a telegraph shows on
/// the miner's tile, two deciseconds ahead of the lines of blasts out from it, five tiles each way, the cardinals or the diagonals; before
/// it blinks the same, then a ring of blasts round where it's coming to. Its chasers walk at the miner leaving blasts behind them.
/datum/bot_goal/megafauna_hunt/proc/read_hierophant(datum/bot_brain/bot, list/danger, list/still, turf/here)
	var/mob/living/simple_animal/hostile/megafauna/hierophant/boss_h = boss
	var/beam = istype(boss_h) ? boss_h.beam_range : 5
	for(var/obj/effect/temp_visual/hierophant/V in range(8, here))
		var/turf/T = get_turf(V)
		var/is_blast = istype(V, /obj/effect/temp_visual/hierophant/blast)
		still[WEAKREF(V)] = TRUE
		if(!taken_in(bot, V))
			continue
		if(is_blast)
			danger[T] = max(danger[T], blast_hurt(bot, V, T == here))
		else if(istype(V, /obj/effect/temp_visual/hierophant/chaser))
			for(var/turf/N in range(1, T))
				danger[N] = max(danger[N], 30)
		else if(istype(V, /obj/effect/temp_visual/hierophant/telegraph/teleport))
			for(var/turf/N in range(1, T))
				danger[N] = max(danger[N], 45)
		else if(istype(V, /obj/effect/temp_visual/hierophant/telegraph))
			// The cross to come: which lines the sprite says (cardinal, diagonal, or the blink's and the 3x3's plain one: the tiles round it)
			danger[T] = max(danger[T], 45)
			var/list/dirs = istype(V, /obj/effect/temp_visual/hierophant/telegraph/cardinal) ? GLOB.cardinals : (istype(V, /obj/effect/temp_visual/hierophant/telegraph/diagonal) ? GLOB.diagonals : null)
			if(!dirs)
				for(var/turf/N in range(1, T))
					danger[N] = max(danger[N], 40)
				continue
			for(var/d in dirs)
				var/turf/L = T
				for(var/i in 1 to beam)
					L = get_step(L, d)
					if(!L)
						break
					danger[L] = max(danger[L], 40)

/// Legion's tells. Each body bites whoever's beside it, and a quarter of the time it spins and comes straight in for five seconds instead
/// of keeping five tiles off (charge_target()). It walks a tile in three tenths of a second then, slower than a miner runs, so the miner
/// keeps away from it in the open (boss_move_score()). Its skulls bite too, but they fly faster than anybody runs, so they're shot.
/datum/bot_goal/megafauna_hunt/proc/read_legion(datum/bot_brain/bot, list/danger, list/still, turf/here)
	for(var/mob/living/simple_animal/hostile/megafauna/legion/L in range(8, here))
		if(L.stat == DEAD)
			continue
		var/turf/at = get_turf(L)
		if(!L.charging)
			for(var/turf/N in range(1, at))
				danger[N] = max(danger[N], 40)
			continue
		var/key = "[REF(L)] spin"
		still[key] = TRUE
		if(!taken_in_key(bot, key))
			for(var/turf/N in range(1, at))
				danger[N] = max(danger[N], 40)
			continue
		// Spinning, it takes its step and bites in the one go (spacing_score()): two off is as bad as beside it
		for(var/turf/N in range(3, at))
			var/off = get_dist(N, at)
			danger[N] = max(danger[N], off <= 1 ? 80 : (off == 2 ? 60 : 15))
	// Its skulls bite whoever's beside them, and they fly a tile a decisecond: a tile beside one is a bite
	for(var/mob/living/simple_animal/hostile/asteroid/hivelordbrood/legion/skull in range(6, here))
		if(skull.stat == DEAD)
			continue
		for(var/turf/N in range(1, get_turf(skull)))
			danger[N] = max(danger[N], 15)

/// How bad a hierophant blast's tile is, from when the blast showed (taken_in()). It goes off six deciseconds after it shows and burns whoever walks onto
/// it for a moment after that. Then the tile's safe again. A whole miner steps a tile in about a decisecond, so a blast that's only just
/// shown can be stepped over, or stood on for a moment and left in time. When every blast read the same, the trails of blasts round a
/// miner boxed it in and it stood on one till it went off. That was most of the hits in a dozen gym fights (2026-12-11).
/datum/bot_goal/megafauna_hunt/proc/blast_hurt(datum/bot_brain/bot, obj/effect/temp_visual/hierophant/blast/B, on_it)
	var/age = world.time - (tells[WEAKREF(B)] || world.time)
	if(age >= 7.5)
		return 0
	var/goes_off = 6 - age
	if(goes_off <= 0)
		return 45 //going off now
	// The soonest it can be off the tile again: its next step, at its next look. A step lands at once, so a tile is stood on from the
	// moment it's picked.
	var/off_by = max(bot.owner.movement_delay(), 1) + 1
	if(on_it)
		return goes_off > off_by ? 10 : 45
	return goes_off > off_by + 0.5 ? 10 : 45

/// Whether one of the hierophant's vortex walls stands on it. Out of its own ruin it boxes whoever it's after in a ring of them eleven tiles
/// round for ten seconds (arena_trap()). They aren't dense, they just let nobody through (their CanPass()), so is_blocked_turf() misses
/// them, and a miner walked at one for a second and a half, picking the tile behind it every look, while blasts went off under it (gym,
/// 2026-12-11).
/proc/bot_vortex_walled(turf/T)
	return locate(/obj/effect/temp_visual/hierophant/wall) in T

#undef BOT_MEGAFAUNA_PEN_AT
#undef BOT_MEGAFAUNA_FIGHT_LIMIT
