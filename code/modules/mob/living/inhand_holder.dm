//Generic system for picking up mobs.
//Currently works for head and hands.
/obj/item/clothing/head/mob_holder
	name = "bugged mob"
	desc = "Yell at coderbrush."
	icon = null
	icon_state = ""
	item_flags = DROPDEL
	var/mob/living/held_mob
	var/can_head = TRUE
	var/destroying = FALSE

/obj/item/clothing/head/mob_holder/Initialize(mapload, mob/living/M, _worn_state, head_icon, lh_icon, rh_icon, _can_head = TRUE)
	. = ..()
	can_head = _can_head
	if(head_icon)
		alternate_worn_icon = head_icon
	if(_worn_state)
		item_state = _worn_state
	if(lh_icon)
		lefthand_file = lh_icon
	if(rh_icon)
		righthand_file = rh_icon
	if(!can_head)
		slot_flags = NONE
	deposit(M)

/obj/item/clothing/head/mob_holder/Destroy()
	destroying = TRUE
	if(held_mob)
		release(FALSE)
	return ..()

// hippie start -- the mob it holds deleted inside it (a mouse dying in a bag leaves a dead mouse item and deletes itself): held_mob
// kept it, a hard delete, and the holder stayed on as a "mouse" nobody could let go of. What it left goes where the holder is.
/obj/item/clothing/head/mob_holder/handle_atom_del(atom/A)
	if(A == held_mob)
		held_mob = null
		var/atom/drop_to = ismob(loc) ? get_turf(loc) : loc
		for(var/atom/movable/left in contents)
			if(left != A && drop_to)
				left.forceMove(drop_to)
		if(!destroying)
			qdel(src)
	return ..()
// hippie end

/obj/item/clothing/head/mob_holder/proc/deposit(mob/living/L)
	if(!istype(L))
		return FALSE
	L.setDir(SOUTH)
	update_visuals(L)
	held_mob = L
	L.forceMove(src)
	name = L.name
	desc = L.desc
	return TRUE

/obj/item/clothing/head/mob_holder/proc/update_visuals(mob/living/L)
	appearance = L.appearance

/obj/item/clothing/head/mob_holder/proc/release(del_on_release = TRUE)
	if(!held_mob)
		if(del_on_release && !destroying)
			qdel(src)
		return FALSE
	if(isliving(loc) && !QDELETED(loc) && !destroying) // hippie -- not out of a mob that's being deleted, and not while this is: DROPDEL qdel()d it again mid-Destroy() (item Destroy() takes it out of the hand)
		var/mob/living/L = loc
		to_chat(L, "<span class='warning'>[held_mob] wriggles free!</span>")
		L.dropItemToGround(src)
	// hippie start -- whoever held it was deleted (dusted) and taken off the map first: nowhere to put it, and forceMove(null) CRASHed
	// half-way. It goes with the holder, as anything else they carried does.
	var/turf/T = get_turf(held_mob)
	if(!T)
		held_mob = null
		return FALSE
	// hippie end
	held_mob.forceMove(T)
	held_mob.reset_perspective()
	held_mob.setDir(SOUTH)
	held_mob.visible_message("<span class='warning'>[held_mob] uncurls!</span>")
	held_mob = null
	if(del_on_release && !destroying)
		qdel(src)
	return TRUE

/obj/item/clothing/head/mob_holder/relaymove(mob/user)
	release()

/obj/item/clothing/head/mob_holder/container_resist()
	release()

/obj/item/clothing/head/mob_holder/drone/deposit(mob/living/L)
	. = ..()
	if(!isdrone(L))
		qdel(src)
	name = "drone (hiding)"
	desc = "This drone is scared and has curled up into a ball!"

/obj/item/clothing/head/mob_holder/drone/update_visuals(mob/living/L)
	var/mob/living/simple_animal/drone/D = L
	if(!D)
		return ..()
	icon = 'icons/mob/drone.dmi'
	icon_state = "[D.visualAppearence]_hat"
