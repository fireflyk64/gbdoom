"""The filled-edge atlas: every 8x8 half-plane mask, reduced by X/Y flips and colour reversal (332 tiles).

A mask is 64 bits, bit 8*y+x set where the pixel shows colour index 1.
lookup: heights (h0..h7), where column x has its top colour A for h[x] rows and B below
        -> (tile, xflip, yflip, a_is_1): show `tile` flipped so; A is colour index 1 if a_is_1 else 0.
"""
from fractions import Fraction

FULL = (1 << 64) - 1


def _flip(m, fx, fy):
    o = 0
    for y in range(8):
        for x in range(8):
            if m >> (8 * y + x) & 1:
                o |= 1 << (8 * (7 - y if fy else y) + (7 - x if fx else x))
    return o


def build():
    S = sorted({Fraction(n, d) for n in range(-7, 8) for d in range(1, 8)})
    slopes = [S[0] - 1] + [(a + b) / 2 for a, b in zip(S, S[1:])] + [S[-1] + 1]
    grid = [(x, y) for y in range(8) for x in range(8)]
    M = {0, FULL}
    for swap in (0, 1):
        for s in slopes:
            m = 0
            for x, y in sorted(grid, key=lambda p: (p[0] + s * p[1]) if not swap else (p[1] + s * p[0])):
                m |= 1 << (8 * y + x)
                M.add(m); M.add(m ^ FULL)
    canon = {}
    for m in M:
        best = None
        for fx in (0, 1):
            for fy in (0, 1):
                f = _flip(m, fx, fy)
                for inv in (0, 1):
                    c = (f ^ FULL if inv else f, fx, fy, inv)
                    if best is None or c < best:
                        best = c
        canon[m] = best
    tiles = sorted({c[0] for c in canon.values()} - {0}, key=lambda m: (bin(m).count('1'), m))
    index = {m: i for i, m in enumerate(tiles)}
    lookup = {}
    for m, (c, fx, fy, inv) in canon.items():
        if m in (0, FULL):
            continue
        # m = the pixels of colour A; is it "A on top" in every column?
        hs = []
        for x in range(8):
            col = [m >> (8 * y + x) & 1 for y in range(8)]
            h = sum(col)
            if col != [1] * h + [0] * (8 - h):
                break
            hs.append(h)
        else:
            # the tile shows c; flipping it (fx,fy) gives m (inv=0: A is index 1) or its complement
            lookup[tuple(hs)] = (index[c], fx, fy, 0 if inv else 1)
    return tiles, lookup


def build4(lookup):
    """heights of the cell's four 2-pixel columns -> (tile, xflip, yflip, a_is_1): the straight edge whose own
    eight heights, taken in pairs, average nearest to them (within half a row each); None if there is none"""
    import itertools
    cands = sorted(lookup.items())
    out = {}
    for t in itertools.product(range(9), repeat=4):
        best = None
        for hs, val in cands:
            cost = 0; ok = True
            for j in range(4):
                d = abs(hs[2 * j] + hs[2 * j + 1] - 2 * t[j])       # twice the distance of the pair's mean
                if d > 1:
                    ok = False; break
                cost += d
            if not ok:
                continue
            rough = sum(abs((hs[i + 1] - hs[i]) - (hs[i] - hs[i - 1])) for i in range(1, 7))   # the straightest
            key = (cost, rough, hs)
            if best is None or key < best[0]:
                best = (key, val)
        out[t] = best[1] if best else None
    return out


def outline(m):
    """the mask's outline: its 0 pixels that touch a 1 pixel (shown as colour index 2)"""
    o = 0
    for y in range(8):
        for x in range(8):
            if not m >> (8 * y + x) & 1:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    if 0 <= x + dx < 8 and 0 <= y + dy < 8 and m >> (8 * (y + dy) + x + dx) & 1:
                        o |= 1 << (8 * y + x)
    return o


def pattern(m, fx=0, fy=0):
    """the tile as shown: rows of colour indices (0, 1 either side of the edge, 2 its outline)"""
    o = outline(m)
    out = [[2 if o >> (8 * y + x) & 1 else m >> (8 * y + x) & 1 for x in range(8)] for y in range(8)]
    if fx:
        out = [row[::-1] for row in out]
    if fy:
        out = out[::-1]
    return out


def bytes_of(pat):
    """2bpp tile data of rows of colour indices"""
    out = bytearray()
    for row in pat:
        out += bytes([sum(0x80 >> x for x in range(8) if row[x] & 1), sum(0x80 >> x for x in range(8) if row[x] & 2)])
    return bytes(out)


def tile_bytes(m):
    return bytes_of(pattern(m))


if __name__ == '__main__':
    t, lk = build()
    print(len(t), 'tiles', len(lk), 'height signatures')
    l4 = build4(lk)
    print(sum(1 for v in l4.values() if v), 'of', len(l4), 'four-column signatures have a tile')
