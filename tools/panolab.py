"""What moving would look like with panoramas, measured against the true view from where the player really is:
python3 tools/panolab.py WAD LEVEL [walk.gif]
  hold      the nearest stored panorama, as it is
  scroll    that, slid sideways and stretched up and down for the wall in the middle of the view
            (SCX once a frame, SCY once a line)
  hybrid    walls nearer than R drawn from the true place (the real-time renderer), the rest from a panorama
            of the far things only, on a much coarser grid, slid and stretched the same way"""
import sys, math, random, collections
import numpy as np
from PIL import Image
sys.path.insert(0, 'tools')
from wad import Wad
from level import compile_level
import pano
from pano import Pano, NC, K, H


class Lab:
    def __init__(self, lv):
        self.lv = lv; self.P = Pano(lv)
        self.cache = {}
        self.places = {}

    def grid(self, G):
        if G not in self.places:
            self.places[G] = set(pano.standable(self.lv, self.P.R, G))
        return self.places[G]

    def sees(self, p, q):
        d = math.hypot(q[0] - p[0], q[1] - p[1])
        if d < 1e-6:
            return True
        dirs = np.array([[(q[0] - p[0]) / d, (q[1] - p[1]) / d]]); vs = np.array([K])
        return self.P._cast(p[0], p[1], dirs, vs)[1][0] > d

    def place(self, p, G):
        """the stored place a player at p is shown: the nearest on the grid he can see; None if there is none"""
        S = self.grid(G)
        gx, gy = round(p[0] / G) * G, round(p[1] / G) * G
        c = [(gx + i * G, gy + j * G) for i in (-1, 0, 1) for j in (-1, 0, 1)]
        z = self.eye(p)                                           # one standing as high as he does, if there is one
        c = sorted((q for q in c if q in S), key=lambda q: (abs(self.eye(q) - z), (q[0] - p[0]) ** 2 + (q[1] - p[1]) ** 2))
        for q in c:
            if self.sees(p, q):
                return q
        return None

    def eye(self, p):
        return self.lv.sectors[self.P.R.sector_at(int(math.floor(p[0])), int(math.floor(p[1])))]['floor'] + 41

    def stored(self, q, tmin=0.01):
        k = (q, tmin)
        if k not in self.cache:
            if len(self.cache) > 4000:
                self.cache.clear()
            img, depth = self.P.render(q[0], q[1], tmin=tmin)
            for y in range(1, H):                                 # where nothing was drawn: what is above it
                img[y] = np.where(img[y] == 0, img[y - 1], img[y])
            for y in range(H - 2, -1, -1):
                img[y] = np.where(img[y] == 0, img[y + 1], img[y])
            self.cache[k] = (img, depth)
        return self.cache[k]

    @staticmethod
    def window(img, a):
        """the 160 pixels (as 160 columns of the picture's 2-pixel columns, doubled) looking along a (radians, ccw)"""
        c = (-a / (2 * math.pi) * NC) % NC                        # column 0 looks east, then clockwise
        x0 = int(round(c * 2)) - 80
        return np.repeat(img, 2, axis=1)[:, np.arange(x0, x0 + 160) % (2 * NC)], x0

    def moved(self, img, depth, q, p, a, smooth):
        """the panorama of place q as shown to a player at p looking along a"""
        wide = np.repeat(img, 2, axis=1)
        c = (-a / (2 * math.pi) * NC) % NC
        x0 = int(round(c * 2)) - 80
        if not smooth:
            return wide[:, np.arange(x0, x0 + 160) % (2 * NC)]
        f = (math.cos(a), math.sin(a)); r = (math.sin(a), -math.cos(a))
        e = (p[0] - q[0], p[1] - q[1])
        fwd = e[0] * f[0] + e[1] * f[1]; lat = e[0] * r[0] + e[1] * r[1]
        cols = np.arange(int(round(c)) - 20, int(round(c)) + 20) % NC      # the middle half of the view
        t = max(float(np.median(depth[cols])), 24.0)
        dx = int(round(K * lat / t))
        s = t / max(t - fwd, t / 2)
        dy = K * (self.eye(p) - self.eye(q)) / t                  # he stands higher than the place: it all sinks
        rows = np.clip(np.floor(64 + (np.arange(H) + 0.5 - 64 - dy) / s).astype(int), 0, H - 1)
        return wide[rows][:, np.arange(x0 + dx, x0 + dx + 160) % (2 * NC)]

    def truth(self, p, a, tmax=0.0):
        img, _ = self.P.render(p[0], p[1], tmax=tmax)
        return self.window(img, a)[0]

    def hold(self, p, a, G, smooth):
        q = self.place(p, G)
        if q is None:
            return self.truth(p, a), None
        img, depth = self.stored(q)
        return self.moved(img, depth, q, p, a, smooth), q

    def hybrid(self, p, a, G, R, smooth=True):
        q = self.place(p, G)
        near = self.truth(p, a, tmax=R)
        if q is None:
            return self.truth(p, a), None
        img, depth = self.stored(q, tmin=max(R - 0.75 * G, 1.0))
        far = self.moved(img, depth, q, p, a, smooth)
        return np.where(near == 255, far, near), q


