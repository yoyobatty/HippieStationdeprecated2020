// Sleeping machines (hippie, 2026-11-30): a machine with nothing to do leaves SSmachines until something gives it something to do.
//
// SSmachines ran every machine on the station every 2 s, ~2,150 of them, and an audit (tools/machine_cost machine_cost_idle_audit())
// found ~95% of those runs changed nothing: computers (their process() only pays their idle power), empty cell chargers, recharge
// stations and sleepers, holopads with no call, evac displays with no shuttle on its way, rad collectors without a tank, field
// generators that are off, scrubbers. Each run cost the walk (~1.6 us), auto_use_power() (~1.7 us) and the process() call.
//
// A type that can sleep sets sleeps_when_idle and says when it has nothing to do (idle_for_sleep()). After its process() SSmachines
// asks, and an idle one goes to sleep: out of SSmachines.processing, its power ("standing" power, what auto_use_power() would have
// charged: its idle or active usage on its power channel) added to its area's total in SSmachines.standing, which SSmachines
// charges at the start of every run, area by area, through the area's own powered() and use_power(), as auto_use_power() did for
// each machine. So the station's power doesn't change: the same watts on the same channels, only when the channel is on.
//
// It wakes (back into processing, its standing power taken off) when:
// - anyone uses it: a hand, an item, the AI, a borg, its window (ui_act), Alt/Ctrl-click, a drag onto it
// - something goes into or comes out of it (a cell, a tank, an occupant), or it moves (its area may change)
// - its power or parts change (power_change(), RefreshParts()), it's EMPed, emagged or broken
// - its own type's event: a holocall dialling it or an AI's hologram on it, a shuttle timer starting, a field generator switched on,
//   a radio command to a scrubber or an evac display
// - and as a backstop, 30 s after it went to sleep (SLEEP_BACKSTOP_FIRES): it runs once and sleeps again if still idle. That
//   catches what wakes nothing above, like code setting use_power directly, at 1/15 of the cost of running it every time.
// -params "machines-sleep=off" keeps every machine awake (an A/B, or to rule this out).

/// Machine runs (2 s each) a machine sleeps before it runs once anyway
#define SLEEP_BACKSTOP_FIRES 15

/obj/machinery
	/// This type may sleep when idle_for_sleep() says it has nothing to do (above)
	var/sleeps_when_idle = FALSE
	/// Asleep: out of SSmachines.processing, its power charged through standing_area
	var/tmp/asleep = FALSE
	/// While asleep: the area, channel and watts it's down for in SSmachines.standing (none if it draws nothing)
	var/tmp/area/standing_area
	var/tmp/standing_chan
	var/tmp/standing_draw = 0
	/// While asleep: which backstop bucket it's in (SSmachines.sleep_buckets)
	var/tmp/sleep_bucket = 0

/datum/controller/subsystem/machines
	/// area = list(equipment, lighting, environment watts) of the sleeping machines in it, by AREA_USAGE_EQUIP/LIGHT/ENVIRON
	var/list/standing = list()
	/// SLEEP_BACKSTOP_FIRES lists of sleeping machines, by the run they went to sleep on
	var/list/sleep_buckets
	/// How many are asleep now
	var/sleeping_count = 0
	/// FALSE with -params machines-sleep=off
	var/sleep_on = TRUE

/datum/controller/subsystem/machines/Initialize(timeofday)
	sleep_on = world.params["machines-sleep"] != "off"
	sleep_buckets = list()
	for(var/i in 1 to SLEEP_BACKSTOP_FIRES)
		sleep_buckets += list(list())
	return ..()

