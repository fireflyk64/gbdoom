"""The view in the level's colours: a mock-up, and what eight palettes a place can do.
A palette is three colours and black (index 2: the outlines).  An edge's tile has what is one side of it as
colour 0 and the other as colour 1, which way round being the tile's: so an edge needs a palette with its two
colours in those two places, that way round.  A fill needs its colour anywhere; an upright line both of its.
For each place the build would choose the eight palettes that serve its cells best; a cell whose colours no
palette has together takes the nearest.
python3 tools/colours.py WAD LEVEL sheet.png"""
import sys, random, collections
import numpy as np
sys.path.insert(0, 'tools')
import atlas, edgeview, cells

NPAL = 8


def demands(cl):
    """cells -> what they ask of the palettes: {('E', c0, c1): n, ('S', c): n, ('V', a, b): n}"""
    d = collections.Counter()
    for col in cl:
        for c in col:
            if c[0] == 'S':
                d['S', c[1] >> 2] += 1
            elif c[0] == 'E':
                t, fx, fy, a1 = c[1]
                a, b = c[2] >> 2, c[3] >> 2
                d[('E',) + ((b, a) if a1 else (a, b))] += 1
            else:
                a, b = sorted((c[2] >> 2, c[3] >> 2))
                d['V', a, b] += 1
    return d


def choose(d, fills_last=False):
    """-> palettes: [[c0, c1, c3]] (None: free).  fills_last: only the edges' pairs; the caller places the rest"""
    pals = []
    for (k, *c), n in sorted(((k, n) for k, n in d.items() if k[0] == 'E'), key=lambda kn: -kn[1]):
        if c[0] == c[1]:
            continue
        if not any(p[0] == c[0] and p[1] == c[1] for p in pals) and len(pals) < NPAL:
            pals.append([c[0], c[1], None])
    while len(pals) < NPAL:
        pals.append([None, None, None])
    have = lambda c: any(c in p for p in pals)
    if fills_last:
        return pals
    for want in sorted((k for k in d if k[0] != 'E'), key=lambda k: -d[k]):
        need = [c for c in want[1:] if not have(c)] if want[0] == 'S' else None
        if want[0] == 'S':
            for c in need:
                p = next((p for p in pals if None in p), None)
                if p:
                    p[p.index(None)] = c
        else:
            a, b = want[1:]
            if any(a in p and b in p for p in pals):
                continue
            for x, y in ((a, b), (b, a)):
                p = next((p for p in pals if x in p and None in p), None)
                if p:
                    p[p.index(None)] = y; break
            else:
                p = next((p for p in pals if p.count(None) >= 2), None)
                if p:
                    p[p.index(None)] = a; p[p.index(None)] = b
    return pals


def serve(c, pals, rgb):
    """a cell -> (palette, its pattern of palette indices 0, 1, 2 (black), 3), exact?"""
    dist = lambda x, y: 1e9 if y is None else float(((rgb[x].astype(int) - rgb[y].astype(int)) ** 2).sum())
    if c[0] == 'S':
        col = c[1] >> 2
        best = min(((dist(col, p[i]), pi, i) for pi, p in enumerate(pals) for i in range(3)))
        return best[1], np.full((8, 8), (0, 1, 3)[best[2]], dtype=np.uint8), best[0] == 0
    if c[0] == 'E':
        t, fx, fy, a1 = c[1]
        a, b = c[2] >> 2, c[3] >> 2
        c0, c1 = (b, a) if a1 else (a, b)
        best = min(((dist(c0, p[0]) + dist(c1, p[1]), pi) for pi, p in enumerate(pals)))
        return best[1], np.array(atlas.pattern(edgeview.hybrid.ATILES[t], fx, fy), dtype=np.uint8), best[0] == 0
    n, a, b = c[1], c[2] >> 2, c[3] >> 2
    best = min(((dist(a, p[i]) + dist(b, p[j]), pi, i, j) for pi, p in enumerate(pals) for i in range(3) for j in range(3)))
    pat = np.full((8, 8), (0, 1, 3)[best[3]], dtype=np.uint8)
    pat[:, :2 * n] = (0, 1, 3)[best[2]]; pat[:, 2 * n - 1] = 2
    return best[1], pat, best[0] == 0


