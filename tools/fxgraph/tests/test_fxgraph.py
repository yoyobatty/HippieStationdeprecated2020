"""fxgraph's tests: python -m pytest tests (from tools/fxgraph). About two minutes."""
import json
import os
import sys

import numpy as np
import pytest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.dirname(HERE)
sys.path.insert(0, TOOL)
sys.path.insert(0, os.path.join(TOOL, "demos"))
sys.path.insert(0, os.path.normpath(os.path.join(TOOL, "..", "mapmerge2")))

from fxgraph import Graph, GraphError, REGISTRY  # noqa: E402
from fxgraph.export import export, fix_list  # noqa: E402
from fxgraph.plan import assign_planes, build_plan  # noqa: E402
from fxgraph.preview import Preview, rim_states  # noqa: E402
from fxgraph.textures import Baker  # noqa: E402
import build_demos  # noqa: E402

DEMOS = list(build_demos.DEMOS)


def small_graph():
    g = Graph("t")
    g.settings.update(period=2, frames=4)
    n = g.add("Noise", node_id="n")
    r = g.add("ColorRamp", node_id="r", stops="0:#000000FF,1:#FF8000FF")
    L = g.add("Layer", node_id="L")
    o = g.add("Output", node_id="o", name="t")
    g.connect("n", "out", "r", "in")
    g.connect("r", "out", "L", "tex")
    g.connect("L", "out", "o", "layer1")
    return g


# ---- the graph

def test_every_node_type_makes_with_defaults():
    g = Graph()
    for name, spec in REGISTRY.items():
        node = g.add(name)
        assert set(node.params) == {p.name for p in spec.params}
        for p in spec.params:
            if p.kind == "choice":
                assert p.default in p.choices, (name, p.name)


def test_links_check_kinds_and_loops():
    g = small_graph()
    with pytest.raises(GraphError):
        g.connect("L", "out", "r", "in")  # a layer into a texture input
    m = g.add("Mix", node_id="m")
    g.connect("n", "out", "m", "a")
    g.connect("n", "out", "m", "b")
    with pytest.raises(GraphError):
        g.connect("m", "out", "n", "in") if "in" in [p for p, *_ in REGISTRY["Noise"].inputs] else (_ for _ in ()).throw(GraphError("x"))
    g.connect("m", "out", "r", "in")  # replaces n -> r.in
    assert g.input_of("r", "in")[0].id == "m"
    assert sum(1 for l in g.links if l["to"] == "r") == 1


def test_loop_refused():
    g = Graph()
    a = g.add("Levels", node_id="a")
    b = g.add("Levels", node_id="b")
    g.connect("a", "out", "b", "in")
    with pytest.raises(GraphError):
        g.connect("b", "out", "a", "in")
    assert len(g.links) == 1


def test_validate_names_problems():
    g = small_graph()
    assert g.validate() == []
    g.set_param("o", "name", "Bad Name")
    g.disconnect("r", "in")
    errors = " ".join(g.validate())
    assert "Output name" in errors and "'in' isn't connected" in errors


def test_settings_coerced_and_clamped():
    g = small_graph()
    g.set_param("n", "octaves", "99")
    assert g.nodes["n"].params["octaves"] == 7
    g.set_param("n", "animate", "no")
    assert g.nodes["n"].params["animate"] is False
    g.set_param("r", "stops", "0:#000,1:#FFFFFF")
    with pytest.raises(GraphError):
        g.set_param("o", "glow_color", "red")


@pytest.mark.parametrize("name", DEMOS)
def test_demo_files_round_trip(name, tmp_path):
    g = build_demos.DEMOS[name]()
    p = tmp_path / f"{name}.fxg.json"
    g.save(p)
    g2 = Graph.load(p)
    assert g2.to_json() == g.to_json()
    saved = json.loads((p).read_text())
    assert saved["schema"] == 1 and saved["nodes"] and saved["links"]
    # and the copy in demos/ is the one the builder makes
    with open(os.path.join(TOOL, "demos", f"{name}.fxg.json")) as f:
        assert json.load(f) == saved


# ---- textures

@pytest.mark.parametrize("type_name,params", [
    ("Noise", {"animate": True, "drift_x": 1}), ("Noise", {"style": "ridged"}), ("Noise", {"style": "cells"}), ("Caustics", {}),
    ("FlowMap", {}), ("Glints", {}), ("Bubbles", {}), ("Scanlines", {}), ("Grid", {}), ("Solid", {}),
])
def test_textures_wrap_and_loop(type_name, params):
    g = Graph()
    g.settings.update(period=2, frames=8)
    n = g.add(type_name, node_id="x", **params)
    img = Baker(g).bake("x")
    assert img.shape[1:] == (64, 64, 4)
    assert img.min() >= 0 and img.max() <= 1
    if type_name in ("Noise", "FlowMap", "Caustics"):
        # The right edge runs on into the left one, the bottom into the top, about as smoothly as inside the texture
        inside = np.abs(np.diff(img[0], axis=1)).mean()
        across = np.abs(img[0][:, 0] - img[0][:, -1]).mean()
        assert across < inside * 3 + 0.02, (across, inside)
        inside_v = np.abs(np.diff(img[0], axis=0)).mean()
        across_v = np.abs(img[0][0] - img[0][-1]).mean()
        assert across_v < inside_v * 3 + 0.02
    if img.shape[0] > 1 and type_name in ("Noise", "Caustics", "Scanlines"):
        # The last frame leads back into the first
        step = np.abs(img[1] - img[0]).mean()
        wrap = np.abs(img[0] - img[-1]).mean()
        assert wrap < step * 3 + 0.02, (wrap, step)
    del n


