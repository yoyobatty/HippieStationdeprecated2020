"""The node types: what each node takes in, gives out and can be set to.

Three kinds of value flow along the links:
  tex    a texture baked offline into the .dmi: an animated RGBA image that repeats every `period` tiles each way
  layer  a plane on the client's screen at runtime, drawing a texture over the effect's tiles, with BYOND filters on it
  effect the finished effect (only the Output node gives one)

Texture nodes cost nothing at runtime: they're pictures. Layer nodes are what the client works on every frame: each layer is a
full screen pass, each filter on it another, so the editor shows a running cost (see graph.Graph.cost()).
"""
from dataclasses import dataclass, field


@dataclass
class Param:
    name: str
    kind: str  # float, int, bool, color, choice, text, stops, matrix
    default: object
    doc: str = ""
    choices: tuple = ()
    lo: float = None
    hi: float = None


@dataclass
class NodeType:
    name: str
    category: str  # Texture, Layer, Output
    doc: str
    inputs: list = field(default_factory=list)  # (port, kind, required)
    outputs: list = field(default_factory=list)  # (port, kind)
    params: list = field(default_factory=list)

    def param(self, name):
        for p in self.params:
            if p.name == name:
                return p
        return None

    def defaults(self):
        return {p.name: p.default for p in self.params}


REGISTRY = {}


def register(t):
    REGISTRY[t.name] = t
    return t


def P(*a, **k):
    return Param(*a, **k)


SEED = P("seed", "int", 1, "Random seed: change it for another pattern of the same kind", lo=0, hi=99999)
ANIMATE = P("animate", "bool", True, "Moves over the graph's frames (off: one still frame, no frames in the .dmi)")

# ---- Textures (baked)

register(NodeType("Noise", "Texture", "Smooth clouds of value noise (fbm), or ridges or blobby cells. Scrolls by `drift` tiles a loop.",
    outputs=[("out", "tex")],
    params=[P("style", "choice", "fbm", "fbm: soft clouds; ridged: sharp creases; cells: rounded blobs", ("fbm", "ridged", "cells")),
            P("scale", "float", 1.0, "Features across one tile (bigger: finer)", lo=0.25, hi=8),
            P("octaves", "int", 4, "Layers of detail", lo=1, hi=7),
            P("contrast", "float", 1.0, "Pushes values away from the middle grey", lo=0.2, hi=4),
            P("drift_x", "int", 0, "Whole periods it scrolls right over one loop", lo=-4, hi=4),
            P("drift_y", "int", 0, "Whole periods it scrolls up over one loop", lo=-4, hi=4),
            SEED, ANIMATE]))

register(NodeType("Caustics", "Texture", "A web of bright lines, the light at the bottom of water. Its cells drift in small circles so it loops.",
    outputs=[("out", "tex")],
    params=[P("cells", "int", 3, "Cells across one tile", lo=1, hi=8),
            P("width", "float", 1.4, "Line width in pixels", lo=0.5, hi=6),
            P("wobble", "float", 0.25, "How far a cell's centre moves over a loop, in cells", lo=0, hi=0.5),
            SEED, ANIMATE]))

register(NodeType("FlowMap", "Texture", "A displacement map for the Flow node: red pushes sideways, green up and down, mid grey not at all. "
    "Made from the curl of noise, so what it moves swirls instead of piling up.",
    outputs=[("out", "tex")],
    params=[P("scale", "float", 0.5, "Swirls across one tile", lo=0.1, hi=4), SEED]))

register(NodeType("Glints", "Texture", "Points of light that flash on and off at random over the loop.",
    outputs=[("out", "tex")],
    params=[P("count", "int", 6, "Glints a tile", lo=1, hi=60),
            P("size", "float", 1.2, "Radius in pixels", lo=0.5, hi=4),
            P("length", "float", 0.25, "Share of the loop each one is lit", lo=0.05, hi=1),
            P("cross", "bool", True, "A small cross of light instead of a dot"),
            SEED]))

register(NodeType("Bubbles", "Texture", "Rings that rise to the surface, swell and pop.",
    outputs=[("out", "tex")],
    params=[P("count", "int", 1, "Bubbles a tile per loop", lo=1, hi=12),
            P("size", "float", 3.0, "Radius when it pops, in pixels", lo=1, hi=10),
            SEED]))

