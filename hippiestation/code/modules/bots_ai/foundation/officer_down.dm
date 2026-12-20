// An officer getting beaten up shouts for the others (crew night, 2026-12-20).
//
// A civilian who's hit calls Security. An officer who was hit called nobody: they were Security. Pat Holloway was knocked over in the
// Brig's infirmary by somebody just let out of a cell and kicked to death there over 25 seconds, asking for a medic on the
// radio, with five officers shutting shutters and buying coffee (Bot Shift fights_s1 run1). And the others wouldn't have come: an officer's line on the radio was
// never a call for help (on_heard_security_call(), goals/security_patrol.dm).
//
// It goes out on Security's own channel and whoever hears it answers, the nearest three at most, like any call. A player officer's
// "officer down" or "need backup" gets the same answer.

/// How hurt it has to be, or how hurt with them stood over it
#define BOT_SHOUT_HEALTH 50
#define BOT_SHOUT_HEALTH_DOWN 80
#define BOT_SHOUT_GAP (40 SECONDS)

/datum/bot_brain
	var/next_officer_shout = 0

/// It's just been hit by foe. Says so if it's losing, nobody from Security's there to see it, and it can still talk.
/datum/bot_brain/proc/shout_for_colleagues(mob/living/foe, what_done)
	if(world.time < next_officer_shout || owner.stat != CONSCIOUS || !bot_is_violent_verb(what_done) || bot_is_officer(foe))
		return
	if(owner.health > ((owner.mobility_flags & MOBILITY_STAND) ? BOT_SHOUT_HEALTH : BOT_SHOUT_HEALTH_DOWN) || officer_in_sight())
		return
	next_officer_shout = world.time + BOT_SHOUT_GAP
	var/where = get_area_name(owner, TRUE)
	bot_log(src, "losing to [foe] on my own - calling the others")
	bot_tally("an officer called for help")
	var/line = ":s [pick("Help me, [where]!", "Need help, [where]!", "Help me! [where]!")]"
	addtimer(CALLBACK(src, PROC_REF(get_the_shout_out), WEAKREF(foe), line), bot_typing_time(line))

/// Typed over whatever else it was about to say: behind two other lines it went out eight seconds late, with the prisoner in cuffs and
/// halfway to the Brig. Not at all if it's dealt with by now.
/datum/bot_brain/proc/get_the_shout_out(datum/weakref/foe_ref, line)
	var/mob/living/foe = foe_ref.resolve()
	if(QDELETED(owner) || owner.stat != CONSCIOUS || QDELETED(foe))
		return
	var/mob/living/carbon/C = foe
	if(foe.incapacitated() || (istype(C) && C.handcuffed) || get_dist(owner, foe) > BOT_SIGHT_RANGE)
		next_officer_shout = 0 //nobody was told, so it can shout at the next blow
		return
	bot_say_now(owner, line) //bot_chat.dm
	bot_log(src, "said \"[line]\"")

/// Whether an officer's line is them asking for the others. Their own chatter isn't: "need backup" from a bot has officers sent with it
/// already (call_for_backup(), goals/security_tactics.dm).
/proc/bot_officer_wants_help(lower_line, mob/living/L)
	if(bot_text_has_any(lower_line, list("officer down", "help me", "need help", "send help")))
		return TRUE
	return L.client && bot_text_has_any(lower_line, list("backup", "back up", "assistance"))
