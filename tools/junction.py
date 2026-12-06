"""A level's junction tiles.  A cell where several outlines meet is not drawn: it shows one of up to 146 tiles,
looked up by what is cheap to know about it:
  the fills at its four corners, where neighbouring columns are different surfaces along its top row and along
  its bottom row, and which of its four columns have a boundary in them.
The tiles and the table are learnt from views all over the level: the cells with one key vote for their most
typical look; the 146 looks that matter most become tiles; every key gets the tile nearest its look (a key
never seen: nearest a look made up from the key)."""
import os, random, hashlib, pickle, collections
import numpy as np
import cells

VIEWS = 500
NTILES = 146
NKEYS = 81 << 10


def key_of(px):
    """px[col][row] surface bytes of the cell's 4 columns -> the table index (17 bits)"""
    t = [c[0] for c in px]; b = [c[7] for c in px]
    corners = (((t[0] & 3) * 3 + (t[3] & 3)) * 3 + (b[0] & 3)) * 3 + (b[3] & 3)
    vt = sum(1 << j for j in range(3) if t[j] != t[j + 1])
    vb = sum(1 << j for j in range(3) if b[j] != b[j + 1])
    mx = sum(1 << j for j in range(4) if len(set(px[j])) > 1)
    return corners << 10 | vt << 7 | vb << 4 | mx


def made_up(key):
    """a plausible look for a key nothing was learnt for"""
    corners, vt, vb, mx = key >> 10, key >> 7 & 7, key >> 4 & 7, key & 15
    tl, tr, bl, br = corners // 27, corners // 9 % 3, corners // 3 % 3, corners % 3
    pat = [[0] * 8 for _ in range(8)]
    for j in range(4):
        top = tl if not any(vt >> i & 1 for i in range(j)) else tr
        bot = bl if not any(vb >> i & 1 for i in range(j)) else br
        split = (mx >> j & 1) or top != bot
        for r in range(8):
            f = top if (r < 4 or not split) else bot
            for x in (2 * j, 2 * j + 1):
                pat[r][x] = f
        if mx >> j & 1:
            pat[3][2 * j] = pat[3][2 * j + 1] = 3
    for j in range(3):
        for r in range(8):
            if (vt if r < 4 else vb) >> j & 1:
                pat[r][2 * j + 1] = 3
    return pat


def exact(img, cy, cx):
    """the cell as it would be drawn exactly: fills, and black where the next pixel right or down is another surface"""
    out = []
    for r in range(8):
        y = cy * 8 + r
        row = []
        for x in range(cx * 8, cx * 8 + 8):
            v = img[y][x >> 1]
            edge = ((x & 1) and x + 1 < 160 and img[y][(x + 1) >> 1] != v) or (y + 1 < 128 and img[y + 1][x >> 1] != v)
            row.append(3 if edge else v & 3)
        out.append(row)
    return out


def learn(lv, R, P, cache_dir='build'):
    """-> (tiles: NTILES looks, 8 rows of 8 of 0..3; table: NKEYS bytes, key -> tile)"""
    h = hashlib.sha1(pickle.dumps((lv.vertexes, lv.nodes, [(s['v1'], s['v2'], s['mcol'], s['ucol'], s['lcol']) for s in lv.segs],
                                   [(s['floor'], s['ceil'], s['fcol'], s['ccol']) for s in lv.sectors], VIEWS, NTILES, 2))).hexdigest()[:16]
    path = os.path.join(cache_dir, f'junction_{h}.pickle')
    if os.path.exists(path):
        return pickle.load(open(path, 'rb'))
    rnd = random.Random(7)
    seen = collections.defaultdict(list)
    n = 0
    while n < VIEWS:
        cnt, first = lv.ssectors[rnd.randrange(len(lv.ssectors))]
        vs = [lv.vertexes[lv.segs[i]['v1']] for i in range(first, first + cnt)]
        x = sum(v[0] for v in vs) // len(vs); y = sum(v[1] for v in vs) // len(vs)
        ss = R.subsector_at(x, y)
        sec = lv.sectors[lv.segs[lv.ssectors[ss][1]]['front']]
        if sec['ceil'] - sec['floor'] < 56:
            continue
        n += 1
        R.render(x, y, rnd.randrange(65536), pvs=P[ss])
        img = R.image()
        cl = cells.classify(img)
        for cy in range(16):
            for cx in range(20):
                if cl[cy][cx][0] == 'J':
                    seen[cl[cy][cx][1]].append(np.array(exact(img, cy, cx), dtype=np.uint8).ravel())
    # each key's most typical look
    looks = []; weight = []; keys = []
    for k, pats in seen.items():
        a = np.array(pats if len(pats) <= 64 else random.Random(k).sample(pats, 64))
        d = (a[:, None, :] != a[None, :, :]).sum(axis=2).sum(axis=1)
        looks.append(a[d.argmin()]); weight.append(len(pats)); keys.append(k)
    looks = np.array(looks); weight = np.array(weight, dtype=float)
    # the tiles: the look that would be worst served by those chosen so far, weighted by how often it is wanted
    chosen = [int(weight.argmax())]
    near = (looks != looks[chosen[0]]).sum(axis=1).astype(float)
    while len(chosen) < min(NTILES, len(looks)):
        i = int((near * weight).argmax())
        if near[i] == 0:
            break
        chosen.append(i)
        near = np.minimum(near, (looks != looks[i]).sum(axis=1))
    tiles = looks[chosen]
    table = np.zeros(NKEYS, dtype=np.uint8)
    protos = np.array([np.array(made_up(k), dtype=np.uint8).ravel() for k in range(NKEYS)])
    for k, look in zip(keys, looks):
        protos[k] = look
    for o in range(0, NKEYS, 4096):
        table[o:o + 4096] = (protos[o:o + 4096, None, :] != tiles[None, :, :]).sum(axis=2).argmin(axis=1)
    err = sum(int((np.array(p) != tiles[table[k]]).sum()) for k, pats in seen.items() for p in pats) / max(1, sum(weight))
    print(f'junctions: {int(sum(weight))} cells of {len(seen)} kinds seen; {len(tiles)} tiles; {err:.1f} of 64 pixels differ from exact, on average')
    out = ([[[int(v) for v in t[r * 8:r * 8 + 8]] for r in range(8)] for t in tiles], bytes(table))
    pickle.dump(out, open(path, 'wb'))
    return out
