// Lua in testkit servers (2026-12-02): "lua" runs a Luau script in the live server, so logic can be tried without a rebuild. It uses
// tg's dreamluau.dll (release 0.1.2, in the repo root; -params "lua-lib=<path>" for another). Only testkit builds include this file:
// the game never loads dreamluau, and the scripts go through no admin checks.
//
// One Luau state a server, kept between commands: a script can define functions a later one calls. print() goes into the answer.
//
// What works on BYOND 516.1689 (checked 2026-12-02): numbers, text, tables, dm.global_procs.<name>(...), reading and writing a datum's
// vars (thing.size, thing.size = 4), errors. Two gaps in dreamluau 0.1.2 on this build:
//  - thing:proc(...) crashes dd.exe (inside dreamluau's own lookup of the object's procs). The var wrapper below keeps that lookup
//    from running, so thing:proc() is an error ("missing method"), not a crash. Call procs on things with
//    dm.global_procs.tk_call(thing, "proc", ...) instead.
//  - dm.world.vars.x gives "Unknown internal BYOND error"; dm.world.x goes through the wrapper and works.
// A script that sleeps (sleep()) comes back "sleep" and isn't woken: test scripts run to their end. ms= caps a script's time
// (5000 by default), so an endless loop comes back as an error.

/datum/testkit
	/// dreamluau's handle for this server's state, made on the first "lua"
	var/lua_state
	/// What print() said during the script running now
	var/list/lua_printed

/datum/testkit/proc/lua_lib()
	return world.params["lua-lib"] || "dreamluau.dll"

/// lua {code, ms?} runs a Luau script in this server's state -> {status, printed, returned, message}
/datum/testkit/proc/cmd_lua(list/a)
	var/code = a["code"]
	if(!istext(code) || !length(code))
		CRASH("no code")
	var/lib = lua_lib()
	if(!fexists(lib))
		CRASH("no [lib]")
	if(isnull(lua_state))
		var/id = call_ext(lib, "byond:new_state")()
		if(!isnum(id))
			CRASH("dreamluau new_state: [id]")
		var/list/wrappers = list("set_print_wrapper" = /proc/testkit_lua_print, "set_var_get_wrapper" = /proc/testkit_lua_get_var,
			"set_var_set_wrapper" = /proc/testkit_lua_set_var, "set_object_call_wrapper" = /proc/testkit_lua_object_call)
		for(var/setter in wrappers)
			var/error = call_ext(lib, "byond:[setter]")(wrappers[setter])
			if(!isnull(error))
				CRASH("dreamluau [setter]: [error]")
		lua_state = id
	var/error = call_ext(lib, "byond:set_execution_limit_millis")(text2num("[a["ms"]]") || 5000)
	if(!isnull(error))
		CRASH("dreamluau set_execution_limit_millis: [error]")
	lua_printed = list()
	var/list/result = call_ext(lib, "byond:load")(lua_state, code, "testkit")
	if(!islist(result))
		CRASH("dreamluau load: [result]")
	return list("status" = result["status"], "printed" = lua_printed, "returned" = out(result["return_values"], 3), "message" = result["message"])

/datum/testkit/proc/lua_note_print(list/arguments)
	var/list/parts = list()
	for(var/x in arguments)
		parts += istype(x, /datum) ? "[x] [REF(x)]" : "[x]"
	if(lua_printed)
		lua_printed += jointext(parts, " ")

// dreamluau's wrappers: it calls these instead of reaching into BYOND itself

/proc/testkit_lua_print(state_id, list/arguments)
	GLOB.testkit?.lua_note_print(arguments)

/proc/testkit_lua_get_var(thing, var_name)
	if(thing == world)
		return world.vars[var_name]
	var/datum/D = thing
	return istype(D) && (var_name in D.vars) ? D.vars[var_name] : null

/proc/testkit_lua_set_var(datum/thing, var_name, value)
	if(istype(thing) && (var_name in thing.vars))
		thing.vv_edit_var(var_name, value)

/proc/testkit_lua_object_call(datum/thing, proc_name, list/arguments)
	return call(thing, proc_name)(arglist(arguments))

/// For scripts: thing:proc() crashes dreamluau 0.1.2 on this BYOND build, so dm.global_procs.tk_call(thing, "proc", ...) calls it
/proc/tk_call(datum/thing, proc_name, ...)
	if(!hascall(thing, proc_name))
		CRASH("[thing] has no proc [proc_name]")
	return call(thing, proc_name)(arglist(args.Copy(3)))

/// For scripts: dm.global_procs.tk_new("/obj/item/crowbar", loc, ...) makes one
/proc/tk_new(type_text, ...)
	var/path = text2path("[type_text]")
	if(!path)
		CRASH("no type [type_text]")
	return new path(arglist(args.Copy(2)))

/datum/testkit/New()
	. = ..()
	GLOB.testkit_help["lua"] = "{code, ms?} runs Luau in this server's state (dreamluau): print() and return values come back; call procs on things with dm.global_procs.tk_call(thing, \"proc\", ...), make them with tk_new(\"/type\", loc)"
