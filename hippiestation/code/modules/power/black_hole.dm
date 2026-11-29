// The singularity as a black hole (2026-11-29): a ray traced Schwarzschild black hole with a thin accretion disk, seen nearly
// edge-on, its far side bent over the top and under the hole, the side turning towards you brighter, a thin photon ring round the
// black shadow (tools/blackhole_gen/blackhole.py makes the sprite). The singularity's ripple lens (effects_distortion.dm) bends
// space and the floor round it. The stock sprite's glow is taken off; its own glows through the dark. Nar'Sie and the energy
// ball keep their own looks.

/obj/singularity
	/// Drawn as the black hole? Off for the ones that only borrow the singularity's machinery
	var/black_hole_look = TRUE
	/// The emissive pair (lit parts through the dark, their glow round them) for the black hole
	var/list/black_hole_glow

/obj/singularity/narsie
	black_hole_look = FALSE

/obj/singularity/energy_ball
	black_hole_look = FALSE

/obj/singularity/Initialize(mapload, starting_energy = 50)
	. = ..()
	black_hole_dress()

/obj/singularity/expand(force_size = 0)
	. = ..()
	black_hole_dress()

/// The black hole's sprite and glow, sized for the current stage. expand() sets the stock sprite for the stage first
/obj/singularity/proc/black_hole_dress()
	if(!black_hole_look)
		return
	icon = BLACK_HOLE_ICON
	icon_state = "hole"
	// Centred on its tile: the sprite is BLACK_HOLE_SIZE across
	pixel_x = (world.icon_size - BLACK_HOLE_SIZE) / 2
	pixel_y = (world.icon_size - BLACK_HOLE_SIZE) / 2
	var/stage = (current_size + 1) / 2 // STAGE_ONE..STAGE_SIX are 1, 3, 5, 7, 9, 11
	var/scale = black_hole_scale(stage)
	transform = matrix(scale, 0, 0, 0, scale, 0)
	light_color = LIGHT_COLOR_BLACK_HOLE
	set_light(3 + stage, 0.6 + 0.15 * stage, LIGHT_COLOR_BLACK_HOLE)
	set_emissive_glow(null) // the stock sprite's glow (emissive_glow_hazards.dm): its own below
	if(black_hole_glow)
		cut_overlay(black_hole_glow)
	var/list/pair = emissive_glow(BLACK_HOLE_ICON, "glow")
	black_hole_glow = pair.Copy() // a copy: the pair is cached and shared
	add_overlay(black_hole_glow)

/// How much the BLACK_HOLE_SIZE sprite is scaled at each stage: the disk about twice the stock sprite's width, the shadow a bit
/// under its middle
/proc/black_hole_scale(stage)
	var/static/list/sizes = list(32, 96, 160, 224, 288, 352)
	return sizes[clamp(stage, 1, 6)] * 1.35 / BLACK_HOLE_SIZE
