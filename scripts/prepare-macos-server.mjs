import { build } from "esbuild";
import { access, chmod, cp, mkdir, rm, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { resolve } from "node:path";
import { spawnSync } from "node:child_process";

const destination = resolve("dist/NarrasonServer");
const existingRuntimeNode = resolve(homedir(), ".narrason/server/bin/node");
let runtimeNode = process.env.NARRASON_NODE_BINARY ? resolve(process.env.NARRASON_NODE_BINARY) : existingRuntimeNode;
try { await access(runtimeNode); }
catch {
  runtimeNode = process.execPath;
}
const dependencies = spawnSync("otool", ["-L", runtimeNode], { encoding: "utf8" });
if (dependencies.status !== 0) throw new Error("Cannot inspect the packaged Node runtime: " + (dependencies.stderr || dependencies.stdout));
const externalDependencies = dependencies.stdout.split("\n").slice(1)
  .map(line => line.trim().split(" (compatibility version")[0])
  .filter(Boolean)
  .filter(path => !path.startsWith("/System/Library/") && !path.startsWith("/usr/lib/"));
if (externalDependencies.length > 0) {
  throw new Error("The selected Node binary is not self-contained (" + externalDependencies.join(", ") + "). Set NARRASON_NODE_BINARY to a self-contained macOS Node runtime.");
}
const version = spawnSync(runtimeNode, ["--version"], { encoding: "utf8" });
if (version.status !== 0) throw new Error("The packaged Node runtime cannot execute: " + (version.stderr || version.stdout));
await rm(destination, { recursive: true, force: true });
await mkdir(resolve(destination, "dist/node"), { recursive: true });
await mkdir(resolve(destination, "bin"), { recursive: true });
await build({
  entryPoints: ["server/index.ts"],
  outfile: resolve(destination, "dist/node/index.js"),
  bundle: true,
  platform: "node",
  format: "esm",
  target: "node22",
  banner: { js: 'import { createRequire as __createRequire } from "node:module"; const require = __createRequire(import.meta.url);' },
});
await cp("dist/client", resolve(destination, "dist/client"), { recursive: true });
await cp(runtimeNode, resolve(destination, "bin/node"), { dereference: true });
await writeFile(resolve(destination, "package.json"), JSON.stringify({ private: true, type: "module" }));
await writeFile(resolve(destination, ".narrason-server-installation"), "NarrasonServer-v1\n");
await cp("scripts/install-macos-server.mjs", resolve(destination, "install.mjs"));
await writeFile(resolve(destination, "install.command"), '#!/bin/zsh\nset -euo pipefail\ninstaller_root="${0:A:h}"\nexec "$installer_root/bin/node" "$installer_root/install.mjs" "$@"\n');
await chmod(resolve(destination, "install.command"), 0o755);
console.log(destination);
