"""The station heat pump plant on the Hippie map, stage 1 (hb3_night/HEAT_PUMP_DESIGN_2026-11-29.md): python tools/mapforge/place_atoms.py
tools/mapforge/plan/heat_pump_plant.py [--apply]. Pictures: python tools/mapforge/plan_overlay.py tools/mapforge/plan/heat_pump_plant.py
(the turbine room; --region 94,83,104,96 for telecomms).

The user's layout (2026-11-29): the plant goes in the turbine/incinerator room, the loops come charged with freon like a real air
conditioner's lines (no canisters anywhere), heat exchangers stay out of common rooms and under the floor, and the telecomms coil is
their own design. Everything new is on piping layer 3, except the plates on distro and waste.

- Turbine room (x145-151, y78-83): the heat pump at (148,80), on plating in a box of hazard stripes, the only thing of the
  plant in sight. Under the floor: waste's plate pair
  at (148,83)/(147,83), off a new manifold at (149,83), and distro's at (148,82)/(147,82), off a new manifold at (149,82).
- Chilled loop (cyan, freon at 80 K): from the waste pair round through the north wall to the door (149,84), down x149 to the heat
  pump's input, and out the door along a 76-tile hidden line (route_pipe.py: in walls and under floors through aft maintenance,
  virology's wall, atmos's north edge, the aft hallway and the forge's south wall) to the telecomms server room's north wall, and the
  user's coil under the server room's floor.
- Condenser loop (orange, freon at 293 K): the heat pump's output, distro's pair, and a line west through the wall to a thermostatic
  valve on the lattice outside (142,80), which mixes the loop with a space radiator (x141-142, y72-79: a ring of heat exchange
  pipes from a T under the valve) when it runs over 300 K.
- Charged by three pipe charge helpers (chilled, condenser, radiator); they fill the networks at round start and go.
"""

C = '/obj/machinery/atmospherics/pipe/simple/cyan/hidden/layer3'
C_MANIFOLD = '/obj/machinery/atmospherics/pipe/manifold/cyan/hidden/layer3'
H = '/obj/machinery/atmospherics/pipe/simple/orange/hidden/layer3'
H_VISIBLE = '/obj/machinery/atmospherics/pipe/simple/orange/visible/layer3'
H_MANIFOLD = '/obj/machinery/atmospherics/pipe/manifold/orange/hidden/layer3'
HE = '/obj/machinery/atmospherics/pipe/heat_exchanging/simple/layer3'
HE_FLOOR = '/obj/machinery/atmospherics/pipe/heat_exchanging/simple/underfloor/layer3'
JUNCTION = '/obj/machinery/atmospherics/pipe/heat_exchanging/junction/layer3'
JUNCTION_FLOOR = '/obj/machinery/atmospherics/pipe/heat_exchanging/junction/underfloor/layer3'
PLATE = '/obj/machinery/atmospherics/components/unary/heat_exchanger/underfloor'
CHARGE = '/obj/effect/mapping_helpers/pipe_charge'
LATTICE = '/obj/structure/lattice'

N, S, E, W = 1, 2, 4, 8
NE, SE, NW, SW = 5, 6, 9, 10

# For tools/mapforge/plan_overlay.py's pictures
TITLE = 'Station heat pump plant: the turbine room'
REGION = (138, 68, 153, 87)
NETWORK_NAMES = {'cyan': 'chilled loop (freon, 80 K)', 'orange': 'condenser loop and radiator (freon)', 'supply': 'distro (air supply)',
                 'scrubbers': 'waste (scrubbers)'}
LABELS = {
    (148, 80): 'heat pump',
    (148, 82): 'distro plate exchanger (under floor)',
    (147, 82): 'condenser plate exchanger (under floor)',
    (148, 83): 'waste plate exchanger (under floor)',
    (147, 83): 'chilled plate exchanger (under floor)',
    (142, 80): 'thermostatic valve, mixes at 300 K',
}

# --- the turbine room ---
# The heat pump stands on bare plating in a box of hazard stripes (the user, 2026-11-29)
TURFS = [(148, 80, '/turf/open/floor/plating', None)]
PLACE = [
    (148, 80, '/obj/machinery/atmospherics/components/binary/heat_pump/layer3', {'dir': W}),   # input east, output west
    (148, 80, '/obj/effect/turf_decal/stripes/box', {}),
    # waste's plates and the chilled loop
    (148, 83, PLATE, {'dir': E}),
    (147, 83, PLATE + '/layer3', {'dir': W}),
    (146, 83, C, {'dir': NE}),
    (146, 84, C, {'dir': SE}),                    # through the north wall to the door
    (147, 84, C, {'dir': E}),
    (148, 84, C, {'dir': E}),
    (149, 84, C_MANIFOLD, {'dir': E}),            # under the door: W, N (out to telecomms), S (down to the heat pump)
    (149, 83, C, {'dir': N}),
    (149, 82, C, {'dir': N}),
    (149, 81, C, {'dir': N}),
    (149, 80, C, {'dir': NW}),                    # into the heat pump's input
    (149, 82, CHARGE, {'piping_layer': 3, 'pressure': 1000, 'temperature': 80}),
    # distro's plates and the condenser loop
    (148, 82, PLATE + '/layer1', {'dir': E}),
    (147, 82, PLATE + '/layer3', {'dir': W}),
    (146, 82, H, {'dir': SE}),
    (146, 81, H_MANIFOLD, {'dir': E}),            # N, S, W (out to the radiator)
    (146, 80, H, {'dir': NE}),
    (147, 80, H, {'dir': E}),                     # from the heat pump's output
    (146, 81, CHARGE, {'piping_layer': 3, 'pressure': 2000}),
    (145, 81, H, {'dir': E}),
    (144, 81, H, {'dir': E}),                     # through the west wall
    (143, 81, H_VISIBLE, {'dir': E}),
    (142, 81, H_VISIBLE, {'dir': SE}),
    # the valve and the radiator, on the lattice outside: a ring from a T under the valve, down x142 and back up x141 into the T
    (142, 80, '/obj/machinery/atmospherics/components/binary/thermostatic_valve/layer3', {'dir': S, 'setpoint': 300}),
    (142, 79, '/obj/machinery/atmospherics/pipe/manifold/orange/visible/layer3', {'dir': E}),   # N (the valve), S, W
    (142, 78, JUNCTION, {'dir': S}),
    (141, 78, JUNCTION, {'dir': S}),
    (141, 79, H_VISIBLE, {'dir': SE}),            # back into the T
] + [(142, y, HE, {'dir': N}) for y in range(73, 78)] + [
    (142, 72, HE, {'dir': NW}),
    (141, 72, HE, {'dir': NE}),
] + [(141, y, HE, {'dir': N}) for y in range(73, 78)] + [
    (142, 75, CHARGE, {'piping_layer': 3, 'pressure': 2000}),
] + [(x, y, LATTICE, {}) for x, y in [(141, 72), (141, 73), (141, 74), (141, 75), (141, 76), (141, 78), (141, 79), (142, 72), (142, 73),
                                     (142, 74), (142, 75), (142, 76), (142, 78), (142, 79)]]

