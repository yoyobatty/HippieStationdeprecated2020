/**
  * Stage four loses more energy the bigger it gets: 1 a fire (a fire every 2 s) at 1000, 5 at 1500, 9 at 2000. A particle
  * accelerator on setting 2 feeds it about as much as it loses near 1500, so it holds there instead of creeping into stage
  * five (tg's 10 every eleventh fire let it). A flat 30 every fifth fire (Paradise 6817061ee9, here 2026-11-27) took more than
  * setting 2 feeds, so stage four shrank back to three and grew again. From Paradise (cda45423226).
  */
/obj/singularity/dissipate()
	if(dissipate && current_size == STAGE_FOUR)
		// max(): before check_energy() catches up, energy can be under stage four's 1000 for a fire, which would add energy
		energy -= max(1, round(1 + (energy - 1000) / 125))
		return
	return ..()
