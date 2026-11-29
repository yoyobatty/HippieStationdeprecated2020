// The station heat pump, and the thermostatic diverter it works with (the user's design, 2026-11-29: hb3_night/HEAT_PUMP_DESIGN_2026-11-29.md).
//
// A thermomachine is a room's air conditioner, not a plant: it heats or cools a pipe from nothing, a small room's worth. The station
// heat pump is the plant: an inline unit between two pipe networks, the chilled loop on its input side and the condenser loop on its
// output side, run off its room's power like any machine. It takes heat out of the chilled loop toward a setpoint and puts that heat,
// with the power spent to move it, into the condenser loop, which warms distro. Energy is conserved: what the hot side gains is what
// the cold side lost plus the power drawn. How much power a joule of cooling costs is half of what Carnot allows for the two sides'
// temperatures, so pulling heat out of something cold into something hot costs more, as it does in a real chiller.
//
// It moves no gas. A pipe network here is one mixture, evened out across all its pipes and machines (pipe_engine.dm), so a unit
// touching each loop works on the whole of it. (A thermoelectric generator's pair of circulators does the same for gas that has to
// flow; that layout, three tiles in a row with pipes off both ends, didn't fit where the plant goes on the Hippie map.)
//
// The thermostatic diverter sends the gas at its inlet one way when it's at or above its setpoint and the other way when it's below:
// the condenser loop goes through its space radiator only when it's too hot.

/// What share of the Carnot limit a real heat pump manages
#define HEAT_PUMP_CARNOT_FRACTION 0.5
/// Bounds on the cooling COP, so a near-zero lift or a huge one doesn't give silly numbers
#define HEAT_PUMP_COP_MIN 0.05
#define HEAT_PUMP_COP_MAX 10
/// The hottest it'll make its hot side
#define HEAT_PUMP_HOT_CAP 2000
/// The most a side's own gas changes temperature in one atmos tick: its network evens the change out between ticks, so this caps how
/// hard the unit leans on a loop at once, not how much heat it moves over a minute
#define HEAT_PUMP_MAX_STEP 20
/// The most its power limit can be set to, in W
#define HEAT_PUMP_POWER_CAP 200000

/obj/machinery/atmospherics/components/binary/heat_pump
	name = "station heat pump"
	desc = "The station's heat pump: it moves heat out of the chilled loop on its input side into the condenser loop on its output side."
	icon_state = "volpump_on_map-2"
	shift_underlay_only = FALSE // the whole unit sits on its piping layer with its pipes, not just the pipe stubs
	color = "#9cc8ff"
	can_unwrench = TRUE
	construction_type = /obj/item/pipe/directional
	pipe_state = "volumepump"
	use_power = IDLE_POWER_USE
	idle_power_usage = 50
	on = TRUE
	/// The cold side's gas is cooled no further than this, in K. Telecomms servers get noisy above 200 K (signal_quality.dm), and the
	/// room's coil trades heat only past a 20 K difference, so a loop held at 150 K keeps the room under about 170 K. Colder costs far
	/// more power: at 80 K the COP is about 0.2, at 150 K about 0.5, against about 4 kW from the servers. The loop is charged at 80 K
	/// (its pipe charge helper), so the room starts cold and the heat pump runs once the servers have warmed the loop past this.
	var/cold_setpoint = 150
	/// The most power it draws, in W. The station's grid has about 250 kW at round start and most of it is in use.
	var/max_power = 30000
	/// Joules of work it may still spend before the next power tick (process())
	var/energy_budget = 0
	/// Joules of work spent and heat moved out of the cold side since the last power tick
	var/spent_since_power = 0
	var/moved_since_power = 0
	/// What its window shows: the last power tick's average power drawn and heat moved (W), and the last COP and temperatures
	var/last_power = 0
	var/last_heat_moved = 0
	var/last_cop = 0
	var/last_cold = 0
	var/last_hot = 0

/obj/machinery/atmospherics/components/binary/heat_pump/layer1
	piping_layer = 1
	icon_state = "volpump_on_map-1"

/obj/machinery/atmospherics/components/binary/heat_pump/layer3
	piping_layer = 3
	icon_state = "volpump_on_map-3"

/obj/machinery/atmospherics/components/binary/heat_pump/Initialize(mapload)
	. = ..()
	START_PROCESSING(SSmachines, src) //its power, a tick at a time (process())

/obj/machinery/atmospherics/components/binary/heat_pump/Destroy()
	STOP_PROCESSING(SSmachines, src)
	return ..()

