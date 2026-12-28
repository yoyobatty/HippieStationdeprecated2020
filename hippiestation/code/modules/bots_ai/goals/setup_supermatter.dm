// Starting the supermatter: the engine on every map but Hippie Station and Ministation, and the reason a crew on one of
// them used to lose its power half an hour in, with nobody able to call the shuttle from a dark bridge.
//
// The order is the Guide to the Supermatter's, and the same on every map, whatever its pipes look like:
//  1. nitrogen on the loop: the canisters standing on a connector get wrenched down, and the pumps beside them opened up.
//     Delta keeps its own in atmospherics with the ports empty, so those get dragged round first.
//  2. the loop running: every pump on it switched on and turned right up, every filter too, and the bypasses shut.
//  3. the chamber's own air, at its air alarm: the scrubbers siphoning over their widest range, and no pressure limit on
//     the vents. Left alone the vents stop at one atmosphere and the scrubbers leave nitrogen where it is, so nothing
//     moves in there: the loop can be running perfectly with the crystal cooking in its own waste heat.
//  4. the collectors ready: a plasma tank from the dispenser in each, and each one switched on
//  5. and only then the emitters. Nothing starts the crystal but the emitters (and fools), so nothing here can get ahead
//     of the cooling: engine_room_ready() won't let them fire until 1 to 4 are done.
// Then everybody stays away from it (bot_hazards.dm). A crystal with its cooling running looks after itself.
//
// Entry points: /datum/bot_duty/supermatter (a Station Engineer or the Chief Engineer, every 10-25 s while idle, on a level with a crystal and no
// particle accelerator) assigns /datum/bot_goal/setup_supermatter for whatever next_sm_job() says is first on the guide's list;
// /datum/bot_duty/crystal_emergency (urgent, interrupts) does the same for a crystal in trouble (the emitters off, the loop back on). on_success
// chains the next job at once (continue_supermatter_round()). A part that can't be done rests that engineer 1-2 minutes, and longer each time it fails (on_give_up()).

/// How far from the crystal its pipes and machinery go. Atmospherics next door stays out of it.
#define BOT_SM_REACH 22
/// Collectors that want to be running before the crystal is lit. Some can be out of reach.
#define BOT_SM_COLLECTORS_NEEDED 4
/// As many as the maps with fewest have, and those hold. A fourth can be out of reach behind the others' beams once they fire.
#define BOT_SM_EMITTERS_NEEDED 3
/// Two canisters are what every other map starts with on its ports, and what the cooling has been seen to hold on.
#define BOT_SM_CANISTERS_WANTED 2
/// How far off a spare canister is still worth dragging over.
#define BOT_SM_HAUL_REACH 45
/// How far off a failing crystal an engineer is still called from, not one out exploring a ruin 180 tiles away.
#define BOT_SM_EMERGENCY_REACH 60
/// The air alarm modes that shut the vents: panic siphon, cycle, off and siphon (AALARM_MODE_*, undef'd at the end of airalarm.dm)
#define BOT_SM_VENTS_SHUT list(3, 4, 5, 7)
/// The radiation armour from which a hardsuit will do for saving the crystal
#define BOT_SM_HARDSUIT_RADS 75
/// How much further than the crystal's own reach a tank dispenser is looked for.
#define BOT_SM_DISPENSER_EXTRA 10
/// The crystal's power from which it counts as lit, the emitters' work (it sits at 1 to 10 from roundstart).
#define BOT_SM_LIT_POWER 100
/// Nitrogen in the gas round a crystal that's been lit, as a share, under which its coolant is going (sm_crystal_in_trouble()). A crystal
/// that held never read under 70% in 1,666 readings over the night batches. The four that delaminated read 0 to 60%.
#define BOT_SM_COOLANT_LOW 0.6
/// Gas round the crystal under which there's too little to read the nitrogen off.
#define BOT_SM_COOLANT_MIN_MOLES 5
/// Loop pumps that have to be running for the cooling to count as up.
#define BOT_SM_LOOP_PUMPS_NEEDED 2
/// The wait before an engineer tries a part of the crystal's setup it gave up on again, in deciseconds: this much, times the number of
/// times it has given up on that part so far, up to BOT_SM_RETRY_STEPS times.
#define BOT_SM_RETRY_MIN 600
#define BOT_SM_RETRY_MAX 1200
#define BOT_SM_RETRY_STEPS 4

/// The pumps on the cooling loop, by the names the maps give them. "External Gas to Loop" is the pair right beside the
/// nitrogen ports: with those shut the canisters are wrenched down and none of it gets anywhere. Nothing with "Atmos" in
/// it: those are for feeding the loop from elsewhere. "Freezer Bypass" is the way past freezers nobody has switched on,
/// not one of the bypasses in sm_bypass_to_shut().
GLOBAL_LIST_INIT(bot_sm_loop_pumps, list(
	"Gas to Cooling Loop", "Cooling Loop to Gas", "Gas to Cold Loop", "Cold Loop to Gas", "Gas to Filter", "Gas to Chamber",
	"Gas to Mix", "Mix to Gas", "Input Toggle", "Output Toggle", "Waste to Filter", "Filter to Gas", "Gas to Loop",
	"Hot to Cold Loop", "Filtered Loop to Chamber", "Filter to Freezer", "Freezer Return", "Freezer Bypass", "Cooling to Unfiltered",
	"External Gas to Loop", "Thermo to Gas",
))

