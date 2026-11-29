"""Turns a graph into what runs: the textures to bake, the planes and the filters on each. The preview and the DM export both
work from this plan, so what the preview shows is what the code does.

Planes come in this order (lowest number first):
  hidden planes: flow maps, displacement maps, mask sources, masks, and layers marked hidden
  the base plane: the effect's turfs themselves (clickable), with the base texture
  the drawn layers, Output's layer1 first
A drawn layer with no filters of its own doesn't get a plane: it's drawn on the plane under it, as an overlay with its blend
mode and alpha, when that plane has no filters either (they'd move or cut it too). Each plane is a full screen pass and the
numbers free for drawn planes are few (Hippie: between lighting v2's dark fill at -50 and the floor), so this matters.
A render source may name a plane drawn later in the frame; BYOND draws render targets as they're needed.
"""
from dataclasses import dataclass, field

from .graph import GraphError
from .nodes import LAYER_SLOTS


@dataclass
class Filter:
    type: str  # displace, alpha, layer, color, bloom, blur, wave
    args: dict
    anim: dict = None  # quad: size goes round with `phase` 0 or 1 a quarter apart; pulse; wave


@dataclass
class Draw:
    """Something drawn on every effect tile on a plane: a texture's pieces, or the rim"""
    tex: str = None  # texture key; None for the rim
    blend: str = "normal"
    alpha: float = 1.0
    rim: bool = False


@dataclass
class Plane:
    key: str
    role: str  # hidden, base, drawn
    draws: list = field(default_factory=list)
    blend: str = "normal"  # the plane's own, onto what's under it
    alpha: float = 1.0
    filters: list = field(default_factory=list)
    number: int = 0

    @property
    def hidden(self):
        return self.role == "hidden"

    @property
    def tex(self):
        return self.draws[0].tex if self.draws else None


@dataclass
class Texture:
    key: str
    node: str
    perpendicular: bool = False  # the flow map turned a quarter


@dataclass
class Plan:
    name: str
    output: object
    textures: dict = field(default_factory=dict)
    planes: list = field(default_factory=list)

    def plane(self, key):
        for p in self.planes:
            if p.key == key:
                return p
        return None

    def rim_plane(self):
        for p in self.planes:
            if any(d.rim for d in p.draws):
                return p
        return None

    def tex(self, node_id, perpendicular=False):
        key = node_id + ("_q" if perpendicular else "")
        if key not in self.textures:
            self.textures[key] = Texture(key, node_id, perpendicular)
        return key


def render_target(plan, plane):
    hidden = "*" if plane.hidden else ""
    return f"{hidden}fx_{plan.name}_{plane.key}"


