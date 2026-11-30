// Lava's looks, from Paradise (lava-looks ef1a698ac5d..ae5cb1f5646, 2026-11-29): smoothed lava is one connected pool of flowing
// layers instead of a sprite per tile. Molten lava, cooler darker lava and white-hot lava where a moving heat map says, two webs
// of bright veins sliding through each other, crust coming up in clusters and sinking again, the rock beside it glowing with
// trails of lava left on it, all cooling towards the shore. Bubbles burst, sparks rise, the shore lights the ground further, and a
// player standing by it sees the heat glare at the edges of the screen.
//
// Each layer is a plane under the floor plane (planes in ~hippie_defines/lava_looks.dm), cut by masks the heat map makes on
// hidden planes and moved by two flow maps. Every plane is a full screen pass each frame, so they're only on the screen of
// players near lava, as the pool water's are (pool_water_planes.dm).
//
// The glow follows the heat (2026-11-29): white-hot lava lights itself fully and blooms out over the lava round it, molten lava
// partly, cooler lava faintly, crust not at all, so the dark parts of a pool take the room's light like rock and the hot parts
// shine through the dark (hidden planes from the heat map, layered into the emissive and bloom planes, below). Kept from Hippie:
// the heat haze (heat_haze.dm, Medium graphics and up). Paradise's preference to turn
// distortion off is Hippie's Low graphics: no flow and no haze, as nothing moves by itself there.

/// Number of heat haze variants, so tiles next to each other don't ripple in step
#define LAVA_HAZE_KINDS 4
/// How many of them have versions for a pool's west and east edges, that don't spill onto the ground there
#define LAVA_HAZE_EDGE_KINDS 2
/// Number of ember variants in lava_embers.dmi, each its own prime loop; as many tiles again get none
#define LAVA_EMBER_KINDS 12
/// Hot lava's connected surface layers repeat every this many tiles each way
#define LAVA_SURFACE_SIZE 8
/// Its two heat layers repeat every this many: 11 and 13, unlike each other and the rest, so the white-hot, cooler and
/// crusted patches they make between them only come round every 143 tiles (tools/lava_gen/lava_variety.py)
#define LAVA_HEAT_A_SIZE 11
#define LAVA_HEAT_B_SIZE 13
/// Number of bubble variants, each its own prime loop, start, size and pace; one hot lava tile in LAVA_BUBBLE_EVERY gets one
#define LAVA_BUBBLE_KINDS 24
#define LAVA_BUBBLE_EVERY 4
/// Light range and power of lava at the edge of a pool, which lights the ground around it
#define LAVA_SHORE_LIGHT_RANGE 4
#define LAVA_SHORE_LIGHT_POWER 1.25
/// How near hot lava a player stands to see the heat at the edges of their screen, in tiles
#define LAVA_HEAT_SCREEN_RANGE 2
/// Tiles a side of a map chunk, for whether a player is near lava
#define LAVA_EFFECT_CHUNK 16

// ---- The turf

/turf/open/lava
	light_color = LIGHT_COLOR_MOLTEN_LAVA
	/// Does this lava get the flowing surface, embers, bright shore light and heat at the screen's edges? Smoothed lava only: the
	/// surface's edges go by the smoothing
	var/hot_looks = FALSE

/turf/open/lava/smooth
	hot_looks = TRUE
	// Under the floor plane, with its layers over it
	plane = LAVA_PLANE

/turf/open/lava/smooth/Initialize(mapload)
	// Before the parent call, so its first light is already the right one
	if(is_lava_shore())
		light_range = LAVA_SHORE_LIGHT_RANGE
		light_power = LAVA_SHORE_LIGHT_POWER
	. = ..()
	lava_effect_count(src, 1)
	var/ember_roll = lava_hash(x, y, 1) // half the tiles get sparks: the low part says which, the rest which kind
	if(!(ember_roll % 2))
		add_overlay(get_lava_embers(round(ember_roll / 2) % LAVA_EMBER_KINDS))
	if(!mapload)
		update_lava_lights_around(src)

/turf/open/lava/smooth/Destroy(force)
	lava_effect_count(src, -1)
	return ..()

/turf/open/lava/smooth/ChangeTurf(path, list/new_baseturfs, flags)
	. = ..()
	// The lava round it may be at the shore now
	if(.)
		update_lava_lights_around(.)