/datum/bot_brain
	/// REF(part) -> how many times this bot has given up on that part of the crystal's setup (setup_supermatter on_give_up()). Text keys,
	/// so a deleted part isn't held by it.
	var/list/sm_part_fails

/// The crystal this bot could be setting up: the station's engine, on a map with no tesla to start instead.
/datum/bot_brain/proc/station_crystal()
	var/obj/machinery/power/supermatter_crystal/S = GLOB.main_supermatter_engine
	if(QDELETED(S) || S.z != owner.z)
		return null
	// By the accelerator, not the tesla generator: that's used up when the ball forms, and engineers on Hippie Station
	// would then have gone and lit the crystal as well. Anywhere on the level, not find_pa_console(), which only looks
	// as far as this bot can reach: an engineer standing by the crystal took it for a supermatter map and pumped the
	// chamber out, and an unused crystal in a vacuum wears away until it delaminates on its own.
	for(var/obj/machinery/particle_accelerator/control_box/console as anything in bot_instances_of(/obj/machinery/particle_accelerator/control_box))
		if(!QDELETED(console) && console.z == S.z)
			return null
	return S

/// Whether this engineer may take this part on now: not in air it can't breathe without a suit, not given up lately or somebody else's, and not in the crystal's radiation unless suited.
/datum/bot_brain/proc/sm_part_free(atom/A)
	// Not where there's no air it could breathe, without a hardsuit on: assign_goal() turns that down, so the next job on the list instead. The
	// crystal's pipes burst in flames and the air round its loop went bad, and the first job on the list was a pump in it: the engineer, with
	// no hardsuit to be had, was handed it and turned it down 74 times, and nothing further down the list was looked at (bugs1112b run4).
	if(in_bad_air(A) && !is_eva_ready())
		return FALSE
	// Not in where the running crystal's radiation reaches, without a radiation suit on (bot_hazards.dm): a collector out of plasma can
	// wait, as it does for most crews, and the crystal runs on without it. Not so a crystal that's losing integrity: then an engineer
	// gets into a radiation suit and goes in (/datum/bot_step/suit_up_for_rads, goals/sabotage_engine.dm). A saboteur's switched-off
	// loop on Box and Meta delaminated both crystals with every engineer stood outside the radiation.
	// In trouble, not only failing: the loop switched off is the first anybody knows of it, and its pumps are the part in the radiation that
	// matters most (fin1205c run10: three of four engineers set off for the emitters, which weren't even firing, and the pumps waited for
	// whoever was left).
	return !is_failed_engine_part(A) && !taken_by_another(A) && (!bot_in_crystal_rads(A) || bot_rad_suited(owner) || goes_in_hardsuit(A) || (sm_crystal_in_trouble(station_crystal()) && find_rad_suit()))

/// The station's crystal losing integrity, as the supermatter monitor shows it.
/datum/bot_brain/proc/sm_crystal_failing()
	var/obj/machinery/power/supermatter_crystal/S = station_crystal()
	return S && S.get_integrity() < 100

/// Atmospherics next door is /area/engine as well.
/datum/bot_brain/proc/sm_in_engine_room(atom/A)
	var/area/room = get_area(A)
	return istype(room, /area/engine) && !istype(room, /area/engine/atmos)

/// With strict, whatever's left to do. Without, what somebody could go and do about it right now.
/datum/bot_brain/proc/sm_canister_to_connect(obj/machinery/power/supermatter_crystal/S, strict = FALSE)
	for(var/obj/machinery/portable_atmospherics/canister/nitrogen/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister/nitrogen))
		if(QDELETED(C) || C.connected_port || C.z != S.z || get_dist(S, C) > BOT_SM_REACH || !(strict || sm_part_free(C)))
			continue
		if(locate(/obj/machinery/atmospherics/components/unary/portables_connector) in C.loc)
			return C
	return null

/// Nitrogen the loop can draw on.
/datum/bot_brain/proc/sm_nitrogen_on_loop(obj/machinery/power/supermatter_crystal/S)
	for(var/obj/machinery/portable_atmospherics/canister/nitrogen/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister/nitrogen))
		if(!QDELETED(C) && C.connected_port && C.z == S.z && get_dist(S, C) <= BOT_SM_REACH)
			return TRUE
	return FALSE

/// An empty port with a pump beside it onto the loop, which rules out the ones that only collect what the filters take.
/datum/bot_brain/proc/sm_free_port(obj/machinery/power/supermatter_crystal/S)
	for(var/obj/machinery/atmospherics/components/unary/portables_connector/C as anything in bot_instances_of(/obj/machinery/atmospherics/components/unary/portables_connector))
		if(C.z != S.z || get_dist(S, C) > BOT_SM_REACH || C.connected_device || !sm_in_engine_room(C))
			continue
		if(locate(/obj/machinery/portable_atmospherics) in C.loc)
			continue
		for(var/obj/machinery/atmospherics/components/binary/pump/P in orange(1, C))
			if(sm_loop_pump(P))
				return C
	return null

