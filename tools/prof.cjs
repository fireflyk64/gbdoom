// Where a frame's time goes: node tools/prof.cjs "x,y,angle" ...   (samples wPhase 140 times a frame)
const fs = require('fs');
const path = require('path');
const BINJGB = process.env.BINJGB || path.join(__dirname, '../../binjgb/out/Wasm');
const Binjgb = require(path.join(BINJGB, 'binjgb.js'));
const root = path.join(__dirname, '..');
const NAMES = ['wait', 'setup', 'walls', 'columns', 'settle', '-', 'present', 'place', 'copy'];
(async () => {
  const sym = {};
  for (const line of fs.readFileSync(path.join(root, 'build/gbdoom.sym'), 'utf8').split('\n')) {
    const m = /^([0-9a-f]+):([0-9a-f]+) (\S+)/i.exec(line);
    if (m) sym[m[3]] = parseInt(m[2], 16);
  }
  const rom = fs.readFileSync(path.join(root, 'build/gbdoom.gbc'));
  const wasm = fs.readFileSync(path.join(BINJGB, 'binjgb.wasm'));
  const m = await Binjgb({ instantiateWasm: (info, done) => { WebAssembly.instantiate(wasm, info).then((r) => done(r.instance)); return {}; } });
  const romPtr = m._malloc(rom.length);
  m.HEAPU8.set(rom, romPtr);
  const e = m._emulator_new_simple(romPtr, rom.length, 44100, 4096, 0);
  m._emulator_set_default_joypad_callback(e, m._joypad_new());
  const rb = (a) => m._emulator_read_mem(e, a);
  const wb = (a, v) => m._emulator_write_mem(e, a, v & 255);
  const step = (t) => m._emulator_run_until_f64(e, m._emulator_get_ticks_f64(e) + t);
  for (let i = 0; i < 20 * 140; i++) step(500);
  console.log('double speed:', (rb(0xFF4D) & 0x80) ? 'yes' : 'NO');
  for (const v of process.argv.slice(2)) {
    const [x, y, a] = v.split(',').map(Number);
    let h, n;
    for (let pass = 0; pass < 2; pass++) {                 // twice: the second time its panorama is loaded
      while (rb(sym.wTest) === 1 || rb(sym.wPresent) !== 0) step(500);
      wb(sym.hPX, x); wb(sym.hPX + 1, x >> 8); wb(sym.hPY, y); wb(sym.hPY + 1, y >> 8); wb(sym.wHead, a); wb(sym.wHead + 1, a >> 8);
      wb(sym.wTest, 1);
      h = new Array(NAMES.length).fill(0); n = 0;
      while (rb(sym.wTest) !== 2 && n < 140 * 600) { step(500); h[rb(sym.wPhase)]++; n++; }
    }
    console.log(v, 'frames', (n / 140.4).toFixed(1), NAMES.map((nm, i) => `${nm} ${(h[i] / 140.4).toFixed(1)}`).join('  '));
  }
})();
