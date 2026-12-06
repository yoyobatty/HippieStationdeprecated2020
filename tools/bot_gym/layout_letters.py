"""Find Bot Gym scenarios whose layout letters clash with the gym's own: letters the arena builder fills itself
(build_tile() in hippiestation/code/modules/bots_ai/gym/bot_gym.dm: "f" a welded firelock, "t" a table, "c" a crowbar,
"x" a length of cable...), used by a scenario as a marker for something else it puts there. The tile then has both, and
the scenario's placed[letter] list holds the builder's thing first, so first_placed(letter) hands back the wrong one.

Written night 2026-12-05: capstone 9 put Virology's fridge on "f", a welded firelock stood under the fridge, and a new
scenario's first_placed("f") gave its virologist the firelock for a fridge; the space scenarios' gaps were "x", and a
bit of cable lay in each.

  python tools/bot_gym/layout_letters.py            every clash, file:line, what the builder puts there and what the scenario does
  python tools/bot_gym/layout_letters.py --all      also items on a table ("t"), which is what a table is for

What's reported, for each scenario type whose layout (its own or the nearest parent's; for a parent with none, any child's)
has the letter:
  tile   the scenario makes an object or mob on the letter's tiles (new X(first_marker("f")), or new X(T) with T a
         first_marker("f") or a loop over markers["f"]): that tile also has the builder's thing.
  list   the scenario adds something else to placed[letter] (place("f", new X)): the list starts with the builder's
         thing, so first_placed("f") is that, not X.
A scenario that overrides build_tile() is marked: it may handle the letter itself. Each line is a lead to read, not a
verdict: some scenarios want the builder's thing there (a crowbar under the bot's feet).
"""
import argparse
import collections
import glob
import os
import re
import sys

GYM = "hippiestation/code/modules/bots_ai/gym"

TYPE_DEF = re.compile(r"^(/datum/bot_scenario[\w/]*)\s*$")
PROC_DEF = re.compile(r"^(/datum/bot_scenario[\w/]*)/(\w+)\(")
NEW_ON = re.compile(r'new\s+(/[\w/]+)\s*\([^)]*?first_marker\("(.)"\)')
LOOP = re.compile(r'for\s*\(\s*var/turf/(?:\w+/)*(\w+)\s+in\s+markers\["(.)"\]\)')
TURF_VAR = re.compile(r'var/turf/(?:\w+/)*(\w+)\s*=\s*first_marker\("(.)"\)')
PLACE = re.compile(r'place\("(.)"\s*,\s*new\s+(/[\w/]+)')


def builder_letters(path):
    """Letter -> what build_tile() puts there, read from its switch."""
    text = open(path, encoding="utf-8", errors="replace").read()
    body = text[text.index("/datum/bot_scenario/proc/build_tile("):]
    body = body[:re.search(r"\n\S", body[1:]).start() + 1]
    out = {}
    current = []
    for line in body.splitlines():
        m = re.match(r'\s*if\(((?:"[^"]+",?\s*)+)\)', line)
        if m:
            current = re.findall(r'"([^"]+)"', m.group(1))
            continue
        for t in re.findall(r"new\s+(/[\w/]+)", line):
            for c in current:
                out.setdefault(c, []).append(t.split("/")[-1])
    return {c: " + ".join(v) for c, v in out.items()}


def read_scenarios(files):
    """Type -> layout rows; type -> [(proc, file, first line no, body lines)]; types that override build_tile."""
    layouts, procs, own_builder = {}, collections.defaultdict(list), set()
    for path in files:
        lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
        i = 0
        while i < len(lines):
            line = lines[i]
            t, p = TYPE_DEF.match(line), PROC_DEF.match(line)
            if not (t or p):
                i += 1
                continue
            j = i + 1
            while j < len(lines) and (not lines[j] or lines[j][0] in "\t /" and not TYPE_DEF.match(lines[j]) and not PROC_DEF.match(lines[j])):
                if lines[j] and lines[j][0] == "/":
                    break
                j += 1
            body = lines[i + 1:j]
            if t:
                text = "\n".join(body)
                m = re.search(r"layout\s*=\s*list\((.*?)\)", text, re.S)
                if m:
                    layouts[t.group(1)] = re.findall(r'"([^"]*)"', m.group(1))
            else:
                procs[p.group(1)].append((p.group(2), path, i + 1, body))
                if p.group(2) == "build_tile":
                    own_builder.add(p.group(1))
            i = j
    return layouts, procs, own_builder


def letters_for(type_path, layouts):
    """Letters in the type's layout: its own or the nearest parent's; a type with neither gets every child's."""
    t = type_path
    while t.count("/") > 2:
        if t in layouts:
            return set("".join(layouts[t]))
        t = t.rsplit("/", 1)[0]
    found = set()
    for k, rows in layouts.items():
        if k.startswith(type_path + "/"):
            found |= set("".join(rows))
    return found


def overrides_builder(type_path, own_builder):
    t = type_path
    while t.count("/") > 2:
        if t in own_builder:
            return True
        t = t.rsplit("/", 1)[0]
    return False


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--all", action="store_true", help="also report items put on a table")
    ap.add_argument("--root", default=".", help="repo root (default: here)")
    a = ap.parse_args()
    gym = os.path.join(a.root, GYM)
    built = builder_letters(os.path.join(gym, "bot_gym.dm"))
    layouts, procs, own_builder = read_scenarios(sorted(glob.glob(os.path.join(gym, "*.dm"))))
    hits = []
    for type_path, plist in procs.items():
        have = letters_for(type_path, layouts) & set(built)
        if not have:
            continue
        mark = "  (overrides build_tile)" if overrides_builder(type_path, own_builder) else ""
        for proc, path, first, body in plist:
            loop_var = {}
            for n, line in enumerate(body, first + 1):
                where = f"{os.path.relpath(path, a.root)}:{n}"
                for m in LOOP.finditer(line):
                    loop_var[m.group(1)] = m.group(2)
                for m in TURF_VAR.finditer(line):
                    loop_var[m.group(1)] = m.group(2)
                for m in NEW_ON.finditer(line):
                    if m.group(2) in have and m.group(1).startswith(("/obj", "/mob")):
                        hits.append((where, type_path, proc, "tile", m.group(2), m.group(1), mark))
                for m in re.finditer(r'(\w+)\s*=\s*new\s*\(\s*first_marker\("(.)"\)', line): #ripley = new(first_marker("r"))
                    if m.group(2) in have:
                        hits.append((where, type_path, proc, "tile", m.group(2), m.group(1) + " = new()", mark))
                for var, c in loop_var.items():
                    for m in re.finditer(r"new\s+(/[\w/]+)\s*\(\s*" + var + r"\b", line):
                        if c in have and m.group(1).startswith(("/obj", "/mob")):
                            hits.append((where, type_path, proc, "tile", c, m.group(1), mark))
                for m in PLACE.finditer(line):
                    if m.group(1) in have:
                        hits.append((where, type_path, proc, "list", m.group(1), m.group(2), mark))
    seen = set()
    shown = 0
    for where, type_path, proc, kind, c, what, mark in sorted(hits):
        if (where, kind, c, what) in seen:
            continue
        seen.add((where, kind, c, what))
        if not a.all and c == "t" and what.startswith("/obj/item"):
            continue
        print(f'{where}  {type_path.replace("/datum/bot_scenario/", "")}/{proc}()  {kind} "{c}": '
              f"the builder's {built[c]}, the scenario's {what.split('/')[-1]}{mark}")
        shown += 1
    print(f"{shown} clash(es)", file=sys.stderr)


if __name__ == "__main__":
    main()