/// The nearest spare nitrogen, when the ports are short of it.
/datum/bot_brain/proc/sm_canister_to_haul(obj/machinery/power/supermatter_crystal/S)
	var/on_ports = 0
	var/obj/machinery/portable_atmospherics/canister/nitrogen/best
	for(var/obj/machinery/portable_atmospherics/canister/nitrogen/C as anything in bot_instances_of(/obj/machinery/portable_atmospherics/canister/nitrogen))
		if(QDELETED(C) || C.z != S.z || get_dist(S, C) > BOT_SM_HAUL_REACH)
			continue
		if(C.connected_port || (locate(/obj/machinery/atmospherics/components/unary/portables_connector) in C.loc))
			if(get_dist(S, C) <= BOT_SM_REACH)
				on_ports++
			continue
		if(sm_part_free(C) && (!best || get_dist(owner, C) < get_dist(owner, best)))
			best = C
	return on_ports < BOT_SM_CANISTERS_WANTED && sm_free_port(S) ? best : null

/// A pump nobody named is one that matters: Pubby's between the nitrogen ports and the loop, and the chamber's way out.
/datum/bot_brain/proc/sm_loop_pump(obj/machinery/atmospherics/components/binary/pump/P)
	return (P.name in GLOB.bot_sm_loop_pumps) || (P.name == initial(P.name) && sm_in_engine_room(P))

/// The nearest loop pump that isn't on and maxed (with `strict`, whether any is left to do whatever the air or the radiation). A player goes to
/// the one at hand: the list's order sent an engineer to and fro along the loop (fin1205c run10, Noel Abernathy: (165,158), (165,157), (166,155),
/// (166,153), (167,160), (171,160), (164,154), (170,148)).
/datum/bot_brain/proc/sm_pump_to_set(obj/machinery/power/supermatter_crystal/S, strict = FALSE)
	var/obj/machinery/atmospherics/components/binary/pump/best
	for(var/obj/machinery/atmospherics/components/binary/pump/P as anything in bot_instances_of(/obj/machinery/atmospherics/components/binary/pump))
		if(P.z != S.z || get_dist(S, P) > BOT_SM_REACH || !sm_loop_pump(P) || !(strict || sm_part_free(P)))
			continue
		if(!P.on || P.target_pressure < MAX_OUTPUT_PRESSURE)
			if(strict)
				return P
			if(!best || get_dist(owner, P) < get_dist(owner, best))
				best = P
	return best

/// A bypass left open sends the cold gas round the chamber instead of through it. Only Pubby's "Chamber Bypass" starts on.
/datum/bot_brain/proc/sm_bypass_to_shut(obj/machinery/power/supermatter_crystal/S, strict = FALSE)
	for(var/obj/machinery/atmospherics/components/binary/pump/P as anything in bot_instances_of(/obj/machinery/atmospherics/components/binary/pump))
		if(P.on && P.z == S.z && get_dist(S, P) <= BOT_SM_REACH && findtext(P.name, "Bypass") && !sm_loop_pump(P) && (strict || sm_part_free(P)))
			return P
	return null

/// The first filter that isn't on and at its top rate.
/datum/bot_brain/proc/sm_filter_to_set(obj/machinery/power/supermatter_crystal/S, strict = FALSE)
	for(var/obj/machinery/atmospherics/components/trinary/filter/F as anything in bot_instances_of(/obj/machinery/atmospherics/components/trinary/filter))
		if(F.z != S.z || get_dist(S, F) > BOT_SM_REACH || !sm_in_engine_room(F) || !(strict || sm_part_free(F)))
			continue
		if(!F.on || F.transfer_rate < MAX_TRANSFER_RATE)
			return F
	return null

/// Whether the chamber's vents and scrubbers are as step 3 wants them, going by what its air alarm shows.
/datum/bot_brain/proc/sm_chamber_air_set(obj/machinery/power/supermatter_crystal/S)
	var/area/chamber = get_area(S)
	if(sm_vents_shut_off(S))
		return FALSE
	for(var/id_tag in chamber.air_scrub_names)
		var/list/scrubber = chamber.air_scrub_info[id_tag]
		if(!scrubber || scrubber["scrubbing"] || !scrubber["widenet"])
			return FALSE
	for(var/id_tag in chamber.air_vent_names)
		var/list/vent = chamber.air_vent_info[id_tag]
		if(!vent || vent["checks"])
			return FALSE
	return TRUE

/// The chamber's air alarm, if its vents and scrubbers aren't set the way step 3 wants them.
/datum/bot_brain/proc/sm_alarm_to_set(obj/machinery/power/supermatter_crystal/S)
	if(sm_chamber_air_set(S))
		return null
	var/area/chamber = get_area(S)
	for(var/obj/machinery/airalarm/A as anything in bot_instances_of(/obj/machinery/airalarm))
		if(A.z == S.z && get_area(A) == chamber && sm_part_free(A))
			return A
	return null

/// A collector with no plasma tank in it.
/datum/bot_brain/proc/sm_collector_to_load(obj/machinery/power/supermatter_crystal/S)
	for(var/obj/machinery/power/rad_collector/C as anything in bot_instances_of(/obj/machinery/power/rad_collector))
		if(C.z == S.z && C.anchored && !C.loaded_tank && get_dist(S, C) <= BOT_SM_REACH && sm_part_free(C))
			return C
	return null

/// A collector with a tank that isn't switched on.
/datum/bot_brain/proc/sm_collector_to_start(obj/machinery/power/supermatter_crystal/S)
	for(var/obj/machinery/power/rad_collector/C as anything in bot_instances_of(/obj/machinery/power/rad_collector))
		if(C.z == S.z && C.anchored && C.loaded_tank && !C.active && !C.locked && get_dist(S, C) <= BOT_SM_REACH && sm_part_free(C))
			return C
	return null

