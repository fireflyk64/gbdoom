"""Places twice as dense (every 11 units, not 22), each coded against a key place of its group: what it costs,
what it does to the jumps from picture to picture, and a video beside today's and the true view.
python3 tools/dense.py WAD LEVEL [out.mp4 [steps]]"""
import sys, os, math, pickle, subprocess, tempfile
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, 'tools')
from wad import Wad
from level import compile_level
import panolab
from panoedge import columns
from panoedgewalk import strip, window

G = 11; K = 22                                   # places; key places (today's)


def all_columns(lab, name):
    path = f'build/dense_{name}_{G}.pickle'
    if os.path.exists(path):
        return pickle.load(open(path, 'rb'))
    C = {}
    for q in sorted(lab.grid(G)):
        C[q] = columns(lab.stored(q)[0]); lab.cache.clear()
    pickle.dump(C, open(path, 'wb'))
    return C


def alone(c, i):
    """bytes of column i coded as now: against the column to its left, or whole"""
    seq, rows = c[i]
    if i % 16 and c[i - 1][0] == seq:
        return 1 + (len(rows) + 1) // 2 + sum(1 for a, b in zip(rows, c[i - 1][1]) if abs(a - b) > 7)
    return 1 + len(seq) + len(rows)


def against(c, p, i):
    """... or against the parent's column i, or one either side: (bytes, kind)"""
    seq, rows = c[i]; best = (alone(c, i), 'own')
    for s in (0, -1, 1):
        ps, pr = p[(i + s) % 80]
        if ps == seq:
            k = (0.125, 'same') if pr == rows else (1 + (len(rows) + 1) // 2 + sum(1 for a, b in zip(rows, pr) if abs(a - b) > 7), 'moved')
            best = min(best, k)
    return best


def pic(c):
    p = np.zeros((80, 128), np.uint8)
    for i, (seq, rows) in enumerate(c):
        e = [0] + [int(r) for r in rows] + [128]
        for k, s in enumerate(seq):
            p[i, e[k]:e[k + 1]] = s
    return p


def mixed(A, B, t):
    return [(sa, tuple(ra[k] + (rb[k] - ra[k]) * t for k in range(len(ra)))) if sa == sb else (sa, ra) for (sa, ra), (sb, rb) in zip(A, B)]


if __name__ == '__main__':
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    lab = panolab.Lab(lv)
    C = all_columns(lab, lv.name)
    key = lambda q: q[0] % K == 0 and q[1] % K == 0
    keys = [q for q in C if key(q)]
    # ---- size
    tot_alone = sum(sum(alone(C[q], i) for i in range(80)) for q in C)
    tot_key = sum(sum(alone(C[q], i) for i in range(80)) for q in keys)
    tot = tot_key; kinds = {'own': 0, 'same': 0, 'moved': 0}; orphans = 0
    for q in C:
        if key(q):
            continue
        xs = [q[0]] if q[0] % K == 0 else [q[0] - G, q[0] + G]
        ys = [q[1]] if q[1] % K == 0 else [q[1] - G, q[1] + G]
        ps = [(x, y) for x in xs for y in ys if (x, y) in C and lab.sees(q, (x, y))]
        if not ps:
            orphans += 1; tot += sum(alone(C[q], i) for i in range(80)); continue
        best = min(([against(C[q], C[p], i) for i in range(80)] for p in ps), key=lambda r: sum(x for x, _ in r))
        tot += sum(x for x, _ in best) + 11
        for _, k in best:
            kinds[k] += 1
    n = len(C)
    print(f'{len(keys)} key places (every {K}) as now: {tot_key / 1e6:.2f} MB, {tot_key / len(keys):.0f} bytes each')
    print(f'{n} places every {G}: alone {tot_alone / 1e6:.2f} MB; against a key place of the group {tot / 1e6:.2f} MB '
          f'({(tot - tot_key) / (n - len(keys)):.0f} bytes for each that is not a key; {orphans} see no key and stand alone)')
    s = sum(kinds.values())
    print('   their columns: ' + ', '.join(f'{k} {100 * v / s:.0f}%' for k, v in kinds.items()))
    # ---- jumps: the share of the turn that changes at each change of picture, walking along the grid's lines
    P = {q: pic(C[q]) for q in C}
    now = []; dense = []
    for a in keys:
        for b in ((a[0] + K, a[1]), (a[0], a[1] + K)):
            if b not in C or not lab.sees(a, b):
                continue
            h = pic(mixed(C[min(a, b)], C[max(a, b)], 0.5))
            now += [(P[a] != h).mean(), (h != P[b]).mean()]
            m = ((a[0] + b[0]) // 2, (a[1] + b[1]) // 2)
            if m in C:
                dense += [(P[a] != P[m]).mean(), (P[m] != P[b]).mean()]
    for name, d in (('today (every 22, one picture in between)', now), (f'every {G}, no pictures in between', dense)):
        d = np.array(d)
        print(f'{name}: {len(d)} changes of picture; share of the turn changed: median {np.median(d):.3f}, 90% {np.percentile(d, 90):.2f}, '
              f'99% {np.percentile(d, 99):.2f}; over 30%: {100 * (d > 0.3).mean():.1f}%')
    if len(sys.argv) < 4:
        sys.exit()
    # ---- a walk: the true view; today's; every 11
    out = sys.argv[3]; steps = int(sys.argv[4]) if len(sys.argv) > 4 else 300
    path = panolab.walk(lab, steps)
    tmp = tempfile.mkdtemp(); e1 = []; e2 = []
    for i, (x, y, a) in enumerate(path):
        true = lab.truth((x, y), a)
        q = lab.place((x, y), K)
        A = C[q]
        dx, dy = x - q[0], y - q[1]
        nb = (q[0] + (K if dx > 0 else -K), q[1]) if abs(dx) >= abs(dy) else (q[0], q[1] + (K if dy > 0 else -K))
        if nb in C and lab.sees(q, nb) and max(abs(dx), abs(dy)) * 2 > K // 2:
            A = mixed(C[min(q, nb)], C[max(q, nb)], 0.5)
        v1 = window(strip(A), a)
        v2 = window(strip(C[lab.place((x, y), G)]), a)
        e1.append(float((v1 != true).mean()) * 100); e2.append(float((v2 != true).mean()) * 100)
        sheet = Image.new('RGB', (3 * 324, 2 * 128 + 22), (30, 30, 30))
        d = ImageDraw.Draw(sheet)
        for k, (v, name) in enumerate(((true, 'true view'), (v1, f'today: every {K}, one in between  {e1[-1]:4.1f}% off'),
                                        (v2, f'every {G}  {e2[-1]:4.1f}% off'))):
            sheet.paste(Image.fromarray(panolab.picture(lv, v)).resize((320, 256), Image.NEAREST), (k * 324, 22))
            d.text((k * 324 + 4, 5), name, fill=(255, 255, 255))
        sheet.save(os.path.join(tmp, f'{i:04d}.png'))
    subprocess.check_call(['ffmpeg', '-y', '-loglevel', 'error', '-framerate', '30', '-i', os.path.join(tmp, '%04d.png'),
                           '-pix_fmt', 'yuv420p', '-crf', '14', out])
    print(f'{len(path)} frames -> {out}; pixels unlike the true view: today {np.mean(e1):.1f}% (worst {max(e1):.1f}%), '
          f'every {G} {np.mean(e2):.1f}% (worst {max(e2):.1f}%)')
