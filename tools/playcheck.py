"""The ROM as it is played, against the reference: python3 tools/playcheck.py WAD LEVEL [stops] [seed]
tools/playcheck.cjs walks and turns at random; at each stop the map the ROM has drawn must be the reference's
for where the player stands, and the places it used the reference's choice."""
import sys, os, subprocess, json
sys.path.insert(0, os.path.dirname(__file__))
from wad import Wad
from level import compile_level
import panolab, edata, edgeview

OUT = 'build/playcheck'
lv = compile_level(Wad(sys.argv[1]), sys.argv[2])
D = edata.Data(lv, panolab.Lab(lv))
out = subprocess.run(['node', 'tools/playcheck.cjs', OUT] + sys.argv[3:5], capture_output=True, text=True)
if out.returncode:
    print(out.stderr); sys.exit(1)
bad = 0; n = 0; last = None
for l in out.stdout.splitlines():
    if not l.startswith('{'):
        continue
    v = json.loads(l); n += 1
    a, b, m = D.between(v['x'], v['y'], last); last = a
    want = (a, b or 0, m)
    got = (v['place'], v['b'], v['mix'])
    cols, splits = D.blended(a, b, m)             # (the ROM's own say of its places may be caught half made)
    c0 = v['c0']
    ram = open(f"{OUT}/s{v['stop']}.map", 'rb').read()
    wrong = 0
    for k in range(edata.W):
        cl = edgeview.cell_column(cols[(c0 + k) % 80], cols[(c0 + k + 1) % 80], splits[(c0 + k + 1) % 80], full=True)
        mcol = (c0 + k) & 31
        wrong += sum((ram[cy * 32 + mcol], ram[0x200 + cy * 32 + mcol]) != D.enc(cl[cy], (0, 0)) for cy in range(16))
    ok = not wrong
    bad += not ok
    print(f"stop {v['stop']} {v['keys']:2} at {v['x']},{v['y']} c0 {c0}: {'ok' if ok else 'DIFFERENT'}  cells wrong {wrong}  places {got}" + ('' if got == want else f' (reference {want})'), flush=True)
print(f'{n - bad}/{n} stops the same')
sys.exit(1 if bad else 0)