/// A tank dispenser with a plasma tank in it, near enough the crystal to go to.
/datum/bot_brain/proc/sm_tank_dispenser(obj/machinery/power/supermatter_crystal/S)
	for(var/obj/structure/tank_dispenser/D as anything in bot_instances_of(/obj/structure/tank_dispenser))
		if(!QDELETED(D) && D.z == S.z && D.plasmatanks > 0 && get_dist(S, D) <= BOT_SM_REACH + BOT_SM_DISPENSER_EXTRA)
			return D
	return null

/// The safety interlock: the loop running and enough collectors on. A part nobody could reach still counts against it. A
/// crew that can't finish leaves the crystal dark and the station on its batteries for an hour, and one lit with the
/// cooling half done lasted under ten minutes in the first trial.
/datum/bot_brain/proc/engine_room_ready(obj/machinery/power/supermatter_crystal/S)
	if(!sm_nitrogen_on_loop(S) || !sm_chamber_air_set(S))
		return FALSE
	if(sm_pump_to_set(S, TRUE) || sm_bypass_to_shut(S, TRUE) || sm_filter_to_set(S, TRUE) || sm_canister_to_connect(S, TRUE))
		return FALSE
	var/on = 0
	var/loop_pumps = 0
	for(var/obj/machinery/atmospherics/components/binary/pump/P as anything in bot_instances_of(/obj/machinery/atmospherics/components/binary/pump))
		if(P.z == S.z && get_dist(S, P) <= BOT_SM_REACH && (P.name in GLOB.bot_sm_loop_pumps) && P.on)
			loop_pumps++
	for(var/obj/machinery/power/rad_collector/C as anything in bot_instances_of(/obj/machinery/power/rad_collector))
		if(C.z == S.z && C.active && get_dist(S, C) <= BOT_SM_REACH)
			on++
	return loop_pumps >= BOT_SM_LOOP_PUMPS_NEEDED && on >= BOT_SM_COLLECTORS_NEEDED

/// The next emitter to fire, if the loop's ready and the crystal's whole and fewer than BOT_SM_EMITTERS_NEEDED are firing.
/datum/bot_brain/proc/sm_emitter_to_fire(obj/machinery/power/supermatter_crystal/S)
	if(!engine_room_ready(S) || sm_crystal_in_trouble(S)) //not into a crystal in trouble: sm_emitter_to_stop()
		return null
	var/firing = 0
	var/obj/machinery/power/emitter/anchored/next
	for(var/obj/machinery/power/emitter/anchored/E as anything in bot_instances_of(/obj/machinery/power/emitter/anchored))
		if(E.z != S.z || get_dist(S, E) > BOT_SM_REACH)
			continue
		if(E.active)
			firing++
		else if(!next && sm_part_free(E) && !emitter_line_occupied(E)) //not with somebody stood in front of it (setup_tesla_engine.dm)
			next = E
	return firing < BOT_SM_EMITTERS_NEEDED ? next : null

/// A crystal losing integrity: the emitters off, before anything else, as the guide has it for an emergency, so its power falls while
/// the cooling catches up; they go back on once it's whole again (sm_emitter_to_fire()). Engineers kept three emitters firing into a
/// crystal whose loop a saboteur had switched off, put the loop back within seconds, and lost it all the same, every time (Box, Meta).
/datum/bot_brain/proc/sm_emitter_to_stop(obj/machinery/power/supermatter_crystal/S)
	if(!sm_crystal_in_trouble(S))
		return null
	for(var/obj/machinery/power/emitter/anchored/E as anything in bot_instances_of(/obj/machinery/power/emitter/anchored))
		if(E.active && E.z == S.z && get_dist(S, E) <= BOT_SM_REACH && sm_part_free(E))
			return E
	return null

/// A lit crystal in trouble: losing integrity, or its cooling loop down (a pump on it switched off), which is the first anybody should
/// know of it. By the time it's losing integrity its chamber is thousands of kelvin: a sabotaged loop put back within seconds, the
/// chamber cycled, and the crystal went all the same, the emitters still firing because it read 100% when the loop came back.
/datum/bot_brain/proc/sm_crystal_in_trouble(obj/machinery/power/supermatter_crystal/S)
	if(sm_crystal_failing())
		return TRUE
	// Its coolant going, as the monitor shows it. Space dust broke MetaStation's loop four times in about a hundred shifts. Nobody saw it
	// until its pipes burst at 6,000 K a few minutes on, and by then it was losing integrity and went a minute later, every time.
	if(S?.has_been_powered && sm_coolant_low(S))
		return TRUE
	if(!S || S.power < BOT_SM_LIT_POWER)
		return FALSE
	for(var/obj/machinery/atmospherics/components/binary/pump/P as anything in bot_instances_of(/obj/machinery/atmospherics/components/binary/pump))
		if(!P.on && P.z == S.z && get_dist(S, P) <= BOT_SM_REACH && sm_loop_pump(P))
			return TRUE
	return FALSE

/// The gas round the crystal with its nitrogen mostly gone.
/datum/bot_brain/proc/sm_coolant_low(obj/machinery/power/supermatter_crystal/S)
	var/turf/T = get_turf(S)
	var/datum/gas_mixture/air = T?.return_air()
	var/total = air?.total_moles()
	return total >= BOT_SM_COOLANT_MIN_MOLES && air.moles[/datum/gas/nitrogen] / total < BOT_SM_COOLANT_LOW

