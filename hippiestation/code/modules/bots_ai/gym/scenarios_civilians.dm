// Bot Gym scenarios for the civilian and command jobs (goals/civilians.dm).
//
// Layout letters used here: C a stand-in crew member, h a chair, K a communications console, d the nuclear disk
// on a table, Q a morgue drawer (opening towards the bot's side), y a body.

/datum/bot_scenario/chat/mime_answers
	name = "mime answers with a gesture"
	desc = "A crew member asks the mime how it's doing, by name. A mime can't speak: the answer comes as a gesture, not as nothing at all."
	job = "Mime"
	layout = list(
		"#######",
		"#B.C..#",
		"#######")

/datum/bot_scenario/chat/mime_answers/post_spawn()
	..()
	bot.mind.miming = TRUE
	addtimer(CALLBACK(src, PROC_REF(ask)), 2 SECONDS)

/datum/bot_scenario/chat/mime_answers/proc/ask()
	visitor_says("Hey [bot.first_name()], how are you?")

/datum/bot_scenario/chat/mime_answers/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	for(var/line in transcript)
		if(findtext(line, "mimed it instead"))
			return BOT_GYM_PASS
	return BOT_GYM_PENDING

/datum/bot_scenario/duty/civilian
	time_limit = 60 SECONDS
	var/mob/living/carbon/human/visitor

/datum/bot_scenario/duty/civilian/post_spawn()
	var/turf/T = first_marker("C")
	if(T)
		visitor = stand_in(T, "Casey Visitor")

/datum/bot_scenario/duty/civilian/clown
	name = "clown puts on a show for a passer-by"
	desc = "Somebody stood nearby, a bike horn in the bag. The clown gets the horn out, honks it and tells a joke or two - horn in hand, a couple of seconds between turns - and puts it away again."
	duty_type = /datum/bot_duty/perform
	job = "Clown"
	layout = list(
		"########",
		"#B...C.#",
		"########")
	kit_backpack = list(/obj/item/bikehorn)

/datum/bot_scenario/duty/civilian/clown/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.shows_put_on || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	if(world.time - start_time < 5 SECONDS)
		fail_reason = "a whole act in [(world.time - start_time) / 10]s"
		return BOT_GYM_FAIL
	if(locate(/obj/item/bikehorn) in bot.held_items)
		fail_reason = "left holding the horn"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/civilian/mime
	name = "mime performs for a passer-by"
	desc = "Somebody stood nearby. The mime goes through a few bits of its act - the wall, the rope - as emotes, a couple of seconds apart, without a word."
	duty_type = /datum/bot_duty/perform
	job = "Mime"
	layout = list(
		"########",
		"#B...C.#",
		"########")

/datum/bot_scenario/duty/civilian/mime/post_spawn()
	..()
	bot.mind.miming = TRUE

/datum/bot_scenario/duty/civilian/mime/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.shows_put_on || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	if(world.time - start_time < 5 SECONDS)
		fail_reason = "a whole act in [(world.time - start_time) / 10]s"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/civilian/desk
	name = "head of personnel sits down at the desk"
	desc = "An office with a chair in it. The Head of Personnel walks over, sits down and stays sat - it doesn't get straight back up to wander."
	duty_type = /datum/bot_duty/desk
	job = "Head of Personnel"
	layout = list(
		"########",
		"#B.....#",
		"#....h.#",
		"########")
	var/sat_at

/datum/bot_scenario/duty/civilian/desk/setup()
	for(var/turf/T in markers["h"])
		place("h", new /obj/structure/chair/office(T))

/datum/bot_scenario/duty/civilian/desk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!bot.buckled)
		if(sat_at)
			fail_reason = "got up again after [(world.time - sat_at) / 10]s"
			return BOT_GYM_FAIL
		return BOT_GYM_PENDING
	if(!sat_at)
		sat_at = world.time
	return (world.time - sat_at >= 15 SECONDS) ? BOT_GYM_PASS : BOT_GYM_PENDING

