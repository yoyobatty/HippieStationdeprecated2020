"""Renders the black hole that replaces the singularity's sprite: a Schwarzschild black hole with a thin accretion disk, ray traced.

    python tools/blackhole_gen/blackhole.py [--size 320] [--frames 24] [--preview]     (from the repo root)

Writes hippiestation/icons/effects/black_hole.dmi: "hole" (the hole, its disk and photon ring, animated), "glow" (the same
lit parts for the emissive planes), and "lens" (a displacement map: how far the light from behind is bent, read by the floor
and game world planes). --preview also writes data/previews/black_hole/*.png.

The physics, in units of the hole's mass (M = 1, horizon at r = 2):
- Each ray from the camera is traced back along a null geodesic, u'' = 3u^2 - u (u = 1/r, against the angle phi in the ray's
  own plane), once for each impact parameter b and kept in a table, since every ray with the same b bends the same way.
- The ray's plane holds the line of sight and the pixel's direction on the sky; the disk's plane cuts it along one line, so
  the ray crosses the disk at phi_c + k*pi. The first crossing between the disk's inner and outer edge is what the pixel shows:
  k = 0 the disk itself, k = 1 its far side seen over the top and under the hole, k = 2.. the thin photon ring.
- Rays with b under 3*sqrt(3) fall in: the shadow, black.
- The disk is a Novikov-Thorne-like thin disk from the innermost stable orbit (r = 6) out: temperature ~ (r^-3 (1 - sqrt(6/r)))^(1/4),
  seen shifted by g = Doppler (its orbit, v = sqrt(1/(r - 2))) times gravitational redshift; brightness ~ g^4, colour from g*T.
  So the side coming at the camera is brighter and bluer, the far side dimmer and redder, as in renders of real ones.
- Streaks in the disk turn with the orbit, faster inside (Kepler: angular speed ~ r^-1.5), each ring a whole number of turns a
  loop so the animation repeats without a jump.
- The lens map is the thin-lens deflection of the light from behind: a point theta from the middle shows what's at
  theta - theta_E^2 / theta (theta_E the Einstein radius), the shift capped at the filter's size.
"""
import argparse
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "fxgraph"))
from fxgraph.export import write_dmi  # noqa: E402  (the same .dmi writer fxgraph uses)

B_CRIT = 3 * math.sqrt(3)
R_IN, R_OUT = 6.0, 22.0


def geodesic_table(b_values, dphi=0.0025, phi_max=5 * math.pi):
    """u(phi) for each impact parameter, from the camera (u = 0 at phi = 0) until the ray falls in (u >= 0.5) or flies away
    (u back to 0). NaN past the end."""
    n = int(phi_max / dphi) + 1
    b = np.asarray(b_values, np.float64)
    table = np.full((len(b), n), np.nan, np.float32)
    u = np.zeros_like(b)
    du = 1.0 / b
    alive = np.ones(len(b), bool)
    table[:, 0] = 0.0

    def f(u_, du_):
        return du_, 3 * u_ * u_ - u_
    for j in range(1, n):
        # Runge-Kutta 4 on (u, u'), every impact parameter at once
        k1 = f(u, du)
        k2 = f(u + 0.5 * dphi * k1[0], du + 0.5 * dphi * k1[1])
        k3 = f(u + 0.5 * dphi * k2[0], du + 0.5 * dphi * k2[1])
        k4 = f(u + dphi * k3[0], du + dphi * k3[1])
        u = u + dphi / 6 * (k1[0] + 2 * k2[0] + 2 * k3[0] + k4[0])
        du = du + dphi / 6 * (k1[1] + 2 * k2[1] + 2 * k3[1] + k4[1])
        alive &= (u < 0.5) & (u >= 0)
        if not alive.any():
            break
        table[alive, j] = u[alive]
    return table, dphi


BLACKBODY = np.array([  # seen temperature -> colour: the warm palette of hot gas, deep red to blue-white
    (0.45, (0.55, 0.06, 0.01)),
    (0.75, (0.95, 0.30, 0.05)),
    (1.05, (1.00, 0.58, 0.18)),
    (1.35, (1.00, 0.80, 0.45)),
    (1.70, (1.00, 0.95, 0.85)),
    (2.20, (0.86, 0.92, 1.00)),
], dtype=object)


