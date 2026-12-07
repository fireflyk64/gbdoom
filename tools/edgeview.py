"""From a place's edges to the view's cells: the reference for a ROM that draws from stored panoramas.

At each cell boundary the place has the surfaces down the column and the rows where they change (panoedge.py).
A cell column lies between two boundaries, L and R:
  the surfaces they share from the top, and those they share from the bottom, are joined: an edge between two
  shared surfaces runs straight from its row at L to its row at R, and its cells come from the edge table as
  the near walls' do (hybrid.py);
  between them is a band where L and R differ (a wall's end is in the column): its left `split` 2-pixel columns
  are as L, flat, the rest as R.  A cell in the band: if the greater part has an edge in the cell, that edge,
  level; else an upright boundary between what L and R have at the cell's middle (or one fill).
python3 tools/edgeview.py WAD LEVEL [sheet.png]     against true pictures"""
import sys, math, random
import numpy as np
sys.path.insert(0, 'tools')
import cells, hybrid

EDGE = hybrid.EDGE


def split_of(img, c, L, R):
    """how many of cell column c's four 2-pixel columns are more as L than as R (L's part is on the left)"""
    def flat(col):
        seq, rows = col
        out = np.zeros(128, dtype=np.uint8); y = 0
        for s, r in zip(seq, list(rows) + [128]):
            out[y:r] = s; y = r
        return out
    fl, fr = flat(L), flat(R)
    best = None
    for s in range(5):
        cost = sum(int((img[:, (4 * c + i) % 320] != (fl if i < s else fr)).sum()) for i in range(4))
        if best is None or cost < best[0]:
            best = (cost, s)
    return best[1]


def at(col, y):
    seq, rows = col
    for s, r in zip(seq, list(rows) + [128]):
        if y < r:
            return s
    return seq[-1]


def cell_column(L, R, split, joined=True, full=False):
    """-> 16 cells (as cells.shown takes them).  full: with the surfaces themselves, not their four-colour fills:
    ('S', surface), ('E', edge table entry, surface above, below), ('V', split, surface left, right)"""
    def S(a):
        return ('S', a) if full else ('S', a & 3, 0)

    def E(e, a, b):
        return ('E', e, a, b) if full else hybrid.Hybrid.edge(e, a & 3, b & 3)

    def V(n, a, b):
        return ('V', n, a, b) if full else ('V', n, a & 3, b & 3)
    (sl, rl), (sr, rr) = L, R
    if sl == sr:
        p, q = len(sl), 0
    elif joined:
        p = 0
        while p < min(len(sl), len(sr)) and sl[p] == sr[p]:
            p += 1
        q = 0
        while q < min(len(sl), len(sr)) - p and sl[-1 - q] == sr[-1 - q]:
            q += 1
    else:
        p = q = 0
    # the joined edges, top to bottom: (row at L, row at R, surface above, surface below)
    top = [(rl[j], rr[j], sl[j], sl[j + 1]) for j in range(p - 1)]
    bot = [(rl[len(rl) - t], rr[len(rr) - t], sl[-t - 1], sl[-t]) for t in range(q - 1, 0, -1)]
    if sl == sr:
        band = None
    else:
        priv = list(rl[max(p - 1, 0):len(rl) - max(q - 1, 0)]) + list(rr[max(p - 1, 0):len(rr) - max(q - 1, 0)])
        band = (min(priv) if p else 0, max(priv) if q else 128) if priv else (0, 128)
    out = []
    for cy in range(16):
        y0 = 8 * cy
        if band is not None and band[0] < y0 + 8 and band[1] > y0:
            dom = L if split >= 2 else R
            cut = [r for r in dom[1] if y0 < r < y0 + 8]
            if cut:
                r = cut[0]
                e = EDGE[r - y0, r - y0]
                out.append(E(e, at(dom, r - 1), at(dom, cut[-1]))); continue
            a, b = at(L, y0 + 4), at(R, y0 + 4)
            if split == 0 or split == 4 or a == b:
                out.append(S(a if split else b))
            else:
                out.append(V(split, a, b))
            continue
        edges = top if (band is None or y0 + 8 <= band[0]) else bot
        z = None; cross = []
        for j, (yl, yr, sa, sb) in enumerate(edges):
            e = EDGE[min(16, max(-8, yl - y0)), min(16, max(-8, yr - y0))]
            if e == 'A':
                if z is None:
                    z = sa
                break
            if e == 'B':
                z = sb
            else:
                cross.append((e, sa, sb))
        if cross:
            out.append(E(cross[0][0], cross[0][1], cross[-1][2]))
        else:
            if z is None:                                     # no edge at all here: the one surface
                z = at(L, y0 + 4)
            out.append(S(z))
    return out


if __name__ == '__main__':
    from PIL import Image
    from wad import Wad
    from level import compile_level
    import panolab, hybtest
    from panoedge import columns
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    lab = panolab.Lab(lv)
    rnd = random.Random(4)
    pts = rnd.sample(sorted(lab.grid(16)), 150)
    res = {k: [] for k in ('halves', 'split', 'joined')}
    sheet = []
    for n, q in enumerate(pts):
        img, _ = lab.stored(q); lab.cache.clear()
        cols = columns(img)
        c0 = rnd.randrange(80)
        want = hybtest.exact(img[:, np.arange(4 * c0, 4 * c0 + 80) % 320])
        for name in res:
            cl = []
            for k in range(20):
                c = (c0 + k) % 80
                L, R = cols[c], cols[(c + 1) % 80]
                s = 2 if name == 'halves' else split_of(img, c, L, R)
                cl.append(cell_column(L, R, s, joined=(name == 'joined')))
            got = np.array(cells.shown([[cl[k][cy] for k in range(20)] for cy in range(16)], None))
            res[name].append(float((got != want).mean()) * 100)
        if n < 5:
            sheet.append(np.concatenate([hybtest.RGB[want], np.full((128, 4, 3), 255, np.uint8) * [1, 0, 0], hybtest.RGB[got]], axis=1))
    print('pixels unlike the exact four-colour picture of the same place, 150 views:')
    for name, label in (('halves', 'a differing column in two flat halves'), ('split', '... split where the wall\'s end is'),
                        ('joined', '... and the shared surfaces\' edges joined')):
        print(f'  {label:44} {np.mean(res[name]):.1f}% (worst {max(res[name]):.1f}%)')
    if len(sys.argv) > 3:
        Image.fromarray(np.concatenate(sheet, axis=0).astype(np.uint8)).save(sys.argv[3])
