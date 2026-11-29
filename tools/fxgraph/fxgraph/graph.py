"""An effect graph: nodes, the links between their ports, and the graph's settings. Saved as JSON (*.fxg.json)."""
import copy
import json
import re

from .nodes import REGISTRY

SCHEMA = 1

DEFAULT_SETTINGS = {
    "period": 4,        # textures repeat every this many tiles each way
    "frames": 16,       # frames in one loop of an animated texture
    "frame_delay": 1,   # deciseconds a frame (BYOND icon delay)
    "target": "hippie",  # code profile: hippie or paradise (export.py)
    "preview_shape": "pool",  # preview.py SHAPES
    "preview_ambient": 0.35,  # light where nothing lights it, in the preview
    "preview_floor": "#3A3D44",  # the floor round the effect in the preview
}


class GraphError(Exception):
    pass


class Node:
    def __init__(self, node_id, type_name, params=None, pos=(0, 0)):
        if type_name not in REGISTRY:
            raise GraphError(f"unknown node type {type_name}")
        self.id = node_id
        self.type = type_name
        self.params = REGISTRY[type_name].defaults()
        if params:
            for k, v in params.items():
                if k in self.params:
                    self.params[k] = v
        self.pos = (float(pos[0]), float(pos[1]))

    @property
    def spec(self):
        return REGISTRY[self.type]

    def to_json(self):
        return {"id": self.id, "type": self.type, "params": self.params, "pos": list(self.pos)}


class Graph:
    def __init__(self, name="untitled"):
        self.name = name
        self.settings = dict(DEFAULT_SETTINGS)
        self.nodes = {}
        self.links = []  # dicts: from, from_port, to, to_port
        self._next = 1

    # ---- editing

    def add(self, type_name, pos=(0, 0), node_id=None, **params):
        if node_id is None:
            node_id = f"{type_name.lower()}{self._next}"
            while node_id in self.nodes:
                self._next += 1
                node_id = f"{type_name.lower()}{self._next}"
        self._next += 1
        if node_id in self.nodes:
            raise GraphError(f"node id {node_id} taken")
        node = Node(node_id, type_name, params, pos)
        self.nodes[node_id] = node
        return node

    def remove(self, node_id):
        self.nodes.pop(node_id, None)
        self.links = [l for l in self.links if l["from"] != node_id and l["to"] != node_id]

    def connect(self, src, src_port, dst, dst_port):
        """Links an output to an input, replacing what that input had"""
        a, b = self.nodes[src], self.nodes[dst]
        outs = dict(a.spec.outputs)
        ins = {p: k for p, k, _ in b.spec.inputs}
        if src_port not in outs:
            raise GraphError(f"{src} has no output {src_port}")
        if dst_port not in ins:
            raise GraphError(f"{dst} has no input {dst_port}")
        if outs[src_port] != ins[dst_port]:
            raise GraphError(f"{src}.{src_port} gives {outs[src_port]}, {dst}.{dst_port} takes {ins[dst_port]}")
        self.links = [l for l in self.links if not (l["to"] == dst and l["to_port"] == dst_port)]
        link = {"from": src, "from_port": src_port, "to": dst, "to_port": dst_port}
        self.links.append(link)
        if self._cyclic():
            self.links.remove(link)
            raise GraphError("that link would make a loop")
        return link

    def disconnect(self, dst, dst_port):
        self.links = [l for l in self.links if not (l["to"] == dst and l["to_port"] == dst_port)]

    def set_param(self, node_id, name, value):
        node = self.nodes[node_id]
        spec = node.spec.param(name)
        if spec is None:
            raise GraphError(f"{node.type} has no setting {name}")
        node.params[name] = coerce(spec, value)

    # ---- reading

    def input_of(self, node_id, port):
        """(node, output port) linked into this input, or None"""
        for l in self.links:
            if l["to"] == node_id and l["to_port"] == port:
                return self.nodes[l["from"]], l["from_port"]
        return None

    def outputs_of(self, node_id):
        return [l for l in self.links if l["from"] == node_id]

    def output_node(self):
        outs = [n for n in self.nodes.values() if n.type == "Output"]
        return outs[0] if len(outs) == 1 else None

    def _cyclic(self):
        state = {}

        def visit(n):
            if state.get(n) == 1:
                return True
            if state.get(n) == 2:
                return False
            state[n] = 1
            for l in self.links:
                if l["from"] == n and visit(l["to"]):
                    return True
            state[n] = 2
            return False
        return any(visit(n) for n in self.nodes)

    def validate(self):
        """Problems that stop an export, as readable lines (empty: fine)"""
        errors = []
        outs = [n for n in self.nodes.values() if n.type == "Output"]
        if len(outs) != 1:
            errors.append(f"needs exactly one Output node, has {len(outs)}")
        for n in self.nodes.values():
            for port, kind, required in n.spec.inputs:
                if required and not self.input_of(n.id, port):
                    errors.append(f"{n.id} ({n.type}): input '{port}' isn't connected")
        if outs:
            o = outs[0]
            if not re.fullmatch(r"[a-z][a-z0-9_]*", str(o.params["name"])):
                errors.append(f"Output name '{o.params['name']}' must be lower case letters, digits and _, starting with a letter")
            if not any(self.input_of(o.id, f"layer{i}") for i in range(1, 9)):
                errors.append("Output has no layers connected")
        for n in self.nodes.values():
            if n.type == "Sprite" and not n.params["dmi"]:
                errors.append(f"{n.id} (Sprite): no .dmi set")
        p = self.settings.get("period")
        if not isinstance(p, int) or not 1 <= p <= 16:
            errors.append("period must be 1 to 16 tiles")
        f = self.settings.get("frames")
        if not isinstance(f, int) or not 1 <= f <= 64:
            errors.append("frames must be 1 to 64")
        return errors

    def cost(self):
        """Rough runtime cost near the effect: (planes, filter passes)"""
        from .plan import build_plan
        try:
            plan = build_plan(self)
        except Exception:
            return None
        return len(plan.planes), sum(len(p.filters) for p in plan.planes)

    # ---- files

    def to_json(self):
        return {"schema": SCHEMA, "name": self.name, "settings": self.settings,
                "nodes": [n.to_json() for n in self.nodes.values()], "links": copy.deepcopy(self.links)}

    @staticmethod
    def from_json(data):
        if data.get("schema") != SCHEMA:
            raise GraphError(f"unknown file version {data.get('schema')}")
        g = Graph(data.get("name", "untitled"))
        g.settings.update(data.get("settings", {}))
        for nd in data["nodes"]:
            g.add(nd["type"], nd.get("pos", (0, 0)), node_id=nd["id"], **nd.get("params", {}))
        for l in data["links"]:
            g.connect(l["from"], l["from_port"], l["to"], l["to_port"])
        return g

    def save(self, path):
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(self.to_json(), f, indent=1)
            f.write("\n")

    @staticmethod
    def load(path):
        with open(path, encoding="utf-8") as f:
            return Graph.from_json(json.load(f))


