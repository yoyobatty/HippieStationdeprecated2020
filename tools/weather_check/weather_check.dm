// Self-check for the Stop Weather admin verb (hippiestation/code/modules/admin/verbs/stop_weather.dm), headless on the testkit:
//   python tools/testkit/tk.py build --checks tools/weather_check/weather_check.dm
//   python tools/testkit/tk.py start --map testbench
//   python tools/testkit/tk.py run_check proc=weather_check results=data/weather_check.txt
// A storm stopped while it's coming must never start; one stopped while running winds down and ends; "all of it" stops both.
// PASS/FAIL lines in data/weather_check.txt, "done" last.

/proc/wc_log(text)
	text2file(text, "data/weather_check.txt")

/proc/wc_check(name, ok, detail)
	wc_log("[ok ? "PASS" : "FAIL"] [name][detail ? ": [detail]" : ""]")

/// Starts an ash storm on z and returns it
/proc/wc_storm(z)
	SSweather.run_weather(/datum/weather/ash_storm, z)
	for(var/datum/weather/W as anything in SSweather.processing)
		if(istype(W, /datum/weather/ash_storm) && (z in W.impacted_z_levels) && W.stage == STARTUP_STAGE)
			return W

/proc/weather_check()
	fdel("data/weather_check.txt")
	var/z = 2 // the test map's station z is 2; the storm only needs a z-level, the check never looks at areas

	// Stopped while coming: winds down at once and its start() timer doesn't bring it back
	var/datum/weather/coming = wc_storm(z)
	wc_check("storm comes", coming && coming.stage == STARTUP_STAGE, "stage [coming?.stage]")
	var/list/choices = stoppable_weather()
	wc_check("listed while coming", length(choices) == 1 && choices[choices[1]] == coming, "[english_list(choices)]")
	var/list/names = stop_weathers(list(coming))
	wc_check("stopped while coming", length(names) == 1 && coming.stage == WIND_DOWN_STAGE, "[english_list(names)], stage [coming.stage]")
	sleep(coming.telegraph_duration + coming.end_duration + 2 SECONDS)
	wc_check("never started, ended", coming.stage == END_STAGE && !(coming in SSweather.processing), "stage [coming.stage]")
	wc_check("not listed once ended", !length(stoppable_weather()), "[english_list(stoppable_weather())]")

	// Stopped while running
	var/datum/weather/running = wc_storm(z)
	sleep(running.telegraph_duration + 1 SECONDS)
	wc_check("storm runs", running.stage == MAIN_STAGE, "stage [running.stage]")
	names = stop_weathers(stoppable_weather())
	wc_check("stopped while running", length(names) == 1 && running.stage == WIND_DOWN_STAGE, "[english_list(names)], stage [running.stage]")
	sleep(running.end_duration + 2 SECONDS)
	wc_check("running one ended", running.stage == END_STAGE && !(running in SSweather.processing), "stage [running.stage]")

	// All of it: two at once, and a second stop finds nothing
	var/datum/weather/one = wc_storm(z)
	var/datum/weather/two = wc_storm(z)
	wc_check("two listed", length(stoppable_weather()) == 2, "[english_list(stoppable_weather())]")
	names = stop_weathers(stoppable_weather())
	wc_check("all stopped", length(names) == 2 && one.stage == WIND_DOWN_STAGE && two.stage == WIND_DOWN_STAGE, "[english_list(names)]")
	wc_check("stopping again does nothing", !length(stop_weathers(list(one, two))))
	wc_log("done")