def picture(lv, v):
    """a 128x160 array of surface bytes -> RGB image, black where the next pixel right or down is another surface"""
    pal = np.array([[c * 255 // 31 for c in rgb] for rgb in lv.colors] + [(0, 0, 0)] * (64 - len(lv.colors)), dtype=np.uint8)
    rgb = pal[v >> 2]
    edge = np.zeros(v.shape, dtype=bool)
    edge[:, :-1] |= v[:, :-1] != v[:, 1:]; edge[:-1, :] |= v[:-1, :] != v[1:, :]
    rgb[edge] = 0
    return rgb


def walk(lab, n):
    """a path of n steps of 8 units from the start, along places a player can stand, turning as he goes"""
    S = lab.grid(8); lv = lab.lv
    st = min(S, key=lambda q: (q[0] - lv.start[0]) ** 2 + (q[1] - lv.start[1]) ** 2)
    fl = lambda q: lv.sectors[lab.P.R.sector_at(q[0], q[1])]['floor']
    prev = {st: None}; dq = collections.deque([st]); last = st
    while dq:
        q = dq.popleft(); last = q
        for dx, dy in ((8, 0), (-8, 0), (0, 8), (0, -8), (8, 8), (8, -8), (-8, 8), (-8, -8)):
            w = (q[0] + dx, q[1] + dy)
            if w in S and w not in prev and abs(fl(w) - fl(q)) <= 24:
                prev[w] = q; dq.append(w)
    path = []
    while last:
        path.append(last); last = prev[last]
    path = path[::-1][:n]
    pts = np.array(path, dtype=float)
    for _ in range(6):                                            # round the corners
        pts[1:-1] = (pts[:-2] + 2 * pts[1:-1] + pts[2:]) / 4
    out = []
    for i in range(len(pts)):
        j = min(i + 6, len(pts) - 1); k = max(i - 2, 0)
        out.append((float(pts[i][0]), float(pts[i][1]), math.atan2(pts[j][1] - pts[k][1], pts[j][0] - pts[k][0])))
    return out


def near_segs(lab, p, a, R):
    """walls the real-time part would have to consider: facing, and crossed within R by a ray of the view"""
    P = lab.P
    th = a + np.arctan((np.arange(40) + 0.5 - 20) / 20)
    dx = np.cos(th)[:, None]; dy = np.sin(th)[:, None]
    ax = (P.seg[:, 0] - p[0])[None, :]; ay = (P.seg[:, 1] - p[1])[None, :]; ex = P.seg[None, :, 2]; ey = P.seg[None, :, 3]
    den = dx * ey - dy * ex
    with np.errstate(divide='ignore', invalid='ignore'):
        t = (ax * ey - ay * ex) / den; u = (ax * dy - ay * dx) / den
    return int(((den < 0) & (t > 0) & (t < R) & (u >= 0) & (u < 1)).any(axis=0).sum())


if __name__ == '__main__':
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    lab = Lab(lv)
    rnd = random.Random(5)
    pts = rnd.sample(sorted(lab.grid(8)), 600)
    views = [((x + rnd.uniform(-3, 3), y + rnd.uniform(-3, 3)), rnd.uniform(0, 2 * math.pi)) for x, y in pts]
    print(f'{len(views)} views from anywhere a player can stand; how much of the screen is not what the true view shows')
    print(f'{"":34}{"places":>8}{"mean":>8}{"worst 10%":>10}{"no place":>9}{"near walls":>11}')

    def report(name, G, fn, R=None):
        errs = []; none = 0
        for p, a in views:
            got, q = fn(p, a)
            none += q is None
            errs.append(float((got != lab.truth(p, a)).mean()) * 100)
        errs.sort()
        ns = f'{np.mean([near_segs(lab, p, a, R) for p, a in views]):.1f}' if R else ''
        print(f'{name:34}{len(lab.grid(G)):8}{np.mean(errs):7.1f}%{np.mean(errs[-len(errs) // 10:]):9.1f}%{100 * none / len(views):8.1f}%{ns:>11}')
    for G in (8, 16, 24, 32):
        report(f'hold, grid {G}', G, lambda p, a, G=G: lab.hold(p, a, G, False))
        report(f'scroll, grid {G}', G, lambda p, a, G=G: lab.hold(p, a, G, True))
    report('all walls, for comparison', 8, lambda p, a: (lab.truth(p, a), 1), 1e6)
    for G in (32, 64, 96):
        for R in (128, 256, 384, 512):
            report(f'hybrid, far grid {G}, near {R}', G, lambda p, a, G=G, R=R: lab.hybrid(p, a, G, R), R)
    report('hybrid, far grid 64, near 256, far held still', 64, lambda p, a: lab.hybrid(p, a, 64, 256, False), 256)
    if len(sys.argv) > 3:
        frames = []
        for x, y, a in walk(lab, 420):
            p = (x, y)
            panels = [lab.truth(p, a), lab.hold(p, a, 16, True)[0], lab.hybrid(p, a, 64, 256)[0], lab.hybrid(p, a, 32, 384)[0]]
            sheet = np.full((2 * H + 4, 324, 3), 40, dtype=np.uint8)
            for i, v in enumerate(panels):
                oy, ox = (i // 2) * (H + 4), (i % 2) * 164
                sheet[oy:oy + H, ox:ox + 160] = picture(lv, v)
            frames.append(Image.fromarray(sheet).resize((648, 4 * H + 8), Image.NEAREST))
        frames[0].save(sys.argv[3], save_all=True, append_images=frames[1:], duration=33, loop=0)
        print(len(frames), 'frames ->', sys.argv[3], '(true | scroll 16 / hybrid 64, 256 | hybrid 32, 384)')