/// Hot lava's overlays for its current sprite: the surface's pieces, then the glow, the edges for its smoothing and the haze, one
/// list so the edges' multiplies always come after the layers they darken. Replaces emissive_glow_hazards.dm's glow
/turf/open/lava/smooth/update_lava_glow()
	// No glow of its own sprite: how much it glows comes from the heat map (lava_glow and lava_bloom planes, below)
	var/list/glow = get_lava_surface(x, y)
	if(!isnull(smoothing_junction) && smoothing_junction != 255)
		glow += get_lava_edge(smoothing_junction)
	if(hazy)
		// No spill onto the ground beside a pool's west or east edge; the junction's EAST and WEST bits are lava there
		var/side = ""
		if(!isnull(smoothing_junction))
			side = "[(smoothing_junction & WEST) ? "" : "w"][(smoothing_junction & EAST) ? "" : "e"]"
		glow += lava_heat_haze(lava_hash(x, y, 3) % (side ? LAVA_HAZE_EDGE_KINDS : LAVA_HAZE_KINDS), side)
	if(glow ~= lava_glow)
		return
	if(lava_glow)
		cut_overlay(lava_glow)
	lava_glow = glow
	add_overlay(glow)

/// Is this lava at the edge of its pool, next to something that isn't lava?
/turf/open/lava/proc/is_lava_shore()
	for(var/turf/T as anything in RANGE_TURFS(1, src))
		if(!istype(T, /turf/open/lava))
			return TRUE
	return FALSE

/// Gives hot lava the bright light at the shore and the normal one inside the pool
/turf/open/lava/proc/update_lava_light()
	if(!hot_looks || !(flags_1 & INITIALIZED_1))
		return
	var/shore = is_lava_shore()
	var/want_range = shore ? LAVA_SHORE_LIGHT_RANGE : initial(light_range)
	if(light_range != want_range)
		set_light(want_range, shore ? LAVA_SHORE_LIGHT_POWER : initial(light_power))

/// Updates the light of the lava on and around `centre` after it turned into lava or stopped being lava
/proc/update_lava_lights_around(turf/centre)
	for(var/turf/open/lava/L in RANGE_TURFS(1, centre))
		L.update_lava_light()

/**
 * Returns the glow overlay for a lava sprite on `plane`, shared by every tile with that sprite.
 *
 * On the emissive plane all of hot lava is lit, dark crust too, and the rock rim isn't: alpha from red over blue, since the rock
 * in the edge sprites is pure grey and every lava colour is redder than blue. It keeps its own colours there, not Paradise's white:
 * lighting v2 spreads the emissive plane's colours into a wide glow (lighting_v2.dm), and white over the whole pool washed it out
 * to a pale yellow. On the bloom plane it keeps its colours, with alpha from brightness, so the molten rock glows round it and
 * the grey crust doesn't.
 */
/proc/get_lava_glow(icon, icon_state, plane)
	var/static/list/made = list()
	var/key = "[icon]|[icon_state]|[plane]"
	. = made[key]
	if(.)
		return
	var/mutable_appearance/glow = mutable_appearance(icon, icon_state, FLOAT_LAYER, plane)
	if(plane == EMISSIVE_PLANE)
		glow.color = list(1, 0, 0, 25, 0, 1, 0, 0, 0, 0, 1, -25, 0, 0, 0, 0, 0, 0, 0, 0)
	else
		glow.color = list(1, 0, 0, 3, 0, 1, 0, 2.4, 0, 0, 1, 0.6, 0, 0, 0, 0, 0, 0, 0, -1.44)
	glow.appearance_flags |= KEEP_APART
	made[key] = glow
	return glow

/// A scrambled number for map position `x`, `y` (0 to 8166), different for each `salt`: picks a tile's bubble, sparks and haze
/// so the picks make no lattice (neighbours match only as often as chance says). Four rounds of multiply and remainder by
/// primes, every step under 2^24 so BYOND's numbers keep it exact.
/proc/lava_hash(x, y, salt = 0)
	var/h = (x * 7919 + y * 4271 + salt * 6007) % 8191
	h = (h * 1543 + y * 97 + (x * y) % 251 * 29 + salt * 131) % 8179
	h = (h * 2027 + x * 61 + salt * 389) % 8171
	return (h * 1301 + y * 53) % 8167

/// Returns hot lava's pieces at map position `x`, `y`: its layers, heat map and flow maps, and maybe a bubble
/proc/get_lava_surface(x, y)
	var/piece = "[x % LAVA_SURFACE_SIZE]-[y % LAVA_SURFACE_SIZE]"
	// Whether it has one and which kind from the same roll, its low part and the rest, so the kinds come up evenly
	var/roll = lava_hash(x, y, 2)
	var/bubble = (roll % LAVA_BUBBLE_EVERY) ? -1 : round(roll / LAVA_BUBBLE_EVERY) % LAVA_BUBBLE_KINDS
	. = get_lava_layers(piece) + list(
		get_lava_piece("heata", "[x % LAVA_HEAT_A_SIZE]-[y % LAVA_HEAT_A_SIZE]", LAVA_HEAT_PLANE),
		get_lava_piece("heatb", "[x % LAVA_HEAT_B_SIZE]-[y % LAVA_HEAT_B_SIZE]", LAVA_HEAT_B_PLANE),
	)
	if(bubble >= 0)
		. += get_lava_piece("bubble", "[bubble]", FLOAT_PLANE)

