"""Compare the ROM with the reference: python3 tools/check.py WAD LEVEL [n views] [-v]
For each view the ROM's map (tile numbers and attributes of the cells drawn) against tools/edgeview.py's, made
from the same stored place (tools/edata.py)."""
import sys, os, subprocess, json, random
sys.path.insert(0, os.path.dirname(__file__))
from wad import Wad
from level import compile_level
import panolab, edata, hydata

OUT = 'build/check'


def views(lv, lab, n, seed=1):
    """the start, then places all over the level looking any way: (x, y, heading in pixels of the strip)"""
    rnd = random.Random(seed)
    out = [(lv.start[0], lv.start[1], (-lv.start[2] * 640 // 360) % 640)]
    pts = sorted(lab.grid(8))
    while len(out) < n:
        x, y = rnd.choice(pts)
        out.append((x + rnd.randrange(-3, 4), y + rnd.randrange(-3, 4), rnd.randrange(1280)))
    return out


def main():
    lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
    n = int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 8
    verbose = '-v' in sys.argv
    lab = panolab.Lab(lv)
    D = edata.Data(lv, lab)
    vs = views(lv, lab, n)
    out = subprocess.run(['node', 'tools/run.cjs', OUT] + [f'{x & 0xFFFF},{y & 0xFFFF},{h}' for x, y, h in vs], capture_output=True, text=True)
    if out.returncode:
        print(out.stderr); sys.exit(1)
    info = [json.loads(l) for l in out.stdout.splitlines() if l.startswith('{')]
    bad = 0; tot = 0; place = None; worst = 0; block = None
    for i, (x, y, h) in enumerate(vs):
        c0 = ((h + 1204) >> 3) % 160
        cols, place = D.cells_at(x, y, c0 % 80, place)
        block = D.block_of(x, y, block)
        ram = open(f'{OUT}/v{i}.map', 'rb').read()
        wrong = []
        for k in range(edata.W):
            m = (c0 + k) & 31
            for cy in range(16):
                got = (ram[cy * 32 + m], ram[0x200 + cy * 32 + m])
                if got != D.enc(cols[k][cy], block):
                    wrong.append((k, cy, got, cols[k][cy], D.enc(cols[k][cy], block)))
        ok = not wrong and info[i]['place'] == place and info[i]['c0'] == c0
        bad += not ok; tot += info[i]['draw']; worst = max(worst, info[i]['draw'])
        print(f"view {i} ({x},{y},{h}): {'ok' if ok else 'DIFFERENT'}  cells wrong {len(wrong)}  {info[i]['draw']:.2f} VBlanks  "
              f"place {info[i]['place']} ({place})  c0 {info[i]['c0']} ({c0})")
        if verbose:
            for wv in wrong[:6]:
                print('   column %d row %d: rom %s, reference %s = %s' % wv)
    print(f'{len(vs) - bad}/{len(vs)} views the same; drawing takes {tot / len(vs):.2f} VBlanks on average, {worst:.2f} at worst')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
