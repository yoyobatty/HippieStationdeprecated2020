// The station heat pump, and the thermostatic diverter it works with (the user's design, 2026-11-29: hb3_night/HEAT_PUMP_DESIGN_2026-11-29.md).
//
// A thermomachine is a room's air conditioner, not a plant: it heats or cools a pipe from nothing, a small room's worth. The station
// heat pump is the plant. It's the thermoelectric generator run backwards: a core between two circulators, wired to the grid. Gas
// flowing through its cold circulator (the chilled loop) is cooled toward a setpoint, and the heat taken out, with the power spent to
// move it, goes into the gas flowing through its hot circulator (the condenser loop, which warms distro). Energy is conserved: what
// the hot side gains is what the cold side lost plus the power drawn. How much power a joule of cooling costs is half of what Carnot
// allows for the two sides' temperatures, so pulling heat out of something cold into something hot costs more, as it does in a real
// chiller.
//
// The thermostatic diverter sends the gas at its inlet one way when it's at or above its setpoint and the other way when it's below:
// a loop goes through its space radiator only when it's too hot, and the condenser loop through distro's heat exchanger only while
// distro wants the heat.

/// What share of the Carnot limit a real heat pump manages
#define HEAT_PUMP_CARNOT_FRACTION 0.5
/// Bounds on the cooling COP, so a near-zero lift or a huge one doesn't give silly numbers
#define HEAT_PUMP_COP_MIN 0.05
#define HEAT_PUMP_COP_MAX 10
/// The hottest it'll make its hot side
#define HEAT_PUMP_HOT_CAP 2000

/obj/machinery/power/generator/heat_pump
	name = "station heat pump"
	desc = "The station's heat pump: it moves heat out of the chilled loop on one side into the condenser loop on the other, on power from the grid."
	color = "#9cc8ff"
	/// Running, by its switch
	var/on = TRUE
	/// The cold side's gas is cooled no further than this, in K
	var/cold_setpoint = 150
	/// The most power it draws, in W
	var/max_power = 100000
	/// Joules of work it may still spend before the next power tick (process())
	var/energy_budget = 0
	/// Joules of work spent since the last power tick, to be put on the grid's load
	var/spent_since_power = 0
	/// Heat moved out of the cold side since the last power tick, in J
	var/moved_since_power = 0
	/// What the window shows: the last power tick's average power drawn and heat moved (W), and the last COP and temperatures
	var/last_power = 0
	var/last_heat_moved = 0
	var/last_cop = 0
	var/last_cold_in = 0
	var/last_cold_out = 0
	var/last_hot_in = 0
	var/last_hot_out = 0

/obj/machinery/power/generator/heat_pump/update_icon()
	cut_overlays()
	if(stat & (NOPOWER|BROKEN))
		return
	var/L = clamp(round(last_power / max(1, max_power) * 11), 0, 11)
	if(L)
		add_overlay(image('icons/obj/power.dmi', "teg-op[L]"))
	if(hot_circ && cold_circ)
		add_overlay("teg-oc[lastcirc]")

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

/obj/machinery/power/generator/heat_pump/process_atmos()
	if(!cold_circ || !hot_circ)
		return
	var/datum/gas_mixture/cold_air = cold_circ.return_transfer_air()
	var/datum/gas_mixture/hot_air = hot_circ.return_transfer_air()
	if(cold_air && hot_air)
		last_cold_in = cold_air.temperature
		last_hot_in = hot_air.temperature
		if(on && powernet && !(stat & BROKEN))
			var/list/step = heat_pump_step(cold_air, hot_air, energy_budget, cold_setpoint)
			moved_since_power += step[1]
			spent_since_power += step[2]
			energy_budget = max(0, energy_budget - step[2])
			if(step[3])
				last_cop = step[3]
		last_cold_out = cold_air.temperature
		last_hot_out = hot_air.temperature
	if(hot_air)
		var/datum/gas_mixture/hot_circ_air1 = hot_circ.airs[1]
		hot_circ_air1.merge(hot_air)
	if(cold_air)
		var/datum/gas_mixture/cold_circ_air1 = cold_circ.airs[1]
		cold_circ_air1.merge(cold_air)
	var/circ = "[cold_circ.last_pressure_delta > 0 ? "1" : "0"][hot_circ.last_pressure_delta > 0 ? "1" : "0"]"
	if(circ != lastcirc)
		lastcirc = circ
		update_icon()
	updateDialog()

