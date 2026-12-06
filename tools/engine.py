"""The renderer, in the integer arithmetic the Game Boy code uses: the reference the ROM is checked against.

A frame is: walk the BSP front to back; for each wall piece (seg) step its edges across its
columns, giving each of the 160 columns a list of colour runs from the top and from the bottom.
"""
import math

W, H = 80, 128           # columns (each two pixels wide) and rows
SIN = [round(256 * math.sin(2 * math.pi * i / 1024)) for i in range(1024 + 256)]
SMAX = 0x7FFF        # the scale 80/z is u4.12; no more than 8 (nothing is nearer than 10 units)
DHMAX = 4000
MAXRUN = 13          # runs a column can hold, top and bottom lists together (its record is 32 bytes)
CLOSED = 255         # a column's ctop when nothing more can show in it


def fracdiv(n, d):
    """floor(n * 65536 / d) for 0 <= n < d, else 0xFFFF; a divisor over 16 bits is used without its low 8"""
    if d <= 0 or n >= d:
        return 0xFFFF
    if d >= 65536:
        n >>= 8; d >>= 8
        if n >= d:
            return 0xFFFF
    return (n << 16) // d


def smul(a, b, sh):
    """sign-magnitude multiply, truncating toward zero"""
    p = (abs(a) * abs(b)) >> sh
    return -p if (a < 0) != (b < 0) else p


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


class Vtx:
    __slots__ = ('tx', 'tz', 'inside', 'sx', 's')


