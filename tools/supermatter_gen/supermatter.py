"""Makes the supermatter's effect sprites, fitted to its crystal (icons/obj/supermatter.dmi). Grey and white: the game tints them
by power and damage (hippiestation/code/modules/power/supermatter_looks.dm).

    python tools/supermatter_gen/supermatter.py [--preview]     (from the repo root)

hippiestation/icons/effects/supermatter_fx32.dmi:
  core_<crystal>   energy veins flowing up inside the crystal, only where the crystal is (16 frames, looped)
  cracks<N>_<crystal>   fractures glowing through it, N = 1..3, each level adding to the last
  mote             a soft speck of light for the particles that rise off it
hippiestation/icons/effects/supermatter_fx96.dmi (centred on the crystal, 32 px out each way):
  aura             a soft halo with slow rays turning (24 frames, one ray spacing a loop)
  arcs             lightning crackling off it (16 frames, some dark: it flickers)
  warp             a displacement map: space pulled in round it, read like the black hole's lens
<crystal> is darkmatter (the engine) or darkmatter_shard.
"""
import argparse
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "fxgraph"))
sys.path.insert(0, os.path.join(ROOT, "tools", "mapmerge2"))
sys.path.insert(0, os.path.join(ROOT, "tools", "blackhole_gen"))
import dmi  # noqa: E402
from blackhole import lens_map, write_dmi_sized  # noqa: E402

CRYSTALS = ("darkmatter", "darkmatter_shard")


def crystal_mask(state):
    """1 where the crystal is (yellow, bright), 0 on its dark base and round it"""
    sheet = dmi.Dmi.from_file(os.path.join(ROOT, "icons", "obj", "supermatter.dmi"))
    st = next(s for s in sheet.states if s.name == state)
    a = np.asarray(st.frames[0].convert("RGBA"), np.float32) / 255
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    bright = (r + g + b) / 3
    yellow = (r - b) > 0.12
    mask = (al > 0.3) & yellow & (bright > 0.35)
    return mask.astype(np.float32)


def blur(img, sigma):
    if sigma <= 0:
        return img
    r = int(math.ceil(sigma * 3))
    k = np.exp(-(np.arange(-r, r + 1) ** 2) / (2 * sigma * sigma))
    k /= k.sum()
    out = img
    for axis in (0, 1):
        out = sum(np.roll(out, i - r, axis=axis) * w for i, w in enumerate(k))
    return out


def periodic_noise(h, w, scale, seed, t=0.0, octaves=4):
    """Smooth noise that repeats every h rows (so it can scroll up a loop) and doesn't need to repeat across"""
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    out = np.zeros((h, w), np.float32)
    amp, norm = 1.0, 0.0
    for o in range(octaves):
        fy = (2 ** o) * scale
        for _ in range(3):
            ph = rng.random(3) * 2 * math.pi
            kx = (rng.random() * 2 - 1) * 0.35 * fy
            out += amp * np.sin(2 * math.pi * (fy * (y / h + t)) + kx * x / w * 2 * math.pi + ph[0]) * 0.5
        norm += amp * 1.5
        amp *= 0.55
    return 0.5 + 0.5 * out / norm


def core_frames(mask, frames=16, seed=3):
    """Veins of light flowing up through the crystal: ridges of noise, scrolling up one loop, brighter in the middle"""
    h, w = mask.shape
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ys, xs = np.nonzero(mask)
    cx, cy = xs.mean(), ys.mean()
    centre = np.exp(-(((xx - cx) / 8) ** 2 + ((yy - cy) / 10) ** 2))
    out = []
    for f in range(frames):
        n = periodic_noise(h, w, 2, seed, f / frames)
        n2 = periodic_noise(h, w, 3, seed + 9, -f / frames * 1.0)
        ridge = 1 - np.abs(2 * n - 1)
        ridge2 = 1 - np.abs(2 * n2 - 1)
        v = np.clip(ridge ** 6 * 1.3 + ridge2 ** 9 * 0.9, 0, 1)
        v = np.clip(v * (0.45 + 0.75 * centre), 0, 1) * mask
        img = np.zeros((h, w, 4), np.float32)
        img[..., :3] = 1.0
        img[..., 3] = v
        out.append(img)
    return out


