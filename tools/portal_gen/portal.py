"""Makes the portals' rims (hippiestation/icons/effects/portal.dmi), round the see-through middle that shows the other side
(hippiestation/code/game/objects/effects/portals.dm).

    python tools/portal_gen/portal.py [--preview]     (from the repo root)

portal (blue) and portal1 (orange): the oval rim, streaks of energy running round it, a soft glow outside it and sparks
racing round it (16 frames, looped). portal_mask, the oval the other side shows through, is read from the sheet and kept as it
is, so the rim stays round the window. Drawn at four times the size and shrunk.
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
from blackhole import write_dmi_sized  # noqa: E402

SHEET = os.path.join(ROOT, "hippiestation", "icons", "effects", "portal.dmi")
SS = 4
# Per portal: the hot middle of the rim, its colour, the glow outside it
COLOURS = {
    "portal": (np.array([0.85, 0.95, 1.0]), np.array([0.2, 0.58, 1.0]), np.array([0.1, 0.3, 1.0])),
    "portal1": (np.array([1.0, 0.95, 0.75]), np.array([1.0, 0.5, 0.1]), np.array([1.0, 0.25, 0.05])),
}


def ellipse_from_mask(mask):
    """Centre and half axes of the mask's oval"""
    ys, xs = np.nonzero(mask > 0.5)
    return (xs.min() + xs.max() + 1) / 2, (ys.min() + ys.max() + 1) / 2, (xs.max() - xs.min() + 1) / 2, (ys.max() - ys.min() + 1) / 2


def rim_frames(name, mask, frames=16, seed=3):
    hot, mid, far = COLOURS[name]
    cx, cy, ax, ay = ellipse_from_mask(mask)
    S = 32 * SS
    y, x = (np.mgrid[0:S, 0:S].astype(np.float32) + 0.5) / SS
    ex, ey = (x - cx) / ax, (y - cy) / ay
    rr = np.hypot(ex, ey)  # 1 on the oval's edge
    th = np.arctan2(ey, ex)
    # Distance from the edge in pixels, roughly: the edge's radius change times the local half axis
    scale = np.hypot(ax * np.cos(th), ay * np.sin(th))
    dist = (rr - 1) * scale  # < 0 inside
    rng = np.random.default_rng(seed + (1 if name == "portal1" else 0))
    harm = [(int(rng.integers(2, 7)), rng.uniform(0, 2 * math.pi), int(rng.choice([1, 2, 3]))) for _ in range(5)]
    sparks = [(rng.uniform(0, 2 * math.pi), rng.integers(frames), rng.uniform(2.5, 4.5)) for _ in range(7)]
    out = []
    for f in range(frames):
        t = f / frames
        streak = np.zeros_like(th)
        for k, ph, turns in harm:  # each turns a whole number of times a loop, all the same way: the rim spins
            streak += np.sin(k * th - 2 * math.pi * turns * t + ph)
        streak = 0.5 + 0.5 * streak / len(harm)
        band = np.exp(-((dist + 0.4) / 1.1) ** 2)  # the rim, a little inside the oval's edge
        core = np.exp(-((dist + 0.4) / 0.5) ** 2) * (0.4 + 0.6 * streak ** 2)
        glow = np.exp(-(np.maximum(dist, 0) / 2.2) ** 2) * (dist > -0.5) * (0.35 + 0.3 * streak)
        spark = np.zeros_like(th)
        for a, born, ln in sparks:
            age = ((f - born) % frames) / 4.0  # each spark lives four frames, once a loop
            if age >= 1:
                continue
            # A bright spark racing round the rim, a short tail behind it, dying out
            da = np.angle(np.exp(1j * (th - a - age * ln * 0.35)))
            tail = np.where(da < 0, np.exp(da / 0.35), np.exp(-(da / 0.06) ** 2))
            spark += tail * np.exp(-((dist + 0.3) / 0.6) ** 2) * (1 - age) * 1.4
        line = np.clip(core + spark, 0, 1)
        midv = np.clip(band * (0.55 + 0.45 * streak), 0, 1)
        farv = np.clip(glow, 0, 1)
        rgb = line[..., None] * hot + midv[..., None] * mid + farv[..., None] * far
        a = np.clip(line + midv * 0.95 + farv * 0.6, 0, 1)
        rgb = np.where(a[..., None] > 1e-4, rgb / np.maximum(a[..., None], 1e-4), 0)
        img = np.concatenate([np.clip(rgb, 0, 1), a[..., None]], -1)
        img = img.reshape(32, SS, 32, SS, 4).mean(axis=(1, 3))
        out.append(img.astype(np.float32))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--preview", action="store_true")
    a = ap.parse_args()
    sheet = dmi.Dmi.from_file(SHEET)
    mask_img = next(s for s in sheet.states if s.name == "portal_mask").frames[0].convert("RGBA")
    mask_arr = np.asarray(mask_img, np.float32) / 255
    mask = mask_arr[..., 3]
    states = [(n, rim_frames(n, mask), 1) for n in ("portal", "portal1")]
    states.append(("portal_mask", [mask_arr], 1))
    write_dmi_sized(SHEET, 32, states)
    print(SHEET, os.path.getsize(SHEET) // 1024, "KB")
    if a.preview:
        from PIL import Image
        d = os.path.join(ROOT, "data", "previews", "portal")
        os.makedirs(d, exist_ok=True)
        row = []
        for n, fr, _ in states[:2]:
            for f in (0, 5, 10):
                im = fr[f]
                bg = np.zeros((32, 32, 3), np.float32) + 0.12
                bg[mask > 0.5] = (0.35, 0.33, 0.3)  # where the other side shows
                row.append(bg * (1 - im[..., 3:]) + im[..., :3] * im[..., 3:])
        Image.fromarray((np.clip(np.concatenate(row, 1), 0, 1) * 255).astype(np.uint8)).resize((32 * 6 * 8, 32 * 8), Image.NEAREST).save(os.path.join(d, "rims.png"))


if __name__ == "__main__":
    main()
