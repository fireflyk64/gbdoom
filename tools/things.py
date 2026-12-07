"""Things as hardware sprites: their pictures from the WAD, scaled at build time to a few sizes, in three colours
and see-through (one sprite palette each), cut into 8x16 sprites.
python3 tools/things.py WAD preview.png      what each kind looks like at each size"""
import sys, struct
import numpy as np
from PIL import Image
sys.path.insert(0, 'tools')
from wad import Wad

# thing type -> (sprite lump, what it is)
KINDS = {3004: ('POSSA1', 'zombieman'), 9: ('SPOSA1', 'shotgun guy'), 3001: ('TROOA1', 'imp'), 2035: ('BAR1A0', 'barrel'),
         2014: ('BON1A0', 'health bonus'), 2015: ('BON2A0', 'armor bonus'), 2011: ('STIMA0', 'stimpack'),
         2012: ('MEDIA0', 'medikit'), 2018: ('ARM1A0', 'green armor'), 2019: ('ARM2A0', 'blue armor'),
         2001: ('SHOTA0', 'shotgun'), 2002: ('MGUNA0', 'chaingun'), 2003: ('LAUNA0', 'rocket launcher'),
         2007: ('CLIPA0', 'clip'), 2008: ('SHELA0', 'shells'), 2046: ('BROKA0', 'box of rockets'),
         2048: ('AMMOA0', 'box of bullets'), 2049: ('SBOXA0', 'box of shells'), 2028: ('COLUA0', 'lamp'),
         48: ('ELECA0', 'tech column'), 35: ('CBRAA0', 'candelabra'),
         -1: ('POSSL0', 'dead zombieman'), -2: ('SPOSL0', 'dead shotgun guy'), -3: ('TROOM0', 'dead imp'),
         -11: ('POSSB1', 'zombieman, second step'), -12: ('POSSF1', 'zombieman firing'), -13: ('POSSJ0', 'zombieman falling'),
         -21: ('SPOSB1', 'shotgun guy, second step'), -22: ('SPOSF1', 'shotgun guy firing'), -23: ('SPOSJ0', 'shotgun guy falling'),
         -40: ('BAL1A0', 'fireball'),
         -31: ('TROOB1', 'imp, second step'), -32: ('TROOF1', 'imp attacking'), -33: ('TROOK0', 'imp falling')}
# pictures of one creature share its palette
OF = {-1: 3004, -11: 3004, -12: 3004, -13: 3004, -2: 9, -21: 9, -22: 9, -23: 9, -3: 3001, -31: 3001, -32: 3001, -33: 3001}
# what a kind is to the rules: (class: 0 nothing, 1 picked up, 2 enemy; which of the player's numbers it adds to
# (0 health, 1 armor, 2 bullets, 3 shells), how much, up to what; an enemy's health; the kind it becomes when it
# dies (class 3: after a moment); an enemy's other step; its firing picture.  An enemy's second number: 1: it
# throws a fireball, not a shot)
RULES = {3004: (2, 0, 0, 0, 20, -13, -11, -12), -11: (2, 0, 0, 0, 20, -13, 3004, -12), -12: (2, 0, 0, 0, 20, -13, 3004, -12),
         9: (2, 0, 0, 0, 30, -23, -21, -22), -21: (2, 0, 0, 0, 30, -23, 9, -22), -22: (2, 0, 0, 0, 30, -23, 9, -22),
         3001: (2, 1, 0, 0, 60, -33, -31, -32), -31: (2, 1, 0, 0, 60, -33, 3001, -32), -32: (2, 1, 0, 0, 60, -33, 3001, -32),
         -40: (4,), -13: (3, 0, 0, 0, 0, -1), -23: (3, 0, 0, 0, 0, -2), -33: (3, 0, 0, 0, 0, -3),
         2014: (1, 0, 1, 200), 2015: (1, 1, 1, 200), 2011: (1, 0, 10, 100), 2012: (1, 0, 25, 100),
         2018: (1, 1, 100, 100), 2019: (1, 1, 200, 200), 2007: (1, 2, 10, 200), 2048: (1, 2, 50, 200),
         2008: (1, 3, 4, 50), 2049: (1, 3, 20, 50), 2001: (1, 3, 8, 50), 2002: (1, 2, 20, 200)}
