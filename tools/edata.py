"""The data of a ROM that draws from stored panoramas (edgepack.py, edgeview.py): a place every G units, each
packed on its own, and for every point of that grid which place a player there is shown."""
import os, pickle, hashlib, struct
import collections
import numpy as np
import panolab, edgepack, edgeview, colours
from panoedge import columns

G, W = 22, 18
RECIP = 65536 // G + 1          # (v * RECIP) >> 16 = v // G for the distances a level has
REACH = 1400                    # a door further than this from a place is not looked for in it
HEAVY = 0                       # (0: no place is)
BLK = 256                       # colours: one set of palettes for a block of BLK x BLK points of the grid: here the
                                # whole level, so that a surface's colour never changes as the player walks
SOLID_TILE, VLINE_TILE = 76, 83
SLOT = (0, 1, 3)                # a palette's three colours are its indices 0, 1, 3 (2 is black: the outlines)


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
    def __init__(self, lv, lab, things=(), cache='build'):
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

    def masks(self, things, cache='build'):
        """per place, a bit for each of the level's things: there is a clear line from the place to it (the ROM
        shows a thing that has not moved by this, with no looking of its own)"""
        import math
        h = hashlib.sha1(pickle.dumps((self.places, list(things), [sorted(s.items()) for s in self.lv.sectors], 1))).hexdigest()[:16]
        path = os.path.join(cache, f'eseen_{h}.pickle')
        if os.path.exists(path):
            return pickle.load(open(path, 'rb'))
        w = (len(things) + 7) // 8
        out = []
        for q in self.places:
            m = bytearray(w)
            for i, (x, y, _) in enumerate(things):
                if abs(x - q[0]) < 1024 and abs(y - q[1]) < 1024 and self.lab.sees(q, (x, y)):
                    m[i >> 3] |= 1 << (i & 7)
            out.append(bytes(m))
        pickle.dump(out, open(path, 'wb'))
        return out

    def tile_columns(self, cache='build'):
        """per place: the finished cells (tile, attributes) of its cell columns where a wall's end falls (the two
        boundaries' surfaces differ): the ROM copies these for a place's own picture instead of working them out.
        [column][runs, 16 rows in all: tile, then palette | bank << 3 | flips << 4 | (rows - 1) << 6 for up to 3
        rows, or ... | $C0 and the rows in a third byte] ..., $FF"""
        T = self.colour_tables()
        h = hashlib.sha1(pickle.dumps(([bytes(p) for p in self.packed], sorted(T.items()), 3))).hexdigest()[:16]
        path = os.path.join(cache, f'etiles_{h}.pickle')
        if os.path.exists(path):
            return pickle.load(open(path, 'rb'))
        out = []
        for data in self.packed:
            cols, splits = edgepack.unpack(data)
            bl = [bytearray() for _ in range(5)]              # (by block of 16 columns, as the columns are)
            for c in range(80):
                b = bl[c // 16]
                L, R = cols[c], cols[(c + 1) % 80]
                if L[0] == R[0]:
                    continue
                cl = [self.enc(x, (0, 0)) for x in edgeview.cell_column(L, R, splits[(c + 1) % 80], full=True)]
                b.append(c); i = 0
                while i < 16:
                    j = i
                    while j < 16 and cl[j] == cl[i]:
                        j += 1
                    t, at = cl[i]; n = j - i
                    a6 = at & 15 | (at & 0x60) >> 1
                    b += bytes([t, a6 | (n - 1) << 6]) if n <= 3 else bytes([t, a6 | 0xC0, n]); i = j
            out.append([bytes(b) + b'\xff' for b in bl])
        pickle.dump(out, open(path, 'wb'))
        return out

    def patch_bytes(self, i):
        return b''.join(bytes([d]) + struct.pack('<H', len(p)) + p for d, p in self.patches[i]) + b'\0'

    def door_bits(self, i):
        return sum(1 << d for d, _ in self.patches.get(i, []))

    # ---- colours: for each block of the grid, eight palettes chosen for the places its points show
    # (tools/colours.py), and the tables a cell's palette and tile are looked up in:
    #   LOCAL[32]    the level's colour -> one of the block's 16
    #   FILL[16]     a colour -> palette | slot << 3
    #   EDGE[256]    colour 0 * 16 + colour 1 -> the palette with (or nearest) that pair in indices 0 and 1
    #   UP[256]      left * 16 + right -> palette | left's slot << 3 | right's slot << 5
    #   PAL[64]      the eight palettes as the hardware takes them
    def colour_tables(self, cache='build'):
        if hasattr(self, 'blocks'):
            return self.blocks
        lv = self.lv
        h = hashlib.sha1(pickle.dumps((self.places, self.grid, [bytes(p) for p in self.packed], lv.colors, BLK, 3))).hexdigest()[:16]
        path = os.path.join(cache, f'ecol_{h}.pickle')
        if os.path.exists(path):
            self.blocks, self.exact = pickle.load(open(path, 'rb'))
            return self.blocks
        rgb = np.array([[c * 255 // 31 for c in t] for t in lv.colors] + [(0, 0, 0)] * (64 - len(lv.colors)), dtype=np.int64)
        dist = lambda x, y: int(((rgb[x] - rgb[y]) ** 2).sum())
        dem = {}

        def demand(i):
            if i not in dem:
                cols, splits = edgepack.unpack(self.packed[i])
                dem[i] = colours.demands([edgeview.cell_column(cols[c], cols[(c + 1) % 80], splits[(c + 1) % 80], full=True) for c in range(80)])
            return dem[i]
        self.blocks = {}; good = total = 0
        for bj in range((self.nby + BLK - 1) // BLK):
            for bi in range(256 // BLK):
                ps = {self.grid[j * 256 + i] for j in range(bj * BLK, min(bj * BLK + BLK, self.nby)) for i in range(bi * BLK, bi * BLK + BLK)} - {0xFFFF}
                if not ps:
                    continue
                d = collections.Counter()
                for i in ps:
                    d.update(demand(i))
                raw = colours.choose(d, fills_last=True)
                use = collections.Counter()
                for k, n in d.items():
                    for c in k[1:]:
                        use[c] += n
                # the block's 16 colours: the most used, then those least like any already taken (much used first)
                mine = [use.most_common(1)[0][0]]
                while len(mine) < min(16, len(use)):
                    mine.append(max((c for c in use if c not in mine),
                                    key=lambda c: min(dist(c, m_) for m_ in mine) * (1 + use[c]) ** 0.5))
                mine += [mine[0]] * (16 - len(mine))
                # ... and each of them is to be in some palette: those the edges' pairs left out take the free places
                slots = [(pi, s) for pi, p in enumerate(raw) for s in range(3) if p[s] is None]
                for c in mine:
                    if not any(c in p for p in raw) and slots:
                        pi, s_ = slots.pop(0); raw[pi][s_] = c
                for k, n in d.items():
                    total += n
                    if k[0] == 'S':
                        good += n * any(k[1] in p for p in raw)
                    elif k[0] == 'E':
                        good += n * (k[1] == k[2] and any(k[1] in p[:2] for p in raw) or any(p[0] == k[1] and p[1] == k[2] for p in raw))
                    else:
                        good += n * any(k[1] in p and k[2] in p for p in raw)
                pals = [[0 if c is None else c for c in p] for p in raw]
                local = bytes(min(range(16), key=lambda l: (dist(c, mine[l]), l)) for c in range(32))
                fill = bytes((lambda b: b[1] | b[2] << 3)(min((dist(c, p[s]), pi, s) for pi, p in enumerate(pals) for s in range(3))) for c in mine)
                edge = bytes(min((dist(a, p[0]) + dist(b, p[1]), pi) for pi, p in enumerate(pals))[1] for a in mine for b in mine)
                up = bytes((lambda b: b[1] | b[2] << 3 | b[3] << 5)(min((dist(a, p[s]) + dist(b, p[t]), pi, s, t) for pi, p in enumerate(pals)
                                                                         for s in range(3) for t in range(3))) for a in mine for b in mine)
                hw = bytearray()
                for p in pals:
                    for c in (p[0], p[1], None, p[2]):
                        r, g, b = lv.colors[c] if c is not None else (0, 0, 0)
                        hw += struct.pack('<H', r | g << 5 | b << 10)
                self.blocks[bi, bj] = local + fill + edge + up + bytes(hw)
        self.exact = 100 * good / max(total, 1)
        pickle.dump((self.blocks, self.exact), open(path, 'wb'))
        return self.blocks

    def block_of(self, x, y, last=None):
        """the block whose palettes a player at (x, y) is shown in (`last` where the grid is empty)"""
        i = (x - self.gx0 + G // 2) // G; j = (y - self.gy0 + G // 2) // G
        k = (i // BLK, j // BLK)
        return k if k in self.colour_tables() else last

    def enc(self, c, block):
        """a cell with its surfaces (edgeview's full cells) -> (tile number, attributes) in the block's palettes"""
        T = self.colour_tables()[block]
        local, fill, edge, up = T[:32], T[32:48], T[48:304], T[304:560]
        if c[0] == 'S':
            f = fill[local[c[1] >> 2]]
            return (SOLID_TILE + SLOT[f >> 3], 8 | f & 7)
        if c[0] == 'E':
            t, fx, fy, a1 = c[1]
            la, lb = local[c[2] >> 2], local[c[3] >> 2]
            c0, c1 = (lb, la) if a1 else (la, lb)
            return (t & 255, (t >> 8) << 3 | fx << 5 | fy << 6 | edge[c0 * 16 + c1])
        v = up[local[c[2] >> 2] * 16 + local[c[3] >> 2]]
        return (VLINE_TILE + ((v >> 3 & 3) * 3 + (v >> 5 & 3)) * 3 + c[1] - 1, 8 | v & 7)

    def place_of(self, x, y, last=None):
        """the place the ROM shows a player at (x, y): its index, or `last` where the grid has none"""
        i = (x - self.gx0 + G // 2) // G; j = (y - self.gy0 + G // 2) // G
        v = self.grid[j * 256 + i] if 0 <= i < 256 and 0 <= j < self.nby else 0xFFFF
        return last if v == 0xFFFF else v

    def heavy(self, i):
        """a wall's end falls in HEAVY or more of the place's 80 cell columns: pictures between it and its
        neighbours take the ROM too long, and are not shown"""
        if not HEAVY:
            return False
        if not hasattr(self, '_heavy'):
            self._heavy = []
            for d in self.packed:
                cols, _ = edgepack.unpack(d)
                self._heavy.append(sum(cols[c][0] != cols[(c + 1) % 80][0] for c in range(80)) >= HEAVY)
        return self._heavy[i]

    def between(self, x, y, last=None):
        """-> (the place nearest the player, the next one along the way he is off it or None, how far he is
        between them in sixteenths: 0 or 8: one picture in between).  The nearest is `last` where the grid has none"""
        vx = x - self.gx0 + G // 2; vy = y - self.gy0 + G // 2
        i, j = vx // G, vy // G
        ox, oy = vx - G * i - G // 2, vy - G * j - G // 2
        a = self.grid[j * 256 + i] if 0 <= i < 256 and 0 <= j < self.nby else 0xFFFF
        if a == 0xFFFF:
            return last, None, 0
        if abs(ox) >= abs(oy):
            ni, nj, o = i + (1 if ox > 0 else -1), j, abs(ox)
        else:
            ni, nj, o = i, j + (1 if oy > 0 else -1), abs(oy)
        if o == 0 or ni < 0:
            return a, None, 0
        b = self.grid[nj * 256 + ni]
        if b == 0xFFFF or b == a:
            return a, None, 0
        if o * 2 <= G // 2:                               # near the place: its picture as it is
            return a, None, 0
        if self.heavy(a) or self.heavy(b):                # a busy place: no picture in between (it is the slow one)
            return a, None, 0
        return min(a, b), max(a, b), 8                    # else the two half and half (the same from either side)

    def blended(self, a, b, m):
        """the 80 columns shown: a's, with the rows of those b has the same surfaces in moved m sixteenths of
        the way to b's"""
        ca, sa = edgepack.unpack(self.packed[a])
        if not m:
            return ca, sa
        cb, _ = edgepack.unpack(self.packed[b])
        out = []
        for (seq, ra), (sq2, rb) in zip(ca, cb):
            out.append((seq, tuple(p + (((q - p) * m + 8) >> 4) for p, q in zip(ra, rb))) if seq == sq2 else (seq, ra))
        return out, sa

    def cells_at(self, x, y, c0, last=None):
        """the W cell columns from strip cell c0 on for a player at (x, y), as the ROM is to draw them; and the
        nearest place"""
        a, b, m = self.between(x, y, last)
        cols, splits = self.blended(a, b, m)
        return [edgeview.cell_column(cols[(c0 + k) % 80], cols[(c0 + k + 1) % 80], splits[(c0 + k + 1) % 80], full=True) for k in range(W)], a

    def cells(self, place, c0):
        """the W cell columns from strip cell c0 on, as the ROM is to draw them"""
        cols, splits = edgepack.unpack(self.packed[place])
        return [edgeview.cell_column(cols[(c0 + k) % 80], cols[(c0 + k + 1) % 80], splits[(c0 + k + 1) % 80]) for k in range(W)]
