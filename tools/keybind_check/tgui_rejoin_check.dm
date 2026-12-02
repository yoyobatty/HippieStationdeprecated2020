// Does every join's tgui come up? Joins TR_JOINS times in one DreamSeeker (.reconnect, as a player's Reconnect does) and on each
// join probes the lobby's page (the first tgui window, which opens by itself) and the pooled window made with it: did the page's
// bundle run (window.hippieMount defined), did the lobby draw (react-root has children), and which of its files came in.
// tgui:initialize alone proves nothing: tgui-main.html sends it before its bundle loads.
// Also notes each logout and whether the MC watchdog logged the world's sleep with nobody on as a freeze.
// Not part of the game: HARNESS=tgui_rejoin_check.dm tools/keybind_check/run.sh rejoin (2026-12-02, the user's
// "sometimes tgui windows don't load when I join, I have to close and reopen the client"). With world param rejoin-restart=1
// the next to last join quits the game and writes data/rejoincheck_restart for its runner to start a new one.

/// Joins in all: world param rejoin-joins=N, 5 if not given
#define TR_JOINS (text2num(world.params["rejoin-joins"]) || 5)
/// A page that hasn't drawn by then is stuck
#define TR_DRAW_WAIT (20 SECONDS)

GLOBAL_VAR_INIT(tr_join, 0)
GLOBAL_VAR_INIT(tr_login, 0)
GLOBAL_LIST_EMPTY(tr_probes)
GLOBAL_LIST_EMPTY(tr_results)

/datum/preferences/save_preferences()
	return FALSE

/datum/preferences/save_character()
	return FALSE

/proc/kc_log(text)
	text2file(text, "data/keycheck.txt")

/client/New()
	GLOB.tr_login = REALTIMEOFDAY
	GLOB.tr_join++
	var/join = GLOB.tr_join
	. = ..()
	if(.)
		spawn(1)
			tr_check_join(src, join)

/client/Destroy()
	var/left = REALTIMEOFDAY
	. = ..()
	kc_log("  logout at [left] ([length(GLOB.clients)] clients left, world.sleep_offline reads [world.sleep_offline])")

/client/Topic(href, href_list, hsrc)
	if(href_list["trprobe"])
		GLOB.tr_probes[href_list["trprobe"]] = href_list["value"]
		return
	if(href_list["tgui_pool"]) // what pooled pages say (seen only with this file included after tgui_pool.dm)
		var/datum/tgui_pool_window/W = tgui_pool?.find(href_list["tgui_pool"])
		kc_log("  pool page [href_list["tgui_pool"]] says [href_list["ready"] ? "ready" : (href_list["mounted"] ? "mounted" : "spent")] (this connection's: [W ? "yes, state [W.state]" : "no"])")
	return ..()

/// Asks a page what it has. Its answer lands in GLOB.tr_probes[key] (no answer: the page can't run script yet)
/proc/tr_probe(client/C, target, key)
	GLOB.tr_probes -= key
	var/js = {"(function () { var r = document.getElementById('react-root'); var got = performance.getEntriesByType('resource').map(function (e) { return e.name.split('/').pop() + '@' + Math.round(e.responseEnd); }).join(' '); var s = 'rs=' + document.readyState + ' root=' + (r ? r.childElementCount : -1) + ' bundle=' + (typeof window.hippieMount) + ' t=' + Math.round(performance.now()) + ' got: ' + got; window.chrome.webview.postMessage('byond://?trprobe=KEY&value=' + encodeURIComponent(s)); })();"}
	C << output(url_encode(replacetextEx(js, "KEY", key)), "[target]:eval")

/proc/tr_check_join(client/C, join)
	kc_log("join [join]: login at [GLOB.tr_login]")
	var/datum/tgui/lobby
	var/deadline = world.time + 15 SECONDS
	while(!lobby && world.time < deadline && C)
		if(isnewplayer(C.mob))
			lobby = SStgui.get_open_ui(C.mob, C.mob, "lobby")
		if(!lobby)
			sleep(1)
	if(!C)
		return
	if(!lobby)
		kc_log("join [join]: FAIL no lobby UI in 15 s")
	else
		var/opened = REALTIMEOFDAY
		var/drawn_at
		var/last
		var/n = 0
		var/draw_deadline = world.time + TR_DRAW_WAIT
		while(C && world.time < draw_deadline)
			n++
			var/key = "j[join]_lobby_[n]"
			tr_probe(C, "[lobby.window_id].browser", key)
			sleep(5)
			last = GLOB.tr_probes[key] || "no answer"
			if(findtext(last, "bundle=function") && !findtext(last, "root=0"))
				drawn_at = REALTIMEOFDAY
				break
		if(!C)
			return
		var/pool_line = ""
		for(var/datum/tgui_pool_window/W as anything in C.tgui_pool?.windows)
			var/key = "j[join]_[W.id]"
			tr_probe(C, W.browser_id, key)
			sleep(5)
			pool_line += " [W.id] state [W.state]: [GLOB.tr_probes[key] || "no answer"];"
		if(drawn_at)
			kc_log("join [join]: lobby drawn [(drawn_at - GLOB.tr_login) / 10] s after login (initialized [lobby.initialized]): [last]")
			GLOB.tr_results += "drawn"
		else
			kc_log("join [join]: FAIL lobby NOT drawn [(REALTIMEOFDAY - opened) / 10] s after it opened (initialized [lobby.initialized]): [last]")
			GLOB.tr_results += "stuck"
		kc_log("join [join]: pool:[pool_line]")
	if(join < TR_JOINS)
		// rejoin-restart=1 (a runner that starts the client again when asked): the next to last join closes the game and a new
		// one comes in a few seconds later, as a player does to "fix" it; nobody is on meanwhile, so the world sleeps
		if(join == TR_JOINS - 1 && world.params["rejoin-restart"])
			text2file("restart", "data/rejoincheck_restart")
			winset(C, null, "command=.quit")
		else
			winset(C, null, "command=.reconnect")
		return
	sleep(10)
	var/list/stalls = list()
	for(var/line in world.file2list("[GLOB.log_directory]/runtime.log"))
		if(findtext(line, "stood still"))
			stalls += line
	kc_log("watchdog freeze lines this run: [length(stalls)][length(stalls) ? "\n  [jointext(stalls, "\n  ")]" : ""]")
	kc_log("lobbies: [jointext(GLOB.tr_results, ", ")]")
	sleep(5)
	kc_log("done")
	winset(C, null, "command=.quit")
	sleep(5)
	del(world)

#undef TR_JOINS
#undef TR_DRAW_WAIT
