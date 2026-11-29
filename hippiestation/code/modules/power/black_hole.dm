// The singularity as a black hole (2026-11-29): a ray traced Schwarzschild black hole with a thin accretion disk, seen nearly
// edge-on, its far side bent over the top and under the hole, the side turning towards you brighter, a thin photon ring round the
// black shadow (tools/blackhole_gen/blackhole.py makes the sprite). The floor round it bends too: the light from behind comes
// round the hole, so the floor is pulled into a ring (a displacement map on a hidden plane, read by the floor plane, only for
// players near one). Only the floor: the hole is on the game world plane (the planes between it and the lighting are all
// taken), and bending that plane would bend the hole too. Nar'Sie and the energy ball keep their own looks.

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

/// The black hole's sprite, glow and lens, sized for the current stage. expand() sets the stock sprite for the stage first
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
	if(black_hole_glow)
		cut_overlay(black_hole_glow)
	var/list/pair = emissive_glow(BLACK_HOLE_ICON, "glow")
	black_hole_glow = pair.Copy() // a copy: the pair is cached and shared
	var/mutable_appearance/lens = mutable_appearance(BLACK_HOLE_ICON, "lens", FLOAT_LAYER, BLACK_HOLE_LENS_PLANE)
	// The pull on the world round it grows with the stage (a displace filter's map strength is its alpha)
	lens.alpha = round(255 * clamp(0.2 + 0.16 * (stage - 1), 0.2, 1))
	lens.appearance_flags = RESET_COLOR | KEEP_APART
	black_hole_glow += lens
	add_overlay(black_hole_glow)
	black_hole_lens_source(src)

/// How much the BLACK_HOLE_SIZE sprite is scaled at each stage: the disk about twice the stock sprite's width, the shadow a bit
/// under its middle
/proc/black_hole_scale(stage)
	var/static/list/sizes = list(32, 96, 160, 224, 288, 352)
	return sizes[clamp(stage, 1, 6)] * 1.35 / BLACK_HOLE_SIZE

// ---- The floor bending round it

/// Hidden plane with each black hole's lens map, read by the floor plane
/obj/screen/plane_master/black_hole_lens
	name = "black hole lens plane master"
	plane = BLACK_HOLE_LENS_PLANE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	render_target = BLACK_HOLE_LENS_RENDER_TARGET

/datum/hud
	/// Is a black hole near this player, so the floor bends round it?
	var/black_hole_lens_on = FALSE

/datum/hud/proc/set_black_hole_lens(on)
	black_hole_lens_on = on
	var/obj/screen/plane_master/floor = plane_masters["[FLOOR_PLANE]"]
	floor?.backdrop(mymob)
	if(on) // a displace filter put on as its map's plane comes on screen can come up blank: on again in a moment
		addtimer(CALLBACK(src, PROC_REF(refresh_black_hole_lens)), 2 SECONDS)

/datum/hud/proc/refresh_black_hole_lens()
	if(!black_hole_lens_on)
		return
	var/obj/screen/plane_master/floor = plane_masters["[FLOOR_PLANE]"]
	floor?.backdrop(mymob)

/obj/screen/plane_master/proc/add_black_hole_lens(mob/mymob)
	if(!mymob?.hud_used?.black_hole_lens_on)
		return
	filters += filter(type = "displace", render_source = BLACK_HOLE_LENS_RENDER_TARGET, size = BLACK_HOLE_LENS_SIZE)

/obj/screen/plane_master/floor/backdrop(mob/mymob)
	. = ..()
	add_black_hole_lens(mymob)

/// Things that bend the floor round them through the lens plane: black holes, a supermatter near delamination
GLOBAL_LIST_EMPTY(black_hole_lens_sources)
/// Turns the bending on for players near a lens source and off for the rest, once a second. Started by the first source
GLOBAL_DATUM(black_hole_watcher, /datum/black_hole_watcher)

/// Counts `A` as a lens source (it puts something on BLACK_HOLE_LENS_PLANE)
/proc/black_hole_lens_source(atom/A)
	GLOB.black_hole_lens_sources |= A
	if(!GLOB.black_hole_watcher)
		GLOB.black_hole_watcher = new

/datum/black_hole_watcher

/datum/black_hole_watcher/New()
	START_PROCESSING(SSprocessing, src)

/datum/black_hole_watcher/process()
	var/list/sources = list()
	for(var/atom/A as anything in GLOB.black_hole_lens_sources)
		if(QDELETED(A))
			GLOB.black_hole_lens_sources -= A
		else if(A.z)
			sources += A
	for(var/client/C as anything in GLOB.clients)
		var/datum/hud/hud = C.mob?.hud_used
		if(!hud)
			continue
		var/turf/eye = get_turf(C.eye)
		var/near = FALSE
		if(eye)
			for(var/atom/A as anything in sources)
				if(A.z == eye.z && get_dist(A, eye) <= BLACK_HOLE_LENS_REACH)
					near = TRUE
					break
		if(near != hud.black_hole_lens_on)
			hud.set_black_hole_lens(near)
