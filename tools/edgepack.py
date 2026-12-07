"""Panoramas as edges, packed in bytes a Game Boy can unpack quickly (no bit codes), each place on its own.
A place is 80 columns (one at each cell boundary round the turn): the surfaces down it and the rows where they
change.  In blocks of 16 columns (so a view's 20 can be reached without unpacking the whole turn):
  the block's first column, and any whose surfaces are not its left neighbour's:
      $80 | split << 4 | rows, then the surfaces (rows + 1 bytes), then pq() of it and its left neighbour,
      then the rows
      (split: how many of the four 2-pixel columns to its left are as the left neighbour: edgeview.py)
  a column with its left neighbour's surfaces:
      its rows less the neighbour's, two to a byte as nibbles -7..7 (count first: $00 | rows);
      a nibble of 8: the row itself follows as a byte
python3 tools/edgepack.py WAD LEVEL [grid ...]     the level's size at each spacing"""
import sys, struct
import numpy as np
sys.path.insert(0, 'tools')
from wad import Wad
from level import compile_level
import panolab
from panoedge import columns
import edgeview

BLOCK = 16


def pq(sl, sr):
    """the surfaces two neighbouring columns share: from the top << 4 | from the bottom (of those left).  What the
    ROM's column code would work out first: stored with the right-hand column instead"""
    n = min(len(sl), len(sr)); p = 0
    while p < n and sl[p] == sr[p]:
        p += 1
    if len(sl) == len(sr) and p == n:
        return p << 4
    q = 0
    while q < n - p and sl[-1 - q] == sr[-1 - q]:
        q += 1
    return p << 4 | q


def pack(cols, splits=None):
    """80 x (surfaces, rows), the splits of the cell columns left of each -> (bytes, the 5 blocks' offsets)"""
    out = bytearray(); starts = []
    for c, (seq, rows) in enumerate(cols):
        if c % BLOCK == 0:
            starts.append(len(out))
        if c % BLOCK and cols[c - 1][0] == seq:
            out.append(len(rows))
            nib = []; extra = bytearray()
            for a, b in zip(rows, cols[c - 1][1]):
                d = a - b
                if -7 <= d <= 7:
                    nib.append(d & 15)
                else:
                    nib.append(8); extra.append(a)
            if len(nib) & 1:
                nib.append(0)
            out += bytes(nib[i] << 4 | nib[i + 1] for i in range(0, len(nib), 2)) + extra
        else:
            out.append(0x80 | (splits[c] if splits else 0) << 4 | len(rows))
            out += bytes(seq) + bytes([pq(cols[c - 1][0], seq)]) + bytes(rows)
    return bytes(out), starts