/datum/bot_brain
	/// Until when its hardsuit will do in the crystal's radiation (goes_in_hardsuit(), bot_rad_suited())
	var/hardsuit_in_rads_until = 0

/// A hardsuit that keeps out most of a dose: the engineering one's 75 armour, not the atmospheric one's 25.
/proc/bot_rad_hardsuit(obj/item/clothing/suit/space/hardsuit/suit)
	return istype(suit) && suit.armor.getRating("rad") >= BOT_SM_HARDSUIT_RADS

/// Whether it goes in to a crystal in trouble in the hardsuit it has on, not a radiation suit: this part's in bad air, or it has got nowhere
/// with the part already. Only one of the two suits goes on at a time. In a radiation suit its routes keep out of rooms it's had to
/// leave for want of air (path_crosses_bad_air()), in a hardsuit out of the radiation. Batch run_engfix, 2026-12-27: 26 of the engineers' 44
/// give-ups on the crystal were "no path" in a radiation suit just put on, 3 were in a hardsuit. In run14 one changed suits again and again
/// with the loop off until the crystal exploded.
/datum/bot_brain/proc/goes_in_hardsuit(atom/part)
	return part && bot_rad_hardsuit(owner.wear_suit) && (in_bad_air(part) || LAZYACCESS(sm_part_fails, REF(part))) && sm_crystal_in_trouble(station_crystal()) && is_eva_ready()

/// The chamber's vents shut off at its air alarm: a siphon or a cycle, a saboteur's or a well-meaning engineer's. Engineers used to set
/// "Cycle - Siphons air before replacing" themselves for a failing crystal, to get the hot gas out (the user's ruling, 2026-11-07), and it
/// did the opposite: the scrubbers stop at 50 atmospheres, which gas at 10,000 K is at once, so the cycle never ended and the vents stayed
/// shut with the loop's cold nitrogen piling up behind them. No crystal that got to its emergency point was ever saved (0 of 17).
/// The same 20 seconds without pumps, everything put back after it: 16% integrity and falling at four minutes with the cycle, 69% and
/// levelling off without (MetaStation, the engineers taken out of it, 2026-12-27). The user's ruling since, 2026-12-27: keep the purge out.
/datum/bot_brain/proc/sm_vents_shut_off(obj/machinery/power/supermatter_crystal/S)
	var/area/chamber = get_area(S)
	for(var/obj/machinery/airalarm/A as anything in bot_instances_of(/obj/machinery/airalarm))
		if(A.z == S.z && get_area(A) == chamber && (A.mode in BOT_SM_VENTS_SHUT))
			return TRUE
	return FALSE

/// The next job on the list, in the guide's order, or null if there's nothing left.
/datum/bot_brain/proc/next_sm_job(obj/machinery/power/supermatter_crystal/S)
	// A loop switched off under a crystal that's still whole: the pumps first, as a player does. They're the cause and a tile or two apart, and
	// the emitters (which may not even be firing: the engine room was dark in fin1205c run10, "Emitter lost power" four times) are a trip in
	// the radiation each. Four engineers stood at the engine all set off for the emitters, two of them for a radiation suit across the
	// station, and the crystal had gone by the time anyone was back at the pumps. Once it's losing integrity the emitters come first, as before.
	if(!sm_crystal_failing() && sm_crystal_in_trouble(S) && sm_nitrogen_on_loop(S))
		. = sm_pump_to_set(S)
		if(.)
			return
	. = sm_emitter_to_stop(S) || sm_canister_to_connect(S) || sm_canister_to_haul(S)
	if(.)
		return
	// Nothing else until there's nitrogen to work with: step 3 pumps the chamber out, and with nothing coming in to replace
	// what's taken the crystal sits in a vacuum, which wears it down lit or not. Delta lost half its integrity like that.
	if(!sm_nitrogen_on_loop(S))
		return null
	. = sm_pump_to_set(S) || sm_bypass_to_shut(S) || sm_filter_to_set(S) || sm_alarm_to_set(S)
	if(.)
		return
	if(sm_collector_to_load(S))
		return find_carried_tool(/obj/item/tank/internals/plasma) ? sm_collector_to_load(S) : sm_tank_dispenser(S)
	return sm_collector_to_start(S) || sm_emitter_to_fire(S)

/// The duty: start the supermatter, a job at a time, in the guide's order.
/datum/bot_duty/supermatter
	name = "starting the supermatter"
	jobs = list("Station Engineer", "Chief Engineer")
	priority = 40
	interval_min = 100
	interval_max = 250

/datum/bot_duty/supermatter/try_start(datum/bot_brain/bot)
	var/obj/machinery/power/supermatter_crystal/S = bot.station_crystal()
	// A saboteur (goals/sabotage.dm) helps start it, for cover, and doesn't look after it once it's lit: it would put back the loop it
	// had just switched off, as the tesla's saboteurs switched their emitters back on (bot_emitter_trouble()).
	if(S && bot.saboteur && S.power >= BOT_SM_LIT_POWER)
		return FALSE
	return S && bot.next_sm_job(S) ? bot.assign_goal(new /datum/bot_goal/setup_supermatter()) : FALSE