# sizes: screen pixels per map unit.  The view has 102 pixels to a unit of slope, so a size is right at 102 / it units
SCALES = [1 / 8, 1 / 6, 1 / 4, 1 / 3, 1 / 2, 3 / 4, 1]
MAXW = 32                                # no wider than four sprites (ten fit on a line), no taller than four
MAXH = 64
NPAL = 6                                 # sprite palettes the kinds share (then the fireball's, the weapon's)


def patch(wad, name):
    """a picture lump -> (RGBA array, left offset, top offset)"""
    d = wad.lump(name)
    w, h, lo, to = struct.unpack_from('<HHhh', d, 0)
    pal = wad.palette()
    img = np.zeros((h, w, 4), dtype=np.uint8)
    for x in range(w):
        o, = struct.unpack_from('<I', d, 8 + 4 * x)
        while d[o] != 255:
            top, n = d[o], d[o + 1]
            for i in range(n):
                if top + i < h:
                    img[top + i, x, :3] = pal[d[o + 3 + i]]; img[top + i, x, 3] = 255
            o += n + 4
    return img, lo, to


def three(img):
    """the three colours that serve a picture's opaque pixels best"""
    px = img[img[:, :, 3] > 0][:, :3].astype(float)
    cen = px[np.linspace(0, len(px) - 1, 3).astype(int)] if len(px) >= 3 else np.zeros((3, 3))
    order = np.argsort(px.sum(axis=1)); cen = px[order[[len(px) // 6, len(px) // 2, 5 * len(px) // 6]]]
    for _ in range(12):
        near = ((px[:, None, :] - cen[None, :, :]) ** 2).sum(axis=2).argmin(axis=1)
        for k in range(3):
            if (near == k).any():
                cen[k] = px[near == k].mean(axis=0)
    return cen


def sized(img, lo, to, s, cen):
    """the picture at scale s: rows of 0 (see-through), 1..3; and where its feet's middle is in it"""
    h, w = img.shape[:2]
    nw, nh = max(1, round(w * s)), max(1, round(h * s))
    if nw > MAXW or nh > MAXH:
        return None
    pm = img.astype(float); pm[:, :, :3] *= pm[:, :, 3:4] / 255        # no dark fringe from the see-through
    im = np.array(Image.fromarray(pm.astype(np.uint8), 'RGBA').resize((nw, nh), Image.BOX)).astype(float)
    a = im[:, :, 3]
    rgb = im[:, :, :3] / np.maximum(a[:, :, None] / 255, 1e-6)
    idx = ((rgb[:, :, None, :] - cen[None, None, :, :]) ** 2).sum(axis=3).argmin(axis=2) + 1
    idx[a < 128] = 0
    return idx.astype(np.uint8), round(lo * s), round(to * s)


def build(wad):
    """-> {type: (name, colours, [per scale: (indices, x offset, y offset) or None], palette)}"""
    pics = {}
    for t, (lump, name) in KINDS.items():
        try:
            pics[t] = patch(wad, lump)
        except Exception:
            continue
    # eight palettes between them: the kinds whose three colours are most alike share one
    groups = [[t] for t in pics if t not in OF and t != -40]
    cens = [np.sort(three(pics[t][0]), axis=0) for t in pics if t not in OF and t != -40]
    while len(groups) > NPAL:
        best = None
        for i in range(len(groups)):
            for j in range(i):
                d = float(((cens[i] - cens[j]) ** 2).sum())
                if best is None or d < best[0]:
                    best = (d, i, j)
        _, i, j = best
        cens[j] = (cens[i] * len(groups[i]) + cens[j] * len(groups[j])) / (len(groups[i]) + len(groups[j]))
        groups[j] += groups[i]; del groups[i]; del cens[i]
    out = {}
    for p, (g, cen) in enumerate(zip(groups, cens)):
        for t in g + [v for v in pics if OF.get(v) in g]:
            img, lo, to = pics[t]
            out[t] = (KINDS[t][1], cen, [sized(img, lo, to, s, cen) for s in SCALES], p)
    if -40 in pics:                                     # the fireball: its own colours, and twice the size to be seen
        img, lo, to = pics[-40]
        cen = three(img)
        out[-40] = (KINDS[-40][1], cen, [sized(img, lo, to, min(2 * s, 2), cen) for s in SCALES], NPAL)
    return {t: out[t] for t in KINDS if t in out}


def cut(sz):
    """a sized picture -> (sprites wide, sprites tall, x offset, y offset, the 8x16 sprites' 32 bytes each, row by row)"""
    idx, lo, to = sz
    h, w = idx.shape
    W8, H16 = -(-w // 8), -(-h // 16)
    g = np.zeros((H16 * 16, W8 * 8), dtype=np.uint8)
    pad = H16 * 16 - h
    g[pad:, :w] = idx                                   # its feet at the grid's bottom
    data = bytearray()
    for r in range(H16):
        for c in range(W8):
            for y in range(16):
                row = g[r * 16 + y, c * 8:c * 8 + 8]
                data += bytes([sum(0x80 >> x for x in range(8) if row[x] & 1), sum(0x80 >> x for x in range(8) if row[x] & 2)])
    return W8, H16, max(0, min(255, lo)), max(0, min(255, to + pad)), bytes(data)


def placed(wad, lv):
    """where the level's things of the kinds we have are: [(x, y, thing type)], as the ROM numbers them"""
    return [(x, y, t) for x, y, ang, t, fl in wad.level(lv.name).things
            if t in KINDS and fl & 2 and wad.lump(KINDS[t][0]) is not None]          # (as at the middle skill)


def data(wad, lv, lab):
    """the ROM's: things (x, y, kind, floor), which of them each subsector can see, the kinds' frames, palettes"""
    import math
    K = build(wad)
    kinds = list(K)
    raw = wad.level(lv.name).things
    things = [(x, y, kinds.index(t)) for x, y, t in placed(wad, lv) if t in K]
    assert len(things) == len(placed(wad, lv))
    assert len(things) <= 256
    recs = bytearray()
    for x, y, k in things:
        recs += struct.pack('<hhBhx', x, y, k, lv.sectors[lab.P.R.sector_at(x, y)]['floor'])
    # seen from a subsector: from its corners (drawn in a little) and middle, a clear line to the thing
    import pvs as pvsmod
    polys = pvsmod.subsector_polys(lv)
    vw = (len(things) + 7) // 8
    vis = bytearray()
    for ss in range(len(lv.ssectors)):
        poly = polys[ss] or []
        pts = []
        if len(poly) >= 3:
            cx = sum(p[0] for p in poly) / len(poly); cy = sum(p[1] for p in poly) / len(poly)
            pts = [(cx, cy)] + [(p[0] + (cx - p[0]) * 0.1, p[1] + (cy - p[1]) * 0.1) for p in poly]
        row = bytearray(vw)
        for i, (x, y, k) in enumerate(things):
            if any(math.hypot(x - p[0], y - p[1]) < 1200 and lab.sees(p, (x, y)) for p in pts):
                row[i >> 3] |= 1 << (i & 7)
        vis += row
    frames = bytearray(); banks = [bytearray()]
    for t in kinds:
        name, cen, sizes, pal = K[t]
        have = [cut(sz) if sz is not None else None for sz in sizes]
        for i in range(len(have)):                      # a size too big to hold: the biggest there is
            if have[i] is None:
                have[i] = next(h for h in reversed(have[:i]) if h is not None)
        for W8, H16, ox, oy, d in have:
            if len(banks[-1]) + len(d) > 16384:
                banks.append(bytearray())
            frames += struct.pack('<BBBBHBB', W8, H16, ox, oy, 0x4000 + len(banks[-1]), len(banks) - 1, pal)
            banks[-1] += d
    pals = [None] * (NPAL + 1)
    for t in kinds:
        pals[K[t][3]] = K[t][1]
    opal = bytearray()
    for cen in pals:
        opal += struct.pack('<H', 0)
        for c in (cen if cen is not None else np.zeros((3, 3))):
            r, g, b = (int(v) >> 3 for v in c)
            opal += struct.pack('<H', r | g << 5 | b << 10)
    # a size is used out to the distance half way (in ratio) to the next smaller
    kk = 160 / (math.pi / 2)
    edges = [round(256 * math.log2(kk / math.sqrt(SCALES[i] * SCALES[i + 1]))) for i in range(len(SCALES) - 1)]
    far = round(256 * math.log2(kk / SCALES[0] * 1.4))
    thr = b''.join(struct.pack('<H', v) for v in [far] + edges)
    # the sight: a small cross, and a burst for when the pistol fires, in the brightest colour any palette has
    best = max(((float(c.sum()), p, i + 1) for p, cen in enumerate(pals) if cen is not None for i, c in enumerate(cen)))
    cross = ['........'] * 5 + ['...##...', '...##...', '.##..##.', '.##..##.', '...##...', '...##...'] + ['........'] * 5
    burst = ['........'] * 3 + ['#..##..#', '.#.##.#.', '..####..', '.######.', '########', '########', '.######.', '..####..',
                                '.#.##.#.', '#..##..#'] + ['........'] * 3
    xt = bytearray()
    for pic in (burst, cross):
        for row in pic:
            bits = sum(0x80 >> x for x in range(8) if row[x] == '#')
            xt += bytes([bits if best[2] & 1 else 0, bits if best[2] & 2 else 0])
    # doors a player opens (line special 1) and the way out (11): where to stand, which sector, how high it opens
    doors = bytearray()
    for L in lv.linedefs:
        if L['special'] not in (1, 11):
            continue
        (x1, y1), (x2, y2) = lv.vertexes[L['v1']], lv.vertexes[L['v2']]
        if L['special'] == 11:
            doors += struct.pack('<hhHh', (x1 + x2) // 2, (y1 + y2) // 2, 0xFFFF, 0)
            continue
        s = L['back']
        near = [lv.sectors[o]['ceil'] for M in lv.linedefs if M['back'] >= 0 and s in (M['front'], M['back'])
                for o in (M['front'], M['back']) if o != s]
        doors += struct.pack('<hhHh', (x1 + x2) // 2, (y1 + y2) // 2, s, min(near) - 4)
    rules = bytearray()
    for t in kinds:
        r = RULES.get(t, (0,)) + (0,) * 8
        rules += bytes([r[0], r[1], r[2], r[3], r[4]] + [kinds.index(v) if v else 0 for v in r[5:8]])
    # the pistol, at rest and firing: half size, in a 32x32 box at the middle of the view's bottom, 4x2 sprites
    wp = [patch(wad, n)[0] for n in ('PISGA0', 'PISGB0')]
    wcen = three(wp[0])
    weapon = bytearray()
    for img in wp:
        sc = min(0.5, 31.5 / img.shape[1], 31.5 / img.shape[0])
        idx = sized(img, 0, 0, sc, wcen)[0][:32, :32]
        g = np.zeros((32, 32), dtype=np.uint8)
        h, w_ = idx.shape
        g[32 - h:, (32 - w_) // 2:(32 - w_) // 2 + w_] = idx
        weapon += cut((g, 0, 0))[4]
    opal += struct.pack('<H', 0)
    for c in wcen:
        r, g_, b = (int(v) >> 3 for v in c)
        opal += struct.pack('<H', r | g_ << 5 | b << 10)
    return dict(kfire=kinds.index(-40), weapon=bytes(weapon), cross=bytes(xt), xattr=best[1], doors=bytes(doors), rules=bytes(rules), things=bytes(recs), n=len(things), vis=bytes(vis), vw=vw, frames=bytes(frames), tiles=[bytes(b) for b in banks],
                opal=bytes(opal), thr=thr, lku=round(256 * math.log2(kk * 16)))


if __name__ == '__main__':
    K = build(Wad(sys.argv[1]))
    W = 8 + sum(48 for _ in SCALES); H = 8 + 72 * len(K)
    sheet = Image.new('RGB', (W, H), (90, 90, 90))
    used = 0
    for row, (t, (name, cen, sizes, _)) in enumerate(K.items()):
        pal = np.vstack([[90, 90, 90], cen]).astype(np.uint8)
        for i, sz in enumerate(sizes):
            if sz is None:
                continue
            idx = sz[0]
            sheet.paste(Image.fromarray(pal[idx]), (8 + 48 * i, 8 + 72 * row + 64 - idx.shape[0]))
        big = [sz for sz in sizes if sz is not None]
        tiles = sum(-(-sz[0].shape[1] // 8) * -(-sz[0].shape[0] // 16) for sz in big)
        used += tiles
        print(f'{name:16} {len(big)} sizes, {tiles} 8x16 sprites of pictures; largest {big[-1][0].shape[1]}x{big[-1][0].shape[0]}')
    print(f'{used} 8x16 sprites in all ({used * 32} bytes)')
    sheet.resize((W * 3, H * 3), Image.NEAREST).save(sys.argv[2])
