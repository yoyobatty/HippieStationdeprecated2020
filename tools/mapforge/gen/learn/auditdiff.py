"""The generator's audit (gen/audit.py) on two maps side by side: what a pass (agent furnishing, tidy, a hand edit) added
and removed.

    python tools/mapforge/gen/learn/auditdiff.py <before.dmm> <after.dmm> [--list]

Prints per audit category: count before, count after, new, gone; then the function checks that changed (ok/fail and
their numbers). --list prints every new finding (map x,y and text), for handing back to whoever made the change.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(HERE, "..", "..", "station"))
from forge import dmm  # noqa: E402
import audit as AU  # noqa: E402


def entries(a):
    out = {}
    for k, v in a.items():
        if isinstance(v, list):
            out[k] = {repr(e): e for e in v if isinstance(e, tuple) and len(e) >= 3}
    return out


def main(argv):
    full = "--list" in argv
    argv = [a for a in argv if not a.startswith("--")]
    a0, a1 = AU.audit(dmm.read(argv[0])), AU.audit(dmm.read(argv[1]))
    e0, e1 = entries(a0), entries(a1)
    print("%-16s %7s %7s %5s %5s" % ("category", "before", "after", "new", "gone"))
    new_all = []
    for k in sorted(set(e0) | set(e1)):
        b, c = e0.get(k, {}), e1.get(k, {})
        new = [c[r] for r in c if r not in b]
        gone = [r for r in b if r not in c]
        if b or c:
            print("%-16s %7d %7d %5d %5d" % (k, len(b), len(c), len(new), len(gone)))
        new_all += [(k, e) for e in new]
    f0 = {c["name"]: c for c in AU.function_checks(a0)}
    for c in AU.function_checks(a1):
        o = f0.get(c["name"])
        if not o or o["ok"] != c["ok"] or o["detail"] != c["detail"]:
            print("check %-20s %s -> %s  %s" % (c["name"], "ok" if o and o["ok"] else "FAIL" if o else "-",
                                                "ok" if c["ok"] else "FAIL", c["detail"][:160]))
    if full:
        for k, e in sorted(new_all, key=lambda t: (t[0], t[1][0], t[1][1])):
            print("NEW %-14s %d,%d %s" % (k, e[0], e[1], e[2]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
