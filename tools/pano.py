"""Panoramas: the whole turn seen from a place as one wide picture (640 pixels = 360 degrees), made at build
time.  The Game Boy would scroll it to turn and swap it to move.  This is the picture maker (rays, in C)."""
import os, sys, math, ctypes, subprocess
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from engine import Renderer
import pvs as pvsmod

BANDS = True             # walls as their textures' strips of colour
NC = 320                 # columns round the circle, 2 pixels each
K = 160 / (math.pi / 2)  # pixels per radian (and per unit of slope, up and down)
H = 128


def _lib():
    so = os.path.join(HERE, '..', 'build', 'pano.so'); src = os.path.join(HERE, 'pano.c')
    if not os.path.exists(so) or os.path.getmtime(so) < os.path.getmtime(src):
        os.makedirs(os.path.dirname(so), exist_ok=True)
        subprocess.check_call(['cc', '-O2', '-shared', '-fPIC', '-o', so, src, '-lm'])
    return ctypes.CDLL(so)


class Pano:
    def __init__(self, lv):
        self.lv = lv
        self.R = Renderer(lv)
        V = lv.vertexes
        self.seg = np.array([[V[s['v1']][0], V[s['v1']][1], V[s['v2']][0] - V[s['v1']][0], V[s['v2']][1] - V[s['v1']][1]]
                             for s in lv.segs], dtype=np.float64)
        self.segi = np.array([[s['front'], s['back'], s['ucol'], s['lcol'], s['mcol']] for s in lv.segs], dtype=np.int32)
        self.sect = np.array([[s['floor'], s['ceil'], int(s['sky']), s['fcol'], s['ccol']] for s in lv.sectors], dtype=np.int32)
        self.lib = _lib()
        # each wall part's texture strips as heights in the level (BANDS: off to see the walls plain):
        # per seg, for its upper, lower and middle part, where in `bands` its list is (-1: one colour)
        off = []; flat = []
        for s in lv.segs:
            fs = lv.sectors[s['front']]; bs = lv.sectors[s['back']] if s['back'] >= 0 else None
            for key in ('ubands', 'lbands', 'mbands'):
                b = s.get(key) if BANDS else None
                if not b or len(b[1]) < 2:
                    off.append(-1); continue
                Ht, strips = b
                low, upper = s['flags'] & 16, s['flags'] & 8
                if key == 'mbands':
                    zt, zb = fs['ceil'], fs['floor']
                    top = zb + Ht if low else zt
                elif key == 'ubands':
                    zt, zb = fs['ceil'], (bs['ceil'] if bs else fs['floor'])
                    top = zt if upper else zb + Ht
                else:
                    zt, zb = (bs['floor'] if bs else fs['ceil']), fs['floor']
                    top = fs['ceil'] if low else zt
                if zt <= zb:
                    off.append(-1); continue
                lst = []; z = zt; r = (top - zt + s['yoff']) % Ht
                while z > zb and len(lst) < 12:
                    a, e, c = next(t for t in strips if t[0] <= r < t[1])
                    z = max(zb, z - (e - r)); r = e % Ht
                    if lst and lst[-1][1] == c:
                        lst[-1] = (z, c)
                    else:
                        lst.append((z, c))
                if len(lst) < 2:
                    off.append(-1); continue
                off.append(len(flat)); flat += [len(lst)] + [v for zc in lst for v in zc]
        self.bandoff = np.array(off, dtype=np.int32); self.bands = np.array(flat + [0], dtype=np.int32)
        th = (np.arange(NC) + 0.5) * 2 * math.pi / NC             # column 0 looks east; then clockwise
        self.dir = np.ascontiguousarray(np.stack([np.cos(th), -np.sin(th)], axis=1))
        self.vs = np.full(NC, K)

    def _cast(self, px, py, dirs, vs, viewz=None, tmin=0.01, tmax=0.0):
        n = len(vs)
        out = np.zeros((n, H), dtype=np.uint8); depth = np.zeros(n, dtype=np.float32)
        if viewz is None:
            viewz = self.lv.sectors[self.R.sector_at(int(math.floor(px)), int(math.floor(py)))]['floor'] + 41
        p = lambda a: a.ctypes.data_as(ctypes.c_void_p)
        self.lib.cast(len(self.seg), p(self.seg), p(self.segi), p(self.sect), ctypes.c_double(px), ctypes.c_double(py),
                      ctypes.c_double(viewz), n, p(dirs), p(vs), H, p(out), p(depth),
                      ctypes.c_double(tmin), ctypes.c_double(tmax), p(self.bandoff), p(self.bands))
        return np.ascontiguousarray(out.T), depth

    def render(self, px, py, viewz=None, tmin=0.01, tmax=0.0):
        """-> (H rows of NC surface bytes, per column how far the wall that ends it is).
        tmin: leave out all that is nearer; tmax: stop there, 255 where more would show"""
        return self._cast(px, py, self.dir, self.vs, viewz, tmin, tmax)

    def persp(self, px, py, angle):
        """the flat 80-column view the real-time renderer draws (engine.py), for checking this against it"""
        a = ((angle >> 6) & 1023) * 2 * math.pi / 1024
        f = np.array([math.cos(a), math.sin(a)]); r = np.array([math.sin(a), -math.cos(a)])
        tx = (np.arange(80) + 0.5 - 40) / 40
        d = f[None, :] + tx[:, None] * r[None, :]
        ln = np.hypot(d[:, 0], d[:, 1])
        return self._cast(px, py, np.ascontiguousarray(d / ln[:, None]), 80 * ln)[0]