/// Running, like any pump, whenever it's switched on and has power: idle at its setpoint is still running, as a fridge's is
/obj/machinery/atmospherics/components/binary/heat_pump/update_icon_nopipes()
	icon_state = on && is_operational() ? "volpump_on" : "volpump_off"

/// The heat pump's one step on two parcels of gas: up to `budget` joules of work spent to cool `cold_air` toward `setpoint`, the heat
/// and the work put into `hot_air`. Returns list(heat moved, work spent, COP), all in joules. A proc of its own so the gym can check
/// the sums on gas it made itself.
/proc/heat_pump_step(datum/gas_mixture/cold_air, datum/gas_mixture/hot_air, budget, setpoint)
	var/cold_capacity = cold_air.heat_capacity()
	var/hot_capacity = hot_air.heat_capacity()
	if(cold_capacity <= 0 || hot_capacity <= 0 || budget <= 0)
		return list(0, 0, 0)
	var/cold_temperature = cold_air.temperature
	var/hot_temperature = hot_air.temperature
	var/wanted = max(0, cold_temperature - setpoint) * cold_capacity
	if(wanted <= 0)
		return list(0, 0, 0)
	var/cop = clamp(HEAT_PUMP_CARNOT_FRACTION * cold_temperature / max(1, hot_temperature - cold_temperature), HEAT_PUMP_COP_MIN, HEAT_PUMP_COP_MAX)
	var/moved = min(wanted, budget * cop)
	var/work = moved / cop
	cold_air.temperature = max(TCMB, cold_temperature - moved / cold_capacity)
	hot_air.temperature = min(hot_temperature + (moved + work) / hot_capacity, HEAT_PUMP_HOT_CAP)
	return list(moved, work, cop)

/obj/machinery/atmospherics/components/binary/heat_pump/process_atmos()
	..()
	if(!on || !is_operational() || !nodes[1] || !nodes[2])
		return
	var/datum/gas_mixture/cold_air = airs[1]
	var/datum/gas_mixture/hot_air = airs[2]
	last_cold = cold_air.temperature
	last_hot = hot_air.temperature
	// No more than a step's worth on its own gas at once: a big change on the unit's few hundred litres would overshoot before its
	// network evened it out.
	var/step_budget = min(energy_budget, HEAT_PUMP_MAX_STEP * cold_air.heat_capacity())
	var/list/step = heat_pump_step(cold_air, hot_air, step_budget, max(cold_setpoint, last_cold - HEAT_PUMP_MAX_STEP))
	if(!step[2])
		return
	moved_since_power += step[1]
	spent_since_power += step[2]
	energy_budget = max(0, energy_budget - step[2])
	last_cop = step[3]
	update_parents()

/// A power tick: the work done since the last one is billed to the room's power, and the next tick's budget is set.
/obj/machinery/atmospherics/components/binary/heat_pump/process()
	var/seconds = SSmachines.wait / 10
	last_power = spent_since_power / seconds
	last_heat_moved = moved_since_power / seconds
	spent_since_power = 0
	moved_since_power = 0
	if(last_power > 0)
		use_power(last_power)
	energy_budget = (on && is_operational()) ? max_power * seconds : 0
	update_icon()

/obj/machinery/atmospherics/components/binary/heat_pump/examine(mob/user)
	. = ..()
	. += "<span class='notice'>Input (chilled loop): [round(last_cold, 0.1)] K, cooled no further than [cold_setpoint] K. Output (condenser loop): [round(last_hot, 0.1)] K.</span>"
	. += "<span class='notice'>Moving [DisplayPower(last_heat_moved)] of heat on [DisplayPower(last_power)] (COP [round(last_cop, 0.01)]), at most [DisplayPower(max_power)].</span>"

/obj/machinery/atmospherics/components/binary/heat_pump/ui_interact(mob/user, ui_key = "main", datum/tgui/ui = null, force_open = FALSE, 																		datum/tgui/master_ui = null, datum/ui_state/state = GLOB.default_state)
	ui = SStgui.try_update_ui(user, src, ui_key, ui, force_open)
	if(!ui)
		ui = new(user, src, ui_key, "heat_pump", name, 430, 440, master_ui, state)
		ui.open()

