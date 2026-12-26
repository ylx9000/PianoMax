#!/usr/bin/env node
// Cross-platform reproducible APK builder for apk-src/ -> module/manager.apk.
//
// Usage:
//   node tools/build-apk.mjs --verify-only   # compile apk-src/ in a temp dir (no keystore required)
//   node tools/build-apk.mjs                 # compile, align, sign & verify module/manager.apk
//
// Signing environment variables (never hardcoded):
//   PM_KEYSTORE       path to JKS/PKCS12 keystore (default: ~/.pianomax-signing/pianomax.jks)
//   PM_KEY_ALIAS      key alias (default: pianomax)
//   PM_KEYSTORE_PASS  keystore password (required when signing)
//   PM_KEY_PASS       key password (defaults to PM_KEYSTORE_PASS)

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const apkSrc = path.join(root, "apk-src");
const outApk = path.join(root, "module", "manager.apk");
const verifyOnly = process.argv.includes("--verify-only");
const isWin = process.platform === "win32";
const exe = (name) => (isWin ? name + ".exe" : name);
const bat = (name) => (isWin ? name + ".bat" : name);

function findSdkRoot() {
  const cands = [
    process.env.ANDROID_HOME,
    process.env.ANDROID_SDK_ROOT,
    isWin && process.env.LOCALAPPDATA ? path.join(process.env.LOCALAPPDATA, "Android", "Sdk") : null,
    path.join(os.homedir(), "Android", "Sdk"),
    "/usr/local/lib/android/sdk",
    "/opt/android-sdk",
  ].filter(Boolean);
  for (const c of cands) {
    if (fs.existsSync(path.join(c, "build-tools")) && fs.existsSync(path.join(c, "platforms"))) {
      return c;
    }
  }
  return null;
}

function parseVer(name) {
  return name.replace(/^android-/, "").split(".").map((x) => parseInt(x, 10) || 0);
}
function cmpVerDesc(a, b) {
  const pa = parseVer(a), pb = parseVer(b);
  const n = Math.max(pa.length, pb.length);
  for (let i = 0; i < n; i++) {
    const d = (pb[i] || 0) - (pa[i] || 0);
    if (d !== 0) return d;
  }
  return b.localeCompare(a);
}

function pickBuildTools(sdk) {
  const dir = path.join(sdk, "build-tools");
  const list = fs.readdirSync(dir).filter((n) => fs.existsSync(path.join(dir, n, exe("aapt2"))));
  if (!list.length) throw new Error("No Android build-tools with aapt2 found under " + dir);
  const preferred = list.filter((n) => !n.includes("-rc") && (parseVer(n)[0] >= 34 && parseVer(n)[0] <= 36));
  const pool = preferred.length ? preferred : list;
  pool.sort(cmpVerDesc);
  return path.join(dir, pool[0]);
}

function pickAndroidJar(sdk) {
  const dir = path.join(sdk, "platforms");
  const list = fs.readdirSync(dir).filter((n) => fs.existsSync(path.join(dir, n, "android.jar")));
  if (!list.length) throw new Error("No Android platform android.jar found under " + dir);
  const stable = list.filter((n) => {
    const maj = parseVer(n)[0];
    return maj >= 34 && maj <= 36;
  });
  const pool = stable.length ? stable : list;
  pool.sort(cmpVerDesc);
  return path.join(dir, pool[0], "android.jar");
}

function walkFiles(dir, ext) {
  const out = [];
  if (!fs.existsSync(dir)) return out;
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const fp = path.join(dir, ent.name);
    if (ent.isDirectory()) out.push(...walkFiles(fp, ext));
    else if (ent.name.endsWith(ext)) out.push(fp);
  }
  return out.sort();
}

function addDexToZip(zipPath, dexPath) {
  const py = process.env.PYTHON || (isWin ? "python" : "python3");
  const script = [
    "import sys, zipfile",
    "with zipfile.ZipFile(sys.argv[1], 'a', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:",
    "    z.write(sys.argv[2], 'classes.dex')",
  ].join("\n");
  execFileSync(py, ["-c", script, zipPath, dexPath], { stdio: "inherit" });
}

function runTool(cmd, args, opts = {}) {
  const useShell = isWin && cmd.toLowerCase().endsWith(".bat");
  execFileSync(cmd, args, { stdio: "inherit", shell: useShell, ...opts });
}

const sdk = findSdkRoot();
if (!sdk) {
  console.error("Android SDK not found (set ANDROID_HOME or ANDROID_SDK_ROOT).");
  process.exit(1);
}
const bt = pickBuildTools(sdk);
const jar = pickAndroidJar(sdk);
const aapt2 = path.join(bt, exe("aapt2"));
const zipalign = path.join(bt, exe("zipalign"));
const d8 = path.join(bt, bat("d8"));
const apksigner = path.join(bt, bat("apksigner"));