/// The start of a run: the ones that have slept SLEEP_BACKSTOP_FIRES runs wake to run once, then the sleeping machines' power is
/// charged area by area, the way auto_use_power() charges each machine.
/datum/controller/subsystem/machines/proc/sleepers_run_start()
	// the due ones first, so this run charges them as awake machines and not through their area as well
	if(sleep_buckets)
		var/bucket_index = (times_fired % SLEEP_BACKSTOP_FIRES) + 1
		var/list/due = sleep_buckets[bucket_index]
		if(length(due))
			sleep_buckets[bucket_index] = list()
			for(var/obj/machinery/M as anything in due)
				if(!QDELETED(M) && M.asleep && M.sleep_bucket == bucket_index)
					M.machine_wake()
	for(var/area/A as anything in standing)
		var/list/channels = standing[A]
		for(var/chan in AREA_USAGE_DYNAMIC_START to AREA_USAGE_DYNAMIC_END)
			var/watts = channels[chan]
			if(watts && A.powered(chan))
				A.use_power(watts, chan)

/// TRUE when this machine's process() has nothing to do until something wakes it (each type that sets sleeps_when_idle says)
/obj/machinery/proc/idle_for_sleep()
	return FALSE

/// The watts auto_use_power() charges this machine each run while its channel is on, or 0
/obj/machinery/proc/standing_watts()
	if(!use_power)
		return 0
	return use_power == IDLE_POWER_USE ? idle_power_usage : active_power_usage

/// Off SSmachines, its power charged through its area (called by SSmachines after an idle process())
/obj/machinery/proc/machine_sleep()
	if(asleep || !loc || !SSmachines.sleep_on || !SSmachines.sleep_buckets)
		return
	SSmachines.processing -= src
	datum_flags &= ~DF_ISPROCESSING
	asleep = TRUE
	SSmachines.sleeping_count++
	var/watts = standing_watts()
	var/chan = power_channel
	if(watts && chan >= AREA_USAGE_DYNAMIC_START && chan <= AREA_USAGE_DYNAMIC_END) // auto_use_power() charges nothing on any other channel
		var/area/A = get_area(src)
		if(A)
			standing_area = A
			standing_chan = chan
			standing_draw = watts
			var/list/channels = SSmachines.standing[A]
			if(!channels)
				channels = list(0, 0, 0)
				SSmachines.standing[A] = channels
			channels[chan] += watts
	var/bucket_index = (SSmachines.times_fired % SLEEP_BACKSTOP_FIRES) + 1
	sleep_bucket = bucket_index
	var/list/bucket = SSmachines.sleep_buckets[bucket_index]
	bucket += src

/// Takes its standing power off its area (asleep or not: SSmachines found it processing again, or it's being deleted)
/obj/machinery/proc/machine_unstand()
	if(!asleep)
		return
	asleep = FALSE
	if(sleep_bucket && SSmachines.sleep_buckets) // out of its backstop list (~70 long): a deleted machine left in it would be held there
		var/list/bucket = SSmachines.sleep_buckets[sleep_bucket]
		bucket -= src
	sleep_bucket = 0
	SSmachines.sleeping_count--
	if(standing_area)
		var/list/channels = SSmachines.standing[standing_area]
		if(channels)
			channels[standing_chan] = max(0, channels[standing_chan] - standing_draw)
			if(!channels[1] && !channels[2] && !channels[3])
				SSmachines.standing -= standing_area
	standing_area = null
	standing_chan = null
	standing_draw = 0

/// Back into SSmachines.processing, to run from the next machine run
/obj/machinery/proc/machine_wake()
	if(!asleep)
		return
	machine_unstand()
	START_PROCESSING(SSmachines, src)

#define MACHINE_WAKE if(asleep) { machine_wake() }

// ---- What wakes any machine

/obj/machinery/Destroy()
	machine_unstand()
	return ..()

/obj/machinery/attackby(obj/item/I, mob/user, params)
	MACHINE_WAKE
	return ..()

/obj/machinery/attack_hand(mob/user)
	MACHINE_WAKE
	return ..()

/obj/machinery/attack_ai(mob/user)
	MACHINE_WAKE
	return ..()

/obj/machinery/attack_robot(mob/user)
	MACHINE_WAKE
	return ..()

/obj/machinery/interact(mob/user, special_state)
	MACHINE_WAKE
	return ..()