/datum/bot_scenario/duty/civilian/disk
	name = "captain secures the nuclear disk"
	desc = "The disk is on a table across the room. The captain walks over, picks it up and puts it away on their person - not left in a hand."
	duty_type = /datum/bot_duty/captain
	job = "Captain"
	layout = list(
		"########",
		"#B....d#",
		"########")

/datum/bot_scenario/duty/civilian/disk/setup()
	for(var/turf/T in markers["d"])
		place("d", new /obj/structure/table(T))
		// Off the station's own level the real thing sends itself home (/datum/component/stationloving), out of the arena.
		var/obj/item/disk/nuclear/disk = new(null)
		qdel(disk.GetComponent(/datum/component/stationloving))
		STOP_PROCESSING(SSobj, disk)
		disk.forceMove(T)
		place("d", disk)

/datum/bot_scenario/duty/civilian/disk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/item/disk/nuclear/disk = locate() in bot.GetAllContents()
	if(!disk || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	if(disk in bot.held_items)
		fail_reason = "has the disk but is carrying it about in a hand"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/civilian/announce
	name = "captain says a word to the crew"
	desc = "A communications console across the room and nothing said yet this shift. The captain walks to it and makes one announcement, taking as long over it as it takes to type."
	duty_type = /datum/bot_duty/captain
	job = "Captain"
	layout = list(
		"########",
		"#B....K#",
		"########")

/datum/bot_scenario/duty/civilian/announce/setup()
	GLOB.bot_captain_greeted = FALSE
	for(var/turf/T in markers["K"])
		place("K", new /obj/machinery/computer/communications(T))

/datum/bot_scenario/duty/civilian/announce/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!GLOB.bot_captain_greeted || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	if(world.time - start_time < 4 SECONDS)
		fail_reason = "walked over and announced in [(world.time - start_time) / 10]s"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/civilian/call_shuttle
	name = "head of personnel calls the shuttle when the shift is over"
	desc = "The shift has run its course and there's a communications console in the room. The HoP walks over, logs in, types a reason and confirms. In the gym the call doesn't reach the real shuttle."
	duty_type = /datum/bot_duty/call_shuttle
	job = "Head of Personnel"
	layout = list(
		"########",
		"#B....K#",
		"########")

/datum/bot_scenario/duty/civilian/call_shuttle/setup()
	shift_ends_at = world.time //its own, not the server's (reason_to_call_shuttle()): every arena's bots went by that
	for(var/turf/T in markers["K"])
		place("K", new /obj/machinery/computer/communications(T))

/datum/bot_scenario/duty/civilian/call_shuttle/post_spawn()
	..()
	give_job_id(list(ACCESS_HEADS))

/datum/bot_scenario/duty/civilian/call_shuttle/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!brain.shuttle_calls || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	if(world.time - start_time < 4 SECONDS)
		fail_reason = "walked over, logged in and typed a reason in [(world.time - start_time) / 10]s"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/datum/bot_scenario/duty/civilian/call_shuttle/reachable
	name = "head of personnel calls the shuttle from a console it can get to, not the nearer one behind the Captain's door"
	desc = "Two communications consoles: the nearer behind a door only the Captain's ID opens, as the Captain's office's is on the Hippie map, and one further off in the open. In the user's round three heads went for the Captain's eleven times and the shuttle never came."
	layout = list(
		"##############",
		"#K.D.B......K#",
		"##############")

/datum/bot_scenario/duty/civilian/call_shuttle/reachable/setup()
	..()
	for(var/obj/machinery/door/airlock/A in placed["D"])
		A.req_access = list(ACCESS_CAPTAIN)
		A.req_one_access = null

/datum/bot_scenario/duty/civilian/detective
	name = "detective works a body and names the killer"
	desc = "A body on the floor, last hit by somebody with bare hands. The detective walks over, scans it, thinks, and calls it in. Bare hands mean most scans name a suspect; the scenario only asks for the case to be closed."
	duty_type = /datum/bot_duty/detective
	job = "Detective"
	layout = list(
		"#########",
		"#B.....y#",
		"#########")
	var/mob/living/carbon/human/body

/datum/bot_scenario/duty/civilian/detective/post_spawn()
	..()
	body = stand_in(first_marker("y"), "Dee Parted")
	body.mind_initialize()
	body.mind.assigned_role = "Assistant" //one of the crew: mapped corpses aren't cases
	body.last_assailant = "Nobody Here"
	body.death()

/datum/bot_scenario/duty/civilian/detective/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!GLOB.bot_closed_cases[REF(body)] || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/datum/bot_scenario/duty/civilian/morgue
	name = "chaplain takes a body to the morgue"
	desc = "Somebody long dead on the floor and an empty morgue drawer. The chaplain takes hold of the body, drags it to the drawer, slides the tray out, moves the body onto it and shuts it - and isn't shut in with it."
	duty_type = /datum/bot_duty/morgue
	job = "Chaplain"
	layout = list(
		"#########",
		"#B..y...#",
		"#......Q#",
		"#.......#",
		"#########")
	time_limit = 90 SECONDS
	var/mob/living/carbon/human/body

/datum/bot_scenario/duty/civilian/morgue/setup()
	for(var/turf/T in markers["Q"])
		var/obj/structure/bodycontainer/morgue/M = new(T)
		M.setDir(WEST)
		place("Q", M)

/datum/bot_scenario/duty/civilian/morgue/post_spawn()
	body = stand_in(first_marker("y"), "Dee Parted")
	body.death()
	body.timeofdeath = world.time - 10 MINUTES

/datum/bot_scenario/duty/civilian/morgue/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/structure/bodycontainer/morgue/M = first_placed("Q")
	if(bot.loc == M)
		fail_reason = "shut itself in the drawer"
		return BOT_GYM_FAIL
	if(QDELETED(body) || body.loc != M || brain.state != BOT_STATE_WANDER)
		return BOT_GYM_PENDING
	return BOT_GYM_PASS

/// The Chaplain's service (goals/chapel.dm): called on the radio, held at the altar, and somebody comes and sits through it.
/datum/bot_scenario/chapel_service
	name = "chaplain: calls a service, holds it at the altar, and somebody comes and sits through it"
	desc = "A Chaplain with an altar table (A) and a chair (h). It calls a service on the radio, walks to the altar, says its few words and ends it; a crewman told of it goes and sits in the chair till it's over."
	job = "Chaplain"
	time_limit = 180 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#....A...#",
		"#........#",
		"#...h..C.#",
		"##########")
	var/mob/living/carbon/human/visitor
	var/sent = FALSE

