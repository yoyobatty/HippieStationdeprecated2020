"""Forced (hard) deletes in Bot Shift batches, from each shift's qdel.log: how many, what they cost, which types, which shifts.

Usage: python tools/gc_hunt/batch_hard_deletes.py <batch dir> [batch dir...] [--type TEXT] [--top N]
  python tools/gc_hunt/batch_hard_deletes.py data/logs/shift_batch/atl_after data/logs/shift_batch/atl_after2 --type machinery/door

Per batch: shifts, hard deletes and the server time they took, the types with the most, and the BOT AI EXCEPTION lines in runtime.log
(an exception often leaves something half let go of). With --type, only types whose path holds TEXT, each shift's share listed too:
a whole batch's count that's all one shift is one event, not a trend (atl_after2: all 17 door ones were the Free Golem Ship in run5).
Pass Windows paths (H:/...) to a Windows python: it can't read Git Bash's /h/... ones, and a glob over them finds no shifts.
Then tools/gc_hunt/gc_hunt.dm to find what holds a type (tools/atlas/run.sh's EXTRA_DM builds it into the atlas self-check).
"""
import argparse
import glob
import os
import re


def read_qdel_log(path):
    """{type path: (hard deletes, ms)} for one shift's qdel.log"""
    out = {}
    current = None
    try:
        lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    except OSError:
        return out
    for line in lines:
        m = re.search(r"Path: (\S+)", line)
        if m:
            current = m.group(1)
            continue
        if not current:
            continue
        m = re.search(r"Total Hard Deletes (\d+)", line)
        if m:
            n, ms = out.get(current, (0, 0.0))
            out[current] = (n + int(m.group(1)), ms)
        m = re.search(r"Time Spent Hard Deleting: ([\d.]+)ms", line)
        if m:
            n, ms = out.get(current, (0, 0.0))
            out[current] = (n, ms + float(m.group(1)))
    return out


def count_exceptions(path):
    kinds = {}
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                if "BOT AI EXCEPTION" in line:
                    k = re.sub(r".*?\): ", "", line.strip(), count=1)[:80]
                    kinds[k] = kinds.get(k, 0) + 1
    except OSError:
        pass
    return kinds


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("batches", nargs="+")
    ap.add_argument("--type", default="", help="only type paths holding this text, with each shift's share")
    ap.add_argument("--top", type=int, default=5, help="how many types to list (default 5)")
    args = ap.parse_args()
    for batch in args.batches:
        runs = sorted(glob.glob(os.path.join(batch, "run*")), key=lambda p: int(re.sub(r"\D", "", os.path.basename(p)) or 0))
        by_type = {}
        by_run = {}
        exceptions = {}
        for run in runs:
            for path, (n, ms) in read_qdel_log(os.path.join(run, "qdel.log")).items():
                if args.type and args.type not in path:
                    continue
                t_n, t_ms = by_type.get(path, (0, 0.0))
                by_type[path] = (t_n + n, t_ms + ms)
                if n:
                    by_run.setdefault(os.path.basename(run), []).append((n, path))
            for k, v in count_exceptions(os.path.join(run, "runtime.log")).items():
                exceptions[k] = exceptions.get(k, 0) + v
        total = sum(n for n, _ in by_type.values())
        total_ms = sum(ms for _, ms in by_type.values())
        label = f" of types holding {args.type!r}" if args.type else ""
        print(f"{os.path.basename(batch.rstrip('/'))}: {len(runs)} shifts; {total} hard deletes{label} ({total_ms / 1000:.1f} s); "
              f"{sum(exceptions.values())} BOT AI EXCEPTION lines")
        for path, (n, ms) in sorted(by_type.items(), key=lambda x: -x[1][0])[:args.top]:
            if n:
                print(f"   {n:5d} ({ms / 1000:5.1f} s)  {path}")
        if args.type:
            for run, items in by_run.items():
                print(f"   {run}: " + ", ".join(f"{n} {p}" for n, p in sorted(items, reverse=True)))
        for k, v in sorted(exceptions.items(), key=lambda x: -x[1])[:3]:
            print(f"   exception x{v}: {k}")


if __name__ == "__main__":
    main()
