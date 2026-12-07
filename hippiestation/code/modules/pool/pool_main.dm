// How the water looks (edges, depth, waves, reflections, swimmers waist deep) is pool_water_look.dm, from Paradise. The flat
// "bottom" and "top" water sprites that used to sit over and under swimmers are gone with it.
/turf/open/pool
	var/filled = TRUE
	name = "poolwater"
	desc = "You're safer here than in the deep."
	heat_capacity = INFINITY
	var/next_splash = 1

/turf/open/pool/Initialize()
	. = ..()
	create_reagents(100)

/turf/open/pool/proc/update_icon()
	if(!filled)
		name = "drained pool"
		desc = "No diving!"
	else
		name = "poolwater"
		desc = "You're safer here than in the deep."
	set_pool_filled(filled) // pool_water_look.dm

/mob/living
	var/swimming = FALSE

//Put people out of the water
/turf/open/floor/MouseDrop_T(mob/living/M, mob/living/user)
	if(user.stat || user.lying || !Adjacent(user) || !M.Adjacent(user)|| !iscarbon(M))
		if(issilicon(M))
			var/turf/T = get_turf(M)
			if(istype(T, /turf/open/pool))
				M.visible_message("<span class='notice'>[M] begins to float.", \
					"<span class='notice'>You start your emergency floaters.</span>")
				if(do_mob(user, M, 20))
					M.forceMove(src)
					to_chat(user, "<span class='notice'>You get out of the pool.</span>")
		return ..()
	if(!M.swimming) //can't put yourself up if you are not swimming
		return ..()
	if(user == M)
		M.visible_message("<span class='notice'>[user] is getting out the pool", \
						"<span class='notice'>You start getting out of the pool.</span>")
		if(do_mob(user, M, 20))
			M.swimming = FALSE
			M.forceMove(src)
			to_chat(user, "<span class='notice'>You get out of the pool.</span>")
	else
		user.visible_message("<span class='notice'>[M] is being pulled to the poolborder by [user].</span>", \
						"<span class='notice'>You start getting [M] out of the pool.")
		if(do_mob(user, M, 20))
			M.swimming = FALSE
			M.forceMove(src)
			to_chat(user, "<span class='notice'>You get [M] out of the pool.</span>")
			return

/turf/open/floor/CanPass(atom/movable/A, turf/T)
	// Every move onto any floor on the station comes through here, so bail out on the cheap test first: only
	// something climbing out of a pool onto dry floor is ever stopped. (This used to look up gravity first, every move.)
	if(!istype(A.loc, /turf/open/pool) || istype(T, /turf/open/pool))
		return ..()
	if(!isliving(A) && !istype(A, /obj/structure)) // items can still be tossed out
		return ..()
	if(istype(A, /mob/living/simple_animal) || istype(A, /mob/living/carbon/monkey))
		return ..()
	if(istype(A, /obj/structure) && istype(A.pulledby, /mob/living/carbon/human))
		return ..()
	if(!has_gravity(src))
		return ..()
	// A cyborg can't swim up to the edge and drag itself out: it walks into the edge and its floaters lift it out. It used to be
	// stuck for good unless its player knew to drag itself onto the floor, and the bot crew's cyborgs sat in it for 25 minutes.
	if(issilicon(A))
		INVOKE_ASYNC(A, TYPE_PROC_REF(/mob/living/silicon, pool_floaters), src)
	return FALSE

/mob/living/silicon
	/// Its emergency floaters are lifting it out of a pool
	var/pool_climbing = FALSE

/// Out of the pool onto `F`, an edge it's next to: two seconds stood still (pool_main.dm, /turf/open/floor/CanPass())
/mob/living/silicon/proc/pool_floaters(turf/open/floor/F)
	if(pool_climbing || stat || !istype(loc, /turf/open/pool) || !Adjacent(F))
		return
	pool_climbing = TRUE
	visible_message("<span class='notice'>[src] begins to float.</span>", "<span class='notice'>You start your emergency floaters.</span>")
	if(do_after(src, 20, FALSE, F) && istype(loc, /turf/open/pool) && Adjacent(F))
		forceMove(F)
		to_chat(src, "<span class='notice'>You get out of the pool.</span>")
	pool_climbing = FALSE

