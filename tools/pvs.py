"""What can be seen from each subsector: per subsector the segs (and so subsectors and BSP nodes) the
renderer need consider.  Sampled: from points just inside the subsector's corners, its edges' middles and
its middle, rays past every vertex of the map, stopped by one-sided walls.  (Doors are taken as open.)"""
import os, ctypes, subprocess, hashlib, pickle

HERE = os.path.dirname(os.path.abspath(__file__))


def _lib():
    so = os.path.join(HERE, '..', 'build', 'pvs.so')
    src = os.path.join(HERE, 'pvs.c')
    if not os.path.exists(so) or os.path.getmtime(so) < os.path.getmtime(src):
        os.makedirs(os.path.dirname(so), exist_ok=True)
        subprocess.check_call(['cc', '-O2', '-shared', '-fPIC', '-o', so, src, '-lm'])
    return ctypes.CDLL(so)


def _clip(poly, px, py, dx, dy, keep_right):
    """the part of a convex polygon on one side of the line through (px,py) along (dx,dy)"""
    def f(p):
        v = dy * (p[0] - px) - dx * (p[1] - py)        # > 0: to the right of the direction
        return v if keep_right else -v
    out = []
    for i in range(len(poly)):
        a, b = poly[i], poly[(i + 1) % len(poly)]
        fa, fb = f(a), f(b)
        if fa >= 0:
            out.append(a)
        if (fa > 0 and fb < 0) or (fa < 0 and fb > 0):
            t = fa / (fa - fb)
            out.append((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])))
    return out


def subsector_polys(lv):
    xs = [v[0] for v in lv.vertexes]; ys = [v[1] for v in lv.vertexes]
    big = [(min(xs) - 64, min(ys) - 64), (max(xs) + 64, min(ys) - 64), (max(xs) + 64, max(ys) + 64), (min(xs) - 64, max(ys) + 64)]
    polys = [None] * len(lv.ssectors)
    stack = [(len(lv.nodes) - 1, big)]
    while stack:
        n, poly = stack.pop()
        if n & 0x8000:
            ss = n & 0x7FFF
            cnt, first = lv.ssectors[ss]
            for i in range(first, first + cnt):            # and inside its own walls
                s = lv.segs[i]
                x1, y1 = lv.vertexes[s['v1']]; x2, y2 = lv.vertexes[s['v2']]
                if len(poly) >= 3:
                    poly = _clip(poly, x1, y1, x2 - x1, y2 - y1, True)
            polys[ss] = poly
            continue
        x, y, dx, dy, r, l = lv.nodes[n]
        stack.append((r, _clip(poly, x, y, dx, dy, True)))
        stack.append((l, _clip(poly, x, y, dx, dy, False)))
    return polys


def sample_points(lv, ss, poly, step=24.0):
    cnt, first = lv.ssectors[ss]
    if not poly or len(poly) < 3:
        vs = [lv.vertexes[lv.segs[i]['v1']] for i in range(first, first + cnt)]
        return [(sum(v[0] for v in vs) / len(vs), sum(v[1] for v in vs) / len(vs))]
    cx = sum(p[0] for p in poly) / len(poly); cy = sum(p[1] for p in poly) / len(poly)
    pts = [(cx, cy)]

    def inward(p, d):
        vx, vy = cx - p[0], cy - p[1]
        n = (vx * vx + vy * vy) ** 0.5
        if n < 1e-6:
            return (cx, cy)
        k = min(1.0, d / n)
        return (p[0] + vx * k, p[1] + vy * k)

    def inside(x, y):
        sides = set()
        for i in range(len(poly)):
            a, b = poly[i], poly[(i + 1) % len(poly)]
            v = (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])
            if v:
                sides.add(v > 0)
        return len(sides) < 2
    for i in range(len(poly)):                              # along its edges
        a, b = poly[i], poly[(i + 1) % len(poly)]
        ln = ((b[0] - a[0]) ** 2 + (b[1] - a[1]) ** 2) ** 0.5
        n = max(1, int(ln / step))
        for k in range(n):
            t = k / n
            pts.append(inward((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])), 1.0))
    xs = [p[0] for p in poly]; ys = [p[1] for p in poly]      # and a grid inside
    y = min(ys) + step / 2
    while y < max(ys):
        x = min(xs) + step / 2
        while x < max(xs):
            if inside(x, y):
                pts.append((x, y))
            x += step
        y += step
    return pts


def compute(lv, cache_dir='build'):
    """-> per subsector (segs set, subsectors set, nodes set)"""
    key = hashlib.sha1(pickle.dumps((lv.vertexes, lv.nodes, lv.ssectors, [(s['v1'], s['v2'], s['back']) for s in lv.segs]))).hexdigest()[:16]
    path = os.path.join(cache_dir, f'pvs_{key}.pickle')
    if os.path.exists(path):
        return pickle.load(open(path, 'rb'))
    lib = _lib()
    D = ctypes.c_double
    nv, ns = len(lv.vertexes), len(lv.segs)
    arr = lambda vals: (D * len(vals))(*vals)
    vx = arr([v[0] for v in lv.vertexes]); vy = arr([v[1] for v in lv.vertexes])
    ax = arr([lv.vertexes[s['v1']][0] for s in lv.segs]); ay = arr([lv.vertexes[s['v1']][1] for s in lv.segs])
    bx = arr([lv.vertexes[s['v2']][0] for s in lv.segs]); by = arr([lv.vertexes[s['v2']][1] for s in lv.segs])
    solid = (ctypes.c_ubyte * ns)(*[1 if s['back'] < 0 else 0 for s in lv.segs])
    seg_ss = [0] * ns
    for ss, (cnt, first) in enumerate(lv.ssectors):
        for i in range(first, first + cnt):
            seg_ss[i] = ss
    parent = {}
    for n, nd in enumerate(lv.nodes):
        parent[nd[4]] = n; parent[nd[5]] = n
    polys = subsector_polys(lv)
    out = []
    for ss in range(len(lv.ssectors)):
        vis = (ctypes.c_ubyte * ns)()
        for (px, py) in sample_points(lv, ss, polys[ss]):
            lib.pvs_point(D(px), D(py), nv, vx, vy, ns, ax, ay, bx, by, solid, vis)
        cnt, first = lv.ssectors[ss]
        segs = {i for i in range(ns) if vis[i]} | set(range(first, first + cnt))
        sss = {seg_ss[i] for i in segs}
        nodes = set()
        for s in sss:
            n = parent.get(s | 0x8000)
            while n is not None and n not in nodes:
                nodes.add(n); n = parent.get(n)
        out.append((segs, sss, nodes))
    pickle.dump(out, open(path, 'wb'))
    return out
