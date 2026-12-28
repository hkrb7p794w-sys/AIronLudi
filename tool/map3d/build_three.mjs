import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const versions = ['three@0.188.0', 'esbuild@0.28.2'];
const target = fileURLToPath(new URL('../../assets/map3d/three.js', import.meta.url));
const folder = mkdtempSync(join(tmpdir(), 'aironquads-three-'));
const windows = process.platform === 'win32';

try {
  execFileSync(windows ? 'npm.cmd' : 'npm', ['install', '--no-save', '--no-audit', '--no-fund', ...versions], { cwd: folder, stdio: 'inherit', shell: windows });
  createRequire(join(folder, 'package.json'))('esbuild').buildSync({
    stdin: { contents: "export * from 'three';", resolveDir: folder, loader: 'js' },
    bundle: true,
    minify: true,
    format: 'iife',
    globalName: 'THREE',
    legalComments: 'inline',
    outfile: target,
  });
} finally {
  rmSync(folder, { recursive: true, force: true });
}