def blackbody(t):
    """Colour of gas at seen temperature t (1 about orange-gold), along BLACKBODY"""
    pos = np.array([p for p, _ in BLACKBODY], np.float64)
    cols = np.array([c for _, c in BLACKBODY], np.float64)
    return np.stack([np.interp(t, pos, cols[:, c]) for c in range(3)], -1)


def ring_noise(theta, logr, seed, frame, frames):
    """Streaks along the disk: noise in (angle, log radius), each ring turning a whole number of times a loop, faster inside"""
    rng = np.random.default_rng(seed)
    out = np.zeros_like(theta)
    r = np.exp(logr)
    turns = np.maximum(1, np.round(5 * (R_IN / r) ** 1.5))
    ang = theta - 2 * math.pi * turns * frame / frames
    amp, total = 1.0, 0.0
    for octave in range(5):
        k_theta = 3 * 2 ** octave
        k_r = 6 * 2 ** octave
        ph = rng.random(4) * 2 * math.pi
        out += amp * (np.sin(k_theta * ang + k_r * logr * 1.7 + ph[0]) * np.cos(k_r * logr + ph[1])
                      + 0.6 * np.sin(2 * k_r * logr + 0.5 * k_theta * ang + ph[2]))
        total += amp * 1.6
        amp *= 0.55
    return 0.5 + 0.5 * out / total