/// One state of the surface sheet, "<name>-<piece>", on `plane`, made once
/proc/get_lava_piece(name, piece, plane)
	var/static/list/made = list()
	var/key = "[name]-[piece]"
	. = made[key]
	if(!.)
		. = made[key] = mutable_appearance(LAVA_SURFACE_ICON, key, FLOAT_LAYER, plane)

/// The layers that repeat every LAVA_SURFACE_SIZE tiles, for piece "x-y", made once
/proc/get_lava_layers(piece)
	var/static/list/made = list()
	. = made[piece]
	if(.)
		return
	. = list(
		mutable_appearance(LAVA_SURFACE_ICON, "molten-[piece]"),
		mutable_appearance(LAVA_SURFACE_ICON, "red-[piece]", FLOAT_LAYER, LAVA_RED_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "causticA-[piece]", FLOAT_LAYER, LAVA_CAUSTIC_A_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "causticB-[piece]", FLOAT_LAYER, LAVA_CAUSTIC_B_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "hot-[piece]", FLOAT_LAYER, LAVA_HOT_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "crust-[piece]", FLOAT_LAYER, LAVA_CRUST_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "rockglow-[piece]", FLOAT_LAYER, LAVA_ROCK_GLOW_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "trail-[piece]", FLOAT_LAYER, LAVA_TRAIL_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "trailorder-[piece]", FLOAT_LAYER, LAVA_TRAIL_ORDER_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "flowa-[piece]", FLOAT_LAYER, LAVA_FLOW_A_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "flowb-[piece]", FLOAT_LAYER, LAVA_FLOW_B_PLANE),
	)
	made[piece] = .

/// Returns hot lava's edge for smoothing `junction`: the rock over the floor, the heat map cooled towards it, still flow
/proc/get_lava_edge(junction)
	var/static/list/made = list()
	. = made["[junction]"]
	if(.)
		return
	var/mutable_appearance/cooling = mutable_appearance(LAVA_SURFACE_ICON, "cooling-[junction]", FLOAT_LAYER, LAVA_HEAT_PLANE)
	cooling.blend_mode = BLEND_MULTIPLY
	var/mutable_appearance/cooling_b = mutable_appearance(LAVA_SURFACE_ICON, "cooling-[junction]", FLOAT_LAYER, LAVA_HEAT_B_PLANE)
	cooling_b.blend_mode = BLEND_MULTIPLY
	. = list(
		cooling,
		cooling_b,
		mutable_appearance(LAVA_SURFACE_ICON, "cool-[junction]", FLOAT_LAYER, LAVA_COOLING_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "rim-[junction]", FLOAT_LAYER, FLOOR_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "calm-[junction]", FLOAT_LAYER, LAVA_FLOW_A_PLANE),
		mutable_appearance(LAVA_SURFACE_ICON, "calm-[junction]", FLOAT_LAYER, LAVA_FLOW_B_PLANE),
	)
	made["[junction]"] = .

/// Returns sparks rising off lava for `kind`, on a hidden plane shown over the lighting, so they never catch clicks
/proc/get_lava_embers(kind)
	var/static/list/made = list()
	. = made["[kind]"]
	if(.)
		return
	var/mutable_appearance/embers = mutable_appearance('hippiestation/icons/effects/lava_embers.dmi', "embers-[kind]", FLOAT_LAYER, LAVA_EMBER_PLANE)
	embers.appearance_flags = KEEP_APART | RESET_COLOR | RESET_ALPHA | RESET_TRANSFORM
	. = made["[kind]"] = embers

// ---- The planes

/obj/screen/plane_master
	/// Is this plane master one of lava's, off the screen of players away from lava?
	var/lava_effect = FALSE
	/// How far this plane flows with hot lava's two flow maps, in pixels
	var/lava_flow_size = 0
	/// How long one wave of this plane's flow takes to pass
	var/lava_flow_period = LAVA_FLOW_PERIOD
	/// Does this plane use the two flow maps the other way round, so its waves differ from the other planes'?
	var/lava_flow_swapped = FALSE
	/// Render target of the mask a lava layer shows through
	var/lava_mask_target
	/// Render target of a second mask it shows through as well
	var/lava_second_mask_target
	/// Does the layer show where its mask isn't, instead of where it is?
	var/lava_mask_inverse = FALSE
	/// Colour matrix turning hot lava's heat map (red, times alpha) into a layer's mask in alpha
	var/list/lava_threshold

