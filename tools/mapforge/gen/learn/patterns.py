"""Unseen patterns: the 2x2 and 3x3 windows of tile kinds that no human map has.

Every station tile is one kind: space (S), wall (W), glass (G), airlock or edge door (D), floor (F). Every 2x2 and
3x3 window of the 38 human maps (parse.humans()) is counted once per map, turned and mirrored to one canonical form
(so a pattern and its mirror image are the same pattern). A window in a generated map whose pattern occurs on fewer
than SUPPORT human maps is a fault: diagonal wall joins, doubled walls, one-tile slivers, doors into walls, glass
ending in mid-air all show as such windows, without a rule for each.

    python tools/mapforge/gen/learn/patterns.py --calibrate        # each human map against the other 37
    python tools/mapforge/gen/learn/patterns.py <map.dmm> [--list]  # a map's unseen windows
    python tools/mapforge/gen/learn/patterns.py --table            # rebuild the cached table

faults(m) -> [(x, y, why)] (x, y: the window's centre for 3x3, its top-left tile for 2x2; why: the pattern drawn as
rows from the top, e.g. "WWF/FWF/FFF"). rate(m): faults per 1000 station tiles, the number calibrate() measures on
the human maps (each one against the other 37), so a generated map is judged against the humans' own spread.
The table is cached in data/mapforge/patterns_table.npz, keyed by the human maps' file hashes.
"""
import argparse
import hashlib
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
for p_ in (os.path.join(HERE, "..", ".."), os.path.join(HERE, "..")):
    if p_ not in sys.path:
        sys.path.insert(0, p_)
from forge import dmm, parse  # noqa: E402

KINDS = "SWGDF"
S, W, G, D, F = range(5)
SUPPORT = 2          # a pattern on fewer human maps than this is unseen (one map's quirk is not a habit)
CACHE = os.path.join(parse.ROOT, "data", "mapforge", "patterns_table.npz")
ROCK = ("/turf/closed/mineral", "/turf/closed/indestructible/rock", "/turf/open/floor/plating/asteroid",
        "/turf/open/floor/plating/snowed", "/turf/open/floor/plating/ice", "/turf/open/misc")
OFF_STATION = ("shuttle", "solar")


def _station_group(g):
    return g is not None and g not in OFF_STATION and not g.startswith("other:")


def grid(sm):
    """(kinds [H, W] int8 with row 0 = map y 1, station mask [H, W] bool) of a SemanticMap. Outside the station reads
    as space (planet rock and snow round a station are its setting, not its mapping), as forge/tensor.py does."""
    Wd, Hd = sm.m.maxx, sm.m.maxy
    k = np.zeros((Hd, Wd), dtype=np.int8)
    st = np.zeros((Hd, Wd), dtype=bool)
    for (x, y), c in sm.cls.items():
        if not (1 <= x <= Wd and 1 <= y <= Hd):
            continue
        g = sm.group.get((x, y))
        on = _station_group(g)
        if c == "S":
            v = S
        elif c == "W":
            v = G if (x, y) in sm.glass else W
            if v == W and not on:
                t = sm.m.get(x, y, sm.z)
                if t is not None and t.turf is not None and t.turf.path.startswith(ROCK):
                    v = S
        elif c == "D":
            v = D
        else:
            v = F if on or g is not None else S
            if v == F and g is None:
                v = S
        k[y - 1, x - 1] = v
        st[y - 1, x - 1] = on and c in ("F", "D")
    return k, st


def _perms(n):
    """The 8 turns and mirrors of an n x n window as index permutations of its cells (row-major, row 0 = top)."""
    idx = np.arange(n * n).reshape(n, n)
    out = []
    for flip in (False, True):
        a = idx[:, ::-1] if flip else idx
        for r in range(4):
            out.append(np.rot90(a, r).reshape(-1))
    return out


PERMS = {2: _perms(2), 3: _perms(3)}


def codes(k, st, n):
    """Canonical codes of every n x n window that touches station floor: (codes [N] int64, centre rows, cols).
    Windows are read top row first (map y high to low), so 'why' strings read like the map."""
    top = k[::-1]                     # row 0 = top of the map
    stt = st[::-1]
    Hh, Ww = top.shape
    if Hh < n or Ww < n:
        return np.zeros(0, np.int64), np.zeros(0, int), np.zeros(0, int)
    cells = [top[i:Hh - n + 1 + i, j:Ww - n + 1 + j].astype(np.int64) for i in range(n) for j in range(n)]
    touch = np.zeros((Hh - n + 1, Ww - n + 1), dtype=bool)
    for i in range(n):
        for j in range(n):
            touch |= stt[i:Hh - n + 1 + i, j:Ww - n + 1 + j]
    pw = 5 ** np.arange(n * n, dtype=np.int64)
    best = None
    for perm in PERMS[n]:
        c = sum(cells[perm[q]] * pw[q] for q in range(n * n))
        best = c if best is None else np.minimum(best, c)
    rr, cc = np.nonzero(touch)
    return best[rr, cc], rr, cc


def draw(code, n):
    ks = []
    for _ in range(n * n):
        ks.append(KINDS[code % 5])
        code //= 5
    return "/".join("".join(ks[r * n:(r + 1) * n]) for r in range(n))


def _humans_key():
    h = hashlib.sha1()
    for name in parse.humans():
        cm = parse.corpus_maps().get(name)
        path = cm["path"] if cm else parse.map_path(name)
        h.update(name.encode())
        h.update(str(os.path.getsize(path)).encode())
        h.update(str(int(os.path.getmtime(path))).encode())
    return h.hexdigest()[:16]