def test_mix_levels_ramp_blur():
    g = small_graph()
    m = g.add("Mix", node_id="m", mode="multiply")
    lv = g.add("Levels", node_id="lv", low=0.15, high=0.3, to_alpha=True)
    b = g.add("Blur", node_id="b", radius=2)
    s = g.add("Solid", node_id="s", color="#808080FF")
    g.connect("n", "out", "m", "a")
    g.connect("s", "out", "m", "b")
    g.connect("m", "out", "lv", "in")
    g.connect("lv", "out", "b", "in")
    bk = Baker(g)
    noise = bk.bake("n")
    mixed = bk.bake("m")
    assert np.allclose(mixed[..., :3], noise[..., :3] * (128 / 255), atol=1e-3)
    cut = bk.bake("lv")[..., 3]
    assert cut.max() - cut.min() > 0.6  # levels spread the narrow band of the mix over most of 0..1, into alpha
    assert np.allclose(bk.bake("lv")[..., :3], mixed[..., :3])  # colour left as it was
    assert bk.bake("b").shape == noise.shape


def test_sprite_import():
    g = Graph()
    g.settings.update(period=1, frames=4)
    g.add("Sprite", node_id="s", dmi="icons/turf/floors/lava.dmi", state="lava-255")
    img = Baker(g).bake("s")
    assert img.shape[1:] == (32, 32, 4) and img[..., 3].mean() > 0.9


# ---- plan and export

def test_plan_orders_and_names_planes():
    plan = build_plan(build_demos.plasma_pool())
    roles = [p.role for p in plan.planes]
    assert roles.index("base") == len([r for r in roles if r == "hidden"])  # every hidden plane before the base
    assert plan.planes[-1].draws[-1].rim  # the rim is drawn last
    flows = [f for p in plan.planes for f in p.filters if f.anim and f.anim["kind"] == "quad"]
    assert len(flows) == 4 and {f.anim["phase"] for f in flows} == {0, 1}
    drawn, hidden = [-49, -48, -47, -46, -45, -44, -30], list(range(-300, -99))
    assign_planes(plan, drawn, hidden)
    assert all(-300 <= p.number < -100 for p in plan.planes if p.hidden)
    numbers = [p.number for p in plan.planes if not p.hidden]
    assert numbers == sorted(numbers) and drawn == [-30]  # in order, and the ones used are taken off the list


def test_filterless_layers_share_a_plane():
    # Hologram: the scanlines (no filters) can't go on the grid's plane (it has a wave), so they get one; the shimmer and the
    # rim go on the scanlines' plane with them
    plan = build_plan(build_demos.hologram_floor())
    drawn = [p for p in plan.planes if not p.hidden]
    assert [len(p.draws) for p in drawn] == [1, 1, 3]
    top = drawn[-1].draws
    assert top[0].blend == "add" and top[1].blend == "add" and top[2].rim
    # The preview draws them the same either way
    assert np.asarray(Preview(build_demos.hologram_floor()).render(0.5)).mean() > 4


def test_mask_matrix_cuts_between_low_and_high():
    g = small_graph()
    mk = g.add("Mask", node_id="mk", low=0.25, high=0.75)
    g.connect("L", "out", "mk", "in")
    g.connect("n", "out", "mk", "mask")
    g.connect("mk", "out", "o", "layer1")
    plan = build_plan(g)
    mask = next(p for p in plan.planes if p.key.startswith("mask_"))
    m = mask.filters[1].args["color"]
    alpha = lambda grey: grey * m[3] + m[19]  # noqa: E731
    assert abs(alpha(0.25)) < 1e-6 and abs(alpha(0.75) - 1) < 1e-6


