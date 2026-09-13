import { build } from "esbuild";
import { cp, mkdir, rm, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

const destination = resolve("dist/NarrasonServer");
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
await cp(process.execPath, resolve(destination, "bin/node"), { dereference: true });
await writeFile(resolve(destination, "package.json"), JSON.stringify({ private: true, type: "module" }));
await writeFile(resolve(destination, ".narrason-server-installation"), "NarrasonServer-v1\n");
console.log(destination);
