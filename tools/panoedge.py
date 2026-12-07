"""The same question as panozip.py, with the panorama kept not as tiles but as its edges: at each of the 80 cell
boundaries round the turn, the surfaces down the column and the rows where they change.  Rows move a little from
place to place, where tiles change outright.  An estimate from the statistics (what an entropy coder would
reach), not a codec:  python3 tools/panoedge.py WAD LEVEL"""
import sys, math, collections
import numpy as np
sys.path.insert(0, 'tools')
from wad import Wad
from level import compile_level
import panolab
from panozip import BOX, level_of


def columns(img):
    """per cell boundary: (the surfaces down it, the rows where one ends)"""
    out = []
    for c in range(0, 320, 4):
        col = img[:, c]
        cut = list(np.nonzero(col[1:] != col[:-1])[0] + 1)
        while len(cut) > 14:                                # (a column's record holds 14: the thinnest run goes)
            ends = [0] + cut + [128]
            i = min(range(1, len(ends) - 1), key=lambda k: ends[k + 1] - ends[k] if k < len(ends) - 2 else ends[k] - ends[k - 1])
            del cut[i - 1]
        cut = [c2 for k, c2 in enumerate(cut) if col[c2] != col[cut[k - 1] if k else 0]] if len(cut) != len(set(cut)) else cut
        out.append((tuple(int(col[i]) for i in [0] + list(cut)), tuple(int(v) for v in cut)))
    return out


def bits(hist):
    n = sum(hist.values())
    return -sum(v * math.log2(v / n) for v in hist.values()) if n else 0.0


if __name__ == '__main__':
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    lab = panolab.Lab(lv)
    x0, y0, x1, y1 = BOX
    region = sorted(q for q in lab.grid(8) if x0 <= q[0] <= x1 and y0 <= q[1] <= y1)
    parent = {}; todo = list(region); known = set(region)
    while todo:
        q = todo.pop(); g = level_of(q)
        if g == 64:
            continue
        p = lab.place(q, 2 * g); parent[q] = p
        if p is not None and p not in known:
            known.add(p); todo.append(p)
    E = {}
    for q in sorted(known):
        E[q] = columns(lab.stored(q)[0]); lab.cache.clear()
    counts = {64: 908, 32: 3817 - 908, 16: 15871 - 3817, 8: 62249 - 15871}
    nsurf = len({s for e in E.values() for seq, _ in e for s in seq})

    def get(q):
        if q not in E:
            E[q] = columns(lab.stored(q)[0]); lab.cache.clear()
        return E[q]

    def estimate(T, two, levels=(64, 32, 16, 8)):
        """bytes a place by level.  T: a row is left as predicted if within T of the truth (what is stored is then
        what the next level is predicted from); two: predicted from the places either side, not one"""
        R = {}; H = collections.defaultdict(collections.Counter); per = collections.defaultdict(collections.Counter)
        raw = collections.Counter(); off = []
        for g in levels:
            for q in sorted(known):
                if level_of(q) != g and not (g == levels[-1] and level_of(q) < g):
                    continue
                if level_of(q) < levels[-1]:
                    continue
                e = E[q]; p = parent.get(q)
                p1 = R.get(p) if p is not None else None
                p2 = None
                if two and p is not None:
                    o = (2 * q[0] - p[0], 2 * q[1] - p[1])
                    if o in lab.grid(2 * g) and lab.sees(q, o):
                        if o not in R:
                            R[o] = get(o)
                        p2 = R[o]
                rec = []
                for c in range(80):
                    seq, rows = e[c]
                    pred = None
                    if p1 is not None and p1[c][0] == seq:
                        pred = p1[c][1]
                        if p2 is not None and p2[c][0] == seq:
                            pred = tuple((a + b + 1) // 2 for a, b in zip(pred, p2[c][1]))
                        mode = 0
                    elif p2 is not None and p2[c][0] == seq:
                        pred = p2[c][1]; mode = 3
                    elif c and e[c - 1][0] == seq:
                        pred = rec[c - 1][1]; mode = 1
                    if pred is None:
                        H['mode'][2] += 1; per[q]['mode', 2] += 1
                        raw[q] += 4 + len(seq) * math.log2(nsurf) + len(rows) * 7
                        rec.append((seq, rows)); continue
                    H['mode'][mode] += 1; per[q]['mode', mode] += 1
                    out = []
                    for a, b in zip(rows, pred):
                        d = a - b
                        if abs(d) <= T:
                            d = 0
                        k = 'dx' if mode == 1 else 'dt'
                        H[k][d] += 1; per[q][k, d] += 1
                        out.append(b + d); off.append(abs(b + d - a))
                    rec.append((seq, tuple(out)))
                R[q] = rec
        cost = {k: {s: -math.log2(v / sum(h.values())) for s, v in h.items()} for k, h in H.items()}
        by = collections.defaultdict(list)
        for q in region:
            if q in R and (per[q] or raw[q]):
                by[level_of(q)].append((sum(n * cost[k][s] for (k, s), n in per[q].items()) + raw[q]) / 8)
        return by, H, float(np.mean(off)) if off else 0.0

    print(f'{"":44}{"bytes a place, by level":^28}{"whole level, MB, a place every":>34}')
    print(f'{"":44}{"64":>7}{"32":>7}{"16":>7}{"8":>7}{"8":>12}{"16":>8}{"32":>8}')
    for name, T, two in (('one parent, exact', 0, False), ('one parent, rows within 1', 1, False), ('one parent, rows within 2', 2, False),
                         ('two parents, exact', 0, True), ('two parents, rows within 1', 1, True), ('two parents, rows within 2', 2, True)):
        by, H, off = estimate(T, two)
        m = {g: float(np.mean(by[g])) for g in (64, 32, 16, 8)}
        tot = lambda gs: sum(m[g] * counts[g] for g in gs) / 1e6
        print(f'{name:44}' + ''.join(f'{m[g]:7.0f}' for g in (64, 32, 16, 8)) + f'{tot((64, 32, 16, 8)):12.1f}{tot((64, 32, 16)):8.1f}{tot((64, 32)):8.1f}'
              + f'   rows off by {off:.2f} on average')
    mm = H['mode']; n = sum(mm.values())
    print(f'(last line: columns from both or one parent {100 * (mm[0] + mm[3]) / n:.0f}%, from the left {100 * mm[1] / n:.0f}%, afresh {100 * mm[2] / n:.0f}%)')