/obj/machinery/atmospherics/components/binary/heat_pump/ui_data()
	var/list/data = list()
	var/datum/gas_mixture/cold_air = airs[1]
	var/datum/gas_mixture/hot_air = airs[2]
	data["on"] = on
	data["powered"] = is_operational()
	data["running"] = last_power > 0
	data["cold"] = cold_air ? cold_air.temperature : 0
	data["cold_pressure"] = cold_air ? cold_air.return_pressure() : 0
	data["hot"] = hot_air ? hot_air.temperature : 0
	data["hot_pressure"] = hot_air ? hot_air.return_pressure() : 0
	data["setpoint"] = cold_setpoint
	data["setpoint_min"] = round(TCMB)
	data["setpoint_max"] = T20C
	data["heat_moved"] = last_heat_moved
	data["power"] = last_power
	data["max_power"] = max_power
	data["max_power_cap"] = HEAT_PUMP_POWER_CAP
	data["cop"] = last_cop
	return data

/obj/machinery/atmospherics/components/binary/heat_pump/ui_act(action, params)
	if(..())
		return
	switch(action)
		if("power")
			on = !on
			investigate_log("was turned [on ? "on" : "off"] by [key_name(usr)]", INVESTIGATE_ATMOS)
			. = TRUE
		if("setpoint")
			var/target = !isnull(params["target"]) ? text2num(params["target"]) : cold_setpoint + text2num(params["adjust"])
			if(!isnull(target))
				cold_setpoint = clamp(round(target), round(TCMB), T20C)
				investigate_log("had its setpoint set to [cold_setpoint] K by [key_name(usr)]", INVESTIGATE_ATMOS)
				. = TRUE
		if("max_power")
			var/target = !isnull(params["target"]) ? text2num(params["target"]) : max_power + text2num(params["adjust"])
			if(!isnull(target))
				max_power = clamp(round(target), 0, HEAT_PUMP_POWER_CAP)
				investigate_log("had its power limit set to [DisplayPower(max_power)] by [key_name(usr)]", INVESTIGATE_ATMOS)
				. = TRUE
	update_icon()

// ---------------------------------------------------------------------------------------------
// The thermostatic diverter
// ---------------------------------------------------------------------------------------------

/// Gas at the inlet (airs[1]) goes to the hot outlet (airs[2]) at or above the setpoint, and the cold outlet (airs[3]) below it, up
/// to transfer_rate litres a tick, as a trinary filter moves gas.
/obj/machinery/atmospherics/components/trinary/thermostat
	name = "thermostatic diverter"
	desc = "Sends gas one way when it's at or above its set temperature, the other way when it's below."
	icon_state = "filter_off"
	shift_underlay_only = FALSE
	can_unwrench = TRUE
	construction_type = /obj/item/pipe/trinary/flippable
	pipe_state = "filter"
	color = "#ffb070"
	on = TRUE
	/// The temperature it switches at, in K
	var/setpoint = 300
	/// Litres moved a tick
	var/transfer_rate = MAX_TRANSFER_RATE

/obj/machinery/atmospherics/components/trinary/thermostat/layer1
	piping_layer = 1
	icon_state = "filter_off_map-1"

/obj/machinery/atmospherics/components/trinary/thermostat/layer3
	piping_layer = 3
	icon_state = "filter_off_map-3"

/obj/machinery/atmospherics/components/trinary/thermostat/update_icon_nopipes()
	var/on_state = on && nodes[1] && nodes[2] && nodes[3] && is_operational()
	icon_state = "filter_[on_state ? "on" : "off"][flipped ? "_f" : ""]"

/obj/machinery/atmospherics/components/trinary/thermostat/process_atmos()
	..()
	if(!on || !(nodes[1] && nodes[2] && nodes[3]))
		return
	var/datum/gas_mixture/air1 = airs[1]
	if(!air1 || air1.temperature <= 0 || !air1.total_moles())
		return
	var/datum/gas_mixture/out = air1.temperature >= setpoint ? airs[2] : airs[3]
	if(out.return_pressure() >= MAX_OUTPUT_PRESSURE)
		return
	var/datum/gas_mixture/removed = air1.remove_ratio(transfer_rate / air1.volume)
	if(!removed || !removed.total_moles())
		return
	out.merge(removed)
	update_parents()

/obj/machinery/atmospherics/components/trinary/thermostat/examine(mob/user)
	. = ..()
	. += "<span class='notice'>It's set to divert gas at [setpoint] K. Use a multitool on it to change that.</span>"

