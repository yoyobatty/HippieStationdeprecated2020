// hippie -- a cycling airlock's console that can't finish its cycle gives it up.
//
// cycleOpen() opens the far door only once the near one is shut and bolted. If somebody lifts the near door's bolts or opens it while
// the console waits (a hack, a multitool, a bot putting a "bolted open" door right), it waited for good: busy, every access button
// press ignored, and whoever was between the doors shut in. A MetaStation Research Director stood in Xenobiology's airlock 760 s that
// way (Bot Shift batch w3a, 2026-11-30). Now a cycle that hasn't finished in 10 seconds is dropped and the buttons work again.

/obj/machinery/doorButtons/airlock_controller
	/// When the cycle now under way began (world.time), 0 when there's none
	var/cycle_began = 0

/obj/machinery/doorButtons/airlock_controller/process()
	if(busy == 4 || busy == 5) //CYCLE_EXTERIOR, CYCLE_INTERIOR (#undef'd at the end of tg's access_controller.dm)
		if(!cycle_began)
			cycle_began = world.time
		else if(world.time > cycle_began + 10 SECONDS && !(stat & NOPOWER))
			cycle_began = 0
			goIdle(TRUE)
			return
	else
		cycle_began = 0
	return ..()
