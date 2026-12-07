"""Build the ROM's data: python3 tools/mkdata.py WAD LEVEL  -> build/*.bin, build/data.inc"""
import sys, os, math, random, struct
sys.path.insert(0, os.path.dirname(__file__))
from wad import Wad
from level import compile_level
import atlas
import pvs as pvsmod
import cells, junction, script, hydata
from engine import Renderer

OUT = 'build'
FIRST_LEVEL_BANK = 4


def w(name, data):
    open(os.path.join(OUT, name), 'wb').write(bytes(data))


def lookup4_tables(l4):
    """four heights -> tile: the table is indexed 2 * (((h0 * 9 + h1) * 9 + h2) * 9 + h3); two small tables
    give the two halves of that from the heights packed two to a byte"""
    t1 = [0] * 256; t2 = [0] * 256
    for hi in range(9):
        for lo in range(9):
            t1[hi << 4 | lo] = 162 * (9 * hi + lo)
            t2[hi << 4 | lo] = 2 * (9 * hi + lo)
    tab = bytearray()
    import itertools
    for t in itertools.product(range(9), repeat=4):
        v = l4[t]
        tab += bytes([v[0] & 255, ((v[0] >> 8) << 3) | (v[1] << 5) | (v[2] << 6) | v[3]]) if v else b'\xff\xff'
    return bytes(x & 255 for x in t1) + bytes(x >> 8 for x in t1), bytes(t2), bytes(tab)


def font():
    from PIL import Image, ImageDraw, ImageFont
    chars = ' 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ:.-%/'
    f = ImageFont.load_default()
    out = bytearray()
    for ch in chars:
        im = Image.new('L', (8, 8), 0)
        ImageDraw.Draw(im).text((1, -2), ch, 255, font=f)
        for y in range(8):
            row = 0
            for x in range(8):
                if im.getpixel((x, y)) > 100:
                    row |= 0x80 >> x
            out += bytes([row, row])              # colour 3 on colour 0
    return chars, out