/datum/bot_scenario/chapel_service/setup()
	place("A", new /obj/structure/table/wood(first_marker("A")))
	var/obj/structure/chair/C = new(first_marker("h"))
	C.setDir(NORTH)
	place("h", C)

/datum/bot_scenario/chapel_service/post_spawn()
	brain.gym_scripted = FALSE
	visitor = second_bot(first_marker("C"), "Pat Pewsitter")
	visitor.mind.assigned_role = "Assistant"

/datum/bot_scenario/chapel_service/make_goal()
	return new /datum/bot_goal/chapel_service(get_step(first_marker("A"), SOUTH))

/datum/bot_scenario/chapel_service/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(!sent && world.time < GLOB.bot_chapel_service_until)
		sent = TRUE
		visitor.bot_brain.gym_scripted = FALSE
		visitor.bot_brain.assign_goal(new /datum/bot_goal/attend_service(first_marker("h")))
	if(brain.services_held)
		if(!visitor.bot_brain.services_attended)
			fail_reason = "it was held, but nobody came and sat through it"
			return BOT_GYM_FAIL
		return BOT_GYM_PASS
	return BOT_GYM_PENDING


/// Somebody walking past within three tiles: the clown honks at them (goals/civilians.dm honk_in_passing), horn out of the bag, a squeeze.
/datum/bot_scenario/duty/civilian/clown/honk
	name = "clown honks its horn at somebody passing"
	desc = "A passer-by two tiles off and the bike horn in the bag. The clown gets the horn out and honks at them. Clowns were between jobs 69% of a shift (batch bm3_pairB), their shows and tours a few a shift."
	duty_type = /datum/bot_duty/honk_in_passing
	time_limit = 30 SECONDS
	layout = list(
		"########",
		"#B.C...#",
		"########")