/// The crystal losing integrity: an engineer drops what it's on for it (the supermatter duty only comes round when it's idle).
/datum/bot_duty/crystal_emergency
	name = "the crystal's failing"
	jobs = list("Station Engineer", "Chief Engineer")
	tier = BOT_DUTY_URGENT
	priority = 55
	interrupts = TRUE
	interval_min = 20
	interval_max = 40

/datum/bot_duty/crystal_emergency/should_interrupt(datum/bot_brain/bot)
	var/datum/bot_goal/goal = bot.current_goal
	if(goal?.never_rests || istype(goal, /datum/bot_goal/setup_supermatter) || istype(goal, /datum/bot_goal/acquire_item_type) || bot.saboteur)
		return FALSE
	// Not one out exploring a ruin 180 tiles off: it had no way back, and gave up on each emitter in turn, a fresh call each time.
	return bot.crystal_emergency_job()

/datum/bot_duty/crystal_emergency/try_start(datum/bot_brain/bot)
	if(bot.saboteur || !bot.crystal_emergency_job())
		return FALSE
	return bot.assign_goal(new /datum/bot_goal/setup_supermatter())

/// The job on a failing crystal this engineer could take on now: near enough, and not somewhere it can't breathe without a suit it
/// hasn't got. The engine room full of a saboteur's bad air had one dropping four errands in three seconds, each call refused for the air.
/datum/bot_brain/proc/crystal_emergency_job()
	var/obj/machinery/power/supermatter_crystal/S = station_crystal()
	if(!S || get_dist(owner, S) > BOT_SM_EMERGENCY_REACH || !sm_crystal_in_trouble(S))
		return null
	var/atom/job = next_sm_job(S)
	if(!job || (in_bad_air(job) && !is_eva_ready()))
		return null
	return job

/datum/bot_brain/proc/continue_supermatter_round()
	var/datum/bot_duty/supermatter/duty = bot_duty_of(/datum/bot_duty/supermatter)
	continue_goal_chain(CALLBACK(duty, TYPE_PROC_REF(/datum/bot_duty, try_start), src))

/// The goal: one job on the crystal's loop, collectors or emitters (target is what next_sm_job() picked).
/datum/bot_goal/setup_supermatter
	lawful = TRUE
	exclusive = TRUE
	doing = "setting up the engine"

/datum/bot_goal/setup_supermatter/resolve_target(datum/bot_brain/bot)
	var/obj/machinery/power/supermatter_crystal/S = bot.station_crystal()
	target = S ? bot.next_sm_job(S) : null
	// A firing emitter to switch off for a failing crystal: the way to it may cross the other emitters' beams, which an ordinary errand
	// won't (bot_steps_into_hazard()). A Box engineer gave up on all three in two milliseconds and the crystal went; this goes anyway.
	var/obj/machinery/power/emitter/E = target
	lawful = !(istype(E) && E.active)

/datum/bot_goal/setup_supermatter/get_strategies(datum/bot_brain/bot)
	var/datum/bot_strategy/setup_supermatter/S = new
	if(istype(target, /obj/machinery/power/emitter))
		S.steps = bot.emitter_approach_steps(target, lawful) + new /datum/bot_step/sm_work()
	else if(istype(target, /obj/machinery/portable_atmospherics/canister) && !(locate(/obj/machinery/atmospherics/components/unary/portables_connector) in target.loc))
		var/obj/machinery/power/supermatter_crystal/crystal = bot.station_crystal()
		var/obj/machinery/atmospherics/components/unary/portables_connector/port = crystal ? bot.sm_free_port(crystal) : null
		if(!port)
			return list()
		var/datum/bot_step/move_to/to_port = new
		to_port.step_target = get_turf(port)
		var/datum/bot_step/sm_let_go_on_port/let_go = new
		let_go.port_tile = get_turf(port)
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/sm_take_hold(), to_port, new /datum/bot_step/move_to/step_off(), let_go)
	else
		S.steps = list(new /datum/bot_step/move_to(), new /datum/bot_step/sm_work())
	// Into a radiation suit first, for something in the radiation, and for an emitter of a failing crystal's whatever side of it the
	// emitter stands: MetaStation's are a tile outside the ring, in a room whose two doors are both inside it. With the crystal
	// losing integrity three engineers went for each emitter in turn, "no path" every time, and it delaminated a minute later; a
	// radiation suit was in the closet down the hall, and the one engineer wearing one was off fetching a first-aid kit.
	// In trouble, not only failing: a saboteur switches the loop off and the emitters are to be stopped at once (sm_emitter_to_stop()),
	// minutes before the crystal loses any integrity. Gated on failing, the plan had no suit, every engineer got "no path" to each
	// emitter in turn, gave the goal up three times and was off it for minutes, and the loop was never put back (audit batch
	// bm_final3 runs 2 and 4: both MetaStation crystals sabotaged, both lost).
	// And for an emitter it has no way to without crossing the radiation, the crystal whole and fed or not: with two of its three
	// emitters on, Bot Shift night28 crew 120's crystal ran at full power, its radiation took in both doors of the emitter room and the
	// corridor to them, and the third emitter was "no path" for three engineers, 13 times, for the rest of the shift.
	if(!bot_rad_suited(bot.owner) && (bot_in_crystal_rads(target) || (istype(target, /obj/machinery/power/emitter) && bot_crystal_rads_out() && (bot.sm_crystal_in_trouble(bot.station_crystal()) || !bot.can_walk_lawfully_to(target)))))
		S.steps.Insert(1, new /datum/bot_step/suit_up_for_rads())
	return list(S)

