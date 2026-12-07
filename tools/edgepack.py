"""Panoramas as edges, packed in bytes a Game Boy can unpack quickly (no bit codes), each place on its own.
A place is 80 columns (one at each cell boundary round the turn): the surfaces down it and the rows where they
change.  In blocks of 16 columns (so a view's 20 can be reached without unpacking the whole turn):
  the block's first column, and any whose surfaces are not its left neighbour's:
      $80 | split << 4 | rows, then the surfaces (rows + 1 bytes), then the rows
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
            out += bytes(seq) + bytes(rows)
    return bytes(out), starts


def block_starts(data):
    """where each block of 16 columns begins in a place's bytes, and where the last ends"""
    o = 0; out = []
    for c in range(80):
        if c % BLOCK == 0:
            out.append(o)
        h = data[o]; o += 1
        if h & 0x80:
            o += 2 * (h & 15) + 1
        else:
            nb = data[o:o + (h + 1) // 2]; o += (h + 1) // 2
            o += sum(1 for v in [v for b in nb for v in (b >> 4, b & 15)][:h] if v == 8)
    assert o == len(data)
    return out + [o]


def unpack(data):
    cols = []; o = 0; splits = []
    for c in range(80):
        h = data[o]; o += 1
        if h & 0x80:
            n = h & 15; splits.append(h >> 4 & 7)
            seq = tuple(data[o:o + n + 1]); o += n + 1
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