/datum/bot_scenario/duty/civilian/clown/honk/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("honked at Casey Visitor"))
		return BOT_GYM_PASS
	return BOT_GYM_PENDING

/// A Security Officer between calls has a post: a department checkpoint's chair (GLOB.bot_desk_areas, goals/civilians.dm). On the station's own
/// map: the desk duty applies to officers, and the chair it finds is in a checkpoint.
/// MAP=hippiestation tools/bot_gym/run_bot_gym.sh "checkpoint" 1
/datum/bot_scenario/duty/civilian/checkpoint_post
	name = "station: a security officer's desk duty finds it a chair at a department checkpoint (MAP=hippiestation)"
	desc = "On the station's map, the desk duty applies to a Security Officer, and the chair it picks is in one of the Security checkpoints. Officers had no post: between jobs 60% of a shift, wandering the halls (batch bm3_pairB)."
	duty_type = /datum/bot_duty/desk
	job = "Security Officer"
	station_wide = TRUE
	time_limit = 20 SECONDS
	layout = list(
		"#####",
		"#B..#",
		"#####")

/datum/bot_scenario/duty/civilian/checkpoint_post/post_spawn()
	give_job_id(list(ACCESS_SECURITY, ACCESS_SEC_DOORS, ACCESS_BRIG, ACCESS_MAINT_TUNNELS))
	return

/datum/bot_scenario/duty/civilian/checkpoint_post/issue_goal()
	return

/datum/bot_scenario/duty/civilian/checkpoint_post/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/desk)
	if(!D.applies_to(brain))
		fail_reason = "the desk duty doesn't apply to a Security Officer"
		return BOT_GYM_FAIL
	var/area/post = locate(/area/security/checkpoint/medical) in GLOB.sortedAreas
	if(!post)
		log_line("not applicable: this map has no Medbay checkpoint")
		return BOT_GYM_PASS
	var/turf/start
	for(var/turf/open/floor/T in post)
		if(!is_blocked_turf(T, TRUE))
			start = T
			break
	bot.forceMove(start) //on its round, by the checkpoint
	var/datum/bot_scenario/was = brain.gym_run
	brain.gym_run = null
	var/obj/structure/chair/C = brain.find_desk_chair()
	brain.gym_run = was
	log_line("chair: [C || "none"] in [C ? get_area_name(C, TRUE) : "-"]")
	if(!C || !istype(get_area(C), /area/security/checkpoint))
		fail_reason = "no checkpoint chair ([C ? get_area_name(C, TRUE) : "none"])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// The same for Cargo's front office (a Cargo Technician) and the robotics lab (a Roboticist).