/// The filters of one of lava's planes: the flow, then the heat haze, then the masks it's cut to
/obj/screen/plane_master/proc/lava_filters(flow, haze)
	. = list()
	if(flow && lava_flow_size)
		// Each plane's flows a hair apart (an x offset under 0.1 px, by plane): an animate() chain on a filter stops with "bad
		// arg name 'size'" when another plane has a filter of the same values, as the swapped planes' did at times
		// (tools/byond_reports/filter_animate_clash)
		var/hair = abs(plane) * 0.001
		. += filter(type = "displace", render_source = lava_flow_first(), size = lava_flow_size, x = hair)
		. += filter(type = "displace", render_source = lava_flow_second(), size = 0, x = hair + 0.0005)
	if(haze)
		. += filter(type = "displace", render_source = HEAT_HAZE_RENDER_TARGET, size = HEAT_HAZE_DISPLACE_SIZE)
	if(lava_threshold)
		. += filter(type = "layer", render_source = LAVA_HEAT_RENDER_TARGET)
		. += filter(type = "layer", render_source = LAVA_HEAT_B_RENDER_TARGET, blend_mode = BLEND_ADD)
		. += filter(type = "color", color = lava_threshold)
	if(lava_mask_target && lava_mask_inverse)
		. += filter(type = "alpha", render_source = lava_mask_target, flags = MASK_INVERSE)
	else if(lava_mask_target)
		. += filter(type = "alpha", render_source = lava_mask_target)
	if(lava_second_mask_target)
		. += filter(type = "alpha", render_source = lava_second_mask_target)

/// The flow map this plane moves by first, and second, a quarter wave behind
/obj/screen/plane_master/proc/lava_flow_first()
	return lava_flow_swapped ? LAVA_FLOW_B_RENDER_TARGET : LAVA_FLOW_A_RENDER_TARGET

/obj/screen/plane_master/proc/lava_flow_second()
	return lava_flow_swapped ? LAVA_FLOW_A_RENDER_TARGET : LAVA_FLOW_B_RENDER_TARGET

/// The rebuilt filters for this player: flowing on Medium graphics and up, and the drawn ones bent by the haze while it's on
/obj/screen/plane_master/proc/set_lava_filters(mob/mymob)
	var/moving = mymob?.client?.prefs?.graphics_quality() >= GRAPHICS_QUALITY_MEDIUM
	var/hidden = copytext(render_target, 1, 2) == "*"
	filters = lava_filters(moving, moving && !hidden && mymob?.hud_used?.heat_haze_on)
	if(!moving || !lava_flow_size)
		return
	// Found by render source, as Paradise does: taken as filters[1] and filters[2], the two planes with the flow maps swapped
	// got a runtime ("bad arg name 'size'") each time their filters were put on
	var/flow_a
	var/flow_b
	for(var/dm_filter/flow as anything in filters)
		if(flow.type != "displace")
			continue
		if(flow.render_source == lava_flow_first())
			flow_a = flow
		else if(flow.render_source == lava_flow_second())
			flow_b = flow
	if(!flow_a || !flow_b)
		return
	// The two flow maps' sizes going round as cos and sin make their waves travel
	var/quarter = lava_flow_period / 4
	animate(flow_a, size = 0, time = quarter, loop = -1, easing = SINE_EASING | EASE_IN)
	animate(size = -lava_flow_size, time = quarter, easing = SINE_EASING | EASE_OUT)
	animate(size = 0, time = quarter, easing = SINE_EASING | EASE_IN)
	animate(size = lava_flow_size, time = quarter, easing = SINE_EASING | EASE_OUT)
	animate(flow_b, size = lava_flow_size, time = quarter, loop = -1, easing = SINE_EASING | EASE_OUT)
	animate(size = 0, time = quarter, easing = SINE_EASING | EASE_IN)
	animate(size = -lava_flow_size, time = quarter, easing = SINE_EASING | EASE_OUT)
	animate(size = 0, time = quarter, easing = SINE_EASING | EASE_IN)

/obj/screen/plane_master/backdrop(mob/mymob)
	. = ..()
	if(lava_effect)
		set_lava_filters(mymob)

// No shared parent type: the hud makes one of every plane master type, so a parent would be one more plane master