def coerce(spec, value):
    """A setting's value as its kind wants it, from text or a number"""
    k = spec.kind
    if k == "float":
        v = float(value)
    elif k == "int":
        v = int(round(float(value)))
    elif k == "bool":
        v = value if isinstance(value, bool) else str(value).strip().lower() in ("1", "true", "yes", "on")
    elif k == "color":
        v = parse_color_text(str(value))
    elif k == "choice":
        v = str(value)
        if v not in spec.choices:
            raise GraphError(f"{spec.name} must be one of {', '.join(spec.choices)}")
    elif k == "stops":
        v = str(value)
        parse_stops(v)
    else:
        v = str(value)
    if k in ("float", "int"):
        if spec.lo is not None and v < spec.lo:
            v = type(v)(spec.lo)
        if spec.hi is not None and v > spec.hi:
            v = type(v)(spec.hi)
    return v


def parse_color_text(text):
    t = text.strip().lstrip("#").upper()
    if re.fullmatch(r"[0-9A-F]{3,4}", t):  # #RGB and #RGBA, as in CSS
        t = "".join(ch * 2 for ch in t)
    if not re.fullmatch(r"[0-9A-F]{6}([0-9A-F]{2})?", t):
        raise GraphError(f"colour '{text}' isn't #RRGGBB, #RRGGBBAA, #RGB or #RGBA")
    if len(t) == 6:
        t += "FF"
    return "#" + t


def color_rgba(text):
    t = parse_color_text(text)[1:]
    return tuple(int(t[i:i + 2], 16) / 255 for i in (0, 2, 4, 6))


def parse_stops(text):
    stops = []
    for part in text.split(","):
        part = part.strip()
        if not part:
            continue
        pos, _, col = part.partition(":")
        stops.append((float(pos), color_rgba(col)))
    if len(stops) < 2:
        raise GraphError("a ramp needs two stops or more")
    return sorted(stops)
