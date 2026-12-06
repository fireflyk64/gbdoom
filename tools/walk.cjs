// Play a script of held buttons and print where the player goes: node tools/walk.cjs "U:0-300,L:300-340,..." [frames] [outdir]
const fs = require('fs');
const path = require('path');
const BINJGB = process.env.BINJGB || path.join(__dirname, '../../binjgb/out/Wasm');
const Binjgb = require(path.join(BINJGB, 'binjgb.js'));
const root = path.join(__dirname, '..');
(async () => {
  const script = (process.argv[2] || '').split(',').filter(Boolean).map((s) => { const m = /^(\w):(\d+)-(\d+)$/.exec(s); return { k: m[1], a: +m[2], b: +m[3] }; });
  const frames = +(process.argv[3] || 600), out = process.argv[4];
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
  const rw = (a) => { const v = rb(a) | (rb(a + 1) << 8); return v & 0x8000 ? v - 65536 : v; };
  const set = { U: m._set_joyp_up, D: m._set_joyp_down, L: m._set_joyp_left, R: m._set_joyp_right, A: m._set_joyp_A, B: m._set_joyp_B };
  const fb = m._get_frame_buffer_ptr(e);
  if (out) fs.mkdirSync(out, { recursive: true });
  let lastFrames = 0, drawn = 0;
  for (let f = 0; f < frames; f++) {
    for (const k of Object.keys(set)) set[k](e, script.some((s) => s.k === k && f >= s.a && f <= s.b) ? 1 : 0);
    for (;;) { const ev = m._emulator_run_until_f64(e, m._emulator_get_ticks_f64(e) + 70224 * 4); if (ev & 1) break; }
    const n = rb(sym.wFrames);
    if (n !== lastFrames) { drawn++; lastFrames = n; }
    if (f % 60 === 59) {
      console.log(`frame ${f + 1}: at ${rw(sym.hPX)},${rw(sym.hPY)} angle ${rb(sym.hAngle + 1) << 8 | rb(sym.hAngle)} floor ${rw(sym.wPlayerZ)}  ${drawn} pictures this second`);
      drawn = 0;
      if (out) fs.writeFileSync(path.join(out, `f${String(f + 1).padStart(4, '0')}.rgba`), Buffer.from(m.HEAPU8.subarray(fb, fb + 160 * 144 * 4)));
    }
  }
})();
