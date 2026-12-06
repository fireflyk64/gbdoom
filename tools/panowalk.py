"""A video of a walk, the true view beside the hybrid (panolab.py): far things from stored panoramas on a grid of
G units, walls nearer than R from where the player really is.
python3 tools/panowalk.py WAD LEVEL out.mp4 [G R [moves]]      moves: from the start, e.g. "f640 l90 f320"
(f: forward so many units, 8 a frame; l, r: turn so many degrees, 3 a frame; 30 frames a second; needs ffmpeg)"""
import sys, os, math, subprocess, tempfile
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, 'tools')
from wad import Wad
from level import compile_level
import panolab

if __name__ == '__main__':
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    out = sys.argv[3]
    G = int(sys.argv[4]) if len(sys.argv) > 4 else 64
    R = int(sys.argv[5]) if len(sys.argv) > 5 else 384
    moves = sys.argv[6] if len(sys.argv) > 6 else 'f640 l90 f320'
    lab = panolab.Lab(lv)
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
    tmp = tempfile.mkdtemp()
    errs = []; swaps = 0; last = None
    for i, (x, y, a) in enumerate(path):
        true = lab.truth((x, y), a)
        got, q = lab.hybrid((x, y), a, G, R)
        swaps += q != last and last is not None; last = q
        errs.append(float((true != got).mean()) * 100)
        sheet = Image.new('RGB', (3 * 160 * 2 + 12, 3 * 128 + 22), (30, 30, 30))
        for k, v in enumerate((true, got)):
            sheet.paste(Image.fromarray(panolab.picture(lv, v)).resize((480, 384), Image.NEAREST), (k * 492, 22))
        d = ImageDraw.Draw(sheet)
        d.text((4, 5), 'true view', fill=(255, 255, 255))
        d.text((496, 5), f'hybrid: far panoramas every {G} units, real-time walls within {R}; {errs[-1]:4.1f}% of pixels differ', fill=(255, 255, 255))
        sheet.save(os.path.join(tmp, f'{i:04d}.png'))
    subprocess.check_call(['ffmpeg', '-y', '-loglevel', 'error', '-framerate', '30', '-i', os.path.join(tmp, '%04d.png'),
                           '-pix_fmt', 'yuv420p', '-crf', '14', out])
    print(f'{len(path)} frames -> {out}; mean {np.mean(errs):.1f}%, worst frame {max(errs):.1f}% of pixels differ; the far panorama changed {swaps} times')
