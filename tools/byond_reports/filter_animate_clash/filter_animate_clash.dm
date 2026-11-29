// animate() chains on filters break when another object has a filter of the same values (seen on 516.1666 and 516.1689,
// 2026-11-29). Two objects, each with two displace filters on the same two render sources, animated through the same sizes
// in a different order: the second object's chain stops with "bad arg name 'size'" (in game, every time its filters were
// put on). ANIMATION_CONTINUE with the object named on each step fails the same way. Filters that differ in any value (here a
// tiny x offset) work. Found in tools/fxgraph's plasma demo and Hippie's lava (hippiestation/code/modules/lighting/lava_looks.dm).
// Run: tools/byond_reports/run.sh filter_animate_clash

/obj/proc/apply(s, src0, src1, x0, x1)
	filters = list(filter(type = "displace", render_source = src0, size = s, x = x0), filter(type = "displace", render_source = src1, size = 0, x = x1))
	var/dm_filter/a0 = filters[1]
	var/dm_filter/a1 = filters[2]
	animate(a0, size = 0, time = 27.5, loop = -1)
	animate(size = -s, time = 27.5)
	animate(size = 0, time = 27.5)
	animate(size = s, time = 27.5)
	animate(a1, size = s, time = 27.5, loop = -1)
	animate(size = 0, time = 27.5)
	animate(size = -s, time = 27.5)
	animate(size = 0, time = 27.5)

/proc/attempt(label, unique)
	var/obj/A = new
	var/obj/B = new
	. = "OK"
	try
		A.apply(6, "*a", "*b", 0, unique ? 0.001 : 0)
		B.apply(9, "*b", "*a", unique ? 0.002 : 0, unique ? 0.003 : 0)
	catch(var/exception/e)
		. = "BUG: [e.name]"
	world.log << "[label]: [.]"

/world/New()
	world.log << "BYOND [world.byond_version].[world.byond_build]"
	attempt("same filter values on two objects", FALSE)
	attempt("each filter unique (tiny x offsets)", TRUE)
	shutdown()