/// Hot lava itself, the turfs, with its molten layer, flowing gently. Clickable, since the lava turfs are drawn on it
/obj/screen/plane_master/lava_molten
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	name = "lava plane master"
	plane = LAVA_PLANE
	lava_flow_size = LAVA_FLOW_SIZE

/// Cooler, darker lava where the heat map is cooler, flowing with the molten layer
/obj/screen/plane_master/lava_red
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "cooling lava plane master"
	plane = LAVA_RED_PLANE
	lava_flow_size = LAVA_FLOW_SIZE
	lava_mask_target = LAVA_RED_MASK_RENDER_TARGET

/// Bright veins added over the lava, sliding through the second caustic layer, fading out where the lava is cooler
/obj/screen/plane_master/lava_caustic_a
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava caustic plane master"
	plane = LAVA_CAUSTIC_A_PLANE
	blend_mode = BLEND_ADD
	lava_flow_size = LAVA_CAUSTIC_FLOW_SIZE
	lava_flow_period = LAVA_CAUSTIC_FLOW_PERIOD
	lava_mask_target = LAVA_RED_MASK_RENDER_TARGET
	lava_mask_inverse = TRUE

/// The second layer of bright veins, larger, moving further, slower and the other way round from the first
/obj/screen/plane_master/lava_caustic_b
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava caustic plane master"
	plane = LAVA_CAUSTIC_B_PLANE
	blend_mode = BLEND_ADD
	lava_flow_size = LAVA_CAUSTIC_B_FLOW_SIZE
	lava_flow_period = LAVA_CAUSTIC_B_FLOW_PERIOD
	lava_flow_swapped = TRUE
	lava_mask_target = LAVA_RED_MASK_RENDER_TARGET
	lava_mask_inverse = TRUE

/// White-hot lava where the heat map is hottest, flowing with the molten layer under it
/obj/screen/plane_master/lava_hot
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "white-hot lava plane master"
	plane = LAVA_HOT_PLANE
	lava_flow_size = LAVA_FLOW_SIZE
	lava_mask_target = LAVA_HOT_MASK_RENDER_TARGET

/// Bits of crust where the heat map is coolest, coming up crisp in clusters and sinking again as it moves
/obj/screen/plane_master/lava_crust
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava crust plane master"
	plane = LAVA_CRUST_PLANE
	lava_mask_target = LAVA_CRUST_MASK_RENDER_TARGET

/// A subtle orange glow added on the rock near the lava, strongest at its edge
/obj/screen/plane_master/lava_rock_glow
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava rock glow plane master"
	plane = LAVA_ROCK_GLOW_PLANE
	blend_mode = BLEND_ADD
	lava_mask_target = LAVA_CRUST_MASK_RENDER_TARGET
	lava_second_mask_target = LAVA_NEAR_MASK_RENDER_TARGET

/// What lava leaves on the rock near it: pooled cracks, edge film, specks, each pixel there or not as the rock cools
/obj/screen/plane_master/lava_trail
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava trail plane master"
	plane = LAVA_TRAIL_PLANE
	lava_mask_target = LAVA_CRUST_MASK_RENDER_TARGET
	lava_second_mask_target = LAVA_TRAIL_ORDER_RENDER_TARGET

/obj/screen/plane_master/lava_trail/lava_filters(flow, haze)
	. = ..()
	. += filter(type = "bloom", threshold = "#000000", size = 1, offset = 1, alpha = 120)

/// Lava cooling towards the shore, multiplied over all its layers: orange, dark red, near black at the rock
/obj/screen/plane_master/lava_cooling
	lava_effect = TRUE
	appearance_flags = PLANE_MASTER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava cooling plane master"
	plane = LAVA_COOLING_PLANE
	blend_mode = BLEND_MULTIPLY

/// Hidden plane with hot lava's first heat layer, half the weights for its layers, moving with the two flow maps
/obj/screen/plane_master/lava_heat
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava heat plane master"
	plane = LAVA_HEAT_PLANE
	render_target = LAVA_HEAT_RENDER_TARGET
	lava_flow_size = LAVA_HEAT_FLOW_SIZE
	lava_flow_period = LAVA_HEAT_FLOW_PERIOD

/// Hidden plane with hot lava's second heat layer, moving further, slower and the other way round from the first
/obj/screen/plane_master/lava_heat_b
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava heat plane master"
	plane = LAVA_HEAT_B_PLANE
	render_target = LAVA_HEAT_B_RENDER_TARGET
	lava_flow_size = LAVA_HEAT_B_FLOW_SIZE
	lava_flow_period = LAVA_HEAT_B_FLOW_PERIOD
	lava_flow_swapped = TRUE

