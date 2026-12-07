"""Compare the ROM with the reference: python3 tools/check.py WAD LEVEL [n views] [-v]
For each view the ROM's map (tile numbers and attributes of the cells drawn) against tools/hybrid.py's."""
import sys, os, subprocess, json, random
sys.path.insert(0, os.path.dirname(__file__))
from wad import Wad
from level import compile_level
import hybrid, hydata, junction, pvs as pvsmod

OUT = 'build/check'


def views(lv, D, n, seed=1):
    """the start, then places all over the level looking any way: (x, y, heading in pixels of the strip)"""
    rnd = random.Random(seed)
    out = [(lv.start[0], lv.start[1], (-lv.start[2] * 640 // 360) % 640)]
    pts = sorted(D.lab.grid(8))
    while len(out) < n:
        x, y = rnd.choice(pts)
        out.append((x + rnd.randrange(-3, 4), y + rnd.randrange(-3, 4), rnd.randrange(1280)))
    return out


def main():
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    n = int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 8
    verbose = '-v' in sys.argv
    P = pvsmod.compute(lv)
    J = junction.learn(lv, None, P)
    D = hydata.Data(lv, P, J)
    vs = views(lv, D, n)
    out = subprocess.run(['node', 'tools/run.cjs', OUT] + [f'{x & 0xFFFF},{y & 0xFFFF},{h}' for x, y, h in vs], capture_output=True, text=True)
    if out.returncode:
        print(out.stderr); sys.exit(1)
    info = [json.loads(l) for l in out.stdout.splitlines() if l.startswith('{')]
    bad = 0; tot = 0; place = None; worst = 0
    for i, (x, y, h) in enumerate(vs):
        place = D.place_of(x, y, place)
        c0 = ((h + 1188) >> 3) % 160
        angle = -(102 * h + (h >> 1)) & 0xFFFF
        direction = (((angle >> 8) + 8) >> 4) & 15
        cols = D.hy.render(x, y, c0, hydata.W, D.far_of(place), D.lab.eye((x, y)), segs=D.script_segs(x, y, direction))
        ram = open(f'{OUT}/v{i}.map', 'rb').read()
        wrong = []
        for k in range(hydata.W):
            m = (c0 + k) & 31
            for cy in range(16):
                got = (ram[cy * 32 + m], ram[0x200 + cy * 32 + m])
                if got != hydata.enc(cols[k][cy], J):
                    wrong.append((k, cy, got, cols[k][cy], hydata.enc(cols[k][cy], J)))
        ok = not wrong and info[i]['place'] == place and info[i]['c0'] == c0
        bad += not ok; tot += info[i]['draw']; worst = max(worst, info[i]['draw'])
        print(f"view {i} ({x},{y},{h}): {'ok' if ok else 'DIFFERENT'}  cells wrong {len(wrong)}  {info[i]['draw']:.2f} VBlanks  "
              f"place {info[i]['place']} ({place})  c0 {info[i]['c0']} ({c0})  {D.hy.count}")
        if verbose:
            for wv in wrong[:6]:
                print('   column %d row %d: rom %s, reference %s = %s' % wv)
    print(f'{len(vs) - bad}/{len(vs)} views the same; drawing takes {tot / len(vs):.2f} VBlanks on average, {worst:.2f} at worst')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
