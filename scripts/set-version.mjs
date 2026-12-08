// Usage: node scripts/set-version.mjs 1.2.3  — writes the version everywhere it lives.
import { readFileSync, writeFileSync } from "node:fs";

const v = (process.argv[2] || "").replace(/^v/, "");
if (!/^\d+\.\d+\.\d+$/.test(v)) {
  console.error("Version must look like 1.2.3 (got: " + process.argv[2] + ")");
  process.exit(1);
}
const json = (f, fn) => { const o = JSON.parse(readFileSync(f, "utf8")); fn(o); writeFileSync(f, JSON.stringify(o, null, 2) + "\n"); };
json("package.json", (o) => { o.version = v; });
json("src-tauri/tauri.conf.json", (o) => { o.version = v; });
const cargo = readFileSync("src-tauri/Cargo.toml", "utf8");
const next = cargo.replace(/^version = "[^"]*"/m, `version = "${v}"`);
if (next === cargo && !cargo.includes(`version = "${v}"`)) { console.error("Cargo.toml version line not found"); process.exit(1); }
writeFileSync("src-tauri/Cargo.toml", next);
console.log("version -> " + v);
