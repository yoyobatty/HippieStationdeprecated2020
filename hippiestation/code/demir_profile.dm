// The rmd map editor's bake profile for Hippie (github.com/exdal/rmd, docs/demir.md): it runs our own smoothing and
// icon code while rmd draws a map, so walls join, windows and tables smooth, cables and pipes show their joins,
// airlocks and lights look as they do in game, and the map gets a light preview.
//
// BYOND never compiles this: the dme includes it after `// END_INCLUDE` inside `#ifdef __DEMIR_BAKE__`, which only
// rmd defines. rmd's bundled tgstation profile is written for current tg (/turf/open/misc, ducts, the spatial grid),
// so it doesn't fit our 2020 code. No subsystem runs in a bake and Initialize() is never called: each hook sets up
// only what its icon code reads. A hook that faults leaves that atom on its plain map icon (Window > Runtimes in rmd).
#ifdef __DEMIR_BAKE__

#define DEMIR_GROUP_CABLES (1<<0)
#define DEMIR_GROUP_PIPES (1<<1)
#define DEMIR_GROUP_LIGHTS (1<<2)

// Stand-ins for the subsystems and globals the icon code reads.
/datum/controller/subsystem/atoms/demir_preview/New()
	SSatoms = src
	initialized = INITIALIZATION_INSSATOMS // atom/New() then never calls Initialize()

/datum/controller/subsystem/demo/demir_preview/New()
	SSdemo = src
	disabled = TRUE

/datum/controller/subsystem/overlays/demir_preview/New()
	SSoverlays = src
	stats = list()
	overlay_icon_state_caches = list()
	overlay_icon_cache = list()

/datum/controller/subsystem/mapping/demir_preview/New()
	SSmapping = src

/datum/controller/subsystem/mapping/demir_preview/level_trait(z, trait)
	return null

/datum/controller/global_vars/demir_preview/New()
	GLOB = src
	if(!SSatoms)
		SSatoms = new /datum/controller/subsystem/atoms/demir_preview
	if(!SSdemo)
		SSdemo = new /datum/controller/subsystem/demo/demir_preview
	if(!SSoverlays)
		SSoverlays = new /datum/controller/subsystem/overlays/demir_preview
	if(!SSmapping)
		SSmapping = new /datum/controller/subsystem/mapping/demir_preview
	InitGlobalemissive_glow_states()
	InitGlobalemissive_glow_overlays()
	gvars_datum_init_order = list()
	InitGlobalbitflag_lists()
	InitGlobalcardinals()
	InitGlobalalldirs()
	InitGlobaldiagonals()
	InitGlobalwire_node_generating_types()
	InitGlobalcable_list()
	InitGlobaluse_preloader()

// The light pass replaces the lighting engine: set_light() only stores its values on the atom.
/atom/update_light()
	return

/datum/demir/hippie
	default = TRUE
	var/smooth = TRUE
	var/lighting = TRUE
	var/show_cables = TRUE
	var/show_pipes = TRUE

	New()
		..()
		if(!GLOB)
			GLOB = new /datum/controller/global_vars/demir_preview
		demir_define_group(DEMIR_GROUP_CABLES, /obj/structure/cable)
		demir_define_group(DEMIR_GROUP_PIPES, /obj/machinery/atmospherics/pipe)
		demir_define_group(DEMIR_GROUP_LIGHTS, /obj/machinery/light)
		demir_rotatable(/obj/machinery/atmospherics, GLOB.cardinals)

/datum/demir/hippie/ui(atom/target)
	if(!imgui_begin("Hippie"))
		imgui_end()
		return
	var/smoothed = imgui_checkbox("Smooth walls", smooth)
	if(smoothed != smooth)
		smooth = smoothed
		demir_rebake(DEMIR_BAKE_APPEARANCE)
	var/lit = imgui_checkbox("Lighting", lighting)
	if(lit != lighting)
		lighting = lit
		demir_rebake(DEMIR_BAKE_LIGHT)
		demir_rebake(DEMIR_BAKE_APPEARANCE, DEMIR_GROUP_LIGHTS)
	var/cables = imgui_checkbox("Cables", show_cables)
	if(cables != show_cables)
		show_cables = cables
		demir_rebake(DEMIR_BAKE_APPEARANCE, DEMIR_GROUP_CABLES)
	var/pipes = imgui_checkbox("Pipes", show_pipes)
	if(pipes != show_pipes)
		show_pipes = pipes
		demir_rebake(DEMIR_BAKE_APPEARANCE, DEMIR_GROUP_PIPES)
	imgui_end()

// ---- prepare: state kept for every later hook (what Initialize() would have set) ----

/datum/demir/hippie/prepare(atom/target)
	target.demir_prepare_state()

/atom/proc/demir_prepare_state()
	SETUP_SMOOTHING()

// A window spawner makes its grille and windows in Initialize(). It takes the window's smoothing groups itself, so the
// walls and windows beside it join onto it.
/obj/effect/spawner/structure/window/demir_prepare_state()
	for(var/path in spawn_list)
		var/atom/thing = path
		if(initial(thing.smoothing_groups))
			smoothing_groups = initial(thing.smoothing_groups)
	return ..()

/obj/machinery/atmospherics/demir_prepare_state()
	..()
	if(pipe_flags & PIPING_CARDINAL_AUTONORMALIZE)
		normalize_cardinal_directions()
	nodes = list() // not new(device_type): rmd's VM can't make a list of a typed list var's type
	nodes.len = device_type
	SetInitDirections()