/obj/machinery/atmospherics/components/trinary/thermostat/multitool_act(mob/living/user, obj/item/I)
	var/new_setpoint = input(user, "Divert to the hot outlet at or above (K):", name, setpoint) as null|num
	if(isnull(new_setpoint) || !user.canUseTopic(src, BE_CLOSE))
		return TRUE
	setpoint = clamp(round(new_setpoint), TCMB, 5000)
	to_chat(user, "<span class='notice'>You set [src] to divert at [setpoint] K.</span>")
	investigate_log("was set to [setpoint] K by [key_name(user)]", INVESTIGATE_ATMOS)
	return TRUE

// ---------------------------------------------------------------------------------------------
// The loops' charge
// ---------------------------------------------------------------------------------------------

/// A closed loop's charge, mapped like any mapping helper: put one on a tile of the loop, set to the loop's piping layer. Once SSair has
/// built the pipe networks it fills the one there (its pipes and every machine's air on it) with its gas at its pressure and
/// temperature, and goes. The heat pump's loops come charged with freon this way, as a real air conditioner's lines do from the
/// factory: no canister on the station. Mapped pipes otherwise start empty.
/obj/effect/mapping_helpers/pipe_charge
	name = "pipe charge helper"
	icon_state = "field_dir"
	/// The gas it fills the network with
	var/gas_type = /datum/gas/freon
	/// The network's pressure once filled, in kPa
	var/pressure = 1000
	/// The gas's temperature, in K
	var/temperature = T20C
	/// The piping layer of the pipe on this tile it charges
	var/piping_layer = PIPING_LAYER_DEFAULT

/obj/effect/mapping_helpers/pipe_charge/Initialize(mapload)
	. = ..()
	if(!mapload)
		return INITIALIZE_HINT_QDEL
	addtimer(CALLBACK(src, PROC_REF(charge), 0), 1 SECONDS)
	return INITIALIZE_HINT_NORMAL

/obj/effect/mapping_helpers/pipe_charge/proc/charge(tries)
	if(QDELETED(src))
		return
	var/obj/machinery/atmospherics/pipe/pipe
	for(var/obj/machinery/atmospherics/pipe/P in loc)
		if(P.piping_layer == piping_layer)
			pipe = P
			break
	if(!pipe)
		log_mapping("[src] at [AREACOORD(src)] has no pipe on layer [piping_layer] to charge")
		qdel(src)
		return
	if(!pipe.parent)
		if(tries < 30)
			addtimer(CALLBACK(src, PROC_REF(charge), tries + 1), 2 SECONDS)
		else
			qdel(src)
		return
	var/datum/pipeline/net = pipe.parent
	var/volume = 0
	for(var/datum/gas_mixture/G as anything in net.return_air())
		volume += G.volume
	var/datum/gas_mixture/air = net.air
	ASSERT_GAS(gas_type, air)
	air.temperature = temperature
	air.moles[gas_type] += pressure * volume / (R_IDEAL_GAS_EQUATION * temperature)
	PIPE_AIR_TOUCH(air)
	net.reconcile_air()
	qdel(src)

// ---------------------------------------------------------------------------------------------
// The thermostatic valve
// ---------------------------------------------------------------------------------------------

/// A thermostatic mixing valve. While the gas at its input (node 1) is at or above its setpoint, it swaps a share of the gas on its two
/// sides each tick, so the condenser loop and its radiator mix a little at a time; under the setpoint it's shut and each side keeps what
/// it has. The first gas through fills an empty radiator, and a radiator behind it can dead-end: no return pump. A plain valve opening
/// the two networks into one at once doesn't work here: a radiator that has sat shut in space is at 20-90 K, and that cold all at once
/// took the loop to 223 K and chilled distro through its plates (tools/power_check/heat_pump_check.dm, 2026-11-29).
/obj/machinery/atmospherics/components/binary/thermostatic_valve
	name = "thermostatic valve"
	desc = "Mixes the gas on its two sides a little at a time while the gas at its input is at or above its set temperature."
	icon_state = "dvalve_map-2"
	can_unwrench = TRUE
	shift_underlay_only = FALSE
	construction_type = /obj/item/pipe/binary
	pipe_state = "dvalve"
	color = "#ffb070"
	/// Mixes while its input is at or above this, in K
	var/setpoint = 300
	/// The share of each side's gas swapped a tick while it's mixing
	var/mix_ratio = 0.1
	/// Mixing this tick
	var/open = FALSE

/obj/machinery/atmospherics/components/binary/thermostatic_valve/layer1
	piping_layer = 1
	icon_state = "dvalve_map-1"

/obj/machinery/atmospherics/components/binary/thermostatic_valve/layer3
	piping_layer = 3
	icon_state = "dvalve_map-3"