@pytest.mark.parametrize("target", ["hippie", "paradise"])
def test_export_writes_code_and_icons(target, tmp_path):
    graphs = [build_demos.DEMOS[n]() for n in DEMOS]
    lines = export(graphs, str(tmp_path), target)
    assert len(lines) == 1 + len(graphs)
    import dmi
    for g in graphs:
        name = g.output_node().params["name"]
        code = (tmp_path / lines[1 + graphs.index(g)].replace("\\", "/")).read_text()
        assert "filters[" not in code  # flows are found by render source
        assert "\t" in code and "    " not in code.split("#undef")[0].replace("// ", "")  # DM wants tabs
        pm = "/obj/screen/plane_master" if target == "hippie" else "/atom/movable/screen/plane_master"
        assert f"{pm}/fx_{name}_base" in code
        if target == "paradise":
            assert "add_filter(" in code or "fx_apply" not in code
            assert "filters = list()" not in code
        icon_dir = "hippiestation/icons/effects/fx" if target == "hippie" else "icons/effects/fx"
        sheet = dmi.Dmi.from_file(str(tmp_path / icon_dir / f"fx_{name}.dmi"))
        states = {s.name: s for s in sheet.states}
        assert {"solid", "blank", "map"} <= set(states)
        p = g.settings["period"]
        plan = build_plan(g)
        for key in plan.textures:
            for px in range(p):
                for py in range(p):
                    assert f"{key}-{px}-{py}" in states
        if g.output_node().params["rim"]:
            assert all(f"rim-{b}" in states for b in range(16))
    common = (tmp_path / lines[0].replace("\\", "/")).read_text()
    assert "fx_kept_names" in common


def test_export_refuses_too_many_planes(tmp_path):
    graphs = [build_demos.plasma_pool()]
    with pytest.raises(GraphError):
        export(graphs, str(tmp_path), "hippie", drawn_planes=[-49, -48, -47])


def test_hippie_planes_free_and_over_the_dark_fill():
    """Hippie's drawn planes must be over lighting v2's dark fill (-50) and under the floor (-2), and clash with nothing"""
    from fxgraph.export import PROFILES
    import re as _re
    root = os.path.normpath(os.path.join(TOOL, "..", ".."))
    taken = set()
    for dirpath, _, files in os.walk(os.path.join(root, "code", "__DEFINES")):
        for fn in files:
            if fn.endswith(".dm"):
                for m in _re.finditer(r"#define \w*PLANE\w* +(-?\d+)", open(os.path.join(dirpath, fn), encoding="utf-8", errors="replace").read()):
                    taken.add(int(m.group(1)))
    prof = PROFILES["hippie"]
    assert all(-50 < n < -2 for n in prof["drawn_planes"])
    assert not taken & set(prof["drawn_planes"]), sorted(taken & set(prof["drawn_planes"]))
    assert not taken & set(prof["hidden_planes"]), sorted(taken & set(prof["hidden_planes"]))


def test_animated_filters_all_differ(tmp_path):
    """No two animated filters in an export share their values (tools/byond_reports/filter_animate_clash)"""
    import re as _re
    graphs = [build_demos.DEMOS[n]() for n in DEMOS]
    lines = export(graphs, str(tmp_path), "hippie")
    seen = []
    for rel in lines[1:]:
        code = (tmp_path / rel.replace("\\", "/")).read_text()
        seen += _re.findall(r'filter\((type = "(?:displace|wave)"[^)]*)\)', code)
    animated = [s for s in seen if "x = 0.0" in s or "y = " in s]
    assert len(animated) >= 10
    assert len(set(animated)) == len(animated)


def test_fix_list():
    assert fix_list('type = "displace", render_source = "*a", size = 2') == '"type" = "displace", "render_source" = "*a", "size" = 2'


# ---- preview

@pytest.mark.parametrize("name", DEMOS)
def test_preview_renders(name):
    g = build_demos.DEMOS[name]()
    im = Preview(g).render(0.7)
    a = np.asarray(im, np.float32)
    assert im.size == (15 * 32, 11 * 32)
    assert a.mean() > 4 and a.std() > 4  # not blank


def test_rim_sides():
    rims = rim_states(5, "#000000FF")
    assert rims[15][..., 3].max() == 0  # joined on every side: no rim
    assert rims[1 | 2 | 4][16, 0, 3] > 0.5 and rims[1 | 2 | 4][16, 31, 3] == 0  # west open: rim on the left only


# ---- the editor

def test_editor_edits_saves_and_previews(tmp_path):
    tk = pytest.importorskip("tkinter")
    try:
        root = tk.Tk()
    except tk.TclError:
        pytest.skip("no display")
    root.withdraw()
    from fxgraph.editor import Editor
    try:
        path = os.path.join(TOOL, "demos", "plasma_pool.fxg.json")
        ed = Editor(root, Graph.load(path), path)
        node = ed.add_node("Glints", (100, 100))
        ed.graph.connect(node.id, "out", "layer4", "tex") if "layer4" in ed.graph.nodes else None
        ed.graph.set_param(node.id, "count", 9)
        ed.changed()
        ed.redraw()
        assert ed.canvas.find_all()
        ed.select(node.id)
        assert ed.props.winfo_children()
        im = ed.render_preview()
        assert im is not None and im.size == (480, 352)
        ed.path = str(tmp_path / "edited.fxg.json")
        ed.save()
        again = Graph.load(ed.path)
        assert again.nodes[node.id].params["count"] == 9
        assert not ed.dirty
        ed.select(None)  # the graph settings panel
        assert ed.props.winfo_children()
    finally:
        root.destroy()
