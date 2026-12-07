"""The data of a ROM that draws from stored panoramas (edgepack.py, edgeview.py): a place every G units, and for
every point of that grid which place a player there is shown.  The places on every other line of the grid both
ways (every KEY units) are key places, packed on their own; the rest are made from the key places either side
(edgepack.pack_child), their edges within TOL rows of the true ones."""
import os, pickle, hashlib, struct
import collections
import numpy as np
import panolab, edgepack, edgeview, colours
from panoedge import columns

G, W = 11, 18
KEY = 2 * G
TOL = 1
GW = 512                        # the grid's rows are this many points wide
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
        S = lab.grid(G)                                       # (no places off the key places' lines both ways:
        S -= {q for q in S if q[0] % KEY and q[1] % KEY}      #   a point there is shown one of those beside it)
        self.places = sorted(S)
        self.index = {q: i for i, q in enumerate(self.places)}
        xs = [v[0] for v in lv.vertexes]; ys = [v[1] for v in lv.vertexes]
        self.gx0 = min(xs) // KEY * KEY; self.gy0 = min(ys) // KEY * KEY
        self.nbx = (max(xs) - self.gx0) // G + 2; self.nby = (max(ys) - self.gy0) // G + 2
        assert self.nbx <= GW, 'the map is too wide for the place table'
        assert all((v * RECIP) >> 16 == v // G for v in range(0, 12000))
        h = hashlib.sha1(pickle.dumps((lv.vertexes, [sorted(s.items()) for s in lv.segs], [sorted(s.items()) for s in lv.sectors], G, 5))).hexdigest()[:16]
        path = os.path.join(cache, f'edges_{h}.pickle')
        if os.path.exists(path):
            self.packed, self.grid, self.true_splits = pickle.load(open(path, 'rb'))
        else:
            self.packed = []; self.true_splits = []
            for q in self.places:
                img = lab.stored(q)[0]; lab.cache.clear()
                cols = columns(img)
                splits = [edgeview.split_of(img, (c - 1) % 80, cols[c - 1], cols[c]) for c in range(80)]
                self.packed.append(edgepack.pack(cols, splits)[0]); self.true_splits.append(bytes(splits))
            self.grid = []
            for j in range(self.nby):
                for i in range(GW):
                    q = lab.place((self.gx0 + G * i, self.gy0 + G * j), G) if i < self.nbx else None
                    self.grid.append(0xFFFF if q is None else self.index[q])
            pickle.dump((self.packed, self.grid, self.true_splits), open(path, 'wb'))
        # the places that are not key places: from the key places either side (on a line of the grid), or a pair
        # of those cornerwise.  stream[i]: its bytes (None: packed on its own, as a key place); parents[i]: the
        # key places; packed[i] becomes what the ROM gets from them, packed as if on its own (for all the rest here)
        self.is_key = [q[0] % KEY == 0 and q[1] % KEY == 0 for q in self.places]
        path = os.path.join(cache, f'echild_{h}_{TOL}_2.pickle')
        if os.path.exists(path):
            self.stream, self.parents, self.packed = pickle.load(open(path, 'rb'))
        else:
            self.stream = [None] * len(self.places); self.parents = [None] * len(self.places)
            keyun = {}

            def un(p):
                if p not in keyun:
                    if len(keyun) > 2000:
                        keyun.clear()
                    keyun[p] = edgepack.unpack(self.packed[p])
                return keyun[p]
            newp = list(self.packed)
            for i, q in enumerate(self.places):
                if self.is_key[i]:
                    continue
                xs_ = [q[0]] if q[0] % KEY == 0 else [q[0] - G, q[0] + G]
                ys_ = [q[1]] if q[1] % KEY == 0 else [q[1] - G, q[1] + G]
                pairs = [((xs_[0], ys_[0]), (xs_[-1], ys_[-1]))]
                cols, _ = edgepack.unpack(self.packed[i])
                need = [self.true_splits[i][c] if cols[c - 1][0] != cols[c][0] else None for c in range(80)]
                best = None
                for pa, pb in pairs:
                    ps = [self.index[p] for p in (pa, pb) if p in self.index]
                    if not ps:
                        continue
                    a, b = ps[0], (ps[1] if len(ps) > 1 else None)
                    d, dc, ds = edgepack.pack_child(cols, need, un(a), un(b) if b is not None else None, TOL)
                    if best is None or len(d) < len(best[0]):
                        best = (d, dc, ds, a, b)
                if best and len(best[0]) + 4 < len(self.packed[i]):
                    self.stream[i] = best[0]; self.parents[i] = (best[3], best[4])
                    newp[i] = edgepack.pack(best[1], best[2])[0]
                    assert edgepack.unpack(newp[i])[0] == best[1]
            self.packed = newp
            pickle.dump((self.stream, self.parents, self.packed), open(path, 'wb'))
        # a place that sees a door has, for that door, the columns that are otherwise when it is open: a patch
        # over the place unpacked.  [door (1..7)][bytes that follow, 2][columns][column, then as edgepack's
        # column with surfaces of its own] ...; the place's patches end with a 0
        self.doors = door_sectors(lv)
        assert len(self.doors) <= 7
        path = os.path.join(cache, f'epatch_{h}_{TOL}.pickle')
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
                    if self.stream[i] is not None:                    # (key places only, and those packed as they)
                        continue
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
                        k = edgepack.pq(cols[c - 1][0], cols[c][0])   # (a column whose left neighbour changes changes too)
                        if (cols[c], sp, k) != (old[c], osplit[c], edgepack.pq(old[c - 1][0], old[c][0])):
                            seq, rows = cols[c]
                            out += bytes([c, 0x80 | sp << 4 | len(rows)]) + bytes(seq) + bytes([k]) + bytes(rows); n += 1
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
        """the doors it sees (for a place made from key places: that they see: the ROM shows the first of them
        while one is open)"""
        if self.parents[i]:
            return self.door_bits(self.parents[i][0]) | (self.door_bits(self.parents[i][1]) if self.parents[i][1] is not None else 0)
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
        for bj in range(1):                                   # (one set of palettes for the level)
            for bi in range(1):
                ps = {self.grid[j * GW + i] for j in range(self.nby) for i in range(GW)} - {0xFFFF}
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
        return (0, 0)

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
        v = self.grid[j * GW + i] if 0 <= i < GW and 0 <= j < self.nby else 0xFFFF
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
        """-> (the place nearest the player, None, 0): no pictures in between places now.  The nearest is `last`
        where the grid has none"""
        return self.place_of(x, y, last), None, 0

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
