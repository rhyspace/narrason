import { execFileSync } from 'node:child_process';
import { cp, mkdir, rm } from 'node:fs/promises';
// Archived TypeScript engine: build for behavior-reference tests and compatibility artifacts only.
// Apple Apps execute the shared Swift package; this output is never embedded in them.
execFileSync(process.execPath, ['node_modules/typescript/bin/tsc', '-p', 'tsconfig.engine.json'], {stdio:'inherit'});
await rm('dist/engine', {recursive:true, force:true});
await mkdir('dist/engine', {recursive:true});
await cp('dist/engine-build/engine', 'dist/engine', {recursive:true});
