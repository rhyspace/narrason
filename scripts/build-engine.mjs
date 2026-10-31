import { execFileSync } from 'node:child_process';
import { cp, mkdir, rm } from 'node:fs/promises';
// The only production TypeScript target is the private App engine.
execFileSync(process.execPath, ['node_modules/typescript/bin/tsc', '-p', 'tsconfig.engine.json'], {stdio:'inherit'});
await rm('dist/engine', {recursive:true, force:true});
await mkdir('dist/engine', {recursive:true});
await cp('dist/engine-build/engine', 'dist/engine', {recursive:true});
