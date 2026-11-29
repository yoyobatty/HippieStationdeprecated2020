"""Builds the tech demo graphs (demos/*.fxg.json). Also an example of making a graph from Python instead of the editor.

    python demos/build_demos.py        (from tools/fxgraph)
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from fxgraph import Graph  # noqa: E402


def chain(g, *pairs):
    """Links node outputs to node inputs: chain(g, (a, "out", b, "in"), ...)"""
    for src, sp, dst, dp in pairs:
        g.connect(src.id, sp, dst.id, dp)


def layer(g, tex, x, y, **params):
    L = g.add("Layer", (x, y), **params)
    g.connect(tex.id, "out", L.id, "tex")
    return L


def plasma_pool():
    """A pool of liquid plasma: violet swirling slowly, hot cyan veins flowing the other way, a web of light where it's hottest,
    glints. Glows in the dark and lights the room purple."""
    g = Graph("Plasma pool")
    g.settings.update(period=4, frames=16, frame_delay=1, preview_shape="pool", preview_ambient=0.25)
    flow = g.add("FlowMap", (40, 360), scale=0.5, seed=7)
    body = g.add("Noise", (40, 40), style="fbm", scale=0.6, octaves=4, contrast=1.3, seed=11, animate=False)
    body_c = g.add("ColorRamp", (260, 40), stops="0:#12022AFF,0.45:#4B137FFF,0.75:#9A2BD8FF,1:#F08CFFFF")
    chain(g, (body, "out", body_c, "in"))
    L1 = layer(g, body_c, 480, 40)
    F1 = g.add("Flow", (700, 40), size=6, period=8)
    chain(g, (L1, "out", F1, "in"), (flow, "out", F1, "map"))

    veins = g.add("Noise", (40, 180), style="ridged", scale=0.7, octaves=4, contrast=1.3, seed=23, animate=False)
    veins_l = g.add("Levels", (260, 180), low=0.8, high=1.0)
    veins_c = g.add("ColorRamp", (480, 180), stops="0:#00000000,0.5:#3A6CFF50,1:#8FF0FFC0")
    chain(g, (veins, "out", veins_l, "in"), (veins_l, "out", veins_c, "in"))
    L2 = layer(g, veins_c, 700, 180, blend="add")
    F2 = g.add("Flow", (920, 180), size=9, period=11, swap=True)
    chain(g, (L2, "out", F2, "in"), (flow, "out", F2, "map"))

    web = g.add("Caustics", (40, 520), cells=2, width=1.1, wobble=0.22, seed=5)
    web_c = g.add("ColorRamp", (260, 520), stops="0:#00000000,1:#E9C8FFC8")
    chain(g, (web, "out", web_c, "in"))
    L3 = layer(g, web_c, 480, 520, blend="add")
    M3 = g.add("Mask", (700, 520), low=0.45, high=0.7)
    chain(g, (L3, "out", M3, "in"), (body, "out", M3, "mask"))

    glints = g.add("Glints", (40, 680), count=3, size=1.1, length=0.2, seed=3)
    L4 = layer(g, glints, 480, 680, blend="add")
    B4 = g.add("Bloom", (700, 680), threshold="#404040FF", size=1.5, offset=0.5, alpha=160)
    chain(g, (L4, "out", B4, "in"))

    out = g.add("Output", (1160, 300), name="plasma_pool", turf_name="liquid plasma", emissive=True, glow_color="#C070FFFF",
                light_range=3, light_power=1.1, light_color="#A050FFFF", rim=True, rim_color="#1A0030D0", rim_width=5)
    chain(g, (F1, "out", out, "layer1"), (F2, "out", out, "layer2"), (M3, "out", out, "layer3"), (B4, "out", out, "layer4"))
    return g


def hologram_floor():
    """A hard-light floor: a glowing cyan grid, scanlines rolling up it, a data shimmer drifting across, a gentle wave."""
    g = Graph("Hologram floor")
    g.settings.update(period=2, frames=16, frame_delay=1, preview_shape="pool", preview_ambient=0.2)
    base = g.add("Solid", (40, 40), color="#03121CFF")
    grid = g.add("Grid", (40, 160), cells=1, width=0.8, glow=2.0)
    grid_c = g.add("ColorRamp", (260, 160), stops="0:#00000000,0.5:#0F7FA0A0,1:#9CF6FFFF")
    chain(g, (grid, "out", grid_c, "in"))
    L1 = layer(g, grid_c, 480, 160, blend="add")
    W1 = g.add("Wave", (700, 160), x=0, y=48, size=0.7, period=3)
    B1 = g.add("Bloom", (920, 160), threshold="#303030FF", size=1.6, offset=0.6, alpha=170)
    chain(g, (L1, "out", W1, "in"), (W1, "out", B1, "in"))

    scan = g.add("Scanlines", (40, 320), spacing=4, speed=2, softness=0.2)
    scan_c = g.add("ColorRamp", (260, 320), stops="0:#00000000,1:#47E3FFA0")
    chain(g, (scan, "out", scan_c, "in"))
    L2 = layer(g, scan_c, 480, 320, blend="add")

    shimmer = g.add("Noise", (40, 480), style="fbm", scale=1.5, octaves=3, contrast=2.2, drift_x=1, seed=8)
    shimmer_l = g.add("Levels", (260, 480), low=0.6, high=1.0)
    shimmer_c = g.add("ColorRamp", (480, 480), stops="0:#00000000,1:#B8FFFF70")
    chain(g, (shimmer, "out", shimmer_l, "in"), (shimmer_l, "out", shimmer_c, "in"))
    L3 = layer(g, shimmer_c, 700, 480, blend="add")

    out = g.add("Output", (1160, 240), name="hologram_floor", turf_name="hard-light floor", emissive=True, glow_color="#40D8FFFF",
                light_range=2, light_power=0.7, light_color="#40D8FFFF", rim=True, rim_color="#000000A0", rim_width=4,
                min_graphics="medium")
    chain(g, (base, "out", out, "base"), (B1, "out", out, "layer1"), (L2, "out", out, "layer2"), (L3, "out", out, "layer3"))
    return g


def toxic_sludge():
    """A slow green sludge: a murky body flowing, a scum of crust where it's coolest, bubbles rising and popping."""
    g = Graph("Toxic sludge")
    g.settings.update(period=4, frames=24, frame_delay=1, preview_shape="river", preview_ambient=0.55)
    flow = g.add("FlowMap", (40, 380), scale=0.4, seed=19)
    body = g.add("Noise", (40, 40), style="fbm", scale=0.8, octaves=5, contrast=1.2, seed=31, animate=False)
    body_c = g.add("ColorRamp", (260, 40), stops="0:#1B2405FF,0.5:#4C6B0EFF,0.85:#8FD61FFF,1:#D9FF6BFF")
    chain(g, (body, "out", body_c, "in"))
    L1 = layer(g, body_c, 480, 40)
    F1 = g.add("Flow", (700, 40), size=4, period=12)
    chain(g, (L1, "out", F1, "in"), (flow, "out", F1, "map"))

    scum = g.add("Noise", (40, 200), style="cells", scale=1.5, contrast=1.0, seed=4, animate=False)
    scum_c = g.add("ColorRamp", (260, 200), stops="0:#2A2310FF,0.6:#4A3F1CFF,1:#6E6232FF")
    chain(g, (scum, "out", scum_c, "in"))
    L2 = layer(g, scum_c, 480, 200)
    F2 = g.add("Flow", (700, 200), size=4, period=12)
    M2 = g.add("Mask", (920, 200), low=0.3, high=0.38, invert=True, flow_with="flow")
    chain(g, (L2, "out", F2, "in"), (flow, "out", F2, "map"), (F2, "out", M2, "in"), (body, "out", M2, "mask"))

    bubbles = g.add("Bubbles", (40, 540), count=2, size=4.5, seed=12)
    bubbles_c = g.add("ColorRamp", (260, 540), stops="0:#00000000,0.4:#7DBF2AB0,1:#F4FFB8FF")
    chain(g, (bubbles, "out", bubbles_c, "in"))
    L3 = layer(g, bubbles_c, 480, 540)

    out = g.add("Output", (1160, 240), name="toxic_sludge", turf_name="toxic sludge", emissive=False,
                light_range=2, light_power=0.5, light_color="#9CFF3AFF", rim=True, rim_color="#0D1200C8", rim_width=6)
    chain(g, (F1, "out", out, "layer1"), (M2, "out", out, "layer2"), (L3, "out", out, "layer3"))
    return g


