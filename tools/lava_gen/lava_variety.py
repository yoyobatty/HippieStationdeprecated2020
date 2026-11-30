"""Breaks up hot lava's repeats (hippiestation/code/modules/lighting/lava_looks.dm). Rewrites three things in the sprites
baked by Paradise's tools/perf_bench/make_lava_looks.py and leaves the rest as they are:

  hippiestation/icons/turf/floors/lava_surface.dmi
    heata-<x>-<y>, heatb-<x>-<y>  the two heat layers, rebaked on 11 and 13 tile loops (were both 8, like everything
                   else). They add up to the map that says where lava is white-hot, molten, cooler or crusted, so the big
                   bright and dark patches only repeat every 143 tiles, and neither layer's own pattern comes round in
                   under 11. Each one's values are mapped onto the old layer's spread; the thresholds it prints are for the
                   game's masks (lava_looks.dm).
    bubble-<k>     24 kinds of gas bubble (was 8), each its own prime number of frames long (41 to 151) and its own start,
                   size and place in the tile, so neighbours never pop in step and the pops don't come in a beat.
  hippiestation/icons/effects/lava_embers.dmi
    embers-<k>     12 kinds of sparks rising off the lava (was 6), prime loops 29 to 73, 1 to 4 sparks each.

The game picks a tile's bubble, sparks and haze with a scrambled hash of its position (lava_hash()), not a lattice.

Usage: python tools/lava_gen/lava_variety.py [--preview]     (from the repo root)
--preview writes data/previews/lava_variety/heat.png: the summed heat over 64 x 32 tiles, before and after.
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "mapmerge2"))
import dmi  # noqa: E402

SURFACE = os.path.join(ROOT, "hippiestation", "icons", "turf", "floors", "lava_surface.dmi")
EMBERS = os.path.join(ROOT, "hippiestation", "icons", "effects", "lava_embers.dmi")
OLD_SURF = 8
# Tiles each heat layer repeats over, and its noise's lattice cells across that (the old layers' blob sizes, scaled); must
# match LAVA_HEAT_A_SIZE and LAVA_HEAT_B_SIZE in lava_looks.dm
HEAT_LAYERS = {"heata": (11, 300, (8, 16, 33)), "heatb": (13, 400, (8, 16, 33))}
VIEW_SQUASH = 0.8
# The kinds of lava's shares of the pool, as Paradise's baker set them (its masks' thresholds come from these)
SHARES = {"crust": 0.26, "red": 0.50, "hot": 0.86}
B_LOOPS = [41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97, 101, 103, 107, 109, 113, 127, 131, 137, 139, 149, 151]
E_LOOPS = [29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73]
RAMP = [
    (0.0, (22, 12, 10)),
    (0.15, (62, 14, 7)),
    (0.25, (112, 22, 8)),
    (0.4, (190, 48, 6)),
    (0.55, (240, 92, 10)),
    (0.7, (255, 142, 22)),
    (0.85, (255, 200, 62)),
    (1.0, (255, 248, 190)),
]


def ramp(heat):
    out = np.zeros(heat.shape + (3,), dtype=np.float32)
    xs = [s[0] for s in RAMP]
    for ch in range(3):
        out[..., ch] = np.interp(heat, xs, [s[1][ch] for s in RAMP])
    return out


def torus_noise(period_cells, seed, size):
    """Smooth value noise 0 to 1 that wraps around `size` pixels, `period_cells` lattice cells across"""
    rng = np.random.RandomState(seed)
    lattice = rng.rand(period_cells, period_cells)
    ys, xs = np.mgrid[:size, :size] * (period_cells / size)
    x0, y0 = np.floor(xs).astype(int), np.floor(ys).astype(int)
    tx, ty = xs - x0, ys - y0
    tx, ty = tx * tx * (3 - 2 * tx), ty * ty * (3 - 2 * ty)
    x1, y1 = (x0 + 1) % period_cells, (y0 + 1) % period_cells
    x0, y0 = x0 % period_cells, y0 % period_cells
    a = lattice[y0, x0] * (1 - tx) + lattice[y0, x1] * tx
    b = lattice[y1, x0] * (1 - tx) + lattice[y1, x1] * tx
    return a * (1 - ty) + b * ty


def fbm(seed, scales, size):
    total = np.zeros((size, size), np.float32)
    weight = 0.0
    for i, cells in enumerate(scales):
        w = 0.55 ** i
        total += torus_noise(cells, seed + i, size) * w
        weight += w
    return total / weight


def frame_array(img):
    return np.asarray(img.convert("RGBA"), np.float32) / 255


def assemble(d, name, n):
    """The n x n tile picture of states <name>-<x>-<y> (map y up), its red channel"""
    out = np.zeros((n * 32, n * 32), np.float32)
    for x in range(n):
        for y in range(n):
            row = n - 1 - y
            out[row * 32:(row + 1) * 32, x * 32:(x + 1) * 32] = frame_array(d.get_state(f"{name}-{x}-{y}").frames[0])[..., 0]
    return out


def match_spread(values, reference):
    """Maps `values` onto `reference`'s distribution, rank for rank"""
    order = np.argsort(values, axis=None)
    ref_sorted = np.sort(reference, axis=None)
    picks = np.linspace(0, ref_sorted.size - 1, values.size).astype(int)
    out = np.empty(values.size, np.float32)
    out[order] = ref_sorted[picks]
    return out.reshape(values.shape)