/obj/machinery/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	MACHINE_WAKE
	return ..()

/obj/machinery/AltClick(mob/user)
	MACHINE_WAKE
	return ..()

/obj/machinery/CtrlClick(mob/user)
	MACHINE_WAKE
	return ..()

/obj/machinery/MouseDrop_T(atom/dropping, mob/user)
	MACHINE_WAKE
	return ..()

/obj/machinery/Entered(atom/movable/arrived, atom/old_loc)
	MACHINE_WAKE
	return ..()

/obj/machinery/Exited(atom/movable/gone, atom/new_loc)
	MACHINE_WAKE
	return ..()

/obj/machinery/Moved(atom/OldLoc, Dir, Forced = FALSE)
	MACHINE_WAKE
	return ..()

/obj/machinery/afterShuttleMove(turf/oldT, list/movement_force, shuttle_dir, shuttle_preferred_direction, move_dir, rotation)
	MACHINE_WAKE
	return ..()

/obj/machinery/power_change()
	MACHINE_WAKE
	return ..()

/obj/machinery/RefreshParts()
	MACHINE_WAKE
	return ..()

/obj/machinery/emp_act(severity)
	MACHINE_WAKE
	return ..()

/obj/machinery/emag_act(mob/user)
	MACHINE_WAKE
	return ..()

/obj/machinery/obj_break(damage_flag)
	MACHINE_WAKE
	return ..()

// ---- The types that sleep, and what else wakes them

// Computers: /obj/machinery/computer/process() only checks its power, so it's there to pay the idle power. The ones whose type
// has a process() of its own stay awake: keep this list in step with `grep "^/obj/machinery/computer/.*/process("`.
/obj/machinery/computer
	sleeps_when_idle = TRUE

/obj/machinery/computer/idle_for_sleep()
	return TRUE

/obj/machinery/computer/emergency_shuttle
	sleeps_when_idle = FALSE
/obj/machinery/computer/holodeck
	sleeps_when_idle = FALSE
/obj/machinery/computer/apc_control
	sleeps_when_idle = FALSE
/obj/machinery/computer/camera_advanced/ratvar
	sleeps_when_idle = FALSE
/obj/machinery/computer/bank_machine
	sleeps_when_idle = FALSE
/obj/machinery/computer/monitor
	sleeps_when_idle = FALSE
/obj/machinery/computer/vaultcontroller
	sleeps_when_idle = FALSE
/obj/machinery/computer/slot_machine
	sleeps_when_idle = FALSE
/obj/machinery/computer/cloning
	sleeps_when_idle = FALSE
/obj/machinery/computer/pod
	sleeps_when_idle = FALSE
/obj/machinery/computer/prisoner
	sleeps_when_idle = FALSE
/obj/machinery/computer/aifixer
	sleeps_when_idle = FALSE

// Cell chargers: nothing to do without a cell, unbolted, unpowered, or with the cell full once it has pinged
// (prototype_machines.dm). A cell going in or out wakes it (Entered/Exited).
/obj/machinery/cell_charger
	sleeps_when_idle = TRUE

/obj/machinery/cell_charger/idle_for_sleep()
	return !charging || !anchored || (stat & (BROKEN|NOPOWER)) || (said_full && charging.percent() >= 100)

// Cyborg recharging stations and sleepers: nothing to do with nobody in them
/obj/machinery/recharge_station
	sleeps_when_idle = TRUE

/obj/machinery/recharge_station/idle_for_sleep()
	return !occupant

/obj/machinery/sleeper
	sleeps_when_idle = TRUE

/obj/machinery/sleeper/idle_for_sleep()
	return !occupant

// Radiation collectors: nothing to do without a tank in them
/obj/machinery/power/rad_collector
	sleeps_when_idle = TRUE

/obj/machinery/power/rad_collector/idle_for_sleep()
	return !loaded_tank

// Field generators: nothing to do while off (FG_OFFLINE is 0). Switching on wakes it.
/obj/machinery/field/generator
	sleeps_when_idle = TRUE

