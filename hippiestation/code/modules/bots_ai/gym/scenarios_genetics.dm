// Bot Gym scenarios for Genetics (goals/genetics.dm).
//
// Layout letters used here: Y a DNA scanner, G its console (placed after the scanner, which it finds next to it as it starts),
// q a monkey.

/datum/bot_scenario/duty/genetics
	duty_type = /datum/bot_duty/geneticist
	job = "Geneticist"
	time_limit = 240 SECONDS

/datum/bot_scenario/duty/genetics/setup()
	for(var/turf/T in markers["Y"])
		place("Y", new /obj/machinery/dna_scannernew(T))
	for(var/turf/T in markers["G"])
		var/obj/machinery/computer/scan_consolenew/C = new(T)
		C.jokerready = world.time + 20 MINUTES //no joker: the pairs are worked out and guessed at
		place("G", C)
	for(var/turf/T in markers["q"])
		place("q", new /mob/living/carbon/monkey(T))

/datum/bot_scenario/duty/genetics/gene
	name = "geneticist works out a gene"
	desc = "A DNA scanner and its console, and a monkey loose in the room. The geneticist puts the monkey in the scanner, makes it a person (only a person carries a gene here) and fills in a gene's hidden letters at the console a click at a time - the half of a pair that shows gives the other away, a pair with both hidden is a guess - and stores the gene once it comes on."
	layout = list(
		"##########",
		"#B.......#",
		"#..YG....#",
		"#.....q..#",
		"##########")

/datum/bot_scenario/duty/genetics/gene/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/computer/scan_consolenew/C = locate() in arena_area
	var/obj/machinery/dna_scannernew/S = locate() in arena_area
	if(!C || !S)
		fail_reason = "the console or the scanner is gone"
		return BOT_GYM_FAIL
	if(!LAZYLEN(C.stored_mutations))
		return BOT_GYM_PENDING
	if(!ishuman(S.occupant))
		fail_reason = "a gene stored with no person in the scanner"
		return BOT_GYM_FAIL
	var/datum/mutation/human/stored = C.stored_mutations[1]
	if(stored.type == RACEMUT)
		fail_reason = "it stored the monkey gene"
		return BOT_GYM_FAIL
	if(world.time - start_time < 10 SECONDS)
		fail_reason = "a gene in [(world.time - start_time) / 10]s: too quick to have been clicked through"
		return BOT_GYM_FAIL
	return BOT_GYM_PASS

/// Bot Shift ev1204 run12: a geneticist that had guessed at every hidden pair of a gene counted through the guesses, fifty a go, four goes and
/// seven minutes, and never spent the console's joker on one, which came ready again on the way (Avery Solano). Here somebody's in the
/// scanner with one gene, two pairs of it hidden and the joker away; once it's all filled in and won't come on, the joker comes ready.
/datum/bot_scenario/duty/genetics/gene/joker_on_a_guess
	name = "genetics: a gene filled in with guesses that won't come on, the joker's spent on a guessed pair once it's ready again"
	desc = "Somebody in the scanner with a single gene, two of its pairs hidden, and no joker. It guesses at both, and the gene won't come on. Then the joker comes ready: it spends it on one of the pairs it guessed, rather than go on counting through every guess."
	time_limit = 90 SECONDS
	layout = list(
		"##########",
		"#B.......#",
		"#..YG....#",
		"##########")
	var/mob/living/carbon/human/subject
	var/gene = /datum/mutation/human/nervousness
	var/joker_freed = FALSE

/datum/bot_scenario/duty/genetics/gene/joker_on_a_guess/post_spawn()
	. = ..()
	var/obj/machinery/dna_scannernew/S = first_placed("Y")
	var/obj/machinery/computer/scan_consolenew/C = first_placed("G")
	// Its own record of what's known, so a gene another arena stores meanwhile isn't one this console knows (taken off SSresearch's list again)
	C.stored_research = new /datum/techweb/specialized
	SSresearch.techwebs -= C.stored_research
	subject = stand_in(get_turf(S), "Sal Dawkins")
	S.open_machine() //built shut, and close_machine() only shuts an open one
	S.close_machine(subject)
	if(S.occupant != subject)
		log_line("SETUP: [subject] didn't go in the scanner")
	var/truth = GET_SEQUENCE(gene)
	var/sequence = truth
	var/hid = 0
	for(var/i in 1 to length(truth) step 2)
		if(hid < 2 && copytext(truth, i, i + 2) != "AT") //not the first guess (bot_gene_pairs), so the first guesses are wrong
			sequence = copytext(sequence, 1, i) + "XX" + copytext(sequence, i + 2)
			hid++
	subject.dna.mutation_index = list()
	subject.dna.mutation_index[gene] = sequence
	log_line("[subject] in the scanner: [sequence] ([truth])")

/datum/bot_scenario/duty/genetics/gene/joker_on_a_guess/check()
	if(bot_lost())
		return BOT_GYM_FAIL
	var/obj/machinery/computer/scan_consolenew/C = first_placed("G")
	if(QDELETED(subject) || QDELETED(C))
		fail_reason = "the console or the person in the scanner is gone"
		return BOT_GYM_FAIL
	if(joker_freed)
		return bot_transcript_said("used the joker on a pair") ? BOT_GYM_PASS : BOT_GYM_PENDING
	if(bot_transcript_said("used the joker"))
		fail_reason = "used the joker while it wasn't ready"
		return BOT_GYM_FAIL
	if(subject.dna.get_mutation(gene) || LAZYLEN(C.stored_mutations))
		fail_reason = "SETUP: the gene came on before the joker was ready, so this proves nothing"
		return BOT_GYM_FAIL
	var/sequence = subject.dna.mutation_index[gene]
	if(sequence && !findtext(sequence, "X"))
		joker_freed = TRUE
		C.jokerready = 0
		log_line("all filled in ([sequence]) and not on: the joker's ready")
	return BOT_GYM_PENDING
