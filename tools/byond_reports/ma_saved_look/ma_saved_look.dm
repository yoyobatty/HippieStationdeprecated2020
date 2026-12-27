/obj/thing

/proc/make_look(state)
	var/mutable_appearance/MA = new()
	MA.icon_state = state
	return MA

/proc/add_look(obj/thing/O, state)
	var/mutable_appearance/MA = make_look(state)
	O.overlays += MA
	MA.alpha = 100 // without this line it's fine

/world/New()
	..()
	world.log << "BYOND [world.byond_version].[world.byond_build]"
	var/obj/thing/O = new
	var/wrong = 0
	var/example
	for(var/i in 1 to 5000)
		add_look(O, "a[i]")
		make_look("other[i]")
		var/mutable_appearance/shown = O.overlays[1]
		if(shown.icon_state != "a[i]")
			wrong++
			example = "wanted 'a[i]', got '[shown.icon_state]'"
		O.overlays.Cut()
	world.log << "wrong overlays: [wrong] of 5000"
	if(example)
		world.log << example
	del(src)