def blockmap(lv):
    """the lines near each block of the map: origin x, y, columns, rows, shift, pad; a word per block: its list's
    address; the lists: line numbers, $FFFF.  Blocks of 128 units, or bigger until it all fits a bank"""
    xs = [v[0] for v in lv.vertexes]; ys = [v[1] for v in lv.vertexes]
    ox, oy = min(xs) - 32, min(ys) - 32
    for shift in range(7, 12):
        size = 1 << shift
        cols = (max(xs) + 32 - ox) // size + 1; rows = (max(ys) + 32 - oy) // size + 1
        cells = [[] for _ in range(cols * rows)]
        for i, L in enumerate(lv.linedefs):
            x1, y1 = lv.vertexes[L['v1']]; x2, y2 = lv.vertexes[L['v2']]
            # every block the line's box touches (a few too many for sloped lines: harmless)
            for by in range((min(y1, y2) - oy) // size, (max(y1, y2) - oy) // size + 1):
                for bx in range((min(x1, x2) - ox) // size, (max(x1, x2) - ox) // size + 1):
                    cells[by * cols + bx].append(i)
        out = bytearray(struct.pack('<hhBBBx', ox, oy, cols, rows, shift))
        base = 8 + 2 * len(cells)
        lists = bytearray(); table = bytearray()
        for c in cells:
            table += struct.pack('<H', 0x4000 + base + len(lists))
            lists += b''.join(struct.pack('<H', i) for i in c) + b'\xff\xff'
        out += table + lists
        if len(out) <= 16384 and cols < 256 and rows < 256:
            return bytes(out)
    raise SystemExit('the map is too big for the blockmap')


def level_bins(lv):
    def s16(v):
        return struct.pack('<h', v)
    verts = b''.join(struct.pack('<hh', x, y) for x, y in lv.vertexes)
    segs = bytearray()
    for s in lv.segs:
        x1, y1 = lv.vertexes[s['v1']]; x2, y2 = lv.vertexes[s['v2']]
        dx, dy = x2 - x1, y2 - y1
        fl = (1 if dx == 0 else 0) | (2 if dy == 0 else 0)
        segs += struct.pack('<HHHHBBBBhh', s['v1'], s['v2'], s['front'], s['back'] & 0xFFFF,
                            s['ucol'], s['mcol'], s['lcol'], fl, dx, dy)
    # what each subsector can see: bit masks over nodes, subsectors, segs
    P = pvsmod.compute(lv)
    nb, sb, gb = (len(lv.nodes) + 7) // 8, (len(lv.ssectors) + 7) // 8, (len(lv.segs) + 7) // 8
    rs = nb + sb + gb
    per = 16384 // rs

    def mask(items, nbytes):
        m = bytearray(nbytes)
        for i in items:
            m[i >> 3] |= 1 << (i & 7)
        return bytes(m)
    pvsbins = []
    ssec = b''.join(struct.pack('<HBBHxx', first, cnt, 0, 0) for cnt, first in lv.ssectors)
    nodes = bytearray()
    for (x, y, dx, dy, r, l), (rb, lb) in zip(lv.nodes, lv.node_bbox):
        if dx == 0:
            t = 1 | (4 if dy > 0 else 0)
        elif dy == 0:
            t = 2 | (4 if dx < 0 else 0)
        else:
            t = 0
        nodes += struct.pack('<hhhhHHBxxx', x, y, dx, dy, r, l, t) + struct.pack('<8h', *rb, *lb)
    sect = bytearray()
    for s in lv.sectors:
        sect += struct.pack('<hhBBBx', s['floor'], s['ceil'], s['fcol'], s['ccol'], 1 if s['sky'] else 0)
    lines = bytearray()
    for L in lv.linedefs:
        x1, y1 = lv.vertexes[L['v1']]; x2, y2 = lv.vertexes[L['v2']]
        dx, dy = x2 - x1, y2 - y1
        fl = (1 if (L['back'] < 0 or L['flags'] & 1) else 0) | (2 if dx == 0 else 0) | (4 if dy == 0 else 0)
        lines += struct.pack('<hhhhBHHxxx', x1, y1, dx, dy, fl, L['front'], L['back'] & 0xFFFF)
    return dict(lines=bytes(lines), bmap=blockmap(lv), vert=(verts, 4), seg=(bytes(segs), 16), ssec=(ssec, 8), node=(bytes(nodes), 32), sect=(bytes(sect), 8),
                pvs=pvsbins, pvsoff=(nb, nb + sb))


def main():
    os.makedirs(OUT, exist_ok=True)
    wad = Wad(sys.argv[1]); lv = compile_level(wad, sys.argv[2])
    tiles, lookup = atlas.build()
    w('atlas.bin', b''.join(atlas.tile_bytes(m) for m in tiles))
    # the other tiles, in VRAM after the fills: lines at a cell's right, bottom, both; upright lines; the junctions
    J = junction.learn(lv, Renderer(lv), pvsmod.compute(lv))
    blank = [[0] * 8] * 8
    vl = [[[2 if x == 2 * n - 1 else (0, 1, 3)[a] if x < 2 * n else (0, 1, 3)[b] for x in range(8)] for y in range(8)]
          for a in range(3) for b in range(3) for n in (1, 2, 3)]       # upright lines: fills are indices 0, 1, 3; the line 2
    w('extra.bin', b''.join(atlas.bytes_of(p) for p in cells.BORDERS[1:] + vl + J[0] + [blank] * (junction.NTILES - len(J[0]))))
    t1, t2, tab = lookup4_tables(atlas.build4(lookup))
    w('l4t1.bin', t1); w('l4t2.bin', t2); w('l4.bin', tab)
    w('sin.bin', b''.join(struct.pack('<H', round(256 * math.sin(2 * math.pi * i / 1024))) for i in range(257)))
    w('sq.bin', bytes((n * n // 4) & 255 for n in range(512)) + bytes((n * n // 4) >> 8 for n in range(512)))
    chars, fnt = font()
    w('font.bin', fnt)
    inc = ['; made by tools/mkdata.py', f'DEF N_ATLAS EQU {len(tiles)}']
    cm = ['NEWCHARMAP hud'] + [f'CHARMAP "{c}", {i}' for i, c in enumerate(chars)]
    bins = level_bins(lv)
    span = max(max(abs(v[0]), abs(v[1])) for v in lv.vertexes)
    assert span < 16000, 'the map reaches too far from the origin for the 16-bit arithmetic'
    bank = FIRST_LEVEL_BANK + 1
    hdr = bytearray()
    asm = []
    for key in ('vert', 'seg', 'ssec', 'node', 'sect'):
        data, size = bins[key]
        per = 16384 // size * size
        hdr += bytes([bank])
        for o in range(0, max(len(data), 1), per):
            w(f'lv_{key}{o // per}.bin', data[o:o + per])
            asm.append(f'SECTION "lv_{key}{o // per}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/lv_{key}{o // per}.bin"')
            bank += 1
    hdr += bytes([bank])                          # the visibility rows: a subsector's record says which bank after this one
    for i, data in enumerate(bins['pvs']):
        w(f'lv_pvs{i}.bin', data)
        asm.append(f'SECTION "lv_pvs{i}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/lv_pvs{i}.bin"')
        bank += 1
    hdr += struct.pack('<HHHHH', len(lv.vertexes), len(lv.segs), len(lv.ssectors), len(lv.nodes), len(lv.sectors))
    hdr += struct.pack('<hhH', lv.start[0], lv.start[1], (lv.start[2] * 65536 // 360) & 0xFFFF)
    hdr += struct.pack('<HH', *bins['pvsoff'])
    hdr += bytes([bank])
    for o in range(0, len(bins['lines']), 16384):
        w(f'lv_line{o // 16384}.bin', bins['lines'][o:o + 16384])
        asm.append(f'SECTION "lv_line{o // 16384}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/lv_line{o // 16384}.bin"')
        bank += 1
    hdr += bytes([bank])
    w('lv_bmap.bin', bins['bmap'])
    asm.append(f'SECTION "lv_bmap", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/lv_bmap.bin"')
    bank += 1
    hdr += bytes([bank])                          # the junction table: 81 << 10 bytes
    # (the first renderer's junction table is no longer in the ROM)
    # the draw scripts: a table of (bank, address) per subsector and direction, then the scripts, each whole in a bank
    import panolab, edata
    lab = panolab.Lab(lv)
    ED = edata.Data(lv, lab)
    S = []                                        # (no draw scripts: the view is from stored places)
    hb = dict(tables=hydata.tables())
    table = bytearray(); banks = [bytearray()]
    for scripts in S:
        for sc in scripts:
            body = struct.pack('<H', len(sc)) + sc
            if len(banks[-1]) + len(body) > 16384:
                banks.append(bytearray())
            table += struct.pack('<BHx', len(banks) - 1, 0x4000 + len(banks[-1]))
            banks[-1] += body
    hdr += bytes([bank])
    for o in range(0, len(table), 16384):
        w(f'lv_scrt{o // 16384}.bin', table[o:o + 16384])
        asm.append(f'SECTION "lv_scrt{o // 16384}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/lv_scrt{o // 16384}.bin"')
        bank += 1
    hdr += bytes([bank])
    for i, data in enumerate(banks):
        w(f'lv_scr{i}.bin', data)
        asm.append(f'SECTION "lv_scr{i}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/lv_scr{i}.bin"')
        bank += 1
    # the hybrid renderer's: its tables, the segs' constants, which place a block of the map shows, the places' panoramas
    w('hy_tables.bin', hb['tables'])
    asm.append(f'SECTION "hy_tables", ROMX[$4000], BANK[{bank}]\nIlogTab::\n    INCBIN "build/hy_tables.bin"')
    inc.append(f'DEF HY_BK_TAB EQU {bank}')
    bank += 1
    # the stored places: which a point of the grid shows (1024 bytes a row), where each is, and the places packed
    grid = b''.join(struct.pack('<H', v) for v in ED.grid)
    inc.append(f'DEF E_BK_GRID EQU {bank}')
    for o in range(0, len(grid), 16384):
        w(f'e_grid{o // 16384}.bin', grid[o:o + 16384])
        asm.append(f'SECTION "e_grid{o // 16384}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/e_grid{o // 16384}.bin"')
        bank += 1
    inc += [f'DEF E_GX0 EQU {ED.gx0}', f'DEF E_GY0 EQU {ED.gy0}', f'DEF E_G EQU {edata.G}', f'DEF E_RECIP EQU {edata.RECIP}']
    w('hy_pair.bin', hydata.PAIR)
    # things as sprites
    import things
    T = things.data(wad, lv, lab)
    assert len(T['things']) + len(T['vis']) <= 16384
    w('th_things.bin', T['things'] + T['vis'])
    asm.append(f'SECTION "th_things", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/th_things.bin"')
    inc += [f'DEF TH_BK EQU {bank}', f'DEF TH_N EQU {T["n"]}', f'DEF TH_VIS EQU {0x4000 + len(T["things"])}', f'DEF TH_VISW EQU {T["vw"]}',
            f'DEF TH_LKU EQU {T["lku"]}']
    bank += 1
    w('th_frames.bin', T['frames']); w('th_weapon.bin', T['weapon'])
    asm.append(f'SECTION "th_frames", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/th_frames.bin"\nWeaponTiles::\n    INCBIN "build/th_weapon.bin"')
    inc.append(f'DEF TH_BK_FR EQU {bank}')
    bank += 1
    inc.append(f'DEF TH_BK_TILES EQU {bank}')
    for i, d in enumerate(T['tiles']):
        w(f'th_tiles{i}.bin', d)
        asm.append(f'SECTION "th_tiles{i}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/th_tiles{i}.bin"')
        bank += 1
    w('th_opal.bin', T['opal']); w('th_thr.bin', T['thr']); w('th_kinds.bin', T['rules'])
    w('th_cross.bin', T['cross']); w('th_doors.bin', T['doors'])
    inc += [f'DEF TH_XATTR EQU {T["xattr"]}', f'DEF N_DOORS EQU {len(T["doors"]) // 8}', f'DEF TH_KFIRE EQU {T["kfire"]}']
    ff = bytearray([0xFF]) * 256
    for f in range(3):
        ff[hydata.SOLID_TILE + f] = f
    for a in range(3):
        for i in range(9):
            ff[hydata.VLINE_TILE + a * 9 + i] = a
    w('hy_ffill.bin', ff)
    import hybrid
    inc.append(f'DEF HY_LK EQU {hybrid.LK}')
    inc.append(f'DEF HY_HEAD0 EQU {(-lv.start[2] * 640 // 360) % 640}')
    assert len(lv.vertexes) <= 1024, 'more vertexes than the angle cache holds'
    # colours: the blocks' palettes and tables (tools/edata.py): a table of where each block's 624 bytes are
    # (4 bytes a block, 64 blocks a row: bank less the first, address; address 0: no such block), then the records
    CT = ED.colour_tables()
    print(f'colours: {len(CT)} set(s) of palettes; {ED.exact:.1f}% of cells get their own colours')
    nrow = 1
    tab = bytearray(nrow * 256); cb = [bytearray()]
    for (bi, bj), rec in sorted(CT.items()):
        assert len(rec) == 624
        if len(cb[-1]) + 624 > 16384:
            cb.append(bytearray())
        struct.pack_into('<BH', tab, bj * 256 + bi * 4, len(cb) - 1, 0x4000 + len(cb[-1]))
        cb[-1] += rec
    assert len(tab) <= 16384
    w('e_blk.bin', tab)
    asm.append(f'SECTION "e_blk", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/e_blk.bin"')
    inc.append(f'DEF E_BK_BLK EQU {bank}')
    bank += 1
    inc.append(f'DEF E_BK_BLKD EQU {bank}')
    for i, data in enumerate(cb):
        w(f'e_blkd{i}.bin', data)
        asm.append(f'SECTION "e_blkd{i}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/e_blkd{i}.bin"')
        bank += 1
    # the places, last in the ROM (only their banks may be past 255).  Each has 8 bytes: bank low, bank high |
    # a bit for each door it sees (bits 1..7), address; then the bank (low, high) and address of its patches for
    # those doors when open (address 0: none)
    fb = [bytearray()]

    def put(data):
        if len(fb[-1]) + len(data) > 16384:
            fb.append(bytearray())
        at = (len(fb) - 1, 0x4000 + len(fb[-1]))
        fb[-1] += data
        return at
    import things as _th
    seen = ED.masks(_th.placed(wad, lv))           # each place's stream begins with which things it sees
    inc.append(f'DEF TH_MASKW EQU {len(seen[0])}')
    TILES = os.environ.get('TILES', '0') == '1'    # the wall-end columns' cells stored ready-made (bigger, faster)
    assert not TILES, 'ready-made cells: not with places made from key places'
    tcols = ED.tile_columns() if TILES else None
    inc.append(f'DEF E_TILES EQU {1 if TILES else 0}')
    if TILES:
        assert edata.BLK == 256, 'ready-made cells need one set of palettes for the level'
        print(f'ready-made cells for wall-end columns: {sum(sum(map(len, t)) for t in tcols) / len(tcols):.0f} bytes a place')
    # a place: which things it sees; where its five blocks of 16 columns are; each block: its columns packed, then
    # (TILES) its wall-end columns' cells.  A block is unpacked when the view first needs it
    import edgepack
    where = []
    # (a place made from key places: its blocks are edgepack.pack_child's)
    for i, d in enumerate(ED.packed):
        if ED.stream[i] is None:
            st = edgepack.block_starts(d)
        else:
            d = ED.stream[i]
            st = edgepack.child_starts(d, edgepack.unpack(ED.packed[i])[0])
        parts = [d[st[k]:st[k + 1]] for k in range(5)]
        n = len(seen[i]) + 10 + sum(map(len, parts))
        base = 0x4000 + (len(fb[-1]) if len(fb[-1]) + n <= 16384 else 0) + len(seen[i]) + 10
        offs = [base + sum(map(len, parts[:k])) for k in range(5)]
        where.append(put(seen[i] + struct.pack('<5H', *offs) + b''.join(parts)))
        assert where[-1][1] + len(seen[i]) + 10 == base
    pat = {i: put(ED.patch_bytes(i)) for i in sorted(ED.patches)}
    nrec = (len(ED.packed) * 8 + 16383) // 16384
    first = bank + nrec
    rec = bytearray()
    # ... or, for a place made from key places: the first of them | $8000, the second ($FFFF: none)
    for i, (bk, ad) in enumerate(where):
        if ED.stream[i] is None:
            pb, pa = pat.get(i, (-first, 0))
            rec += struct.pack('<BBHBBH', (first + bk) & 255, (first + bk) >> 8 | ED.door_bits(i), ad, (first + pb) & 255, (first + pb) >> 8, pa)
        else:
            a, b = ED.parents[i]
            rec += struct.pack('<BBHHH', (first + bk) & 255, (first + bk) >> 8 | ED.door_bits(i), ad, a | 0x8000, 0xFFFF if b is None else b)
    nch = sum(x is not None for x in ED.stream)
    print(f'{len(ED.packed) - nch} key places, {sum(len(ED.packed[i]) for i in range(len(ED.packed)) if ED.stream[i] is None) / 1e6:.2f} MB; '
          f'{nch} made from them, {sum(len(x) for x in ED.stream if x is not None) / 1e6:.2f} MB')
    inc.append(f'DEF E_BK_REC EQU {bank}')
    for o in range(0, len(rec), 16384):
        w(f'e_rec{o // 16384}.bin', rec[o:o + 16384])
        asm.append(f'SECTION "e_rec{o // 16384}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/e_rec{o // 16384}.bin"')
        bank += 1
    assert bank == first and bank <= 256
    for i, data in enumerate(fb):
        w(f'e_data{i}.bin', data)
        asm.append(f'SECTION "e_data{i}", ROMX[$4000], BANK[{bank}]\n    INCBIN "build/e_data{i}.bin"')
        bank += 1
    assert bank <= 512, 'more than 512 banks'
    print(f'{len(ED.packed)} places, {len(pat)} of them with doors\' patches ({sum(len(ED.patch_bytes(i)) for i in pat)} bytes); {len(fb)} banks of them')
    ids = bytearray()
    for L in lv.linedefs:
        if L['special'] == 1:
            ids.append([s for s, _ in ED.doors].index(L['back']) + 1)
        elif L['special'] == 11:
            ids.append(0)
    w('th_doorids.bin', ids)
    inc.append(f'DEF N_DOORSEC EQU {len(ED.doors)}')
    cols = bytearray()
    for r, g, b in lv.colors + [(0, 0, 0)] * (64 - len(lv.colors)):
        cols += struct.pack('<H', r | g << 5 | b << 10)
    w('lv_hdr.bin', hdr + cols)
    asm.insert(0, f'SECTION "lv_hdr", ROMX[$4000], BANK[{FIRST_LEVEL_BANK}]\nLevelHeader:\n    INCBIN "build/lv_hdr.bin"')
    inc.append(f'DEF LEVEL_BANK EQU {FIRST_LEVEL_BANK}')
    inc.append(f'DEF N_SECTORS EQU {len(lv.sectors)}')
    open(os.path.join(OUT, 'data.inc'), 'w').write('\n'.join(inc + cm) + '\n')
    open(os.path.join(OUT, 'level.asm'), 'w').write('\n'.join(asm) + '\n')
    print(f'{lv.name}: {len(lv.vertexes)} vertexes, {len(lv.segs)} segs, {len(lv.nodes)} nodes, {len(lv.sectors)} sectors, '
          f'{len(lv.colors)} colours; banks {FIRST_LEVEL_BANK}..{bank - 1}; atlas {len(tiles)} tiles')


if __name__ == '__main__':
    main()