def render(size=320, frames=24, inclination=80.0, fov=26.0, seed=4):
    """(frames, size, size, 4) hole images, (frames, ..) glow images, and the (size, size, 4) lens map"""
    half = size / 2
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float64)
    # Sky coordinates in M: x right, y up
    ax = (xx + 0.5 - half) / half * fov
    ay = -(yy + 0.5 - half) / half * fov
    b = np.hypot(ax, ay)
    b_values = np.concatenate([np.linspace(0.05, B_CRIT - 0.02, 150), np.linspace(B_CRIT - 0.02, B_CRIT + 0.3, 500),
                               np.linspace(B_CRIT + 0.3, fov * 1.5, 500)])
    table, dphi = geodesic_table(b_values)
    inc = math.radians(inclination)
    n = np.array([0.0, 0.0, 1.0])  # towards the camera
    N = np.array([0.0, math.sin(inc), math.cos(inc)])  # the disk's normal
    ex = np.array([1.0, 0.0, 0.0])  # in the disk
    ey = np.cross(N, ex)
    with np.errstate(invalid="ignore", divide="ignore"):
        e2 = np.stack([ax / b, ay / b, np.zeros_like(b)], -1)
    nN = float(n @ N)
    e2N = e2 @ N
    phi_c = np.mod(np.arctan2(-nN, e2N), math.pi)
    bi = np.clip(np.searchsorted(b_values, b), 1, len(b_values) - 1)
    # Nearest of the two table rows round b
    lo = b_values[bi - 1]
    hi = b_values[bi]
    bi = np.where(np.abs(b - lo) < np.abs(b - hi), bi - 1, bi)

    hit_r = np.full(b.shape, np.nan)
    hit_theta = np.zeros(b.shape)
    hit_k = np.full(b.shape, -1)
    doppler_g = np.ones(b.shape)
    for k in range(4):
        phi = phi_c + k * math.pi
        j = np.round(phi / dphi).astype(int)
        valid = (j < table.shape[1]) & np.isnan(hit_r)
        jj = np.clip(j, 0, table.shape[1] - 1)
        u = table[bi, jj]
        r = np.where(valid & ~np.isnan(u) & (u > 0), 1.0 / np.maximum(u, 1e-9), np.nan)
        on = (r >= R_IN) & (r <= R_OUT)
        if not on.any():
            continue
        cos_p, sin_p = np.cos(phi), np.sin(phi)
        X = r[..., None] * (cos_p[..., None] * n + sin_p[..., None] * e2)
        th = np.arctan2(X @ ey, X @ ex)
        # The photon's direction at the disk, towards the camera: back along the traced path, -dP/dphi
        u_next = table[bi, np.clip(jj + 1, 0, table.shape[1] - 1)]
        dudphi = (u_next - u) / dphi
        drdphi = -dudphi / np.maximum(u * u, 1e-9)
        dP = drdphi[..., None] * (cos_p[..., None] * n + sin_p[..., None] * e2) + r[..., None] * (-sin_p[..., None] * n + cos_p[..., None] * e2)
        kvec = -dP / np.maximum(np.linalg.norm(dP, axis=-1, keepdims=True), 1e-9)
        t_hat = np.cross(N, X)
        t_hat /= np.maximum(np.linalg.norm(t_hat, axis=-1, keepdims=True), 1e-9)
        v = np.sqrt(1.0 / np.maximum(r - 2.0, 1e-3))
        v = np.minimum(v, 0.95)
        gamma = 1 / np.sqrt(1 - v * v)
        cosang = np.sum(t_hat * kvec, -1)
        g = np.sqrt(np.maximum(1 - 3.0 / r, 0.05)) / (gamma * (1 - v * cosang))  # Doppler and redshift for a circular orbit
        take = on & np.isnan(hit_r)
        hit_r = np.where(take, r, hit_r)
        hit_theta = np.where(take, th, hit_theta)
        hit_k = np.where(take, k, hit_k)
        doppler_g = np.where(take, g, doppler_g)

    # Every ray under the critical impact parameter falls in: the shadow
    shadow = (b < B_CRIT) & np.isnan(hit_r)

    render.debug = {"g": doppler_g, "k": hit_k, "r": hit_r, "shadow": shadow}
    r = np.nan_to_num(hit_r, nan=R_OUT)
    temp = (r ** -3 * np.clip(1 - np.sqrt(R_IN / r), 0, None)) ** 0.25
    temp /= (temp.max() if np.isfinite(temp.max()) and temp.max() > 0 else 1)
    on_disk = ~np.isnan(hit_r)
    edge_fade = np.clip((R_OUT - r) / 6.0, 0, 1) ** 1.3 * np.clip((r - R_IN) / 0.5, 0, 1)
    # The photon ring: light that went round the hole once or more, piled up just outside the shadow; a pixel or so wide.
    # Brighter on the side coming at the camera (the left here), like the disk
    ring = np.exp(-(((b - (B_CRIT + 0.1)) / 0.11) ** 2)) * (0.62 + 0.38 * (-ax / np.maximum(b, 1e-6)))
    flux_scale = None
    holes, glows = [], []
    for f in range(frames):
        streak = ring_noise(hit_theta, np.log(r), seed, f, frames)
        dens = 0.2 + 1.5 * streak ** 2.2
        # Seen flux: the thin disk's (temperature^4) times g^3 for beaming and redshift; colour from the seen temperature
        flux = doppler_g ** 4 * temp ** 4 * dens * edge_fade
        flux = np.where(hit_k >= 1, flux * 1.15, flux)
        if flux_scale is None:
            flux_scale = float(np.percentile(flux[on_disk], 99.3)) if on_disk.any() else 1.0
        level = flux / flux_scale
        lum = 1 - np.exp(-3.2 * level)  # soft roll-off: the bright side stays white instead of clipping flat
        col = blackbody(0.25 + 1.45 * temp ** 1.3 * doppler_g ** 1.5 * (0.85 + 0.3 * streak))
        alpha = np.clip(lum * 1.7, 0, 1) * on_disk
        rgb = np.where(on_disk[..., None], col * (lum / np.maximum(alpha, 1e-4))[..., None], 0)
        img = np.zeros((size, size, 4), np.float32)
        img[..., :3] = np.clip(rgb, 0, 1)
        img[..., 3] = alpha
        # The ring over it, in the white-gold of the hottest gas
        ring_a = np.clip(ring * 1.1, 0, 1) * ~on_disk
        ring_col = np.array([1.0, 0.93, 0.78])
        img[..., :3] = img[..., :3] * (1 - ring_a[..., None]) + ring_col * ring_a[..., None]
        img[..., 3] = np.maximum(img[..., 3], ring_a)
        img[shadow & (ring_a < 0.05)] = (0, 0, 0, 1)
        holes.append(img)
        glow = img.copy()
        glow[shadow & (ring_a < 0.05)] = 0
        glows.append(glow)
    holes = np.stack(holes)
    glows = np.stack(glows)
    holes = soften(holes)
    glows = soften(glows)
    lens = lens_map(size, fov)
    return holes, glows, lens


