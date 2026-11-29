"""fxgraph from the command line. Run from tools/fxgraph:

    python -m fxgraph edit [graph.fxg.json]          the node editor
    python -m fxgraph preview graph.fxg.json [--gif] [--shape pool|river|room|strip] [--out file]
    python -m fxgraph check graph.fxg.json           problems, plane and filter count
    python -m fxgraph export a.fxg.json b.fxg.json --root ../.. [--target hippie|paradise] [--dme]
                                                     writes the code and .dmi files into a checkout; --dme adds the include
                                                     lines to hippiestation.dme (Hippie) or paradise.dme (Paradise)
    python -m fxgraph nodes                          every node type and its settings
"""
import argparse
import os
import sys

from .graph import Graph, GraphError
from .nodes import REGISTRY, categories


def cmd_preview(a):
    from .preview import Preview
    g = Graph.load(a.graph)
    p = Preview(g, a.shape)
    base = a.out or os.path.splitext(os.path.splitext(a.graph)[0])[0]
    if a.gif:
        path = base if base.endswith(".gif") else base + ".gif"
        n = p.gif(path, scale=a.scale)
        print(f"{path}: {n} frames")
    else:
        path = base if base.endswith(".png") else base + ".png"
        im = p.render(a.time)
        if a.scale != 1:
            im = im.resize((im.width * a.scale, im.height * a.scale))
        im.save(path)
        print(path)


def cmd_check(a):
    g = Graph.load(a.graph)
    errors = g.validate()
    for e in errors:
        print("problem:", e)
    if not errors:
        planes, passes = g.cost()
        print(f"fine: {len(g.nodes)} nodes, {planes} planes, {passes} filters near it")
    return 1 if errors else 0


def cmd_export(a):
    from .export import PROFILES, export
    graphs = [Graph.load(p) for p in a.graphs]
    for g, p in zip(graphs, a.graphs):
        g.settings["target"] = a.target
    lines = export(graphs, a.root, a.target, [os.path.basename(p) for p in a.graphs])
    print("wrote:")
    for line in lines:
        print("  #include \"%s\"" % line)
    if a.dme:
        dme = os.path.join(a.root, "hippiestation.dme" if a.target == "hippie" else "paradise.dme")
        add_includes(dme, lines)
        print(f"added to {dme}")
    del PROFILES
    return 0


def add_includes(dme, lines):
    """Adds the include lines that aren't there yet, before the file's last #include, keeping its line endings"""
    with open(dme, "rb") as f:
        data = f.read()
    nl = b"\r\n" if b"\r\n" in data else b"\n"
    text = data.decode("utf-8")
    missing = [l for l in lines if f'#include "{l}"' not in text]
    if not missing:
        return
    marker = "// END_INCLUDE"
    block = "".join(f'#include "{l}"{nl.decode()}' for l in missing)
    if marker in text:
        text = text.replace(marker, block + marker, 1)
    else:
        last = text.rfind("#include")
        end = text.find(nl.decode(), last) + len(nl)
        text = text[:end] + block + text[end:]
    with open(dme, "wb") as f:
        f.write(text.encode("utf-8"))


def cmd_nodes(a):
    for cat, names in categories().items():
        print(f"== {cat}")
        for n in names:
            t = REGISTRY[n]
            ins = ", ".join(f"{p}:{k}" for p, k, _ in t.inputs) or "-"
            outs = ", ".join(f"{p}:{k}" for p, k in t.outputs) or "-"
            print(f"  {n}  ({ins}) -> ({outs})")
            print(f"      {t.doc}")
            for p in t.params:
                print(f"      {p.name} [{p.kind}] = {p.default!r}  {p.doc}")


def cmd_edit(a):
    from .editor import main as editor_main
    editor_main(a.graph)


def main(argv=None):
    ap = argparse.ArgumentParser(prog="fxgraph", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("preview")
    p.add_argument("graph")
    p.add_argument("--gif", action="store_true")
    p.add_argument("--shape", default=None)
    p.add_argument("--out", default=None)
    p.add_argument("--time", type=float, default=0.0)
    p.add_argument("--scale", type=int, default=1)
    p.set_defaults(fn=cmd_preview)
    p = sub.add_parser("check")
    p.add_argument("graph")
    p.set_defaults(fn=cmd_check)
    p = sub.add_parser("export")
    p.add_argument("graphs", nargs="+")
    p.add_argument("--root", required=True)
    p.add_argument("--target", default="hippie", choices=["hippie", "paradise"])
    p.add_argument("--dme", action="store_true")
    p.set_defaults(fn=cmd_export)
    p = sub.add_parser("nodes")
    p.set_defaults(fn=cmd_nodes)
    p = sub.add_parser("edit")
    p.add_argument("graph", nargs="?")
    p.set_defaults(fn=cmd_edit)
    a = ap.parse_args(argv)
    try:
        return a.fn(a) or 0
    except GraphError as e:
        print("error:", e)
        return 1


if __name__ == "__main__":
    sys.exit(main())
