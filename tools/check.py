"""Compare the ROM with the reference: python3 tools/check.py WAD LEVEL [n views] [-v]
For each view: the columns' runs (cart RAM) against tools/engine.py, then the screen against tools/cells.py."""
import sys, os, subprocess, json, collections
sys.path.insert(0, os.path.dirname(__file__))
from wad import Wad
from level import compile_level
from engine import Renderer, W, H
import random


def views(lv, R, n, seed=1):
    """the start, then places all over the level looking any way"""
    rnd = random.Random(seed)
    out = [(lv.start[0], lv.start[1], (lv.start[2] * 65536 // 360) & 0xFFFF)]
    while len(out) < n:
        cnt, first = lv.ssectors[rnd.randrange(len(lv.ssectors))]
        vs = [lv.vertexes[lv.segs[i]['v1']] for i in range(first, first + cnt)]
        x = sum(v[0] for v in vs) // len(vs); y = sum(v[1] for v in vs) // len(vs)
        sec = lv.sectors[R.sector_at(x, y)]
        if sec['ceil'] - sec['floor'] < 56:
            continue
        out.append((x, y, rnd.randrange(65536)))
    return out
import cells
import pvs as pvsmod
import junction

OUT = 'build/check'


def rom_runs(ram, x):
    o = x * 32 + 4
    out = []
    while True:
        c, ye = ram[o], ram[o + 1]
        out.append((c, ye))
        if ye >= 128 or len(out) > 14:
            return out
        o += 2


def main():
    wad = Wad(sys.argv[1]); lv = compile_level(wad, sys.argv[2])
    n = int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 8
    verbose = '-v' in sys.argv
    R = Renderer(lv)
    P = pvsmod.compute(lv)
    J = junction.learn(lv, R, P)
    vs = views(lv, R, n)
    out = subprocess.run(['node', 'tools/run.cjs', OUT] + [f'{x & 0xFFFF},{y & 0xFFFF},{a}' for x, y, a in vs],
                         capture_output=True, text=True)
    if out.returncode:
        print(out.stderr); sys.exit(1)
    info = [json.loads(l) for l in out.stdout.splitlines() if l.startswith('{')]
    bad = 0; tot = 0
    for i, (x, y, a) in enumerate(vs):
        R.render(x, y, a, pvs=P[R.subsector_at(x, y)])
        ram = open(f'{OUT}/v{i}.ram', 'rb').read()
        wrong = [c for c in range(W) if rom_runs(ram, c) != R.runs(c)]
        img = R.image()
        cl = cells.classify(img)
        want = cells.shown(cl, J)
        st = {'dyn': sum(1 for row in cl for x in row if x[0] == 'J')}
        rgba = open(f'{OUT}/v{i}.rgba', 'rb').read()
        # the emulator's RGB for each of our colours: what most of that colour's pixels show
        votes = {}
        for r in range(H):
            for c in range(160):
                o = (r * 160 + c) * 4
                votes.setdefault(want[r][c], collections.Counter())[rgba[o:o + 3]] += 1
        shows = {k: v.most_common(1)[0][0] for k, v in votes.items()}
        pix = sum(n for k, v in votes.items() for got, n in v.items() if got != shows[k])
        if len(set(shows.values())) < len(shows):
            pix += 1                                 # two of our colours showing as one
        tot += info[i]['frames']
        ok = not wrong and not pix
        bad += not ok
        print(f"view {i} ({x},{y},{a}): {'ok' if ok else 'DIFFERENT'}  columns wrong {len(wrong)}  pixels wrong {pix}  "
              f"{info[i]['frames']} frames  junctions {st['dyn']}")
        if verbose and wrong:
            c = wrong[0]
            print('   column', c, 'rom', rom_runs(ram, c), 'ref', R.runs(c))
    print(f'{len(vs) - bad}/{len(vs)} views the same; {tot / len(vs):.1f} frames a view')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
