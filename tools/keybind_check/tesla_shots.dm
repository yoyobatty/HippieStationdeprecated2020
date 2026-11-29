// The tesla ball's looks with a real client: the stock ball, then the ball lightning with four mini-balls, zapping grounding
// rods round the room, in the dark and lit. The ball is held still and the bolts are drawn to last 3 s, so the pictures catch
// them; its own zaps go on as well. Not part of the game:
// MAP=testbench HARNESS=tesla_shots.dm SENDER=shot.ps1 tools/keybind_check/run.sh tesla
// Pictures in data/previews/tesla_*.png, log in data/keycheck.txt.

GLOBAL_VAR_INIT(keycheck_running, FALSE)

/datum/preferences/save_preferences()
	return FALSE

/datum/preferences/save_character()
	return FALSE

/mob/playsound_local(turf/turf_source, soundin, vol as num, vary, frequency, falloff, channel = 0, pressure_affected = TRUE, sound/S, datum/gas_mixture/source_env)
	return

/client/playtitlemusic(vol = 85)
	return

/world/New()
	. = ..()
	spawn(0)
		while(!SSticker.initialized)
			sleep(5)
		GLOB.master_mode = "extended"
		SSticker.start_immediately = TRUE

/proc/kc_log(text)
	text2file(text, "data/keycheck.txt")

/client/New()
	. = ..()
	if(prefs)
		prefs.toggles &= ~(SOUND_ADMINHELP | SOUND_MIDI | SOUND_AMBIENCE | SOUND_LOBBY | SOUND_INSTRUMENTS | SOUND_SHIP_AMBIENCE | SOUND_PRAYERS | SOUND_ANNOUNCEMENTS)
	if(. && !GLOB.keycheck_running)
		GLOB.keycheck_running = TRUE
		spawn(50)
			tesla_shots_run(src)

// Held still for the pictures
/obj/singularity/energy_ball/move_the_basket_ball(move_amount)
	return

/proc/tesla_shot(name)
	text2file("tesla_[name]", "data/keycheck_shot")
	var/deadline = world.time + 15 SECONDS
	while(fexists("data/keycheck_shot") && world.time < deadline)
		sleep(1)

/area/bot_gym/tesla_shots
	name = "Tesla Shots"
	dynamic_lighting = DYNAMIC_LIGHTING_ENABLED

/// A 15 x 11 room in a block of wall, grounding rods round it; returns its middle and the rods
/proc/tesla_room(lit)
	var/datum/turf_reservation/res = SSmapping.RequestBlockReservation(35, 31)
	var/area/bot_gym/tesla_shots/A = new
	var/x0 = res.bottom_left_coords[1] + 10
	var/y0 = res.bottom_left_coords[2] + 10
	var/z = res.bottom_left_coords[3]
	for(var/turf/T in block(locate(res.bottom_left_coords[1], res.bottom_left_coords[2], z), locate(res.top_right_coords[1], res.top_right_coords[2], z)))
		var/area/old_area = T.loc
		old_area.contents -= T
		A.contents += T
		T.change_area(old_area, A)
		var/inside = T.x >= x0 && T.x < x0 + 15 && T.y >= y0 && T.y < y0 + 11
		T.ChangeTurf(inside ? /turf/open/floor/plating : /turf/closed/wall/r_wall)
	var/list/rods = list()
	for(var/list/at in list(list(1, 1), list(7, 0), list(13, 1), list(0, 5), list(14, 5), list(1, 9), list(7, 10), list(13, 9)))
		rods += new /obj/machinery/power/grounding_rod(locate(x0 + at[1], y0 + at[2], z))
	if(lit)
		for(var/lamp_x in list(x0 + 2, x0 + 12))
			var/obj/machinery/light/lamp = new(locate(lamp_x, y0 + 10, z))
			lamp.setDir(NORTH)
			lamp.update(FALSE)
	return list(locate(x0 + 7, y0 + 5, z), rods)

/proc/tesla_shots_run(client/C)
	fdel("data/keycheck_shot")
	fdel("data/keycheck_shots_done")
	var/wait_for_round = world.time + 3 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < wait_for_round)
		sleep(1 SECONDS)
	sleep(5 SECONDS)
	text2file("go", "data/keycheck_sendkeys")

	var/list/safe = tesla_room(TRUE)
	var/turf/safe_middle = safe[1]
	var/mob/living/carbon/human/H = new(safe_middle)
	H.mind_initialize()
	H.equipOutfit(/datum/outfit/job/engineer)
	H.status_flags |= GODMODE
	H.ckey = C.ckey
	sleep(3 SECONDS)
	for(var/lit in list(FALSE, TRUE))
		var/list/room = tesla_room(lit)
		var/turf/middle = room[1]
		var/list/rods = room[2]
		C.perspective = EYE_PERSPECTIVE
		C.eye = middle
		var/obj/singularity/energy_ball/ball = new(middle)
		for(var/i in 1 to 4)
			ball.new_mini_ball()
		// The stock ball first
		var/state = ball.icon_state
		var/ball_icon = ball.icon
		ball.icon = 'icons/obj/tesla_engine/energy_ball.dmi'
		ball.icon_state = "energy_ball"
		ball.update_state_glow()
		for(var/obj/singularity/energy_ball/mini in ball.orbiting_balls)
			mini.icon = ball.icon
			mini.icon_state = ball.icon_state
			mini.update_state_glow()
		sleep(1 SECONDS)
		tesla_shot("[lit ? "lit" : "dark"]_before")
		ball.icon = ball_icon
		ball.icon_state = state
		ball.set_emissive_glow("glow", alpha = 110)
		for(var/obj/singularity/energy_ball/mini in ball.orbiting_balls)
			mini.icon = ball_icon
			mini.icon_state = state
			mini.set_emissive_glow("glow", alpha = 110)
		for(var/n in 1 to 2)
			sleep(1 SECONDS)
			for(var/k in 1 to 3)
				tesla_bolt_draw(ball, pick(rods), 30)
			sleep(2)
			var/pieces = 0
			for(var/obj/effect/tesla_bolt/piece in range(10, middle))
				pieces++
			kc_log("[lit ? "lit" : "dark"] [n]: icon [ball.icon] [ball.icon_state], minis [length(ball.orbiting_balls)], bolt pieces [pieces]")
			tesla_shot("[lit ? "lit" : "dark"]_after[n]")
		for(var/obj/singularity/energy_ball/mini in ball.orbiting_balls)
			qdel(mini)
		qdel(ball)
		sleep(1 SECONDS)

	text2file("done", "data/keycheck_shots_done")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)
