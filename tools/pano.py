"""Experiment: the whole turn seen from a place as one wide picture (a panorama, 640 pixels = 360 degrees), made
at build time; the Game Boy would then scroll it to turn and swap it to move.  This measures what that costs:
python3 tools/pano.py WAD LEVEL out.png"""
import sys, math, random, collections
sys.path.insert(0, 'tools')
import numpy as np
from PIL import Image
from wad import Wad
from level import compile_level
from engine import Renderer
import cells, junction, pvs as pvsmod

NC = 320                 # columns round the circle, 2 pixels each
K = 160 / (math.pi / 2)  # pixels per radian (and per unit of slope, up and down)
H = 128


class Pano:
    def __init__(self, lv):
        self.lv = lv
        V = np.array(lv.vertexes, dtype=float)
        self.A = V[[s['v1'] for s in lv.segs]]; self.B = V[[s['v2'] for s in lv.segs]]
        self.E = self.B - self.A
        th = (np.arange(NC) + 0.5) * 2 * math.pi / NC
        self.D = np.stack([np.cos(th), -np.sin(th)], axis=1)      # clockwise, as the screen goes left to right
        self.R = Renderer(lv)

    def render(self, px, py):
        """-> H rows of NC surface bytes"""
        lv = self.lv
        viewz = lv.sectors[self.R.sector_at(int(px), int(py))]['floor'] + 41
        rx = self.A[:, 0] - px; ry = self.A[:, 1] - py
        den = self.D[:, 0:1] * self.E[None, :, 1] - self.D[:, 1:2] * self.E[None, :, 0]          # rays x segs
        with np.errstate(divide='ignore', invalid='ignore'):
            t = (rx * self.E[:, 1] - ry * self.E[:, 0])[None, :] / den
            u = (rx[None, :] * self.D[:, 1:2] - ry[None, :] * self.D[:, 0:1]) / den
        hit = (t > 0.5) & (u >= 0) & (u < 1) & (den > 0)          # den > 0: seen from the seg's front
        img = np.zeros((H, NC), dtype=np.uint8)
        for k in range(NC):
            idx = np.nonzero(hit[k])[0]
            idx = idx[np.argsort(t[k, idx])]
            ct, cb = 0, H
            col = img[:, k]
            for i in idx:
                if ct >= cb:
                    break
                sg = lv.segs[i]; fs = lv.sectors[sg['front']]
                sc = K / t[k, i]

                def row(h):
                    return int(min(max(math.floor(64.5 - (h - viewz) * sc + 0.5), 0), H))
                fc, ff = fs['ceil'], fs['floor']
                bs = lv.sectors[sg['back']] if sg['back'] >= 0 else None
                if bs and fs['sky'] and bs['sky']:
                    fc = bs['ceil']
                yl = min(max(row(fc), ct), cb); yh = min(max(row(ff), yl), cb)
                if fc > viewz or fs['sky']:
                    col[ct:yl] = fs['ccol']
                if ff < viewz:
                    col[yh:cb] = fs['fcol']
                if bs is None or bs['ceil'] <= ff or bs['floor'] >= fc or bs['ceil'] <= bs['floor']:
                    if bs is None:
                        col[yl:yh] = sg['mcol']
                    else:
                        m = min(max(row(bs['ceil']), yl), yh); col[yl:m] = sg['ucol']
                        m2 = max(min(row(bs['floor']), yh), m); col[m2:yh] = sg['lcol']
                    ct = cb
                    break
                ct, cb = yl, yh
                if bs['ceil'] < fc:
                    m = min(max(row(bs['ceil']), yl), yh); col[yl:m] = sg['ucol']; ct = m
                if bs['floor'] > ff:
                    m = max(min(row(bs['floor']), yh), ct); col[m:yh] = sg['lcol']; cb = m
        return img.tolist()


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


def encode(cl):
    """bytes a panorama would take: per column of 16 cells, runs of equal cells; identical columns stored once"""
    cols = []
    for cx in range(len(cl[0])):
        runs = []
        for cy in range(16):
            c = cl[cy][cx]
            if runs and runs[-1][0] == c:
                runs[-1][1] += 1
            else:
                runs.append([c, 1])
        cols.append(tuple((c, n) for c, n in runs))
    uniq = set(cols)
    return len(cols) + sum(1 + 2 * len(r) + sum(1 for c, n in r if n > 1) for r in uniq), len(uniq)


if __name__ == '__main__':
    wad = Wad(sys.argv[1]); lv = compile_level(wad, sys.argv[2])
    Pn = Pano(lv); R = Pn.R
    J = junction.learn(lv, R, pvsmod.compute(lv))
    for G in (8, 12, 16, 24):
        print(f'grid of {G} units: {len(standable(lv, R, G))} places to stand')
    pts = standable(lv, R, 16)
    rnd = random.Random(3); sample = rnd.sample(pts, 40)
    tot = 0; kinds = collections.Counter(); ucols = 0
    for i, (x, y) in enumerate(sample):
        cl = cells.classify(Pn.render(x, y))
        b, u = encode(cl); tot += b; ucols += u
        for row in cl:
            for c in row:
                kinds[c[0]] += 1
    n = len(sample)
    print(f'a panorama: {tot / n:.0f} bytes on average ({ucols / n:.0f} different columns of 80); cells: ' + ', '.join(f'{k} {v / n:.0f}' for k, v in kinds.items()))
    RGB = [(248, 248, 248), (168, 168, 168), (96, 96, 96), (0, 0, 0)]
    sheet = Image.new('RGB', (640, 3 * 132), (60, 0, 60))
    for i, (x, y) in enumerate([(lv.start[0], lv.start[1])] + sample[:2]):
        sh = cells.shown(cells.classify(Pn.render(x, y)), J)
        t = Image.new('RGB', (640, 128)); t.putdata([RGB[v] for r in sh for v in r]); sheet.paste(t, (0, i * 132))
    sheet.resize((1280, 3 * 264), Image.NEAREST).save(sys.argv[3])
