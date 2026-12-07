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
         48: ('ELECA0', 'tech column'), 35: ('CBRAA0', 'candelabra')}
# sizes: screen pixels per map unit.  The view has 102 pixels to a unit of slope, so a size is right at 102 / it units
SCALES = [1 / 8, 1 / 6, 1 / 4, 1 / 3, 1 / 2, 3 / 4, 1]
MAXW = 40                                # no wider than five sprites: ten fit on a line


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
    if nw > MAXW:
        return None
    pm = img.astype(float); pm[:, :, :3] *= pm[:, :, 3:4] / 255        # no dark fringe from the see-through
    im = np.array(Image.fromarray(pm.astype(np.uint8), 'RGBA').resize((nw, nh), Image.BOX)).astype(float)
    a = im[:, :, 3]
    rgb = im[:, :, :3] / np.maximum(a[:, :, None] / 255, 1e-6)
    idx = ((rgb[:, :, None, :] - cen[None, None, :, :]) ** 2).sum(axis=3).argmin(axis=2) + 1
    idx[a < 128] = 0
    return idx.astype(np.uint8), round(lo * s), round(to * s)


def build(wad):
    """-> {type: (name, colours, [per scale: (indices, x offset, y offset) or None])}"""
    out = {}
    for t, (lump, name) in KINDS.items():
        try:
            img, lo, to = patch(wad, lump)
        except Exception:
            continue
        cen = three(img)
        out[t] = (name, cen, [sized(img, lo, to, s, cen) for s in SCALES])
    return out


if __name__ == '__main__':
    K = build(Wad(sys.argv[1]))
    W = 8 + sum(48 for _ in SCALES); H = 8 + 72 * len(K)
    sheet = Image.new('RGB', (W, H), (90, 90, 90))
    used = 0
    for row, (t, (name, cen, sizes)) in enumerate(K.items()):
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
