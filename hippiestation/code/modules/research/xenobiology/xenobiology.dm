/obj/effect/golemrune/human
	name = "human rune"
	desc = "a strange rune used to create humans. It glows when spirits are nearby."

/obj/effect/golemrune/human/attack_hand(mob/living/user)
	var/mob/dead/observer/ghost
	for(var/mob/dead/observer/O in src.loc)
		if(!O.client)
			continue
		if(O.mind && O.mind.current && O.mind.current.stat != DEAD)
			continue
		if (O.orbiting)
			continue
		ghost = O
		break
	if(!ghost)
		to_chat(user, "<span class='warning'>The rune fizzles uselessly! There is no spirit nearby.</span>")
		return
	var/mob/living/carbon/human/G = new /mob/living/carbon/human
	G.forceMove(src.loc)
	G.key = ghost.key
	to_chat(G, "You are a human spawned by adminbus.")
	log_game("[key_name(G)] was made a human via humanrune by [key_name(user)].")
	log_admin("[key_name(G)] was made a human via humanrune by [key_name(user)].")
	qdel(src)

// The xenobiology console's loaded potion: used up from the console (it's a slime's, or a bot's from xeno_extracts.dm) it could
// be deleted somewhere COMSIG_ATOM_CONTENTS_DEL doesn't reach, and current_potion kept it: a hard delete (2026-11-30).
/obj/machinery/computer/camera_advanced/xenobio/Entered(atom/movable/arrived, atom/old_loc)
	. = ..()
	if(istype(arrived, /obj/item/slimepotion/slime))
		RegisterSignal(arrived, COMSIG_PARENT_QDELETING, PROC_REF(potion_gone), TRUE)

/obj/machinery/computer/camera_advanced/xenobio/Exited(atom/movable/gone, atom/new_loc)
	. = ..()
	if(gone == current_potion)
		current_potion = null
	if(istype(gone, /obj/item/slimepotion/slime))
		UnregisterSignal(gone, COMSIG_PARENT_QDELETING)

/obj/machinery/computer/camera_advanced/xenobio/proc/potion_gone(datum/source)
	SIGNAL_HANDLER
	if(current_potion == source)
		current_potion = null
