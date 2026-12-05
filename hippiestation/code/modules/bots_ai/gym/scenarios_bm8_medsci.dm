// Bot gym scenarios from the 2026-12-05 bot round (bm8), area medical and science: treatment, chemistry, cloning, surgery, R&D, toxins, xenobiology, robotics.
//
// Each scenario here proves one behaviour fix of the round: it fails on the code before the fix and passes after
// (tools/bot_gym/ab_gym.sh). Anything only the fix adds is reached by name (text2path(), GLOB.vars[], call()) so the "before" build compiles.

// ---------------------------------------------------------------------------------------------
// Doctors and a patient's suit that won't come off (goals/treat_patient.dm uncover_patient())
// ---------------------------------------------------------------------------------------------

/// fin1205c: doctors said "that nanosuit has to come off" and went at it 14 times in the shift batch, 11 of them ending at once on "it appears to
/// be stuck" - nobody but its wearer takes a nanosuit off (TRAIT_NODROP). Lee Montague did it three times in one minute at Toni Achebe (run6).
/datum/bot_scenario/patient/nanosuit_patient
	name = "doctor: a patient in a nanosuit isn't told to hold still while the suit's taken off"
	desc = "The patient is hurt under a nanosuit, which nobody else can take off, and the doctor has only bruise packs. It doesn't announce that the suit has to come off or go at it with the strip menu: it sees it won't come off, and leaves the patient be."
	layout = list(
		"#########",
		"#B..C...#",
		"#########")
	kit_backpack = list(/obj/item/stack/medical/bruise_pack, /obj/item/stack/medical/ointment)
	suit_type = /obj/item/clothing/suit/space/hardsuit/nano
	time_limit = 20 SECONDS

/datum/bot_scenario/patient/nanosuit_patient/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(bot_transcript_said("has to come off") || bot_transcript_said("hold still"))
		fail_reason = "told the patient the nanosuit has to come off, when nobody else can take one off"
		return BOT_GYM_FAIL
	if(bot_transcript_said("off to get at the wound"))
		fail_reason = "went at taking a nanosuit off a patient"
		return BOT_GYM_FAIL
	return world.time > start_time + 10 SECONDS ? BOT_GYM_PASS : BOT_GYM_PENDING

/// fin1205c: the engineering and atmospherics hardsuits were stripped off patients 21 times and 12 of those failed, several within 20 ms: the strip
/// menu stops when the patient steps off, and these patients were on their feet (run5 Drew Halvorsen at Sam Delacroix's hardsuit).
/datum/bot_scenario/patient/hardsuit_walker
	name = "doctor: a patient on their feet in a hardsuit is asked to hold still while it's taken off"
	desc = "The patient is a crew member of the bot kind, hurt and strolling up and down in an engineering hardsuit, which takes eight seconds to strip off and stops if they move. The doctor asks them to hold still, takes the suit off, and patches them up."
	layout = list(
		"#############",
		"#B....C.....#",
		"#...........#",
		"#############")
	kit_backpack = list(/obj/item/stack/medical/bruise_pack, /obj/item/stack/medical/ointment)
	suit_type = /obj/item/clothing/suit/space/hardsuit/engine
	time_limit = 90 SECONDS
	var/datum/bot_brain/patient_brain

/datum/bot_scenario/patient/hardsuit_walker/post_spawn()
	..()
	patient.mind_initialize()
	patient.mind.assigned_role = "Assistant"
	patient_brain = new(patient)
	patient_brain.gym_run = src
	patient.key = "bot-pat-patient"
	stroll()

/// The patient walks up and down the corridor except while they've been asked to stay put (the walk of a bot's brain waits out stand_still_until,
/// bot_movement.dm), as one in a real shift does between jobs.
/datum/bot_scenario/patient/hardsuit_walker/proc/stroll()
	if(result != BOT_GYM_PENDING || QDELETED(patient) || QDELETED(patient_brain))
		return
	if(world.time >= patient_brain.stand_still_until)
		step(patient, pick(EAST, WEST))
	addtimer(CALLBACK(src, PROC_REF(stroll)), 3)

/datum/bot_scenario/patient/hardsuit_walker/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	if(QDELETED(patient) || patient.stat == DEAD)
		fail_reason = "the patient died"
		return BOT_GYM_FAIL
	if(!patched_up())
		return BOT_GYM_PENDING
	// The patient is a bot, and puts the suit back on once it's over (put_clothing_back_on()): the transcript says it came off
	if(patient.wear_suit && !bot_transcript_said("back on"))
		fail_reason = "healed them with the hardsuit still on"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS
