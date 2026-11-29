"""An offline picture of an effect: the plan's planes drawn over a patch of floor with numpy, the way BYOND's plane masters
and filters do it (close, not exact: BYOND's bloom, wave and displace differ a little). Good for tuning; check the real thing
in game (tools/keybind_check).
"""
import math

import numpy as np
from PIL import Image

from .graph import color_rgba
from .plan import assign_planes, build_plan, render_target
from .textures import TILE, Baker, blur_wrap, perpendicular_flow

# Effect tiles in a 15 x 11 view: '#' effect, '.' floor (top row is the top of the screen)
SHAPES = {
    "pool": [
        "...............",
        "...............",
        "....######.....",
        "...#########...",
        "..###########..",
        "..###########..",
        "..##########...",
        "...#######.....",
        "....####.......",
        "...............",
        "...............",
    ],
    "river": [
        "......####.....",
        ".....####......",
        "....####.......",
        "....####.......",
        ".....####......",
        "......####.....",
        ".......####....",
        ".......####....",
        "......####.....",
        ".....####......",
        ".....####......",
    ],
    "room": ["#" * 15] * 11,
    "strip": ["..............."] * 4 + ["###############"] * 3 + ["..............."] * 4,
}

DIRS = {"N": 1, "S": 2, "E": 4, "W": 8}


def rim_states(width, color):
    """The rim sprite for each set of sides that join more of the effect (bits: 1 north, 2 south, 4 east, 8 west)"""
    r, g, b, a = color_rgba(color)
    y, x = np.mgrid[0:TILE, 0:TILE].astype(np.float32) + 0.5
    dist = {"N": y, "S": TILE - y, "E": TILE - x, "W": x}  # image rows run down: row 0 is the north edge
    out = {}
    for bits in range(16):
        k = np.zeros((TILE, TILE), np.float32)
        for side, bit in DIRS.items():
            if not bits & bit:
                k = np.maximum(k, np.clip(1 - dist[side] / width, 0, 1) ** 1.6)
        img = np.zeros((TILE, TILE, 4), np.float32)
        img[..., 0], img[..., 1], img[..., 2], img[..., 3] = r, g, b, k * a
        out[bits] = img
    return out


def composite(dst, src, blend="normal", alpha=1.0):
    a = src[..., 3:] * alpha
    if blend == "normal":
        out_a = a + dst[..., 3:] * (1 - a)
        rgb = (src[..., :3] * a + dst[..., :3] * dst[..., 3:] * (1 - a)) / np.clip(out_a, 1e-6, None)
        return np.concatenate([rgb, out_a], -1)
    if blend == "add":
        return np.concatenate([np.clip(dst[..., :3] + src[..., :3] * a, 0, 1), dst[..., 3:]], -1)
    if blend == "multiply":
        return np.concatenate([dst[..., :3] * (1 - a + a * src[..., :3]), dst[..., 3:]], -1)
    if blend == "subtract":
        return np.concatenate([np.clip(dst[..., :3] - src[..., :3] * a, 0, 1), dst[..., 3:]], -1)
    raise ValueError(blend)


def apply_matrix(img, m):
    m = np.array(m, np.float32).reshape(5, 4)
    rgba = img.reshape(-1, 4)
    out = rgba @ m[:4] + m[4]
    return np.clip(out, 0, 1).reshape(img.shape)


def displace(img, dmap, size):
    h, w = img.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    dx = (dmap[..., 0] - 0.5) * size * dmap[..., 3]
    dy = (dmap[..., 1] - 0.5) * size * dmap[..., 3]
    sx = np.clip(np.round(xx - dx).astype(int), 0, w - 1)
    sy = np.clip(np.round(yy + dy).astype(int), 0, h - 1)
    return img[sy, sx]


