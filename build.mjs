#!/usr/bin/env node
// Build release/PianoMax-<version>.zip from module/.
// Uses forward-slash entry names and unix 0755 script mode expected by KernelSU.

import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = path.dirname(fileURLToPath(import.meta.url));
const modDir = path.join(root, "module");

const prop = fs.readFileSync(path.join(modDir, "module.prop"), "utf8");
const ver = (prop.match(/^version=(.*)$/m) || [])[1];
if (!ver) { console.error("version not found in module.prop"); process.exit(1); }

const manifest = JSON.parse(fs.readFileSync(path.join(root, "tools/package-files.json"), "utf8"));

// Validate presets.txt before packaging.
{
  const KEYS = ["powersave", "balanced", "performance", "extreme", "overdrive"];
  const raw = fs.readFileSync(path.join(modDir, "presets.txt"), "utf8");
  const rows = raw.split(/\r?\n/).filter(l => l && !l.startsWith("#"));
  if (rows.length !== KEYS.length) throw new Error("presets.txt: expected " + KEYS.length + " rows, got " + rows.length);
  for (const [i, k] of KEYS.entries()) {
    const cols = rows[i].split("\t");
    if (cols[0] !== k) throw new Error("presets.txt row " + i + ": key " + cols[0] + " != " + k);
    if (cols.length !== 10) throw new Error("presets.txt row " + k + ": " + cols.length + " columns, expected 10");
    const [name, c0, c6, gpu, ddr, llcc, tc, ts, zones] = cols.slice(1);
    for (const [label, v] of [["cpu0", c0], ["cpu6", c6], ["gpu", gpu], ["ddr", ddr], ["llcc", llcc], ["tripC", tc], ["tripS", ts]]) {
      if (!/^\d+$/.test(v)) throw new Error("presets.txt row " + k + ": " + label + " is not an integer");
    }
    if (Number(gpu) > 12 || Number(c0) < 556800 || Number(c0) > 3532800 ||
        Number(c6) < 1017600 || Number(c6) > 4320000 || Number(ddr) < 547000 ||
        Number(ddr) > 4761000 || Number(llcc) < 350000 || Number(llcc) > 1211000)
      throw new Error("preset outside supported range: " + k);
    if (Number(c0) >= Number(c6)) throw new Error("presets.txt row " + k + ": cpu0 >= cpu6");
    if (!(Number(tc) >= 85000 && Number(tc) <= 120000)) throw new Error("presets.txt row " + k + ": tripC out of range");
    if (!(Number(ts) >= 45000 && Number(ts) <= 90000)) throw new Error("presets.txt row " + k + ": tripS out of range");
    if (zones !== "kernel" && zones !== "module") throw new Error("presets.txt row " + k + ": zones must be kernel or module");
    if (!name) throw new Error("presets.txt row " + k + ": empty display name");
  }
  console.log("presets.txt: " + rows.length + " rows verified");
}

const goDir = path.join(root, "go-src");
const pmFastPath = path.join(modDir, "bin", "pm-fast");
if (process.env.SKIP_GO_BUILD !== "1" && fs.existsSync(path.join(goDir, "go.mod"))) {
  execFileSync(
    "go",
    ["build", "-trimpath", "-buildvcs=false", "-ldflags=-s -w", "-o", "../module/bin/pm-fast", "."],
    {
      cwd: goDir,
      env: { ...process.env, GOOS: "linux", GOARCH: "arm64", CGO_ENABLED: "0" },
      stdio: "inherit",
    }
  );
}
if (!fs.existsSync(pmFastPath)) {
  throw new Error("missing module/bin/pm-fast (install Go or build it before packaging)");
}
const pmFastBuf = fs.readFileSync(pmFastPath);
if (
  pmFastBuf.length <= 100000 ||
  pmFastBuf[0] !== 0x7f ||
  pmFastBuf[1] !== 0x45 ||
  pmFastBuf[2] !== 0x4c ||
  pmFastBuf[3] !== 0x46 ||
  pmFastBuf.readUInt16LE(18) !== 0xb7
) {
  throw new Error("module/bin/pm-fast is not a valid ARM64 ELF binary");
}