/// Hidden plane with only filters: the white-hot layer's mask, fading in from heat 0.657 to 0.782 (half at 0.719), so it
/// blends into the molten lava round it
/obj/screen/plane_master/lava_hot_mask
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "white-hot lava mask plane master"
	plane = LAVA_HOT_MASK_PLANE
	render_target = LAVA_HOT_MASK_RENDER_TARGET
	lava_threshold = list(0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -5.252, 0, 0, 0, 0)

/// Hidden plane with only filters: how much hot lava lights itself, in incandescent orange, from nothing at heat 0.43 (crust) up
/// to full at 0.85 (white-hot): about a sixth for cooler lava, half for molten. Layered into the emissive plane (lava_emissive())
/obj/screen/plane_master/lava_glow
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava glow plane master"
	plane = LAVA_GLOW_PLANE
	render_target = LAVA_GLOW_RENDER_TARGET
	lava_threshold = list(0, 0, 0, 2.4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0.62, 0.28, -1.032)

/// Hidden plane with only filters: the white-hot lava, from heat 0.68 to full at 0.85, pale yellow. Layered into the emissive bloom
/// plane, which blooms it and cuts away what's already lit, so the halo falls on the darker lava and rock round it
/obj/screen/plane_master/lava_bloom
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava bloom plane master"
	plane = LAVA_BLOOM_PLANE
	render_target = LAVA_BLOOM_RENDER_TARGET
	lava_threshold = list(0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0.82, 0.45, -4.08)

/// Hidden plane with only filters: the cooler lava's mask, fading in from heat 0.564 down to 0.439 (half at 0.501)
/obj/screen/plane_master/lava_red_mask
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "cooling lava mask plane master"
	plane = LAVA_RED_MASK_PLANE
	render_target = LAVA_RED_MASK_RENDER_TARGET
	lava_threshold = list(0, 0, 0, -8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4.51, 0, 0, 0, 0)

/// Hidden plane with only filters: the rock's mask, fading in from heat 0.423 down to 0.351 (half at 0.387)
/obj/screen/plane_master/lava_crust_mask
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava crust mask plane master"
	plane = LAVA_CRUST_MASK_PLANE
	render_target = LAVA_CRUST_MASK_RENDER_TARGET
	lava_threshold = list(0, 0, 0, -14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5.918, 0, 0, 0, 0)

/// Hidden plane with only filters: how near the lava's edge the rock is, 1 at the edge to 0 at 0.12 cooler (heat 0.279)
/obj/screen/plane_master/lava_near_mask
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava edge mask plane master"
	plane = LAVA_NEAR_MASK_PLANE
	render_target = LAVA_NEAR_MASK_RENDER_TARGET
	lava_threshold = list(0, 0, 0, 8.333, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -2.325, 0, 0, 0, 0)

/// Hidden plane with each trail pixel's cooling order, times how near the lava it is, cut to whole pixels over 0.2
/obj/screen/plane_master/lava_trail_order
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava trail order plane master"
	plane = LAVA_TRAIL_ORDER_PLANE
	render_target = LAVA_TRAIL_ORDER_RENDER_TARGET
	lava_mask_target = LAVA_NEAR_MASK_RENDER_TARGET

/obj/screen/plane_master/lava_trail_order/lava_filters(flow, haze)
	. = ..()
	// Only the alpha matters here, it's a mask
	. += filter(type = "color", color = list(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 40, 1, 1, 1, -8))

/// Hidden plane with hot lava's first flow map, read by the flowing planes
/obj/screen/plane_master/lava_flow_a
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava flow plane master"
	plane = LAVA_FLOW_A_PLANE
	render_target = LAVA_FLOW_A_RENDER_TARGET

/// Hidden plane with hot lava's second flow map, a quarter wave on from the first
/obj/screen/plane_master/lava_flow_b
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava flow plane master"
	plane = LAVA_FLOW_B_PLANE
	render_target = LAVA_FLOW_B_RENDER_TARGET

/// Hidden plane with sparks rising off lava, glowing, behind mobs and objects. The relay below shows it over the lighting, so
/// they're never dimmed
/obj/screen/plane_master/lava_embers
	lava_effect = TRUE
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	name = "lava embers plane master"
	plane = LAVA_EMBER_PLANE
	render_target = LAVA_EMBER_RENDER_TARGET

/obj/screen/plane_master/lava_embers/lava_filters(flow, haze)
	. = ..()
	. += filter(type = "bloom", threshold = "#000000", size = 2, offset = 1, alpha = 200)
	. += filter(type = "alpha", render_source = GAME_PLANE_RENDER_TARGET, flags = MASK_INVERSE)