/obj/machinery/atmospherics/components/binary/thermostatic_valve/update_icon_nopipes()
	icon_state = "dvalve_[open ? "on" : "off"]"

/obj/machinery/atmospherics/components/binary/thermostatic_valve/process_atmos()
	..()
	var/datum/gas_mixture/input = airs[1]
	var/datum/gas_mixture/output = airs[2]
	var/now_open = nodes[1] && nodes[2] && input && output && input.total_moles() && input.temperature >= setpoint
	if(now_open != open)
		open = now_open
		update_icon_nopipes()
	if(!open)
		return
	var/datum/gas_mixture/from_input = input.remove_ratio(mix_ratio)
	var/datum/gas_mixture/from_output = output.remove_ratio(mix_ratio)
	if(from_output)
		input.merge(from_output)
	if(from_input)
		output.merge(from_input)
	update_parents()

/obj/machinery/atmospherics/components/binary/thermostatic_valve/examine(mob/user)
	. = ..()
	. += "<span class='notice'>It mixes its two sides while its input is at or above [setpoint] K, and it's [open ? "mixing" : "shut"]. Use a multitool on it to change the setting.</span>"

/obj/machinery/atmospherics/components/binary/thermostatic_valve/multitool_act(mob/living/user, obj/item/I)
	var/new_setpoint = input(user, "Mix at or above (K):", name, setpoint) as null|num
	if(isnull(new_setpoint) || !user.canUseTopic(src, BE_CLOSE))
		return TRUE
	setpoint = clamp(round(new_setpoint), TCMB, 5000)
	to_chat(user, "<span class='notice'>You set [src] to mix at [setpoint] K.</span>")
	investigate_log("was set to [setpoint] K by [key_name(user)]", INVESTIGATE_ATMOS)
	return TRUE

// ---------------------------------------------------------------------------------------------
// Under the floor
// ---------------------------------------------------------------------------------------------
// The heat pump's loops work out of sight, like a refrigerator's coils: the heat exchange pipes that cool a room and the plate heat
// exchangers that couple a loop to distro or waste go under the floor tiles. Under an intact floor (or a wall) they're hidden, as
// hidden pipes are, and a t-ray scanner shows them; pull the tile and they're there to fix. A heat exchange pipe trades heat with
// the air of the turf it's on whether it's seen or not.

/// A heat exchange pipe under the floor: cools (or warms) the room above it
/obj/machinery/atmospherics/pipe/heat_exchanging/simple/underfloor
	name = "underfloor heat exchange pipe"
	desc = "A heat exchange pipe laid under the floor tiles, trading heat with the room above it."
	level = 1

/obj/machinery/atmospherics/pipe/heat_exchanging/simple/underfloor/layer3
	piping_layer = 3

/obj/machinery/atmospherics/pipe/heat_exchanging/simple/underfloor/hide(i)
	if(isturf(loc))
		invisibility = i ? INVISIBILITY_MAXIMUM : 0
	update_icon()

/// Where an underfloor coil meets the loop's ordinary pipe
/obj/machinery/atmospherics/pipe/heat_exchanging/junction/underfloor
	level = 1

/obj/machinery/atmospherics/pipe/heat_exchanging/junction/underfloor/layer3
	piping_layer = 3

/obj/machinery/atmospherics/pipe/heat_exchanging/junction/underfloor/hide(i)
	if(isturf(loc))
		invisibility = i ? INVISIBILITY_MAXIMUM : 0
	update_icon()

/// One plate of a heat exchanger pair under the floor: the pair evens out its two networks' temperatures, as the visible ones do
/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor
	name = "plate heat exchanger"
	desc = "One half of a plate heat exchanger laid under the floor, evening out the temperatures of two pipe networks."
	level = 1

/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor/layer1
	piping_layer = 1
	icon_state = "he_map-1"

/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor/layer3
	piping_layer = 3
	icon_state = "he_map-3"

/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor/atmosinit()
	. = ..()
	if(isturf(loc))
		var/turf/T = loc
		hide(T.intact)

/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor/hide(intact)
	if(isturf(loc))
		invisibility = intact ? INVISIBILITY_MAXIMUM : 0
	return ..()

#undef HEAT_PUMP_CARNOT_FRACTION
#undef HEAT_PUMP_COP_MIN
#undef HEAT_PUMP_COP_MAX
#undef HEAT_PUMP_HOT_CAP
#undef HEAT_PUMP_MAX_STEP
#undef HEAT_PUMP_POWER_CAP
