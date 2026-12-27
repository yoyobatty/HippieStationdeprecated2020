"""The gate over a set of builds: per build, the checks every map must pass; over the set, which band and pair
checks fail on most seeds (the generator's own bias, worth fixing) and which fail on one seed (noise a human map
has too). From the FDG 2024 paper "You-Only-Randomize-Once": hard rules hold on every output, statistics only
across the population (studies/generator_research_2026_12_05.md, pick 4).

    python tools/mapforge/gen/popgate.py data/mapforge/gen_night/base/*.json
    python tools/mapforge/gen/popgate.py <dir> [<dir> ...]                 # every build .json in them

Per build:
  must    function checks, network checks (engine, docks, solars, grid, atmos, walkable rooms) and the user's RULED
          checks: a station that fails one doesn't work or breaks a ruling, whatever the seed. Must be 0.
  shape   the stock-bounded whole-map checks (halls 7+ wide, open maint, dead ends, oversized rooms ...)
  band    the corpus bands (skel., share., radial., adj., space.) and pair rules (must/never touch)
  verdict PASS when must = 0 and shape + band + pair <= BAR (7: the median human map's failures on this gate, the
          user's bar since 2026-11-25).
Over the set: a band, pair or shape check is SYSTEMATIC when it fails on more than 20% of the builds (a band holds
at least 80% of the human families by construction) and on two builds at least, else it is noise. Systematic ones are listed with each
build's value against the band.
"""
import argparse
import glob
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

BAR = 7
BAND_PREFIX = ("skel.", "share.", "radial.", "adj.", "space.")
PAIR_PREFIX = ("must touch", "never touch")
SHAPE = ("core room types", "oversized rooms", "solid wall filler", "halls 7+ wide", "dead ends", "open maint",
         "ways in", "floor reached", "solars reached", "disposals outlet", "known paths")
RULED = ("vents apart", "pipes stay seen", "hull corners", "apc areas", "vents off terminals", "corridors clear")


def kind(name):
    if name.startswith(BAND_PREFIX):
        return "band"
    if name.startswith(PAIR_PREFIX):
        return "pair"
    if name in SHAPE:
        return "shape"
    return "must"          # function:, network checks, RULED, anything new: a working station needs it


def load(paths):
    files = []
    for p in paths:
        if os.path.isdir(p):
            files += sorted(glob.glob(os.path.join(p, "*.json")))
        else:
            files += sorted(glob.glob(p))
    out = []
    for f in files:
        try:
            d = json.load(open(f))
        except (OSError, ValueError):
            continue
        if "checks" in d and d["checks"]:
            out.append((os.path.splitext(os.path.basename(f))[0], d))
    return out


def judge(builds):
    rows = []
    for name, d in builds:
        fails = [c for c in d["checks"] if not c["ok"]]
        by = {"must": [], "shape": [], "band": [], "pair": []}
        for c in fails:
            by[kind(c["name"])].append(c["name"])
        soft = len(by["shape"]) + len(by["band"]) + len(by["pair"])
        rows.append(dict(name=name, must=by["must"], shape=by["shape"], band=by["band"], pair=by["pair"], soft=soft,
                         ok=not by["must"] and soft <= BAR))
    return rows


def population(builds):
    n = len(builds)
    seen = {}
    for name, d in builds:
        for c in d["checks"]:
            k = kind(c["name"])
            if k == "must":
                continue
            s = seen.setdefault(c["name"], dict(kind=k, fails=[], values={}))
            s["values"][name] = c.get("value")
            if not c["ok"]:
                s["fails"].append(name)
    sysm, noise = [], []
    for nm, s in seen.items():
        if not s["fails"]:
            continue
        # (and on two builds at least: of 4 builds, one fail is 25%)
        (sysm if len(s["fails"]) > 0.2 * n and len(s["fails"]) >= 2 else noise).append((nm, s))
    sysm.sort(key=lambda t: (-len(t[1]["fails"]), t[0]))
    noise.sort(key=lambda t: t[0])
    return sysm, noise


def report(paths, out=print):
    builds = load(paths)
    if not builds:
        out("no build reports found")
        return 1
    try:
        import gate as G
        lohi = {k: v for k, v in G.bands()[0].items()}
    except Exception:      # noqa: BLE001  (the report still works without the band table)
        lohi = {}
    rows = judge(builds)
    out("%-24s %-6s %4s %5s %5s %5s   %s" % ("build", "", "must", "shape", "band", "pair", "must fails"))
    for r in rows:
        out("%-24s %-6s %4d %5d %5d %5d   %s" % (r["name"], "PASS" if r["ok"] else "FAIL", len(r["must"]),
                                               len(r["shape"]), len(r["band"]), len(r["pair"]),
                                               ", ".join(r["must"]) or "-"))
    out("passed %d of %d (must 0, shape+band+pair <= %d)" % (sum(r["ok"] for r in rows), len(rows), BAR))
    sysm, noise = population(builds)
    out("")
    out("SYSTEMATIC (fails on more than 20%% of %d builds): the generator's bias" % len(builds))
    for nm, s in sysm:
        lo, hi = lohi.get(nm, (None, None))[:2] if nm in lohi else (None, None)
        band = "" if lo is None else "  band %.3g..%.3g" % (lo, hi)
        vals = "  ".join("%s=%s" % (b.replace("gen_hub_", ""), _fmt(v)) for b, v in s["values"].items())
        out("  %-34s %-5s %d/%d%s   %s" % (nm, s["kind"], len(s["fails"]), len(builds), band, vals))
    out("noise (one build, or one in five or fewer): %s" % (", ".join("%s (%s)" % (nm, ",".join(
        b.replace("gen_hub_", "") for b in s["fails"])) for nm, s in noise) or "none"))
    return 0 if all(r["ok"] for r in rows) else 1


def _fmt(v):
    if isinstance(v, float):
        return "%.3g" % v
    return str(v)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("paths", nargs="+")
    a = ap.parse_args(argv)
    return report(a.paths)


if __name__ == "__main__":
    sys.exit(main())
