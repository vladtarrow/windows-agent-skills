# windows-dev-setup gotchas

**Measured** entries were reproduced on Windows 10 22H2 Home under a non-admin account, with Windows PowerShell 5.1.19041, Python 3.12 and 3.14 (python.org, per-user), the py launcher, Node 18.18 (npm 9.6.7), Git for Windows 2.26, winget and choco 0.10. **Documented** entries come from vendor documentation or release notes.

## Python

### `python3` is not Python
- **Symptom:** `python3 --version` exits with code 9009. When output is captured, stderr says only `Python `. (Measured)
- **Cause:** `%LOCALAPPDATA%\Microsoft\WindowsApps\python3.exe` is a Microsoft Store "app execution alias". `python.exe` has one too, and it wins whenever WindowsApps comes before the real Python on PATH.
- **Fix:** use `py -3` or `python`. The user can turn the aliases off in Settings > Apps > Advanced app settings > App execution aliases. `doctor.ps1` reports which one resolves first.

### Several Pythons
- `py -0p` lists every registered Python. On the test machine it listed 3.14, 3.12 and a uv-installed 3.11 (Measured). Select one explicitly: `py -3.12 -m venv .venv`.
- `pip` on PATH may belong to a different Python than `python`. Run `python -m pip` or `.venv\Scripts\python.exe -m pip`.

### venv activation
- **Symptom:** `.venv\Scripts\Activate.ps1 cannot be loaded because running scripts is disabled on this system.`
- **Fix:** don't activate. Call `.venv\Scripts\python.exe` directly, which also works the same way from Git Bash, cmd and CI. A venv has `Scripts\`, not `bin/`.

### Captured output is not UTF-8
- See `windows-encoding`. Set `PYTHONUTF8=1`. `doctor.ps1` reports `captured print() uses cp1251` on such machines (Measured).

## Node.js

### `spawn('npm')` fails
- **Symptom:** `spawnSync('npx', ['--version'])` returns `ENOENT`; `spawnSync('npx.cmd', ...)` works on Node 18.18 (Measured).
- **Cause:** `child_process.spawn` without a shell does not use PATHEXT, so it never finds `npx.cmd`. **Documented:** Node 18.20.2, 20.12.2 and later refuse to spawn `.cmd`/`.bat` files without `shell: true` and throw `EINVAL` (the CVE-2024-27980 fix).
- **Fix:** `spawn('npm', args, { shell: true })` for fixed, trusted arguments (the shell re-parses them), or `cross-spawn`, which quotes for cmd correctly.

### `npm.ps1` and execution policy
- **Documented:** recent Node installers add `npm.ps1` and `npx.ps1` next to `npm.cmd`. PowerShell prefers `.ps1`, and under the default `Restricted` policy it refuses to run them. Call `npm.cmd` explicitly, or have the user allow scripts. (The test machine's npm 9.6.7 had only `npm.cmd`, so this one is not measured here.)

### npm scripts run in cmd.exe
- **Symptom:** `"clean": "rm -rf dist"` gives `'rm' is not recognized as an internal or external command`, and `NODE_ENV=production node x.js` gives `'NODE_ENV' is not recognized ...`. (Measured from PowerShell. The same scripts "work" from Git Bash because its `rm` is on PATH.)
- **Fix:** see `port-to-windows`.

### Global installs
- `npm install -g` writes to `%APPDATA%\npm` (no admin). The Node installer adds that folder to the user PATH. If it is missing, global CLIs are "not recognized". `doctor.ps1` checks this (Measured: PASS on the test machine).

## PATH

### `setx` truncates
- **Symptom:** `WARNING: The data being saved is truncated to 1024 characters.`, followed by `SUCCESS: Specified value was saved.` (Measured with a 1,500-character dummy variable, which was then deleted.)
- **Cause:** `setx` limits values to 1024 characters. `setx PATH "%PATH%;..."` also expands the merged machine and user PATH into the user value.
- **Fix:** `Add-UserPath.ps1`.

### `SetEnvironmentVariable` turns REG_EXPAND_SZ into REG_SZ
- **Symptom:** after rewriting the user PATH with `[Environment]::SetEnvironmentVariable('Path', $v, 'User')`, entries like `%USERPROFILE%\.dotnet\tools` stop working.
- **Cause:** in Windows PowerShell 5.1 it writes `REG_SZ` (Measured on a dummy variable: `String`), while the user `Path` value is normally `REG_EXPAND_SZ` (Measured: `ExpandString`).
- **Fix:** write through `Microsoft.Win32.Registry` with `RegistryValueKind.ExpandString`, as `Add-UserPath.ps1` does.

### New PATH not visible
- Processes copy the environment when they start. After a change, open a new terminal or refresh the session:
  `$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')`.
  Agents started from an IDE or desktop app keep the old PATH until that app restarts.

## Execution policy

- **Symptom:** `File C:\...\x.ps1 cannot be loaded because running scripts is disabled on this system.` (Measured: LocalMachine policy `Restricted` on Windows 10 Home.)
- `-ExecutionPolicy Bypass` on the command line affects only that process (Measured). Agent hosts often launch PowerShell with `Bypass`, or set `PSExecutionPolicyPreference=Bypass`, which child processes inherit. Your commands may work while the same command fails for the user in a fresh terminal. `doctor.ps1` reports the policy new shells get, not the agent's own.
- The same applies to encoding. Measured in one agent host's PowerShell tool: `PSExecutionPolicyPreference=Bypass` and `PYTHONIOENCODING=utf-8:surrogateescape` were set, so Python printed UTF-8 for the agent while a fresh terminal on the same machine used cp1251. Before telling a user "it works", check what their own shell inherits.
- `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` needs no admin but is a security setting: ask. Group Policy (MachinePolicy/UserPolicy) overrides it.

## Installing software

- **winget**: `--scope user` installs without admin when the package supports it; otherwise UAC appears. The first run may ask to accept the source agreement. Let the user accept it.
- **scoop**: per-user by design. Its installer runs a downloaded script, so the user decides.
- **choco**: needs an elevated shell by default (Documented).
- **MSVC Build Tools** (for node-gyp and for Python packages without wheels): the installer needs admin. `doctor.ps1` detects them with `vswhere` (Measured: not installed on the test machine).

## git

- Git for Windows ships `core.autocrlf=true` in its system config (Measured: `file:C:/Program Files/Git/etc/gitconfig`). New clones then get CRLF working files, and shell scripts fail in WSL, Docker and CI. Commit a `.gitattributes`.
- `core.longpaths` is unset by default, and git silently skips deep paths (Measured; see `windows-paths-files`).
- `core.symlinks=false`: repository symlinks become text files.
- Git Bash and Windows share one git config. WSL's git is separate and has its own `~/.gitconfig`.