_TABLE = None


def table(rebuild=False, quiet=True):
    """{n: (sorted unique codes, support = how many human maps have each)}, plus per map its code set sizes."""
    global _TABLE
    if _TABLE is not None and not rebuild:
        return _TABLE
    key = _humans_key()
    if not rebuild and os.path.exists(CACHE):
        z = np.load(CACHE, allow_pickle=False)
        if str(z["key"]) == key:
            _TABLE = {n: (z["codes%d" % n], z["support%d" % n]) for n in (2, 3)}
            return _TABLE
    per = {2: [], 3: []}
    for name in parse.humans():
        sm = parse.load(name)
        k, st = grid(sm)
        for n in (2, 3):
            per[n].append(np.unique(codes(k, st, n)[0]))
        if not quiet:
            print("  %-28s %6d 3x3 patterns" % (name, len(per[3][-1])), flush=True)
    _TABLE = {}
    save = {"key": np.array(key)}
    for n in (2, 3):
        allc = np.concatenate(per[n])
        u, cnt = np.unique(allc, return_counts=True)
        _TABLE[n] = (u, cnt)
        save["codes%d" % n], save["support%d" % n] = u, cnt
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    np.savez_compressed(CACHE, **save)
    return _TABLE


def support_of(c, n):
    u, cnt = table()[n]
    i = np.searchsorted(u, c)
    i = np.clip(i, 0, len(u) - 1)
    return np.where(u[i] == c, cnt[i], 0)


def unseen(k, st, n, minus_self=False, support=SUPPORT):
    """Rows, cols (top-based) and codes of the windows whose pattern has fewer than `support` human maps. minus_self:
    the map is itself one of the humans (calibration leaves it out)."""
    c, rr, cc = codes(k, st, n)
    s = support_of(c, n)
    if minus_self:
        s = s - 1
    bad = s < support
    return rr[bad], cc[bad], c[bad]


def faults(m, support=SUPPORT, sm=None):
    """[(x, y, why)] of a map's unseen windows; overlapping 3x3 windows over one 2x2 fault are kept (each is a place
    to look) but a 3x3 window is only reported when no 2x2 window inside it is already unseen."""
    sm = sm or parse.SemanticMap(m, "")
    k, st = grid(sm)
    H = k.shape[0]
    out = []
    r2, c2, k2 = unseen(k, st, 2, support=support)
    bad2 = set(zip(r2.tolist(), c2.tolist()))
    for r, c, code in zip(r2.tolist(), c2.tolist(), k2.tolist()):
        out.append((c + 1, H - r, "2x2 " + draw(code, 2)))
    r3, c3, k3 = unseen(k, st, 3, support=support)
    for r, c, code in zip(r3.tolist(), c3.tolist(), k3.tolist()):
        if any((r + i, c + j) in bad2 for i in (0, 1) for j in (0, 1)):
            continue
        out.append((c + 2, H - r - 1, "3x3 " + draw(code, 3)))
    return out


def rate(m, sm=None, support=SUPPORT):
    sm = sm or parse.SemanticMap(m, "")
    n = len(faults(m, support, sm))
    return 1000.0 * n / max(1, len(sm.station_tiles()))


def calibrate(support=SUPPORT, quiet=False):
    """Each human map's unseen windows against the other 37, per 1000 station tiles: the bar a generated map is held
    to. Returns {map: rate} and prints the spread."""
    table(quiet=quiet)
    out = {}
    for name in parse.humans():
        sm = parse.load(name)
        k, st = grid(sm)
        H = k.shape[0]
        r2, c2, _ = unseen(k, st, 2, minus_self=True, support=support)
        bad2 = set(zip(r2.tolist(), c2.tolist()))
        r3, c3, _ = unseen(k, st, 3, minus_self=True, support=support)
        n3 = sum(1 for r, c in zip(r3.tolist(), c3.tolist())
                 if not any((r + i, c + j) in bad2 for i in (0, 1) for j in (0, 1)))
        n = len(bad2) + n3
        out[name] = 1000.0 * n / max(1, len(sm.station_tiles()))
        if not quiet:
            print("%-28s %5d unseen (2x2 %4d, 3x3 %4d)  %6.2f per 1000 station tiles" % (
                name, n, len(bad2), n3, out[name]), flush=True)
        del H
    v = sorted(out.values())
    if not quiet:
        print("human spread per 1000 tiles: min %.2f  q25 %.2f  median %.2f  q75 %.2f  max %.2f" % (
            v[0], v[len(v) // 4], v[len(v) // 2], v[3 * len(v) // 4], v[-1]))
    return out


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("map", nargs="?")
    ap.add_argument("--calibrate", action="store_true")
    ap.add_argument("--table", action="store_true")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--support", type=int, default=SUPPORT)
    a = ap.parse_args(argv)
    if a.table:
        table(rebuild=True, quiet=False)
    if a.calibrate:
        calibrate(a.support)
    if a.map:
        m = dmm.read(a.map)
        sm = parse.SemanticMap(m, "")
        fl = faults(m, a.support, sm)
        from collections import Counter
        print("%s: %d unseen windows, %.2f per 1000 station tiles" % (
            a.map, len(fl), 1000.0 * len(fl) / max(1, len(sm.station_tiles()))))
        for why, n in Counter(w for _, _, w in fl).most_common(25):
            print("  %4d  %s" % (n, why))
        if a.list:
            for x, y, w in fl:
                print("  %d,%d  %s" % (x, y, w))
    return 0


if __name__ == "__main__":
    sys.exit(main())
