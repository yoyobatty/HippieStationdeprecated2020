/datum/species
	var/hurt_sound_cd = 0
	attack_sound = 'hippiestation/sound/weapons/punch1.ogg'
	miss_sound = 'hippiestation/sound/weapons/punchmiss.ogg'

// Godmode already blocks the damage from being too hot/cold (see damage_procs.dm), but the environment was still adjusting
// a godmode mob's actual bodytemperature and throwing hot/cold alerts and mood events, so they'd still visibly "freeze" or
// overheat with nothing to show for it. Skipped entirely for them: no temperature change, no alerts, no damage attempt.
/datum/species/handle_environment(datum/gas_mixture/environment, mob/living/carbon/human/H)
	if(H.status_flags & GODMODE)
		return
	return ..()

// Nutrition wasn't blocked at all: godmode mobs still starved down to 0, got the hungry/starving alerts, felt
// "sluggish" (metabolism_efficiency 0.8), and still got fat from overeating. TRAIT_NOHUNGER already skips all of this
// for the mobs that have it; godmode now does the same rather than only stopping the resulting damage elsewhere.
/datum/species/handle_digestion(mob/living/carbon/human/H)
	if(H.status_flags & GODMODE)
		return
	return ..()

/// Hurt voice clips are off for now: there are only male ones (male_hurt1-21), and every mob used them (user, 2026-11-10).
/// Set TRUE to bring them back.
GLOBAL_VAR_INIT(hurt_sounds_enabled, FALSE)

/datum/species/proc/queue_hurt_sound(mob/living/carbon/human/H)
	if (!GLOB.hurt_sounds_enabled)
		return
	if (hurt_sound_cd > world.time)
		return

	if (H.stat)
		return

	if (H.is_muzzled())
		return

	if (H.mind)
		if (H.mind.miming)
			return

	hurt_sound_cd = world.time + 30
	addtimer(CALLBACK(src, PROC_REF(play_hurt_sound), H), 5)

/datum/species/proc/play_hurt_sound(mob/living/carbon/human/H)
	// The sound frequency is set to 11,025 and I want to vary it by 25% both ways
	playsound(H, "male_hurt", 75, 1, frequency = rand(11025*0.75, 11025*1.25))

/datum/species/proc/disarm(mob/living/carbon/human/user, mob/living/carbon/human/target, datum/martial_art/attacker_style)
	if(user == target) // disarm-clicking your own sprite knocked you down a quarter of the time, or dropped what you held
		return FALSE
	if(target.check_block())
		target.visible_message("<span class='warning'>[target] blocks [user]'s disarm attempt!</span>")
		return 0
	if(attacker_style && attacker_style.disarm_act(user,target))
		return 1
	else
		user.do_attack_animation(target, ATTACK_EFFECT_DISARM)

		if(target.w_uniform)
			target.w_uniform.add_fingerprint(user)
		var/randomized_zone = ran_zone(user.zone_selected)
		SEND_SIGNAL(target, COMSIG_HUMAN_DISARM_HIT, user, user.zone_selected)
		if(target.bot_brain)
			target.bot_brain.last_disarmed_at = world.time //bot_reflexes.dm: while this keeps up, it only takes back what it can hit back with
		var/obj/item/bodypart/affecting = target.get_bodypart(randomized_zone)
		var/randn = rand(1, 100)
		if(randn <= 25)
			playsound(target, 'sound/weapons/thudswoosh.ogg', 50, 1, -1)
			target.visible_message("<span class='danger'>[user] has pushed [target]!</span>",
				"<span class='userdanger'>[user] has pushed [target]!</span>", null, COMBAT_MESSAGE_RANGE)
			target.apply_effect(40, EFFECT_PARALYZE, target.run_armor_check(affecting, "melee", "Your armor prevents your fall!", "Your armor softens your fall!"))
			target.forcesay(GLOB.hit_appends)
			log_combat(user, target, "pushed over")
			return

		if(randn <= 60)
			var/obj/item/I = null
			if(target.pulling)
				target.visible_message("<span class='warning'>[user] has broken [target]'s grip on [target.pulling]!</span>")
				target.stop_pulling()
			else
				I = target.get_active_held_item()
				if(target.dropItemToGround(I))
					target.bot_brain?.on_knocked_from_hand(I)
					target.visible_message("<span class='danger'>[user] has disarmed [target]!</span>", \
						"<span class='userdanger'>[user] has disarmed [target]!</span>", null, COMBAT_MESSAGE_RANGE)
				else
					I = null
			playsound(target, 'sound/weapons/thudswoosh.ogg', 50, 1, -1)
			log_combat(user, target, "disarmed", "[I ? " removing \the [I]" : ""]")
			return


		playsound(target, 'sound/weapons/punchmiss.ogg', 25, 1, -1)
		target.visible_message("<span class='danger'>[user] attempted to disarm [target]!</span>", \
						"<span class='userdanger'>[user] attempted to disarm [target]!</span>", null, COMBAT_MESSAGE_RANGE)
		log_combat(user, target, "attempted to disarm")