class Renderer:
    def __init__(self, lv):
        self.lv = lv
        self.floor = [s['floor'] for s in lv.sectors]      # live heights (doors and lifts move them)
        self.ceil = [s['ceil'] for s in lv.sectors]
        self.stats = {}

    # ---- BSP ----
    def side(self, n, x, y):
        nx, ny, dx, dy = self.lv.nodes[n][:4]
        if dx == 0:
            return (dy > 0) if x <= nx else (dy < 0)
        if dy == 0:
            return (dx < 0) if y <= ny else (dx > 0)
        return 0 if (y - ny) * dx < dy * (x - nx) else 1

    def subsector_at(self, x, y):
        n = len(self.lv.nodes) - 1
        while True:
            n = self.lv.nodes[n][4 + self.side(n, x, y)]
            if n & 0x8000:
                return n & 0x7FFF

    def sector_at(self, x, y):
        cnt, first = self.lv.ssectors[self.subsector_at(x, y)]
        return self.lv.segs[first]['front']

    # ---- a frame ----
    def transform(self, vi):
        v = self.vcache.get(vi)
        if v:
            return v
        v = Vtx()
        vx, vy = self.lv.vertexes[vi]
        dx = s16(vx - self.px); dy = s16(vy - self.py)
        v.tz = dx * self.cos + dy * self.sin
        v.tx = dx * self.sin - dy * self.cos
        v.inside = v.tz > 0 and -v.tz <= v.tx <= v.tz
        if v.inside:
            off = (40 * fracdiv(abs(v.tx), v.tz)) >> 8
            v.sx = 10240 - off if v.tx < 0 else 10240 + off
            v.s = min(fracdiv(1280, v.tz), SMAX)
        self.vcache[vi] = v
        return v

    def render(self, px, py, angle, pvs=None):
        """px,py: map units; angle: 0..65535 (0 east, counter-clockwise).  pvs: (segs, subsectors, nodes) worth
        considering from here (tools/pvs.py), or None for all.  Returns the columns' runs."""
        lv = self.lv
        self.px, self.py = px, py
        a = (angle >> 6) & 1023
        self.sin, self.cos = SIN[a], SIN[a + 256]
        self.viewz = self.floor[self.sector_at(px, py)] + 41
        self.vcache = {}
        self.ctop = [0] * W; self.cbot = [H] * W
        self.top = [[] for _ in range(W)]; self.bot = [[] for _ in range(W)]
        self.open = W
        self.stats = dict(nodes=0, ssectors=0, segs=0, drawn=0, cols=0, edges=0, clips=0)
        stack = [len(lv.nodes) - 1]
        while stack and self.open:
            n = stack.pop()
            if n & 0x8000:
                ss = n & 0x7FFF
                if pvs is not None and ss not in pvs[1]:
                    continue
                self.stats['ssectors'] += 1
                cnt, first = lv.ssectors[ss]
                for i in range(first, first + cnt):
                    if pvs is None or i in pvs[0]:
                        self.seg(i)
                continue
            if pvs is not None and n not in pvs[2]:
                continue
            self.stats['nodes'] += 1
            sd = self.side(n, px, py)
            stack.append(lv.nodes[n][4 + (sd ^ 1)])
            stack.append(lv.nodes[n][4 + sd])
        return self.top, self.bot

    def seg(self, i):
        lv = self.lv
        sg = lv.segs[i]
        self.stats['segs'] += 1
        x1, y1 = lv.vertexes[sg['v1']]; x2, y2 = lv.vertexes[sg['v2']]
        if (self.px - x1) * (y2 - y1) - (self.py - y1) * (x2 - x1) <= 0:
            return                                           # seen from behind
        A = self.transform(sg['v1']); B = self.transform(sg['v2'])
        if A.inside:
            sxa, sa = A.sx, A.s
        else:
            la, lb = A.tx + A.tz, B.tx + B.tz
            if not (la < 0 and lb > 0):
                return
            t = fracdiv((-la) >> 2, (lb - la) >> 2)
            sxa, sa = 0, min(fracdiv(1280, A.tz + smul(t, B.tz - A.tz, 16)), SMAX)
            self.stats['clips'] += 1
        if B.inside:
            sxb, sb = B.sx, B.s
        else:
            ra, rb = A.tz - A.tx, B.tz - B.tx
            if not (rb < 0 and ra > 0):
                return
            t = fracdiv(ra >> 2, (ra - rb) >> 2)
            sxb, sb = W * 256, min(fracdiv(1280, A.tz + smul(t, B.tz - A.tz, 16)), SMAX)
            self.stats['clips'] += 1
        xa, xb = (sxa + 127) >> 8, (sxb + 127) >> 8
        ctop, cbot = self.ctop, self.cbot
        while xa < xb and ctop[xa] >= cbot[xa]:
            xa += 1
        while xa < xb and ctop[xb - 1] >= cbot[xb - 1]:
            xb -= 1
        if xa >= xb:
            return
        self.stats['drawn'] += 1
        w = sxb - sxa
        ds = smul(sb - sa, fracdiv(256, w), 8) if w > 256 else 0
        s0 = (sa << 8) + smul(xa * 256 + 128 - sxa, ds, 8)
        s0 = max(0, min(s0, 0x7FFFFF))

        def edge(h):
            dh = max(-DHMAX, min(DHMAX, h - self.viewz))
            self.stats['edges'] += 1
            return [64 * 256 + 128 - smul(dh, s0, 12), -smul(dh, ds, 12)]

        F = sg['front']; Bk = sg['back']
        fs = lv.sectors[F]
        fc, ff = self.ceil[F], self.floor[F]
        markc = markf = True
        solid = Bk < 0
        up = lo = None
        if not solid:
            bs = lv.sectors[Bk]
            bc, bf = self.ceil[Bk], self.floor[Bk]
            if fs['sky'] and bs['sky']:
                fc = bc                                      # the sky has no upper walls
            markc = bc != fc or bs['ccol'] != fs['ccol']
            markf = bf != ff or bs['fcol'] != fs['fcol']
            if bc <= ff or bf >= fc or bc <= bf:
                markc = markf = True; solid = True           # a closed door
            if bc < fc:
                up = edge(bc)
            if bf > ff:
                lo = edge(bf)
        if ff >= self.viewz:
            markf = False
        if fc <= self.viewz and not fs['sky']:
            markc = False
        et = edge(fc); eb = edge(ff)
        ccol, fcol = fs['ccol'], fs['fcol']
        top, bot = self.top, self.bot

        def row(e):
            r = e[0] >> 8
            e[0] += e[1]
            return 0 if r < 0 else H if r > H else r

        def emit_top(x, y, c):                               # the run from the last one's end down to y
            t = top[x]
            if t and t[-1][1] == c:
                t[-1][0] = y
            elif len(t) + len(bot[x]) < MAXRUN:
                t.append([y, c])
            elif t:
                t[-1][0] = y
            ctop[x] = y

        def emit_bot(x, y, c):                               # the run from y down to the last one's start
            b = bot[x]
            if b and b[-1][1] == c:
                b[-1][0] = y
            elif len(b) + len(top[x]) < MAXRUN:
                b.append([y, c])
            elif b:
                b[-1][0] = y
            cbot[x] = y

        for x in range(xa, xb):
            t = row(et); b = row(eb)
            mh = row(up) if up else 0
            ml = row(lo) if lo else 0
            ct, cb = ctop[x], cbot[x]
            if ct >= cb:
                continue
            self.stats['cols'] += 1
            yl = min(max(t, ct), cb)
            yh = min(max(b, yl), cb)
            if markc and yl > ct:
                emit_top(x, yl, ccol)
            if markf and yh < cb:
                emit_bot(x, yh, fcol)
            if Bk < 0:
                if yh > yl:
                    emit_top(x, yh, sg['mcol'])
                ctop[x] = CLOSED
            else:
                if up:
                    m = min(max(mh, yl), yh)
                    if m > yl:
                        emit_top(x, m, sg['ucol'])
                    ctop[x] = max(m, yl)
                elif markc:
                    ctop[x] = yl
                if lo:
                    m = max(min(ml, yh), ctop[x])
                    if m < yh:
                        emit_bot(x, m, sg['lcol'])
                    cbot[x] = min(m, yh)
                elif markf:
                    cbot[x] = yh
                if solid:
                    ctop[x] = CLOSED
            if ctop[x] >= cbot[x]:
                self.open -= 1

    # ---- the picture ----
    def runs(self, x):
        """column x, top to bottom: [(colour, end row)], covering 0..128; what nothing drew is colour 0"""
        out = []

        def add(c, ye):
            if out and out[-1][0] == c:
                out[-1] = (c, ye)
            else:
                out.append((c, ye))
        for ye, c in self.top[x]:
            add(c, ye)
        end = out[-1][1] if out else 0
        b = self.bot[x]
        start = b[-1][0] if b else H
        if end < start:
            add(0, start)
        for k in range(len(b) - 1, -1, -1):
            add(b[k][1], b[k - 1][0] if k else H)
        return out

    def image(self):
        """H rows of W colour indices"""
        img = [[0] * W for _ in range(H)]
        for x in range(W):
            y = 0
            for c, ye in self.runs(x):
                for r in range(y, ye):
                    img[r][x] = c
                y = ye
        return img
