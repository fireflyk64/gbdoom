"""How small can whole panoramas (everything, not only the far things) be stored, a place every 8 units?
python3 tools/panozip.py WAD LEVEL
Takes a region of the level, makes every place's panorama as cells, and tries:
  each on its own (runs of equal cells), as the ROM stores the far ones now
  a hierarchy: places every 64 units whole; those every 32 as what differs from the nearest of those; every 16
  from the nearest every 32; every 8 from the nearest every 16.  A place is then unpacked in at most four steps.
  the same, lossy: a cell is left as its parent has it if at most T of its 64 pixels would differ
and for each the bytes a place as a plain list of changes, and after a general compressor (zlib) as a guide to
what entropy coding could add."""
import sys, os, zlib, math, pickle, hashlib, collections
from multiprocessing import Pool
import numpy as np
sys.path.insert(0, 'tools')
from wad import Wad
from level import compile_level
import panolab, cells, junction, hydata, pvs as pvsmod

BOX = (700, -3760, 1700, -2800)          # the start room and the hall north of it


def setup():
    global lv, lab, J
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    lab = panolab.Lab(lv)
    J = junction.learn(lv, None, pvsmod.compute(lv))


def codes(q):
    """a place's whole panorama as 16 x 80 cell codes (tile | attributes << 8)"""
    img, _ = lab.stored(q)
    cl = cells.classify(img.tolist())
    lab.cache.clear()
    return np.array([[(lambda e: e[0] | e[1] << 8)(hydata.enc(c, J)) for c in row] for row in cl], dtype=np.uint16)


def level_of(q):
    for g in (64, 32, 16):
        if q[0] % g == 0 and q[1] % g == 0:
            return g
    return 8


def rle(a):
    """bytes as the ROM packs a panorama now: per row, runs and literals"""
    return sum(len(hydata.pack([int(v) & 255 for v in row], [int(v) >> 8 for v in row])) for row in a)


def changes(new, old):
    """the cells of `new` that are not as in `old`, as bytes: gap to the next changed cell (1 or 2 bytes), its code (2)"""
    idx = np.nonzero((new != old).ravel())[0]
    out = bytearray(); last = -1
    flat = new.ravel()
    for i in idx:
        gap = int(i - last - 1); last = int(i)
        out += bytes([gap]) if gap < 255 else bytes([255, gap & 255, gap >> 8])
        out += bytes([int(flat[i]) & 255, int(flat[i]) >> 8])
    return bytes(out)


if __name__ == '__main__':
    setup()
    x0, y0, x1, y1 = BOX
    region = sorted(q for q in lab.grid(8) if x0 <= q[0] <= x1 and y0 <= q[1] <= y1)
    # each place's parent: the nearest place of the next coarser grid it can see, standing as high
    parent = {}
    todo = list(region); known = set(region)
    while todo:
        q = todo.pop()
        g = level_of(q)
        if g == 64:
            continue
        p = lab.place(q, 2 * g)
        parent[q] = p
        if p is not None and p not in known:
            known.add(p); todo.append(p)
    allq = sorted(known)
    key = hashlib.sha1(pickle.dumps((BOX, allq, sys.argv[2]))).hexdigest()[:12]
    path = f'build/panozip_{key}.pickle'
    if os.path.exists(path):
        C = pickle.load(open(path, 'rb'))
    else:
        with Pool(5, initializer=setup) as pool:
            C = dict(zip(allq, pool.map(codes, allq, chunksize=16)))
        pickle.dump(C, open(path, 'wb'))
    print(f'{len(region)} places every 8 units in the region ({len(allq)} with their parents outside it); the whole level has 62249')
    # how a cell code looks, to tell what a lossy choice costs in pixels
    allcodes = sorted({int(v) for a in C.values() for v in a.ravel()})
    dec = {}
    for row in [c for q in allq[:1] for c in []]:
        pass
    look = {}

    def pattern(q):
        """codes -> the cells' pixels, via the cells themselves"""
        img, _ = lab.stored(q)
        cl = cells.classify(img.tolist()); lab.cache.clear()
        sh = np.array(cells.shown(cl, J), dtype=np.uint8)
        for cy in range(16):
            for cx in range(80):
                look.setdefault(int(C[q][cy, cx]), sh[cy * 8:cy * 8 + 8, cx * 8:cx * 8 + 8].copy())
    for q in allq[::7]:
        pattern(q)
    missing = [c for c in allcodes if c not in look]
    for q in allq:
        if not missing:
            break
        if any(int(v) in missing for v in C[q].ravel()):
            pattern(q); missing = [c for c in allcodes if c not in look]
    L = np.zeros((65536, 64), dtype=np.uint8)
    for c, p in look.items():
        L[c] = p.ravel()

    def pixdiff(a, b):
        return (L[a.ravel()] != L[b.ravel()]).sum(axis=1).reshape(a.shape)

    print(f'{len(allcodes)} different cells in all\n')
    by = collections.defaultdict(list)
    for q in region:
        by[level_of(q)].append(q)
    counts = {64: 908, 32: 3817 - 908, 16: 15871 - 3817, 8: 62249 - 15871}          # the whole level's places by level
    print(f'{"":34}{"bytes a place, by its level":^40}{"whole level":>14}')
    print(f'{"":34}{"64":>10}{"32":>10}{"16":>10}{"8":>10}{"MB":>14}')

    def report(name, size):
        per = {g: np.mean([size[q] for q in by[g]]) if by[g] else 0 for g in (64, 32, 16, 8)}
        tot = sum(per[g] * counts[g] for g in per) / 1e6
        print(f'{name:34}' + ''.join(f'{per[g]:10.0f}' for g in (64, 32, 16, 8)) + f'{tot:14.1f}')
    own = {q: rle(C[q]) for q in region}
    report('each on its own, runs', own)
    report('each on its own, runs + zlib', {q: len(zlib.compress(C[q].tobytes(), 9)) for q in region})
    for T in (0, 4, 8, 12):
        R = {}; plain = {}; z = {}; err = []; changed = []
        for g in (64, 32, 16, 8):
            for q in allq:
                if level_of(q) != g:
                    continue
                p = parent.get(q)
                if g == 64 or p is None or p not in R:
                    R[q] = C[q]; plain[q] = own.get(q, 0) or rle(C[q]); z[q] = len(zlib.compress(C[q].tobytes(), 9))
                    continue
                base = R[p]
                keep = pixdiff(base, C[q]) <= T
                R[q] = np.where(keep, base, C[q])
                d = changes(R[q], base)
                plain[q] = len(d) + 1; z[q] = len(zlib.compress(d, 9)) if d else 1
                if q in own:
                    err.append(float(pixdiff(R[q], C[q]).mean()) / 64 * 100); changed.append(float((R[q] != base).mean()) * 100)
        tag = 'exact' if T == 0 else f'lossy, up to {T} of 64 pixels a cell'
        report(f'hierarchy, {tag}', plain)
        report(f'  ... + zlib', z)
        print(f'{"":34}cells changed from the parent: {np.mean(changed):.1f}%;  pixels wrong: {np.mean(err):.2f}%')
