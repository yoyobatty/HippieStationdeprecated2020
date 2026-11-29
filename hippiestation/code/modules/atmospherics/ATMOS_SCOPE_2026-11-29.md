# Atmospherics: how ours works, how a real station does it, and upgrades (2026-11-29)

You asked for a survey of the Atmos department and the station's air and gas systems, and elaborate upgrades in the spirit of a real station: big holding tanks, sensors, computers, actuators, servers, valves and pumps. I surveyed the code (`code/modules/atmospherics`, Hippie's `hippiestation/code/modules/atmospherics`, the Rust engine in `tools/atmos_engine`) and counted what's on the Hippie map (`hippiestation.dmm`).

## 1. How ours works now

**The physical plant (Hippie map, counted):**
- **Storage:** eight 3×3 gas chambers on special floor tiles: N2, O2, air, CO2, plasma, N2O, a mix chamber and a vacuum chamber. There are no gas miners, so what's in a chamber at round start is all there is.
- **The distro loop** (vents) and **the waste loop** (scrubbers): 235 vents, 206 scrubbers. The air chamber and mixers feed distro. Waste goes through 12 filters back to the chambers or out to space.
- **In the Atmospherics room:** 27 of the station's 63 pumps, 6 of 12 filters, 2 of 4 mixers, 8 of 16 injectors, 28 of 72 meters, 19 of 71 canisters, 17 of 66 connectors, and 2 of 12 thermomachines.
- **What's in the code but not on the map:** passive gates (pressure regulators: 0) and volume pumps (0). 116 heat-exchange pipes and 13 pressure tanks are elsewhere, around the engine and the toxins lab.

**Control and sensing:**
- **Air alarms (145):** each controls the vents and scrubbers in its own room over radio. Modes: scrubbing, venting, panic siphon, replacement, refill, contaminated, siphon, off (flood when emagged). Thresholds are per gas, set at the alarm.
- **Gas sensors (9):** one per chamber, plus the incinerator. They report to **atmos control computers (9)**, one per chamber, each with that chamber's injector and output.
- **Atmos alert computers (3)** and the station alert console collect alarms.
- **That's all the sensing.** Distro and waste have meters (72) you read by standing next to them. Nothing records history, nothing sees the whole network, and nothing acts on its own beyond one room's alarm.