def build_plan(graph):
    errors = graph.validate()
    if errors:
        raise GraphError("; ".join(errors))
    out = graph.output_node()
    name = out.params["name"]
    plan = Plan(name, out)
    hidden, drawn = [], []

    def hidden_plane(key, tex=None, filters=None):
        p = next((h for h in hidden if h.key == key), None)
        if p is None:
            p = Plane(key, "hidden", [Draw(tex)] if tex else [], filters=filters or [])
            hidden.append(p)
        return p

    def flow_planes(map_node):
        a = hidden_plane(f"flowa_{map_node}", plan.tex(map_node))
        b = hidden_plane(f"flowb_{map_node}", plan.tex(map_node, perpendicular=True))
        return a, b

    def flow_filters(fnode):
        m = graph.input_of(fnode.id, "map")[0]
        a, b = flow_planes(m.id)
        first, second = (b, a) if fnode.params["swap"] else (a, b)
        size, period = fnode.params["size"], fnode.params["period"]
        return [Filter("displace", {"render_source": render_target(plan, first), "size": size},
                       {"kind": "quad", "phase": 0, "amp": size, "period": period}),
                Filter("displace", {"render_source": render_target(plan, second), "size": 0},
                       {"kind": "quad", "phase": 1, "amp": size, "period": period})]

    base_link = graph.input_of(out.id, "base")
    base = Plane("base", "base", [Draw(plan.tex(base_link[0].id))] if base_link else [])
    drawn.append(base)

    def place(plane):
        """A drawn plane, or its draws on the plane under it when neither has filters"""
        under = drawn[-1]
        if not plane.filters and not under.filters and plane.blend == "normal" and plane.alpha >= 1:
            under.draws += plane.draws
            return under
        drawn.append(plane)
        return plane

    used = set()
    for slot in range(1, LAYER_SLOTS + 1):
        link = graph.input_of(out.id, f"layer{slot}")
        if not link:
            continue
        # Walk down the chain to the Layer node, collecting filter nodes (nearest the Layer first)
        chain = []
        node = link[0]
        while node.type != "Layer":
            if node.id in used:
                raise GraphError(f"{node.id} is used by two chains: give each layer its own nodes")
            used.add(node.id)
            chain.append(node)
            node = graph.input_of(node.id, "in")[0]
        if node.id in used:
            raise GraphError(f"{node.id} feeds two Output slots")
        used.add(node.id)
        chain.reverse()
        tex_node = graph.input_of(node.id, "tex")[0]
        lp = node.params
        is_hidden = lp["hidden"]
        if is_hidden or chain:
            # Its own plane: blend and alpha belong to the plane
            plane = Plane(f"l{slot}_{node.id}", "hidden" if is_hidden else "drawn", [Draw(plan.tex(tex_node.id))], lp["blend"], lp["alpha"])
        else:
            # Maybe an overlay on the plane under it: blend and alpha go on the overlay
            plane = Plane(f"l{slot}_{node.id}", "drawn", [Draw(plan.tex(tex_node.id), lp["blend"], lp["alpha"])])
        first_flow = None
        for f in chain:
            p = f.params
            if f.type == "Flow":
                plane.filters += flow_filters(f)
                first_flow = first_flow or f
            elif f.type == "Displace":
                m = graph.input_of(f.id, "map")[0]
                mp = hidden_plane(f"map_{m.id}", plan.tex(m.id))
                anim = {"kind": "pulse", "amp": p["size"], "period": p["pulse"]} if p["pulse"] > 0 else None
                plane.filters.append(Filter("displace", {"render_source": render_target(plan, mp), "size": p["size"]}, anim))
            elif f.type == "Mask":
                m = graph.input_of(f.id, "mask")[0]
                src_filters = []
                if p["flow_with"] == "flow":
                    if first_flow is None:
                        raise GraphError(f"{f.id}: flow_with=flow needs a Flow under it")
                    src_filters = flow_filters(first_flow)
                src_key = f"src_{m.id}" + (f"_{first_flow.id}" if src_filters else "")
                src = hidden_plane(src_key, plan.tex(m.id), src_filters)
                lo, hi = p["low"], max(p["high"], p["low"] + 0.01)
                g = 1 / (hi - lo)
                c = -lo * g
                if p["invert"]:
                    g, c = -g, 1 - c
                mask = hidden_plane(f"mask_{f.id}", None, [
                    Filter("layer", {"render_source": render_target(plan, src)}),
                    Filter("color", {"color": [0, 0, 0, round(g, 4), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, round(c, 4)]}),
                ])
                plane.filters.append(Filter("alpha", {"render_source": render_target(plan, mask)}))
            elif f.type == "Bloom":
                plane.filters.append(Filter("bloom", {"threshold": p["threshold"], "size": p["size"], "offset": p["offset"], "alpha": p["alpha"]}))
            elif f.type == "BlurLayer":
                plane.filters.append(Filter("blur", {"size": p["size"]}))
            elif f.type == "Wave":
                anim = {"kind": "wave", "period": p["period"]} if p["period"] > 0 else None
                plane.filters.append(Filter("wave", {"x": p["x"], "y": p["y"], "size": p["size"], "offset": 0}, anim))
            elif f.type == "Tint":
                plane.filters.append(Filter("color", {"color": tint_matrix(p["color"], p["brightness"], p["saturation"])}))
            else:
                raise GraphError(f"{f.id}: {f.type} can't sit in a layer chain")
        if plane.hidden:
            hidden.append(plane)
        else:
            place(plane)

    if out.params["rim"]:
        # The rim over every layer: on the top plane if that has no filters, else on a plane of its own
        place(Plane("rim", "drawn", [Draw(rim=True)]))
    plan.planes = hidden + drawn
    return plan


def tint_matrix(color, brightness, saturation):
    from .graph import color_rgba
    r, g, b, _ = color_rgba(color)
    s = saturation
    lr, lg, lb = 0.3086 * (1 - s), 0.6094 * (1 - s), 0.0820 * (1 - s)
    m = [[lr + s, lr, lr], [lg, lg + s, lg], [lb, lb, lb + s]]
    out = []
    for row in m:
        out += [round(row[0] * r * brightness, 4), round(row[1] * g * brightness, 4), round(row[2] * b * brightness, 4), 0]
    out += [0, 0, 0, 1, 0, 0, 0, 0]
    return out


def assign_planes(plan, drawn_numbers, hidden_numbers=None):
    """Numbers the planes from two lists of free plane numbers, lowest first: drawn ones (and the base) from `drawn_numbers`,
    hidden ones from `hidden_numbers` (or from the drawn list, if not given). Takes the numbers it uses off the lists.
    Hidden planes are never drawn, so they can sit anywhere, out of the way."""
    drawn = [p for p in plan.planes if not p.hidden]
    hidden = [p for p in plan.planes if p.hidden]
    if hidden_numbers is None:
        hidden_numbers = drawn_numbers
        drawn, hidden = [], plan.planes
    if len(drawn) > len(drawn_numbers):
        raise GraphError(f"not enough free planes: {plan.name} needs {len(drawn)} drawn planes, {len(drawn_numbers)} are left")
    if len(hidden) > len(hidden_numbers):
        raise GraphError(f"not enough free planes: {plan.name} needs {len(hidden)} hidden planes, {len(hidden_numbers)} are left")
    for p in drawn:
        p.number = drawn_numbers.pop(0)
    for p in hidden:
        p.number = hidden_numbers.pop(0)
    return plan


def number_range(low, high):
    return list(range(low, high + 1))