def standable(lv, R, G):
    """grid points a player could stand on: inside, 16 clear of every wall, under 56 of headroom"""
    walls = [(lv.vertexes[L['v1']], lv.vertexes[L['v2']]) for L in lv.linedefs if L['back'] < 0 or L['flags'] & 1]
    W1 = np.array([w[0] for w in walls], dtype=float); W2 = np.array([w[1] for w in walls], dtype=float)
    xs = [v[0] for v in lv.vertexes]; ys = [v[1] for v in lv.vertexes]
    polys = pvsmod.subsector_polys(lv)
    out = []
    for ss, poly in enumerate(polys):
        if not poly or len(poly) < 3:
            continue
        sec = lv.sectors[lv.segs[lv.ssectors[ss][1]]['front']]
        if sec['ceil'] - sec['floor'] < 56:
            continue
        x0 = math.ceil(min(p[0] for p in poly) / G) * G; y0 = math.ceil(min(p[1] for p in poly) / G) * G
        y = y0
        while y <= max(p[1] for p in poly):
            x = x0
            while x <= max(p[0] for p in poly):
                s = set()
                for i in range(len(poly)):
                    a, b = poly[i], poly[(i + 1) % len(poly)]
                    v = (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])
                    if abs(v) > 1e-9:
                        s.add(v > 0)
                if len(s) < 2:
                    P = np.array([x, y], dtype=float)
                    d = W2 - W1; tt = np.clip(((P - W1) * d).sum(axis=1) / np.maximum((d * d).sum(axis=1), 1e-9), 0, 1)
                    if np.min(np.hypot(*(W1 + d * tt[:, None] - P).T)) >= 16:
                        out.append((x, y))
                x += G
            y += G
    return sorted(set(out))


if __name__ == '__main__':
    from wad import Wad
    from level import compile_level
    import check
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    P = Pano(lv)
    tot = bad = 0
    for x, y, a in check.views(lv, P.R, 40):
        P.R.render(x, y, a)
        ref = np.array(P.R.image()); got = P.persp(x, y, a)
        d = int((ref != got).sum()); tot += ref.size; bad += d
        print(x, y, a, f'{100 * d / ref.size:.2f}% differ')
    print(f'{100 * bad / tot:.2f}% of pixels differ from engine.py')