/datum/bot_scenario/duty/civilian/checkpoint_post/cargo
	name = "station: a cargo technician's desk duty finds it a chair in Cargo's office (MAP=hippiestation)"
	desc = "On the station's map, the desk duty applies to a Cargo Technician, and the chair it picks is in Cargo's office or the sorting room."
	job = "Cargo Technician"
	var/start_area = /area/quartermaster/office
	var/list/post_areas = list(/area/quartermaster/office, /area/quartermaster/sorting)
	/// Where to be put down instead of the post's first floor tile: the first in an area outside it. Atmospherics' own first is in a sealed
	/// gas chamber.
	var/start_from_area

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/post_spawn()
	give_job_id(list(ACCESS_MAILSORTING, ACCESS_CARGO, ACCESS_MAINT_TUNNELS))

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/datum/bot_duty/D = bot_duty_of(/datum/bot_duty/desk)
	if(!D.applies_to(brain))
		fail_reason = "the desk duty doesn't apply to a [job]"
		return BOT_GYM_FAIL
	var/area/post = locate(start_area) in GLOB.sortedAreas
	if(!post)
		log_line("not applicable: no [start_area] on this map")
		return BOT_GYM_PASS
	var/area/from = start_from_area ? (locate(start_from_area) in GLOB.sortedAreas) : post
	for(var/turf/open/floor/T in from || post)
		if(!is_blocked_turf(T, TRUE))
			bot.forceMove(T)
			break
	var/datum/bot_scenario/was = brain.gym_run
	brain.gym_run = null
	var/obj/structure/chair/C = brain.find_desk_chair()
	brain.gym_run = was
	log_line("chair: [C || "none"] in [C ? get_area_name(C, TRUE) : "-"]")
	if(!C && !post_seats())
		log_line("not applicable: no chair to sit on at the post on this map (MetaStation's Engineering has none)")
		return BOT_GYM_PASS
	if(!C && post_spoiled())
		log_line("not applicable: another station-wide scenario has the post (its chairs taken, or a hole blown in its floor)")
		return BOT_GYM_PASS
	if(!C || !is_type_in_list(get_area(C), post_areas))
		fail_reason = "no chair at its post ([C ? get_area_name(C, TRUE) : "none"])"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// How many chairs that can be sat on there are at the post.
/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/proc/post_seats()
	. = 0
	for(var/at in post_areas)
		for(var/obj/structure/chair/X in GLOB.areas_by_type[at])
			if(X.can_buckle)
				.++

/// Whether another station-wide scenario has the post just now: every chair that can be sat on has somebody on it or in it, or there's a hole
/// to space in its floor. They share the real rooms, and the ones mending Engineering blow holes in it (this found no way to its chair).
/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/proc/post_spoiled()
	var/seats = 0
	for(var/at in post_areas)
		if(locate(/turf/open/space) in GLOB.areas_by_type[at])
			return TRUE
		for(var/obj/structure/chair/X in GLOB.areas_by_type[at])
			if(!X.can_buckle)
				continue
			seats++
			var/turf/seat = get_turf(X)
			if(!X.has_buckled_mobs() && !(locate(/mob/living) in (seat.contents - bot)))
				return FALSE
	return seats > 0

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/robotics
	name = "station: a roboticist's desk duty finds it a chair in the robotics lab (MAP=hippiestation)"
	desc = "On the station's map, the desk duty applies to a Roboticist, and the chair it picks is in the robotics lab."
	job = "Roboticist"
	start_area = /area/science/robotics/lab
	post_areas = list(/area/science/robotics/lab)

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/robotics/post_spawn()
	give_job_id(list(ACCESS_ROBOTICS, ACCESS_TOX, ACCESS_RESEARCH, ACCESS_MAINT_TUNNELS))

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/chemist
	name = "station: a chemist's desk duty finds it a chair in Chemistry (MAP=hippiestation)"
	desc = "On the station's map, the desk duty applies to a Chemist, and the chair it picks is in the chem lab."
	job = "Chemist"
	start_area = /area/medical/chemistry
	post_areas = list(/area/medical/chemistry)

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/chemist/post_spawn()
	give_job_id(list(ACCESS_MEDICAL, ACCESS_CHEMISTRY, ACCESS_MAINT_TUNNELS))

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/doctor
	name = "station: a doctor's desk duty finds it a chair in Medbay (MAP=hippiestation)"
	desc = "On the station's map, the desk duty applies to a Medical Doctor, and the chair it picks is in Medbay's central floor."
	job = "Medical Doctor"
	start_area = /area/medical/medbay/central
	post_areas = list(/area/medical/medbay/central)

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/doctor/post_spawn()
	give_job_id(list(ACCESS_MEDICAL, ACCESS_SURGERY, ACCESS_MAINT_TUNNELS))

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/atmos
	name = "station: an atmos technician's desk duty finds it a chair in Atmospherics it can get to (MAP=hippiestation)"
	desc = "On the station's map, the desk duty applies to an Atmospheric Technician, and the chair it picks is in Atmospherics."
	job = "Atmospheric Technician"
	start_area = /area/engine/atmos
	post_areas = list(/area/engine/atmos)
	start_from_area = /area/hallway/primary/aft //in from the hallway, as from anywhere else

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/atmos/post_spawn()
	give_job_id(list(ACCESS_ATMOSPHERICS, ACCESS_ENGINE, ACCESS_MAINT_TUNNELS))

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/engineer
	name = "station: an engineer's desk duty finds it a chair in Engineering (MAP=hippiestation)"
	desc = "On the station's map, the desk duty applies to a Station Engineer, and the chair it picks is in Engineering. Run it with the desk posts (\"desk duty finds\"), not after the engineers mending the real Engineering room (\"station: a\" or \"engineer\"): what they leave of the room has no way to its chair from anywhere."
	job = "Station Engineer"
	start_area = /area/engine/engineering
	post_areas = list(/area/engine/engineering)