const work = fs.mkdtempSync(path.join(os.tmpdir(), "pm-apk-build-"));
try {
  const genDir = path.join(work, "gen");
  const classesDir = path.join(work, "classes");
  const dexDir = path.join(work, "dex");
  fs.mkdirSync(genDir, { recursive: true });
  fs.mkdirSync(classesDir, { recursive: true });
  fs.mkdirSync(dexDir, { recursive: true });

  console.log(`SDK: ${sdk}`);
  console.log(`build-tools: ${path.basename(bt)} | platform: ${path.basename(path.dirname(jar))}`);

  const resZip = path.join(work, "res.zip");
  const unsignedApk = path.join(work, "unsigned.apk");
  const alignedApk = path.join(work, "aligned.apk");

  runTool(aapt2, ["compile", "--dir", path.join(apkSrc, "res"), "-o", resZip]);
  runTool(aapt2, [
    "link",
    "-o", unsignedApk,
    "-I", jar,
    "--manifest", path.join(apkSrc, "AndroidManifest.xml"),
    "--java", genDir,
    "--auto-add-overlay",
    resZip,
  ]);

  const javaFiles = [...walkFiles(path.join(apkSrc, "src"), ".java"), ...walkFiles(genDir, ".java")];
  if (!javaFiles.length) throw new Error("No Java sources found");
  runTool("javac", ["-encoding", "UTF-8", "--release", "11", "-cp", jar, "-d", classesDir, ...javaFiles]);

  const classFiles = walkFiles(classesDir, ".class");
  if (!classFiles.length) throw new Error("No compiled .class files found");
  runTool(d8, ["--release", "--min-api", "28", "--lib", jar, "--output", dexDir, ...classFiles]);

  const dexFile = path.join(dexDir, "classes.dex");
  if (!fs.existsSync(dexFile)) throw new Error("d8 did not produce classes.dex");
  addDexToZip(unsignedApk, dexFile);

  runTool(zipalign, ["-f", "4", unsignedApk, alignedApk]);

  if (verifyOnly) {
    const manifest = fs.readFileSync(path.join(apkSrc, "AndroidManifest.xml"), "utf8");
    const vc = (manifest.match(/android:versionCode="([^"]+)"/) || [])[1];
    const vn = (manifest.match(/android:versionName="([^"]+)"/) || [])[1];
    console.log(`OK: apk-src compiled cleanly (${fs.statSync(alignedApk).size} bytes, versionCode=${vc}, versionName=${vn})`);
  } else {
    const ks = process.env.PM_KEYSTORE || path.join(os.homedir(), ".pianomax-signing", "pianomax.jks");
    const alias = process.env.PM_KEY_ALIAS || "pianomax";
    const ksPass = process.env.PM_KEYSTORE_PASS || "";
    const keyPass = process.env.PM_KEY_PASS || ksPass;
    if (!fs.existsSync(ks)) {
      throw new Error(`Keystore not found: ${ks} (set PM_KEYSTORE env var)`);
    }
    if (!ksPass) {
      throw new Error("Missing PM_KEYSTORE_PASS env var");
    }
    const tmpSigned = path.join(work, "signed.apk");
    const signEnv = { ...process.env, PM_KEYSTORE_PASS: ksPass, PM_KEY_PASS: keyPass };
    runTool(apksigner, [
      "sign",
      "--ks", ks,
      "--ks-key-alias", alias,
      "--ks-pass", "env:PM_KEYSTORE_PASS",
      "--key-pass", "env:PM_KEY_PASS",
      "--out", tmpSigned,
      alignedApk,
    ], { env: signEnv });
    fs.copyFileSync(tmpSigned, outApk);
    const certOut = execFileSync(apksigner, ["verify", "--print-certs", outApk], {
      encoding: "utf8",
      shell: isWin && apksigner.toLowerCase().endsWith(".bat"),
    });
    for (const line of certOut.split(/\r?\n/)) {
      if (line.includes("SHA-256 digest") || line.includes("DN:")) console.log(line.trim());
    }
    const badging = execFileSync(aapt2, ["dump", "badging", outApk], { encoding: "utf8" });
    const pkgLine = badging.split(/\r?\n/).find((l) => l.startsWith("package:"));
    if (pkgLine) console.log(pkgLine);
    console.log(`Built ${path.relative(root, outApk)} (${fs.statSync(outApk).size} bytes)`);
  }
} finally {
  fs.rmSync(work, { recursive: true, force: true });
}
