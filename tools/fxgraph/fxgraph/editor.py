"""The node editor (tkinter): nodes on a canvas, links between their ports, each node's settings, and a live preview.

    python -m fxgraph edit [graph.fxg.json]      (from tools/fxgraph)

Mouse: drag a node by its title; drag from an output port (right side) to an input port (left side) to link them; right-click
an input port to unlink it; right-click the canvas for a menu of nodes to add; drag the empty canvas to pan. Delete removes the
selected node. The mouse wheel zooms, Home fits the whole graph. Ctrl+S saves, Ctrl+O opens, Ctrl+E exports, F5 renders
the preview (it also renders by itself a moment after each edit), Space plays and stops it.
"""
import os
import sys
import tkinter as tk
from tkinter import colorchooser, filedialog, messagebox, ttk

from .graph import Graph, GraphError
from .nodes import REGISTRY, categories

NODE_W = 178
HEAD_H = 22
ROW_H = 18
PORT_R = 5
CAT_COLORS = {"Texture": "#3B6E8F", "Layer": "#7A4C9E", "Output": "#A0522D"}
KIND_COLORS = {"tex": "#59C3FF", "layer": "#D08CFF", "effect": "#FFB060"}
BG = "#1E1F24"


class Editor:
    def __init__(self, root, graph=None, path=None):
        self.root = root
        self.graph = graph or Graph("untitled")
        self.path = path
        self.selected = None
        self.drag = None
        self.preview = None
        self.preview_img = None
        self.playing = False
        self.play_t = 0.0
        self.dirty = False
        self.z = 1.0  # zoom: canvas pixels a graph unit
        self._pending = None  # the preview render waiting for edits to settle
        root.title("fxgraph")
        root.geometry("1500x900")
        root.configure(bg=BG)
        self._menus()
        self._layout()
        self._bind()
        self.redraw()
        self.update_status()
        root.after(150, self.fit)
        root.after(300, self.render_preview)

    # ---- window

    def _menus(self):
        m = tk.Menu(self.root)
        f = tk.Menu(m, tearoff=0)
        f.add_command(label="New", command=self.new)
        f.add_command(label="Open...", command=self.open, accelerator="Ctrl+O")
        f.add_command(label="Save", command=self.save, accelerator="Ctrl+S")
        f.add_command(label="Save as...", command=self.save_as)
        f.add_separator()
        f.add_command(label="Export DM...", command=self.export, accelerator="Ctrl+E")
        f.add_command(label="Export preview GIF...", command=self.export_gif)
        m.add_cascade(label="File", menu=f)
        p = tk.Menu(m, tearoff=0)
        p.add_command(label="Render", command=self.render_preview, accelerator="F5")
        p.add_command(label="Play / stop", command=self.toggle_play, accelerator="Space")
        m.add_cascade(label="Preview", menu=p)
        self.root.config(menu=m)

    def _layout(self):
        self.palette = tk.Frame(self.root, bg="#25262C", width=150)
        self.palette.pack(side="left", fill="y")
        for cat, names in categories().items():
            tk.Label(self.palette, text=cat, bg="#25262C", fg="#C8C8D0", font=("Segoe UI", 9, "bold")).pack(anchor="w", padx=6, pady=(8, 2))
            for name in names:
                b = tk.Button(self.palette, text=name, relief="flat", bg=CAT_COLORS[cat], fg="white", activebackground="#555",
                              command=lambda n=name: self.add_node(n))
                b.pack(fill="x", padx=6, pady=1)
        right = tk.Frame(self.root, bg="#25262C", width=500)
        right.pack(side="right", fill="y")
        right.pack_propagate(False)
        self.preview_label = tk.Label(right, bg="#000000", text="F5: render the preview", fg="#888")
        self.preview_label.pack(fill="x", padx=6, pady=6)
        bar = tk.Frame(right, bg="#25262C")
        bar.pack(fill="x", padx=6)
        tk.Button(bar, text="Render", command=self.render_preview).pack(side="left")
        tk.Button(bar, text="Play", command=self.toggle_play).pack(side="left", padx=4)
        tk.Label(bar, text="shape", bg="#25262C", fg="#C8C8D0").pack(side="left", padx=(10, 2))
        from .preview import SHAPES
        self.shape = tk.StringVar(value=self.graph.settings.get("preview_shape", "pool"))
        ttk.Combobox(bar, textvariable=self.shape, values=list(SHAPES), width=8, state="readonly").pack(side="left")
        self.shape.trace_add("write", lambda *_: self._setting("preview_shape", self.shape.get()))
        self.props = tk.Frame(right, bg="#25262C")
        self.props.pack(fill="both", expand=True, padx=6, pady=6)
        self.status = tk.Label(self.root, text="", anchor="w", bg="#15161A", fg="#C8C8D0", justify="left")
        self.status.pack(side="bottom", fill="x")
        self.canvas = tk.Canvas(self.root, bg=BG, highlightthickness=0)
        self.canvas.pack(fill="both", expand=True)

    def _bind(self):
        c = self.canvas
        c.bind("<ButtonPress-1>", self.on_press)
        c.bind("<B1-Motion>", self.on_drag)
        c.bind("<ButtonRelease-1>", self.on_release)
        c.bind("<ButtonPress-3>", self.on_right)
        c.bind("<MouseWheel>", self.on_wheel)
        r = self.root
        r.bind("<Home>", lambda e: self.fit())
        r.bind("<Delete>", lambda e: self.delete_selected())
        r.bind("<Control-s>", lambda e: self.save())
        r.bind("<Control-o>", lambda e: self.open())
        r.bind("<Control-e>", lambda e: self.export())
        r.bind("<F5>", lambda e: self.render_preview())
        r.bind("<space>", lambda e: self.toggle_play() if not isinstance(r.focus_get(), (tk.Entry, ttk.Entry)) else None)

    # ---- geometry

    def node_height(self, node):
        spec = node.spec
        return HEAD_H + ROW_H * max(len(spec.inputs), len(spec.outputs), 1) + 8

    def port_pos(self, node, port, side):
        x, y = node.pos
        ports = [p for p, *_ in (node.spec.inputs if side == "in" else node.spec.outputs)]
        i = ports.index(port)
        return (x if side == "in" else x + NODE_W), y + HEAD_H + ROW_H * i + ROW_H / 2 + 2

    def world(self, ex, ey):
        """Graph coordinates of a point on the canvas widget"""
        return self.canvas.canvasx(ex) / self.z, self.canvas.canvasy(ey) / self.z

    def hit(self, ex, ey):
        """What's under the mouse: ("port", node, port, side), ("node", node) or None"""
        x, y = self.world(ex, ey)
        reach = (PORT_R + 4) / self.z
        for node in reversed(list(self.graph.nodes.values())):
            for side, ports in (("in", node.spec.inputs), ("out", node.spec.outputs)):
                for p in ports:
                    px, py = self.port_pos(node, p[0], side)
                    if (px - x) ** 2 + (py - y) ** 2 <= reach ** 2:
                        return ("port", node, p[0], side)
            nx, ny = node.pos
            if nx <= x <= nx + NODE_W and ny <= y <= ny + self.node_height(node):
                return ("node", node)
        return None

    # ---- drawing (graph coordinates times the zoom)

    def font(self, size, bold=False):
        return ("Segoe UI", max(5, round(size * self.z)), "bold") if bold else ("Segoe UI", max(5, round(size * self.z)))

    def redraw(self):
        c = self.canvas
        z = self.z
        c.delete("all")
        for l in self.graph.links:
            a, b = self.graph.nodes[l["from"]], self.graph.nodes[l["to"]]
            x1, y1 = self.port_pos(a, l["from_port"], "out")
            x2, y2 = self.port_pos(b, l["to_port"], "in")
            kind = dict(a.spec.outputs)[l["from_port"]]
            dx = max(40, abs(x2 - x1) / 2)
            pts = [x1, y1, x1 + dx, y1, x2 - dx, y2, x2, y2]
            c.create_line(*[v * z for v in pts], smooth=True, splinesteps=24, width=max(1, 2 * z), fill=KIND_COLORS[kind])
        for node in self.graph.nodes.values():
            self.draw_node(node)
        if self.drag and self.drag[0] == "link":
            _, node, port, x, y = self.drag
            sx, sy = self.port_pos(node, port, "out")
            c.create_line(sx * z, sy * z, x * z, y * z, fill="#FFFFFF", dash=(4, 3), width=2)
        box = c.bbox("all")
        if box:
            c.configure(scrollregion=(min(0, box[0]) - 400, min(0, box[1]) - 400, box[2] + 400, box[3] + 400))

    def draw_node(self, node):
        c = self.canvas
        z = self.z
        x, y = node.pos
        h = self.node_height(node)
        spec = node.spec
        sel = node.id == self.selected
        r = PORT_R * max(z, 0.6)

        def R(x0, y0, x1, y1, **kw):
            return c.create_rectangle(x0 * z, y0 * z, x1 * z, y1 * z, **kw)
        R(x, y, x + NODE_W, y + h, fill="#2C2E35", outline="#FFD866" if sel else "#45474F", width=2 if sel else 1)
        R(x, y, x + NODE_W, y + HEAD_H, fill=CAT_COLORS[spec.category], outline="")
        c.create_text((x + 8) * z, (y + HEAD_H / 2) * z, text=f"{spec.name}  ·  {node.id}", anchor="w", fill="white", font=self.font(9, True))
        for p, kind, required in spec.inputs:
            px, py = self.port_pos(node, p, "in")
            linked = self.graph.input_of(node.id, p) is not None
            c.create_oval(px * z - r, py * z - r, px * z + r, py * z + r, fill=KIND_COLORS[kind] if linked else BG,
                          outline=KIND_COLORS[kind], width=2)
            c.create_text((px + 10) * z, py * z, text=p + ("" if required else " (opt)"), anchor="w", fill="#C8C8D0", font=self.font(8))
        for p, kind in spec.outputs:
            px, py = self.port_pos(node, p, "out")
            c.create_oval(px * z - r, py * z - r, px * z + r, py * z + r, fill=KIND_COLORS[kind], outline=KIND_COLORS[kind])
            c.create_text((px - 10) * z, py * z, text=p, anchor="e", fill="#C8C8D0", font=self.font(8))
        # The one or two settings that say most about the node
        summary = ", ".join(f"{k}={v}" for k, v in list(node.params.items())[:2] if k not in ("stops",))
        if summary:
            c.create_text((x + NODE_W / 2) * z, (y + h - 6) * z, text=summary[:34], fill="#8A8C96", font=self.font(7))

    def on_wheel(self, e):
        """Zooms round the mouse"""
        old = self.z
        self.z = min(2.0, max(0.3, self.z * (1.1 if e.delta > 0 else 1 / 1.1)))
        wx, wy = self.world(e.x, e.y)
        self.redraw()
        # Keep the point under the mouse where it was
        cx, cy = wx * self.z - e.x, wy * self.z - e.y
        box = self.canvas.cget("scrollregion").split()
        if box and old != self.z:
            x0, y0, x1, y1 = (float(v) for v in box)
            self.canvas.xview_moveto((cx - x0) / (x1 - x0))
            self.canvas.yview_moveto((cy - y0) / (y1 - y0))

    def fit(self):
        """Zooms and scrolls so the whole graph shows"""
        if not self.graph.nodes:
            return
        self.root.update_idletasks()
        xs = [n.pos[0] for n in self.graph.nodes.values()]
        ys = [n.pos[1] for n in self.graph.nodes.values()]
        hs = [n.pos[1] + self.node_height(n) for n in self.graph.nodes.values()]
        w = max(xs) + NODE_W - min(xs) + 60
        h = max(hs) - min(ys) + 60
        cw, ch = max(self.canvas.winfo_width(), 400), max(self.canvas.winfo_height(), 300)
        self.z = min(1.0, cw / w, ch / h)
        self.redraw()
        box = [float(v) for v in self.canvas.cget("scrollregion").split()]
        self.canvas.xview_moveto(((min(xs) - 30) * self.z - box[0]) / (box[2] - box[0]))
        self.canvas.yview_moveto(((min(ys) - 30) * self.z - box[1]) / (box[3] - box[1]))

    # ---- mouse

    def on_press(self, e):
        h = self.hit(e.x, e.y)
        x, y = self.world(e.x, e.y)
        if h and h[0] == "port" and h[3] == "out":
            self.drag = ("link", h[1], h[2], x, y)
        elif h and h[0] == "node":
            self.select(h[1].id)
            self.drag = ("move", h[1], x - h[1].pos[0], y - h[1].pos[1])
        elif h is None:
            self.select(None)
            self.canvas.scan_mark(e.x, e.y)
            self.drag = ("pan",)
        self.redraw()

    def on_drag(self, e):
        if not self.drag:
            return
        x, y = self.world(e.x, e.y)
        if self.drag[0] == "move":
            _, node, ox, oy = self.drag
            node.pos = (round(x - ox), round(y - oy))
            self.dirty = True
        elif self.drag[0] == "link":
            self.drag = ("link", self.drag[1], self.drag[2], x, y)
        elif self.drag[0] == "pan":
            self.canvas.scan_dragto(e.x, e.y, gain=1)
        self.redraw()

    def on_release(self, e):
        d, self.drag = self.drag, None
        if d and d[0] == "link":
            h = self.hit(e.x, e.y)
            if h and h[0] == "port" and h[3] == "in":
                try:
                    self.graph.connect(d[1].id, d[2], h[1].id, h[2])
                    self.changed()
                except GraphError as err:
                    self.flash(str(err))
        self.redraw()

    def on_right(self, e):
        h = self.hit(e.x, e.y)
        if h and h[0] == "port" and h[3] == "in":
            self.graph.disconnect(h[1].id, h[2])
            self.changed()
            self.redraw()
            return
        menu = tk.Menu(self.root, tearoff=0)
        x, y = self.world(e.x, e.y)
        for cat, names in categories().items():
            sub = tk.Menu(menu, tearoff=0)
            for n in names:
                sub.add_command(label=n, command=lambda n=n: self.add_node(n, (x, y)))
            menu.add_cascade(label=cat, menu=sub)
        if h and h[0] == "node":
            menu.add_separator()
            menu.add_command(label=f"Delete {h[1].id}", command=lambda: (self.select(h[1].id), self.delete_selected()))
        menu.tk_popup(e.x_root, e.y_root)

    # ---- editing

    def add_node(self, type_name, pos=None):
        if pos is None:
            x, y = self.world(60, 60)
            pos = (x + 30 * (len(self.graph.nodes) % 6), y + 24 * (len(self.graph.nodes) % 6))
        node = self.graph.add(type_name, pos)
        self.select(node.id)
        self.changed()
        self.redraw()
        return node

    def delete_selected(self):
        if self.selected and not isinstance(self.root.focus_get(), (tk.Entry, ttk.Entry)):
            self.graph.remove(self.selected)
            self.select(None)
            self.changed()
            self.redraw()

    def select(self, node_id):
        self.selected = node_id
        self.build_props()

    def build_props(self):
        for w in self.props.winfo_children():
            w.destroy()
        if not self.selected:
            self.settings_panel()
            return
        node = self.graph.nodes[self.selected]
        spec = node.spec
        tk.Label(self.props, text=f"{spec.name} ({node.id})", bg="#25262C", fg="white", font=("Segoe UI", 11, "bold")).pack(anchor="w")
        tk.Label(self.props, text=spec.doc, bg="#25262C", fg="#A8A8B0", wraplength=470, justify="left").pack(anchor="w", pady=(0, 6))
        for p in spec.params:
            self.param_row(node, p)

    def param_row(self, node, p):
        row = tk.Frame(self.props, bg="#25262C")
        row.pack(fill="x", pady=1)
        tk.Label(row, text=p.name, width=13, anchor="w", bg="#25262C", fg="#C8C8D0").pack(side="left")
        value = node.params[p.name]

        def commit(v, node=node, p=p):
            try:
                self.graph.set_param(node.id, p.name, v)
                self.changed()
                self.redraw()
            except (GraphError, ValueError) as err:
                self.flash(str(err))

        if p.kind == "bool":
            var = tk.BooleanVar(value=bool(value))
            tk.Checkbutton(row, variable=var, bg="#25262C", command=lambda: commit(var.get())).pack(side="left")
        elif p.kind == "choice":
            var = tk.StringVar(value=value)
            cb = ttk.Combobox(row, textvariable=var, values=list(p.choices), state="readonly", width=14)
            cb.pack(side="left")
            cb.bind("<<ComboboxSelected>>", lambda e: commit(var.get()))
        elif p.kind == "color":
            sw = tk.Label(row, text="      ", bg=value[:7])
            sw.pack(side="left", padx=(0, 4))
            var = tk.StringVar(value=value)
            ent = ttk.Entry(row, textvariable=var, width=12)
            ent.pack(side="left")
            ent.bind("<Return>", lambda e: commit(var.get()))
            ent.bind("<FocusOut>", lambda e: commit(var.get()))

            def pick(var=var):
                rgb = colorchooser.askcolor(var.get()[:7])[1]
                if rgb:
                    var.set(rgb.upper() + var.get()[7:9])
                    commit(var.get())
            tk.Button(row, text="...", command=pick).pack(side="left", padx=2)
        else:
            var = tk.StringVar(value=str(value))
            width = 46 if p.kind in ("stops", "text") else 10
            ent = ttk.Entry(row, textvariable=var, width=width)
            ent.pack(side="left")
            ent.bind("<Return>", lambda e: commit(var.get()))
            ent.bind("<FocusOut>", lambda e: commit(var.get()))
            if p.kind in ("float", "int") and p.lo is not None:
                lo, hi = p.lo, p.hi
                res = 1 if p.kind == "int" else (hi - lo) / 200
                sc = tk.Scale(row, from_=lo, to=hi, resolution=res, orient="horizontal", showvalue=False, length=140,
                              bg="#25262C", highlightthickness=0, troughcolor="#3A3C44")
                sc.set(value)
                sc.pack(side="left", padx=4)
                sc.bind("<ButtonRelease-1>", lambda e, sc=sc, var=var: (var.set(str(sc.get())), commit(sc.get())))
        if p.doc:
            tip = tk.Label(self.props, text=p.doc, bg="#25262C", fg="#7C7E88", font=("Segoe UI", 8), wraplength=470, justify="left")
            tip.pack(anchor="w", padx=(100, 0))

    def settings_panel(self):
        tk.Label(self.props, text="Graph settings", bg="#25262C", fg="white", font=("Segoe UI", 11, "bold")).pack(anchor="w")
        for key, doc in (("period", "Tiles before the textures repeat (1-16)"), ("frames", "Frames in a loop of an animated texture"),
                         ("frame_delay", "Deciseconds a frame"), ("target", "hippie or paradise"),
                         ("preview_ambient", "Light where nothing lights it, in the preview (0-1)"), ("preview_floor", "Floor colour")):
            row = tk.Frame(self.props, bg="#25262C")
            row.pack(fill="x", pady=1)
            tk.Label(row, text=key, width=13, anchor="w", bg="#25262C", fg="#C8C8D0").pack(side="left")
            var = tk.StringVar(value=str(self.graph.settings.get(key)))
            ent = ttk.Entry(row, textvariable=var, width=12)
            ent.pack(side="left")
            ent.bind("<Return>", lambda e, k=key, v=var: self._setting(k, v.get()))
            ent.bind("<FocusOut>", lambda e, k=key, v=var: self._setting(k, v.get()))
            tk.Label(row, text=doc, bg="#25262C", fg="#7C7E88", font=("Segoe UI", 8)).pack(side="left", padx=4)

    def _setting(self, key, value):
        old = self.graph.settings.get(key)
        if isinstance(old, int) and not isinstance(old, bool):
            value = int(float(value))
        elif isinstance(old, float):
            value = float(value)
        if value != old:
            self.graph.settings[key] = value
            self.changed()

    def changed(self):
        self.dirty = True
        self.preview = None
        self.update_status()
        # Render again once the edits stop for a moment
        if self._pending:
            self.root.after_cancel(self._pending)
        self._pending = self.root.after(600, self._render_pending)

    def _render_pending(self):
        self._pending = None
        if not self.playing:
            self.render_preview()

    def update_status(self):
        errors = self.graph.validate()
        name = os.path.basename(self.path) if self.path else "untitled"
        self.root.title(f"fxgraph - {name}{' *' if self.dirty else ''}")
        if errors:
            self.status.config(text="Problems: " + " | ".join(errors[:4]), fg="#FF9A7A")
        else:
            cost = self.graph.cost()
            self.status.config(text=f"Ready to export: {cost[0]} planes, {cost[1]} filters near it (each a full screen pass a frame)", fg="#9AE6A0")

    def flash(self, text):
        self.status.config(text=text, fg="#FFD866")

    # ---- preview

    def render_preview(self):
        if self.graph.validate():
            self.update_status()
            return None
        from PIL import ImageTk
        from .preview import Preview
        try:
            if self.preview is None:
                self.preview = Preview(self.graph, self.shape.get())
            im = self.preview.render(self.play_t)
        except Exception as err:  # a bad setting shouldn't take the editor down
            self.flash(f"Preview failed: {err}")
            return None
        self.preview_img = ImageTk.PhotoImage(im)
        self.preview_label.config(image=self.preview_img, text="")
        return im

    def toggle_play(self):
        self.playing = not self.playing
        if self.playing:
            self._tick()

    def _tick(self):
        if not self.playing:
            return
        self.play_t += 0.2
        self.render_preview()
        self.root.after(150, self._tick)

    # ---- files

    def confirm_discard(self):
        return not self.dirty or messagebox.askyesno("fxgraph", "Throw away the changes?")

    def new(self):
        if self.confirm_discard():
            self.graph, self.path, self.dirty = Graph("untitled"), None, False
            self.select(None)
            self.changed()
            self.dirty = False
            self.redraw()

    def open(self, path=None):
        if not path:
            if not self.confirm_discard():
                return
            path = filedialog.askopenfilename(filetypes=[("fxgraph", "*.fxg.json"), ("JSON", "*.json")])
        if path:
            self.graph, self.path = Graph.load(path), path
            self.shape.set(self.graph.settings.get("preview_shape", "pool"))
            self.select(None)
            self.changed()
            self.dirty = False
            self.update_status()
            self.fit()

    def save(self):
        if not self.path:
            return self.save_as()
        self.graph.save(self.path)
        self.dirty = False
        self.update_status()

    def save_as(self):
        path = filedialog.asksaveasfilename(defaultextension=".fxg.json", filetypes=[("fxgraph", "*.fxg.json")])
        if path:
            self.path = path
            self.save()

    def export(self):
        if self.graph.validate():
            self.update_status()
            return
        root = filedialog.askdirectory(title="The checkout to export into (its root, where the .dme is)")
        if not root:
            return
        from .export import export
        target = self.graph.settings.get("target", "hippie")
        try:
            lines = export([self.graph], root, target, [os.path.basename(self.path or "untitled.fxg.json")])
        except GraphError as err:
            messagebox.showerror("fxgraph", str(err))
            return
        messagebox.showinfo("fxgraph", "Written. Add to the .dme (or run export with --dme):\n\n" + "\n".join(f'#include "{l}"' for l in lines))

    def export_gif(self):
        if self.graph.validate():
            return
        path = filedialog.asksaveasfilename(defaultextension=".gif", filetypes=[("GIF", "*.gif")])
        if path:
            from .preview import Preview
            n = Preview(self.graph, self.shape.get()).gif(path)
            self.flash(f"{path}: {n} frames")


def main(path=None):
    root = tk.Tk()
    graph = Graph.load(path) if path else None
    Editor(root, graph, path)
    root.mainloop()


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else None)