/turf/open/pool/proc/wash_obj(obj/O)
	. = SEND_SIGNAL(O, COMSIG_COMPONENT_CLEAN_ACT, CLEAN_WEAK)
	O.remove_atom_colour(WASHABLE_COLOUR_PRIORITY)
	if(isitem(O))
		var/obj/item/I = O
		I.acid_level = 0
		I.extinguish()

/turf/open/pool/proc/wash_mob(mob/living/L)
	SEND_SIGNAL(L, COMSIG_COMPONENT_CLEAN_ACT, CLEAN_WEAK)
	L.wash_cream()
	L.ExtinguishMob()
	L.adjust_fire_stacks(-20) //Douse ourselves with water to avoid fire more easily
	L.remove_atom_colour(WASHABLE_COLOUR_PRIORITY)
	SEND_SIGNAL(L, COMSIG_ADD_MOOD_EVENT, "shower", /datum/mood_event/nice_shower)
	if(iscarbon(L))
		var/mob/living/carbon/M = L
		. = TRUE
		for(var/obj/item/I in M.held_items)
			wash_obj(I)

		if(M.back && wash_obj(M.back))
			M.update_inv_back(0)

		var/list/obscured = M.check_obscured_slots()

		if(M.head && wash_obj(M.head))
			M.update_inv_head()

		if(M.glasses && !(ITEM_SLOT_EYES in obscured) && wash_obj(M.glasses))
			M.update_inv_glasses()

		if(M.wear_mask && !(ITEM_SLOT_MASK in obscured) && wash_obj(M.wear_mask))
			M.update_inv_wear_mask()

		if(M.ears && !(ITEM_SLOT_EARS in obscured) && wash_obj(M.ears))
			M.update_inv_ears()

		if(M.wear_neck && !(ITEM_SLOT_NECK in obscured) && wash_obj(M.wear_neck))
			M.update_inv_neck()

		if(M.shoes && !(ITEM_SLOT_FEET in obscured) && wash_obj(M.shoes))
			M.update_inv_shoes()

		var/washgloves = FALSE
		if(M.gloves && !(ITEM_SLOT_GLOVES in obscured))
			washgloves = TRUE

		if(ishuman(M))
			var/mob/living/carbon/human/H = M

			if(H.wear_suit && wash_obj(H.wear_suit))
				H.update_inv_wear_suit()
			else if(H.w_uniform && wash_obj(H.w_uniform))
				H.update_inv_w_uniform()

			if(washgloves)
				wash_obj(H.gloves)
				SEND_SIGNAL(H, COMSIG_COMPONENT_CLEAN_ACT, CLEAN_STRENGTH_BLOOD)

			if(!H.is_mouth_covered())
				H.lip_style = null
				H.update_body()

			if(H.belt && wash_obj(H.belt))
				H.update_inv_belt()

			for(var/obj/item/I in H.carried_washables())
				wash_obj(I)
		else
			SEND_SIGNAL(M, COMSIG_COMPONENT_CLEAN_ACT, CLEAN_STRENGTH_BLOOD)
	else
		SEND_SIGNAL(L, COMSIG_COMPONENT_CLEAN_ACT, CLEAN_STRENGTH_BLOOD)

//put people in water, including you
/turf/open/pool/MouseDrop_T(mob/living/M, mob/living/user)
	if(!has_gravity(src))
		return
	if(user.stat || user.lying || !Adjacent(user) || !M.Adjacent(user)|| !iscarbon(M))
		return
	if(!iscarbon(user)) // no silicons or drones in mechas.
		return
	if(M.swimming) //can't lower yourself again
		return
	else
		if(user == M)
			M.visible_message("<span class='notice'>[user] is descending in the pool", \
							"<span class='notice'>You start lowering yourself in the pool.</span>")
			if(do_mob(user, M, 20))
				M.swimming = TRUE
				M.forceMove(src)
				to_chat(user, "<span class='notice'>You lower yourself in the pool.</span>")
		else
			user.visible_message("<span class='notice'>[M] is being put in the pool by [user].</span>", \
							"<span class='notice'>You start lowering [M] in the pool.")
			if(do_mob(user, M, 20))
				M.swimming = TRUE
				M.forceMove(src)
				to_chat(user, "<span class='notice'>You lower [M] in the pool.</span>")
				return