def soften(imgs):
    """A light 3x3 blur, premultiplied: the ray tracer's hard pixel edges, as a lens would"""
    pm = imgs.copy()
    pm[..., :3] *= pm[..., 3:]
    k = np.array([0.25, 0.5, 0.25], np.float32)
    for axis in (1, 2):
        pm = sum(np.roll(pm, d, axis=axis) * w for d, w in zip((-1, 0, 1), k))
    out = pm.copy()
    out[..., :3] = np.where(pm[..., 3:] > 1e-5, pm[..., :3] / np.maximum(pm[..., 3:], 1e-5), 0)
    return np.clip(out, 0, 1)


def lens_map(size, fov, theta_e=None):
    """Displacement map for BYOND's displace filter: red pushes sideways, green up and down, 0.5 none. A point at theta from the
    middle shows what's theta_E^2/theta nearer the middle (thin lens), as a share of the filter's size (the sprite's half width)"""
    half = size / 2
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float64)
    dx = (xx + 0.5 - half) / half
    dy = -(yy + 0.5 - half) / half
    t = np.hypot(dx, dy)
    theta_e = theta_e or (2 * B_CRIT / fov)  # the Einstein radius, a little past the shadow, as a share of the half width
    shift = np.where(t > 1e-6, theta_e * theta_e / np.maximum(t, 1e-6), 0)
    shift = np.minimum(shift, 0.42)  # inside, the hole's own sprite covers it anyway
    fade = np.clip((1 - t) / 0.35, 0, 1) ** 1.5  # nothing at the sprite's edge, so no seam
    sx = -dx / np.maximum(t, 1e-6) * shift * fade  # towards the middle: the light from behind came round it
    sy = -dy / np.maximum(t, 1e-6) * shift * fade
    img = np.zeros((size, size, 4), np.float32)
    img[..., 0] = 0.5 + 0.5 * sx
    img[..., 1] = 0.5 + 0.5 * sy
    img[..., 2] = 0.5
    img[..., 3] = 1.0
    return img


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--size", type=int, default=320)
    ap.add_argument("--frames", type=int, default=24)
    ap.add_argument("--inclination", type=float, default=80.0)
    ap.add_argument("--preview", action="store_true")
    ap.add_argument("--out", default=os.path.join(ROOT, "hippiestation", "icons", "effects", "black_hole.dmi"))
    a = ap.parse_args()
    holes, glows, lens = render(a.size, a.frames, a.inclination)
    write_dmi_sized(a.out, a.size, [("hole", list(holes), 2), ("glow", list(glows), 2), ("lens", [lens], 1)])
    print(a.out, os.path.getsize(a.out) // 1024, "KB")
    if a.preview:
        from PIL import Image
        d = os.path.join(ROOT, "data", "previews", "black_hole")
        os.makedirs(d, exist_ok=True)
        bg = np.zeros((a.size, a.size, 3), np.float32) + np.array([0.08, 0.08, 0.1])
        for i in (0, a.frames // 2):
            im = holes[i]
            rgb = bg * (1 - im[..., 3:]) + im[..., :3] * im[..., 3:]
            Image.fromarray((rgb * 255).astype(np.uint8)).save(os.path.join(d, f"hole_{i}.png"))
        Image.fromarray((lens[..., :3] * 255).astype(np.uint8)).save(os.path.join(d, "lens.png"))


def write_dmi_sized(path, size, states):
    """write_dmi for one icon size other than 32"""
    import fxgraph.export as ex
    old = ex.TILE
    ex.TILE = size
    try:
        ex.write_dmi(path, states)
    finally:
        ex.TILE = old


if __name__ == "__main__":
    main()