def crack_levels(mask, seed=11, levels=3):
    """Fracture lines: random walks that fork, inside the crystal; each level keeps the last level's and adds more"""
    rng = np.random.default_rng(seed)
    h, w = mask.shape
    ys, xs = np.nonzero(mask)
    acc = np.zeros((h, w), np.float32)
    out = []
    for level in range(levels):
        for _ in range(2 + level):
            i = rng.integers(len(xs))
            stack = [(float(xs[i]), float(ys[i]), rng.random() * 2 * math.pi, 9 + 3 * level)]
            while stack:
                x, y, ang, life = stack.pop()
                for _step in range(int(life)):
                    xi, yi = int(round(x)), int(round(y))
                    if not (0 <= xi < w and 0 <= yi < h) or mask[yi, xi] < 0.5:
                        break
                    acc[yi, xi] = 1.0
                    ang += rng.normal(0, 0.45)
                    x += math.cos(ang)
                    y += math.sin(ang)
                    if rng.random() < 0.12 and life > 4:
                        stack.append((x, y, ang + rng.choice([-1, 1]) * rng.uniform(0.6, 1.2), life * 0.5))
        glow = np.clip(acc + blur(acc, 0.9) * 1.6, 0, 1) * mask
        img = np.zeros((h, w, 4), np.float32)
        img[..., :3] = 1.0
        img[..., 3] = glow
        out.append(img)
    return out


def mote():
    y, x = np.mgrid[0:32, 0:32].astype(np.float32) - 15.5
    d = np.hypot(x, y)
    a = np.clip(np.exp(-(d / 1.4) ** 2) + 0.35 * np.exp(-(d / 3.2) ** 2), 0, 1)
    img = np.zeros((32, 32, 4), np.float32)
    img[..., :3] = 1
    img[..., 3] = a
    return img


def aura_frames(centre, frames=24, rays=17, seed=2):
    """A soft halo with uneven rays of light: each ray its own length, width and flicker, all turning one spacing a loop
    and flickering a whole number of times a loop, so it repeats"""
    size = 96
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    cx, cy = centre[0] + 32, centre[1] + 32
    dx, dy = x - cx, y - cy
    d = np.hypot(dx, dy)
    th = np.arctan2(dy, dx)
    rng = np.random.default_rng(seed)
    base = rng.uniform(0, 2 * math.pi, rays)
    lengths = rng.uniform(14, 40, rays)
    widths = rng.uniform(0.03, 0.09, rays)
    weights = rng.uniform(0.35, 1.0, rays)
    beats = rng.integers(1, 4, rays)
    phases = rng.uniform(0, 2 * math.pi, rays)
    spin = rng.choice([-1, 1], rays) # some turn one way, some the other
    halo = np.exp(-(d / 10) ** 2) * 0.8 + np.exp(-(d / 22) ** 2) * 0.3
    fade = np.clip((46 - d) / 10, 0, 1)
    out = []
    for f in range(frames):
        t = f / frames
        ray = np.zeros_like(d)
        for i in range(rays):
            a = base[i] + spin[i] * 2 * math.pi / rays * t
            diff = np.angle(np.exp(1j * (th - a)))
            taper = np.clip(1 - d / lengths[i], 0, 1)
            w = widths[i] * (0.4 + 0.6 * taper) + 1e-3
            flick = 0.55 + 0.45 * math.sin(2 * math.pi * beats[i] * t + phases[i])
            ray += weights[i] * flick * np.exp(-(diff / w) ** 2) * taper ** 1.5
        ray *= np.clip((d - 5) / 6, 0, 1) * 1.6
        a = np.clip(halo + ray, 0, 1) * fade
        img = np.zeros((size, size, 4), np.float32)
        img[..., :3] = 1
        img[..., 3] = a
        out.append(img)
    return out