/// Lava's sparks over the lighting, on screen while the lava effects are on
/obj/screen/lava_ember_relay
	screen_loc = "SOUTHWEST"
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	plane = ABOVE_LIGHTING_PLANE
	layer = ABOVE_LIGHTING_LAYER + 0.04
	render_source = LAVA_EMBER_RENDER_TARGET
	appearance_flags = PASS_MOUSE | NO_CLIENT_COLOR

/// Glaring orange edges on the screen of a player standing by hot lava
/obj/screen/fullscreen/lava_heat
	icon = 'hippiestation/icons/effects/lava_heat_screen.dmi'
	icon_state = "heat"
	blend_mode = BLEND_ADD

// ---- Only near lava

/datum/hud
	/// Are lava's planes on this player's screen? The watcher below turns them on near lava
	var/lava_effects_on = FALSE
	/// Lava's sparks over the lighting, on screen while the lava effects are on
	var/obj/screen/lava_ember_relay/lava_embers

/datum/hud/Destroy()
	QDEL_NULL(lava_embers)
	return ..()

/datum/hud/proc/set_lava_effects(on)
	lava_effects_on = on
	var/client/viewer = mymob?.client
	if(!lava_embers)
		lava_embers = new
	lava_emissive(on)
	if(!on)
		viewer?.screen -= lava_embers
		remove_lava_planes()
		return
	for(var/plane in plane_masters)
		var/obj/screen/plane_master/master = plane_masters[plane]
		if(master.lava_effect)
			master.backdrop(mymob)
			viewer?.screen |= master
	viewer?.screen |= lava_embers
	// A displace filter put on as its map's plane comes on screen can come up blank (heat_haze.dm), so the flows go on again
	addtimer(CALLBACK(src, PROC_REF(refresh_lava_flow)), 2 SECONDS)

/// Layers hot lava's glow into the emissive plane and its white-hot into the bloom plane, or takes them out
/datum/hud/proc/lava_emissive(on)
	var/obj/screen/plane_master/emissive = plane_masters["[EMISSIVE_PLANE]"]
	if(emissive)
		// Under the blockers' mask, as every other glow is: a mob on the lava isn't lit by it
		emissive.filters = list()
		if(on)
			emissive.filters += filter(type = "layer", render_source = LAVA_GLOW_RENDER_TARGET)
		emissive.filters += filter(type = "alpha", render_source = EMISSIVE_BLOCKER_RENDER_TARGET, flags = MASK_INVERSE)
	var/obj/screen/plane_master/emissive_bloom/bloom = plane_masters["[EMISSIVE_BLOOM_PLANE]"]
	if(bloom && bloom.lava_bloom_on != on)
		bloom.lava_bloom_on = on
		bloom.rebuild_filters()

/obj/screen/plane_master/emissive_bloom
	/// Is hot lava's white-hot layered in, for a player near lava?
	var/lava_bloom_on = FALSE

/// The layers that go in before the bloom: hot lava's white-hot, near lava
/obj/screen/plane_master/emissive_bloom/proc/lava_bloom_layers()
	. = list()
	if(lava_bloom_on)
		. += filter(type = "layer", render_source = LAVA_BLOOM_RENDER_TARGET)

/// Puts its filters on again, with lighting v2's or without
/obj/screen/plane_master/emissive_bloom/proc/rebuild_filters()
	if(light_v2_on)
		light_v2_filters(TRUE)
		return
	filters = lava_bloom_layers()
	filters += filter(type = "alpha", render_source = EMISSIVE_BLOCKER_RENDER_TARGET, flags = MASK_INVERSE)
	filters += filter(type = "bloom", threshold = COLOR_BLACK, size = EMISSIVE_BLOOM_SIZE, offset = EMISSIVE_BLOOM_OFFSET, alpha = EMISSIVE_BLOOM_ALPHA)
	filters += filter(type = "alpha", render_source = EMISSIVE_RENDER_TARGET, flags = MASK_INVERSE)
	filters += filter(type = "alpha", render_source = EMISSIVE_UNBLOCKABLE_RENDER_TARGET, flags = MASK_INVERSE)

/datum/hud/proc/refresh_lava_flow()
	if(!lava_effects_on)
		return
	for(var/plane in plane_masters)
		var/obj/screen/plane_master/master = plane_masters[plane]
		if(master.lava_effect && master.lava_flow_size)
			master.backdrop(mymob)

/// Takes lava's planes off the player's screen, since each costs a full screen pass every frame
/datum/hud/proc/remove_lava_planes()
	var/client/viewer = mymob?.client
	if(!viewer)
		return
	for(var/plane in plane_masters)
		var/obj/screen/plane_master/master = plane_masters[plane]
		if(master.lava_effect)
			viewer.screen -= master

