"""Compile a WAD level into the engine's tables (shared by the reference renderer and the ROM builder)."""
import math
from wad import Wad

BANDS = False        # walls as their textures' strips of colour (an experiment: the ROM's tables are for 32 colours)
MAXCOL = 48 if BANDS else 32          # surfaces told apart, per level (0: nothing drawn there)
WHITE, GREY1, GREY2, BLACK = 0, 1, 2, 3   # what is shown: a surface's byte is id * 4 + its fill


def _shade(rgb, light, k=1.0):
    f = (0.30 + 0.95 * (light / 255.0) ** 1.3) * k * 1.55
    return tuple(min(255, int(c * f)) for c in rgb)


def compile_level(wad, name):
    lv = wad.level(name)
    C = type('C', (), {})()
    C.name = name
    C.vertexes = lv.vertexes
    C.nodes = [(n[0], n[1], n[2], n[3], n[12], n[13]) for n in lv.nodes]     # x,y,dx,dy,right,left (bit15: subsector)
    C.node_bbox = [(n[4:8], n[8:12]) for n in lv.nodes]                      # per child: top, bottom, left, right
    C.ssectors = lv.ssectors                                                # (count, first)
    raw = []                                                                # every colour asked for, before quantising

    def col(rgb):
        raw.append(rgb)
        return len(raw) - 1
    C.sectors = []
    for fh, ch, ft, ct, light, special, tag in lv.sectors:
        sky = ct.startswith('F_SKY')
        C.sectors.append(dict(floor=fh, ceil=ch, light=light, sky=sky, special=special, tag=tag,
                              fcol=col(_shade(wad.flat_color(ft), light, 0.9)),
                              ccol=col((96, 150, 235) if sky else _shade(wad.flat_color(ct), light, 0.75))))
    C.segs = []
    for v1, v2, ang, ld, side, off in lv.segs:
        L = lv.linedefs[ld]
        sd = lv.sidedefs[L[5 + side]]
        other = L[5 + (side ^ 1)]
        front = sd[5]
        back = lv.sidedefs[other][5] if (L[2] & 4) and other != 0xFFFF else -1
        x1, y1 = lv.vertexes[v1]; x2, y2 = lv.vertexes[v2]
        a = math.atan2(y2 - y1, x2 - x1)
        k = 0.80 + 0.32 * abs(math.cos(a))                 # walls facing north/south lighter than east/west
        light = lv.sectors[front][4]

        def tex(nm):
            return col(_shade(wad.texture_color(nm) if nm != '-' else (90, 90, 90), light, k))

        def bands(nm):
            # the texture as level strips of colour: (its height, [(first row, row after the last, colour)])
            if nm == '-' or not BANDS:
                return None
            H, bs = wad.texture_bands(nm)
            return (H, [(a, b, col(_shade(c, light, k))) for a, b, c in bs])
        C.segs.append(dict(v1=v1, v2=v2, front=front, back=back, linedef=ld, side=side, yoff=sd[1], flags=L[2],
                           ucol=tex(sd[2]), lcol=tex(sd[3]), mcol=tex(sd[4]),
                           ubands=bands(sd[2]), lbands=bands(sd[3]), mbands=bands(sd[4])))
    C.linedefs = [dict(v1=L[0], v2=L[1], flags=L[2], special=L[3], tag=L[4],
                       front=lv.sidedefs[L[5]][5], back=(lv.sidedefs[L[6]][5] if L[6] != 0xFFFF else -1)) for L in lv.linedefs]
    C.blockmap = lv.blockmap
    st = [t for t in lv.things if t[3] == 1]
    C.start = (st[0][0], st[0][1], st[0][2]) if st else (0, 0, 0)
    # quantise to RGB555, then merge the closest colours until MAXCOL remain
    q = [tuple(c >> 3 for c in rgb) for rgb in raw]
    uniq = {}
    for c in q:
        uniq[c] = uniq.get(c, 0) + 1
    cl = [[c, n, [c]] for c, n in uniq.items()]
    while len(cl) > MAXCOL - 1:
        best = None
        for i in range(len(cl)):
            for j in range(i):
                d = sum((cl[i][0][k] - cl[j][0][k]) ** 2 for k in range(3)) * min(cl[i][1], cl[j][1])
                if best is None or d < best[0]:
                    best = (d, i, j)
        _, i, j = best
        a, b = cl[i], cl[j]
        n = a[1] + b[1]
        cl[j] = [tuple((a[0][k] * a[1] + b[0][k] * b[1]) // n for k in range(3)), n, a[2] + b[2]]
        del cl[i]
    C.colors = [(0, 0, 0)] + [c[0] for c in cl]                              # RGB555 triples
    m = {}
    for i, c in enumerate(cl):
        for o in c[2]:
            m[o] = i + 1
    ix = [m[c] for c in q]
    # floors and ceilings are white, walls one of two greys by the way they face; the colour a surface had
    # only tells it from its neighbours (an outline is drawn between different surfaces)
    for s in C.sectors:
        s['fcol'] = ix[s['fcol']] * 4 + WHITE; s['ccol'] = ix[s['ccol']] * 4 + WHITE
    for s in C.segs:
        x1, y1 = lv.vertexes[s['v1']]; x2, y2 = lv.vertexes[s['v2']]
        fill = GREY1 if abs(math.cos(math.atan2(y2 - y1, x2 - x1))) > 0.7 else GREY2
        for k in ('ucol', 'lcol', 'mcol'):
            s[k] = ix[s[k]] * 4 + fill
        for k in ('ubands', 'lbands', 'mbands'):
            if s[k]:
                s[k] = (s[k][0], [(a, b, ix[c] * 4 + fill) for a, b, c in s[k][1]])
    return C
