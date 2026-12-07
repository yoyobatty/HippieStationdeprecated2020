"""Puts a bot hint (/obj/effect/mapping_helpers/bot_hint/*, foundation/atlas.dm) on a tile of a map file, or takes one off.

    python tools/atlas/place_hint.py <map.dmm> add <x> <y> <kind> [var=value ...]
    python tools/atlas/place_hint.py <map.dmm> remove <x> <y> [kind]
    python tools/atlas/place_hint.py <map.dmm> list

<kind> is use_from, room_role, not_a_way or danger. Vars go on the hint as the map writes them: dir=4, role="\"kitchen\"" (a text value
keeps its quotes), why="\"lava\"". Works on both formats: classic DMM (HippieStation: one line a key, rows of keys) and TGM
(MetaStation: one object a line, one column a block). The tile keeps everything it had; the hint goes in before the turf. A key with
the same contents is reused, otherwise a new key of the same length is made. Line endings are kept. z is always 1 (the station).
"""
import itertools
import re
import string
import sys

HINT = '/obj/effect/mapping_helpers/bot_hint/'


def split_items(body):
    """The prefab list of a key, split at top-level commas (not inside {} or quotes)."""
    items, depth, quote, cur = [], 0, False, ''
    i = 0
    while i < len(body):
        c = body[i]
        if quote:
            cur += c
            if c == '\\':
                cur += body[i + 1]
                i += 1
            elif c == '"':
                quote = False
        elif c == '"':
            quote = True
            cur += c
        elif c == '{':
            depth += 1
            cur += c
        elif c == '}':
            depth -= 1
            cur += c
        elif c == ',' and depth == 0:
            items.append(cur.strip())
            cur = ''
        else:
            cur += c
        i += 1
    if cur.strip():
        items.append(cur.strip())
    return items


class MapFile:
    def __init__(self, path):
        self.path = path
        raw = open(path, 'rb').read().decode('utf-8')
        self.crlf = '\r\n' in raw
        text = raw.replace('\r\n', '\n')
        self.tgm = text.startswith('//MAP CONVERTED BY dmm2tgm.py')
        grid_at = text.index('\n(1,1,1) = {"') + 1
        self.head = text[:grid_at]
        self.grid_text = text[grid_at:]
        self.header_line = ''
        dict_text = self.head
        if self.tgm:
            first_nl = dict_text.index('\n') + 1
            self.header_line = dict_text[:first_nl]
            dict_text = dict_text[first_nl:]
        self.keys = {}  # key -> body text inside the parens
        self.entries = []  # (key, body) as the file has them (MetaStation has a key written out twice)
        for m in re.finditer(r'^"([A-Za-z]+)" = \((.*?)\)\n(?="|\n|\Z)', dict_text, re.S | re.M):
            self.keys.setdefault(m.group(1), m.group(2))
            self.entries.append((m.group(1), m.group(2)))
        self.keylen = len(self.entries[0][0])
        self.parse_grid()

    def parse_grid(self):
        blocks = re.findall(r'^\((\d+),(\d+),(\d+)\) = \{"\n(.*?)\n"\}', self.grid_text, re.S | re.M)
        if self.tgm:
            self.columns = {}
            for x, y, z, body in blocks:
                self.columns[int(x)] = body.split('\n')
            self.maxx = max(self.columns)
            self.maxy = len(self.columns[1])
        else:
            x, y, z, body = blocks[0]
            self.rows = body.split('\n')
            self.maxy = len(self.rows)
            self.maxx = len(self.rows[0]) // self.keylen

    def key_at(self, x, y):
        if self.tgm:
            return self.columns[x][self.maxy - y]
        row = self.rows[self.maxy - y]
        return row[(x - 1) * self.keylen:x * self.keylen]

    def set_key(self, x, y, key):
        if self.tgm:
            self.columns[x][self.maxy - y] = key
        else:
            r = self.maxy - y
            row = self.rows[r]
            self.rows[r] = row[:(x - 1) * self.keylen] + key + row[x * self.keylen:]

    def items(self, key):
        body = self.keys[key]
        if self.tgm:
            return split_items(body.replace('\n', ''))  # TGM's vars are "\n\t" laid out: kept as one line here
        return split_items(body)

    def tgm_items(self, key):
        """TGM bodies split on the item boundaries that are newlines followed by a path."""
        return [p.rstrip(',') for p in re.split(r',\n(?=/)', self.keys[key])]

    def body_from(self, items):
        if self.tgm:
            return ',\n'.join(items)
        return ','.join(items)

    def key_for(self, items):
        body = self.body_from(items)
        for k, b in self.keys.items():
            if b == body:
                return k
        used = set(self.keys)
        for combo in itertools.product(string.ascii_letters, repeat=self.keylen):
            k = ''.join(combo)
            if k not in used:
                self.keys[k] = body
                self.entries.append((k, body))
                return k
        raise SystemExit('no free key')

    def tile_items(self, x, y):
        k = self.key_at(x, y)
        return self.tgm_items(k) if self.tgm else self.items(k)

    def save(self):
        out = [self.header_line]
        for k, body in self.entries:
            out.append('"%s" = (%s)\n' % (k, body))
        out.append('\n')
        if self.tgm:
            for x in range(1, self.maxx + 1):
                out.append('(%d,1,1) = {"\n%s\n"}\n' % (x, '\n'.join(self.columns[x])))
        else:
            out.append('(1,1,1) = {"\n%s\n"}\n' % '\n'.join(self.rows))
        text = ''.join(out)
        if self.crlf:
            text = text.replace('\n', '\r\n')
        open(self.path, 'wb').write(text.encode('utf-8'))


def hint_text(kind, varlist, tgm):
    path = HINT + kind
    if not varlist:
        return path
    if tgm:
        return path + '{\n' + ';\n'.join('\t' + v.replace('=', ' = ', 1) for v in varlist) + '\n\t}'
    return path + '{' + '; '.join(v.replace('=', ' = ', 1) for v in varlist) + '}'


def main():
    args = sys.argv[1:]
    if len(args) < 2:
        print(__doc__)
        return
    m = MapFile(args[0])
    cmd = args[1]
    if cmd == 'list':
        for x in range(1, m.maxx + 1):
            for y in range(1, m.maxy + 1):
                for it in m.tile_items(x, y):
                    if it.startswith(HINT):
                        print('(%d,%d) %s' % (x, y, it.replace('\n', ' ')))
        return
    x, y = int(args[2]), int(args[3])
    items = m.tile_items(x, y)
    if cmd == 'add':
        kind = args[4]
        assert kind in ('use_from', 'room_role', 'not_a_way', 'danger'), kind
        new = hint_text(kind, args[5:], m.tgm)
        turf_at = next(i for i, it in enumerate(items) if it.startswith('/turf/'))
        items = items[:turf_at] + [new] + items[turf_at:]
    elif cmd == 'remove':
        kind = args[4] if len(args) > 4 else ''
        before = len(items)
        items = [it for it in items if not it.startswith(HINT + kind)]
        if len(items) == before:
            raise SystemExit('no hint there')
    else:
        raise SystemExit('add, remove or list')
    m.set_key(x, y, m.key_for(items))
    m.save()
    print('(%d,%d): %s' % (x, y, ' | '.join(i.replace('\n', ' ') for i in items)))


if __name__ == '__main__':
    main()
