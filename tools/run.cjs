// Run the ROM headless in binjgb and put the player at given views.
// usage: node tools/run.cjs OUTDIR "x,y,angle" ["x,y,angle" ...]
//   per view i: OUTDIR/v<i>.ram (cart RAM $A000-$BFFF after the frame), v<i>.rgba (the screen, 160x144), and a line of JSON
const fs = require('fs');
const path = require('path');
const BINJGB = process.env.BINJGB || path.join(__dirname, '../../binjgb/out/Wasm');
const Binjgb = require(path.join(BINJGB, 'binjgb.js'));
const root = path.join(__dirname, '..');

function symbols(file) {
  const out = {};
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const m = /^([0-9a-f]+):([0-9a-f]+) (\S+)/i.exec(line);
    if (m) out[m[3]] = parseInt(m[2], 16);
  }
  return out;
}

(async () => {
  const outDir = process.argv[2];
  const views = process.argv.slice(3).map((s) => s.split(',').map(Number));
  fs.mkdirSync(outDir, { recursive: true });
  const sym = symbols(path.join(root, 'build/gbdoom.sym'));
  const rom = fs.readFileSync(process.env.ROM || path.join(root, 'build/gbdoom.gbc'));
  const wasm = fs.readFileSync(path.join(BINJGB, 'binjgb.wasm'));
  const m = await Binjgb({
    instantiateWasm: (info, done) => { WebAssembly.instantiate(wasm, info).then((r) => done(r.instance)); return {}; },
  });
  const romPtr = m._malloc(rom.length);
  m.HEAPU8.set(rom, romPtr);
  const e = m._emulator_new_simple(romPtr, rom.length, 44100, 4096, 0);
  if (!e) throw new Error('emulator_new failed');
  const joy = m._joypad_new();
  m._emulator_set_default_joypad_callback(e, joy);
  const rb = (a) => m._emulator_read_mem(e, a);
  const wb = (a, v) => m._emulator_write_mem(e, a, v & 255);
  const fb = m._get_frame_buffer_ptr(e);
  const frame = () => { for (;;) { const ev = m._emulator_run_until_f64(e, m._emulator_get_ticks_f64(e) + 70224 * 4); if (ev & 1) break; } };
  for (let i = 0; i < 20; i++) frame();
  let i = 0;
  for (const [x, y, a] of views) {
    while (rb(sym.wTest) === 1) frame();
    wb(sym.hPX, x); wb(sym.hPX + 1, x >> 8); wb(sym.hPY, y); wb(sym.hPY + 1, y >> 8);
    wb(sym.hAngle, a); wb(sym.hAngle + 1, a >> 8);
    wb(sym.wTest, 1);
    let n = 0;
    while (rb(sym.wTest) !== 2 && n < 600) { frame(); n++; }
    let p = 0;
    while (rb(sym.wPresent) !== 0 && p < 60) { frame(); p++; }
    frame(); frame();
    const ram = Buffer.alloc(0x2000);
    for (let k = 0; k < 0x2000; k++) ram[k] = rb(0xA000 + k);
    fs.writeFileSync(path.join(outDir, `v${i}.ram`), ram);
    fs.writeFileSync(path.join(outDir, `v${i}.rgba`), Buffer.from(m.HEAPU8.subarray(fb, fb + 160 * 144 * 4)));
    console.log(JSON.stringify({ view: i, x, y, a, frames: n, present: p, dyn: rb(sym.wDynCount), open: rb(sym.hOpen) }));
    i++;
  }
})();
