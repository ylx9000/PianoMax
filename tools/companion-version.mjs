import { createHash } from "node:crypto";

// By default the app follows the module. Reusing an older signed app requires
// pinning its exact version and file hash together in module.prop.
export function companionVersion(prop, apk) {
  function field(key) {
    const values = prop.split(/\r?\n/).filter(line => line.startsWith(key + "="));
    if (values.length > 1) throw new Error("Duplicate module.prop field " + key);
    return values[0]?.slice(key.length + 1);
  }
  const moduleCode = field("versionCode");
  const moduleName = field("version")?.replace(/^v/, "");
  if (!/^[1-9]\d*$/.test(moduleCode) || !moduleName) throw new Error("Invalid module version");
  const code = field("companionVersionCode");
  const name = field("companionVersionName");
  const digest = field("companionSha256");
  if ([code, name, digest].every(value => value === undefined)) {
    return { code: moduleCode, name: moduleName };
  }
  if (!name || !/^[1-9]\d*$/.test(code) || Number(code) >= Number(moduleCode)) {
    throw new Error("Invalid pinned companion version");
  }
  if (createHash("sha256").update(apk).digest("hex") !== digest) {
    throw new Error("manager.apk does not match companionSha256");
  }
  return { code, name };
}
