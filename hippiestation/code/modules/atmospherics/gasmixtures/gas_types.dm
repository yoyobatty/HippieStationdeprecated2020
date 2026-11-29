/datum/gas/freon
	id = "freon"
	// The coolant in the station heat pump's loops (atmospherics/machinery/heat_pump.dm): six times nitrogen's heat a mole, the way a
	// refrigerant carries far more heat than air. It was 2,000,000 (a hundred thousand times nitrogen's), with no use, and a loop of it
	// would have held whatever temperature it started at for the whole round, the heat pump moving it by nothing (the user, 2026-11-29).
	specific_heat = 120
	name = "Freon"
	gas_overlay = "freon"
	moles_visible = MOLES_GAS_VISIBLE
	fusion_power = -20
	rarity = 500
