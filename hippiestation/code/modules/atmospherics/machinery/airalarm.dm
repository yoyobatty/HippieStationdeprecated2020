/obj/machinery/airalarm/plasma // ignores plasma good for plasman rooms.
    TLV = list(
        "pressure"                    = new/datum/tlv/no_checks,
        "temperature"                = new/datum/tlv/no_checks,
        /datum/gas/oxygen            = new/datum/tlv/no_checks,
        /datum/gas/nitrogen            = new/datum/tlv/no_checks,
        /datum/gas/carbon_dioxide    = new/datum/tlv/no_checks,
        /datum/gas/miasma            = new/datum/tlv/no_checks,
        /datum/gas/plasma            = new/datum/tlv(16, 19, 135, 140),
        /datum/gas/nitrous_oxide    = new/datum/tlv/no_checks,
        /datum/gas/bz                = new/datum/tlv/no_checks,
        /datum/gas/hypernoblium        = new/datum/tlv/no_checks,
        /datum/gas/water_vapor        = new/datum/tlv/no_checks,
        /datum/gas/tritium            = new/datum/tlv/no_checks,
        /datum/gas/stimulum            = new/datum/tlv/no_checks,
        /datum/gas/nitryl            = new/datum/tlv/no_checks,
        /datum/gas/pluoxium            = new/datum/tlv/no_checks
    )

/// Freon in the room: the heat pump's coolant leaking from a loop (atmospherics/machinery/heat_pump.dm). Dangerous like plasma, except
/// where an alarm ignores plasma (a plasmaman's room), where it ignores freon too. No alarm had a limit for it, so a burst loop went
/// unnoticed.
/obj/machinery/airalarm/Initialize(mapload)
	. = ..()
	if(!(/datum/gas/freon in TLV))
		TLV[/datum/gas/freon] = istype(TLV[/datum/gas/plasma], /datum/tlv/no_checks) ? new /datum/tlv/no_checks : new /datum/tlv/dangerous