/datum/bot_goal/setup_supermatter/on_success(datum/bot_brain/bot)
	bot.continue_supermatter_round()

/// Each give-up on the same part makes the wait before this engineer tries it again longer (1-2 minutes, then 2-4, up to 4-8), so a part
/// nobody can get at (an emitter the others' beams have shut in) isn't retried every couple of minutes for the rest of the shift: three
/// Meta engineers gave up on one emitter 28 times in 71 minutes (bm5_ev1 run10). A part that gets done stops being asked about, so the
/// count needs no resetting.
/datum/bot_goal/setup_supermatter/on_give_up(datum/bot_brain/bot)
	if(bot.owner.pulling == target)
		bot.owner.stop_pulling()
	if(target)
		var/fails = LAZYACCESS(bot.sm_part_fails, REF(target)) + 1
		LAZYSET(bot.sm_part_fails, REF(target), fails)
		LAZYSET(bot.failed_engine_parts, target, world.time + rand(BOT_SM_RETRY_MIN, BOT_SM_RETRY_MAX) * min(fails, BOT_SM_RETRY_STEPS))
		// What stood in the way, said once per part: in some MetaStation shifts the last emitter was "no path" from anywhere (74 give-ups in
		// bm6_after_1, most in two shifts), and none of radiation, the siphoned chamber or the beams kept it out in the gym. The next batch says why.
		if(fails == 1 && istype(target, /obj/machinery/power/emitter))
			var/list/why = list()
			for(var/turf/T in orange(1, target))
				var/hazard = GLOB.bot_hazard_turfs[T]
				var/obj/machinery/door/D = locate() in T
				why += "[T.x],[T.y]: [T.density ? "wall" : (is_blocked_turf(T, TRUE) ? "blocked" : "open")][hazard ? " hazard [hazard]" : ""][D ? " door [D.name] [D.density ? "shut" : "open"][D.locked ? " bolted" : ""][D.welded ? " welded" : ""]" : ""][bot.in_bad_air(T) ? " bad air" : ""]"
			bot_log(bot, "SM: no way to [target] at [bot_coord(get_turf(target))]: [english_list(why)]")

/datum/bot_strategy/setup_supermatter/is_feasible(datum/bot_brain/bot)
	return bot.current_goal?.target && !QDELETED(bot.current_goal.target)

/datum/bot_step/sm_take_hold/execute(datum/bot_brain/bot)
	var/atom/movable/A = bot.current_goal?.target
	if(QDELETED(A) || !bot.owner.Adjacent(A))
		return GOAL_STEP_FAIL
	bot.human_pause(A)
	if(QDELETED(A) || !bot.owner.Adjacent(A))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(A)
	bot.telemetry_event("pull", list("target" = "[A]"))
	bot.owner.start_pulling(A)
	return bot.owner.pulling == A ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL

/// What's being dragged lands where the bot just was, so standing on the port leaves it a tile short. One step further on.
/datum/bot_step/move_to/step_off/execute(datum/bot_brain/bot)
	var/turf/here = get_turf(bot.owner)
	var/turf/behind = get_turf(bot.owner.pulling)
	step_target = null
	for(var/direction in GLOB.cardinals)
		var/turf/T = get_step(here, direction)
		if(T != behind && !is_blocked_turf(T, TRUE) && !isspaceturf(T))
			step_target = T
			break
	return step_target ? ..() : GOAL_STEP_FAIL

/// Leaving the canister it's dragged on the port: lets go, and says it's there.
/datum/bot_step/sm_let_go_on_port
	/// The port's tile the canister is to be left on.
	var/turf/port_tile

/datum/bot_step/sm_let_go_on_port/execute(datum/bot_brain/bot)
	var/atom/movable/A = bot.current_goal?.target
	bot.owner.stop_pulling()
	if(QDELETED(A) || A.loc != port_tile)
		return GOAL_STEP_FAIL
	bot_log(bot, "left [A] on the port")
	return GOAL_STEP_SUCCESS

