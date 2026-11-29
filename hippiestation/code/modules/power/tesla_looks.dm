// The tesla engine as ball lightning (2026-11-29): the energy ball is a white-hot core in a crackling shell of plasma, filaments
// of lightning reaching out of it and turning round it, a violet corona, and it lights itself up in the dark. Its mini-balls are
// the same, smaller. Its zaps are glowing bolts that fork, laid tile by tile from twelve pieces picked at random so no two look
// alike, flickering once and dying out, with a flash where they strike. Sprites from tools/tesla_gen/tesla.py.

#define TESLA_BALL_ICON 'hippiestation/icons/effects/tesla_ball.dmi'
#define TESLA_BOLT_ICON 'hippiestation/icons/effects/tesla_bolt.dmi'
/// How many bolt pieces there are to pick from (seg1..segN)
#define TESLA_BOLT_PIECES 12
/// How long the flash where a bolt strikes plays
#define TESLA_SPARK_TIME 6
/// How strongly the ball and its bolts glow through the dark (0 to 255): softly, they're bright enough
#define TESLA_GLOW_ALPHA 110

/obj/singularity/energy_ball/Initialize(mapload, starting_energy = 50, is_miniball = FALSE)
	. = ..()
	icon = TESLA_BALL_ICON
	icon_state = "ball"
	set_emissive_glow("glow", alpha = TESLA_GLOW_ALPHA) // in place of the stock sprite's (emissive_glow_hazards.dm)

/// One tile's piece of a bolt
/obj/effect/tesla_bolt
	name = ""
	icon = TESLA_BOLT_ICON
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	anchored = TRUE
	layer = ABOVE_ALL_MOB_LAYER

/obj/effect/tesla_bolt/singularity_pull()
	return

/obj/effect/tesla_bolt/singularity_act()
	return

/**
  * Draws a bolt of lightning from `source` to `target` for `time`: a piece a tile long, each picked at random, laid end to end
  * along the line between them (the pieces all start and end in their middle, so they join), glowing through the dark. It
  * flickers once and dies out. Where it strikes, a flash.
  */
/proc/tesla_bolt_draw(atom/source, atom/target, time = 5)
	var/turf/start = get_turf(source)
	var/turf/end = get_turf(target)
	if(!start || !end || start.z != end.z)
		return
	var/dx = (end.x - start.x) * world.icon_size
	var/dy = (end.y - start.y) * world.icon_size
	var/length = sqrt(dx * dx + dy * dy)
	if(length < 1)
		return
	var/angle = Get_Angle(start, end)
	for(var/along = 0, along < length, along += world.icon_size)
		var/piece = min(world.icon_size, length - along)
		var/middle = along + piece / 2
		// Where the piece's middle is, as a turf and what's left over in pixels
		var/px = sin(angle) * middle
		var/py = cos(angle) * middle
		var/tx = round((px + world.icon_size / 2) / world.icon_size)
		var/ty = round((py + world.icon_size / 2) / world.icon_size)
		var/turf/where = locate(start.x + tx, start.y + ty, start.z)
		if(!where)
			continue
		var/obj/effect/tesla_bolt/bolt = new(where)
		bolt.icon_state = "seg[rand(1, TESLA_BOLT_PIECES)]"
		bolt.pixel_x = round(px - tx * world.icon_size)
		bolt.pixel_y = round(py - ty * world.icon_size)
		var/matrix/turn = matrix()
		if(piece < world.icon_size) // the last piece, cut short where it strikes
			turn.Scale(1, piece / world.icon_size)
		turn.Turn(angle)
		bolt.transform = turn
		bolt.add_overlay(emissive_glow(TESLA_BOLT_ICON, bolt.icon_state, alpha = TESLA_GLOW_ALPHA))
		tesla_bolt_fade(bolt, time)
	var/obj/effect/tesla_bolt/spark = new(end)
	spark.icon_state = "spark"
	spark.add_overlay(emissive_glow(TESLA_BOLT_ICON, "spark", alpha = TESLA_GLOW_ALPHA))
	QDEL_IN(spark, TESLA_SPARK_TIME)

/// A bolt's flicker: bright, dim for a moment, bright, then dying out over the rest of `time`
/proc/tesla_bolt_fade(obj/effect/tesla_bolt/bolt, time)
	animate(bolt, alpha = 120, time = 1)
	animate(alpha = 255, time = 1)
	animate(alpha = 0, time = max(time - 2, 1))
	QDEL_IN(bolt, time)

#undef TESLA_BALL_ICON
#undef TESLA_BOLT_ICON
#undef TESLA_BOLT_PIECES
#undef TESLA_SPARK_TIME
#undef TESLA_GLOW_ALPHA