def block_starts(data):
    """where each block of 16 columns begins in a place's bytes, and where the last ends"""
    o = 0; out = []
    for c in range(80):
        if c % BLOCK == 0:
            out.append(o)
        h = data[o]; o += 1
        if h & 0x80:
            o += 2 * (h & 15) + 2
        else:
            nb = data[o:o + (h + 1) // 2]; o += (h + 1) // 2
            o += sum(1 for v in [v for b in nb for v in (b >> 4, b & 15)][:h] if v == 8)
    assert o == len(data)
    return out + [o]


def pack_child(cols, need, A, B, tol=1):
    """A place between key places, from theirs.  cols: its 80 columns; need[c]: the split column c must have
    (None: any, its surfaces being its left neighbour's); A, B: (columns, splits) of its key places as unpacked
    (B may be None).  In blocks of 16 columns:
        m << 5 | n - 1     n columns as a key place has them, split and all: m = 0: A's, 1: B's, 2: the mean of
                           the two (rows (a + b) >> 1, the rest A's).  Rows within tol of the true count as them
        $60 | moved << 4 | split << 3 | m      one column from: m = 0..2 as above; 3, 4: A's column to the left,
                           to the right; 5, 6: B's; 7: this place's own column to the left.  split: a byte
                           follows, its split, and another, its pq(); moved: its rows follow as nibbles and literals, as in pack()
        $80 | ...          one column of its own, as in pack()
    (3..7 never reach out of the block.)  -> (bytes, the columns and splits the ROM gets from them)"""
    out = bytearray(); dc = []; ds = []; run = None

    def pred(m, c):
        blk = c // BLOCK
        if m == 7:
            return (dc[c - 1], ds[c - 1], None) if c % BLOCK else None
        if m == 2:
            if B is None:
                return None
            (sa, ra), (sb, rb) = A[0][c], B[0][c]
            return ((sa, tuple((x + y) >> 1 for x, y in zip(ra, rb))), A[1][c], pq(A[0][c - 1][0], sa)) if sa == sb else None
        P = A if m in (0, 3, 4) else B
        if P is None:
            return None
        k = c + {0: 0, 1: 0, 3: -1, 4: 1, 5: -1, 6: 1}[m]
        return (P[0][k], P[1][k], pq(P[0][k - 1][0], P[0][k][0])) if 0 <= k < 80 and k // BLOCK == blk else None
    for c, (seq, rows) in enumerate(cols):
        if c % BLOCK == 0:
            run = None
        best = None                                   # (bytes, m, kind, code, split)
        for m in (2, 0, 1, 7, 3, 4, 5, 6):
            p = pred(m, c)
            if not p or p[0][0] != seq:
                continue
            want = pq(cols[c - 1][0], seq)
            fix = need[c] is not None and (p[1] != need[c] or p[2] != want)
            sp = need[c] if fix else p[1]
            if all(abs(a - b) <= tol for a, b in zip(rows, p[0][1])):
                if m < 3 and not fix:
                    k = (0 if run and run[0] == m else 1, m, 'run', None, sp, p[0][1])
                else:
                    k = (2 + 2 * fix, m, 'one', bytes([0x60 | fix << 3 | m]) + (bytes([sp, want]) if fix else b''), sp, p[0][1])
            else:
                nib = []; extra = bytearray()
                for a, b in zip(rows, p[0][1]):
                    d = a - b
                    if -7 <= d <= 7:
                        nib.append(d & 15)
                    else:
                        nib.append(8); extra.append(a)
                if len(nib) & 1:
                    nib.append(0)
                e = bytes([0x70 | fix << 3 | m]) + (bytes([sp, want]) if fix else b'') + bytes(nib[i] << 4 | nib[i + 1] for i in range(0, len(nib), 2)) + extra
                k = (len(e), m, 'one', e, sp, rows)
            if best is None or k[0] < best[0]:
                best = k
        if best is None or best[0] >= 3 + 2 * len(rows):
            sp = need[c] or 0
            out += bytes([0x80 | sp << 4 | len(rows)]) + bytes(seq) + bytes([pq(cols[c - 1][0], seq)]) + bytes(rows)
            dc.append((seq, tuple(rows))); ds.append(sp); run = None
            continue
        _, m, kind, code, sp, r = best
        if kind == 'run':
            if run and run[0] == m:
                out[run[1]] += 1
            else:
                run = (m, len(out)); out.append(m << 5)
        else:
            out += code; run = None
        dc.append((seq, tuple(r))); ds.append(sp)
    return bytes(out), dc, ds


def child_starts(data, dc):
    """where each block of 16 columns begins in pack_child's bytes (dc: the columns they give), and the end"""
    o = 0; c = 0; out = []
    while c < 80:
        if c % BLOCK == 0 and len(out) * BLOCK == c:
            out.append(o)
        h = data[o]; o += 1
        if h & 0x80:
            o += 2 * (h & 15) + 2; c += 1
        elif h >> 5 == 3:
            o += 2 * (h >> 3 & 1)
            if h & 0x10:
                n = len(dc[c][1])
                nb = data[o:o + (n + 1) // 2]; o += (n + 1) // 2
                o += sum(1 for v in [v for b in nb for v in (b >> 4, b & 15)][:n] if v == 8)
            c += 1
        else:
            c += (h & 31) + 1
    assert o == len(data) and len(out) == 5
    return out + [o]


def unpack(data):
    cols = []; o = 0; splits = []
    for c in range(80):
        h = data[o]; o += 1
        if h & 0x80:
            n = h & 15; splits.append(h >> 4 & 7)
            seq = tuple(data[o:o + n + 1]); o += n + 2
            rows = tuple(data[o:o + n]); o += n
        else:
            n = h; splits.append(0)
            seq, prev = cols[-1]
            nb = data[o:o + (n + 1) // 2]; o += (n + 1) // 2
            nib = [v for b in nb for v in (b >> 4, b & 15)][:n]
            rows = []
            for i, v in enumerate(nib):
                if v == 8:
                    rows.append(data[o]); o += 1
                else:
                    rows.append(prev[i] + (v - 16 if v > 8 else v))
            rows = tuple(rows)
        cols.append((seq, rows))
    return cols, splits


if __name__ == '__main__':
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    lab = panolab.Lab(lv)
    for G in [int(a) for a in sys.argv[3:]] or [16, 20, 24]:
        tot = 0; n = 0; mx = 0; same = 0
        for q in sorted(lab.grid(G)):
            img = lab.stored(q)[0]; lab.cache.clear()
            cols = columns(img)
            splits = [edgeview.split_of(img, (c - 1) % 80, cols[c - 1], cols[c]) for c in range(80)]
            d, starts = pack(cols, splits)
            assert unpack(d) == (cols, [s if (c % BLOCK == 0 or cols[c - 1][0] != cols[c][0]) else 0 for c, s in enumerate(splits)])
            tot += len(d) + 2 * 4; n += 1; mx = max(mx, len(d))          # (4 block offsets a place besides)
            same += sum(1 for c in range(80) if c % BLOCK and cols[c - 1][0] == cols[c][0])
        print(f'a place every {G} units: {n} places, {tot / n:.0f} bytes each ({mx} at most), {tot / 1e6:.2f} MB; '
              f'{100 * same / (80 * n):.0f}% of columns have their left neighbour\'s surfaces')