class Preview:
    def __init__(self, graph, shape=None):
        self.graph = graph
        self.plan = build_plan(graph)
        assign_planes(self.plan, list(range(1000)))
        self.baker = Baker(graph)
        rows = SHAPES[shape or graph.settings.get("preview_shape", "pool")]
        self.mask = np.array([[c == "#" for c in row] for row in rows])
        self.th, self.tw = self.mask.shape
        self.h, self.w = self.th * TILE, self.tw * TILE
        out = self.plan.output.params
        self.rims = rim_states(out["rim_width"], out["rim_color"]) if out["rim"] else None
        self.tex = {}
        for key, t in self.plan.textures.items():
            img = self.baker.bake(t.node)
            self.tex[key] = perpendicular_flow(img) if t.perpendicular else img
        self.frame_time = graph.settings["frame_delay"] / 10

    def tiles(self):
        for ty in range(self.th):
            for tx in range(self.tw):
                if self.mask[ty, tx]:
                    yield tx, ty

    def junction(self, tx, ty):
        bits = 0
        for side, (dx, dy) in {"N": (0, -1), "S": (0, 1), "E": (1, 0), "W": (-1, 0)}.items():
            x, y = tx + dx, ty + dy
            if 0 <= x < self.tw and 0 <= y < self.th and self.mask[y, x]:
                bits |= DIRS[side]
        return bits

    def draw_plane_tiles(self, plane, t):
        buf = np.zeros((self.h, self.w, 4), np.float32)
        p = self.graph.settings["period"]
        if plane.role == "base" and not any(d.tex for d in plane.draws):
            # No base texture: the turf's own blank icon, which the dark shows through
            for tx, ty in self.tiles():
                buf[ty * TILE:(ty + 1) * TILE, tx * TILE:(tx + 1) * TILE] = (0.05, 0.05, 0.06, 1)
        for d in plane.draws:
            layer = np.zeros_like(buf)
            if d.rim:
                if not self.rims:
                    continue
                for tx, ty in self.tiles():
                    layer[ty * TILE:(ty + 1) * TILE, tx * TILE:(tx + 1) * TILE] = self.rims[self.junction(tx, ty)]
            else:
                img = self.tex[d.tex]
                frame = img[int(t / self.frame_time) % img.shape[0]]
                for tx, ty in self.tiles():
                    wy = self.th - 1 - ty  # world y counts up from the bottom of the view
                    px, py = tx % p, wy % p
                    layer[ty * TILE:(ty + 1) * TILE, tx * TILE:(tx + 1) * TILE] = frame[(p - 1 - py) * TILE:(p - py) * TILE, px * TILE:(px + 1) * TILE]
            buf = composite(buf, layer, d.blend, d.alpha)
        return buf

    def run_filter(self, buf, f, t, renders):
        args = f.args
        if f.type in ("displace", "alpha", "layer"):
            src = renders.get(args["render_source"])
            if src is None:
                return buf
        if f.type == "displace":
            size = args["size"]
            if f.anim:
                a = f.anim
                if a["kind"] == "quad":
                    ang = 2 * math.pi * t / a["period"]
                    size = a["amp"] * (math.cos(ang) if a["phase"] == 0 else math.sin(ang))
                elif a["kind"] == "pulse":
                    size = a["amp"] * (0.5 - 0.5 * math.cos(2 * math.pi * t / a["period"]))
            return displace(buf, src, size)
        if f.type == "alpha":
            out = buf.copy()
            out[..., 3] *= src[..., 3]
            return out
        if f.type == "layer":
            return composite(buf, src)
        if f.type == "color":
            return apply_matrix(buf, args["color"])
        if f.type == "bloom":
            thr = max(color_rgba(args["threshold"])[:3])
            bright = buf.copy()
            keep = (buf[..., :3].max(-1) > thr)[..., None]
            bright *= keep
            glow = blur_wrap(bright, args["size"] + args["offset"] * 0.5)
            out = buf.copy()
            k = args["alpha"] / 255
            out[..., :3] = np.clip(buf[..., :3] * buf[..., 3:] + glow[..., :3] * glow[..., 3:] * k, 0, 1)
            out[..., 3] = np.clip(np.maximum(buf[..., 3], glow[..., 3] * k), 0, 1)
            out[..., :3] /= np.clip(out[..., 3:], 1e-6, None)
            return np.clip(out, 0, 1)
        if f.type == "blur":
            return blur_wrap(buf, args["size"])
        if f.type == "wave":
            X, Y = args["x"], args["y"]
            L = math.hypot(X, Y) or 1
            off = (t / f.anim["period"]) if f.anim else 0
            yy, xx = np.mgrid[0:self.h, 0:self.w]
            phase = 2 * math.pi * ((xx * X - yy * Y) / (L * L) - off)
            d = args["size"] * np.sin(phase)
            sx = np.clip(np.round(xx + d * X / L).astype(int), 0, self.w - 1)
            sy = np.clip(np.round(yy - d * Y / L).astype(int), 0, self.h - 1)
            return buf[sy, sx]
        raise ValueError(f.type)

    def floor(self):
        r, g, b, _ = color_rgba(self.graph.settings.get("preview_floor", "#3A3D44"))
        img = np.zeros((self.h, self.w, 4), np.float32)
        img[...] = (r, g, b, 1)
        yy, xx = np.mgrid[0:self.h, 0:self.w]
        seam = ((xx % TILE) == 0) | ((yy % TILE) == 0)
        img[seam, :3] *= 0.8
        return img

    def light(self):
        out = self.plan.output.params
        amb = float(self.graph.settings.get("preview_ambient", 0.35))
        L = np.full((self.h, self.w, 3), amb, np.float32)
        if out["light_range"] > 0 and out["light_power"] > 0:
            m = np.zeros((self.h, self.w, 4), np.float32)
            m[..., 3] = np.kron(self.mask, np.ones((TILE, TILE)))
            m[..., :3] = 1
            spread = blur_wrap(m, out["light_range"] * TILE / 2.2)[..., 3]
            col = np.array(color_rgba(out["light_color"])[:3], np.float32)
            L += (spread * out["light_power"] * 1.3)[..., None] * col
        return np.clip(L, 0, 1.2)

    def render(self, t=0.0):
        renders = {}
        screen = np.zeros((self.h, self.w, 4), np.float32)
        for plane in self.plan.planes:
            buf = self.draw_plane_tiles(plane, t)
            for f in plane.filters:
                buf = self.run_filter(buf, f, t, renders)
            renders[render_target(self.plan, plane)] = buf
            if not plane.hidden:
                screen = composite(screen, buf, plane.blend, plane.alpha)
        effect = np.kron(self.mask, np.ones((TILE, TILE)))[..., None] > 0
        floor = self.floor()
        out = np.where(effect, screen, floor)
        L = self.light()
        if self.plan.output.params["emissive"]:
            L = np.where(effect, 1.0, L)
        rgb = np.clip(out[..., :3] * L, 0, 1)
        return Image.fromarray((rgb * 255).astype(np.uint8), "RGB")

    def loop_length(self):
        """Seconds after which everything has come round (the longest period, capped)"""
        periods = [self.graph.settings["frames"] * self.frame_time]
        for p in self.plan.planes:
            for f in p.filters:
                if f.anim and f.anim.get("period"):
                    periods.append(f.anim["period"])
        return min(max(periods), 12.0)

    def gif(self, path, seconds=None, fps=10, scale=1):
        seconds = seconds or self.loop_length()
        frames = []
        for i in range(max(1, int(seconds * fps))):
            im = self.render(i / fps)
            if scale != 1:
                im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
            frames.append(im)
        frames[0].save(path, save_all=True, append_images=frames[1:], duration=int(1000 / fps), loop=0, optimize=False)
        return len(frames)
