// Tick shares (hippie, 2026-11-30): big list-walking subsystems spread a fire over a few ticks instead of filling one.
//
// The MC lets a subsystem run until the tick is nearly full whenever nothing else wants the time, so SSmachines walked all of
// its ~2,150 machines in one tick every 2 s, and SSprocessing ran every bot's brain in one tick every second. A per-tick trace
// (tools/machine_cost, machine_cost_tick_report(), 16 bots, real time) found a normal tick 1.7% busy (median) and a
// Machines tick 66% busy (median, 97% at worst), with bot brain ticks up to 104%: a tick that full leaves nothing for
// sending the map, so players get a hitch every time one comes round. The work is the same; it was just all in one place.
//
// A subsystem with a tick_share (a % of a tick) gets at most that much of any one tick: RunQueue() (master.dm) lowers its
// tick limit to what's left of its share, so its MC_TICK_CHECK pauses it there, and passes it over for the rest of that tick
// once it's used up. It carries on next tick, as a paused subsystem always has. Each run still goes through the whole list,
// in the same order, with the same process() seconds; it takes a few ticks longer to get round. A single process() call
// longer than the share still runs whole: only the gaps between calls are where it can stop.
//
// Only for subsystems that check the tick between items (MC_TICK_CHECK), never SS_NO_TICK_CHECK ones.
// -params "mc-tick-share=off" turns every share off (for an A/B).

/datum/controller/subsystem
	/// The most of any one tick this subsystem may use, in % of a tick (TICK_USAGE), or 0 for no limit
	var/tick_share = 0
	/// world.time of the tick share_left is for
	var/tmp/share_tick = -1
	/// What's left of tick_share in that tick
	var/tmp/share_left = 0

// Set in PreInit(), which every subsystem's New() calls (SUBSYSTEM_DEF's New() never calls ..(), so New() can't be hooked);
// none of these three has a PreInit() of its own. By exact type: SSprocessing is the parent of every processing subsystem,
// and Projectiles or Fast Processing shouldn't wait for a share.
/datum/controller/subsystem/PreInit()
	. = ..()
	switch(type)
		if(/datum/controller/subsystem/machines) // ~2,150 machines every 2 s: ~16 ms a run on a crewed station, ~4 ticks
			tick_share = 25
		if(/datum/controller/subsystem/processing) // bot brains every second (~1.6 ms a bot) and the rest of SSprocessing
			tick_share = 25
		if(/datum/controller/subsystem/processing/obj) // ~600 objects every 2 s: gas tanks, intercoms, a tesla ball
			tick_share = 25
	if(world.params["mc-tick-share"] == "off")
		tick_share = 0
