"""Draw scripts: for each subsector and each of 8 view directions, the walls (segs) the renderer must consider,
in the BSP's front-to-back order, worked out at build time so the Game Boy does not walk the BSP.

A script is 16-bit words:
    seg                         draw this seg (0..$7FFF)
    $8000 | node, lenA, lenB    then A (lenA bytes) and B: the node's two sides.  The player right of the node's
                                line: A then B; left of it: B then A
Most nodes' lines do not cross the subsector, so their order is fixed and they leave no trace; the few that do
get such a test.  A seg is in a direction's script if it is in the subsector's visibility set and
can come within the view (90 degrees) from some point of the subsector looking some way within that direction's
45 degrees."""
import math, struct
import pvs as pvsmod

MARGIN = math.radians(8)
HALF = math.radians(45 + 22.5)


def build(lv, P, half=HALF, reach=None, ndir=8):
    """-> per subsector, 8 scripts (bytes).  half: half the view's width plus half a direction's;
    reach: leave out the segs further than this from all of the subsector"""
    polys = pvsmod.subsector_polys(lv)
    out = []
    nseg = len(lv.segs)
    A = [lv.vertexes[s['v1']] for s in lv.segs]; B = [lv.vertexes[s['v2']] for s in lv.segs]
    for ss in range(len(lv.ssectors)):
        cnt, first = lv.ssectors[ss]
        poly = polys[ss]
        if not poly or len(poly) < 3:
            poly = [lv.vertexes[lv.segs[i]['v1']] for i in range(first, first + cnt)]
        pts = pvsmod.sample_points(lv, ss, polys[ss], step=48.0) + list(poly)
        segs = P[ss][0]
        if reach is not None:
            def dist(i, p):
                ex, ey = B[i][0] - A[i][0], B[i][1] - A[i][1]
                t = min(1, max(0, ((p[0] - A[i][0]) * ex + (p[1] - A[i][1]) * ey) / (ex * ex + ey * ey)))
                return math.hypot(A[i][0] + t * ex - p[0], A[i][1] + t * ey - p[1])
            segs = {i for i in segs if min(dist(i, p) for p in pts) < reach}
        # which directions can each seg be seen in?
        dirs = {}
        for i in segs:
            m = 0
            for (px, py) in pts:
                a1 = math.atan2(A[i][1] - py, A[i][0] - px); a2 = math.atan2(B[i][1] - py, B[i][0] - px)
                d = (a2 - a1 + math.pi) % (2 * math.pi) - math.pi          # the arc from a1, the short way
                near = min(math.hypot(A[i][0] - px, A[i][1] - py), math.hypot(B[i][0] - px, B[i][1] - py)) < 4
                for o in range(ndir):
                    if m >> o & 1:
                        continue
                    c = o * 2 * math.pi / ndir
                    lo = (a1 - c + math.pi) % (2 * math.pi) - math.pi      # the arc's start relative to the direction
                    lo, hi = (lo, lo + d) if d >= 0 else (lo + d, lo)
                    if near or (lo <= half + MARGIN and hi >= -half - MARGIN) or (lo - 2 * math.pi <= half + MARGIN and hi - 2 * math.pi >= -half - MARGIN) \
                            or (lo + 2 * math.pi <= half + MARGIN and hi + 2 * math.pi >= -half - MARGIN):
                        m |= 1 << o
                if m == (1 << ndir) - 1:
                    break
            dirs[i] = m

        def side_of(n):
            """0 or 1 if the whole subsector is on that side of node n's line, else None"""
            x, y, dx, dy = lv.nodes[n][:4]
            ln = math.hypot(dx, dy)
            f = [((p[1] - y) * dx - dy * (p[0] - x)) / ln for p in poly]
            if max(f) < -0.75:
                return 0
            if min(f) > 0.75:
                return 1
            return None

        scripts = []
        for o in range(ndir):
            def emit(n):
                if n & 0x8000:
                    c, f = lv.ssectors[n & 0x7FFF]
                    if (n & 0x7FFF) not in P[ss][1]:
                        return b''
                    return b''.join(struct.pack('<H', i) for i in range(f, f + c) if i in segs and dirs[i] >> o & 1)
                if n not in P[ss][2]:
                    return b''
                r, l = lv.nodes[n][4], lv.nodes[n][5]
                er, el = emit(r), emit(l)
                if not er or not el:
                    return er + el
                s = side_of(n)
                if s == 0:
                    return er + el
                if s == 1:
                    return el + er
                return struct.pack('<HHH', 0x8000 | n, len(er), len(el)) + er + el
            sc = emit(len(lv.nodes) - 1)
            assert len(sc) < 0x3FFF, 'a draw script is too long'
            scripts.append(sc)
        out.append(scripts)
    return out