def void_floor():
    """A floor that opens onto deep space: two nebulae drifting past each other, bent by a slow gravitational pulse, and
    twinkling stars."""
    g = Graph("Void floor")
    g.settings.update(period=8, frames=24, frame_delay=1, preview_shape="room", preview_ambient=0.3)
    base = g.add("Solid", (40, 40), color="#020208FF")
    lens = g.add("FlowMap", (40, 520), scale=0.3, seed=2)

    neb1 = g.add("Noise", (40, 160), style="fbm", scale=0.3, octaves=5, contrast=1.4, seed=40, animate=False)
    neb1_c = g.add("ColorRamp", (260, 160), stops="0:#00000000,0.15:#00000000,0.4:#5A24C890,0.7:#D050C0E0,1:#FFC0F0FF")
    chain(g, (neb1, "out", neb1_c, "in"))
    L1 = layer(g, neb1_c, 480, 160, blend="add")
    D1 = g.add("Displace", (700, 160), size=8, pulse=6)
    chain(g, (L1, "out", D1, "in"), (lens, "out", D1, "map"))

    neb2 = g.add("Noise", (40, 320), style="fbm", scale=0.45, octaves=4, contrast=1.6, seed=77, animate=False)
    neb2_c = g.add("ColorRamp", (260, 320), stops="0:#00000000,0.5:#00000000,0.8:#0E6E8AA0,1:#7BF0FFE0")
    chain(g, (neb2, "out", neb2_c, "in"))
    L2 = layer(g, neb2_c, 480, 320, blend="add", alpha=0.85)
    F2 = g.add("Flow", (700, 320), size=10, period=20, swap=True)
    chain(g, (L2, "out", F2, "in"), (lens, "out", F2, "map"))

    stars = g.add("Glints", (40, 680), count=4, size=0.6, length=0.7, cross=False, seed=9)
    L3 = layer(g, stars, 480, 680, blend="add")
    big = g.add("Glints", (40, 820), count=1, size=1.3, length=0.35, cross=True, seed=21)
    big_c = g.add("ColorRamp", (260, 820), stops="0:#00000000,1:#FFF4D8FF")
    chain(g, (big, "out", big_c, "in"))
    L4 = layer(g, big_c, 480, 820, blend="add")
    B4 = g.add("Bloom", (700, 820), threshold="#505050FF", size=2, offset=1, alpha=200)
    chain(g, (L4, "out", B4, "in"))

    out = g.add("Output", (1160, 380), name="void_floor", turf_name="window to the void", emissive=True, glow_color="#5A3CB0FF",
                light_range=2, light_power=0.6, light_color="#7A5CFFFF", rim=True, rim_color="#8A6CFF90", rim_width=3)
    chain(g, (base, "out", out, "base"), (D1, "out", out, "layer1"), (F2, "out", out, "layer2"), (L3, "out", out, "layer3"),
          (B4, "out", out, "layer4"))
    return g


DEMOS = {"plasma_pool": plasma_pool, "hologram_floor": hologram_floor, "toxic_sludge": toxic_sludge, "void_floor": void_floor}


if __name__ == "__main__":
    for name, make in DEMOS.items():
        g = make()
        errors = g.validate()
        assert not errors, errors
        path = os.path.join(HERE, f"{name}.fxg.json")
        g.save(path)
        print(path, "planes/filters:", g.cost())
