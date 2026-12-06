"""The hybrid renderer, in the integer arithmetic the Game Boy is to use: the reference for the ROM.

The picture is a strip of the cylinder round the player (640 pixels a turn, 8-pixel cells, 80 a turn).
  far   a panorama of all that is further than about R from a stored place, made at build time, as cells
  near  the walls within R, front to back, written as cells straight from their edges:
        a wall's distance along a ray at angle t from its normal is d / cos(t), so the row of a height h at a
        cell boundary is  64 - (h - viewz) * K * cos(t) / d  =  64 -+ EXP[LOG[|h - viewz|] + LOG[K] - LOG[d] + LCOS[t]]
        three table lookups and no multiply; between two boundaries an edge is straight: the two rows pick the tile.
A cell is OPEN (the far panorama shows), CLOSED, or waiting for what is behind it (an edge with a portal's opening
on one side; an upright boundary whose other side has not come yet)."""
import math
import numpy as np
import atlas, cells

K = 160 / (math.pi / 2)
TURN = 1280                      # angle units a turn: half pixels
LK = round(256 * math.log2(K * 16 * 4))          # rows in 1/16, distances in 1/4
ATILES, ALOOK = atlas.build()


def ilog(v):
    """256 * log2(v), v >= 1 (a table up to 1023; beyond, halved until it fits)"""
    s = 0
    while v >= 1024:
        v >>= 1; s += 256
    return s + ILOG[v]


ILOG = [0] + [round(256 * math.log2(v)) for v in range(1, 1024)]
LCOS = [round(256 * math.log2(c)) if (c := math.cos(2 * math.pi * i / TURN)) > 1e-3 else -32768 for i in range(TURN)]
EXP = [min(32767, round(2 ** (i / 256))) for i in range(15 * 256)]
ATAN = [round(math.atan(2 ** (-i / 256)) * TURN / (2 * math.pi)) for i in range(2560)]


def angle(dx, dy):
    """of (dx, dy) from the player, in the picture's units: 0 east, clockwise"""
    ax, ay = abs(dx), abs(dy)
    if ax == 0 and ay == 0:
        return 0
    lo, hi = min(ax, ay), max(ax, ay)
    a = 0 if lo == 0 else ATAN[min(ilog(hi) - ilog(lo), 2559)]
    if ay > ax:
        a = TURN // 4 - a
    if dx < 0:
        a = TURN // 2 - a
    return (a if dy < 0 else -a) % TURN          # y up on the map; the picture turns clockwise


def edge_table():
    """rows (-8..16) of an edge at a cell's left and right boundaries -> (tile, xflip, yflip, a_is_1), or 'A' / 'B':
    the cell is all above / all below it"""
    out = {}
    for hl in range(-8, 17):
        for hr in range(-8, 17):
            hs = tuple(min(8, max(0, math.floor(hl + (hr - hl) * (2 * x + 1) / 16 + 0.5))) for x in range(8))
            out[hl, hr] = 'A' if min(hs) == 8 else 'B' if max(hs) == 0 else ALOOK[hs]
    return out


EDGE = edge_table()
OPEN, CLOSED, PEND, VPART = 0, 1, 2, 3
FLAT = 0x100                     # a zone that is a floor or a ceiling: no upright end to it


class Statics:
    """what the build knows of each seg"""
    def __init__(self, lv):
        self.lv = lv
        V = lv.vertexes
        self.seg = []
        starts = {}
        for s in lv.segs:
            starts.setdefault(s['v1'], []).append(s)
        for s in lv.segs:
            x1, y1 = V[s['v1']]; x2, y2 = V[s['v2']]
            ln = math.hypot(x2 - x1, y2 - y1)
            ux = round(16384 * (x2 - x1) / ln); uy = round(16384 * (y2 - y1) / ln)
            tn = round(-math.atan2(x2 - x1, -(y2 - y1)) * TURN / (2 * math.pi)) % TURN     # towards the wall, from in front
            self.seg.append((ux, uy, tn))