def picture(cl, pals, rgb):
    """-> (RGB image of the cell columns, the share of cells served exactly)"""
    img = np.zeros((128, 8 * len(cl), 3), dtype=np.uint8); ok = 0
    for k, col in enumerate(cl):
        for cy, c in enumerate(col):
            pi, pat, exact = serve(c, pals, rgb)
            p = pals[pi]
            lut = np.array([rgb[p[0]] if p[0] is not None else (0, 0, 0), rgb[p[1]] if p[1] is not None else (0, 0, 0), (0, 0, 0),
                            rgb[p[2]] if p[2] is not None else (0, 0, 0)], dtype=np.uint8)
            img[cy * 8:cy * 8 + 8, k * 8:k * 8 + 8] = lut[pat]; ok += exact
    return img, ok / (16 * len(cl))


if __name__ == '__main__':
    from PIL import Image
    from wad import Wad
    from level import compile_level
    import panolab
    from panoedge import columns
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    lab = panolab.Lab(lv)
    rgb = np.array([[c * 255 // 31 for c in t] for t in lv.colors] + [(0, 0, 0)] * (64 - len(lv.colors)), dtype=np.uint8)
    rnd = random.Random(8)
    pts = [(lv.start[0] // 22 * 22, lv.start[1] // 22 * 22)] + rnd.sample(sorted(lab.grid(22)), 119)
    pts = [q for q in pts if q in lab.grid(22)]
    grey = np.array([(248, 248, 248), (168, 168, 168), (96, 96, 96), (0, 0, 0)], dtype=np.uint8)
    sheet = []; exact = []; npairs = []; ncols = []
    for n, q in enumerate(pts):
        img, _ = lab.stored(q); lab.cache.clear()
        cols = columns(img)
        splits = [edgeview.split_of(img, (c - 1) % 80, cols[c - 1], cols[c]) for c in range(80)]
        whole = [edgeview.cell_column(cols[c], cols[(c + 1) % 80], splits[(c + 1) % 80], full=True) for c in range(80)]
        d = demands(whole)
        pals = choose(d)
        npairs.append(sum(1 for k in d if k[0] == 'E' and k[1] != k[2])); ncols.append(len({c for k in d for c in k[1:]}))
        _, e = picture(whole, pals, rgb); exact.append(e * 100)
        if n < 5:
            c0 = (40 + 13 * n) % 80
            view = [whole[(c0 + k) % 80] for k in range(20)]
            now = np.array(cells.shown([[edgeview.cell_column(cols[(c0 + k) % 80], cols[(c0 + k + 1) % 80], splits[(c0 + k + 1) % 80])[cy]
                                         for k in range(20)] for cy in range(16)], None))
            free = [[k[1], k[2], None] for k in d if k[0] == 'E'] + [[k[1], None, None] for k in d if k[0] == 'S'] \
                + [[k[1], k[2], None] for k in d if k[0] == 'V']
            ideal, _ = picture(view, free, rgb)
            real, _ = picture(view, pals, rgb)
            bar = np.full((128, 4, 3), 255, dtype=np.uint8) * np.array([1, 0, 0], dtype=np.uint8)
            sheet.append(np.concatenate([grey[now], bar, ideal, bar, real], axis=1))
    print(f'{len(pts)} places (their whole turn): {np.mean(ncols):.1f} colours and {np.mean(npairs):.1f} two-colour edges (way round counted) '
          f'on average, {max(npairs)} at most')
    print(f'with {NPAL} palettes chosen for the place: {np.mean(exact):.1f}% of cells get their own colours ({min(exact):.1f}% in the worst place)')
    Image.fromarray(np.concatenate(sheet, axis=0)).resize((3 * (480 + 8), 3 * 128 * len(sheet)), Image.NEAREST).save(sys.argv[3])