/obj/machinery/field/generator/idle_for_sleep()
	return !active

/obj/machinery/field/generator/turn_on()
	MACHINE_WAKE
	return ..()

// Holopads: nothing to do with no call in or out and no hologram on them. A call dialling one or an AI's hologram wakes it.
/obj/machinery/holopad
	sleeps_when_idle = TRUE

/obj/machinery/holopad/idle_for_sleep()
	return !LAZYLEN(masters) && !outgoing_call && !LAZYLEN(holo_calls) && !ringing

/obj/machinery/holopad/set_holo(mob/living/user, obj/effect/overlay/holo_pad_hologram/h)
	MACHINE_WAKE
	return ..()

/datum/holocall/New(mob/living/caller, obj/machinery/holopad/calling_pad, list/callees, elevated_access = FALSE)
	. = ..()
	calling_pad?.machine_wake()
	for(var/obj/machinery/holopad/H as anything in dialed_holopads)
		H.machine_wake()

// Evac displays: nothing to show while the emergency shuttle has no timer running and the display is blank. Any shuttle's timer
// starting wakes every sleeping status display, as does a radio command to one.
/obj/machinery/status_display/evac
	sleeps_when_idle = TRUE

/obj/machinery/status_display/evac/idle_for_sleep()
	return mode == SD_EMERGENCY && SSshuttle.emergency && !SSshuttle.emergency.timer && display_blank

/obj/machinery/status_display/evac/receive_signal(datum/signal/signal)
	MACHINE_WAKE
	return ..()

/obj/docking_port/mobile/setTimer(wait)
	. = ..()
	for(var/obj/machinery/status_display/S in GLOB.machines)
		if(S.asleep)
			S.machine_wake()

// Scrubbers: SSmachines only ran them for their power (process() does something only with widenet on). Their power depends on
// their settings, so it's worked out as auto_use_power() works it out (standing_watts()), and any change to those comes by radio
// from an air alarm or the hand of someone with a tool: both wake it.
/obj/machinery/atmospherics/components/unary/vent_scrubber
	sleeps_when_idle = TRUE

/obj/machinery/atmospherics/components/unary/vent_scrubber/idle_for_sleep()
	return !widenet

/obj/machinery/atmospherics/components/unary/vent_scrubber/receive_signal(datum/signal/signal)
	MACHINE_WAKE
	return ..()

/// What auto_use_power() would charge now (vent_scrubber.dm), or 0 for nothing
/obj/machinery/atmospherics/components/unary/vent_scrubber/standing_watts()
	if(!on || welded || !is_operational() || !loc)
		return 0
	var/amount = idle_power_usage
	if(scrubbing & 1) // SCRUBBING (vent_scrubber.dm, which undefines it)
		amount += idle_power_usage * length(filter_types)
	else
		amount = active_power_usage
	if(widenet)
		amount += amount * (adjacent_turfs.len * (adjacent_turfs.len / 2))
	return amount

// Air alarms: they skip reading air that hasn't changed (idle_machines.dm), but were still run every machine run to find that out.
// While the tile engine runs the turfs, one that has looked at its air sleeps on its turf's idle_atmos_machines list, which the
// air changing wakes (atmos_wake_turf(), idle_machines.dm: every place that stamps air_changed_at goes through it). Only with
// machines-quiet on, so its shadow mode still runs them all.
/obj/machinery/airalarm
	sleeps_when_idle = TRUE

/obj/machinery/airalarm/idle_for_sleep()
	return air_checked_at && isturf(loc) && SSair.tile_engine && !SSair.atmos_never_idle && GLOB.machines_quiet == "on"

/obj/machinery/airalarm/machine_sleep()
	. = ..()
	if(asleep && isturf(loc))
		var/turf/T = loc
		LAZYADD(T.idle_atmos_machines, src)
		atmos_idle_turf = T

