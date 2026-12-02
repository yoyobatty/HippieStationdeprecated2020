// world.sleep_offline reads back the other way round. Stand-alone: dm sleep_offline.dm, then dd sleep_offline.dmb -invisible
// (or tools/byond_reports/run.sh sleep_offline).
// Found 2026-12-02 on 516.1689 (516.1666 does the same): a live server set it to 1 and slept with nobody on, as it should, but read it as 0, so the MC
// watchdog (hippiestation/code/controllers/mc_watchdog.dm) took every reconnect for the server standing still. Setting it works:
// with 1 the world stops ticking once nobody is on, with 0 it keeps ticking (measured with a tick log, 2026-12-02). Only reading
// it is wrong. The reference: "sleep_offline: Setting this to 1 causes the world to be suspended when there are no players".

/world
	fps = 20
	sleep_offline = 0

/proc/show(label, expected)
	world.log << "[label]: reads [world.sleep_offline], expected [expected][world.sleep_offline == expected ? "" : "  <-- WRONG"]"

/proc/run_cases()
	world.log << "BYOND [world.byond_version].[world.byond_build]"
	show("compiled as 0", 0)
	world.sleep_offline = 0
	show("set to 0", 0)
	world.sleep_offline = TRUE
	show("set to TRUE", 1)
	world.sleep_offline = 1
	show("set to 1 again", 1)
	world.sleep_offline = FALSE
	show("set to FALSE", 0)
	// left at 0, so the world can finish with nobody on

/world/New()
	..()
	run_cases()
	del(src)