/// A power tick: the work it did goes on the grid's load, and the next tick's budget is what the grid can spare, up to its limit.
/obj/machinery/power/generator/heat_pump/process()
	var/seconds = SSmachines.wait / 10
	last_power = spent_since_power / seconds
	last_heat_moved = moved_since_power / seconds
	if(powernet && last_power > 0)
		add_load(last_power)
	spent_since_power = 0
	moved_since_power = 0
	energy_budget = (on && powernet) ? min(max_power, max(0, surplus())) * seconds : 0
	update_icon()

/obj/machinery/power/generator/heat_pump/get_menu(include_link = TRUE)
	var/t = ""
	if(!powernet)
		t += "<span class='bad'>Unable to connect to the power network!</span>"
	else if(cold_circ && hot_circ)
		t += "<div class='statusDisplay'>"
		t += "Status: [on ? "running" : "off"]<br>"
		t += "Heat moved: [DisplayPower(last_heat_moved)] | Power drawn: [DisplayPower(last_power)] | COP: [round(last_cop, 0.01)]<br><br>"
		t += "<B>Chilled side</B> (cold circulator): in [round(last_cold_in, 0.1)] K, out [round(last_cold_out, 0.1)] K, setpoint [cold_setpoint] K<br>"
		t += "<B>Condenser side</B> (hot circulator): in [round(last_hot_in, 0.1)] K, out [round(last_hot_out, 0.1)] K<br>"
		t += "</div>"
		t += "<A href='?src=[REF(src)];toggle=1'>[on ? "Turn off" : "Turn on"]</A> "
		t += "| Setpoint: <A href='?src=[REF(src)];setpoint=-10'>-10</A> <A href='?src=[REF(src)];setpoint=10'>+10</A> "
		t += "| Max power: <A href='?src=[REF(src)];power=-20000'>-20 kW</A> <A href='?src=[REF(src)];power=20000'>+20 kW</A> ([DisplayPower(max_power)])<br>"
	else
		t += "<span class='bad'>Unable to locate both circulators!</span>"
	if(include_link)
		t += "<div><A href='?src=[REF(src)];close=1'>Close</A></div>"
	return t

/obj/machinery/power/generator/heat_pump/Topic(href, href_list)
	if(!usr.canUseTopic(src, BE_CLOSE))
		return
	if(href_list["toggle"])
		on = !on
		investigate_log("was turned [on ? "on" : "off"] by [key_name(usr)]", INVESTIGATE_ATMOS)
	if(href_list["setpoint"])
		cold_setpoint = clamp(cold_setpoint + text2num(href_list["setpoint"]), TCMB, T20C)
	if(href_list["power"])
		max_power = clamp(max_power + text2num(href_list["power"]), 0, 500000)
	return ..()

// ---------------------------------------------------------------------------------------------
// The thermostatic diverter
// ---------------------------------------------------------------------------------------------

/// Gas at the inlet (airs[1]) goes to the hot outlet (airs[2]) at or above the setpoint, and the cold outlet (airs[3]) below it, up
/// to transfer_rate litres a tick, as a trinary filter moves gas.
/obj/machinery/atmospherics/components/trinary/thermostat
	name = "thermostatic diverter"
	desc = "Sends gas one way when it's at or above its set temperature, the other way when it's below."
	icon_state = "filter_off"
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

#undef HEAT_PUMP_CARNOT_FRACTION
#undef HEAT_PUMP_COP_MIN
#undef HEAT_PUMP_COP_MAX
#undef HEAT_PUMP_HOT_CAP
