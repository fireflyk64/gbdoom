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
        cut = np.nonzero(col[1:] != col[:-1])[0] + 1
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
    for use_parent in (False, True):
        # what each column is coded from: the same column of the parent place, the column to its left, or nothing
        H = collections.defaultdict(collections.Counter); per = collections.defaultdict(lambda: collections.Counter())
        raw = collections.Counter()
        for q in region:
            e = E[q]; p = parent.get(q) if use_parent else None
            pe = E.get(p) if p is not None else None
            for c in range(80):
                seq, rows = e[c]
                if pe is not None and pe[c][0] == seq:
                    H['mode'][0] += 1; per[q]['mode', 0] += 1
                    for a, b in zip(rows, pe[c][1]):
                        H['dt'][a - b] += 1; per[q]['dt', a - b] += 1
                elif c and e[c - 1][0] == seq:
                    H['mode'][1] += 1; per[q]['mode', 1] += 1
                    for a, b in zip(rows, e[c - 1][1]):
                        H['dx'][a - b] += 1; per[q]['dx', a - b] += 1
                else:
                    H['mode'][2] += 1; per[q]['mode', 2] += 1
                    raw[q] += 4 + len(seq) * math.log2(nsurf) + len(rows) * 7
        cost = {k: {s: -math.log2(v / sum(h.values())) for s, v in h.items()} for k, h in H.items()}
        size = {q: (sum(n * cost[k][s] for (k, s), n in per[q].items()) + raw[q]) / 8 for q in region}
        by = collections.defaultdict(list)
        for q in region:
            by[level_of(q)].append(size[q])
        tot = sum(np.mean(by[g]) * counts[g] for g in by) / 1e6
        m = H['mode']; n = sum(m.values())
        print(('from the parent place, else the column to the left' if use_parent else 'each place on its own (from the column to the left)') + ':')
        print('   bytes a place by level: ' + ', '.join(f'{g}: {np.mean(by[g]):.0f}' for g in (64, 32, 16, 8)) + f';  whole level {tot:.1f} MB')
        print(f'   columns coded from the parent {100 * m[0] / n:.0f}%, from the left {100 * m[1] / n:.0f}%, afresh {100 * m[2] / n:.0f}%')
        for k in ('dt', 'dx'):
            if H[k]:
                h = H[k]; t = sum(h.values())
                print(f'   {"rows against the parent" if k == "dt" else "rows against the left"}: unchanged {100 * h[0] / t:.0f}%, within 1 {100 * (h[0] + h[1] + h[-1]) / t:.0f}%, {bits(h) / t:.2f} bits each')
    e = [len(r) for q in region for _, r in E[q]]
    print(f'edges crossing a cell boundary: {np.mean(e):.1f} on average, {max(e)} at most; {nsurf} surfaces')