register(NodeType("Scanlines", "Texture", "Horizontal bands sliding up the screen, like a hologram.",
    outputs=[("out", "tex")],
    params=[P("spacing", "int", 4, "Pixels between lines", lo=2, hi=32),
            P("speed", "int", 1, "Whole spacings it moves over one loop", lo=0, hi=8),
            P("softness", "float", 0.4, "0: hard lines, 1: a smooth wave", lo=0, hi=1)]))

register(NodeType("Grid", "Texture", "Lines on tile or sub-tile edges.",
    outputs=[("out", "tex")],
    params=[P("cells", "int", 2, "Cells across one tile", lo=1, hi=8),
            P("width", "float", 1.0, "Line width in pixels", lo=0.5, hi=4),
            P("glow", "float", 2.5, "Soft falloff round the lines, in pixels", lo=0, hi=8)]))

register(NodeType("Solid", "Texture", "One colour everywhere.",
    outputs=[("out", "tex")],
    params=[P("color", "color", "#808080FF", "Colour and alpha")]))

register(NodeType("Sprite", "Texture", "A state from an existing .dmi, repeated over the period (its first direction; all its frames).",
    outputs=[("out", "tex")],
    params=[P("dmi", "text", "", "Path to the .dmi, from the repo root"),
            P("state", "text", "", "Icon state")]))

register(NodeType("ColorRamp", "Texture", "Colours a grey texture: each stop is position:colour, dark to bright.",
    inputs=[("in", "tex", True)], outputs=[("out", "tex")],
    params=[P("stops", "stops", "0:#000000FF,1:#FFFFFFFF", "position:#RRGGBBAA, comma separated, positions 0 to 1")]))

register(NodeType("Mix", "Texture", "Two textures together.",
    inputs=[("a", "tex", True), ("b", "tex", True), ("factor", "tex", False)], outputs=[("out", "tex")],
    params=[P("mode", "choice", "mix", "mix: b over a; add, multiply, screen, max, min, difference", ("mix", "add", "multiply", "screen", "max", "min", "difference")),
            P("amount", "float", 1.0, "How much of b (times the factor texture's grey, if it has one)", lo=0, hi=1)]))

register(NodeType("Levels", "Texture", "Brightness of a texture: grey = (grey - low) / (high - low), smoothed; or turned over.",
    inputs=[("in", "tex", True)], outputs=[("out", "tex")],
    params=[P("low", "float", 0.0, "What becomes black", lo=0, hi=1),
            P("high", "float", 1.0, "What becomes white", lo=0, hi=1),
            P("smooth", "bool", True, "S-curve between them instead of a straight line"),
            P("invert", "bool", False, "White becomes black"),
            P("to_alpha", "bool", False, "The result goes into alpha, colour stays")]))

register(NodeType("Blur", "Texture", "Softens a texture (baked, so free at runtime). Wraps round the period.",
    inputs=[("in", "tex", True)], outputs=[("out", "tex")],
    params=[P("radius", "float", 2.0, "Pixels", lo=0.3, hi=16)]))

# ---- Layers (runtime planes)

register(NodeType("Layer", "Layer", "A plane that draws the texture over every tile of the effect. Hidden layers aren't seen: other layers "
    "read them as masks or maps.",
    inputs=[("tex", "tex", True)], outputs=[("out", "layer")],
    params=[P("blend", "choice", "normal", "How it goes onto what's under it", ("normal", "add", "multiply", "subtract")),
            P("alpha", "float", 1.0, "Opacity of the whole plane", lo=0, hi=1),
            P("hidden", "bool", False, "Not drawn: only read by Mask, Flow and Displace")]))

register(NodeType("Flow", "Layer", "Makes the layer flow: two copies of a flow map push it round in a loop, a quarter wave apart, so "
    "it swirls without drifting away. Needs Medium graphics (Hippie) to move.",
    inputs=[("in", "layer", True), ("map", "tex", True)], outputs=[("out", "layer")],
    params=[P("size", "float", 5.0, "Furthest it moves, in pixels", lo=0, hi=40),
            P("period", "float", 7.0, "Seconds for one wave", lo=1, hi=60),
            P("swap", "bool", False, "Uses the two maps the other way round, so it moves unlike another layer on the same maps")]))

