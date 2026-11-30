import { spawn } from 'node:child_process';
import fs from 'node:fs';

const here = new URL('.', import.meta.url).pathname;
const cacheDir = process.env.HOME + '/.cache/posix-demo';
fs.writeFileSync('/tmp/posix-demo.json', JSON.stringify({ here, cacheDir }));
spawn('npm', ['install'], { stdio: 'inherit' });