**The simulation:**
- **Tiles:** LINDA (tg's tile air sharing) runs natively in Rust (`hippie_atmos.dll`, `tile_engine.dm`). Same maths, far faster. Heat through walls runs every few ticks (`superconduct_cadence.dm`).
- **Pipes:** networks are evened out natively too (`pipe_engine.dm`). Pipes can rupture (`pipe_rupture.dm`). A shut door shares air with one side (`door_seals.dm`).
- **Gases (14):** O2, N2, CO2, plasma, water vapor, hyper-noblium, N2O, nitryl, tritium, BZ, stimulum, pluoxium, miasma, and Hippie's freon.
- **Reactions:** fires (plasma, tritium), fusion (tg's and Hippie's), freon, and the formation reactions (nitryl, BZ, stimulum, noblium). Some run natively (`reactions.rs`).
- **Adding a gas:** the engine takes the gas list from DM, so a new gas is mostly DM work. It needs a registration and room in the reaction bitmask (one bit per gas).

## 2. How a real station does it (ISS life support, ECLSS)

The ISS keeps a sea-level atmosphere (101.3 kPa, 21% O2, N2 balance, CO2 kept to a few mmHg, 18-27 °C, 25-75% humidity) with layered subsystems:

| Function | Real system | What it does |
|---|---|---|
| Oxygen | Oxygen Generation System (electrolysis), plus high-pressure O2 tanks and resupply | Splits water into O2 (to the cabin) and H2 |
| CO2 removal | Carbon Dioxide Removal Assembly (zeolite beds that swap between absorbing and baking out) | Pulls CO2 out of the cabin |
| CO2 reduction | Sabatier reactor | CO2 + 4 H2 → CH4 + 2 H2O: water back, methane vented |
| Trace gases | Trace Contaminant Control (charcoal beds, catalytic oxidizer) | Removes ammonia, CO and solvents |
| Sensing | Major Constituent Analyzer: one mass spectrometer that samples every module in turn | O2, N2, CO2, H2, CH4 and H2O, station-wide |
| Pressure | Pressure Control Assembly | Adds N2/O2 from tanks to hold pressure; relief valves; venting and repressurizing modules |
| Mixing | Inter-module ventilation (fans and valves between modules) | Stops CO2 pockets: crews have suffocated in dead air near their bunks |
| Heat | Internal water loops, cold plates, ammonia loops, radiators | Moves heat from equipment to space |
| Water | Condensing heat exchangers, urine processor, water processor | Humidity becomes drinking water (about 90% reclaimed) |
| Fire | Smoke detectors in every rack, CO2 and water-mist extinguishers, breathing masks | Power down ventilation, isolate the module, fight the fire |
| Leaks | Pressure-decay monitoring, closing hatches to isolate segments, ultrasonic leak locators | Find the leaking segment and seal it |
| Alarms | Caution and Warning, in four tiers: Emergency (fire, rapid depressurization, toxic air), Warning, Caution, Advisory | Each with a procedure the crew follows |
| Upkeep | Orbital replacement units, filter and bed swaps, consumables tracked | Planned maintenance is a large share of crew time |
| Data | Telemetry to the ground; flight controllers watch trends | Problems are spotted on trend lines before they become alarms |

What it has that ours doesn't: **production instead of finite stock** (electrolysis, Sabatier), **station-wide sensing with history**, **automatic actuation** (pressure control, isolating a segment), **graded alarms with procedures**, **consumables that wear out**, and **thermal control as its own loop**.

## 3. Upgrades

Each item: what it is, what it stands for in a real station, how it would work in game, effort (S/M/L/XL, as in the other scopes), and what the bot crew does with it. Atmos techs are idle 52% of a shift.

### A. Sensing, computers and servers

1. **Atmos telemetry server and the SCADA console** (Major Constituent Analyzer plus flight control). L.
   - A server rack in Atmospherics samples every gas sensor, pipe sensor and meter a few times a minute and keeps history: a ring buffer, an hour per point.
   - A console shows the whole distro and waste network as a schematic (tgui-next): pressure, temperature and composition at each point, pump and valve states, chamber contents, and trend graphs.
   - Damage or depower the server and the console goes blind.
   - *Bots:* atmos techs read it on their rounds; anomalies they see become goals ("waste loop pressure rising, check the filters").
2. **Pipe sensors and flow meters** (the analyzers' sample points). S-M.
   - Inline devices on a pipe that report pressure, temperature, composition and flow rate (moles per second through them) to the server.
   - Mapped at every junction of distro and waste, and on each chamber's input and output.
   - *Bots:* engineers fit and calibrate them; a broken one shows up on the console.
3. **Room air sensors, separate from air alarms.** S.
   - A small wall sensor reporting the room's air to the server, so the console sees the whole station, not just alarm states.
   - *Bots:* atmos techs walk to a room the console flags before an alarm goes off.
4. **Caution and Warning tiers** (the ISS alarm tiers). M.
   - Alarms graded Emergency (fire, rapid depressurization, toxic air), Warning, Caution, Advisory.
   - Routed to the SCADA console, the atmos alert computers and Engineering's radio, with acknowledge and clear, and a log.
   - Each tier has a procedure the bots follow (below).
   - *Bots:* the procedure is the bot's plan. Emergency: isolate the section, call it in, respond with suits. Caution: go and look.

### B. Actuators and automation

5. **Remote valves and pumps** (motorized valves). M.
   - Digital valves and pumps on the network, controllable from the SCADA console.
   - Map isolation valves where distro and waste branch to each department.
   - *Bots:* an atmos tech closes a branch from the console in an emergency, then walks out to fix it.
6. **Section isolation on a breach** (closing hatches to isolate a segment). M.
   - When a section's pressure drops fast, its distro and waste branch valves close by themselves, so the whole distro loop doesn't vent through one hole. Today one breach drains the station's air supply through the vents.
   - Reopens once the section is sealed and back to pressure.
   - *Bots:* engineers patch the hull, the atmos tech repressurizes and reopens, and the console logs the event.
7. **Pressure regulators and distro control** (the Pressure Control Assembly). M.
   - Passive gates (pressure regulators) are in the code but not on the map; fit them at each branch.
   - A distro controller holds distro at a setpoint with a feedback loop on demand, instead of hand-set pumps.
   - *Bots:* atmos techs tune the setpoint and respond when the controller can't hold it.
8. **Automatic repressurization after a breach.** S-M.
   - A sealed section is refilled from distro or a canister cart, in steps, with an "all clear" when done.
   - The air alarm's refill mode exists; this makes it a procedure across the section.
   - *Bots:* the atmos tech wheels a canister in for a big room and runs the refill.

### C. Production, not finite stock

9. **Electrolyzer and hydrogen** (the Oxygen Generation System). L.
   - Water (from tanks, condensate or a water line) splits into O2 for storage and H2.
   - Hydrogen is a new gas: flammable, with its own fire reaction (DM plus engine registration; see section 1).
   - *Bots:* atmos techs keep the electrolyzer fed, watch H2 storage, and vent or use it.
10. **CO2 recovery: the Sabatier reactor.** M-L.
    - Scrubbed CO2 plus H2 becomes methane (or plasma, for a game twist) and water, reclaimed to the electrolyzer.
    - That closes a loop: air → scrubbers → CO2 → Sabatier → water → electrolyzer → O2.
    - *Bots:* the life-support loop is a standing job: balance it and keep it running.
11. **Gas resupply** (ISS resupply ships). S-M.
    - Since the chambers are finite: Cargo orders gas canisters (or a gas tanker crate), and Atmos pumps them into the chambers through a fill manifold.
    - Rare gases can be sold back. Hippie may already have gas exports; check before porting.
    - *Bots:* Cargo orders when the console shows a chamber low; an atmos tech hauls and fills.
12. **Water recovery and humidity** (condensing heat exchangers). M.
    - Humidity becomes water: condensers pull water vapor out of the waste loop into a water tank (reagents) that feeds the electrolyzer and the station's sinks.
    - *Bots:* atmos techs empty and check the condensers.

### D. Thermal control

13. **The station cooling loop** (internal water loops, radiators). L.
    - A coolant loop with heat exchangers in hot rooms (server rooms, the kitchen, the engine) and radiators to space.
    - Server rooms that overheat slow down: R&D servers already heat up in tg 2020, so tie them in.
    - *Bots:* engineers keep radiators clear and coolant topped up; atmos techs balance the loop.

### E. Safety systems

14. **Fire suppression by room** (smoke detectors and suppressant). M.
    - Smoke detectors separate from fire alarms. A suppression system floods the room with N2 or CO2 (or water mist from a water line) after a warning, so people must leave or put on masks.
    - *Bots:* the evacuate and hold-breath behaviours already exist; extend them. Atmos recharges the suppressant tanks.
15. **Leak detection** (pressure-decay monitoring, ultrasonic locators). M.
    - The server watches each section's pressure decay and flags slow leaks before an alarm.
    - A handheld **leak detector** points to the leak.
    - *Bots:* atmos techs walk the section with the detector, find the cracked pipe or window, and fix it. Hippie already has pipe ruptures.
16. **Medical gas lines** (hospital O2, N2O and vacuum outlets). M.
    - Wall outlets in Surgery and Medbay fed from Atmos: O2 for patients, N2O for anaesthesia.
    - *Bots:* surgeons use the wall line instead of a tank; Atmos keeps it supplied.

### F. Wear and maintenance

17. **Consumables that wear out** (planned maintenance). M.
    - Scrubber filter cartridges that saturate (scrubbing falls off until replaced), pump motors that wear and need servicing, sensors that drift and need calibrating.
    - The console tracks them.
    - *Bots:* this is the atmos tech's daily round: replace cartridges, service pumps, calibrate sensors. It cuts the 52% idle more than anything else here.
18. **Gas orders from other departments.** S-M.
    - A board where departments ask Atmos for a mix: plasma for Toxins, N2O for Medbay, BZ for Xenobiology, freon for the supermatter, O2 canisters for EVA.
    - Some of this exists as radio asks; make it a board on the SCADA console.
    - *Bots:* atmos techs fill the orders and deliver the canisters; other departments ask.

## 4. Order I'd build it in

**Phase 1, sensing and the console (the backbone):** 1 telemetry server and SCADA console, 2 pipe sensors, 3 room sensors, 4 alarm tiers, 17 consumables. This gives atmos techs a console to read and a daily maintenance round. It's mostly new machines and a tgui window; nothing changes in the simulation.

**Phase 2, actuation and safety:** 5 remote valves, 6 section isolation, 7 regulators and distro control, 8 repressurization, 15 leak detection, 14 fire suppression. Breaches stop draining the station, and atmos gets an emergency procedure to run.

**Phase 3, production and thermal:** 11 gas resupply, 9 electrolyzer and hydrogen, 10 Sabatier, 12 water recovery, 13 the cooling loop, 16 medical gas lines, 18 the orders board. A closed life-support loop, as on a real station.

**Costs to watch:**
- **Performance:** SSair is the hottest subsystem; the server's sampling has to stay cheap (a few hundred reads a minute, not per tick).
- **Map work:** sensors, valves and regulators have to be placed across the classic-DMM Hippie map. mapforge and `map_tiles.py` help.
- **UI:** every new window needs tgui-next.
- **Per phase:** each change ships with its bot behaviour and gym scenarios, measured on Atmos idle share and humanness, with an atmos A/B (`tools/atmos_bench`) to catch slowdowns.