register(NodeType("Mask", "Layer", "Shows the layer only where the mask is bright (or dark, inverted): grey of the mask between `low` and "
    "`high` fades it in. The mask is cut on a hidden plane of its own (a threshold on the layer itself would change its colours too).",
    inputs=[("in", "layer", True), ("mask", "tex", True)], outputs=[("out", "layer")],
    params=[P("low", "float", 0.4, "Mask grey where the layer starts to show", lo=0, hi=1),
            P("high", "float", 0.6, "Mask grey where it's fully shown", lo=0, hi=1),
            P("invert", "bool", False, "Shows it where the mask is dark instead"),
            P("flow_with", "choice", "none", "Moves the mask with the layer's own flow (its map must be the first Flow under this node)", ("none", "flow"))]))

register(NodeType("Displace", "Layer", "Bends the layer by a map, like heat haze or a shield's ripple; can pulse.",
    inputs=[("in", "layer", True), ("map", "tex", True)], outputs=[("out", "layer")],
    params=[P("size", "float", 3.0, "Furthest it bends, in pixels", lo=0, hi=40),
            P("pulse", "float", 0.0, "Seconds for the bend to swell and ease (0: steady)", lo=0, hi=30)]))

register(NodeType("Bloom", "Layer", "A glow round the bright parts of the layer.",
    inputs=[("in", "layer", True)], outputs=[("out", "layer")],
    params=[P("threshold", "color", "#606060FF", "Only colours brighter than this glow"),
            P("size", "float", 2.0, "How far the glow reaches, in pixels", lo=0, hi=10),
            P("offset", "float", 1.0, "Grows the glow before blurring", lo=0, hi=6),
            P("alpha", "int", 180, "Strength 0-255", lo=0, hi=255)]))

register(NodeType("BlurLayer", "Layer", "Blurs the whole plane at runtime (one more screen pass). Use Blur on the texture if it needn't move.",
    inputs=[("in", "layer", True)], outputs=[("out", "layer")],
    params=[P("size", "float", 1.0, "Blur size", lo=0, hi=8)]))

register(NodeType("Wave", "Layer", "BYOND's wave filter: a rolling bend across the plane.",
    inputs=[("in", "layer", True)], outputs=[("out", "layer")],
    params=[P("x", "float", 32.0, "Wave direction and length: x part", lo=-256, hi=256),
            P("y", "float", 0.0, "y part", lo=-256, hi=256),
            P("size", "float", 1.0, "How far it bends, in pixels", lo=0, hi=16),
            P("period", "float", 3.0, "Seconds for a wave to pass (0: still)", lo=0, hi=60)]))

register(NodeType("Tint", "Layer", "A colour matrix on the whole plane: multiply by a colour, then brightness and saturation.",
    inputs=[("in", "layer", True)], outputs=[("out", "layer")],
    params=[P("color", "color", "#FFFFFFFF", "Multiplies the colours"),
            P("brightness", "float", 1.0, "", lo=0, hi=4),
            P("saturation", "float", 1.0, "0: grey", lo=0, hi=3)]))

# ---- Output

LAYER_SLOTS = 8

register(NodeType("Output", "Output", "The finished effect: a turf type with these layers over it, bottom (layer1) to top. Lit in the dark "
    "if emissive, with a light of its own. Its planes are only on the screen of players near it.",
    inputs=[("base", "tex", False)] + [(f"layer{i}", "layer", False) for i in range(1, LAYER_SLOTS + 1)],
    outputs=[("effect", "effect")],
    params=[P("name", "text", "my_effect", "Id for the generated code: letters, digits and _ only"),
            P("turf_type", "text", "", "Turf type to make (empty: <turf root>/fx/<name>)"),
            P("turf_name", "text", "strange floor", "In-game name of the turf"),
            P("emissive", "bool", True, "Lit through the dark (lights in its own colours)"),
            P("glow_color", "color", "#FFFFFFFF", "Colour it lights itself with when emissive"),
            P("light_range", "int", 2, "Its light's range in tiles (0: none)", lo=0, hi=8),
            P("light_power", "float", 0.8, "", lo=0, hi=3),
            P("light_color", "color", "#FFFFFFFF", ""),
            P("rim", "bool", True, "A soft dark rim where it meets other turfs"),
            P("rim_color", "color", "#000000B4", "The rim's colour and strength"),
            P("rim_width", "float", 5.0, "Pixels", lo=1, hi=14),
            P("min_graphics", "choice", "medium", "Hippie: lowest graphics setting that gets the flows and waves (Low stays still)", ("low", "medium", "high"))]))


def categories():
    out = {}
    for t in REGISTRY.values():
        out.setdefault(t.category, []).append(t.name)
    return out
