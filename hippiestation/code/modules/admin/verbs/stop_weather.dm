/// Ends weather that's coming or running (Lavaland's ash storms, an admin's Run Weather): it winds down as it would by itself,
/// with its end message and sound, then clears. The next storms still come on their own schedule.
/client/proc/stop_weather()
	set category = "Fun"
	set name = "Stop Weather"
	set desc = "Winds down weather that's coming or running."

	if(!holder)
		return

	var/list/choices = stoppable_weather()
	if(!length(choices))
		to_chat(usr, "<span class='notice'>No weather is coming or running.</span>")
		return
	if(length(choices) > 1)
		choices = list("All of it" = null) + choices
	var/picked = tgui_input_list(usr, "Which weather?", "Stop Weather", choices)
	if(!picked)
		return

	var/list/names = stop_weathers(choices[picked] ? list(choices[picked]) : stoppable_weather())
	if(!length(names))
		return
	message_admins("[key_name_admin(usr)] stopped weather: [english_list(names)].")
	log_admin("[key_name(usr)] stopped weather: [english_list(names)].")
	SSblackbox.record_feedback("tally", "admin_verb", 1, "Stop Weather")

/// The weather that's coming or running, by a name for a list: "ash storm (running) on z 5 #1" = the weather
/proc/stoppable_weather()
	. = list()
	for(var/datum/weather/W as anything in SSweather.processing)
		if(W.stage >= WIND_DOWN_STAGE)
			continue
		.["[W.name] ([W.stage == STARTUP_STAGE ? "coming" : "running"]) on z [english_list(W.impacted_z_levels)] #[length(.) + 1]"] = W

/// Winds down `weathers` (weather datums, or a list from stoppable_weather()), skipping any that ended meanwhile; returns what it
/// stopped, by name and z-level
/proc/stop_weathers(list/weathers)
	. = list()
	for(var/key in weathers)
		var/datum/weather/W = istype(key, /datum/weather) ? key : weathers[key]
		if(QDELETED(W) || W.stage >= WIND_DOWN_STAGE)
			continue
		W.wind_down()
		. += "[W.name] on z [english_list(W.impacted_z_levels)]"
