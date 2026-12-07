"""A video of a walk drawn from panoramas stored as edges (panoedge.py), beside the true view:
the nearest stored place as it is, and two neighbouring places blended by how far the player is between them.
python3 tools/panoedgewalk.py WAD LEVEL out.mp4 [grid [moves]]"""
import sys, os, math, subprocess, tempfile
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, 'tools')
from wad import Wad
from level import compile_level
import panolab
from panoedge import columns


def strip(cols):
    """edges at the 80 cell boundaries -> the 640-pixel picture: between two boundaries with the same surfaces
    the rows run straight; else each half takes its own boundary's column"""
    img = np.zeros((128, 640), dtype=np.uint8)
    for c in range(80):
        (sa, ra), (sb, rb) = cols[c], cols[(c + 1) % 80]
        for x in range(8):
            if sa == sb:
                rows = [ra[i] + (rb[i] - ra[i]) * x / 8 for i in range(len(ra))]; seq = sa
            else:
                seq, rows = (sa, ra) if x < 4 else (sb, rb)
            y = 0
            for s, r in zip(seq, list(rows) + [128]):
                r = int(round(r)); img[y:r, c * 8 + x] = s; y = max(y, r)
    return img


def window(img, a):
    x0 = int(round((-a / (2 * math.pi) * 640) % 640)) - 80
    return img[:, np.arange(x0, x0 + 160) % 640]


if __name__ == '__main__':
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    out = sys.argv[3]
    G = int(sys.argv[4]) if len(sys.argv) > 4 else 16
    moves = sys.argv[5] if len(sys.argv) > 5 else 'f640 l90 f320'
    lab = panolab.Lab(lv)
    S = lab.grid(G)
    cache = {}

    def edges(q):
        if q not in cache:
            cache[q] = columns(lab.stored(q)[0]); lab.cache.clear()
        return cache[q]
    x, y, a = float(lv.start[0]), float(lv.start[1]), math.radians(lv.start[2])
    path = [(x, y, a)] * 15
    for m in moves.split():
        n = float(m[1:])
        if m[0] == 'f':
            for _ in range(int(n // 8)):
                x += 8 * math.cos(a); y += 8 * math.sin(a); path.append((x, y, a))
        else:
            for _ in range(int(n // 3)):
                a += math.radians(3) * (1 if m[0] == 'l' else -1); path.append((x, y, a))
    path += [path[-1]] * 15
    tmp = tempfile.mkdtemp(); e1 = []; e2 = []
    for i, (x, y, a) in enumerate(path):
        true = lab.truth((x, y), a)
        q = lab.place((x, y), G)
        A = edges(q)
        near = window(strip(A), a)
        # the neighbour the player is heading for, along the way he is further from q
        dx, dy = x - q[0], y - q[1]
        nb = (q[0] + (G if dx > 0 else -G), q[1]) if abs(dx) >= abs(dy) else (q[0], q[1] + (G if dy > 0 else -G))
        t = max(abs(dx), abs(dy)) / G
        if nb in S and lab.sees(q, nb) and t > 0:
            B = edges(nb)
            mix = [(sa, tuple(ra[k] + (rb[k] - ra[k]) * t for k in range(len(ra)))) if sa == sb else (sa, ra)
                   for (sa, ra), (sb, rb) in zip(A, B)]
        else:
            mix = A
        blend = window(strip(mix), a)
        e1.append(float((near != true).mean()) * 100); e2.append(float((blend != true).mean()) * 100)
        sheet = Image.new('RGB', (3 * 324 + 0, 2 * 128 + 22), (30, 30, 30))
        d = ImageDraw.Draw(sheet)
        for k, (v, name) in enumerate(((true, 'true view'), (near, f'nearest stored place (every {G} units)  {e1[-1]:4.1f}% off'),
                                        (blend, f'two places blended  {e2[-1]:4.1f}% off'))):
            sheet.paste(Image.fromarray(panolab.picture(lv, v)).resize((320, 256), Image.NEAREST), (k * 324, 22))
            d.text((k * 324 + 4, 5), name, fill=(255, 255, 255))
        sheet.save(os.path.join(tmp, f'{i:04d}.png'))
    subprocess.check_call(['ffmpeg', '-y', '-loglevel', 'error', '-framerate', '30', '-i', os.path.join(tmp, '%04d.png'),
                           '-pix_fmt', 'yuv420p', '-crf', '14', out])
    print(f'{len(path)} frames -> {out}; pixels unlike the true view: nearest place {np.mean(e1):.1f}% (worst {max(e1):.1f}%), '
          f'blended {np.mean(e2):.1f}% (worst {max(e2):.1f}%)')
