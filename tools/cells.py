"""From a frame's columns to what the Game Boy shows, in four colours: white floors and ceilings, two greys
for walls, black outlines.  Per 8x8 cell one tile: a fill (with a line at its right or bottom if the next
cell is another surface), an atlas edge with its outline, an upright boundary, or a junction tile
(junction.py).  The reference for the ROM's classifier (src/present.asm)."""
import atlas
import junction

TILES, LOOKUP = atlas.build()
LOOKUP4 = atlas.build4(LOOKUP)
# palettes (fixed): colours 0 and 1 are the fills either side of an edge, 2 and 3 black; the last has all four
PAIRPAL = {(0, 1): 0, (1, 0): 1, (0, 2): 2, (2, 0): 3, (1, 1): 4, (2, 2): 5, (0, 0): 6}   # (the two greys: a junction)
FILLPAL = {0: 0, 1: 1, 2: 3}          # a palette whose colour 0 is the fill
PALETTES = [(0, 1, 3, 3), (1, 0, 3, 3), (0, 2, 3, 3), (2, 0, 3, 3), (1, 1, 3, 3), (2, 2, 3, 3), (0, 0, 3, 3), (0, 1, 2, 3)]
BORDERS = [None,
           [[2 if x == 7 else 0 for x in range(8)] for y in range(8)],
           [[2 if y == 7 else 0 for x in range(8)] for y in range(8)],
           [[2 if x == 7 or y == 7 else 0 for x in range(8)] for y in range(8)]]
# an upright boundary after the cell's first n columns, fill a left of it and b right: tile (a * 3 + b) * 3 + n - 1
VLINES = [[[3 if x == 2 * n - 1 else a if x < 2 * n else b for x in range(8)] for y in range(8)]
          for a in range(3) for b in range(3) for n in (1, 2, 3)]


def classify(img):
    """img: 128 rows of 80 surface bytes.  -> cells[cy][cx] =
    ('S', fill, borders) | ('E', tile, fx, fy, fill0, fill1) | ('V', n, left fill, right fill) | ('J', key)"""
    def plain(col, band):
        c = [img[band * 8 + r][col] for r in range(8)]
        return c[0] if len(set(c)) == 1 else None
    out = []
    ncx = len(img[0]) // 4
    for cy in range(16):
        row = []
        for cx in range(ncx):
            px = [[img[cy * 8 + r][cx * 4 + c] for r in range(8)] for c in range(4)]      # px[col][row]
            ids = {v for col in px for v in col}
            if len(ids) == 1:
                b = px[0][0]
                right = cx < ncx - 1 and plain(4 * cx + 4, cy) not in (None, b)
                below = cy < 15 and plain(4 * cx, cy + 1) not in (None, b)
                row.append(('S', b & 3, (1 if right else 0) | (2 if below else 0)))
                continue
            cell = None
            if len(ids) == 2:
                A = next((col[0] for col in px if col[0] != col[7]), px[0][0])
                B = (ids - {A}).pop()
                hs = []
                for col in px:
                    h = 0
                    while h < 8 and col[h] == A:
                        h += 1
                    if A in col[h:]:
                        hs = None; break
                    hs.append(h)
                if hs:
                    for n in (1, 2, 3):                          # upright: its own tiles
                        if hs == [8] * n + [0] * (4 - n):
                            cell = ('V', n, A & 3, B & 3)
                    if cell is None and LOOKUP4[tuple(hs)]:
                        t, fx, fy, a1 = LOOKUP4[tuple(hs)]
                        pair = ((B if a1 else A) & 3, (A if a1 else B) & 3)
                        if pair in PAIRPAL:
                            cell = ('E', t, fx, fy) + pair
            if cell is None:
                cell = ('J', junction.key_of(px))
            row.append(cell)
        out.append(row)
    return out


def shown(cells, junc):
    """-> 128 rows of 160 of 0 white, 1, 2 greys, 3 black.  junc: junction.learn()'s tiles and table"""
    ncx = len(cells[0])
    img = [[0] * (8 * ncx) for _ in range(128)]
    for cy in range(16):
        for cx in range(ncx):
            c = cells[cy][cx]
            if c[0] == 'S':
                pal = PALETTES[7] if not c[2] else PALETTES[FILLPAL[c[1]]]
                pat = [[c[1]] * 8] * 8 if not c[2] else BORDERS[c[2]]
            elif c[0] == 'E':
                pal = PALETTES[PAIRPAL[(c[4], c[5])]]; pat = atlas.pattern(TILES[c[1]], c[2], c[3])
            elif c[0] == 'V':
                pal = PALETTES[7]; pat = VLINES[(c[2] * 3 + c[3]) * 3 + c[1] - 1]
            else:
                pal = PALETTES[7]; pat = junc[0][junc[1][c[1]]]
            for r in range(8):
                for x in range(8):
                    img[cy * 8 + r][cx * 8 + x] = pal[pat[r][x]]
    return img
