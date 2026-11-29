// A mutable_appearance's render_source doesn't keep its text alive (seen on 516.1689, 2026-11-29). Set from text made in a proc
// (here "*pool_look_[state]"), it reads back right at first, but once that proc's own reference to the text is gone, later text
// is put in the same slot and render_source reads as that: the next string built, even a world.log line. An overlay made from
// it then shows a render target that doesn't exist, so nothing. Holding the text anywhere else (a list) keeps it right.
// Found porting Paradise's pool look to Hippie (hippiestation/code/modules/pool/pool_water_look.dm get_pool_look_copy()).
// Run: tools/byond_reports/run.sh ma_render_source

/proc/make_copy(state, keep)
	var/static/list/kept = list()
	var/mutable_appearance/copy = new
	var/name = "*source_[state]"
	if(keep)
		kept[name] = TRUE
	copy.render_source = name
	return copy

/world/New()
	world.log << "BYOND [world.byond_version].[world.byond_build]"
	var/list/plain = list(make_copy("a-0-1", FALSE), make_copy("b-0-1", FALSE))
	var/text_made_after = "some|other|text|[rand(1, 9)]"
	var/list/kept = list(make_copy("c-0-1", TRUE), make_copy("d-0-1", TRUE))
	var/bad = 0
	for(var/mutable_appearance/M in plain)
		world.log << "not kept: render_source '[M.render_source]'"
		if(copytext(M.render_source, 1, 9) != "*source_")
			bad++
	for(var/mutable_appearance/M in kept)
		world.log << "kept: render_source '[M.render_source]'"
	world.log << (bad ? "BUG: [bad] of 2 not-kept render_sources changed" : "OK: render_source kept its text")
	world.log << "(unused: [text_made_after])"
	shutdown()
