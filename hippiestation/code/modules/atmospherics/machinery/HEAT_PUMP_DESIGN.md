# The station heat pump (2026-11-29)

The station heat pump plant: what the user asked for, the parts, how they join, the build on the Hippie map, what was measured, and the traps found on the way. Code: `heat_pump.dm` (this folder). Map plan: `tools/mapforge/plan/heat_pump_plant.py`. Check: `tools/power_check/heat_pump_check.dm`.

Commits, all on `fast-atmos`:
- `3e45a3b0`, `b442b8ba`: the heat pump core, freon as the coolant, air alarms watching for freon.
- `25ed9818`: the turbine-room plant, the telecomms coil and the pre-charged loops.
- `3a0326ef`: the layer fix, plating with hazard stripes, and the radiator ring.
- `2c684fb6`: the tgui window and the running animation.

## The user's brief and rulings
- **The brief:** a station heat pump takes excess heat (servers, waste, later the engine and the turbine) and puts it into heating distro. Its cold side chills waste gas before it goes back to the tanks. All the plumbing is mapped and working at round start.
- **Thermomachines:** they're a room's air conditioner, not a plant. The heat pump's loops take over room cooling (telecomms first).
- **Coolant:** freon, which had no use. Not a new gas such as ammonia. Its specific heat is now 120 J/K/mol, and air alarms treat it as dangerous.
- **No heat exchangers or coils in common rooms.** Room coils go under the floor, like a refrigerator's, and radiators sit on the closed loop. A first version had exchangers in the forge (construction) room, which looked awkward.
- **Where the plant goes:** the turbine/incinerator room, "the full look for distro and air". A small maintenance room by telecomms was built and then dropped.
- **Charge:** the loops come pre-charged with freon, as a real air conditioner's lines do. There are no freon canisters anywhere.
- **The telecomms coil is the user's own design:** underfloor heat exchange pipes down every column between the racks.
- **The heat pump's tile:** bare plating with hazard stripes round it. It must sit on its pipes' layer and look like it's running whenever it's on, like other pumps. It has a tgui window.

## The parts (`heat_pump.dm`)

