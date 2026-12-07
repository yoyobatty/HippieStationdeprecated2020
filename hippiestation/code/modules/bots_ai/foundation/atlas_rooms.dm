// The atlas, stage 4 (bm8_runs/atlas_plan.md): what a room is for, from what's in it. A room with a meat processor and a deep fryer is a
// kitchen whatever its area is called; a jobs's "go to the kitchen" can ask for one on any map, where it named the area type before.
// A room_role hint (foundation/atlas.dm) placed in a room gives it that role as well, for a room the fixtures don't tell.
//
// Rooms are areas here, as the jobs that ask go by area. Built the first time it's asked, from the machines on the level, and again when
// it's ten minutes old (a kitchen built mid-round becomes one).

#define ATLAS_ROOMS_FRESH (10 MINUTES)

/// Fixtures that make a room what it's for. A room needs ATLAS_ROLE_NEEDS[role] of them (one by default).
/proc/atlas_role_rules()
	return list(
		"kitchen" = list(/obj/machinery/processor, /obj/machinery/gibber, /obj/machinery/deepfryer, /obj/machinery/grill, /obj/machinery/icecream_vat, /obj/machinery/chem_master/condimaster, /obj/machinery/smartfridge/food),
		"bar" = list(/obj/machinery/chem_dispenser/drinks, /obj/machinery/vending/boozeomat),
		"hydroponics" = list(/obj/machinery/hydroponics/constructable, /obj/machinery/seed_extractor, /obj/machinery/biogenerator, /obj/machinery/vending/hydroseeds),
		"medbay" = list(/obj/machinery/sleeper, /obj/machinery/clonepod),
		"chemistry" = list(/obj/machinery/chem_master, /obj/machinery/chem_heater),
		"lab" = list(/obj/machinery/rnd/production/protolathe, /obj/machinery/rnd/destructive_analyzer),
		"robotics" = list(/obj/machinery/mecha_part_fabricator),
		"surgery" = list(/obj/structure/table/optable),
		"morgue" = list(/obj/structure/bodycontainer/morgue),
		"brig" = list(/obj/machinery/door_timer),
		"virology" = list(/obj/machinery/computer/pandemic),
		"genetics" = list(/obj/machinery/computer/scan_consolenew))

/// How many of its fixtures a role needs: two hydroponics trays could be anybody's pot plants, and one tray stands in some bars.
/// A kitchen two: a microwave-less break room with a fridge of snacks isn't one, and Hippie's Hydroponics has a processor of its own.
/// A bar two: the Captain's Quarters and a maintenance den have a Booze-O-Mat each (Meta).
/// A medbay two: the Brig and Arrivals have a sleeper each (Hippie). Chemistry two: Xenobiology and the Testing Lab have a ChemMaster each.
/// A morgue three: the Brig, Robotics, the Chapel Office and the Detective's have a tray each (both maps).
GLOBAL_LIST_INIT(atlas_role_needs, list("hydroponics" = 3, "kitchen" = 2, "bar" = 2, "medbay" = 2, "chemistry" = 2, "morgue" = 3))

/// type -> role, built from atlas_role_rules(). A subtype that's another room's is left to that room: the Condimaster is a ChemMaster.
GLOBAL_LIST_INIT(atlas_role_of_type, atlas_role_type_cache())

/proc/atlas_role_type_cache()
	. = list()
	var/list/rules = atlas_role_rules()
	for(var/role in rules)
		for(var/type in atlas_typesof_all(rules[role]))
			if(!.[type])
				.[type] = role
	// the kitchen's ChemMaster, the bar's dispenser: their own rooms, not Chemistry
	for(var/type in typesof(/obj/machinery/chem_master/condimaster))
		.[type] = "kitchen"
	for(var/type in typesof(/obj/machinery/chem_dispenser/drinks))
		.[type] = "bar"
	// Xenobiology's slime processor, and a department's own protolathe (Engineering's, Cargo's...), say nothing about the room
	for(var/type in typesof(/obj/machinery/processor/slime) + typesof(/obj/machinery/rnd/production/protolathe/department))
		. -= type

/proc/atlas_typesof_all(list/types)
	. = list()
	for(var/T in types)
		. |= typesof(T)

