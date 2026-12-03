// Speech's front door and the stock lines. bot_say() is what every line a bot says goes through: kept back if it's a repeat (worth_saying(),
// bot_chatter.dm), sent at a person's pace (pace_line()), typed the bot's own way (in_own_words(), bot_typing.dm), then say(). The stock lists (idle
// mutters, shouts in a fight, hellos, "no idea") are what the other talk files pick from. The bot trace log (bot_log_verbose_line()) lives here too.
// bot_say() is called from everywhere a bot talks; the lists from bot_chatter.dm, bot_brain.dm and bot_reflexes.dm.

/// A Bot Gym run with bot-gym-pacing=1 in its params has every bot type its lines as in a live round (for checking that no flow depends on speech being instant)
GLOBAL_VAR_INIT(bot_gym_paced, !!world.params["bot-gym-pacing"])

/// Has this bot say `line`. TRUE if it's said or queued to be (typed first, and gone out a few seconds on); null if it was kept back as a repeat of what's
/// just been said (worth_saying(), bot_chatter.dm), a backlog nobody would type, or it's a mime, dead, or a traitor everybody's after (which says something
/// hostile instead). `in_character` is for what that traitor says as itself (code words). `typed` is for a line that's had its typing time already
/// (say_after_typing()): a reply.
/proc/bot_say(mob/living/carbon/human/H, line, in_character = FALSE, typed = FALSE)
	if(QDELETED(H) || !line || H.stat == DEAD) //a corpse's say() goes to deadchat, radio prefix and all
		return
	if(!in_character && H.bot_brain?.gone_loud()) //goals/robust.dm: "Security! Help!" from somebody in a Syndicate nanosuit
		H.bot_brain.say_something_hostile()
		return
	if(H.mind?.miming && H.bot_brain)
		H.bot_brain.mime_instead(line) //goals/civilians.dm - a mime's say() fails without a word
		return
	if(H.bot_brain && !H.bot_brain.worth_saying(line)) //bot_chatter.dm
		return
	// A person types it first: not the tick it's decided, and not three lines in a second (the Security call, the arrest and the "in custody" from one
	// officer within 10 s, 3+ lines from 18 bots in a 20-minute shift). Not in the gym, whose scenarios read lines at once, unless they test typing.
	var/datum/bot_brain/B = H.bot_brain
	if(B && (!B.gym_run || B.typing_in_gym || GLOB.bot_gym_paced))
		var/send_at = B.pace_line(line, typed)
		if(!send_at)
			return //a backlog of lines it'd never have typed
		if(send_at > world.time)
			addtimer(CALLBACK(GLOBAL_PROC, GLOBAL_PROC_REF(bot_say_now), H, line, in_character), send_at - world.time)
			return TRUE
	bot_say_now(H, line, in_character)
	return TRUE

/// The line going out, when it's been typed.
/proc/bot_say_now(mob/living/carbon/human/H, line, in_character = FALSE)
	if(QDELETED(H) || H.stat == DEAD || H.client || H.bot_brain?.logged_off) //a player took the body over while the line was being typed
		return
	line = bot_channel_line(H, line)
	H.say(H.bot_brain ? H.bot_brain.in_own_words(line, in_character) : line) //bot_chatter.dm

/// A line for a department's channel its headset doesn't have goes out on the common channel instead, as a player's would: a radio drops
/// a line on a channel it hasn't got (talk_into_impl()), and nobody hears it. Security's ":m Can a doctor come? I'll let you in." for a
/// prisoner down in the Brig (brig_care_wait, goals/security_medevac.dm) never got out: an officer's headset has only Security's channel.
/// In Bot Shift watch1-3, 36 of the 38 prisoners kept for a doctor that way got "No answer from Medical", with doctors idle; the Bot
/// Watch flagged them down in crit (crit_untreated, bot_watch.dm). A hand, the intercom, the department key and a faction's channel are
/// left as they are.
/proc/bot_channel_line(mob/living/carbon/human/H, line)
	if(length(line) < 3 || copytext(line, 1, 2) != ":" || copytext(line, 3, 4) != " ")
		return line
	var/channel = GLOB.department_radio_keys[lowertext(copytext(line, 2, 3))]
	if(!(channel in list(RADIO_CHANNEL_COMMAND, RADIO_CHANNEL_SCIENCE, RADIO_CHANNEL_MEDICAL, RADIO_CHANNEL_ENGINEERING, RADIO_CHANNEL_SECURITY, RADIO_CHANNEL_SUPPLY, RADIO_CHANNEL_SERVICE)))
		return line
	var/obj/item/radio/R = H.ears
	if(istype(R) && R.channels?[channel])
		return line
	return ";" + copytext(line, 4)