| Part | Path | What it does |
|---|---|---|
| Heat pump | `/obj/machinery/atmospherics/components/binary/heat_pump` (`/layer1`, `/layer3`) | Input (node 1, behind its dir) is the chilled loop; output (node 2, on its dir) is the condenser loop. It cools the input toward its setpoint (150 K) and puts that heat, plus the power it uses, into the output. Energy is conserved. It draws up to 30 kW (the limit can go to 200 kW) from its area's APC, at half the Carnot COP: about 0.5 at 150 K, 0.2 at 80 K. Its tgui window (`HeatPump.js`) shows status, heat moved, power and COP, both loops, the setpoint and the power limit. It shows the volume pump's running animation whenever it's on and powered. |
| Thermostatic valve | `/obj/machinery/atmospherics/components/binary/thermostatic_valve` (`/layer1`, `/layer3`) | A mixing valve. While the gas at its input (node 1) is at or above its setpoint (300 K), it swaps 10% of each side's gas every tick, so the condenser loop mixes with its radiator a little at a time. Set it with a multitool. |
| Thermostatic diverter | `/obj/machinery/atmospherics/components/trinary/thermostat` | Inlet gas goes to one outlet at or above its setpoint and to the other below it. It needs a ring and a return pump, so the valve replaced it on the map. It's still in the code. |
| Pipe charge helper | `/obj/effect/mapping_helpers/pipe_charge` (`piping_layer`, `pressure` kPa, `temperature` K, `gas_type`) | Map one on any tile of a loop. Once SSair has built the networks it fills that loop (its pipes and every machine's air on it) with the gas, then deletes itself. |
| Plate heat exchanger | `/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor` (`/layer1`, `/layer3`) | One half of a pair, hidden under an intact floor; a t-ray shows it. The pair evens out its two networks' temperatures every tick. |
| Underfloor HE pipe and junction | `.../heat_exchanging/simple/underfloor` and `.../junction/underfloor` (`/layer3`) | A room coil hidden under the floor. It trades heat with the air of the tile it's on. |

The space radiator uses ordinary HE pipes and junctions (`heat_exchanging/simple/layer3`, `junction/layer3`), as the supermatter's does.

## How they join (forge/atmos.py's rules; `tools/mapforge/place_atoms.py` checks them)
- **Plate pairs** sit back to back in a straight line: pipe, plate, plate, pipe. A plate's partner is the tile behind it (opposite its dir), facing away from it. Give each pair its own two tiles: a plate pairs with any plate behind it, whatever the layer.
- **Machines:**
  - Binary (heat pump, valve): node 1 is behind the dir and node 2 is on it.
  - Trinary: node 1 is behind, node 2 is clockwise, node 3 is on the dir.
- **Heat exchange pipes** join only heat exchange pipes. A junction is HE on the side it faces and plain pipe behind it.
- **A pipe network is one gas mixture,** evened out across all its pipes and machines (`pipe_engine.dm`). Flow order doesn't matter, and a branch or a dead end works as well as a ring. The user still wants rings: no pipe ends left open.
- **Underfloor parts hide only under an intact floor** (tiles, or a wall). On plating they show.

## The build on the Hippie map (stage 1)
- **Turbine room (x145-151, y78-83):**
  - The heat pump sits at (148,80), on plating inside a box of hazard stripes. It's the only part of the plant in sight.
  - Under the plasteel floor: waste's plate pair at (148,83)/(147,83), off a new manifold at (149,83); distro's at (148,82)/(147,82), off a new manifold at (149,82).
- **Chilled loop:** freon, charged at 80 K and 1000 kPa.
  - It runs from the waste pair round through the north wall to the door (149,84), and down x149 to the heat pump's input.
  - Out the door goes a 76-tile hidden line, routed by `tools/mapforge/route_pipe.py`. 67 tiles are in walls or under floors (aft maintenance, virology's wall, Atmos's north edge, the aft hallway, the forge's south wall) and 9 are on maintenance plating.
  - It ends at the telecomms server room's north wall (y94), which feeds both ends of the user's coil: 57 underfloor pipes from a junction at (97,93) to one at (103,93).
- **Condenser loop:** freon, charged at 293 K and 2000 kPa.
  - It runs from the heat pump's output and distro's pair, west through the wall, to the thermostatic valve on the lattice outside (142,80).
  - Past the valve is a ring of heat exchange pipes in space (x141-142, y72-79). It leaves and returns through a T-manifold under the valve, so no pipe ends are open. The radiator is charged at 2000 kPa too.

## Measured (headless on the real map, check runs hp1-hp14, plus real-client checks)
- **Round start:**
  - Every network is joined and charged, with no freon canisters and the helpers gone.
  - The plates and coil are hidden. The valve is shut.
  - The heat pump is drawn on its pipes' layer (0,+5 px on layer 3) and shows its running animation.
  - 0 runtimes.
- **Telecomms:**
  - The room starts at 80 K. Its servers (about 4 kW) warm it about 1 K every 30 s.
  - Forced to 140 K, the user's coil had it at 104 K in 15 s; the earlier 21-pipe coil took 30 s to reach 105 K. The heat goes into the loop's large mass first: the loop went from 80 to 82.6 K.
  - The heat pump runs once the loop passes 150 K. The room then settles at about 170 K, under the 200 K where servers start to add static (`signal_quality.dm`).
- **Power:**
  - At round start the grid had 250 kW available and about 216 kW in use.
  - At 80 K the heat pump would need about 21 kW for the servers' 4 kW (COP 0.19). At 150 K it needs about 8 kW (COP 0.5). Hence the 150 K setpoint and the 30 kW limit.
- **Chilled loop forced to 250 K:** the heat pump moved 60-65 kW on 30 kW (COP about 2.1). The loop is big (15,800 mol in 149 pipes), so it came down slowly: 250 to 240 K in 90 s.
- **Condenser loop forced to 360 K:** the mixing valve had it back at 296-299 K within 15 s, without overshooting. Distro stayed at 293-295 K.
- **Unexplained:** in one run (hp9) about 45 s into the room test, every value SSair drives froze for about 4 minutes: the pump read 0 W and temperatures held exactly. The logs show nothing (no MC messages, 0 runtimes), and it didn't happen in the other runs. Watch for it in live play.

## Traps found on the way
- **Waste is almost a vacuum at round start.** Scrubbers over clean air move next to nothing, so the waste pre-chiller has little to do until scrubbers get busy.
- **Heat exchange pipes have a 20 K dead band.** They trade heat only past a 20 K difference (300 K for junctions), so a coil holds a room within about 20 K of its loop.
- **Idle HE pipes don't wake for their own gas.** Inside the dead band they go idle (`ATMOS_IDLE`, `idle_machines.dm`). They wake when the air above them changes, or at the recheck every 10 ticks, never because the pipe's own gas changed.
- **A plain valve to a cold radiator is a trap.** Merging the two networks at once dumped the shut radiator's 20-90 K gas into the condenser loop. It fell to 223 K and chilled distro by 8 K through its plates. Hence the mixing valve.
- **Layer offsets differ for pipes and machines.** Pipes draw their layer offset into their icon states, while machines shift by pixels (`PIPING_LAYER_SHIFT`). tg's default `shift_underlay_only = TRUE` moves only a machine's pipe stubs, so a layer-3 machine sat off its own pipes. The heat pump and the diverter set it `FALSE`.
- **Mapped canisters on connectors don't connect themselves:** `connect()` needs the port's network, which SSair builds after atoms initialise. That's one reason for the charge helper.
- **The heat pump uses a lot of power.** Chilling to cryogenic temperatures costs most of the grid's headroom at round start (see Power above).

## Tools made for it
- `tools/mapforge/place_atoms.py`: writes a plan of atoms, turfs and areas onto a map and runs a join check.
- `tools/mapforge/route_pipe.py`: finds the cheapest path for a new pipe on a free layer, keeping it hidden where it can.
- `tools/mapforge/plan_overlay.py`: before and after renders, with the plan drawn over them.
- `tools/power_check/heat_pump_check.dm`: the in-engine check (`HARNESS=heat_pump_check.dm tools/power_check/run.sh <label>`).
- `tools/tgui_worktree_build.py`: builds tgui in a worktree without `node_modules`. Read the warning in its docstring.

## Stage 2
- **R&D server room:** its own small plant, or a coil off the chilled loop. Remove its freezer at (171,113).
- **Engine and turbine heat:** plate pairs onto the condenser loop. The turbine is in the plant's own room.
- **Bots:** atmos techs read the heat pump on their rounds.
- **SSair cost:** check it with `tools/atmos_bench`.
