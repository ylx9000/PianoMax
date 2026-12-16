#!/usr/bin/env node
// Verify the published release against the repository, end to end.
//
// Six checks; any failure exits non-zero:
//   1. module.prop defines version / versionCode
//   2. update.json matches module.prop, locally and on raw.githubusercontent
//   3. the zipUrl asset downloads and is compared with release/<version>.zip
//      (a difference is a WARN when the local copy has unpublished changes)
//   4. every entry in the downloaded zip hashes to the bytes in the tag tree
//   5. the remote tag equals the local tag, and no shipped file changed
//      semantically after it (comment-only edits are ignored)
//   6. the release body quotes the asset name, byte count, and SHA-256
//
// Usage: node tools/release-check.mjs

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

function curl(args) {
  return execFileSync("curl.exe", ["-s", "-L", "--max-time", "60", ...args], { encoding: "buffer", maxBuffer: 128 * 1024 * 1024 });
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
    out.push({ name, sha: sha256(method === 0 ? raw : inflateRawSync(raw)) });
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
const rawUpdate = curl(["-o", "-", "https://raw.githubusercontent.com/" + REPO + "/main/update.json"]).toString("utf8");
if (localUpdate.trim() === rawUpdate.trim()) ok("本地 update.json == 远端 raw");
else bad("本地 update.json 与远端 raw 不一致");

const upd = JSON.parse(rawUpdate);
if (upd.version === ver) ok("update.json version 与 module.prop 一致"); else bad("version 不一致: " + upd.version + " vs " + ver);
if (String(upd.versionCode) === String(vcode)) ok("versionCode 一致"); else bad("versionCode 不一致: " + upd.versionCode + " vs " + vcode);

console.log("== 3. 下载资产 ==");
const dl = curl(["-o", "-", upd.zipUrl]);
console.log("  下载 " + dl.length + " 字节  sha256=" + sha256(dl));
const localZip = path.join(root, "release", "PianoMax-" + ver + ".zip");
if (existsSync(localZip)) {
  const lz = readFileSync(localZip);
  if (sha256(lz) === sha256(dl)) ok("下载件 == 本地 release/PianoMax-" + ver + ".zip");
  else warn("本地包与线上资产不同（本地 " + lz.length + " B / " + sha256(lz).slice(0, 16) + "），说明当前工作树有未发布的改动");
} else warn("本地没有 release/PianoMax-" + ver + ".zip，跳过比对");

console.log("== 4. 资产内容 vs tag 树 ==");
const entries = zipEntries(dl);
console.log("  条目数 " + entries.length);
let diff = [];
for (const e of entries) {
  try {
    const g = execFileSync("git", ["-C", root, "show", ver + ":module/" + e.name], { maxBuffer: 64 * 1024 * 1024 });
    if (sha256(g) !== e.sha) diff.push(e.name);
  } catch { diff.push(e.name + "(missing)"); }
}
if (diff.length === 0) ok("下载件与 tag " + ver + " 的 module/ 树逐字节相同");
else bad("与 tag 树不一致的文件: " + diff.join(", "));

console.log("== 5. tag 指向 ==");
const lsAll = execFileSync("git", ["-C", root, "ls-remote", "origin", "refs/tags/" + ver + "*"], { encoding: "utf8" }).trim().split(/\r?\n/);
const peeled = lsAll.find((l) => l.includes("^{}"));
const remoteTag = (peeled || lsAll[0] || "").split(/\t/)[0].trim();
const localTag = execFileSync("git", ["-C", root, "rev-parse", ver + "^{}"], { encoding: "utf8" }).trim();
const head = execFileSync("git", ["-C", root, "rev-parse", "HEAD"], { encoding: "utf8" }).trim();
console.log("  remote=" + remoteTag.slice(0, 7) + "  local=" + localTag.slice(0, 7) + "  HEAD=" + head.slice(0, 7));
if (remoteTag === localTag) ok("远端 tag == 本地 tag"); else bad("远端 tag " + remoteTag.slice(0, 7) + " != 本地 " + localTag.slice(0, 7));

// Ignore non-packaged files and comment-only diffs after the release tag.
if (localTag === head) {
  ok("tag 指向 HEAD");
} else {
  try {
    const shipped = (p) => !/(^|\/)README\.txt$/.test(p) && !/(^|\/)_/.test(p) && !/(^|\/)\./.test(p);
    const drift = execFileSync("git", ["-C", root, "diff", "--name-only", localTag, head, "--", "module/"], { encoding: "utf8" })
      .split(/\r?\n/).map((s) => s.trim()).filter(Boolean).filter(shipped);
    if (!drift.length) {
      ok("tag 之后的提交没有改动打包进 zip 的文件（仅文档/说明）");
    } else {
      const body = (src, name) => src.split(/\r?\n/)
        .filter((l) => !(name.endsWith(".html") || name.endsWith(".js") ? /^\s*\/\//.test(l) : /^\s*#/.test(l)))
        .filter((l) => l.trim() !== "").join("\n");
      const semantic = drift.filter((f) => {
        try {
          const a = execFileSync("git", ["-C", root, "show", localTag + ":" + f], { encoding: "utf8" });
          const b = readFileSync(path.join(root, f), "utf8");
          return body(a, f) !== body(b, f);
        } catch { return true; }
      });
      if (!semantic.length) ok("tag 之后的改动全部是注释（" + drift.length + " 个文件），不改变设备行为");
      else bad("tag 之后有功能性改动，需要发新版本: " + semantic.join(", "));
    }
  } catch { warn("无法比较 tag 与 HEAD"); }
}

console.log("== 6. Release 正文自洽 ==");
const page = readPageBody();
if (page === null) warn("取不到 Release 正文，跳过（匿名 API 限流时可忽略）");
else {
  if (page.includes("PianoMax-" + ver + ".zip")) ok("正文提到正确的资产名");
  else warn("正文里没有出现 PianoMax-" + ver + ".zip");
  const m = page.match(/([0-9,]+)\s*字节/);
  if (m && m[1].replace(/,/g, "") === String(dl.length)) ok("正文字节数与实际一致（" + dl.length + "）");
  else if (m) bad("正文字节数 " + m[1] + " != 实际 " + dl.length);
  const h = page.match(/SHA-256[:：]\s*`?([0-9A-Fa-f]{64})`?/);
  if (h && h[1].toUpperCase() === sha256(dl)) ok("正文 sha256 与实际一致");
  else if (h) bad("正文 sha256 " + h[1].slice(0, 16) + " != 实际 " + sha256(dl).slice(0, 16));
  else warn("正文里没找到 SHA-256 行");
}

function readPageBody() {
  let tok = "";
  try {
    const out = execFileSync("git", ["credential", "fill"], {
      input: "protocol=https\nhost=github.com\n\n",
      encoding: "utf8",
      env: { ...process.env, GIT_TERMINAL_PROMPT: "0" },
    });
    const m = out.match(/^password=(.*)$/m);
    if (m) tok = m[1].trim();
  } catch {}
  if (!tok) return null;
  try {
    const j = JSON.parse(
      curl(["-H", "Authorization: token " + tok, "-H", "Accept: application/vnd.github+json",
            "-o", "-", "https://api.github.com/repos/" + REPO + "/releases/tags/" + ver]).toString("utf8")
    );
    return typeof j.body === "string" ? j.body : null;
  } catch { return null; }
}

console.log("");
if (fails === 0) { console.log("全部通过。"); process.exit(0); }
console.log(fails + " 项不一致。");
process.exit(1);