// Called through the bot_log() macro (~hippie_defines/bots_ai.dm), which only gets this far when the line is wanted.
/proc/bot_log_line(datum/bot_brain/B, msg)
	if(B?.gym_run)
		// Bot Gym transcript (gym/bot_gym.dm), the run's whole record. A copy to admins nobody is and to game.log as well, where
		// nobody reads a gym's lines, was 4% of a full gym's server time (2026-11-09).
		B.gym_run.log_line(msg)
		return
	if(GLOB.bot_crew_panel_open && B)
		B.remember_line(msg) //admin/bot_crew_panel.dm
	if(!B || QDELETED(B.owner))
		return
	// Nobody to read it, no line: message_admins() put together and queued each one for chat whether or not an admin was on, ~45 us
	// a line, 2.3 s of a test shift's server time (2026-11-10).
	if(GLOB.bot_ai_debug && length(GLOB.admins))
		message_admins("<span class='notice'>Bot AI: [ADMIN_FLW(B.owner)] [B.owner.real_name]: [bot_coord_links(msg)]</span>")
	// game.log, the line log_admin() writes. Not its two copies for the round (GLOB.admin_log, and Search Logs' round log, which the
	// alerts subsystem reads through), now that every round has them: a live round's Search Logs would be bot lines from end to end.
	if(GLOB.bot_ai_log && CONFIG_GET(flag/log_admin))
		WRITE_LOG(GLOB.world_game_log, "ADMIN: BOT AI: [B.owner.real_name]: [msg]")

/datum/bot_brain
	/// The last line of the bot's trace (bot_log_verbose_line()), and how many times it's been said again since
	var/trace_last
	/// How many times the trace has said that line again since (bot_log_verbose_line()).
	var/trace_repeats = 0

/// Writes out the count of repeats folded into its last trace line before the brain goes.
/datum/bot_brain/Destroy()
	if(trace_repeats && GLOB.bot_trace_log)
		WRITE_LOG(GLOB.bot_trace_log, "[owner?.real_name]: (and [trace_repeats] more of that)")
		trace_repeats = 0
	return ..()

/// bot_trace.log.zst, the round's bot trace (see bot_log_verbose_line())
GLOBAL_VAR(bot_trace_log)

// The noisy sibling of bot_log() - pathing pass results, per-node stuck diagnostics, and other detail that's only useful for
// reading a round back. It went to game.log until 2026-11-10: 487,000 lines a shift, 92% of a 130 MB game.log. Now it's its own
// file, zstd-compressed by the log writer's thread (hippie_log_compressed(), __HELPERS/log_writer.dm), "[time] Name: line", and
// a line the bot has just written is counted instead of written again (20% of them were): "Name: (and 9 more of that)" before
// the next one. Never admin chat. Read it with tools/bot_gym/logread.py.
/proc/bot_log_verbose_line(datum/bot_brain/B, msg)
	if(B?.gym_run)
		B.gym_run.log_line("  [msg]") //the transcript, as bot_log()
		return
	if(!GLOB.bot_ai_verbose || !B || QDELETED(B.owner))
		return
	if(msg == B.trace_last)
		B.trace_repeats++
		return
	if(!GLOB.bot_trace_log)
		GLOB.bot_trace_log = hippie_log_compressed("[GLOB.log_directory]/bot_trace.log")
	if(B.trace_repeats)
		WRITE_LOG(GLOB.bot_trace_log, "[B.owner.real_name]: (and [B.trace_repeats] more of that)")
		B.trace_repeats = 0
	B.trace_last = msg
	WRITE_LOG(GLOB.bot_trace_log, "[B.owner.real_name]: [msg]")

/// "(x,y,z)" for a log line. The JMP link that used to follow (adminplayerobservecoodjump, as ADMIN_JMP()) was 45 MB of a shift's
/// 130 MB game.log and a token per line; admin chat's copy of a line gets it back from bot_coord_links().
/proc/bot_coord(turf/T)
	if(!T)
		return "nonexistent location"
	return "([T.x],[T.y],[T.z])"

/// A log line for admin chat: each "(x,y,z)" from bot_coord() with its clickable JMP link
/proc/bot_coord_links(msg)
	var/static/regex/coords = regex(@"\((\d+),(\d+),(\d+)\)", "g")
	var/token = HrefToken(TRUE)
	return coords.Replace(msg, "($1,$2,$3) (<a href='?_src_=holder;[token];adminplayerobservecoodjump=1;X=$1;Y=$2;Z=$3'>JMP</a>)")

