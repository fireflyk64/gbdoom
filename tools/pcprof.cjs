// Where the time goes, by routine: samples the program counter while the ROM draws given views.
// usage: node tools/pcprof.cjs [-l] [-f] "x,y,heading" ...     (-l: by local label too)
const fs = require('fs');
const path = require('path');
const BINJGB = process.env.BINJGB || path.join(__dirname, '../../binjgb/out/Wasm');
const Binjgb = require(path.join(BINJGB, 'binjgb.js'));
const root = path.join(__dirname, '..');
(async () => {
  const args = process.argv.slice(2);
  const local = args[0] === '-l'; if (local) args.shift();
  const first = args[0] === '-f'; if (first) args.shift();          // -f: the first time at each view (its place is unpacked)
  const sym = {}, rom0 = [];
  for (const line of fs.readFileSync(path.join(root, 'build/gbdoom.sym'), 'utf8').split('\n')) {
    const m = /^([0-9a-f]+):([0-9a-f]+) (\S+)/i.exec(line);
    if (!m) continue;
    sym[m[3]] = parseInt(m[2], 16);
    if (parseInt(m[1], 16) === 0 && parseInt(m[2], 16) < 0x4000 && (local || !m[3].includes('.'))) rom0.push([parseInt(m[2], 16), m[3]]);
  }
  rom0.sort((a, b) => a[0] - b[0]);
  const where = (pc) => { let lo = 0, hi = rom0.length - 1; while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (rom0[mid][0] <= pc) lo = mid; else hi = mid - 1; } return pc >= 0x4000 ? 'banked' : rom0[lo][1]; };
  const rom = fs.readFileSync(path.join(root, 'build/gbdoom.gbc'));
  const wasm = fs.readFileSync(path.join(BINJGB, 'binjgb.wasm'));
  const m = await Binjgb({ instantiateWasm: (info, done) => { WebAssembly.instantiate(wasm, info).then((r) => done(r.instance)); return {}; } });
  const p = m._malloc(rom.length); m.HEAPU8.set(rom, p);
  const e = m._emulator_new_simple(p, rom.length, 44100, 4096, 0);
  m._emulator_set_default_joypad_callback(e, m._joypad_new());
  const rb = (a) => m._emulator_read_mem(e, a);
  const wb = (a, v) => m._emulator_write_mem(e, a, v & 255);
  const step = (t) => m._emulator_run_until_f64(e, m._emulator_get_ticks_f64(e) + t);
  for (let i = 0; i < 20 * 140; i++) step(500);
  const hist = {}; let total = 0;
  const STEP = 41;
  for (const v of args) {
    const [x, y, a] = v.split(',').map(Number);
    for (let pass = 0; pass < 2; pass++) {
      while (rb(sym.wTest) === 1 || rb(sym.wPresent) !== 0) step(500);
      wb(sym.hPX, x); wb(sym.hPX + 1, x >> 8); wb(sym.hPY, y); wb(sym.hPY + 1, y >> 8); wb(sym.wHead, a); wb(sym.wHead + 1, a >> 8);
      wb(sym.wTest, 1);
      let n = 0;
      while (rb(sym.wTest) !== 2 && n < 4e6) {
        step(STEP); n++;
        const ph = rb(sym.wPhase);
        if (pass === (first ? 0 : 1) && ph !== 0 && ph !== 6) { const w = where(m._emulator_get_PC(e)); hist[w] = (hist[w] || 0) + 1; total++; }
      }
    }
  }
  const vb = (n) => (n * STEP / 70224 / args.length).toFixed(2);
  console.log(`${args.length} views; VBlanks a view: ${vb(total)}`);
  for (const [k, n] of Object.entries(hist).sort((a, b) => b[1] - a[1]).slice(0, 28)) console.log(`  ${vb(n).padStart(6)}  ${k}`);
})();
