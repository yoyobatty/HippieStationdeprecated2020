"""Bakes texture nodes into images: float arrays (frames, height, width, 4), RGBA 0..1, that repeat every `period` tiles.

Every generator wraps round its edges, so the tiles of an effect join up, and loops over its frames, so the animation never
jumps. A still texture has one frame; it's repeated wherever it's mixed with an animated one.
"""
import math
import os
import sys

import numpy as np

from .graph import GraphError, color_rgba, parse_stops

TILE = 32


class Baker:
    def __init__(self, graph):
        self.graph = graph
        self.period = int(graph.settings["period"])
        self.frames = int(graph.settings["frames"])
        self.size = self.period * TILE
        self.cache = {}

    def bake(self, node_id):
        if node_id not in self.cache:
            node = self.graph.nodes[node_id]
            fn = getattr(self, "_" + node.type.lower(), None)
            if fn is None:
                raise GraphError(f"{node.type} isn't a texture")
            img = fn(node, node.params)
            img = np.clip(np.asarray(img, dtype=np.float32), 0, 1)
            if img.ndim != 4 or img.shape[1:] != (self.size, self.size, 4):
                raise GraphError(f"{node_id} baked to {img.shape}")
            self.cache[node_id] = img
        return self.cache[node_id]

    def input(self, node, port):
        link = self.graph.input_of(node.id, port)
        return None if link is None else self.bake(link[0].id)

    # ---- helpers

    def grid(self):
        s = self.size
        y, x = np.mgrid[0:s, 0:s].astype(np.float32)
        return x + 0.5, y + 0.5

    def times(self, animate=True):
        n = self.frames if animate else 1
        return [i / n for i in range(n)]

    @staticmethod
    def grey(v, alpha=None):
        v = np.asarray(v, dtype=np.float32)
        a = np.ones_like(v) if alpha is None else alpha
        return np.stack([v, v, v, a], axis=-1)

    # ---- noise

    def _lattice(self, cells, seed):
        return np.random.default_rng(seed).random((cells, cells)).astype(np.float32)

    @staticmethod
    def _value(lat, u, v):
        """Smooth value noise from a wrapped lattice at cell coordinates u, v"""
        n = lat.shape[0]
        iu, iv = np.floor(u).astype(int), np.floor(v).astype(int)
        fu, fv = u - iu, v - iv
        su, sv = fu * fu * (3 - 2 * fu), fv * fv * (3 - 2 * fv)
        a = lat[iv % n, iu % n]
        b = lat[iv % n, (iu + 1) % n]
        c = lat[(iv + 1) % n, iu % n]
        d = lat[(iv + 1) % n, (iu + 1) % n]
        return (a * (1 - su) + b * su) * (1 - sv) + (c * (1 - su) + d * su) * sv

    def _fbm(self, x, y, scale, octaves, seed, style="fbm"):
        """Wrapped fbm at pixel coordinates x, y (any offset; wraps every self.size)"""
        base = max(1, int(round(scale * self.period)))
        total = np.zeros_like(x)
        amp, norm = 1.0, 0.0
        for o in range(octaves):
            cells = base * (2 ** o)
            lat = self._lattice(cells, seed * 101 + o)
            v = self._value(lat, x / self.size * cells, y / self.size * cells)
            if style == "ridged":
                v = 1 - np.abs(2 * v - 1)
                v = v * v
            total += v * amp
            norm += amp
            amp *= 0.5
        return total / norm

    def _cells_dist(self, x, y, cells, seed, wobble=0.0, t=0.0, need_f2=False):
        """Distance in pixels to the nearest (and second nearest) of one wrapped point a cell"""
        rng = np.random.default_rng(seed)
        pts = rng.random((cells, cells, 2)).astype(np.float32)
        phase = rng.random((cells, cells)).astype(np.float32) * 2 * math.pi
        cell_px = self.size / cells
        f1 = np.full(x.shape, 1e9, np.float32)
        f2 = np.full(x.shape, 1e9, np.float32)
        cu = np.floor(x / cell_px).astype(int)
        cv = np.floor(y / cell_px).astype(int)
        ang = phase + 2 * math.pi * t
        jitter = np.stack([np.cos(ang), np.sin(ang)], -1) * wobble
        for dv in (-1, 0, 1):
            for du in (-1, 0, 1):
                nu, nv = cu + du, cv + dv
                p = pts[nv % cells, nu % cells] + jitter[nv % cells, nu % cells]
                px = (nu + p[..., 0]) * cell_px
                py = (nv + p[..., 1]) * cell_px
                d = np.hypot(px - x, py - y)
                if need_f2:
                    f2 = np.where(d < f1, f1, np.minimum(f2, d))
                f1 = np.minimum(f1, d)
        return (f1, f2) if need_f2 else f1

    # ---- generators

    def _noise(self, node, p):
        x, y = self.grid()
        frames = []
        for t in self.times(p["animate"]):
            ox = p["drift_x"] * self.size * t
            oy = -p["drift_y"] * self.size * t
            if p["animate"] and not p["drift_x"] and not p["drift_y"]:
                r = self.size / max(1, p["scale"] * self.period) / 3
                ox, oy = r * math.cos(2 * math.pi * t), r * math.sin(2 * math.pi * t)
            if p["style"] == "cells":
                cells = max(1, int(round(p["scale"] * self.period)))
                d = self._cells_dist(x - ox, y - oy, cells, p["seed"])
                v = 1 - np.clip(d / (self.size / cells * 0.75), 0, 1)
            else:
                v = self._fbm(x - ox, y - oy, p["scale"], p["octaves"], p["seed"], p["style"])
            v = np.clip((v - 0.5) * p["contrast"] + 0.5, 0, 1)
            frames.append(self.grey(v))
        return np.stack(frames)

    def _caustics(self, node, p):
        x, y = self.grid()
        cells = p["cells"] * self.period
        frames = []
        for t in self.times(p["animate"]):
            f1, f2 = self._cells_dist(x, y, cells, p["seed"], p["wobble"], t, need_f2=True)
            line = np.clip(1 - (f2 - f1) / p["width"], 0, 1)
            line = line * line * (3 - 2 * line)
            frames.append(self.grey(line, line))
        return np.stack(frames)

    def _flowmap(self, node, p):
        x, y = self.grid()
        f = self._fbm(x, y, p["scale"], 3, p["seed"])
        dx = (np.roll(f, -1, 1) - np.roll(f, 1, 1)) / 2
        dy = (np.roll(f, -1, 0) - np.roll(f, 1, 0)) / 2
        cx, cy = dy, -dx  # curl: swirls round the noise's hills
        m = max(float(np.abs(cx).max()), float(np.abs(cy).max()), 1e-6)
        r, g = 0.5 + 0.5 * cx / m, 0.5 + 0.5 * cy / m
        return np.stack([r, g, np.full_like(r, 0.5), np.ones_like(r)], -1)[None]

    def _glints(self, node, p):
        x, y = self.grid()
        rng = np.random.default_rng(p["seed"])
        n = p["count"] * self.period * self.period
        px, py = rng.random(n) * self.size, rng.random(n) * self.size
        start = rng.random(n)
        frames = []
        for t in self.times(True):
            v = np.zeros_like(x)
            for i in range(n):
                age = (t - start[i]) % 1.0
                if age > p["length"]:
                    continue
                k = math.sin(math.pi * age / p["length"])
                dx = (x - px[i] + self.size / 2) % self.size - self.size / 2
                dy = (y - py[i] + self.size / 2) % self.size - self.size / 2
                dot = np.exp(-(dx * dx + dy * dy) / (2 * p["size"] ** 2))
                if p["cross"]:
                    arm = np.exp(-(np.minimum(np.abs(dx), np.abs(dy)) ** 2) / 0.35) * np.exp(-np.maximum(np.abs(dx), np.abs(dy)) / (p["size"] * 2.5))
                    dot = np.maximum(dot, arm * 0.8)
                v = np.maximum(v, dot * k)
            frames.append(self.grey(np.clip(v, 0, 1), np.clip(v, 0, 1)))
        return np.stack(frames)

    def _bubbles(self, node, p):
        x, y = self.grid()
        rng = np.random.default_rng(p["seed"])
        n = p["count"] * self.period * self.period
        px, py = rng.random(n) * self.size, rng.random(n) * self.size
        start = rng.random(n)
        life = 0.3
        frames = []
        for t in self.times(True):
            v = np.zeros_like(x)
            a = np.zeros_like(x)
            for i in range(n):
                age = (t - start[i]) % 1.0
                if age > life:
                    continue
                k = age / life
                rad = p["size"] * (0.3 + 0.7 * k)
                dx = (x - px[i] + self.size / 2) % self.size - self.size / 2
                dy = (y - py[i] + self.size / 2) % self.size - self.size / 2
                d = np.hypot(dx, dy)
                fade = 1 - k ** 4
                ring = np.exp(-((d - rad) ** 2) / 0.6) * fade
                body = (d < rad) * 0.25 * fade
                shine = np.exp(-((dx + rad * 0.4) ** 2 + (dy + rad * 0.4) ** 2) / 0.5) * fade
                v = np.maximum(v, np.maximum(ring, shine))
                a = np.maximum(a, np.maximum(ring, body))
            frames.append(self.grey(np.clip(v, 0, 1), np.clip(np.maximum(a, v), 0, 1)))
        return np.stack(frames)

    def _scanlines(self, node, p):
        x, y = self.grid()
        frames = []
        for t in self.times(p["speed"] != 0):
            ph = (y + p["speed"] * p["spacing"] * t) / p["spacing"]
            w = 0.5 + 0.5 * np.cos(2 * math.pi * ph)
            sharp = 1 + (1 - p["softness"]) * 12
            v = w ** sharp
            frames.append(self.grey(v, v))
        return np.stack(frames)

    def _grid(self, node, p):
        x, y = self.grid()
        cell = TILE / p["cells"]
        dx = np.abs((x % cell) - cell / 2)
        dy = np.abs((y % cell) - cell / 2)
        d = cell / 2 - np.maximum(dx, dy)
        line = np.clip(p["width"] - d + 0.5, 0, 1)
        glow = np.exp(-d / max(p["glow"], 0.01)) * 0.6 if p["glow"] > 0 else 0
        v = np.clip(np.maximum(line, glow), 0, 1)
        return self.grey(v, v)[None]

    def _solid(self, node, p):
        c = np.array(color_rgba(p["color"]), np.float32)
        return np.broadcast_to(c, (1, self.size, self.size, 4)).copy()

    def _sprite(self, node, p):
        here = os.path.dirname(os.path.abspath(__file__))
        root = os.path.normpath(os.path.join(here, "..", "..", ".."))
        sys.path.insert(0, os.path.join(root, "tools", "mapmerge2"))
        import dmi  # noqa: E402  (the repo's own .dmi reader)
        path = p["dmi"] if os.path.isabs(p["dmi"]) else os.path.join(root, p["dmi"])
        sheet = dmi.Dmi.from_file(path)
        state = next((s for s in sheet.states if s.name == p["state"]), None)
        if state is None:
            raise GraphError(f"{p['dmi']} has no state '{p['state']}'")
        frames = []
        step = max(1, len(state.frames) // max(1, state.dirs)) if state.dirs > 1 else 1
        own = state.frames[::state.dirs] if state.dirs > 1 else state.frames
        for fr in own[: self.frames]:
            a = np.asarray(fr.convert("RGBA").resize((TILE, TILE)), np.float32) / 255
            frames.append(np.tile(a, (self.period, self.period, 1)))
        del step
        return np.stack(frames)

    # ---- operations

    def _colorramp(self, node, p):
        src = self.input(node, "in")
        stops = parse_stops(p["stops"])
        pos = np.array([s[0] for s in stops], np.float32)
        cols = np.array([s[1] for s in stops], np.float32)
        lum = src[..., 0] * 0.3 + src[..., 1] * 0.59 + src[..., 2] * 0.11
        out = np.stack([np.interp(lum, pos, cols[:, c]) for c in range(4)], -1)
        out[..., 3] *= src[..., 3]
        return out

    def _mix(self, node, p):
        a, b = self.input(node, "a"), self.input(node, "b")
        f = self.input(node, "factor")
        n = max(a.shape[0], b.shape[0], 1 if f is None else f.shape[0])
        a, b = _frames(a, n), _frames(b, n)
        amt = p["amount"] * (np.ones(a.shape[:3] + (1,), np.float32) if f is None else _frames(f, n)[..., :1])
        mode = p["mode"]
        if mode == "mix":
            k = amt * b[..., 3:]
            rgb = a[..., :3] * (1 - k) + b[..., :3] * k
            alpha = a[..., 3:] + (1 - a[..., 3:]) * k
            return np.concatenate([rgb, np.clip(alpha, 0, 1)], -1)
        ops = {"add": lambda x, y: x + y, "multiply": lambda x, y: x * y, "screen": lambda x, y: 1 - (1 - x) * (1 - y),
               "max": np.maximum, "min": np.minimum, "difference": lambda x, y: np.abs(x - y)}
        rgb = a[..., :3] + (ops[mode](a[..., :3], b[..., :3]) - a[..., :3]) * amt
        return np.concatenate([rgb, a[..., 3:]], -1)

    def _levels(self, node, p):
        src = self.input(node, "in").copy()
        lo, hi = p["low"], max(p["high"], p["low"] + 1e-4)
        v = np.clip((src[..., :3] - lo) / (hi - lo), 0, 1)
        if p["smooth"]:
            v = v * v * (3 - 2 * v)
        if p["invert"]:
            v = 1 - v
        if p["to_alpha"]:
            src[..., 3] = src[..., 3] * (v[..., 0] * 0.3 + v[..., 1] * 0.59 + v[..., 2] * 0.11)
        else:
            src[..., :3] = v
        return src

    def _blur(self, node, p):
        src = self.input(node, "in")
        return blur_wrap(src, p["radius"])


def _frames(img, n):
    return img if img.shape[0] == n else np.repeat(img[:1], n, axis=0) if img.shape[0] == 1 else img[np.arange(n) % img.shape[0]]


def gauss_kernel(sigma):
    r = max(1, int(math.ceil(sigma * 3)))
    k = np.exp(-(np.arange(-r, r + 1) ** 2) / (2 * sigma * sigma)).astype(np.float32)
    return k / k.sum(), r


def blur_wrap(img, sigma):
    """Gaussian blur on (..., h, w, c) arrays, wrapping round the edges (premultiplied, so colours don't bleed dark)"""
    if sigma <= 0.05:
        return img
    k, r = gauss_kernel(sigma)
    pm = img.copy()
    pm[..., :3] *= pm[..., 3:]
    for axis in (-3, -2):
        acc = np.zeros_like(pm)
        for i, w in enumerate(k):
            acc += np.roll(pm, i - r, axis=axis) * w
        pm = acc
    out = pm.copy()
    a = np.clip(pm[..., 3:], 1e-6, None)
    out[..., :3] = np.where(pm[..., 3:] > 1e-6, pm[..., :3] / a, 0)
    return out


def perpendicular_flow(img):
    """The flow map turned a quarter: (x, y) -> (-y, x), the second map Flow moves by"""
    out = img.copy()
    out[..., 0] = 1 - img[..., 1]
    out[..., 1] = img[..., 0]
    return out