// Shared by every async entry point (timer callbacks, signal handlers) that isn't
// covered by process()'s own try/catch - those run in their own call stack, so an
// exception there needs its own net or it silently kills that callback chain forever
// (e.g. a crashed stuck-timeout never reschedules itself - the bot just stops).
/proc/bot_log_exception(datum/bot_brain/B, where, exception/e)
	// The body went (gibbed, deleted, a singularity) while a click or a walk was asleep, and the step woke to read a null owner: the step
	// unwinding, not a bug in it. A line in runtime.log, and no red text for the admins or failed shift. 33 bots killed mid-errand in a
	// gib hunt (tools/gc_hunt/bot_gib_hunt.dm) made four kinds of it (bot_items.dm use_item_on(), janitor.dm, tend_hydroponics.dm, repath()).
	if(!B || QDELETED(B) || QDELETED(B.owner))
		log_runtime("BOT AI: [where] outlived its body: [e] at [e.file]:[e.line]")
		return
	var/msg = "BOT AI EXCEPTION (owner=[B?.owner], in [where]): [e] at [e.file]:[e.line]"
	if(bot_exception_worth_telling(e)) //bot_brain.dm: once in 30 seconds for each place, so one that goes on isn't a red line every few seconds
		message_admins("<span class='danger'>[msg]</span>[B?.owner ? " [ADMIN_FLW(B.owner)]" : ""]")
	log_runtime("[msg][bot_exception_stack(e)]") //which calls led to it
	GLOB.bot_shift?.note_bot_exception(msg) //gym/bot_shift.dm

/// Nobody says these with bodies in the hallways.
GLOBAL_LIST_INIT(bot_calm_lines, list("Quiet shift so far.", "Not much. Same old.", "Nothing I've heard about.", "Medbay's quiet for once.", "Quiet in the brig today."))

/// What it mutters to itself, with nobody about and nothing to say about how it's doing (idle_mutter()).
GLOBAL_LIST_INIT(bot_idle_lines, list(
	"Anyone else think the vents smell weird today?",
	"I should really get back to work.",
	"Quiet shift so far.",
	"Does anyone have a spare cup of coffee?",
	"Man, I could go for a snack right about now.",
	"Who even designed this station?",
	"I swear the lights flickered.",
	"Somebody needs to fix that noise.",
	"What was I doing again?",
	"Hm.",
	"This place could use a clean.",
	"I should've stayed in bed.",
	"Is it just me or is it cold in here?",
	"Wonder what's for dinner.",
	"Right. Where was I.",
	"I could really use a nap.",
	"Who keeps moving my stuff?",
	"Does this place ever stop humming?",
	"Someone's been in my locker, I swear.",
	"Is the air always this stale?",
	"I always forget where I left my ID.",
	"Why is it always the vents?",
	"I need a holiday.",
	"Wonder if the vending machines got restocked.",
	"That's the third time today.",
))

/// What it shouts when somebody's at it (bot_brain.dm, bot_reflexes.dm).
GLOBAL_LIST_INIT(bot_combat_lines, list(
	"Hey, knock it off!",
	"What the hell?!",
	"Back off!",
	"I'll call security!",
	"Stop that!",
	"Get off me!",
	"Leave me alone!",
	"What's your problem?!",
	"Cut it out!",
))

/// What it used to say to its name alone, "Yeah, that's me.": it asks what they want now (just_my_name()). Kept for the gym scenarios that check it
/// no longer says them.
GLOBAL_LIST_INIT(bot_name_called_lines, list(
	"Yeah, that's me.",
	"What's up?",
	"You called?",
	"Huh? Oh, hey.",
	"That's my name, don't wear it out.",
))

/// What it says back to somebody's hello.
GLOBAL_LIST_INIT(bot_greeting_reply_lines, list(
	"Hey there.",
	"Oh, hi!",
	"Hey, how's it going?",
	"Sup.",
	"Hey.",
	"Yo.",
	"Hi.",
	"Hello.",
	"Heya.",
))

/// What it says to a real question it has no answer to.
GLOBAL_LIST_INIT(bot_question_reply_lines, list(
	"Hm, not sure, honestly.",
	"Beats me.",
	"No idea, sorry.",
	"Couldn't tell you.",
	"Wish I knew.",
	"No clue.",
	"Don't ask me.",
	"Haven't a clue.",
))

// Passed straight to /mob/proc/emote() - keep this list to emotes every human can
// safely perform with no target/item required.
GLOBAL_LIST_INIT(bot_idle_emotes, list(
	"yawn",
	"stretch",
	"sigh",
	"shrug",
	"nod",
	"look",
))
