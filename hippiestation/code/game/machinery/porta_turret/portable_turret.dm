/obj/machinery/porta_turret/syndicate/shuttle
	stun_projectile = /obj/item/projectile/bullet/syndicate_turret
	lethal_projectile = /obj/item/projectile/bullet/syndicate_turret

/obj/machinery/porta_turret/thrower //because adminbus
	installation = null
	always_up = TRUE
	use_power = NO_POWER_USE
	has_cover = FALSE
	scan_range = 9
	shot_delay = 3
	var/thrown_object = /obj/item/shard
	var/throwing_sound = 'sound/weapons/gunshot.ogg'
	var/toss_range = 9
	var/toss_speed = 4
	icon_state = "syndie_off"
	base_icon_state = "syndie"
	faction = list(ROLE_SYNDICATE)
	desc = "A ballistic auto-throwing turret."

/obj/machinery/porta_turret/thrower/Initialize()
	. = ..()
	STOP_PROCESSING(SSmachines, src)
	START_PROCESSING(SSprocessing, src) //this lasts 20 minutes, so SSfastprocess isn't needed.

/obj/machinery/porta_turret/thrower/setup()
	return

/obj/machinery/porta_turret/thrower/assess_perp(mob/living/carbon/human/perp)
	return 10 //Thrower turrets, like syndi turrets, shoot everything not in their faction

/obj/machinery/porta_turret/thrower/target(atom/movable/target)
	if(target)
		setDir(get_dir(base, target))//even if you can't shoot, follow the target
		shootAt(target)
		return TRUE

/obj/machinery/porta_turret/thrower/shootAt(atom/movable/target)
	if(!raised) //the turret has to be raised in order to fire - makes sense, right?
		return

	if(!thrown_object)
		return

	if(!(obj_flags & EMAGGED))	//if it hasn't been emagged, cooldown before shooting again
		if(last_fired + shot_delay > world.time)
			return
		last_fired = world.time

	var/turf/T = get_turf(src)
	var/turf/U = get_turf(target)
	if(!istype(T) || !istype(U))
		return

	//Wall turrets will try to find adjacent empty turf to shoot from to cover full arc
	if(T.density)
		if(wall_turret_direction)
			var/turf/closer = get_step(T,wall_turret_direction)
			if(istype(closer) && !is_blocked_turf(closer) && T.Adjacent(closer))
				T = closer
		else
			var/target_dir = get_dir(T,target)
			for(var/d in list(0,-45,45))
				var/turf/closer = get_step(T,turn(target_dir,d))
				if(istype(closer) && !is_blocked_turf(closer) && T.Adjacent(closer))
					T = closer
					break

	update_icon()
	var/atom/movable/A
	use_power(reqpower)
	A = new thrown_object(T)
	playsound(loc, throwing_sound, 75, TRUE)

	//Shooting Code:
	A.throw_at(target, toss_range, toss_speed) //very fast
	return A

/obj/machinery/porta_turret/shocker //kind of like command and conquer
	installation = null
	always_up = TRUE
	use_power = NO_POWER_USE
	has_cover = FALSE
	scan_range = 9
	shot_delay = 20
	var/shock_power = 100000
	icon = 'icons/obj/tesla_engine/tesla_coil.dmi'
	icon_state = "coil1"
	faction = list(ROLE_SYNDICATE)
	desc = "A shock turret"

/obj/machinery/porta_turret/shocker/Initialize()
	. = ..()
	flags_1 |= TESLA_IGNORE_1 // just so they don't shock themselves
	STOP_PROCESSING(SSmachines, src)
	START_PROCESSING(SSprocessing, src) //this lasts 20 minutes, so SSfastprocess isn't needed.


/obj/machinery/porta_turret/shocker/ComponentInitialize()
	. = ..()
	AddComponent(/datum/component/empprotection, EMP_PROTECT_SELF | EMP_PROTECT_WIRES)

/obj/machinery/porta_turret/shocker/setup()
	return

/obj/machinery/porta_turret/shocker/update_icon()
	return