/datum/bot_scenario/duty/civilian/checkpoint_post/cargo/engineer/post_spawn()
	give_job_id(list(ACCESS_ENGINE, ACCESS_ENGINE_EQUIP, ACCESS_CONSTRUCTION, ACCESS_MAINT_TUNNELS, ACCESS_EXTERNAL_AIRLOCKS))

/// Bot Shift night2 run5 and run9: Hippie's Robotics Lab has a morgue drawer of its own. Doctors took bodies from the hall outside towards it
/// and gave up at the lab's door, 11 times in two shifts.
/datum/bot_scenario/morgue_drawer_behind_door
	name = "morgue: a drawer behind a door its ID doesn't open isn't the one it takes the body to"
	desc = "A body by a drawer behind a Robotics door, and another drawer further off that the doctor can walk to. It picks the one it can get to."
	job = "Medical Doctor"
	time_limit = 5 SECONDS
	layout = list(
		"###########",
		"#Q...#.P..#",
		"#....#....#",
		"#B...a..K.#",
		"###########")
	var/mob/living/carbon/human/body

/datum/bot_scenario/morgue_drawer_behind_door/setup()
	var/obj/machinery/door/airlock/A = place("a", new /obj/machinery/door/airlock(first_marker("a")))
	A.req_access = list(ACCESS_ROBOTICS)
	place("P", new /obj/structure/bodycontainer/morgue(first_marker("P")))
	place("Q", new /obj/structure/bodycontainer/morgue(first_marker("Q")))

/datum/bot_scenario/morgue_drawer_behind_door/post_spawn()
	give_job_id(list(ACCESS_MEDICAL, ACCESS_MORGUE))
	body = stand_in(first_marker("K"), "Dee Parted")
	body.death()

/datum/bot_scenario/morgue_drawer_behind_door/make_goal()
	return null

/datum/bot_scenario/morgue_drawer_behind_door/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(world.time < start_time + 1 SECONDS)
		return BOT_GYM_PENDING
	if(!brain.morgue_standing_spot(first_placed("P")) || !brain.morgue_standing_spot(first_placed("Q")))
		fail_reason = "SETUP: a drawer with no room to work at it"
		return BOT_GYM_FAIL
	var/obj/structure/bodycontainer/morgue/M = brain.find_free_morgue(body)
	if(M != first_placed("Q"))
		fail_reason = "picked [M ? "the drawer behind the Robotics door" : "no drawer"]"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