//What happens if you don't drop in it like a good person would, you fool.
/turf/open/pool/Exited(atom/A, turf/NL)
	..()
	if(!istype(NL, /turf/open/pool) && isliving(A))
		var/mob/living/M = A
		M.swimming = FALSE

/// The first half of a diagonal step off dry floor. atom/movable/Move() makes a diagonal move two straight steps, the up-or-down one
/// first, so a step past a corner of the pool went into the water at the corner, a fall, though the step was to dry floor. Refused here,
/// the move goes round by the other corner. The Head of Security climbed out by the filter and was tipped back in that way twice by its
/// walk, and drowned; the medic dragging it out along the edge drew it back into the water the same way (batch atl_final run5).
/turf/open/pool/CanPass(atom/movable/mover, turf/target)
	if(isliving(mover) && mover.moving_diagonally == FIRST_DIAG_STEP && !istype(mover.loc, /turf/open/pool))
		return FALSE
	return ..()

/turf/open/pool/Entered(atom/A, turf/OL)
	..()
	if(isliving(A))
		var/mob/living/M = A
		if(!M.mob_has_gravity())
			return
		if(!M.swimming)
			if(locate(/obj/structure/pool/ladder) in M.loc)
				M.swimming = TRUE
				return
			if(iscarbon(M))
				var/mob/living/carbon/H = M
				if(filled)
					wash_mob(H)
					if (H.wear_mask && H.wear_mask.flags_cover & MASKCOVERSMOUTH)
						H.visible_message("<span class='danger'>[H] falls in the water!</span>",
											"<span class='userdanger'>You fall in the water!</span>")
						playsound(src, 'hippiestation/sound/effects/splash.ogg', 60, 1, 1)
						H.Knockdown(20)
						H.swimming = TRUE
						return
					else
						H.dropItemToGround(H.get_active_held_item())
						H.adjustOxyLoss(5)
						H.emote("cough")
						H.visible_message("<span class='danger'>[H] falls in and takes a drink!</span>",
											"<span class='userdanger'>You fall in and swallow some water!</span>")
						playsound(src, 'hippiestation/sound/effects/splash.ogg', 60, 1, 1)
						H.Knockdown(60)
						H.swimming = TRUE
				else if(!istype(H.head, /obj/item/clothing/head/helmet))
					if(prob(75))
						H.visible_message("<span class='danger'>[H] falls in the drained pool!</span>",
													"<span class='userdanger'>You fall in the drained pool!</span>")
						H.adjustBruteLoss(7)
						H.Knockdown(80)
						H.swimming = TRUE
						playsound(src, 'sound/effects/woodhit.ogg', 60, 1, 1)
					else
						H.visible_message("<span class='danger'>[H] falls in the drained pool, and cracks [H.p_their()] skull!</span>",
													"<span class='userdanger'>You fall in the drained pool, and crack your skull!</span>")
						H.apply_damage(15, BRUTE, "head")
						H.Knockdown(200) // This should hurt. And it does.
						H.adjustBrainLoss(30) //herp
						H.swimming = TRUE
						playsound(src, 'sound/effects/woodhit.ogg', 60, 1, 1)
						playsound(src, 'hippiestation/sound/misc/crack.ogg', 100, 1)
				else
					H.visible_message("<span class='danger'>[H] falls in the drained pool, but had a helmet!</span>",
										"<span class='userdanger'>You fall in the drained pool, but you had a helmet!</span>")
					H.Knockdown(40)
					H.swimming = TRUE
					playsound(src, 'sound/effects/woodhit.ogg', 60, 1, 1)
		else if(filled)
			wash_mob(M)
			M.adjustStaminaLoss(1)
			playsound(src, pick('hippiestation/sound/effects/water_wade1.ogg','hippiestation/sound/effects/water_wade2.ogg','hippiestation/sound/effects/water_wade3.ogg','hippiestation/sound/effects/water_wade4.ogg'), 20, 1)
			return

