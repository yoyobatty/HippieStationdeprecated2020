// The supermatter's looks (2026-11-29): veins of energy flowing up inside the crystal, a halo with slow rays round it, specks of
// light rising off it, lightning crackling off it when it runs hot, fractures glowing through it as it's damaged, and space
// pulling in round it as it nears delamination (the singularity's ripple lens, effects_distortion.dm). Calm gold at rest, white-hot at
// high power, deep red as it breaks up. Sprites from tools/supermatter_gen/supermatter.py, grey and tinted here.
//
// Each part is an effect in the crystal's vis_contents, so it can fade and change colour smoothly by itself. The crystal only
// touches them when its power or damage moves a step (process_atmos(), every two seconds), so a steady engine costs nothing.

#define SM_FX32 'hippiestation/icons/effects/supermatter_fx32.dmi'
#define SM_FX96 'hippiestation/icons/effects/supermatter_fx96.dmi'
/// Steps the power and damage are cut into: the looks only change when one of them moves a step
#define SM_LOOK_STEPS 8
/// How long a change of look takes to fade in
#define SM_LOOK_FADE (2 SECONDS)
/// Damage, as a share of explosion_point, past which space starts to pull in round it
#define SM_WARP_DAMAGE 0.55

/obj/machinery/power/supermatter_crystal
	/// The parts of its look, by name: core, cracks, aura, arcs, motes
	var/list/sm_parts
	/// How strongly space is pulled in round it, 0 to 1, from past SM_WARP_DAMAGE to delamination
	var/sm_pull = 0
	/// The power and damage steps its look was last set for
	var/sm_look_key

/obj/effect/sm_part
	name = ""
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	anchored = TRUE
	vis_flags = NONE // its own plane and layer: an /obj/effect in vis_contents takes the holder's plane otherwise
	appearance_flags = RESET_COLOR | RESET_ALPHA | RESET_TRANSFORM | KEEP_APART | PIXEL_SCALE
	layer = ABOVE_MOB_LAYER
	plane = GAME_PLANE
	alpha = 0

/obj/effect/sm_part/big
	icon = SM_FX96
	pixel_x = -32
	pixel_y = -32

/particles/sm_motes
	icon = SM_FX32
	icon_state = "mote"
	width = 96
	height = 128
	count = 40
	spawning = 0.6
	lifespan = generator("num", 14, 26)
	fade = 10
	fadein = 3
	position = generator("box", list(-9, -6), list(9, 10))
	velocity = generator("vector", list(-0.15, 0.35), list(0.15, 0.7))
	gravity = list(0, 0.02)
	drift = generator("vector", list(-0.06, -0.02), list(0.06, 0.02))
	friction = 0.04
	scale = generator("num", 0.5, 1.1)
	color = "#FFD36A"

/obj/machinery/power/supermatter_crystal/Initialize()
	. = ..()
	sm_build_parts()
	sm_update_looks(TRUE)

/obj/machinery/power/supermatter_crystal/Destroy()
	for(var/name in sm_parts)
		qdel(sm_parts[name])
	sm_parts = null
	return ..()

/obj/machinery/power/supermatter_crystal/process_atmos()
	. = ..()
	if(!QDELETED(src))
		sm_update_looks()

/// Space pulls in round it near delamination, as round a singularity of stage one to three
/obj/machinery/power/supermatter_crystal/gravity_lens_size()
	return sm_pull * 5

