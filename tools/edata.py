"""The data of a ROM that draws from stored panoramas (edgepack.py, edgeview.py): a place every G units, each
packed on its own, and for every point of that grid which place a player there is shown."""
import os, pickle, hashlib, struct
import panolab, edgepack, edgeview
from panoedge import columns

G, W = 22, 20
RECIP = 65536 // G + 1          # (v * RECIP) >> 16 = v // G for the distances a level has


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

    def place_of(self, x, y, last=None):
        """the place the ROM shows a player at (x, y): its index, or `last` where the grid has none"""
        i = (x - self.gx0 + G // 2) // G; j = (y - self.gy0 + G // 2) // G
        v = self.grid[j * 256 + i] if 0 <= i < 256 and 0 <= j < self.nby else 0xFFFF
        return last if v == 0xFFFF else v

    def cells(self, place, c0):
        """the W cell columns from strip cell c0 on, as the ROM is to draw them"""
        cols, splits = edgepack.unpack(self.packed[place])
        return [edgeview.cell_column(cols[(c0 + k) % 80], cols[(c0 + k + 1) % 80], splits[(c0 + k + 1) % 80]) for k in range(W)]