/obj/structure/pool
	name = "pool"
	icon = 'hippiestation/icons/turf/pool.dmi'
	anchored = TRUE
	resistance_flags = UNACIDABLE|INDESTRUCTIBLE

/obj/structure/pool/ladder
	name = "Ladder"
	icon_state = "ladder"
	desc = "Are you getting in or are you getting out?."
	layer = RIPPLE_LAYER
	dir = EAST

/obj/structure/pool/ladder/attack_hand(mob/living/user as mob)
	if(Adjacent(user) && user.y == y && !user.swimming)
		user.swimming = TRUE
		user.forceMove(get_step(user, get_dir(user, src))) //Either way, you're getting IN or OUT of the pool.
	else if(user.loc == loc && user.swimming == TRUE)
		user.swimming = FALSE
		user.forceMove(get_step(user, turn(dir, 180)))

/obj/structure/pool/Rboard
	name = "JumpBoard"
	density = FALSE
	icon_state = "boardright"
	desc = "The less-loved portion of the jumping board."
	dir = EAST

/obj/structure/pool/Rboard/CheckExit(atom/movable/O as mob|obj, target as turf)
	if(istype(O) && O.pass_flags & PASSGLASS)
		return TRUE
	if(get_dir(O.loc, target) == dir)
		return FALSE
	return TRUE

/obj/structure/pool/Lboard
	name = "JumpBoard"
	icon_state = "boardleft"
	desc = "Get on there to jump!"
	layer = FLY_LAYER
	dir = WEST
	var/jumping = FALSE
	var/timer

/obj/structure/pool/Lboard/proc/backswim(obj/O, mob/living/user) //Puts the sprite back to it's maiden condition after a jump.
	if(jumping)
		for(var/mob/living/jumpee in loc) //hackzors.
			playsound(jumpee, 'hippiestation/sound/effects/splash.ogg', 60, 1, 1)
			jumpee.layer = 4
			jumpee.pixel_x = 0
			jumpee.pixel_y = 0
			jumpee.Stun(2)
			jumpee.swimming = TRUE

/obj/structure/pool/Lboard/attack_hand(mob/living/user)
	if(iscarbon(user))
		var/mob/living/carbon/jumper = user
		if(jumping)
			to_chat(user, "<span class='notice'>Someone else is already making a jump!</span>")
			return
		var/turf/T = get_turf(src)
		if(user.swimming)
			return
		else
			for(var/obj/machinery/poolcontroller/pc in range(4,src)) //Clunky as fuck I know.
				if(pc.timer > 44) //if it's draining/filling, don't allow.
					to_chat(user,"<span class='notice'>This is not a good idea.</span>")
					return
				if(pc.drained)
					to_chat(user, "<span class='notice'>That would be suicide</span>")
					return
			if(Adjacent(jumper))
				jumper.visible_message("<span class='notice'>[user] climbs up \the [src]!</span>", \
									 "<span class='notice'>You climb up \the [src] and prepares to jump!</span>")
				jumper.mobility_flags &= ~MOBILITY_MOVE
				jumper.Stun(40)
				jumping = TRUE
				jumper.layer = 5.1
				jumper.pixel_x = 3
				jumper.pixel_y = 7
				jumper.dir = WEST
				sleep(1)
				jumper.loc = T
				addtimer(CALLBACK(src, PROC_REF(dive), jumper), 10)