class Hybrid:
    def __init__(self, lv, R=384):
        self.lv = lv; self.R = R
        self.st = Statics(lv)
        self.count = {}

    # ---- the near walls ----
    def order(self, px, py):
        """segs front to back (the BSP's order) that come within R"""
        lv = self.lv; out = []
        stack = [len(lv.nodes) - 1]
        while stack:
            n = stack.pop()
            if n & 0x8000:
                c, f = lv.ssectors[n & 0x7FFF]
                out += range(f, f + c)
                continue
            x, y, dx, dy, r, l = lv.nodes[n]
            sd = 0 if (py - y) * dx < dy * (px - x) else 1
            if dx == 0:
                sd = (dy > 0) if px <= x else (dy < 0)
            elif dy == 0:
                sd = (dx < 0) if py <= y else (dx > 0)
            stack.append(lv.nodes[n][4 + (int(sd) ^ 1)]); stack.append(lv.nodes[n][4 + int(sd)])
        V = lv.vertexes; near = []
        for i in out:
            s = lv.segs[i]
            ax, ay = V[s['v1']]; bx, by = V[s['v2']]
            ex, ey = bx - ax, by - ay
            t = min(1, max(0, ((px - ax) * ex + (py - ay) * ey) / (ex * ex + ey * ey)))
            if math.hypot(ax + t * ex - px, ay + t * ey - py) < self.R:
                near.append(i)
        return near

    def render(self, px, py, c0, W, far, viewz, segs=None):
        """cells c0 .. c0+W of the strip (c0 may be any integer; taken round the turn) as seen from (px, py).
        far: (cells[16][80], fill[16][80]) of the place's panorama.  -> W columns of 16 cells as cells.shown wants"""
        lv = self.lv; V = lv.vertexes
        self.W = W
        self.state = [[OPEN] * 16 for _ in range(W)]
        self.cell = [[None] * 16 for _ in range(W)]
        self.count = dict(segs=0, drawn=0, logs=0, cells=0)
        left = (16 * c0) % TURN                                   # the window's left edge, in angle units
        for i in (self.order(px, py) if segs is None else segs):
            s = lv.segs[i]
            self.count['segs'] += 1
            ux, uy, tn = self.st.seg[i]
            ax, ay = V[s['v1']][0] - px, V[s['v1']][1] - py
            d4 = (ux * ay - uy * ax) >> 12                         # how far in front of the wall, in quarters
            if d4 < 8:
                continue
            ta = angle(ax, ay); tb = angle(V[s['v2']][0] - px, V[s['v2']][1] - py)
            span = (tb - ta) % TURN
            if span == 0 or span >= TURN // 2:
                continue
            ra = (ta - left) % TURN
            if ra >= TURN // 2 + 8 * W:                            # starts left of the window: it may reach in
                ra -= TURN
            rb = ra + span
            ca = max(0, (ra + 2) >> 2); cb = min(4 * W, (rb + 2) >> 2)     # the 2-pixel columns it covers
            if ca >= cb:
                continue
            self.count['drawn'] += 1
            self.wall(s, ca, cb, c0, tn, LK - ilog(d4), viewz)
        # what is still waiting gets the far cell's fill behind it
        fc, ff = far
        out = []
        for k in range(W):
            col = []
            for cy in range(16):
                st = self.state[k][cy]; cx = (c0 + k) % 80
                if st == OPEN:
                    col.append(fc[cy][cx])
                elif st == CLOSED:
                    col.append(self.cell[k][cy])
                else:
                    col.append(self.settle(self.cell[k][cy], ff[cy][cx], 255))
            out.append(col)
        return out

    def wall(self, s, ca, cb, c0, tn, lkd, viewz):
        lv = self.lv
        fs = lv.sectors[s['front']]; bs = lv.sectors[s['back']] if s['back'] >= 0 else None
        fc, ff = fs['ceil'], fs['floor']
        if bs and fs['sky'] and bs['sky']:
            fc = bs['ceil']
        top = fs['ccol'] | FLAT if (fc > viewz or fs['sky']) else None
        bot = fs['fcol'] | FLAT if ff < viewz else None
        if bs is None or bs['ceil'] <= ff or bs['floor'] >= fc or bs['ceil'] <= bs['floor']:
            zones = [top, s['mcol'] if bs is None else s['ucol'], bot]; hs = [fc, ff]
        else:
            zones = [top]; hs = []
            if bs['ceil'] < fc:
                hs += [fc, bs['ceil']]; zones += [s['ucol'], None]
            elif bs['ccol'] != fs['ccol'] and top is not None and fc > viewz:
                hs += [fc]; zones += [None]
            else:
                zones = [None]                                     # the same ceiling goes on: no edge, nothing closed
            if bs['floor'] > ff:
                hs += [bs['floor'], ff]; zones += [s['lcol'], bot]
            elif bs['fcol'] != fs['fcol'] and bot is not None:
                hs += [ff]; zones += [bot]
        if not hs:
            return
        lh = []
        for h in hs:
            dh = h - viewz
            lh.append((0 if dh == 0 else (1 if dh > 0 else -1), ilog(abs(dh)) + lkd if dh else 0))

        def rows(b):
            """the edges' rows at cell boundary b of the window"""
            lc = LCOS[(16 * (c0 + b) - tn) % TURN]
            out = []
            for sg, l in lh:
                self.count['logs'] += 1
                e = l + lc
                off = 0 if (sg == 0 or e < 0) else EXP[min(e, len(EXP) - 1)]
                y = (1024 - sg * off + 8) >> 4
                out.append(min(192, max(-64, y)))
            return out
        k0, k1 = ca >> 2, (cb - 1) >> 2
        yl = rows(k0)
        for k in range(k0, k1 + 1):
            yr = rows(k + 1)
            n0 = max(ca - 4 * k, 0); n1 = min(cb - 4 * k, 4)       # the part of this cell column it covers
            self.column(k, zones, yl, yr, n0, n1)
            yl = yr

    def column(self, k, zones, yl, yr, n0, n1):
        part = None
        if n0 > 0 or n1 < 4:
            if n0 > 0 and n1 < 4:                                  # both its ends in one cell column
                if n1 - n0 < 2:
                    return
            else:
                part = ('L', n1) if n0 == 0 else ('R', n0)
        state = self.state[k]; cell = self.cell[k]
        for cy in range(16):
            if state[cy] == CLOSED:
                continue
            # where each edge is in this cell
            z = 0; cross = []
            for j in range(len(yl)):
                e = EDGE[min(16, max(-8, yl[j] - 8 * cy)), min(16, max(-8, yr[j] - 8 * cy))]
                if e == 'A':
                    break
                if e == 'B':
                    z = j + 1
                else:
                    cross.append((j, e))
            if not cross:
                want = ('F', zones[z])
            else:
                j, e = cross[0]
                want = ('E', e, zones[j], zones[cross[-1][0] + 1])
            if want[0] == 'F' and want[1] is None:
                continue
            if want[0] == 'E' and want[2] is None and want[3] is None:
                continue
            self.count['cells'] += 1
            known = want[1] if want[0] == 'F' else (want[2] if want[2] is not None else want[3])
            if state[cy] in (PEND, VPART):
                if state[cy] == VPART and part and part[0] != cell[cy][1] and want[0] == 'F':
                    side, n, byte = cell[cy][1:]
                    cell[cy] = self.vline(n, byte, known) if side == 'L' else self.vline(n, known, byte)
                else:
                    cell[cy] = self.settle(cell[cy], known & 3, known)
                state[cy] = CLOSED
            elif part and want[0] == 'F' and not known & FLAT:
                cell[cy] = ('V?', part[0], part[1], known); state[cy] = VPART
            elif part and (part[1] < 2 if part[0] == 'L' else part[1] > 2):
                continue                                           # an edge in the lesser part of a cell: left out
            elif want[0] == 'F':
                cell[cy] = ('S', known & 3, 0); state[cy] = CLOSED
            else:
                e, a, b = want[1:]
                if a is not None and b is not None:
                    cell[cy] = self.edge(e, a & 3, b & 3); state[cy] = CLOSED
                else:
                    cell[cy] = ('E?', e, a, b); state[cy] = PEND

    @staticmethod
    def edge(e, fa, fb):
        t, fx, fy, a1 = e
        pair = (fb, fa) if a1 else (fa, fb)                        # (colour 0, colour 1)
        if pair not in cells.PAIRPAL:
            pair = (pair[0], pair[0]) if pair[0] else (pair[1], pair[1])
        return ('E', t, fx, fy) + pair

    @staticmethod
    def vline(n, left, right):
        if left == right:
            return ('S', left & 3, 0)
        return ('V', n, left & 3, right & 3)

    def settle(self, c, fill, byte):
        """a waiting cell, now that what is behind it is known (byte 255: the far panorama, never the same surface)"""
        if c[0] == 'E?':
            e, a, b = c[1:]
            return self.edge(e, fill if a is None else a & 3, fill if b is None else b & 3)
        side, n, own = c[1:]
        other = byte if byte != 255 else (own ^ 0x80) & ~3 | fill
        return self.vline(n, own, other) if side == 'L' else self.vline(n, other, own)


def fill_of(c):
    """the fill a far cell is taken to have, behind a near cell that waits (from what the ROM has of it: its tile)"""
    return c[1] if c[0] == 'S' else c[2] if c[0] == 'V' else c[4] if c[0] == 'E' else 0
