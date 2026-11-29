// The station heat pump plant, looked at on the real map (HARNESS=heat_pump_check.dm tools/power_check/run.sh <label>). Not part of the
// game. Stage 1 of the user's design (hb3_night/HEAT_PUMP_DESIGN_2026-11-29.md; the map plan is tools/mapforge/plan/heat_pump_plant.py):
// the heat pump in the turbine room, with the plate heat exchangers on distro and waste under its floor and the loops charged from
// the map (no canisters); the chilled loop's coil under the telecomms server room's floor; the condenser loop's thermostatic
// valve and space radiator outside. Checks every network is joined and charged at round start, that what should be under the floor is
// hidden, then watches the temperatures and forces the loops warm to see each part work.

/datum/controller/master
	sleep_offline_after_initializations = FALSE

/proc/hp_log(text)
	text2file(text, "data/update_check.txt")

/proc/hp_check(ok, text)
	hp_log("[ok ? "PASS" : "FAIL"] [text]")
	return ok

/world/New()
	. = ..()
	spawn(0)
		heat_pump_check_run()

/// A network's gas, as one line
/proc/hp_air(datum/pipeline/P)
	if(!P || !P.air)
		return "no network"
	var/datum/gas_mixture/G = P.air
	return "[round(G.return_pressure())] kPa, [round(G.temperature, 0.1)] K, [round(G.total_moles())] mol in [length(P.members)] pipes and [length(P.other_atmosmch)] machines"

/// The power behind a machine: its area's APC (cell, equipment channel) and the grid the APC draws from
/proc/hp_power(obj/machinery/M)
	var/area/A = get_area(M)
	var/obj/machinery/power/apc/apc = A?.get_apc()
	if(!apc)
		return "no APC"
	var/datum/powernet/PN = apc.terminal?.powernet
	return "APC cell [apc.cell ? round(apc.cell.percent()) : "none"]%, equipment [apc.equipment], [M.is_operational() ? "running" : "NOT operational"]; grid [PN ? "[DisplayPower(PN.avail)] available, [DisplayPower(PN.load)] drawn" : "none"]; SSair fired [SSair.times_fired]"

/// How many of the chilled loop's heat exchange pipes in the telecomms server room are idle (idle_machines.dm)
/proc/hp_coil_idle(datum/pipeline/chilled)
	var/idle = 0
	var/total = 0
	for(var/obj/machinery/atmospherics/pipe/heat_exchanging/H in GLOB.areas_by_type[/area/tcommsat/server])
		if(H.parent == chilled)
			total++
			if(H.atmos_idle_since)
				idle++
	return "[idle] of [total] coil pipes idle"

/proc/hp_room_temperature(area_type)
	var/area/A = GLOB.areas_by_type[area_type]
	var/total = 0
	var/n = 0
	for(var/turf/open/T in A)
		total += T.air.temperature
		n++
	return n ? total / n : 0

/// Sets every gas mixture on a network to one temperature: its pipes' air, each machine's air on it, and a canister on a connector
/// on it, each marked for the pipe engine (pipe_engine.dm), which would otherwise mix the old air back in
/proc/hp_set_network_temperature(datum/pipeline/P, temperature)
	P.air.temperature = temperature
	PIPE_AIR_TOUCH(P.air)
	for(var/obj/machinery/atmospherics/components/M in P.other_atmosmch)
		for(var/i in 1 to M.device_type)
			if(M.parents[i] == P && M.airs[i])
				var/datum/gas_mixture/G = M.airs[i]
				G.temperature = temperature
				PIPE_AIR_TOUCH(G)
		var/obj/machinery/atmospherics/components/unary/portables_connector/C = M
		if(istype(C) && C.connected_device?.air_contents)
			C.connected_device.air_contents.temperature = temperature
			PIPE_AIR_TOUCH(C.connected_device.air_contents)

