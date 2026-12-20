"""Reads the combined challenge (gym/crew_challenge.dm, crew-challenge=1) out of Bot Shift batches, side by side.

Usage: python tools/bot_gym/crew_challenge.py <batch dir> [batch dir...] [--runs]

For each batch: how long Medbay's power took to come back, how the hurt ones fared, and how long the attacker was at it.
--runs prints every run's own lines too.
A room or a patient that never got seen to is counted, not left out of the times quietly.
"""
import glob
import os
import re
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import logread  # noqa: E402


def seconds(text):
    m = re.match(r"(?:(\d+)m )?(\d+)s", text)
    return int(m.group(1) or 0) * 60 + int(m.group(2)) if m else None


def read_run(run):
    out = {"power": [], "apcs": 0, "treated": [], "hurt": 0, "died": 0, "fight": None, "how": None, "lines": [], "started": False}
    path = logread.find(run, "game")
    if not path:
        return out
    for line in logread.lines(path):
        if "CREW CHALLENGE:" not in line:
            continue
        text = line.split("CREW CHALLENGE:", 1)[1].strip()
        out["started"] = True
        out["lines"].append(text)
        m = re.search(r"power: (\d+) APC", text)
        if m:
            out["apcs"] = int(m.group(1))
        m = re.search(r"power: .* is back after (.+?) on a", text)
        if m:
            out["power"].append(seconds(m.group(1)))
        if re.search(r"hurt: .* is the (engineer|casualty)", text):
            out["hurt"] += 1
        m = re.search(r"hurt: .* is patched up after (.+)$", text)
        if m:
            out["treated"].append(seconds(m.group(1)))
        if re.search(r"hurt: .* died after", text):
            out["died"] += 1
        m = re.search(r"threat: .* is (dead|cuffed|down|gone from Medbay) after (.+)$", text)
        if m:
            out["how"], out["fight"] = m.group(1), seconds(m.group(2))
    return out


def middle(values):
    return "-" if not values else "%d s (worst %d)" % (statistics.median(values), max(values))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        print(__doc__)
        return 2
    for batch in args:
        runs = sorted(glob.glob(os.path.join(batch, "run*")), key=lambda p: int(re.sub(r"\D", "", os.path.basename(p)) or 0))
        read = [(r, read_run(r)) for r in (runs or [batch])]
        went = [d for _, d in read if d["started"]]
        power = [p for d in went for p in d["power"]]
        treated = [t for d in went for t in d["treated"]]
        apcs = sum(d["apcs"] for d in went)
        hurt = sum(d["hurt"] for d in went)
        ends = {}
        for d in went:
            ends[d["how"] or "still at it"] = ends.get(d["how"] or "still at it", 0) + 1
        print("%s: %d shifts, the challenge started in %d" % (batch, len(read), len(went)))
        print("  power:  %d of %d rooms back, median %s" % (len(power), apcs, middle(power)))
        print("  hurt:   %d of %d patched up, median %s, %d died" % (len(treated), hurt, middle(treated), sum(d["died"] for d in went)))
        print("  attack: %s; lasted %s" % (", ".join("%s %d" % e for e in sorted(ends.items())), middle([d["fight"] for d in went if d["fight"] is not None])))
        if "--runs" in sys.argv:
            for r, d in read:
                print("  " + os.path.basename(r))
                for text in d["lines"]:
                    print("    " + text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
