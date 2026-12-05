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
