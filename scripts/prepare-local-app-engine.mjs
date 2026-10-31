import { build } from 'esbuild';
import { mkdir, copyFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { execFileSync } from 'node:child_process';
const destination = resolve(process.argv[2]);
await mkdir(destination, { recursive: true });
// Build-time source only. The distributed App uses its own copied runtime.
const runtime = process.env.NARRASON_NODE_BINARY || process.execPath;
const deps = execFileSync('/usr/bin/otool', ['-L', runtime], { encoding: 'utf8' }).split('\n').slice(1).map(x => x.trim().split(' (compatibility')[0]).filter(Boolean);
if (deps.some(x => !x.startsWith('/usr/lib/') && !x.startsWith('/System/Library/'))) throw Error('Node runtime must be self-contained');
await copyFile(runtime, resolve(destination, 'node'));
const bundle = await build({entryPoints:['clients/macos/NarrasonLocal/Engine/main.ts'], outfile:resolve(destination,'engine.mjs'), bundle:true, metafile:true, platform:'node', format:'esm', target:'node22', banner:{js:'import { createRequire } from "node:module"; const require = createRequire(import.meta.url);'}});
if (Object.keys(bundle.metafile.inputs).some(path => /^(server|clients\/obsidian)\//.test(path))) {
  throw Error('The App engine must not import the retired service or Obsidian');
}
const entitlements = resolve(destination, 'inherit.plist');
await writeFile(entitlements, '<?xml version="1.0"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>com.apple.security.app-sandbox</key><true/><key>com.apple.security.inherit</key><true/></dict></plist>');
execFileSync('/usr/bin/codesign', ['--force','--sign','-','--entitlements',entitlements,resolve(destination,'node')]);