/proc/heat_pump_check_run()
	UNTIL(SSticker.initialized)
	GLOB.master_mode = "extended"
	CONFIG_SET(flag/allow_random_events, FALSE)
	SSticker.start_immediately = TRUE
	var/deadline = world.time + 5 MINUTES
	while(SSticker.current_state < GAME_STATE_PLAYING && world.time < deadline)
		sleep(1 SECONDS)
	sleep(20 SECONDS)
	hp_log("round state [SSticker.current_state], map [SSmapping.config?.map_name]")

	var/obj/machinery/atmospherics/components/binary/heat_pump/pump = locate() in world
	if(!hp_check(pump, "the heat pump is on the map[pump ? " at [AREACOORD(pump)]" : ""]"))
		hp_log("done")
		return
	var/datum/pipeline/chilled = pump.parents[1]
	var/datum/pipeline/condenser = pump.parents[2]
	hp_check(pump.nodes[1] && pump.nodes[2], "the heat pump is joined on both sides")
	hp_check(chilled && condenser && chilled != condenser, "its two sides are two networks")
	// Pipes draw their layer's offset into their icon states; a machine is moved by pixels to match (PIPING_LAYER_SHIFT), across its axis
	var/shift = (pump.piping_layer - PIPING_LAYER_DEFAULT) * PIPING_LAYER_P_Y
	var/drawn_ok = (pump.dir & (EAST|WEST)) ? (pump.pixel_y == shift && pump.pixel_x == 0) : (pump.pixel_x == shift && pump.pixel_y == 0)
	hp_check(drawn_ok, "it's drawn on its pipes' layer (offset [pump.pixel_x],[pump.pixel_y] for layer [pump.piping_layer])")
	hp_check(pump.icon_state == "volpump_on", "it looks like it's running, switched on and powered ([pump.icon_state])")
	var/list/window = pump.ui_data()
	hp_check(window["on"] && !isnull(window["cold"]) && !isnull(window["hot"]) && window["setpoint"] == pump.cold_setpoint && window["max_power_cap"] > 0, "its tgui window's data is complete (chilled [round(window["cold"], 0.1)] K, condenser [round(window["hot"], 0.1)] K, setpoint [window["setpoint"]] K)")
	hp_check(!CONFIG_GET(flag/eye_adaptation), "eye adaptation is off (EYE_ADAPTATION isn't in the config)")
	var/turf/pump_turf = get_turf(pump)
	hp_check(istype(pump_turf, /turf/open/floor/plating) && length(pump_turf.GetComponents(/datum/component/decal)), "it stands on plating in a box of hazard stripes ([pump_turf.type])")
	hp_log("    chilled loop: [hp_air(chilled)]")
	hp_log("    condenser loop: [hp_air(condenser)]")

	// The charges
	// The charge: the loops come filled from the map (pipe charge helpers), with no canister of freon anywhere
	var/freon_canisters = 0
	for(var/obj/machinery/portable_atmospherics/canister/C in world)
		if(C.air_contents?.moles[/datum/gas/freon] > 0)
			freon_canisters++
	hp_check(!freon_canisters, "no canister of freon on the station ([freon_canisters])")
	var/helpers_left = 0
	for(var/obj/effect/mapping_helpers/pipe_charge/H in world)
		helpers_left++
	hp_check(!helpers_left, "the pipe charge helpers have all charged their loops and gone ([helpers_left] left)")
	hp_check(chilled?.air && chilled.air.moles[/datum/gas/freon] > 100, "the chilled loop is charged with freon")
	hp_check(condenser?.air && condenser.air.moles[/datum/gas/freon] > 100, "the condenser loop is charged with freon")

	// The heat exchanger pairs: each half on the network it should be, partnered with the other
	var/datum/pipeline/distro
	var/datum/pipeline/waste
	for(var/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor/X in world)
		var/datum/pipeline/P = X.parents[1]
		var/datum/pipeline/Q = X.partner?.parents[1]
		var/which = P == chilled ? "chilled loop" : (P == condenser ? "condenser loop" : "other")
		hp_log("    plate exchanger at [COORD(X)] layer [X.piping_layer]: on the [which] ([length(P?.members)] pipes), partner at [X.partner ? COORD(X.partner) : "none"], [X.invisibility == INVISIBILITY_MAXIMUM ? "hidden under the floor" : "in sight"]")
		hp_check(X.invisibility == INVISIBILITY_MAXIMUM, "the plate exchanger at [COORD(X)] is hidden under the floor")
		if(P == condenser)
			distro = Q
		else if(P == chilled)
			waste = Q
	hp_check(distro && length(distro.members) > 500, "distro's exchanger is on distro ([length(distro?.members)] pipes) and partnered with the condenser loop's")
	hp_check(waste && length(waste.members) > 500, "waste's exchanger is on waste ([length(waste?.members)] pipes) and partnered with the chilled loop's")

	// The coil round the telecomms server room
	var/coil = 0
	var/coil_seen = 0
	for(var/obj/machinery/atmospherics/pipe/heat_exchanging/H in GLOB.areas_by_type[/area/tcommsat/server])
		if(H.parent == chilled)
			coil++
			if(H.invisibility != INVISIBILITY_MAXIMUM)
				coil_seen++
	hp_check(coil >= 15, "[coil] heat exchange pipes of the chilled loop in the telecomms server room")
	hp_check(!coil_seen, "the coil is hidden under the server room's floor ([coil_seen] in sight)")

	// The plant room: maintenance, not a common room, and airtight
	var/area/plant_area = get_area(pump)
	hp_check(istype(plant_area, /area/maintenance/disposal/incinerator), "the heat pump is in the turbine room ([plant_area])")
	var/turf/open/plant_turf = get_turf(pump)
	hp_check(plant_turf?.air && plant_turf.air.return_pressure() > 80, "the plant room holds its air ([round(plant_turf?.air?.return_pressure())] kPa)")

	// The thermostatic valve and the radiator
	var/obj/machinery/atmospherics/components/binary/thermostatic_valve/valve = locate() in world
	var/datum/pipeline/radiator
	if(hp_check(valve, "the thermostatic valve is on the map[valve ? " at [COORD(valve)], [valve.setpoint] K, [valve.open ? "mixing" : "shut"]" : ""]"))
		radiator = valve.parents[2]
		hp_check(valve.parents[1] == condenser, "its input is the condenser loop")
		hp_check(!valve.open, "it's shut at round start (the condenser loop is under 300 K)")
		var/space_he = 0
		for(var/obj/machinery/atmospherics/pipe/heat_exchanging/H in radiator?.members)
			if(isspaceturf(H.loc))
				space_he++
		hp_check(radiator && radiator != condenser && space_he >= 6, "its other side is the radiator ([space_he] heat exchange pipes in space)")
		var/open_ends = 0
		for(var/obj/machinery/atmospherics/pipe/P in radiator?.members)
			for(var/i in 1 to P.device_type)
				if(!P.nodes[i])
					open_ends++
		hp_check(!open_ends, "the radiator is a closed ring ([open_ends] open pipe ends)")
		hp_check(radiator?.air?.moles[/datum/gas/freon] > 10, "the radiator is charged with freon ([round(radiator?.air?.return_pressure())] kPa)")

	// A few minutes of it running. The networks are looked up afresh each time: one that's rebuilt is a new datum.
	var/list/hx_pairs = list()
	for(var/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor/X in world)
		if(X.piping_layer == 3)
			hx_pairs += X
	hp_log("watching (game time; the telecomms server room starts at 80 K, the chilled loop at 80 K, distro at 293 K; the heat pump holds [pump.cold_setpoint] K):")
	var/datum/pipeline/first_chilled = chilled
	var/chilled_start = chilled?.air?.temperature
	for(var/i in 0 to 8)
		chilled = pump.parents[1]
		condenser = pump.parents[2]
		hp_log("  +[i * 30] s: chilled [round(chilled?.air?.temperature, 0.1)] K[chilled != first_chilled ? " (a new network)" : ""], condenser [round(condenser?.air?.temperature, 0.1)] K, radiator [round(radiator?.air?.temperature, 0.1)] K, distro [round(distro?.air?.temperature, 0.1)] K, waste [round(waste?.air?.temperature, 0.1)] K, telecomms room [round(hp_room_temperature(/area/tcommsat/server), 0.1)] K; pump [pump.on ? "on" : "off"] [pump.is_operational() ? "" : "(no power) "]moving [DisplayPower(pump.last_heat_moved)] on [DisplayPower(pump.last_power)], COP [round(pump.last_cop, 0.01)]")
		hp_log("      the pump's own air [round(pump.airs[1].temperature, 0.1)] / [round(pump.airs[2].temperature, 0.1)] K, awake [(pump in SSair.atmos_awake) ? "yes" : "no"]")
		for(var/obj/machinery/atmospherics/components/unary/heat_exchanger/X in hx_pairs)
			hp_log("      exchanger at [COORD(X)]: [round(X.airs[1].temperature, 0.1)] K ([round(X.airs[1].total_moles(), 0.1)] mol), partner [round(X.partner?.airs[1].temperature, 0.1)] K ([round(X.partner?.airs[1].total_moles(), 0.1)] mol); awake [(X in SSair.atmos_awake) ? "yes" : "no"], partner awake [(X.partner in SSair.atmos_awake) ? "yes" : "no"], last ran on [X.update_cycle] of [SSair.times_fired]")
		if(i < 8)
			sleep(30 SECONDS)
	hp_check(pump.is_operational(), "the heat pump has power")
	hp_check(chilled?.air?.temperature <= pump.cold_setpoint + 20, "the chilled loop is held near its [pump.cold_setpoint] K setpoint ([round(chilled?.air?.temperature, 0.1)] K, from [round(chilled_start, 0.1)] K)")
	hp_check(hp_room_temperature(/area/tcommsat/server) < 120, "the telecomms server room is held cold, under 120 K ([round(hp_room_temperature(/area/tcommsat/server), 0.1)] K)")
	var/distro_t = distro?.air?.temperature
	hp_check(distro_t > T20C - 15 && distro_t < T20C + 15, "distro stays near room temperature ([round(distro_t, 0.1)] K)")

	// Forced: the telecomms server room warmed to 140 K, as a long round would leave it without cooling. Its coil, on the chilled
	// loop 60 K colder, takes the heat (heat exchange pipes work past a 20 K difference), and the heat pump takes it from the loop.
	var/room_before = hp_room_temperature(/area/tcommsat/server)
	var/chilled_before_room = chilled?.air?.temperature
	for(var/turf/open/T in GLOB.areas_by_type[/area/tcommsat/server])
		T.air.temperature = 140
		T.air_update_turf()
	hp_log("forced: the telecomms server room set to 140 K (from [round(room_before, 0.1)] K)")
	var/room_moved = 0
	for(var/i in 1 to 8)
		sleep(15 SECONDS)
		chilled = pump.parents[1]
		condenser = pump.parents[2]
		room_moved = max(room_moved, pump.last_heat_moved)
		hp_log("  +[i * 15] s: telecomms room [round(hp_room_temperature(/area/tcommsat/server), 0.1)] K, chilled [round(chilled?.air?.temperature, 0.1)] K, condenser [round(condenser?.air?.temperature, 0.1)] K; moving [DisplayPower(pump.last_heat_moved)] on [DisplayPower(pump.last_power)], COP [round(pump.last_cop, 0.01)]")
		hp_log("      [hp_power(pump)]; [hp_coil_idle(chilled)]")
	hp_check(hp_room_temperature(/area/tcommsat/server) < 138, "the coil cooled the warmed server room ([round(hp_room_temperature(/area/tcommsat/server), 0.1)] K two minutes after 140 K)")
	hp_check(chilled?.air?.temperature > chilled_before_room, "the room's heat went into the chilled loop ([round(chilled_before_room, 0.1)] K to [round(chilled?.air?.temperature, 0.1)] K; the heat pump moved up to [DisplayPower(room_moved)], running once the loop is past [pump.cold_setpoint] K)")

	// Forced: the chilled loop warmed to 250 K, as a long round's servers and waste would leave it. The heat pump pulls it back
	// toward its setpoint on power, and what it takes out warms the condenser loop; past the thermostatic valve's 300 K, the valve
	// opens the loop into the radiator.
	if(chilled?.air && condenser?.air)
		hp_set_network_temperature(chilled, 250)
		hp_log("forced: the chilled loop set to 250 K")
		var/valve_opened = 0
		var/max_power = 0
		for(var/i in 1 to 6)
			sleep(15 SECONDS)
			chilled = pump.parents[1]
			condenser = pump.parents[2]
			max_power = max(max_power, pump.last_power)
			valve_opened += valve?.open ? 1 : 0
			hp_log("      [hp_power(pump)]; [hp_coil_idle(chilled)]; telecomms room [round(hp_room_temperature(/area/tcommsat/server), 0.1)] K")
			hp_log("  +[i * 15] s: valve [valve?.open ? "mixing" : "shut"], chilled [round(chilled?.air?.temperature, 0.1)] K, condenser [round(condenser?.air?.temperature, 0.1)] K, radiator [round(radiator?.air?.temperature, 0.1)] K ([round(radiator?.air?.total_moles())] mol), distro [round(distro?.air?.temperature, 0.1)] K; moving [DisplayPower(pump.last_heat_moved)] on [DisplayPower(pump.last_power)], COP [round(pump.last_cop, 0.01)]")
		hp_check(max_power > 0, "the heat pump drew power to cool the warmed loop (up to [DisplayPower(max_power)])")
		hp_check(chilled?.air?.temperature < 245, "the chilled loop came down from 250 K ([round(chilled?.air?.temperature, 0.1)] K)")
		// The condenser past the valve's setpoint: it mixes with the radiator until the loop is back under 300 K
		hp_set_network_temperature(condenser, 360)
		hp_log("forced: the condenser loop set to 360 K")
		// The valve mixes only until the loop is back at 300 K, which can be a few seconds: look at it every half second
		var/mixing_seen = 0
		for(var/k in 1 to 20)
			sleep(5)
			mixing_seen += valve?.open ? 1 : 0
		hp_log("  the valve was mixing in [mixing_seen] of 20 looks over the first 10 s")
		valve_opened += mixing_seen
		for(var/i in 1 to 4)
			sleep(15 SECONDS)
			condenser = pump.parents[2]
			valve_opened += valve?.open ? 1 : 0
			hp_log("  +[i * 15] s: valve [valve?.open ? "mixing" : "shut"], condenser [round(condenser?.air?.temperature, 0.1)] K, radiator [round(radiator?.air?.temperature, 0.1)] K ([round(radiator?.air?.total_moles())] mol), distro [round(distro?.air?.temperature, 0.1)] K")
		hp_check(valve_opened > 0, "the valve mixed the hot condenser loop with the radiator (seen mixing [valve_opened] times)")
		hp_check(condenser?.air?.temperature < 310, "the radiator brought the condenser loop back down ([round(condenser?.air?.temperature, 0.1)] K from 360 K)")
		hp_check(condenser?.air?.temperature > 280, "without overshooting far below the valve's 300 K ([round(condenser?.air?.temperature, 0.1)] K)")
		hp_check(distro?.air?.temperature > T20C - 3, "distro wasn't chilled by a cold condenser loop ([round(distro?.air?.temperature, 0.1)] K)")
	hp_log("done")
