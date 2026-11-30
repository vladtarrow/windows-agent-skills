# port-to-windows gotchas

**Measured** entries were reproduced on Windows 10 22H2 with Node 18.18, Python 3.12 and Git for Windows 2.26 (`tests/port.Tests.ps1` repeats them). **Documented** entries come from release notes or official docs.

## Checkout

- **Names Windows cannot hold** (`aux.js`, `con.ts`, `a:b.md`, `file?.txt`, names ending in a dot or space) make `git clone` fail on Windows. Git for Windows refuses them with `error: Invalid path 'aux.c'` (Measured, `core.protectNTFS` default). Rename them on a Unix machine, or with `git mv` in the index.
- **Case-only duplicates** (`README.md` and `readme.md`, `Docs/` and `docs/`) collapse into one file, and `git status` never comes clean.
- **Symlinks** become small text files containing the target path (`core.symlinks=false` is the default). Replace them with real files, a build-time copy, or a junction created by a setup script.
- **Long paths**: git skips files over 260 characters and exits 0 unless `core.longpaths=true` (Measured; see `windows-paths-files`).

## Line endings

- Git for Windows sets `core.autocrlf=true` in its system config (Measured). Without `.gitattributes`, a clone on Windows gets CRLF working files (Measured: a fresh `git clone -c core.autocrlf=true` checked out `run.sh` with CRLF, and with `* text=auto eol=lf` it was LF).
- A CRLF `run.sh` works in Git Bash (Measured) but fails on Linux, in WSL and in Docker with `$'\r': command not found` (Documented; the Linux CI job of this repository checks it). This is why "works on my Windows machine" scripts break in containers.
- Batch files with LF endings can break `goto` and labels. Keep `*.bat` and `*.cmd` as CRLF.
- After adding `.gitattributes`, run `git add --renormalize .` once and commit.

## npm scripts

- npm runs scripts with `cmd.exe` on Windows (Documented: the npm `script-shell` config). Measured from PowerShell: `rm -rf dist` gives `'rm' is not recognized as an internal or external command`, and `NODE_ENV=production node x` gives `'NODE_ENV' is not recognized ...`.
- The same scripts "work" from Git Bash, because cmd inherits Git's `usr\bin` on PATH (Measured).
- cmd.exe does not treat `'` as a quote, so `eslint 'src/**/*.js'` passes the quotes to eslint, which then matches nothing.
- In cmd, `a & b` runs `a`, then `b`; it does not start them in parallel.
- Setting `npm config set script-shell` to Git Bash changes every project on that machine for that user. Prefer fixing the scripts.
- The `node -e "require('fs')..."` replacements in SKILL.md were run through `npm run` from PowerShell (Measured).

## Node.js

- `new URL('.', import.meta.url).pathname` is `/C:/Users/...` on Windows: the leading slash breaks `fs` calls (Measured). Use `fileURLToPath`.
- `await import('C:\\x\\mod.mjs')` fails with `ERR_UNSUPPORTED_ESM_URL_SCHEME` (Measured). Use `import(pathToFileURL(p).href)`.
- `spawn('npx', ...)` gives `ENOENT` (Measured). `spawn('npx.cmd', ...)` without `shell: true` throws `EINVAL` on Node 18.20.2 and 20.12.2 and later (Documented, CVE-2024-27980; the Windows CI job checks it on Node 22).
- `process.kill(pid, 'SIGTERM')` on Windows ends the process at once: its `process.on('SIGTERM')` handler does not run (Measured). Children survive. Ctrl+C in a console does deliver `SIGINT`.
- `fs.watch` with `{ recursive: true }` works on Windows and macOS, and on Linux only from Node 20 (Documented).
- `os.EOL` is `\r\n` on Windows. Don't use it for files that must be byte-identical across platforms.
- Case-sensitive imports: `import './Utils.js'` for `utils.js` works on Windows and macOS and fails on Linux.

## Python

Measured on Windows with Python 3.12:
- `import fcntl` raises `ModuleNotFoundError`, and `signal.SIGKILL` raises `AttributeError`.
- `os.rename(a, b)` raises `FileExistsError` when `b` exists. `os.replace` works.
- Reopening a `NamedTemporaryFile()` by name while it is open raises `PermissionError`.
- `shutil.rmtree` on a tree with a read-only file raises `PermissionError`.
- `asyncio.get_event_loop().add_signal_handler(...)` raises `NotImplementedError`.
- `open()` without `encoding=` uses the ANSI code page (`cp1251` here, `cp1252` on US and Western European systems).

Documented:
- `multiprocessing` starts workers with spawn on Windows, so module top-level code runs again in every worker. Guard it with `if __name__ == "__main__":`.
- `subprocess.run("...", shell=True)` uses `cmd.exe`: pipes to `grep`, `$VAR` and `2>/dev/null` do not work.
- `select.select()` works only with sockets on Windows.
- Console entry points (`[project.scripts]`) become `.exe` launchers in `Scripts\` on Windows, not `bin/`.

## CI

- The default shell on `windows-latest` is `pwsh` (Documented: GitHub Actions). `shell: bash` gives Git Bash, `shell: powershell` gives Windows PowerShell 5.1, and `shell: cmd` gives cmd.exe.
- GitHub's Windows runners typically put `TEMP` under an 8.3 path such as `C:\Users\RUNNER~1\AppData\Local\Temp`. Tests that compare paths need to normalize them (see `windows-paths-files`).
- One Windows job without `PYTHONUTF8` catches forgotten `encoding=`, because the runner's ANSI code page is a legacy one (1252 on the English images).
