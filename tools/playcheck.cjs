// Play at random (walk, turn, stop) and write the map the ROM has drawn at each stop, with where the player is and
// the places it says it used: node tools/playcheck.cjs OUTDIR [stops] [seed].  tools/playcheck.py compares.
const fs = require('fs');
const path = require('path');
const BINJGB = process.env.BINJGB || path.join(__dirname, '../../binjgb/out/Wasm');
const Binjgb = require(path.join(BINJGB, 'binjgb.js'));
const root = path.join(__dirname, '..');
(async () => {
  const out = process.argv[2], stops = +(process.argv[3] || 30);
  let seed = +(process.argv[4] || 1);
  const rnd = (n) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return (seed >> 8) % n; };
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
  const rw = (a) => rb(a) | (rb(a + 1) << 8);
  const set = { U: m._set_joyp_up, D: m._set_joyp_down, L: m._set_joyp_left, R: m._set_joyp_right };
  const frame = () => { for (;;) { const ev = m._emulator_run_until_f64(e, m._emulator_get_ticks_f64(e) + 70224 * 4); if (ev & 1) break; } };
  fs.mkdirSync(out, { recursive: true });
  for (let f = 0; f < 40; f++) frame();
  for (let s = 0; s < stops; s++) {
    const keys = [['U'], ['U'], ['U', 'L'], ['U', 'R'], ['L'], ['R'], ['D'], ['D', 'L']][rnd(8)];
    for (const k of keys) set[k](e, 1);
    for (let f = 20 + rnd(70); f > 0; f--) frame();
    for (const k of Object.keys(set)) set[k](e, 0);
    for (let f = 0; f < 30; f++) frame();
    const map = Buffer.alloc(0x400);
    for (let k = 0; k < 0x400; k++) map[k] = rb(0xD000 + k);
    fs.writeFileSync(path.join(out, `s${s}.map`), map);
    const sx = (v) => (v & 0x8000 ? v - 65536 : v);
    console.log(JSON.stringify({ stop: s, keys: keys.join(''), x: sx(rw(sym.hPX)), y: sx(rw(sym.hPY)), c0: rb(sym.nC0), place: rw(sym.wPlace), b: rw(sym.eB), mix: rb(sym.eMix) }));
  }
})();