def tiled(img, tiles_x, tiles_y):
    h, w = img.shape
    reps_y, reps_x = -(-tiles_y * 32 // h), -(-tiles_x * 32 // w)
    return np.tile(img, (reps_y, reps_x))[:tiles_y * 32, :tiles_x * 32]


def thresholds(a, b, tiles=56):
    total = tiled(a, tiles, tiles) + tiled(b, tiles, tiles)
    return {k: float(np.percentile(total, v * 100)) for k, v in SHARES.items()}


def bake_bubble(kind):
    """Paradise's gas bubble (quiet, a dark blister swells with a glowing ring, bursts in a flash and spatter, leaves a
    ring), each kind with its own loop, start, size, place and pace"""
    rng = np.random.RandomState(900 + kind)
    cx, cy = rng.uniform(9, 23), rng.uniform(10, 22)
    big = rng.uniform(2.6, 7.2)
    swell = rng.randint(11, 20)  # frames it takes to swell
    loop = B_LOOPS[kind]
    start = rng.randint(0, loop)
    ys, xs = np.mgrid[:32, :32].astype(np.float32) + 0.5
    r = np.sqrt((xs - cx) ** 2 + ((ys - cy) / VIEW_SQUASH) ** 2)
    drops = [(rng.uniform(0, 2 * np.pi), rng.uniform(0.6, 1.5)) for _ in range(rng.randint(7, 14))]
    active = swell + 15
    frames = []
    for f in range(loop):
        t = (f - start) % loop - (loop - active)  # < 0 quiet, then 0 .. active - 1
        heat = np.zeros((32, 32), np.float32)
        alpha = np.zeros((32, 32), np.float32)
        burst = swell
        if 0 <= t < burst:
            s = t / swell
            rad = 1.5 + (big - 1.5) * s
            skin = r < rad
            ring = (r >= rad) & (r < rad + 1.3)
            heat = np.where(skin, 0.18 + 0.1 * s, heat)
            heat = np.where(ring, 0.95, heat)
            alpha = np.where(skin | ring, 1.0, alpha)
            top = (np.abs(xs - cx + rad * 0.35) < 1) & (np.abs(ys - cy + rad * 0.45) < 1) & skin
            heat = np.where(top, 0.7, heat)
        elif burst <= t < burst + 3:
            heat = np.where(r < big + 1, 1.0, heat)
            alpha = np.where(r < big + 1, 1.0 - (t - burst) * 0.2, alpha)
        if burst <= t < burst + 9:
            s = (t - burst) / 9
            for ang, speed in drops:
                dist = big + 12 * speed * np.sin(s * np.pi * 0.6)
                px = int(round(cx + np.cos(ang) * dist))
                py = int(round(cy + np.sin(ang) * dist * VIEW_SQUASH - 4 * np.sin(s * np.pi)))
                for dx, dy in ((0, 0), (1, 0)) if s < 0.5 else ((0, 0),):
                    qx, qy = px + dx, py + dy
                    if 0 <= qx < 32 and 0 <= qy < 32:
                        heat[qy, qx] = max(heat[qy, qx], 1.0 - 0.55 * s)
                        alpha[qy, qx] = 1.0
        if burst + 2 <= t < burst + 15:
            s = (t - burst - 2) / 13
            rad = big + 1 + 4 * s
            ring = np.abs(r - rad) < 1.1
            heat = np.where(ring & (alpha < 1), 0.9 - 0.4 * s, heat)
            alpha = np.where(ring, np.maximum(alpha, 1 - s), alpha)
        rgba = np.zeros((32, 32, 4), np.float32)
        rgba[..., :3] = ramp(np.round(heat * 16) / 16) / 255
        rgba[..., 3] = alpha
        frames.append(rgba)
    return frames


def spark_colour(age):
    stops = [(0.0, (255, 226, 110), 1.0), (0.25, (255, 196, 60), 1.0), (0.55, (255, 134, 30), 0.95),
             (0.8, (214, 58, 14), 0.75), (1.0, (150, 30, 10), 0.0)]
    for (a0, c0, s0), (a1, c1, s1) in zip(stops, stops[1:]):
        if age <= a1:
            t = (age - a0) / (a1 - a0)
            return tuple(c0[i] + (c1[i] - c0[i]) * t for i in range(3)), s0 + (s1 - s0) * t
    return stops[-1][1], 0.0


def bake_embers(kind, w=32, h=64):
    """Paradise's rising sparks, each kind its own loop and 1 to 4 sparks"""
    rng = np.random.RandomState(500 + kind)
    loop = E_LOOPS[kind]
    frames = [np.zeros((h, w, 4), np.float32) for _ in range(loop)]
    for _ in range(rng.randint(1, 5)):
        start = rng.randint(loop)
        life = rng.randint(12, 28)
        x0 = rng.uniform(5, 27)
        y0 = rng.uniform(5, 24)
        rise = rng.uniform(28, 58)
        drift = rng.uniform(-10, 10)
        wobble = rng.uniform(0.8, 2.4)
        phase = rng.uniform(0, 6.28)
        prev = None
        for k in range(life):
            age = k / (life - 1)
            up = y0 + rise * (1 - (1 - age) ** 1.6)
            x = x0 + drift * age + wobble * np.sin(phase + age * 7)
            colour, strength = spark_colour(age)
            f = (start + k) % loop
            px, py = int(round(x)), h - 1 - int(round(up))
            if 0 <= px < w and 0 <= py < h:
                cell = frames[f][py, px]
                if strength > cell[3]:
                    cell[:3] = np.array(colour) / 255
                    cell[3] = strength
            if prev and age < 0.85:
                tx, ty = prev
                if 0 <= tx < w and 0 <= ty < h and (tx, ty) != (px, py):
                    cell = frames[f][ty, tx]
                    if strength * 0.6 > cell[3]:
                        cell[:3] = np.array(colour) / 255
                        cell[3] = strength * 0.6
            prev = (px, py)
    return frames


def to_image(rgba):
    return Image.fromarray((np.clip(rgba, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")


def replace_states(d, drop_prefix, new_states):
    """Drops the states whose names start with `drop_prefix` and adds `new_states` [(name, [rgba frames])] in their place"""
    at = next((i for i, s in enumerate(d.states) if s.name.startswith(drop_prefix)), len(d.states))
    d.states = [s for s in d.states if not s.name.startswith(drop_prefix)]
    made = []
    for name, frames in new_states:
        st = dmi.State(d, name)
        for fr in frames:
            st.frame(to_image(fr), delay=1)
        made.append(st)
    d.states[at:at] = made


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--preview", action="store_true")
    a = ap.parse_args()
    d = dmi.Dmi.from_file(SURFACE)
    if any(s.name == "heata-8-0" for s in d.states):
        sys.exit("the heat layers aren't the 8 tile ones any more: already rebaked")
    old, new = {}, {}
    for name, (tiles, seed, cells) in HEAT_LAYERS.items():
        old[name] = assemble(d, name, OLD_SURF)
        layer = match_spread(fbm(seed, cells, tiles * 32), old[name])
        new[name] = np.round(layer * 63) / 63
        states = []
        for x in range(tiles):
            for y in range(tiles):
                row = tiles - 1 - y
                piece = new[name][row * 32:(row + 1) * 32, x * 32:(x + 1) * 32]
                states.append((f"{name}-{x}-{y}", [np.dstack([piece, piece, piece, np.ones_like(piece)])]))
        replace_states(d, f"{name}-", states)
    before = thresholds(old["heata"], old["heatb"], 143)
    after = thresholds(new["heata"], new["heatb"], 143)
    print("thresholds before", {k: round(v, 3) for k, v in before.items()}, "after", {k: round(v, 3) for k, v in after.items()})
    replace_states(d, "bubble-", [(f"bubble-{k}", bake_bubble(k)) for k in range(len(B_LOOPS))])
    d.to_file(SURFACE)
    e = dmi.Dmi.from_file(EMBERS)
    replace_states(e, "embers-", [(f"embers-{k}", bake_embers(k, e.width, e.height)) for k in range(len(E_LOOPS))])
    e.to_file(EMBERS)
    print(SURFACE, os.path.getsize(SURFACE) // 1024, "KB;", EMBERS, os.path.getsize(EMBERS) // 1024, "KB")
    if a.preview:
        out = os.path.join(ROOT, "data", "previews", "lava_variety")
        os.makedirs(out, exist_ok=True)
        rows = []
        for layers in (old, new):
            total = tiled(layers["heata"], 64, 32) + tiled(layers["heatb"], 64, 32)
            rows.append(ramp(np.clip((total - 0.25) / 0.55, 0, 1)))
        pic = np.concatenate(rows, 0)[::2, ::2]
        Image.fromarray(pic.astype(np.uint8)).save(os.path.join(out, "heat.png"))


if __name__ == "__main__":
    main()
