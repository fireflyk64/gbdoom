"""The hybrid renderer's data for the ROM (tools/hybrid.py is what it does):
tables, the segs' constants, the near walls' draw scripts, the far panoramas and which of them a position uses."""
import os, sys, math, struct, pickle, hashlib
import numpy as np
import cells, hybrid, script, junction, panolab

G, R, W = 64, 384, 20
SOLID_TILE, BORDER_TILE, VLINE_TILE, JUNC_TILE = 76, 80, 83, 110
BLOCK = 6                                       # a position's block: 64 units
# colour 0 * 4 + colour 1 -> palette, for every pair (those without their own get the nearest: hybrid.Hybrid.edge)
PAIR = bytes(cells.PAIRPAL.get((a, b), cells.PAIRPAL.get((a, a) if a else (b, b), 0)) if a < 3 and b < 3 else 0
             for a in range(4) for b in range(4))


def enc(c, J):
    """a cell -> (tile number, attributes) as the map has them"""
    if c[0] == 'S':
        return (SOLID_TILE + c[1], 0x0F) if not c[2] else (BORDER_TILE + c[2] - 1, 8 | cells.FILLPAL[c[1]])
    if c[0] == 'E':
        return (c[1] & 255, (c[1] >> 8) << 3 | c[2] << 5 | c[3] << 6 | cells.PAIRPAL[(c[4], c[5])])
    if c[0] == 'V':
        return (VLINE_TILE + (c[2] * 3 + c[3]) * 3 + c[1] - 1, 0x0F)
    return (JUNC_TILE + J[1][c[1]], 0x0F)


def tables():
    out = b''.join(struct.pack('<H', v) for v in hybrid.ILOG)
    out += b''.join(struct.pack('<h', v) for v in hybrid.LCOS)
    out += b''.join(struct.pack('<H', v) for v in hybrid.EXP[:3072])
    out += bytes(hybrid.ATAN)
    e = bytearray(25 * 64)
    for (hl, hr), v in hybrid.EDGE.items():
        o = (hl + 8) << 6 | (hr + 8) << 1
        if v == 'A':
            e[o + 1] = 0xFF
        elif v == 'B':
            e[o + 1] = 0xFE
        else:
            t, fx, fy, a1 = v
            e[o] = t & 255; e[o + 1] = (t >> 8) << 3 | fx << 5 | fy << 6 | a1
    return out + bytes(e)


def pack(tiles, attrs):
    """a row of 80 cells -> runs: [n - 1][tile][attr] one cell n times; [$80 | n - 1] then n cells"""
    cellsq = list(zip(tiles, attrs))
    out = bytearray(); i = 0; lit = []

    def flush():
        while lit:
            part = lit[:128]; del lit[:128]
            out.append(0x80 | len(part) - 1)
            for t, a in part:
                out.extend((t, a))
    while i < len(cellsq):
        j = i
        while j < len(cellsq) and cellsq[j] == cellsq[i] and j - i < 128:
            j += 1
        if j - i >= 2:
            flush(); out.extend((j - i - 1, cellsq[i][0], cellsq[i][1]))
        else:
            lit.append(cellsq[i])
        i = j
    flush()
    return bytes(out)


class Data:
    def __init__(self, lv, P, J, cache='build'):
        self.lv = lv; self.J = J
        self.lab = panolab.Lab(lv)
        self.hy = hybrid.Hybrid(lv, R)
        self.places = sorted(self.lab.grid(G))
        self.index = {q: i for i, q in enumerate(self.places)}
        xs = [v[0] for v in lv.vertexes]; ys = [v[1] for v in lv.vertexes]
        self.minx = min(xs) & ~63; self.miny = min(ys) & ~63
        self.nbx = (max(xs) - self.minx >> BLOCK) + 1; self.nby = (max(ys) - self.miny >> BLOCK) + 1
        assert self.nbx <= 128, 'the map is too wide for the place table'
        h = hashlib.sha1(pickle.dumps((lv.vertexes, [sorted(s.items()) for s in lv.segs], [sorted(s.items()) for s in lv.sectors],
                                       G, R, J[1], 3))).hexdigest()[:16]
        path = os.path.join(cache, f'far_{h}.pickle')
        if os.path.exists(path):
            self.far, self.block = pickle.load(open(path, 'rb'))
        else:
            self.far = [self._far(q) for q in self.places]
            self.block = []
            for by in range(self.nby):
                for bx in range(128):
                    p = (self.minx + (bx << BLOCK) + 32, self.miny + (by << BLOCK) + 32)
                    q = self.lab.place(p, G) if bx < self.nbx else None
                    self.block.append(0xFFFF if q is None else self.index[q])
            pickle.dump((self.far, self.block), open(path, 'wb'))
        self.scripts = script.build(lv, P, half=math.radians(54 + 6 + 11.25), reach=R + 16, ndir=16)

    def _far(self, q):
        img, _ = self.lab.stored(q, tmin=max(R - 0.75 * G, 1.0))
        return cells.classify(img.tolist())

    def place_of(self, x, y, last=None):
        """the place the ROM shows a player at (x, y): its index, or `last` where there is none"""
        bx = (x - self.minx) >> BLOCK; by = (y - self.miny) >> BLOCK
        i = self.block[by * 128 + bx] if 0 <= bx < 128 and 0 <= by < self.nby else 0xFFFF
        return last if i == 0xFFFF else i

    def far_of(self, i):
        cl = self.far[i]
        return cl, [[hybrid.fill_of(c) for c in row] for row in cl]

    def script_segs(self, x, y, direction):
        """the segs the ROM draws, in its order: the subsector's script for that sixteenth of a turn"""
        R_ = self.lab.P.R
        sc = self.scripts[R_.subsector_at(x, y)][direction]

        def run(b):
            out = []; o = 0
            while o < len(b):
                w, = struct.unpack_from('<H', b, o); o += 2
                if w & 0x8000:
                    la, lb = struct.unpack_from('<HH', b, o); o += 4
                    A, B = b[o:o + la], b[o + la:o + la + lb]; o += la + lb
                    out += run(A) + run(B) if R_.side(w & 0x7FFF, x, y) == 0 else run(B) + run(A)
                else:
                    out.append(w)
            return out
        return run(sc)

    def bins(self):
        """-> {name: bytes}"""
        lv = self.lv
        seg2 = b''.join(struct.pack('<hhHxx', ux, uy, tn) for ux, uy, tn in self.hy.st.seg)
        packed = []
        for cl in self.far:
            rows = [[enc(c, self.J) for c in row] for row in cl]              # each row on its own
            packed.append(b''.join(pack([t for t, a in e], [a for t, a in e]) for e in rows))
        return dict(tables=tables(), seg2=seg2, block=b''.join(struct.pack('<H', v) for v in self.block), far=packed)
