// A MULE goes through a door while it's open (hippie, 2026-12-02).
//
// A MULE moves in bursts: a few steps on each SSnpcpool fire, every 2 seconds (mulebot.dm handle_automated_action()). A windoor it
// bumps opens a second later and, being secure, shuts two seconds after that (windowdoor.dm open_and_close()). MetaStation's cargo
// exit is two windoors back to back on one edge ("MULEbot Access" on the MULE's own tile, "MuleBot Supply Access" on the next): each
// burst found one of the pair shut again, opened it, and was gone before the other one opened, every 2 seconds for the rest of the
// shift. MULE #1 never left its dock in 3 shifts of 3 that sent it (Bot Shift batches mule_diag_1202 and mule_diag2_1202), which was
// most of the cargo drill's "still on the MULEbot" failures. Now a bump on a door it can open has it try again as soon as that door
// is open, so it walks through each door of a pair while the other is still open, the way somebody walking does.

/mob/living/simple_animal/bot/mulebot/Bump(atom/obs)
	. = ..()
	if(!istype(obs, /obj/machinery/door) || !on || client || !mulebot_travelling())
		return
	var/obj/machinery/door/D = obs
	// The first bump's try stands: a burst bumps the same shut door three times, and a try put back each time came after the other
	// door had shut again
	if(access_card && D.check_access(access_card))
		addtimer(CALLBACK(src, PROC_REF(step_after_door)), 11, TIMER_UNIQUE) //the windoor's open() takes 10

/// Whether it's on its way somewhere (delivering, going home, or held up on the way)
/mob/living/simple_animal/bot/mulebot/proc/mulebot_travelling()
	return mode == BOT_DELIVER || mode == BOT_GO_HOME || mode == BOT_BLOCKED

/// No route from nowhere, nor to nowhere: process_bot() asks for one a moment later (spawn), and by then the MULE could be deleted, off
/// the map, or with no destination left. Each stack_traced "Invalid A* start or destination" (Bot Gym, as arenas were cleared).
/mob/living/simple_animal/bot/mulebot/calc_path(turf/avoid = null)
	if(QDELETED(src) || !isturf(loc) || !target)
		path = list()
		return
	return ..()

/// Not on a MULE deleted since: handle_automated_action() spawns its next steps two ticks apart, and one deleted in between went on with
/// its wires gone, "Cannot execute null.is cut()" in update_icon() (Bot Gym, twice a full gym, as arenas were cleared).
/mob/living/simple_animal/bot/mulebot/process_bot()
	if(QDELETED(src))
		return
	return ..()

/// One more step, out of turn, once the door it bumped has opened
/mob/living/simple_animal/bot/mulebot/proc/step_after_door()
	if(QDELETED(src) || !on || client || !has_power() || !mulebot_travelling())
		return
	process_bot()