def bolt(acc, x, y, ang, length, rng, width=1.0):
    """Draws a jagged lightning bolt into acc, forking now and then"""
    pts = [(x, y)]
    for _ in range(int(length / 2.5)):
        ang += rng.normal(0, 0.5)
        x += 2.5 * math.cos(ang)
        y += 2.5 * math.sin(ang)
        pts.append((x, y))
        if rng.random() < 0.18 and length > 10:
            bolt(acc, x, y, ang + rng.choice([-1, 1]) * rng.uniform(0.5, 1.1), length * 0.45, rng, width * 0.7)
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        for t in np.linspace(0, 1, 6):
            xi, yi = int(round(x0 + (x1 - x0) * t)), int(round(y0 + (y1 - y0) * t))
            if 0 <= xi < acc.shape[1] and 0 <= yi < acc.shape[0]:
                acc[yi, xi] = max(acc[yi, xi], width)


def arc_frames(mask, frames=16, seed=5):
    size = 96
    rng = np.random.default_rng(seed)
    ys, xs = np.nonzero(mask)
    out = []
    for f in range(frames):
        acc = np.zeros((size, size), np.float32)
        n = rng.choice([0, 1, 1, 2, 3])
        for _ in range(n):
            i = rng.integers(len(xs))
            x, y = xs[i] + 32.0, ys[i] + 32.0
            cx, cy = xs.mean() + 32, ys.mean() + 32
            ang = math.atan2(y - cy, x - cx) + rng.normal(0, 0.4)
            bolt(acc, x, y, ang, rng.uniform(14, 34), rng)
        glow = np.clip(acc + blur(acc, 1.2) * 1.8 + blur(acc, 3) * 0.8, 0, 1)
        img = np.zeros((size, size, 4), np.float32)
        img[..., :3] = 1
        img[..., 3] = glow
        out.append(img)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--preview", action="store_true")
    a = ap.parse_args()
    states32, states96 = [], []
    masks = {c: crystal_mask(c) for c in CRYSTALS}
    for c, mask in masks.items():
        states32.append((f"core_{c}", core_frames(mask), 1))
        for i, img in enumerate(crack_levels(mask), 1):
            states32.append((f"cracks{i}_{c}", [img], 1))
    states32.append(("mote", [mote()], 1))
    big = masks["darkmatter"]
    ys, xs = np.nonzero(big)
    states96.append(("aura", aura_frames((xs.mean(), ys.mean())), 1))
    states96.append(("arcs", arc_frames(big), 1))
    warp = lens_map(96, 26.0, theta_e=0.32)
    states96.append(("warp", [warp], 1))
    out32 = os.path.join(ROOT, "hippiestation", "icons", "effects", "supermatter_fx32.dmi")
    out96 = os.path.join(ROOT, "hippiestation", "icons", "effects", "supermatter_fx96.dmi")
    write_dmi_sized(out32, 32, states32)
    write_dmi_sized(out96, 96, states96)
    print(out32, os.path.getsize(out32) // 1024, "KB;", out96, os.path.getsize(out96) // 1024, "KB")
    if a.preview:
        from PIL import Image
        d = os.path.join(ROOT, "data", "previews", "supermatter")
        os.makedirs(d, exist_ok=True)
        tint = np.array([1.0, 0.78, 0.25])
        bg = np.zeros((96, 96, 3), np.float32) + 0.07
        sheet = dmi.Dmi.from_file(os.path.join(ROOT, "icons", "obj", "supermatter.dmi"))
        crystal = np.asarray(next(s for s in sheet.states if s.name == "darkmatter").frames[0].convert("RGBA"), np.float32) / 255
        for f in (0, 8):
            img = bg.copy()
            aura = states96[0][1][f]
            img += aura[..., 3:] * tint * 0.6
            cr = np.zeros((96, 96, 4), np.float32)
            cr[32:64, 32:64] = crystal
            img = img * (1 - cr[..., 3:]) + cr[..., :3] * cr[..., 3:]
            core = np.zeros((96, 96, 4), np.float32)
            core[32:64, 32:64] = states32[0][1][f]
            img += core[..., 3:] * np.array([1, 0.95, 0.75])
            arcs = states96[1][1][f]
            img += arcs[..., 3:] * np.array([0.9, 0.95, 1.0])
            Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)).resize((384, 384), Image.NEAREST).save(os.path.join(d, f"sm_{f}.png"))


if __name__ == "__main__":
    main()