/obj/structure/pool/Lboard/proc/dive(mob/living/carbon/jumper)
	switch(rand(1, 100))
		if(1 to 20)
			jumper.visible_message("<span class='notice'>[jumper] goes for a small dive!</span>", \
								 "<span class='notice'>You go for a small dive.</span>")
			sleep(15)
			backswim()
			var/atom/throw_target = get_edge_target_turf(src, dir)
			jumper.throw_at(throw_target, 1, 1)

		if(21 to 40)
			jumper.visible_message("<span class='notice'>[jumper] goes for a dive!</span>", \
								 "<span class='notice'>You're going for a dive!</span>")
			sleep(20)
			backswim()
			var/atom/throw_target = get_edge_target_turf(src, dir)
			jumper.throw_at(throw_target, 2, 1)

		if(41 to 60)
			jumper.visible_message("<span class='notice'>[jumper] goes for a long dive! Stay far away!</span>", \
					"<span class='notice'>You're going for a long dive!!</span>")
			sleep(25)
			backswim()
			var/atom/throw_target = get_edge_target_turf(src, dir)
			jumper.throw_at(throw_target, 3, 1)

		if(61 to 80)
			jumper.visible_message("<span class='notice'>[jumper] goes for an awesome dive! Don't stand in [jumper.p_their()] way!</span>", \
								 "<span class='notice'>You feel like this dive will be awesome</span>")
			sleep(30)
			backswim()
			var/atom/throw_target = get_edge_target_turf(src, dir)
			jumper.throw_at(throw_target, 4, 1)
		if(81 to 91)
			sleep(20)
			backswim()
			jumper.visible_message("<span class='danger'>[jumper] misses [jumper.p_their()] step!</span>", \
							 "<span class='userdanger'>You misstep!</span>")
			var/atom/throw_target = get_edge_target_turf(src, dir)
			jumper.throw_at(throw_target, 0, 1)
			jumper.Knockdown(100)
			jumper.adjustBruteLoss(10)

		if(91 to 100)
			jumper.visible_message("<span class='notice'>[jumper] is preparing for the legendary dive! Can [jumper.p_they()] make it?</span>", \
								 "<span class='userdanger'>You start preparing for a legendary dive!</span>")
			jumper.SpinAnimation(7,1)

			sleep(30)
			if(prob(75))
				backswim()
				jumper.visible_message("<span class='notice'>[jumper] fails!</span>", \
						 "<span class='userdanger'>You can't quite do it!</span>")
				var/atom/throw_target = get_edge_target_turf(src, dir)
				jumper.throw_at(throw_target, 1, 1)
			else
				jumper.fire_stacks = min(1,jumper.fire_stacks + 1)
				jumper.IgniteMob()
				sleep(5)
				backswim()
				jumper.visible_message("<span class='danger'>[jumper] bursts into flames of pure awesomness!</span>", \
					 "<span class='userdanger'>No one can stop you now!</span>")
				var/atom/throw_target = get_edge_target_turf(src, dir)
				jumper.throw_at(throw_target, 6, 1)
	jumper.update_mobility()
	addtimer(CALLBACK(src, PROC_REF(togglejumping)), 35)

/obj/structure/pool/Lboard/proc/togglejumping()
	jumping = FALSE

/turf/open/pool/attack_hand(mob/living/user)
	if(user.stat == CONSCIOUS && !(user.lying || user.resting) && Adjacent(user) && user.swimming && filled && next_splash < world.time) //not drained, user alive and close, and user in water.
		if(user.x == x && user.y == y)
			return
		else
			playsound(src, 'hippiestation/sound/effects/watersplash.ogg', 8, 1, 1)
			next_splash = world.time + 25
			var/obj/effect/splash/S = new /obj/effect/splash(user.loc)
			animate(S, alpha = 0,  time = 8)
			S.Move(src)
			QDEL_IN(S, 20)
			for(var/mob/living/carbon/human/L in src)
				if(!L.wear_mask && !L.stat) //Do not affect those underwater or dying. (Checked the splasher before, not who got splashed.)
					L.emote("cough")
				L.adjustStaminaLoss(4) //You need to give em a break!

/turf/open/pool/attackby(obj/item/W, mob/living/user)
	if(istype(W, /obj/item/mop) && filled)
		W.reagents.add_reagent(/datum/reagent/water, 5)
		to_chat(user, "<span class='notice'>You wet [W] in [src].</span>")
		playsound(src, 'sound/effects/slosh.ogg', 25, TRUE) //a turf's loc is its area, which playsound() refuses

/obj/effect/splash
	name = "splash"
	desc = "Wataaa!."
	icon = 'hippiestation/icons/turf/pool.dmi'
	icon_state = "splash"
	layer = ABOVE_ALL_MOB_LAYER
