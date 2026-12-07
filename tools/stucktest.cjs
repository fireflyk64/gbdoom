// Walks the player about at random from given starts and looks for places he cannot leave:
// every so often he walks forward while turning a whole turn; if he has not moved at the end of it, he is stuck.
// usage: node tools/stucktest.cjs frames "x,y,heading" ...
const fs = require('fs');
const path = require('path');
const BINJGB = process.env.BINJGB || path.join(__dirname, '../../binjgb/out/Wasm');
const Binjgb = require(path.join(BINJGB, 'binjgb.js'));
const root = path.join(__dirname, '..');
(async () => {
  const sym = {};
  for (const line of fs.readFileSync(path.join(root, 'build/gbdoom.sym'), 'utf8').split('\n')) { const m = /^([0-9a-f]+):([0-9a-f]+) (\S+)/i.exec(line); if (m) sym[m[3]] = parseInt(m[2], 16); }
  const rom = fs.readFileSync(path.join(root, 'build/gbdoom.gbc'));
  const wasm = fs.readFileSync(path.join(BINJGB, 'binjgb.wasm'));
  const frames = +process.argv[2];
  let seed = 12345; const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
  let stuck = 0, tests = 0;
  for (const start of process.argv.slice(3)) {
    const m = await Binjgb({ instantiateWasm: (info, done) => { WebAssembly.instantiate(wasm, info).then((r) => done(r.instance)); return {}; } });
    const p = m._malloc(rom.length); m.HEAPU8.set(rom, p);
    const e = m._emulator_new_simple(p, rom.length, 44100, 4096, 0);
    m._emulator_set_default_joypad_callback(e, m._joypad_new());
    const rb = (a) => m._emulator_read_mem(e, a), wb = (a, v) => m._emulator_write_mem(e, a, v & 255);
    const rw = (a) => { const v = rb(a) | rb(a + 1) << 8; return v > 32767 ? v - 65536 : v; };
    const frame = () => { for (;;) { const ev = m._emulator_run_until_f64(e, m._emulator_get_ticks_f64(e) + 70224 * 4); if (ev & 1) break; } };
    for (let i = 0; i < 60; i++) frame();
    const [x, y, head] = start.split(',').map(Number);
    wb(sym.hPX, x); wb(sym.hPX + 1, x >> 8); wb(sym.hPY, y); wb(sym.hPY + 1, y >> 8); wb(sym.wHead, head); wb(sym.wHead + 1, head >> 8);
    let f = 0, far = 0;
    while (f < frames) {
      const n = 60 + Math.floor(rnd() * 200), turn = rnd() < 0.5 ? 0 : (rnd() < 0.5 ? 1 : 2);
      for (let k = 0; k < n; k++, f++) { m._set_joyp_up(e, 1); m._set_joyp_left(e, turn === 1 ? 1 : 0); m._set_joyp_right(e, turn === 2 ? 1 : 0); wb(sym.wHealth, 200); frame(); }
      const px = rw(sym.hPX), py = rw(sym.hPY);
      let moved = false;
      for (let k = 0; k < 230; k++, f++) { m._set_joyp_up(e, 1); m._set_joyp_left(e, 0); m._set_joyp_right(e, 1); wb(sym.wHealth, 200); frame(); if (rw(sym.hPX) !== px || rw(sym.hPY) !== py) moved = true; }
      tests++;
      far = Math.max(far, Math.hypot(rw(sym.hPX) - x, rw(sym.hPY) - y));
      if (!moved) { stuck++; console.log(`STUCK at ${px},${py} (floor ${rw(sym.wPlayerZ)}) from start ${start} after ${f} frames`); break; }
    }
    console.log(`start ${start}: ${f} frames, got as far as ${far.toFixed(0)} units away, ends at ${rw(sym.hPX)},${rw(sym.hPY)}`);
  }
  console.log(`${tests} whole-turn tests, ${stuck} stuck`);
})();
