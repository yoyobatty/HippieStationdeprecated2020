// What BYOND's own tables hold, through hippie_prof.dll (2026-12-02; BYOND 516.1689): "census" counts things by type in about a
// millisecond, "refs" names everything that holds a thing (profiler.dm's hippie_census() and hippie_refs()).

/// census {top?} how many datums, objs, mobs, lists, images, areas, clients there are, and the top types by count
/datum/testkit/proc/cmd_census(list/a)
	return hippie_census(text2num("[a["top"]]") || 100)

/// count {type} DM's own count of things of exactly that type (a loop over every datum and atom: seconds on a big map), to set
/// beside census's
/datum/testkit/proc/cmd_count(list/a)
	var/path = need(text2path("[a["type"]]"), "type [a["type"]]")
	. = 0
	if(ispath(path, /atom))
		for(var/atom/A in world)
			if(A.type == path)
				.++
	else
		for(var/datum/D)
			if(D.type == path)
				.++

/// refs {ref} everything that holds the thing: vars, list slots (with what holds the list), globals
/datum/testkit/proc/cmd_refs(list/a)
	var/datum/D = need(thing(a["ref"]), "thing [json_encode(a["ref"])]")
	return hippie_refs(D)

/datum/testkit/New()
	. = ..()
	GLOB.testkit_help["census"] = "{top?} how many datums, objs, mobs, lists, images, areas, clients there are, and the top types by count (BYOND's own tables)"
	GLOB.testkit_help["count"] = "{type} DM's own count of things of exactly that type, to set beside census's"
	GLOB.testkit_help["refs"] = "{ref} everything that holds the thing: vars, list slots and what holds the list, globals (BYOND's own tables)"