/obj/machinery/airalarm/machine_unstand()
	if(atmos_idle_turf)
		LAZYREMOVE(atmos_idle_turf.idle_atmos_machines, src)
		atmos_idle_turf = null
	return ..()

// Shield wall generators: one that's off took down fields it didn't have, four ways, and redrew its glow, every run
/obj/machinery/power/shieldwallgen
	sleeps_when_idle = TRUE

/obj/machinery/power/shieldwallgen/idle_for_sleep()
	return !active

// Cargo's status displays: the same "Docked" every run while the supply shuttle sits. Its timer starting wakes them (setTimer() above).
/obj/machinery/status_display/supply
	sleeps_when_idle = TRUE

/obj/machinery/status_display/supply/idle_for_sleep()
	return SSshuttle.supply && SSshuttle.supply.mode == SHUTTLE_IDLE

// Telecomms machines redrew themselves every run; now only when they go on or off or their panel opens or shuts
/obj/machinery/telecomms
	var/tmp/drawn_on = -1
	var/tmp/drawn_panel = -1

/obj/machinery/telecomms/process()
	update_power()
	if(on != drawn_on || panel_open != drawn_panel)
		drawn_on = on
		drawn_panel = panel_open
		update_icon()
	if(traffic > 0)
		traffic -= netspeed

// ---- Conveyors (SSfastprocess, five times a second): a belt that's off, and a switch nobody has touched, leave it. A belt
// joins again when it's set going (a switch, or power back on an auto belt: both redraw it), a switch when it's worked.

/obj/machinery/conveyor/process()
	if(!operating && !conveying)
		return PROCESS_KILL
	return ..()

/obj/machinery/conveyor/update_icon()
	. = ..()
	if(operating && !QDELETED(src))
		START_PROCESSING(SSfastprocess, src)

/obj/machinery/conveyor_switch/process()
	if(!operated)
		return PROCESS_KILL
	return ..()

/obj/machinery/conveyor_switch/update_icon()
	. = ..()
	if(operated && !QDELETED(src))
		START_PROCESSING(SSfastprocess, src)

// ---- Intercoms (SSobj): ~125 on the station each looked at its area's power every 3 s to set itself on or off. Now they're told:
// their area's power_change() (hippiestation/code/game/area/areas.dm), an EMP and its end, and a move. The hierophant intercom
// keeps processing: its process() follows the game mode.

/area
	/// The intercoms in this area, told when its power changes
	var/list/obj/item/radio/intercom/area_intercoms

/obj/item/radio/intercom
	/// The area whose area_intercoms we're in
	var/tmp/area/power_area

/obj/item/radio/intercom/Initialize(mapload, ndir, building)
	. = ..()
	if(!istype(src, /obj/item/radio/intercom/ratvar))
		STOP_PROCESSING(SSobj, src)
	intercom_power_check()

/obj/item/radio/intercom/Destroy()
	LAZYREMOVE(power_area?.area_intercoms, src)
	power_area = null
	return ..()

/obj/item/radio/intercom/Moved(atom/OldLoc, Dir, Forced = FALSE)
	. = ..()
	intercom_power_check()

/obj/item/radio/intercom/emp_act(severity)
	. = ..()
	intercom_power_check()

/obj/item/radio/intercom/end_emp_effect(curremp)
	. = ..()
	intercom_power_check()

/// On if its area's equipment has power and it isn't EMPed, as intercom process() worked out every 3 s
/obj/item/radio/intercom/proc/intercom_power_check()
	var/area/A = get_area(src)
	if(A != power_area)
		LAZYREMOVE(power_area?.area_intercoms, src)
		power_area = A
		if(A)
			LAZYADD(A.area_intercoms, src)
	on = A && !emped && A.powered(AREA_USAGE_EQUIP)
	var/was = icon_state
	icon_state = on ? initial(icon_state) : "intercom-p"
	if(icon_state != was)
		update_state_glow()

#undef MACHINE_WAKE
#undef SLEEP_BACKSTOP_FIRES
