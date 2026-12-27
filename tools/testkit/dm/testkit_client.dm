// Testkit real-client lane: a DreamSeeker on this machine connects (tools/testkit/client_lane.py), its view is put where a picture is
// wanted, and the script takes the window's picture. The client can come in as the user's own BYOND key, so nothing it does is saved.

/datum/preferences/save_preferences()
	if(GLOB.testkit)
		return TRUE // a test client may be the user's own key: their saved preferences stay as they are
	return ..()

/datum/preferences/save_character()
	if(GLOB.testkit)
		return TRUE
	return ..()

/datum/testkit
	/// The client that connected last
	var/client/viewer
	var/mob/dead/observer/viewer_eye

/client/New()
	. = ..()
	if(GLOB.testkit)
		GLOB.testkit.viewer = src
		GLOB.testkit.event("client.login", list("ckey" = ckey))

/datum/testkit/proc/cmd_client_view(list/a)
	var/client/C = viewer
	if(!C)
		CRASH("no client connected")
	var/turf/T = a["at"] ? need(where(a["at"]), "place [json_encode(a["at"])]") : null
	if(!T)
		T = get_turf(C.mob) || arena_middle("[next_arena]")
	if(QDELETED(viewer_eye) || C.mob != viewer_eye)
		viewer_eye = new(null) // observer/New() takes its argument as a body, not a place
		viewer_eye.name = "Testkit Camera"
		viewer_eye.ckey = C.ckey
	// follow=<thing>: the camera orbits it as a ghost does (observer ManualFollow()), so the view stays on it between pictures instead of
	// jumping there for each one (film_bot.py; the user, watching the first film, 2026-11-30: "the filming needs to use ghost orbit")
	var/atom/movable/followed = a["follow"] ? need(thing(a["follow"]), "thing [json_encode(a["follow"])]") : null
	if(istype(followed))
		if(viewer_eye.orbiting?.parent != followed)
			viewer_eye.ManualFollow(followed)
	else
		viewer_eye.forceMove(T)
	if(a["zoom"])
		C.change_view(a["zoom"])
	return list("at" = out(get_turf(viewer_eye)), "ckey" = C.ckey, "view" = C.view, "following" = followed ? out(followed) : null)

/// winset() on the client: "command=.quit" closes it, "mapwindow.map.zoom=2" and so on
/datum/testkit/proc/cmd_client_winset(list/a)
	if(!viewer)
		CRASH("no client connected")
	winset(viewer, a["control"], a["params"])
	return TRUE

/// winget() on the client: {control, params} -> the text DreamSeeker answers ("mapwindow.map", "size" -> "638x644")
/datum/testkit/proc/cmd_client_winget(list/a)
	if(!viewer)
		CRASH("no client connected")
	return winget(viewer, a["control"], a["params"])

/datum/testkit/proc/cmd_client_info(list/a)
	if(!viewer)
		return null
	// map_size: the map pane in pixels; map_drawn: the picture in it (smaller when letterboxed), for cropping a window grab
	return list("ckey" = viewer.ckey, "mob" = out(viewer.mob), "view" = viewer.view, "hwmode" = winget(viewer, null, "hwmode"),
		"map_size" = winget(viewer, "mapwindow.map", "size"), "map_drawn" = winget(viewer, "mapwindow.map", "view-size"))
