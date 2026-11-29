"""Makes the tesla engine's energy ball and its lightning (hippiestation/code/modules/power/tesla_looks.dm).

    python tools/tesla_gen/tesla.py [--preview]     (from the repo root)

hippiestation/icons/effects/tesla_ball.dmi (96 x 96, the stock ball's size, so its mini-balls orbit as before):
  ball    ball lightning: a white-hot core, a crackling shell of plasma round it, filaments of lightning reaching out from
          the core and turning round it, a violet corona (24 frames, looped)
  glow    the same, for the emissive planes: it lights itself up in the dark
hippiestation/icons/effects/tesla_bolt.dmi (32 x 32):
  seg1..seg12   one tile of a bolt, running from the bottom middle to the top middle so any of them join end to end:
                laid along a zap one after another, picked at random, they make a bolt that never repeats. Some fork.
  spark         the flash where a bolt strikes (6 frames, played once)

Everything is drawn at four times the size and shrunk, so the lines are smooth.
"""
import argparse
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "fxgraph"))
sys.path.insert(0, os.path.join(ROOT, "tools", "blackhole_gen"))
from blackhole import write_dmi_sized  # noqa: E402

SS = 4  # supersampling

# Colours, from the middle of a bolt or the ball out: white-hot, electric blue, violet
WHITE = np.array([1.0, 1.0, 1.0])
BLUE = np.array([0.45, 0.68, 1.0])
VIOLET = np.array([0.62, 0.42, 1.0])
# A bolt's haze: bluer than the ball's corona
BOLT_HAZE = np.array([0.42, 0.5, 1.0])


def blur(img, sigma, wrap=False):
    """Gaussian blur of a 2D array; wrap=True treats it as tiling (for the bolt segments)"""
    if sigma <= 0:
        return img
    r = int(math.ceil(sigma * 3))
    k = np.exp(-(np.arange(-r, r + 1) ** 2) / (2 * sigma * sigma))
    k /= k.sum()
    out = img
    for axis in (0, 1):
        if wrap:
            out = sum(np.roll(out, i - r, axis=axis) * w for i, w in enumerate(k))
        else:
            pad = [(0, 0), (0, 0)]
            pad[axis] = (r, r)
            p = np.pad(out, pad)
            n = out.shape[axis]
            out = sum((p[i:i + n] if axis == 0 else p[:, i:i + n]) * w for i, w in enumerate(k))
    return out


