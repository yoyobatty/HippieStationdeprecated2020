// Lava's looks (hippiestation/code/modules/lighting/lava_looks.dm), from Paradise (lava-looks, 2026-11-29): one connected pool
// of flowing layers, white-hot in its cracks and cooling at the edges, crust coming up and sinking, trails on the rock beside it,
// bubbles and sparks. Only on the screen of players near lava, since every plane here is a full screen pass each frame.

/// Lava's surface pieces: layers, heat and flow maps, edges and bubbles
#define LAVA_SURFACE_ICON 'hippiestation/icons/turf/floors/lava_surface.dmi'

// Hidden planes, read by the drawn ones below. Plane order doesn't matter for a render source, so they sit out of the way
/// Two maps that make hot lava flow, see /obj/screen/plane_master/proc/lava_flow_filters()
#define LAVA_FLOW_B_PLANE -60
#define LAVA_FLOW_B_RENDER_TARGET "*LAVA_FLOW_B_PLANE"
#define LAVA_FLOW_A_PLANE -59
#define LAVA_FLOW_A_RENDER_TARGET "*LAVA_FLOW_A_PLANE"
/// Sparks rising off lava, shown over the lighting by a relay
#define LAVA_EMBER_PLANE -58
#define LAVA_EMBER_RENDER_TARGET "*LAVA_EMBER_PLANE"
/// The trails' cooling order near the lava, cut to whole pixels: the mask the trail layer shows through
#define LAVA_TRAIL_ORDER_PLANE -57
#define LAVA_TRAIL_ORDER_RENDER_TARGET "*LAVA_TRAIL_ORDER_PLANE"
/// Hot lava's two heat layers, and the masks their sum makes: white-hot, cooler, rock, near the lava
#define LAVA_HEAT_B_PLANE -56
#define LAVA_HEAT_B_RENDER_TARGET "*LAVA_HEAT_B_PLANE"
#define LAVA_HEAT_PLANE -55
#define LAVA_HEAT_RENDER_TARGET "*LAVA_HEAT_PLANE"
#define LAVA_HOT_MASK_PLANE -54
#define LAVA_HOT_MASK_RENDER_TARGET "*LAVA_HOT_MASK_PLANE"
#define LAVA_RED_MASK_PLANE -53
#define LAVA_RED_MASK_RENDER_TARGET "*LAVA_RED_MASK_PLANE"
#define LAVA_CRUST_MASK_PLANE -52
#define LAVA_CRUST_MASK_RENDER_TARGET "*LAVA_CRUST_MASK_PLANE"
#define LAVA_NEAR_MASK_PLANE -51
#define LAVA_NEAR_MASK_RENDER_TARGET "*LAVA_NEAR_MASK_PLANE"
/// How much each bit of hot lava lights itself, from the heat map, layered into the emissive plane: crust not at all, cooler lava
/// faintly, molten lava partly, white-hot fully. Out of the way of the drawn planes, like the pool's and the fires' hidden ones
#define LAVA_GLOW_PLANE -380
#define LAVA_GLOW_RENDER_TARGET "*LAVA_GLOW_PLANE"
/// The white-hot lava alone, layered into the emissive bloom plane, so it glows out over the darker lava round it
#define LAVA_BLOOM_PLANE -379
#define LAVA_BLOOM_RENDER_TARGET "*LAVA_BLOOM_PLANE"

// Drawn planes, under the floor plane, in this order. Two runs of free plane numbers: nothing between them draws where lava is
/// Hot lava itself with its molten layer, then cooler lava, two caustic layers and white-hot
#define LAVA_PLANE -35
#define LAVA_RED_PLANE -34
#define LAVA_CAUSTIC_A_PLANE -33
#define LAVA_CAUSTIC_B_PLANE -32
#define LAVA_HOT_PLANE -31
/// Rock, the rock's glow and the trails near the lava, and the cooling towards the shore over all of them
#define LAVA_CRUST_PLANE -14
#define LAVA_ROCK_GLOW_PLANE -13
#define LAVA_TRAIL_PLANE -12
#define LAVA_COOLING_PLANE -11

/// Furthest hot lava's molten layers move as they flow, in pixels, and how long one wave takes to pass
#define LAVA_FLOW_SIZE 5
#define LAVA_FLOW_PERIOD (7 SECONDS)
/// The same for its two heat layers, which slide over each other so the layers' blobs grow, shrink, merge and split
#define LAVA_HEAT_FLOW_SIZE 16
#define LAVA_HEAT_FLOW_PERIOD (9 SECONDS)
#define LAVA_HEAT_B_FLOW_SIZE 28
#define LAVA_HEAT_B_FLOW_PERIOD (21 SECONDS)
/// The same for its two caustic layers, which slide through each other
#define LAVA_CAUSTIC_FLOW_SIZE 4
#define LAVA_CAUSTIC_FLOW_PERIOD (9 SECONDS)
#define LAVA_CAUSTIC_B_FLOW_SIZE 6
#define LAVA_CAUSTIC_B_FLOW_PERIOD (13 SECONDS)

/// Molten lava's light, deep orange. rgb(255, 116, 40)
#define LIGHT_COLOR_MOLTEN_LAVA "#FF7428"