const files = manifest.map(name => ({ name, data: fs.readFileSync(path.join(modDir, name)) }));
files.push({ name: "LICENSE", data: fs.readFileSync(path.join(root, "LICENSE")) });

// Guard against collapsed "$$" in shell scripts (e.g. /proc/$/ or VAR=$).
{
  const SHELL = /\.sh$/;
  const bad = [];
  for (const f of files) {
    if (!SHELL.test(f.name)) continue;
    const text = f.data.toString("utf8");
    text.split(/\r?\n/).forEach((line, i) => {
      if (/\/proc\/\$\//.test(line) || /^\s*[A-Za-z_][A-Za-z0-9_]*=\$($|\s)/.test(line)) {
        bad.push(f.name + ":" + (i + 1) + ": " + line.trim());
      }
    });
  }
  if (bad.length) {
    console.error("FATAL: suspected collapsed $$ in:");
    for (const b of bad) console.error("  " + b);
    process.exit(1);
  }
}

const table = (() => {
  const t = new Int32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c;
  }
  return t;
})();
const crc32 = (b) => {
  let c = -1;
  for (let i = 0; i < b.length; i++) c = table[(c ^ b[i]) & 0xff] ^ (c >>> 8);
  return (c ^ -1) >>> 0;
};

const chunks = [];
const central = [];
let offset = 0;


for (const f of files) {
  const comp = zlib.deflateRawSync(f.data, { level: 9 });
  const crc = crc32(f.data);
  const nb = Buffer.from(f.name, "utf8");

  const lh = Buffer.alloc(30);
  lh.writeUInt32LE(0x04034b50, 0);
  lh.writeUInt16LE(20, 4);
  lh.writeUInt16LE(0x0800, 6);
  lh.writeUInt16LE(8, 8);
  lh.writeUInt32LE(crc, 14);
  lh.writeUInt32LE(comp.length, 18);
  lh.writeUInt32LE(f.data.length, 22);
  lh.writeUInt16LE(nb.length, 26);
  chunks.push(lh, nb, comp);

  const ch = Buffer.alloc(46);
  ch.writeUInt32LE(0x02014b50, 0);
  ch.writeUInt16LE(0x031e, 4);
  ch.writeUInt16LE(20, 6);
  ch.writeUInt16LE(0x0800, 8);
  ch.writeUInt16LE(8, 10);
  ch.writeUInt32LE(crc, 16);
  ch.writeUInt32LE(comp.length, 20);
  ch.writeUInt32LE(f.data.length, 24);
  ch.writeUInt16LE(nb.length, 28);
  ch.writeUInt32LE((((f.name.endsWith(".sh") || f.name === "bin/pm-fast") ? 0o100755 : 0o100644) * 65536) >>> 0, 38);
  ch.writeUInt32LE(offset, 42);
  central.push(ch, nb);

  offset += lh.length + nb.length + comp.length;
};

const cd = Buffer.concat(central);
const end = Buffer.alloc(22);
end.writeUInt32LE(0x06054b50, 0);
end.writeUInt16LE(files.length, 8);
end.writeUInt16LE(files.length, 10);
end.writeUInt32LE(cd.length, 12);
end.writeUInt32LE(offset, 16);

fs.mkdirSync(path.join(root, "release"), { recursive: true });
const blob = Buffer.concat([...chunks, cd, end]);
const out = path.join(root, "release", "PianoMax-" + ver + ".zip");
fs.writeFileSync(out, blob);
fs.writeFileSync(path.join(root, "release", "PianoMax.zip"), blob);
console.log("built " + path.relative(root, out) + " (" + fs.statSync(out).size + " bytes, " + files.length + " entries)");