# --- the chilled line, the door (149,84) to the telecomms server room's north wall (route_pipe.py) ---
CHILLED_LINE = [
    (149, 85, 1), (149, 86, 1), (149, 87, 1), (149, 88, 10), (148, 88, 5), (148, 89, 1), (148, 90, 10), (147, 90, 5),
    (147, 91, 1), (147, 92, 1), (147, 93, 1), (147, 94, 1), (147, 95, 1), (147, 96, 1), (147, 97, 1), (147, 98, 1), (147, 99, 1),
    (147, 100, 1), (147, 101, 10), (146, 101, 4), (145, 101, 5), (145, 102, 1), (145, 103, 10), (144, 103, 4), (143, 103, 4),
    (142, 103, 4), (141, 103, 4), (140, 103, 4), (139, 103, 4), (138, 103, 4), (137, 103, 4), (136, 103, 4), (135, 103, 4),
    (134, 103, 4), (133, 103, 4), (132, 103, 4), (131, 103, 4), (130, 103, 4), (129, 103, 4), (128, 103, 6), (128, 102, 9),
    (127, 102, 4), (126, 102, 4), (125, 102, 4), (124, 102, 4), (123, 102, 4), (122, 102, 4), (121, 102, 4), (120, 102, 4),
    (119, 102, 4), (118, 102, 4), (117, 102, 4), (116, 102, 4), (115, 102, 4), (114, 102, 4), (113, 102, 4), (112, 102, 6),
    (112, 101, 1), (112, 100, 1), (112, 99, 1), (112, 98, 9), (111, 98, 6), (111, 97, 1), (111, 96, 9), (110, 96, 4),
    (109, 96, 4), (108, 96, 4), (107, 96, 4), (106, 96, 4), (105, 96, 4), (104, 96, 4), (103, 96, 4), (102, 96, 4), (101, 96, 4),
    (100, 96, 6), (100, 95, 1),
]
PLACE += [(x, y, C, {'dir': d}) for x, y, d in CHILLED_LINE]

# --- telecomms: the wall row the line comes down to, and the user's coil under the server room's floor ---
PLACE += [
    (100, 94, C_MANIFOLD, {'dir': S}),            # N (the line), E, W
] + [(x, 94, C, {'dir': E}) for x in (98, 99, 101, 102)] + [
    (97, 94, C, {'dir': SE}),
    (103, 94, C, {'dir': SW}),
    (97, 93, JUNCTION_FLOOR, {'dir': S}),
    (103, 93, JUNCTION_FLOOR, {'dir': S}),
]
# Their design: down and up every column between the racks, with lobes into x103 at the top and bottom that keep clear of the windows
# and door at y88-90; one run from the junction at (97,93) to the one at (103,93).
COIL = [(97, y, N) for y in range(86, 93)] + [(97, 85, NE), (98, 85, NW)] + [(98, y, N) for y in range(86, 93)] + [
    (98, 93, SE), (99, 93, SW)] + [(99, y, N) for y in range(86, 93)] + [(99, 85, NE), (100, 85, NW)] + [
    (100, y, N) for y in range(86, 93)] + [(100, 93, SE), (101, 93, SW)] + [(101, y, N) for y in range(86, 93)] + [
    (101, 85, NE), (102, 85, E), (103, 85, NW), (103, 86, N), (103, 87, SW), (102, 87, NE)] + [
    (102, y, N) for y in range(88, 91)] + [(102, 91, SE), (103, 91, NW), (103, 92, N)]
PLACE += [(x, y, HE_FLOOR, {'dir': d}) for x, y, d in COIL]

REPLACE = [
    (149, 83, '/obj/machinery/atmospherics/pipe/simple/scrubbers/hidden', '/obj/machinery/atmospherics/pipe/manifold/scrubbers/hidden', {'dir': E}),
    (149, 82, '/obj/machinery/atmospherics/pipe/simple/supply/hidden/layer1', '/obj/machinery/atmospherics/pipe/manifold/supply/hidden/layer1', {'dir': E}),
]