def shrink(a):
    """Averages SS x SS blocks"""
    h, w = a.shape[:2]
    return a.reshape(h // SS, SS, w // SS, SS, *a.shape[2:]).mean(axis=(1, 3))


def draw_path(acc, pts, width=1.0):
    """Stamps a polyline into acc (supersampled), each point a small disc"""
    h, w = acc.shape
    rad = max(1, int(round(width * SS * 0.5)))
    yy, xx = np.mgrid[-rad:rad + 1, -rad:rad + 1]
    disc = (xx * xx + yy * yy) <= rad * rad
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        n = int(max(abs(x1 - x0), abs(y1 - y0)) * SS) + 1
        for t in np.linspace(0, 1, n):
            cx = int(round((x0 + (x1 - x0) * t) * SS))
            cy = int(round((y0 + (y1 - y0) * t) * SS))
            ys = slice(max(cy - rad, 0), min(cy + rad + 1, h))
            xs = slice(max(cx - rad, 0), min(cx + rad + 1, w))
            if ys.start >= ys.stop or xs.start >= xs.stop:
                continue
            sub = disc[ys.start - (cy - rad):ys.stop - (cy - rad), xs.start - (cx - rad):xs.stop - (cx - rad)]
            acc[ys, xs] = np.maximum(acc[ys, xs], sub * 1.0)


def midpoint_bolt(a, b, rng, rough, depth=5):
    """A jagged line from a to b: each half's middle pushed sideways by a share of its length"""
    pts = [a, b]
    for d in range(depth):
        out = [pts[0]]
        for p, q in zip(pts, pts[1:]):
            mx, my = (p[0] + q[0]) / 2, (p[1] + q[1]) / 2
            dx, dy = q[0] - p[0], q[1] - p[1]
            ln = math.hypot(dx, dy) or 1
            off = rng.normal(0, rough * ln)
            out += [(mx - dy / ln * off, my + dx / ln * off), q]
        pts = out
    return pts


def colourise(line, glow_small, glow_big, outer=BLUE, far=VIOLET):
    """RGBA from a line mask and its glows: white core, blue glow, violet haze"""
    rgb = line[..., None] * WHITE + glow_small[..., None] * outer + glow_big[..., None] * far
    a = np.clip(line + glow_small * 0.9 + glow_big * 0.55, 0, 1)
    rgb = np.where(a[..., None] > 1e-4, rgb / np.maximum(a[..., None], 1e-4), 0)
    img = np.zeros(line.shape + (4,), np.float32)
    img[..., :3] = np.clip(rgb, 0, 1)
    img[..., 3] = a
    return img


# ---- The bolt

def bolt_segment(seed):
    rng = np.random.default_rng(seed)
    size = 32 * SS
    acc = np.zeros((size, size), np.float32)
    # Image rows go down: the segment runs from the bottom middle (y = 32) to the top middle (y = 0)
    mid = (16 + rng.normal(0, 4.5), 16 + rng.normal(0, 2))
    pts = midpoint_bolt((16, 32), mid, rng, 0.24, 4) + midpoint_bolt(mid, (16, 0), rng, 0.24, 4)[1:]
    pts = [(min(max(x, 4), 28), y) for x, y in pts]
    draw_path(acc, pts, 0.9)
    fork = np.zeros_like(acc)
    if rng.random() < 0.45:  # a fork off it, thinner, dying out
        start = pts[rng.integers(len(pts) // 4, len(pts) * 3 // 4)]
        ang = rng.choice([-1, 1]) * rng.uniform(0.5, 1.1) - math.pi / 2
        ln = rng.uniform(7, 12)
        end = (start[0] + math.cos(ang) * ln, start[1] + math.sin(ang) * ln)
        end = (min(max(end[0], 3), 29), end[1])
        draw_path(fork, midpoint_bolt(start, end, rng, 0.2, 3), 0.6)
        fork *= 0.7
    line = shrink(np.maximum(acc, fork))
    # wrap=True: the glow carries over the top and bottom edges into the next segment, so the joins don't show
    glow_small = np.clip(blur(line, 1.2, wrap=True) * 2.2, 0, 1)
    glow_big = np.clip(blur(line, 3.5, wrap=True) * 1.6, 0, 1)
    return colourise(line, glow_small, glow_big, far=BOLT_HAZE)


def spark_frames(frames=6, seed=40):
    rng = np.random.default_rng(seed)
    size = 32
    y, x = np.mgrid[0:size, 0:size].astype(np.float32) + 0.5 - 16
    d = np.hypot(x, y)
    th = np.arctan2(y, x)
    rays = rng.uniform(0, 2 * math.pi, 7)
    lengths = rng.uniform(6, 14, 7)
    out = []
    for f in range(frames):
        t = f / (frames - 1)
        k = (1 - t) ** 1.5
        core = np.exp(-(d / (2.5 + 3 * t)) ** 2) * k
        spikes = np.zeros_like(d)
        for a, ln in zip(rays, lengths):
            diff = np.angle(np.exp(1j * (th - a)))
            spikes += np.exp(-(diff / 0.12) ** 2) * np.clip(1 - d / (ln * (0.6 + 0.6 * t)), 0, 1)
        spikes *= k
        out.append(colourise(np.clip(core, 0, 1), np.clip(spikes, 0, 1), np.clip(core * 0.6 + spikes * 0.3, 0, 1)))
    return out


# ---- The ball

def ball_frames(frames=24, seed=7):
    """Ball lightning: core, a crackling shell, filaments turning round the core, corona"""
    rng = np.random.default_rng(seed)
    size = 96
    S = size * SS
    y, x = (np.mgrid[0:S, 0:S].astype(np.float32) + 0.5) / SS - 48
    d = np.hypot(x, y)
    th = np.arctan2(y, x)
    nfil = 7
    base = rng.uniform(0, 2 * math.pi, nfil)
    spin = rng.choice([-1, 1], nfil) * rng.integers(1, 3, nfil)  # whole turns a loop
    reach = rng.uniform(24, 42, nfil)
    phases = rng.uniform(0, 2 * math.pi, nfil)
    # The shell's crackle: noise in angle and radius, turning a whole number of times a loop
    harm = [(int(rng.integers(3, 9)), rng.uniform(0, 2 * math.pi), int(rng.choice([-2, -1, 1, 2]))) for _ in range(6)]
    out_ball, out_glow = [], []
    for f in range(frames):
        t = f / frames
        acc = np.zeros((S, S), np.float32)
        frng = np.random.default_rng(seed * 1000 + f)
        for i in range(nfil):
            # Each filament flickers: some frames it's not there
            if math.sin(2 * math.pi * 3 * t + phases[i]) < -0.55:
                continue
            a = base[i] + 2 * math.pi * spin[i] * t / 3
            ln = reach[i] * (0.8 + 0.2 * math.sin(2 * math.pi * 2 * t + phases[i]))
            start = (48 + math.cos(a) * 5, 48 + math.sin(a) * 5)
            end = (48 + math.cos(a + 0.5) * ln, 48 + math.sin(a + 0.5) * ln)
            pts = midpoint_bolt(start, end, frng, 0.18, 5)
            draw_path(acc, pts, 0.55)
            if frng.random() < 0.5:  # a twig off it
                p = pts[len(pts) // 2 + frng.integers(-4, 5)]
                ang = a + frng.choice([-1, 1]) * frng.uniform(0.6, 1.2)
                q = (p[0] + math.cos(ang) * 8, p[1] + math.sin(ang) * 8)
                draw_path(acc, midpoint_bolt(p, q, frng, 0.22, 3), 0.5)
        fil = shrink(acc)
        dd = shrink(d)
        tt = shrink(th)
        crackle = np.zeros_like(dd)
        for k, ph, sp in harm:
            crackle += np.sin(k * tt + ph + 2 * math.pi * sp * t) * np.sin(dd * 0.9 - 2 * math.pi * t * 2 + ph)
        crackle = 0.5 + 0.5 * crackle / len(harm)
        shell_r = 15 + 1.2 * math.sin(2 * math.pi * 2 * t)
        shell = np.exp(-((dd - shell_r) / 3.2) ** 2) * (0.35 + 0.65 * crackle ** 2)
        inside = np.exp(-(dd / shell_r) ** 4) * (0.25 + 0.35 * crackle)
        core = np.exp(-(dd / 4.0) ** 2)
        corona = np.exp(-(dd / 26) ** 2) * 0.45
        # Fade to nothing at the sprite's edge
        edge = np.clip((47 - dd) / 8, 0, 1)
        white = np.clip(core * 1.1 + fil * 0.9, 0, 1)
        blue = np.clip(shell * 0.9 + inside * 0.8 + blur(fil, 1.0) * 1.4, 0, 1)
        violet = np.clip(corona + blur(fil, 3.0) * 1.6, 0, 1)
        img = colourise(white * edge, blue * edge, violet * edge)
        out_ball.append(img)
        glow = img.copy()
        glow[..., 3] *= 0.9
        out_glow.append(glow)
    return out_ball, out_glow


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--preview", action="store_true")
    a = ap.parse_args()
    balls, glows = ball_frames()
    out_ball = os.path.join(ROOT, "hippiestation", "icons", "effects", "tesla_ball.dmi")
    write_dmi_sized(out_ball, 96, [("ball", balls, 1), ("glow", glows, 1)])
    segs = [(f"seg{i}", [bolt_segment(100 + i)], 1) for i in range(1, 13)]
    out_bolt = os.path.join(ROOT, "hippiestation", "icons", "effects", "tesla_bolt.dmi")
    write_dmi_sized(out_bolt, 32, segs + [("spark", spark_frames(), 1)])
    print(out_ball, os.path.getsize(out_ball) // 1024, "KB;", out_bolt, os.path.getsize(out_bolt) // 1024, "KB")
    if a.preview:
        from PIL import Image
        d = os.path.join(ROOT, "data", "previews", "tesla")
        os.makedirs(d, exist_ok=True)
        bg = np.zeros((96, 96, 3), np.float32) + 0.07
        row = []
        for f in (0, 6, 12, 18):
            im = balls[f]
            row.append(bg * (1 - im[..., 3:]) + im[..., :3] * im[..., 3:])
        Image.fromarray((np.clip(np.concatenate(row, 1), 0, 1) * 255).astype(np.uint8)).resize((384 * 4, 384), Image.NEAREST).save(os.path.join(d, "ball.png"))
        # A bolt of eight segments laid end to end, picked at random
        rng = np.random.default_rng(1)
        col = [segs[rng.integers(12)][1][0] for _ in range(8)]
        strip = np.concatenate(col, 0)
        bg2 = np.zeros(strip.shape[:2] + (3,), np.float32) + 0.07
        rgb = bg2 * (1 - strip[..., 3:]) + strip[..., :3] * strip[..., 3:]
        Image.fromarray((np.clip(rgb, 0, 1) * 255).astype(np.uint8)).resize((32 * 6, 256 * 6), Image.NEAREST).save(os.path.join(d, "bolt.png"))


if __name__ == "__main__":
    main()
