"""The hybrid reference against true pictures: python3 tools/hybtest.py WAD LEVEL [sheet.png]"""
import sys, math, random
import numpy as np
from PIL import Image
sys.path.insert(0, 'tools')
from wad import Wad
from level import compile_level
import panolab, cells, junction, hybrid, pvs as pvsmod

RGB = np.array([(248, 248, 248), (168, 168, 168), (96, 96, 96), (0, 0, 0)], dtype=np.uint8)


def exact(v):
    """surface bytes -> the four-colour look drawn exactly, pixel by pixel (2-pixel columns doubled)"""
    w = np.repeat(v, 2, axis=1)
    out = (w & 3).astype(np.uint8)
    edge = np.zeros(w.shape, dtype=bool)
    edge[:, :-1] |= w[:, :-1] != w[:, 1:]; edge[:-1, :] |= w[:-1, :] != w[1:, :]
    out[edge] = 3
    return out


class Far:
    def __init__(self, lab, J, G, R):
        self.lab = lab; self.J = J; self.G = G; self.R = R; self.cache = {}

    def of(self, q):
        if q not in self.cache:
            img, _ = self.lab.stored(q, tmin=max(self.R - 0.75 * self.G, 1.0))
            cl = cells.classify(img.tolist())
            fill = [[hybrid.fill_of(c) for c in row] for row in cl]
            self.cache[q] = (cl, fill)
        return self.cache[q]


if __name__ == '__main__':
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    lab = panolab.Lab(lv)
    J = junction.learn(lv, lab.P.R, pvsmod.compute(lv))
    G, R, W = 64, 384, 20
    far = Far(lab, J, G, R); hy = hybrid.Hybrid(lv, R)
    rnd = random.Random(11)
    pts = rnd.sample(sorted(lab.grid(8)), 120)
    e_h = []; e_c = []; cnt = []; sheet = []
    for n, (x, y) in enumerate(pts):
        c0 = rnd.randrange(80)
        q = lab.place((x, y), G)
        if q is None:
            continue
        true, _ = lab.P.render(x, y)
        tw = true[:, (np.arange(4 * c0, 4 * c0 + 4 * W)) % 320]
        want = exact(tw)
        cols = hy.render(x, y, c0, W, far.of(q), lab.eye((x, y)))
        got = np.array(cells.shown([[cols[k][cy] for k in range(W)] for cy in range(16)], J))
        old = np.array(cells.shown(cells.classify(tw.tolist()), J))
        e_h.append(float((got != want).mean()) * 100); e_c.append(float((old != want).mean()) * 100)
        cnt.append(dict(hy.count))
        if True:
            sheet.append(np.concatenate([RGB[want], np.full((128, 4, 3), 255, np.uint8) * [1, 0, 0], RGB[old], np.full((128, 4, 3), 255, np.uint8) * [1, 0, 0], RGB[got]], axis=1))
    print(f'{len(e_h)} views: pixels unlike the exact four-colour picture: today\'s cells from true columns {np.mean(e_c):.1f}%, hybrid {np.mean(e_h):.1f}% (worst {max(e_h):.1f}%)')
    for k in cnt[0]:
        v = [c[k] for c in cnt]
        print(f'  {k}: mean {np.mean(v):.0f}, most {max(v)}')
    if len(sys.argv) > 3:
        worst = sorted(range(len(e_h)), key=lambda i: -e_h[i])[:6]
        print('worst:', [(pts[i], round(e_h[i], 1)) for i in worst])
        Image.fromarray(np.concatenate([sheet[i] for i in worst], axis=0).astype(np.uint8)).save(sys.argv[3])