/obj/machinery/door/airlock/demir_prepare_state()
	..()
	if(glass)
		airlock_material = "glass"

// ---- bake: the appearance ----

/datum/demir/hippie/bake(atom/target)
	target.demir_bake_appearance()
	target.demir_tag_emissive()

// Our glows are overlays on the emissive planes (emissive_glow.dm): rmd's light preview takes those as glow masks.
// The bloom copy of each is only the soft halo the bloom filter makes in game, so it stays out of the editor.
/atom/proc/demir_tag_emissive()
	for(var/image/overlay in overlays)
		overlay.demir_tag_emissive()
	for(var/image/underlay in underlays)
		underlay.demir_tag_emissive()

/image/proc/demir_tag_emissive()
	switch(plane)
		if(EMISSIVE_PLANE, EMISSIVE_UNBLOCKABLE_PLANE)
			demir_emissive = TRUE
		if(EMISSIVE_BLOCKER_PLANE)
			demir_emissive_blocker = TRUE
		if(EMISSIVE_BLOOM_PLANE)
			alpha = 0
	for(var/image/overlay in overlays)
		overlay.demir_tag_emissive()

/atom/proc/demir_bake_appearance()
	demir_bake_smoothing()

/atom/proc/demir_bake_smoothing()
	var/datum/demir/hippie/profile = demir_profile()
	if(!profile.smooth || !(smoothing_flags & USES_SMOOTHING))
		return
	smooth_icon()

// Make this spawner's and its neighbours' windows, smooth them together, and draw this spawner's ones in its place.
// The bake runs in a transaction, so the made windows are gone again afterwards.
/obj/effect/spawner/structure/window/demir_bake_appearance()
	var/list/all_made = list()
	var/list/mine = list()
	for(var/turf/T in range(1, src))
		for(var/obj/effect/spawner/structure/window/spawner in T)
			for(var/path in spawner.spawn_list)
				var/atom/movable/made = new path(T)
				made.demir_prepare_state()
				all_made += made
				if(spawner == src)
					mine += made
	for(var/atom/movable/made in all_made)
		if(made.smoothing_flags & USES_SMOOTHING)
			made.smooth_icon()
	icon = null
	icon_state = null
	overlays = list()
	for(var/atom/movable/made in mine)
		var/image/look = new
		look.appearance = made.appearance
		overlays += look

/obj/structure/cable/demir_bake_appearance()
	var/datum/demir/hippie/profile = demir_profile()
	if(!profile.show_cables)
		alpha = 0
		return
	linked_dirs = 0
	for(var/check_dir in GLOB.cardinals)
		for(var/obj/structure/cable/other in get_step(src, check_dir))
			if(other.cable_layer == cable_layer)
				linked_dirs |= check_dir
				break
	update_icon()

// The base atmosinit(): find the nodes, redraw. Not the device's own, which also registers radios (SSradio).
/obj/machinery/atmospherics/demir_bake_appearance()
	var/list/node_connects = getNodeConnects()
	for(var/i in 1 to device_type)
		for(var/obj/machinery/atmospherics/target in get_step(src, node_connects[i]))
			if(can_be_node(target, i))
				nodes[i] = target
				break
	update_icon()

/obj/machinery/atmospherics/pipe/demir_bake_appearance()
	var/datum/demir/hippie/profile = demir_profile()
	if(!profile.show_pipes && level == 1)
		alpha = 0
		return
	return ..()

/obj/machinery/door/airlock/demir_bake_appearance()
	update_icon()

// The game's copy reads the airlock's static overlay cache through a null typed var, which rmd's VM can't do.
/proc/get_airlock_overlay(icon_state, icon_file)
	return mutable_appearance(icon_file, icon_state)

// update_icon() puts the tube's glow on through SSvis_overlays (vis_contents), which a bake has no use for: the same
// glow as a plain overlay.
/obj/machinery/light/demir_bake_appearance()
	var/datum/demir/hippie/profile = demir_profile()
	switch(status)
		if(LIGHT_OK)
			icon_state = "[base_state]"
			if(profile.lighting)
				var/mutable_appearance/glow = mutable_appearance(overlayicon, base_state)
				glow.alpha = clamp(bulb_power * 250, 30, 200)
				overlays += glow
		if(LIGHT_EMPTY)
			icon_state = "[base_state]-empty"
		if(LIGHT_BURNED)
			icon_state = "[base_state]-burned"
		if(LIGHT_BROKEN)
			icon_state = "[base_state]-broken"

// ---- light: what casts light and what is lit fully ----

/datum/demir/hippie/light(atom/target)
	target.demir_apply_light()

/atom/proc/demir_apply_light()
	if(!light_range || !light_power)
		return
	demir_light_range = light_range
	demir_light_power = light_power
	demir_light_color = light_color

// A fixture's light is set in LateInitialize() from its fitting, after a timer in game.
/obj/machinery/light/demir_apply_light()
	var/datum/demir/hippie/profile = demir_profile()
	if(!profile.lighting || status != LIGHT_OK)
		return
	demir_light_range = fitting == "bulb" ? 4 : 8
	demir_light_power = bulb_power
	demir_light_color = bulb_colour

/area/demir_apply_light()
	var/datum/demir/hippie/profile = demir_profile()
	demir_fullbright = !profile.lighting || dynamic_lighting == DYNAMIC_LIGHTING_DISABLED || dynamic_lighting == DYNAMIC_LIGHTING_IFSTARLIGHT

#undef DEMIR_GROUP_CABLES
#undef DEMIR_GROUP_PIPES
#undef DEMIR_GROUP_LIGHTS

#endif
