#!/usr/bin/env node
// Verify the published tag, complete asset and notes using authenticated GitHub CLI.
import { readFileSync, existsSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { inflateRawSync } from "node:zlib";
import path from "node:path";
import { fileURLToPath } from "node:url";

const REPO = "ylx9000/PianoMax";
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
let fails = 0;
const ok = (m) => console.log("  OK   " + m);
const bad = (m) => { console.log("  FAIL " + m); fails++; };
const warn = (m) => console.log("  WARN " + m);

function gh(...args) {
  return execFileSync("gh", [...args], {cwd:root, maxBuffer:128 * 1024 * 1024});
}
function sha256(buf) { return createHash("sha256").update(buf).digest("hex").toUpperCase(); }

function zipEntries(b) {
  let eocd = -1;
  for (let i = b.length - 22; i >= 0; i--) if (b.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
  if (eocd < 0) throw new Error("no EOCD");
  const n = b.readUInt16LE(eocd + 10);
  let off = b.readUInt32LE(eocd + 16);
  const out = [];
  for (let k = 0; k < n; k++) {
    const method = b.readUInt16LE(off + 10), csize = b.readUInt32LE(off + 20);
    const nlen = b.readUInt16LE(off + 28), elen = b.readUInt16LE(off + 30), clen = b.readUInt16LE(off + 32);
    const lho = b.readUInt32LE(off + 42);
    const name = b.slice(off + 46, off + 46 + nlen).toString("utf8");
    const ds = lho + 30 + b.readUInt16LE(lho + 26) + b.readUInt16LE(lho + 28);
    const raw = b.slice(ds, ds + csize);
    const mode = (b.readUInt32LE(off+38) >>> 16) & 0o777;
    if (mode !== ((name.endsWith(".sh") || name === "bin/pm-fast") ? 0o755 : 0o644)) bad("mode mismatch " + name);
    const data = method === 0 ? raw : inflateRawSync(raw);
    const isArm64Elf = data.length > 100000 &&
      data[0] === 0x7f && data[1] === 0x45 && data[2] === 0x4c && data[3] === 0x46 &&
      data.readUInt16LE(18) === 0xb7;
    out.push({ name, sha: sha256(data), isArm64Elf });
    off += 46 + nlen + elen + clen;
  }
  return out;
}

console.log("== 1. 本地 module.prop ==");
const prop = readFileSync(path.join(root, "module/module.prop"), "utf8");
const ver = (prop.match(/^version=(.*)$/m) || [])[1];
const vcode = (prop.match(/^versionCode=(.*)$/m) || [])[1];
console.log("  version=" + ver + "  versionCode=" + vcode);

console.log("== 2. update.json（KSU 管理器读的就是这个）==");
const localUpdate = readFileSync(path.join(root, "update.json"), "utf8");
const rawUpdate = gh("api", "repos/" + REPO + "/contents/update.json?ref=main", "-H", "Accept: application/vnd.github.raw+json").toString("utf8");
if (localUpdate.trim() === rawUpdate.trim()) ok("本地 update.json == 远端 raw");
else bad("本地 update.json 与远端 raw 不一致");

const upd = JSON.parse(rawUpdate);
if (upd.version === ver) ok("update.json version 与 module.prop 一致"); else bad("version 不一致: " + upd.version + " vs " + ver);
if (String(upd.versionCode) === String(vcode)) ok("versionCode 一致"); else bad("versionCode 不一致: " + upd.versionCode + " vs " + vcode);

console.log("== 3. 下载资产 ==");
const assetName = "PianoMax-" + ver + ".zip";
if (upd.zipUrl !== "https://github.com/" + REPO + "/releases/download/" + ver + "/" + assetName)
  throw new Error("Unexpected update.json asset URL");
const dl = gh("release", "download", ver, "-R", REPO, "--pattern", assetName, "--output", "-");
console.log("  下载 " + dl.length + " 字节  sha256=" + sha256(dl));
const localZip = path.join(root, "release", "PianoMax-" + ver + ".zip");
if (existsSync(localZip)) {
  const lz = readFileSync(localZip);
  if (sha256(lz) === sha256(dl)) ok("下载件 == 本地 release/PianoMax-" + ver + ".zip");
  else bad("本地包与线上资产不同（本地 " + lz.length + " B / " + sha256(lz).slice(0, 16) + "），说明当前工作树有未发布的改动");
} else warn("本地没有 release/PianoMax-" + ver + ".zip，跳过比对");

console.log("== 4. 资产内容 vs tag 树 ==");
const entries = zipEntries(dl);
console.log("  条目数 " + entries.length);
let expected;
try {
  const mf = JSON.parse(execFileSync("git", ["-C", root, "show", ver + ":tools/package-files.json"], { encoding: "utf8" }));
  expected = new Set(mf);
} catch {
  expected = new Set(execFileSync("git", ["-C",root,"ls-tree","-r","--name-only",ver,"--","module/"],{encoding:"utf8"})
    .trim().split("\n").filter(p=>!p.endsWith("/README.txt")).map(p=>p.slice(7)));
}
expected.add("LICENSE");
let diff = [];
for (const e of entries) {
  if (!expected.delete(e.name)) { diff.push(e.name + "(extra or duplicate)"); continue; }
  if (e.name === "bin/pm-fast") {
    if (!e.isArm64Elf) diff.push(e.name + "(invalid ARM64 ELF)");
    continue;
  }
  try {
    const g = execFileSync("git", ["-C", root, "show", ver + ":" + (e.name === "LICENSE" ? "" : "module/") + e.name], { maxBuffer: 64 * 1024 * 1024 });
    if (sha256(g) !== e.sha) diff.push(e.name);
  } catch { diff.push(e.name + "(missing)"); }
}
diff.push(...expected);
if (diff.length === 0) ok("下载件与 tag " + ver + " 的 module/ 树逐字节相同");
else bad("与 tag 树不一致的文件: " + diff.join(", "));

console.log("== 5. tag 指向 ==");
const lsAll = execFileSync("git", ["-C", root, "ls-remote", "origin", "refs/tags/" + ver, "refs/tags/" + ver + "^{}"], { encoding: "utf8" }).trim().split(/\r?\n/);
const peeled = lsAll.find((l) => l.includes("^{}"));
const remoteTag = (peeled || lsAll[0] || "").split(/\t/)[0].trim();
const localTag = execFileSync("git", ["-C", root, "rev-parse", ver + "^{}"], { encoding: "utf8" }).trim();
const head = execFileSync("git", ["-C", root, "rev-parse", "HEAD"], { encoding: "utf8" }).trim();
console.log("  remote=" + remoteTag.slice(0, 7) + "  local=" + localTag.slice(0, 7) + "  HEAD=" + head.slice(0, 7));
if (remoteTag === localTag) ok("远端 tag == 本地 tag"); else bad("远端 tag " + remoteTag.slice(0, 7) + " != 本地 " + localTag.slice(0, 7));

if (localTag === head) ok("tag 指向 HEAD");
else {
  const changes = execFileSync("git",["-C",root,"diff","--name-only",localTag,head,"--","module/","LICENSE"],{encoding:"utf8"}).trim();
  if (changes) bad("tag 之后有变更 " + changes);
}

console.log("== 6. Release 正文自洽 ==");
const page = gh("release", "view", ver, "-R", REPO, "--json", "body", "--jq", ".body").toString("utf8");
if (page === null) warn("取不到 Release 正文，跳过（匿名 API 限流时可忽略）");
else {
  if (page.includes("PianoMax-" + ver + ".zip")) ok("正文提到正确的资产名");
  else bad("正文里没有出现 PianoMax-" + ver + ".zip");
  const m = page.match(/([0-9,]+)\s*字节/);
  if (m && m[1].replace(/,/g, "") === String(dl.length)) ok("正文字节数与实际一致（" + dl.length + "）");
  else if (!m) bad("正文字节数缺失");
  else if (m) bad("正文字节数 " + m[1] + " != 实际 " + dl.length);
  const h = page.match(/SHA-256[:：]\s*`?([0-9A-Fa-f]{64})`?/);
  if (h && h[1].toUpperCase() === sha256(dl)) ok("正文 sha256 与实际一致");
  else if (h) bad("正文 sha256 " + h[1].slice(0, 16) + " != 实际 " + sha256(dl).slice(0, 16));
  else bad("正文里没找到 SHA-256 行");
}

console.log("");
if (fails === 0) { console.log("全部通过。"); process.exit(0); }
console.log(fails + " 项不一致。");
process.exit(1);