/// Makes the parts of its look, for the crystal's own sprite (the engine's or a shard's)
/obj/machinery/power/supermatter_crystal/proc/sm_build_parts()
	var/crystal = istype(src, /obj/machinery/power/supermatter_crystal/shard) ? "darkmatter_shard" : "darkmatter"
	sm_parts = list()
	var/obj/effect/sm_part/core = new
	core.icon = SM_FX32
	core.icon_state = "core_[crystal]"
	core.blend_mode = BLEND_ADD
	core.add_overlay(emissive_glow(SM_FX32, "core_[crystal]"))
	sm_parts["core"] = core
	var/obj/effect/sm_part/cracks = new
	cracks.icon = SM_FX32
	cracks.icon_state = "cracks1_[crystal]"
	cracks.blend_mode = BLEND_ADD
	sm_parts["cracks"] = cracks
	var/obj/effect/sm_part/big/aura = new
	aura.icon_state = "aura"
	aura.blend_mode = BLEND_ADD
	aura.layer = BELOW_MOB_LAYER
	aura.add_overlay(emissive_glow(SM_FX96, "aura", alpha = 120))
	sm_parts["aura"] = aura
	var/obj/effect/sm_part/big/arcs = new
	arcs.icon_state = "arcs"
	arcs.blend_mode = BLEND_ADD
	arcs.add_overlay(emissive_glow(SM_FX96, "arcs"))
	sm_parts["arcs"] = arcs
	var/obj/effect/sm_part/motes = new
	motes.alpha = 255
	motes.particles = new /particles/sm_motes
	motes.particles.spawning = 0
	sm_parts["motes"] = motes
	for(var/name in sm_parts)
		vis_contents += sm_parts[name]

/// The look for its power and damage, faded in when either moves a step. `now`: set at once, no fade
/obj/machinery/power/supermatter_crystal/proc/sm_update_looks(now = FALSE)
	if(!sm_parts)
		return
	var/heat = clamp(sqrt(max(power, 0) / POWER_PENALTY_THRESHOLD), 0, 1) // 0 cold, 1 at the high power penalty
	var/hurt = clamp(damage / explosion_point, 0, 1)
	var/key = "[round(heat * SM_LOOK_STEPS)]|[round(hurt * SM_LOOK_STEPS)]"
	if(key == sm_look_key && !now)
		return
	sm_look_key = key
	var/time = now ? 0 : SM_LOOK_FADE
	// Gold at rest, white-hot running hard, red as it breaks up
	var/tint = BlendRGB(BlendRGB("#FFC23A", "#FFF4D8", heat), "#FF3A1E", hurt ** 0.7)
	var/obj/effect/sm_part/core = sm_parts["core"]
	animate(core, alpha = round(60 + 120 * max(heat, hurt)), color = tint, time = time)
	var/obj/effect/sm_part/aura = sm_parts["aura"]
	var/aura_scale = 0.75 + 0.55 * heat + 0.3 * hurt
	animate(aura, alpha = round(45 + 150 * heat + 60 * hurt), color = tint, transform = matrix(aura_scale, 0, 0, 0, aura_scale, 0), time = time)
	var/obj/effect/sm_part/arcs = sm_parts["arcs"]
	var/crackle = clamp((heat - 0.55) / 0.45, 0, 1) + clamp((hurt - 0.4) / 0.6, 0, 1)
	animate(arcs, alpha = round(255 * clamp(crackle, 0, 1)), color = BlendRGB("#BFE4FF", tint, 0.35), time = time)
	var/obj/effect/sm_part/cracks = sm_parts["cracks"]
	var/crystal = istype(src, /obj/machinery/power/supermatter_crystal/shard) ? "darkmatter_shard" : "darkmatter"
	var/crack_level = clamp(round(hurt * 4), 0, 3)
	if(crack_level)
		cracks.icon_state = "cracks[crack_level]_[crystal]"
		cracks.cut_overlays()
		cracks.add_overlay(emissive_glow(SM_FX32, cracks.icon_state))
	animate(cracks, alpha = crack_level ? 255 : 0, color = BlendRGB("#FFB070", "#FF2A10", hurt), time = time)
	sm_pull = clamp((hurt - SM_WARP_DAMAGE) / (1 - SM_WARP_DAMAGE), 0, 1)
	if(sm_pull > 0)
		gravity_lens_add(src)
	var/obj/effect/sm_part/motes = sm_parts["motes"]
	motes.particles.spawning = 0.3 + 2.2 * heat + 1.5 * hurt
	motes.particles.color = tint

#undef SM_FX32
#undef SM_FX96
#undef SM_LOOK_STEPS
#undef SM_LOOK_FADE
#undef SM_WARP_DAMAGE