// Showing the hud again puts every plane master back on the screen and takes the relay off
/datum/hud/plane_masters_update()
	. = ..()
	var/turf/here = get_turf(mymob?.client?.eye || mymob)
	if(!lava_effects_on && here && lava_effects_near(here))
		set_lava_effects(TRUE)
	else if(lava_effects_on)
		mymob?.client?.screen |= lava_embers
	else
		remove_lava_planes()

/// Lava tiles per map chunk, a list of counts for each z-level, like heat_haze.dm's
GLOBAL_LIST_EMPTY(lava_effect_chunks)
GLOBAL_DATUM(lava_effects_watcher, /datum/lava_effects_watcher)

/proc/lava_effect_count(turf/T, change)
	if(!T?.z)
		return
	if(GLOB.lava_effect_chunks.len < T.z)
		GLOB.lava_effect_chunks.len = T.z
	var/list/counts = GLOB.lava_effect_chunks[T.z]
	var/wide = CEILING(world.maxx / LAVA_EFFECT_CHUNK, 1)
	if(!counts)
		counts = new /list(wide * CEILING(world.maxy / LAVA_EFFECT_CHUNK, 1))
		GLOB.lava_effect_chunks[T.z] = counts
	var/index = round((T.x - 1) / LAVA_EFFECT_CHUNK) + round((T.y - 1) / LAVA_EFFECT_CHUNK) * wide + 1
	counts[index] = max(0, counts[index] + change)
	if(change > 0 && !GLOB.lava_effects_watcher)
		GLOB.lava_effects_watcher = new

/// Is there hot lava in T's chunk or the ones round it? That reaches a little past a player's screen, so the planes are on before
/// any lava comes into view.
/proc/lava_effects_near(turf/T)
	if(!T || GLOB.lava_effect_chunks.len < T.z)
		return FALSE
	var/list/counts = GLOB.lava_effect_chunks[T.z]
	if(!counts)
		return FALSE
	var/wide = CEILING(world.maxx / LAVA_EFFECT_CHUNK, 1)
	var/high = counts.len / wide
	var/cx = round((T.x - 1) / LAVA_EFFECT_CHUNK)
	var/cy = round((T.y - 1) / LAVA_EFFECT_CHUNK)
	for(var/y in max(cy - 1, 0) to min(cy + 1, high - 1))
		for(var/x in max(cx - 1, 0) to min(cx + 1, wide - 1))
			if(counts[x + y * wide + 1])
				return TRUE
	return FALSE

/// Is there hot lava within LAVA_HEAT_SCREEN_RANGE tiles of T?
/proc/lava_heat_near(turf/T)
	if(!T)
		return FALSE
	for(var/turf/open/lava/L in RANGE_TURFS(LAVA_HEAT_SCREEN_RANGE, T))
		if(L.hot_looks)
			return TRUE
	return FALSE

/// Turns lava's planes on for players near lava and off for everyone else, and the heat at the screen's edges for the living
/// standing right by it, once a second
/datum/lava_effects_watcher

/datum/lava_effects_watcher/New()
	START_PROCESSING(SSprocessing, src)

/datum/lava_effects_watcher/process()
	for(var/client/C as anything in GLOB.clients)
		var/mob/viewer = C.mob
		var/datum/hud/hud = viewer?.hud_used
		if(!hud)
			continue
		var/near = lava_effects_near(get_turf(C.eye))
		if(near != hud.lava_effects_on)
			hud.set_lava_effects(near)
		if(near && isliving(viewer) && viewer.stat != DEAD && lava_heat_near(get_turf(viewer)))
			if(!viewer.screens["lava_heat"])
				var/obj/screen/fullscreen/heat = viewer.overlay_fullscreen("lava_heat", /obj/screen/fullscreen/lava_heat)
				heat.alpha = 0
				animate(heat, alpha = 255, time = 1 SECONDS)
		else if(viewer.screens["lava_heat"])
			viewer.clear_fullscreen("lava_heat", 1 SECONDS)

#undef LAVA_HAZE_KINDS
#undef LAVA_HAZE_EDGE_KINDS
#undef LAVA_EMBER_KINDS
#undef LAVA_SURFACE_SIZE
#undef LAVA_HEAT_A_SIZE
#undef LAVA_HEAT_B_SIZE
#undef LAVA_BUBBLE_KINDS
#undef LAVA_BUBBLE_EVERY
#undef LAVA_SHORE_LIGHT_RANGE
#undef LAVA_SHORE_LIGHT_POWER
#undef LAVA_HEAT_SCREEN_RANGE
#undef LAVA_EFFECT_CHUNK