/obj/machinery/porta_turret/shocker/assess_perp(mob/living/carbon/human/perp)
	return 10 //Thrower turrets, like syndi turrets, shoot everything not in their faction

/obj/machinery/porta_turret/shocker/tryToShootAt(list/atom/movable/targets)
	if(targets.len)	//pop the turret up if it's not already up.
		if(shocktargets(targets))
			return TRUE

/obj/machinery/porta_turret/shocker/proc/shocktargets(list/atom/movable/targets)
	if(!raised) //the turret has to be raised in order to fire - makes sense, right?
		return

	if(!(obj_flags & EMAGGED))	//if it hasn't been emagged, cooldown before shooting again
		if(last_fired + shot_delay > world.time)
			return
		last_fired = world.time

	update_icon()
	use_power(reqpower)
	tesla_zap(src, scan_range, shock_power, TESLA_MOB_DAMAGE | TESLA_OBJ_DAMAGE | TESLA_MOB_STUN | TESLA_ALLOW_DUPLICATES, targets)
	playsound(src, 'sound/magic/lightningbolt.ogg', 100, 1, -1)
	return TRUE

// Turrets with nobody about (2026-11-30). Every turret that's on ran view(scan_range) every machine tick to look for
// targets: 16 AI satellite turrets cost about 1.2 ms a game second on an empty satellite, the dearest machine there was.
// Every mob is on the spatial grid's hearing channel (HEAR_1, mob_defines.dm), nested ones included, so when the grid has no
// mob in the squares around the turret there's nothing view() could find, and the scan is skipped. What the scan would have
// done with no targets still happens: the turret folds down. Mechs are found through their pilot; blobs, which aren't on the
// grid, keep the scan whenever there are any. The exceptions are mobs that take HEAR_1 off: a dullahan's body without its
// head, and the jungle mega arachnid. -params "machines-quiet=off|shadow" as for air alarms (idle_machines.dm).

/// TRUE if a mob the scan could pick may be in this turret's sight. The spatial grid gives every mob in the 17-tile squares
/// around it; the ones the scan would pass over whatever happened are left out here too: out of range (view() is a square,
/// get_dist() measures one), invisible to it, a silicon it leaves alone (a pAI, one that's down, one of its faction, like
/// the AI among the AI satellite's turrets), or an animal it leaves alone (one that's down or of its faction, like the
/// satellite's bots, or any when it doesn't shoot animals). A mob inside something (a locker, a mech) counts, to be safe.
/obj/machinery/porta_turret/proc/mob_in_reach()
	if(!SSspatial_grid.initialized)
		return TRUE
	var/atom/eye = base || src
	for(var/mob/hearer in SSspatial_grid.orthogonal_range_search(eye, SPATIAL_GRID_CONTENTS_TYPE_HEARING, scan_range))
		if(!isturf(hearer.loc))
			return TRUE
		if(hearer.invisibility > SEE_INVISIBLE_LIVING || get_dist(hearer, eye) > scan_range)
			continue
		if(issilicon(hearer) && (ispAI(hearer) || hearer.stat || in_faction(hearer)))
			continue
		if(isanimal(hearer) && (!check_anomalies || hearer.stat || in_faction(hearer))) // the AI satellite's beepskies and the upload's hedgehog
			continue
		return TRUE
	return FALSE

/obj/machinery/porta_turret/process()
	if(GLOB.machines_quiet == "off" || !on || manual_control || (stat & (NOPOWER|BROKEN)) || (!cover && anchored && has_cover) || (check_anomalies && GLOB.blobs.len && mode == TURRET_LETHAL) || mob_in_reach())
		return ..()
	if(GLOB.machines_quiet == "shadow") // -params machines-quiet (idle_machines.dm): scan anyway, and count it if it found a target
		var/was_raised = raised
		var/was_fired = last_fired
		. = ..()
		if(last_fired != was_fired || (raising || raised) && !was_raised)
			machines_quiet_missed("turret", "[src] at [AREACOORD(src)] found a target with no mob in reach")
		return
	if(!always_up)
		popDown()