/// area -> list(role -> how many fixtures), and when it was built
GLOBAL_LIST_EMPTY(atlas_area_roles)
GLOBAL_VAR_INIT(atlas_rooms_built_at, -ATLAS_ROOMS_FRESH)

/// Every room's roles from its fixtures, then the map's room_role hints.
/proc/atlas_rooms_build()
	GLOB.atlas_rooms_built_at = world.time
	var/list/counts = list()
	var/list/roles = GLOB.atlas_role_of_type
	for(var/obj/machinery/M as anything in GLOB.machines)
		var/role = roles[M.type]
		if(role && isturf(M.loc))
			atlas_count_role(counts, M.loc.loc, role)
	for(var/path in list(/obj/structure/table/optable, /obj/structure/bodycontainer/morgue))
		for(var/obj/O as anything in bot_instances_of(path))
			if(!QDELETED(O) && isturf(O.loc))
				atlas_count_role(counts, O.loc.loc, roles[O.type])
	var/list/out = list()
	for(var/area/A as anything in counts)
		var/list/had = counts[A]
		for(var/role in had)
			if(had[role] >= (GLOB.atlas_role_needs[role] || 1))
				LAZYSET(out[A], role, had[role])
	for(var/turf/T as anything in GLOB.atlas_hint_role)
		var/area/A = T.loc
		if(A)
			if(!out[A])
				out[A] = list()
			out[A][GLOB.atlas_hint_role[T]] = 99
	GLOB.atlas_area_roles = out

/proc/atlas_count_role(list/counts, area/A, role)
	if(!A || !role)
		return
	var/list/had = counts[A]
	if(!had)
		had = list()
		counts[A] = had
	had[role]++

/proc/atlas_rooms_fresh()
	if(world.time > GLOB.atlas_rooms_built_at + ATLAS_ROOMS_FRESH)
		atlas_rooms_build()

/// What room A is for: role -> how many of its fixtures are there (99: a map hint says so). Empty for a room that's for nothing in particular.
/proc/atlas_room_roles(area/A)
	atlas_rooms_fresh()
	return GLOB.atlas_area_roles[A] || list()

/// Whether room A is for `role` ("kitchen", "bar", "hydroponics", ...)
/proc/atlas_room_is(area/A, role)
	if(!A)
		return FALSE
	atlas_rooms_fresh()
	var/list/had = GLOB.atlas_area_roles[A]
	return had && had[role]

/// The rooms for `role`, on level z if given, the best fitted first (the most of its fixtures).
/proc/atlas_rooms_for(role, z)
	atlas_rooms_fresh()
	var/list/found = list()
	for(var/area/A as anything in GLOB.atlas_area_roles)
		var/n = GLOB.atlas_area_roles[A][role]
		if(!n)
			continue
		if(z)
			var/turf/T = locate(/turf) in A //an area is on one level, on the maps the bots work
			if(T?.z != z)
				continue
		found[A] = n
	. = list()
	while(length(found))
		var/area/best
		for(var/area/A as anything in found)
			if(!best || found[A] > found[best])
				best = A
		. += best
		found -= best

#undef ATLAS_ROOMS_FRESH

/// level -> area type -> whether the level has a room of that type
GLOBAL_LIST_EMPTY(atlas_level_area_types)

/// Whether level z has any room of `area_type` (kept: the map's rooms don't change).
/proc/atlas_level_has_area_type(area_type, z)
	var/list/level = GLOB.atlas_level_area_types["[z]"]
	if(!level)
		level = list()
		GLOB.atlas_level_area_types["[z]"] = level
	if(!isnull(level[area_type]))
		return level[area_type]
	. = FALSE
	for(var/area/A as anything in GLOB.sortedAreas)
		if(istype(A, area_type))
			var/turf/T = locate(/turf) in A
			if(T?.z == z)
				. = TRUE
				break
	level[area_type] = .

/// Whether A is the room a job means by `area_type`, on level z: that type, as the map names it; or, on a level with no room of that type
/// (a map that calls its kitchen something else), a room the fixtures say is for `role`. Every map here has the usual types: this is for
/// the ones that don't.
/proc/atlas_area_is(area/A, role, area_type, z)
	if(!A)
		return FALSE
	if(istype(A, area_type))
		return TRUE
	return !atlas_level_has_area_type(area_type, z) && atlas_room_is(A, role)
