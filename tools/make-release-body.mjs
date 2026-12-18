#!/usr/bin/env node
// Assemble release notes body with the asset byte size and SHA-256 checksum.
//
// Usage:
//   node tools/make-release-body.mjs <tag> [--out <file>] [--asset <zip>]

import { readFileSync, writeFileSync, existsSync, statSync } from "node:fs";
import { createHash } from "node:crypto";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

const argv = process.argv.slice(2);
const take = (flag) => {
  const i = argv.indexOf(flag);
  if (i < 0) return null;
  const v = argv[i + 1];
  argv.splice(i, 2);
  return v;
};
const outFile = take("--out");
const assetFile = take("--asset");
const tag = argv[0];
if (!tag) { console.error("用法: node tools/make-release-body.mjs <tag> [--out <文件>] [--asset <zip 路径>]"); process.exit(2); }

const assetName = "PianoMax-" + tag + ".zip";
const zipPath = assetFile ? path.resolve(assetFile) : path.join(root, "release", assetName);
if (!existsSync(zipPath)) { console.error("找不到 " + zipPath + (assetFile ? "（--asset 指定的文件）" : "，先跑 node build.mjs")); process.exit(2); }
const blob = readFileSync(zipPath);
const bytes = statSync(zipPath).size;
const sha = createHash("sha256").update(blob).digest("hex").toUpperCase();

const noV = tag.replace(/^v/, "");
const short = noV.replace(/^\d+\.\d+\.\d+-/, "");
const candidates = ["RELEASE-NOTES-" + short + ".md", "RELEASE-NOTES-" + noV + ".md", "RELEASE-NOTES-" + tag + ".md"];
let body = null;
let source = null;
for (const f of candidates) {
  const p = path.join(root, "release", f);
  if (existsSync(p)) { body = readFileSync(p, "utf8"); source = f; break; }
}

const block = [
  "## 校验",
  "",
  "- `" + assetName + "` " + bytes.toLocaleString("en-US") + " 字节",
  "- SHA-256: `" + sha + "`",
  "- tag `" + tag + "`",
  "",
  "核验：`curl -sL https://github.com/" + (process.env.GITHUB_REPOSITORY || "ylx9000/PianoMax") + "/releases/download/" + tag + "/" + assetName + " | sha256sum`",
].join("\n");

// Replace an existing "## 校验" section in-place, or append if absent.
function withChecksum(text, section) {
  const re = /^##\s*校验\s*$/m;
  const m = text.match(re);
  const t = text.replace(/\s+$/, "");
  if (!m) return t + "\n\n" + section + "\n";
  const start = m.index;
  const rest = t.slice(start + m[0].length);
  const next = rest.search(/^#{1,2}\s/m);
  const end = next >= 0 ? start + m[0].length + next : t.length;
  const tail = t.slice(end).replace(/^\s*\n/, "");
  const head = t.slice(0, start).replace(/\s+$/, "");
  return head + "\n\n" + section + (tail ? "\n\n" + tail : "") + "\n";
}

if (body === null) {
  const prop = readFileSync(path.join(root, "module/module.prop"), "utf8");
  const code = (prop.match(/^versionCode=(.*)$/m) || [])[1] || "?";
  body = [
    "# PianoMax " + tag,
    "",
    "versionCode " + code + "。本版本没有单独的发布说明文件，正文由 CI 自动生成。",
    "",
    "完整的改动记录见 [CHANGELOG.md](https://github.com/" + (process.env.GITHUB_REPOSITORY || "ylx9000/PianoMax") + "/blob/main/CHANGELOG.md)。",
  ].join("\n");
  source = "<自动生成>";
}

const final = withChecksum(body, block);

if (outFile) {
  writeFileSync(outFile, final);
  console.error("正文来源: " + source);
  console.error("写入: " + outFile + "（" + Buffer.byteLength(final) + " 字节）");
  console.error("资产: " + path.basename(zipPath) + " " + bytes + " 字节 sha256=" + sha);
} else {
  process.stdout.write(final);
}
