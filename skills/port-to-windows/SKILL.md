---
name: port-to-windows
description: "Use when making a repository build, test and run natively on Windows without WSL: npm scripts that use rm -rf, cp, mkdir -p, export or VAR=value, single quotes or a background &; bash-only scripts and Makefiles; hard-coded /tmp or HOME; new URL(import.meta.url).pathname; spawn('npm') ENOENT or EINVAL; fork, fcntl, SIGKILL and other Unix-only Python, Go or Rust APIs; open() without encoding; CRLF breaking shell scripts; file names Windows cannot check out; or CI with no windows-latest job. Scans the repo for POSIX assumptions with file:line and a fix for each, then guides the replacements and adds a Windows CI job."
license: MIT
---

# Port a repository to native Windows

## Workflow

1. **Scan (read-only):**
   ```powershell
   & <this-skill>/scripts/Find-PosixAssumptions.ps1 -Path .
   ```
   Each finding has a severity (`error` will fail on Windows, `warn` will probably fail, `info` needs a look), a rule id, `file:line`, the text, and a fix. Use `-Json` for machine-readable output and `-FailOnSeverity error` to gate CI. It reads `git ls-files`, so it also sees names that cannot exist on Windows, such as `aux.js`.
2. **Fix in this order.** Each step unblocks the next.
   1. Checkout breakers: reserved names, `:` `?` `*` in names, case-only duplicates, symlinks, very long paths.
   2. Line endings: commit a `.gitattributes` (template: `assets/gitattributes`), then `git add --renormalize .`.
   3. Entry points: npm scripts, Makefile targets, `*.sh` that users or CI run.
   4. Code: paths, `HOME`, temp folders, process spawning, signals, encodings.
   5. CI: add `windows-latest` (template: `assets/windows-ci.yml`).
3. **Verify from PowerShell, not Git Bash.** Git Bash puts `rm`, `cp`, `sed` and `grep` on PATH, so broken npm scripts appear to work there.
4. Keep Unix behavior identical. Prefer one cross-platform implementation over `if windows` branches.

## npm scripts run in cmd.exe

| POSIX in `package.json` | Cross-platform replacement |
|---|---|
| `rm -rf dist` | `node -e "require('fs').rmSync('dist', { recursive: true, force: true })"`, or `rimraf dist` |
| `mkdir -p a/b` | `node -e "require('fs').mkdirSync('a/b', { recursive: true })"` |
| `cp -r assets dist/assets` | `node -e "require('fs').cpSync('assets', 'dist/assets', { recursive: true })"` (Node 16.7+) |
| `NODE_ENV=production node x.js` | `cross-env NODE_ENV=production node x.js` |
| `eslint 'src/**/*.js'` | `eslint \"src/**/*.js\"` (cmd passes single quotes literally) |
| `node a.js & node b.js` | `concurrently "node a.js" "node b.js"` (in cmd, `&` runs them one after the other) |
| `./scripts/setup.sh` | `node scripts/setup.mjs` (Python repositories: `python scripts/setup.py`) |
| `$npm_package_version` | read `process.env.npm_package_version` in a script |
| `... \|\| true` | handle the failure in a Node script |

These were tested through `npm run` from PowerShell on Windows:

```json
{
  "scripts": {
    "clean": "node -e \"require('fs').rmSync('dist', { recursive: true, force: true })\"",
    "prepare-dirs": "node -e \"require('fs').mkdirSync('dist/assets', { recursive: true })\"",
    "copy": "node -e \"require('fs').cpSync('assets', 'dist/assets', { recursive: true })\""
  }
}
```

## Node.js code

- Paths come from the `path` module. URLs become paths with `fileURLToPath(import.meta.url)` from `node:url`. `new URL(import.meta.url).pathname` returns `/C:/...` on Windows. To `import()` an absolute path, convert it first: `pathToFileURL(p).href`.
- Use `os.homedir()` instead of `process.env.HOME`, and `os.tmpdir()` instead of `/tmp`.
- `spawn('npm' | 'npx' | 'tsc' ...)`: these are `.cmd` shims. Use `cross-spawn`, or `{ shell: true }` with fixed arguments. Spawning a `.cmd` directly throws `EINVAL` on Node 18.20.2+ and 20.12.2+.
- Replace `exec('rm -rf x')` and similar with `fs.rmSync`, `fs.cpSync` and `fs.mkdirSync`.
- Signals: on Windows `process.kill(pid, 'SIGTERM')` ends the process immediately, without running its handler, and leaves its children running. Use `tree-kill` or `taskkill /PID <pid> /T` for process trees.
- Tests that compare text should normalize `\r\n`, and fixture files should be LF (the `.gitattributes` above handles that).

## Python code

- Always pass `encoding="utf-8"` to `open()`, `read_text()`/`write_text()` and `subprocess.run(..., text=True)`. The default is the ANSI code page.
- `fcntl`, `termios`, `pwd`, `grp`, `resource`, `os.fork`, `os.getuid`, `os.killpg` and `signal.SIGKILL`/`SIGHUP`/`SIGALRM` do not exist on Windows. Guard them with `sys.platform == "win32"` and use alternatives: `msvcrt`, `portalocker`, `getpass.getuser()`, `multiprocessing`, `psutil`.
- Use `os.replace` instead of `os.rename` when the target may exist. `NamedTemporaryFile` cannot be reopened while it is open (use `delete=False`). `shutil.rmtree` needs an `onexc` handler for read-only files.
- `loop.add_signal_handler` raises `NotImplementedError` on Windows.
- `multiprocessing` uses spawn: the entry point needs `if __name__ == "__main__":`, and the targets must be picklable.
- Pass commands as lists, not `shell=True` strings. `shlex.split` implements POSIX quoting and is not meant for Windows command lines.

## Go, Rust, shell

- Go: move Unix-only code into files with `//go:build !windows`, build OS paths with `filepath`, not `path`, and don't `exec.Command("sh", "-c", ...)`.
- Rust: use `#[cfg(unix)]`/`#[cfg(windows)]` around `std::os::unix`. `Command::new("npm")` needs `npm.cmd`.
- Keep `.sh` files for Unix users, but every task users or CI need must be reachable without bash: npm scripts, a Node or Python task script, or a `.ps1` with the same name.

## Scripts and assets

- `scripts/Find-PosixAssumptions.ps1 [-Path .] [-Json] [-FailOnSeverity error|warn|info] [-ExcludeDir ...]`: read-only and works on any OS. The patterns are heuristics: read each finding before you change code.
- `assets/windows-ci.yml`: a GitHub Actions matrix with `windows-latest`, with notes on shells and encodings.
- `assets/gitattributes`: LF everywhere, CRLF for `.bat`/`.cmd`, and binaries marked.

## More

[references/gotchas.md](references/gotchas.md) explains why each rule exists, with measured symptoms.
