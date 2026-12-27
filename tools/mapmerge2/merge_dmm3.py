"""Three-way merge of a .dmm map by tile contents, for when git's line merge conflicts on the map's rows.

A classic DMM row holds a whole line of tiles, so two edits in different places on the same rows conflict line by line though
no tile was changed by both. This merges tile by tile: where only one side changed a tile, that side's contents win; where both
changed it differently, it's a conflict and nothing is written. The result keeps THEIRS' keys and only adds keys for contents
that only OURS has; keys no tile uses any more are dropped, as Dream Maker does when it saves. Each dictionary line is written as
it was in its file (dmm.py's own writer re-spaces every var list), so the result differs from THEIRS only where the merge changed
something. Line endings follow THEIRS. Classic DMM only.

Usage (from the repo root):
    python tools/mapmerge2/merge_dmm3.py BASE OURS THEIRS OUT
    e.g. base = the map at the common commit (git cat-file --filters <rev>:<path> > base.dmm), ours = the working copy,
    theirs = the map on the branch being taken in.
Exit 0 merged, 1 conflicts (listed), 2 maps of different sizes.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dmm as dmmlib  # noqa: E402


def contents(m, coord):
    return m.dictionary[m.grid[coord]]


def raw_lines(path):
    """Each dictionary line of a classic .dmm as written, by its key"""
    lines = {}
    with open(path, encoding=dmmlib.ENCODING) as f:
        for line in f:
            line = line.rstrip('\r\n')
            if line.startswith('"') and '" = (' in line:
                lines[line[1:line.index('"', 1)]] = line
            elif line.startswith('('):
                break
    return lines


def main(argv):
    if len(argv) < 4:
        print(__doc__)
        return 2
    base_path, ours_path, theirs_path, out_path = argv[:4]
    tgm = '--tgm' in argv[4:]
    base, ours, theirs = (dmmlib.DMM.from_file(p) for p in (base_path, ours_path, theirs_path))
    if not (base.size == ours.size == theirs.size):
        print(f"sizes differ: base {base.size}, ours {ours.size}, theirs {theirs.size}")
        return 2
    if tgm:
        print("--tgm isn't supported: classic DMM only")
        return 2
    theirs_contents = dict(theirs.dictionary)
    merged = theirs  # edited in place: THEIRS' keys stay as they are
    taken = 0
    conflicts = []
    for coord in theirs.grid:
        b, o, t = contents(base, coord), contents(ours, coord), contents(theirs, coord)
        if o == b or o == t:
            continue
        if t != b:
            conflicts.append((coord, b, o, t))
            continue
        key = merged.dictionary.inv.get(o)
        if key is None:
            key = merged.generate_new_key()
            merged.dictionary[key] = o
        merged.grid[coord] = key
        taken += 1
    if conflicts:
        print(f"{len(conflicts)} tiles changed on both sides:")
        for coord, b, o, t in conflicts[:40]:
            print(f"  {coord}: base {b}\n      ours {o}\n    theirs {t}")
        return 1
    used = set(merged.grid.values())
    unused = [k for k in merged.dictionary if k not in used]
    for k in unused:
        del merged.dictionary[k]
    raw_theirs = raw_lines(theirs_path)
    raw_ours = raw_lines(ours_path)
    out = []
    if merged.header:
        out.append(merged.header)
    # THEIRS' lines in THEIRS' order (a tool that added keys may have put them at the end), then keys added for ours' contents,
    # each with ours' own line for them under its new key
    written = set()
    for name, line in raw_theirs.items():
        key = dmmlib.key_to_num(name)
        if key in merged.dictionary and theirs_contents.get(key) == merged.dictionary[key]:
            out.append(line)
            written.add(key)
    for key, value in sorted(merged.dictionary.items()):
        if key in written:
            continue
        name = dmmlib.num_to_key(key, merged.key_length)
        ours_name = dmmlib.num_to_key(ours.dictionary.inv[value], ours.key_length)
        out.append(f'"{name}"' + raw_ours[ours_name][len(ours_name) + 2:])
    out.append("")
    max_x, max_y, max_z = merged.size
    for z in range(1, max_z + 1):
        out.append('(1,1,%d) = {"' % z)
        for y in range(1, max_y + 1):
            out.append("".join(dmmlib.num_to_key(merged.grid[x, y, z], merged.key_length) for x in range(1, max_x + 1)))
        out.append('"}')
    with open(theirs_path, 'rb') as f:
        newline = "\r\n" if b"\r\n" in f.read(4096) else "\n"
    data = (newline.join(out) + newline).encode(dmmlib.ENCODING)
    with open(out_path, 'wb') as f:
        f.write(data)
    print(f"merged: {taken} tiles from ours, {len(unused)} unused keys dropped, written to {out_path}")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
