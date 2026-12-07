// Where the time goes while the game is played: samples the program counter over a scripted walk.
// usage: node tools/playprof.cjs "U:30-250,L:250-310" [frames]      (as tools/walk.cjs)
const fs = require('fs');
const path = require('path');
const BINJGB = process.env.BINJGB || path.join(__dirname, '../../binjgb/out/Wasm');
const Binjgb = require(path.join(BINJGB, 'binjgb.js'));
const root = path.join(__dirname, '..');
(async () => {
  const script = (process.argv[2] || '').split(',').filter(Boolean).map((s) => { const m = /^(\w):(\d+)-(\d+)$/.exec(s); return { k: m[1], a: +m[2], b: +m[3] }; });
  const frames = +(process.argv[3] || 300);
  const rom0 = [];
  for (const line of fs.readFileSync(path.join(root, 'build/gbdoom.sym'), 'utf8').split('\n')) {
    const m = /^([0-9a-f]+):([0-9a-f]+) (\S+)/i.exec(line);
    if (m && parseInt(m[1], 16) === 0 && parseInt(m[2], 16) < 0x4000 && (process.env.LOCALS || !m[3].includes('.'))) rom0.push([parseInt(m[2], 16), m[3]]);
  }
  rom0.sort((a, b) => a[0] - b[0]);
  const where = (pc) => { let lo = 0, hi = rom0.length - 1; while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (rom0[mid][0] <= pc) lo = mid; else hi = mid - 1; } return pc >= 0x4000 ? 'banked' : rom0[lo][1]; };
  const rom = fs.readFileSync(path.join(root, 'build/gbdoom.gbc'));
  const wasm = fs.readFileSync(path.join(BINJGB, 'binjgb.wasm'));
  const m = await Binjgb({ instantiateWasm: (info, done) => { WebAssembly.instantiate(wasm, info).then((r) => done(r.instance)); return {}; } });
  const p = m._malloc(rom.length); m.HEAPU8.set(rom, p);
  const e = m._emulator_new_simple(p, rom.length, 44100, 4096, 0);
  m._emulator_set_default_joypad_callback(e, m._joypad_new());
  const set = { U: m._set_joyp_up, D: m._set_joyp_down, L: m._set_joyp_left, R: m._set_joyp_right, A: m._set_joyp_A, B: m._set_joyp_B };
  const hist = {}; let total = 0;
  const STEP = 41, PER = Math.floor(70224 / STEP);
  for (let f = 0; f < frames; f++) {
    for (const k of Object.keys(set)) set[k](e, script.some((s) => s.k === k && f >= s.a && f <= s.b) ? 1 : 0);
    for (let i = 0; i < PER; i++) {
      m._emulator_run_until_f64(e, m._emulator_get_ticks_f64(e) + STEP);
      if (f >= 30) { const w = where(m._emulator_get_PC(e)); hist[w] = (hist[w] || 0) + 1; total++; }
    }
  }
  console.log(`share of the time, frames 30..${frames}:`);
  for (const [k, n] of Object.entries(hist).sort((a, b) => b[1] - a[1]).slice(0, 22)) console.log(`  ${(100 * n / total).toFixed(1).padStart(5)}%  ${k}`);
})();