/// Whatever the job at this machine is.
/datum/bot_step/sm_work/execute(datum/bot_brain/bot)
	var/atom/A = bot.current_goal?.target
	if(QDELETED(A) || !bot.owner.Adjacent(A))
		return GOAL_STEP_FAIL
	bot.owner.face_atom(A)
	bot.human_pause(A)
	if(QDELETED(A) || !bot.owner.Adjacent(A))
		return GOAL_STEP_FAIL
	if(istype(A, /obj/machinery/portable_atmospherics/canister))
		var/obj/machinery/portable_atmospherics/canister/C = A
		var/obj/item/wrench/W = bot.find_or_transform_tool(/obj/item/wrench)
		if(!W)
			return bot.suspend_goal_for(new /datum/bot_goal/acquire_tool(/obj/item/wrench)) ? GOAL_STEP_PENDING : GOAL_STEP_FAIL
		bot.use_item_on(W, C)
		return C.connected_port ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
	if(istype(A, /obj/machinery/atmospherics/components/binary/pump))
		var/obj/machinery/atmospherics/components/binary/pump/P = A
		if(!bot.sm_loop_pump(P))
			bot.telemetry_ui_action(P, "off")
			P.on = FALSE
			P.update_icon()
			bot_log(bot, "shut [P]")
			return GOAL_STEP_SUCCESS
		bot.telemetry_ui_action(P, "on and maxed")
		P.on = TRUE
		P.target_pressure = MAX_OUTPUT_PRESSURE
		P.update_icon()
		bot_log(bot, "maxed out [P]")
		return GOAL_STEP_SUCCESS
	if(istype(A, /obj/machinery/atmospherics/components/trinary/filter))
		var/obj/machinery/atmospherics/components/trinary/filter/F = A
		bot.telemetry_ui_action(F, "on and maxed")
		F.on = TRUE
		F.transfer_rate = MAX_TRANSFER_RATE
		F.update_icon()
		bot_log(bot, "turned up [F]")
		return GOAL_STEP_SUCCESS
	if(istype(A, /obj/machinery/airalarm))
		var/obj/machinery/airalarm/alarm = A
		var/area/chamber = get_area(alarm)
		if(alarm.mode in BOT_SM_VENTS_SHUT)
			alarm.mode = 1 //AALARM_MODE_SCRUBBING
			alarm.apply_mode(bot.owner)
			bot_log(bot, "opened the vents in [chamber] again")
		bot.telemetry_ui_action(alarm, "siphon the chamber, vent limits off")
		for(var/id_tag in chamber.air_scrub_names)
			alarm.send_signal(id_tag, list("scrubbing" = 0), bot.owner)
			alarm.send_signal(id_tag, list("widenet" = 1), bot.owner)
		for(var/id_tag in chamber.air_vent_names)
			alarm.send_signal(id_tag, list("checks" = 0), bot.owner)
		bot_log(bot, "set the scrubbers in [chamber] to siphon and took the limit off its vents")
		return GOAL_STEP_SUCCESS
	if(istype(A, /obj/structure/tank_dispenser))
		var/obj/structure/tank_dispenser/D = A
		var/obj/item/tank/internals/plasma/tank = locate() in D
		if(!tank)
			return GOAL_STEP_FAIL
		bot.make_hand_free()
		bot.telemetry_ui_action(D, "take a plasma tank")
		if(!bot.owner.put_in_hands(tank))
			return GOAL_STEP_FAIL
		D.plasmatanks--
		D.update_icon()
		return GOAL_STEP_SUCCESS
	if(istype(A, /obj/machinery/power/rad_collector))
		var/obj/machinery/power/rad_collector/C = A
		if(!C.loaded_tank)
			var/obj/item/tank/internals/plasma/tank = bot.find_carried_tool(/obj/item/tank/internals/plasma)
			if(!tank)
				return GOAL_STEP_FAIL
			bot.use_tool_on(tank, C)
			return C.loaded_tank ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
		// Somebody else got to it on the way: the switch is a toggle, and flicking it again turns it off. Two engineers on Meta switched
		// one collector on and off between them, failing the job each time, and went back into the chamber for it at full power, 28
		// trips; the radiation they came back out with killed 21 of the crew.
		if(C.active)
			return GOAL_STEP_SUCCESS
		bot.use_atom(C)
		bot_log(bot, "switched on [C]")
		return C.active ? GOAL_STEP_SUCCESS : GOAL_STEP_FAIL
	if(istype(A, /obj/machinery/power/emitter))
		var/obj/machinery/power/emitter/E = A
		if(E.active) //only ever picked while it's firing to stop it (sm_emitter_to_stop())
			bot.telemetry_ui_action(E, "switch off")
			bot.switch_emitter(E, FALSE) //bot_hazards.dm: as a player's click, logged with their name
			var/obj/machinery/power/supermatter_crystal/crystal = bot.station_crystal()
			bot_log(bot, "switched off [E]: [bot.sm_crystal_failing() ? "the crystal's losing integrity" : (crystal && bot.sm_coolant_low(crystal) ? "the crystal's coolant is going" : "its loop is down")]")
			bot_tally("emitters off for the crystal")
			return GOAL_STEP_SUCCESS
		var/obj/machinery/power/supermatter_crystal/S = bot.station_crystal()
		if(!S || !bot.engine_room_ready(S))
			return GOAL_STEP_FAIL //something has been switched off since this was picked: not with the cooling down
		if(!E.powernet && !E.connect_to_network())
			bot_log(bot, "[E] has no cable to run on")
			return GOAL_STEP_FAIL
		bot.telemetry_ui_action(E, "switch on")
		E.locked = FALSE
		bot.switch_emitter(E, TRUE) //bot_hazards.dm: as a player's click, logged with their name
		bot_refresh_hazards() //bot_hazards.dm: its line of fire is out of bounds from now, not from the next redraw
		bot.watch_emitter_fire()
		bot_log(bot, "fired up [E]")
		return GOAL_STEP_SUCCESS
	return GOAL_STEP_FAIL

#undef BOT_SM_REACH
#undef BOT_SM_COLLECTORS_NEEDED
#undef BOT_SM_EMITTERS_NEEDED
#undef BOT_SM_CANISTERS_WANTED
#undef BOT_SM_HAUL_REACH
#undef BOT_SM_RETRY_MIN
#undef BOT_SM_RETRY_MAX
#undef BOT_SM_RETRY_STEPS
#undef BOT_SM_EMERGENCY_REACH
#undef BOT_SM_VENTS_SHUT
#undef BOT_SM_HARDSUIT_RADS
#undef BOT_SM_DISPENSER_EXTRA
#undef BOT_SM_LIT_POWER
#undef BOT_SM_LOOP_PUMPS_NEEDED
