"""The data of a ROM that draws from stored panoramas (edgepack.py, edgeview.py): a place every G units, each
packed on its own, and for every point of that grid which place a player there is shown."""
import os, pickle, hashlib, struct
import panolab, edgepack, edgeview
from panoedge import columns

G, W = 22, 20
RECIP = 65536 // G + 1          # (v * RECIP) >> 16 = v // G for the distances a level has
REACH = 1400                    # a door further than this from a place is not looked for in it


def door_sectors(lv):
    """the doors a player opens: [(sector, how high it opens)], in the order their lines come"""
    out = []
    for L in lv.linedefs:
        if L['special'] == 1 and L['back'] >= 0 and L['back'] not in [s for s, _ in out]:
            s = L['back']
            near = [lv.sectors[o]['ceil'] for M in lv.linedefs if M['back'] >= 0 and s in (M['front'], M['back'])
                    for o in (M['front'], M['back']) if o != s]
            out.append((s, min(near) - 4))
    return out


class Data:
    def __init__(self, lv, lab, cache='build'):
        self.lv = lv; self.lab = lab
        self.places = sorted(lab.grid(G))
        self.index = {q: i for i, q in enumerate(self.places)}
        xs = [v[0] for v in lv.vertexes]; ys = [v[1] for v in lv.vertexes]
        self.gx0 = min(xs) // G * G; self.gy0 = min(ys) // G * G
        self.nbx = (max(xs) - self.gx0) // G + 2; self.nby = (max(ys) - self.gy0) // G + 2
        assert self.nbx <= 256, 'the map is too wide for the place table'
        assert all((v * RECIP) >> 16 == v // G for v in range(0, 12000))
        h = hashlib.sha1(pickle.dumps((lv.vertexes, [sorted(s.items()) for s in lv.segs], [sorted(s.items()) for s in lv.sectors], G, 2))).hexdigest()[:16]
        path = os.path.join(cache, f'edges_{h}.pickle')
        if os.path.exists(path):
            self.packed, self.grid = pickle.load(open(path, 'rb'))
        else:
            self.packed = []
            for q in self.places:
                img = lab.stored(q)[0]; lab.cache.clear()
                cols = columns(img)
                splits = [edgeview.split_of(img, (c - 1) % 80, cols[c - 1], cols[c]) for c in range(80)]
                self.packed.append(edgepack.pack(cols, splits)[0])
            self.grid = []
            for j in range(self.nby):
                for i in range(256):
                    q = lab.place((self.gx0 + G * i, self.gy0 + G * j), G) if i < self.nbx else None
                    self.grid.append(0xFFFF if q is None else self.index[q])
            pickle.dump((self.packed, self.grid), open(path, 'wb'))
        # a place that sees a door has, for that door, the columns that are otherwise when it is open: a patch
        # over the place unpacked.  [door (1..7)][bytes that follow, 2][columns][column, then as edgepack's
        # column with surfaces of its own] ...; the place's patches end with a 0
        self.doors = door_sectors(lv)
        assert len(self.doors) <= 7
        path = os.path.join(cache, f'epatch_{h}.pickle')
        if os.path.exists(path):
            self.patches = pickle.load(open(path, 'rb'))
        else:
            self.patches = {}
            for d, (s, target) in enumerate(self.doors):
                was = lv.sectors[s]['ceil']
                lv.sectors[s]['ceil'] = target
                lab2 = panolab.Lab(lv)
                lv.sectors[s]['ceil'] = was
                vs = [lv.vertexes[v] for L in lv.linedefs if s in (L['front'], L['back']) for v in (L['v1'], L['v2'])]
                cx = sum(v[0] for v in vs) / len(vs); cy = sum(v[1] for v in vs) / len(vs)
                for i, q in enumerate(self.places):
                    if abs(q[0] - cx) > REACH or abs(q[1] - cy) > REACH:
                        continue
                    img = lab2.stored(q)[0]; lab2.cache.clear()
                    cols = columns(img)
                    old, osplit = edgepack.unpack(self.packed[i])
                    if cols == old:
                        continue
                    out = bytearray(); n = 0
                    for c in range(80):
                        sp = edgeview.split_of(img, (c - 1) % 80, cols[c - 1], cols[c]) if cols[c - 1][0] != cols[c][0] else 0
                        if (cols[c], sp) != (old[c], osplit[c]):
                            seq, rows = cols[c]
                            out += bytes([c, 0x80 | sp << 4 | len(rows)]) + bytes(seq) + bytes(rows); n += 1
                    if n:
                        self.patches.setdefault(i, []).append((d + 1, bytes([n]) + bytes(out)))
            pickle.dump(self.patches, open(path, 'wb'))

    def patch_bytes(self, i):
        return b''.join(bytes([d]) + struct.pack('<H', len(p)) + p for d, p in self.patches[i]) + b'\0'

    def door_bits(self, i):
        return sum(1 << d for d, _ in self.patches.get(i, []))

    def place_of(self, x, y, last=None):
        """the place the ROM shows a player at (x, y): its index, or `last` where the grid has none"""
        i = (x - self.gx0 + G // 2) // G; j = (y - self.gy0 + G // 2) // G
        v = self.grid[j * 256 + i] if 0 <= i < 256 and 0 <= j < self.nby else 0xFFFF
        return last if v == 0xFFFF else v

    def cells(self, place, c0):
        """the W cell columns from strip cell c0 on, as the ROM is to draw them"""
        cols, splits = edgepack.unpack(self.packed[place])
        return [edgeview.cell_column(cols[(c0 + k) % 80], cols[(c0 + k + 1) % 80], splits[(c0 + k + 1) % 80]) for k in range(W)]
