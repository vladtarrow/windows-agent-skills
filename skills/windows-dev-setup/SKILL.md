---
name: windows-dev-setup
description: "Use when setting up, checking or repairing a development toolchain on native Windows, especially without admin rights: installing tools with winget or scoop, editing PATH, choosing between python, python3 and py, creating and using a venv, Node, npm and npx .cmd shims, execution policy errors such as 'running scripts is disabled on this system', 'Python was not found; run without arguments to install from the Microsoft Store', exit code 9009, or spawn npm ENOENT and EINVAL. Starts with a read-only doctor script that reports what is wrong and how to fix it; anything that installs software or changes settings needs the user's approval."
license: MIT
---

# Windows development setup without surprises

## 1. Run the doctor first

```powershell no-run
powershell -NoProfile -ExecutionPolicy Bypass -File <this-skill>/scripts/doctor.ps1
```

It is read-only. It checks Windows, admin rights, PowerShell 5.1 and 7, execution policy, code pages, what `bash`, `python`, `python3` and `py` resolve to, Python's captured-output encoding, Node, the npm shims and global bin, git `core.autocrlf`/`longpaths`/`symlinks`, OS long paths, Developer Mode, package managers, MSVC build tools, and PATH problems. Each line is PASS, WARN, FAIL or INFO, with the fix. `-Json` gives machine-readable output, and `-Quick` skips the checks that start other programs. User names are redacted.

## 2. Ground rules

- **Installing, upgrading or uninstalling software, and changing PATH, execution policy, the registry or global git config, are the user's decisions.** Show the exact command, say what it changes, and run it only after they agree.
- **Never trigger UAC** (`Start-Process -Verb RunAs`, `sudo`). You cannot answer the prompt, and elevation is not yours to request. Prefer per-user installs.
- **After an install, the current shell's PATH is stale.** Refresh it, or start a new shell:
  ```powershell
  $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
  ```

## 3. Installing without admin

- **winget** (built in, Windows 10 1809+): `winget install -e --id Git.Git --scope user`. Not every package supports `--scope user`; machine-scope installs ask for UAC. The first run may ask to accept source agreements. That is the user's call, so don't pass `--accept-source-agreements` on your own.
- **scoop**: installs everything under `~\scoop` and needs no admin. Its installer runs a downloaded script, so ask the user.
- **choco** needs admin by default.
- **Portable zips**: extract to `$env:LOCALAPPDATA\Programs\<tool>` and add that folder to the user PATH (section 4).
- **Language tools**: `python -m pip install --user` or a venv; `npm install -g` goes to `%APPDATA%\npm`; `uv tool install`; `cargo install`. None of them need admin.

## 4. PATH

- PATH is Machine (`HKLM`, needs admin) plus User (`HKCU`). Each process gets a copy when it starts.
- **Never `setx PATH "%PATH%;C:\x"`.** It cut a value to 1024 characters (`WARNING: The data being saved is truncated to 1024 characters.`) and still reported `SUCCESS`. It also writes the machine PATH into the user PATH.
- `[Environment]::SetEnvironmentVariable('Path', $v, 'User')` in 5.1 writes REG_SZ, so `%USERPROFILE%\...` entries stop expanding. Use `scripts/Add-UserPath.ps1 -Path <dir> [-Prepend] [-Remove] [-WhatIf]`, which keeps REG_EXPAND_SZ, skips duplicates, updates the current session, and notifies Windows.
- `%LOCALAPPDATA%\Microsoft\WindowsApps` holds Microsoft Store "app execution aliases". `python.exe` and `python3.exe` there exit with 9009 instead of running Python. When an agent captures the output, stderr contains only `Python `. In an interactive console, a person sees `Python was not found; run without arguments to install from the Microsoft Store...`.

## 5. Python

- Use the **py launcher**: `py -0p` lists installed versions and `py -3.12 -m venv .venv` creates a venv. Don't write `python3` on Windows; it is usually the Store alias.
- A venv keeps its executables in `.venv\Scripts\`, not `bin/`. You don't need to activate it; call it directly:
  ```powershell no-run
  py -3 -m venv .venv
  .\.venv\Scripts\python.exe -m pip install -r requirements.txt
  .\.venv\Scripts\python.exe -m pytest
  ```
  `Activate.ps1` is blocked under the default execution policy, and `activate.bat` works only in cmd.
- **uv** works well on Windows (`uv venv`, `uv run`, `uv pip install`).
- Run `python -m pip`, not `pip`: the `pip.exe` on PATH may belong to another Python.
- Set `PYTHONUTF8=1`, or the output and files will use the ANSI code page (see `windows-encoding`).
- Packages without prebuilt wheels need the MSVC Build Tools, which need admin to install. Prefer versions that publish wheels for your Python.

## 6. Node.js

- `npm`, `npx`, `pnpm` and `yarn` are `.cmd` batch shims, and newer Node installs also add `npm.ps1`. Under the default `Restricted` policy, PowerShell refuses `npm.ps1`; call `npm.cmd` instead.
- From Node code, `spawn('npm', ...)` fails with `ENOENT` because `spawn` does not use PATHEXT. Since Node 18.20.2/20.12.2 (the CVE-2024-27980 fix), `spawn('npm.cmd', ...)` also throws `EINVAL` unless `shell: true` is set. Use `spawn('npm', args, { shell: true })` with trusted, fixed arguments, or the `cross-spawn` package.
- npm runs `package.json` scripts with `cmd.exe`, so `rm -rf`, `VAR=1 cmd` and single quotes fail. See `port-to-windows`.
- Version managers: **fnm** and **volta** work per user. **nvm-windows** is a different project from POSIX `nvm` and switches versions with a symlink, which needs admin or Developer Mode.
- Node 18 reached end of life on 2025-04-30. Use 22 or 24 LTS.

## 7. Execution policy

- On client Windows the default is `Restricted`, so `.ps1` files do not run (`File ... cannot be loaded because running scripts is disabled on this system`).
- For a single run, without changing any setting: `powershell -NoProfile -ExecutionPolicy Bypass -File script.ps1`.
- For a lasting change, the user may run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, which needs no admin. It is a security setting, so ask. Group Policy overrides it.
- Downloaded scripts carry the Mark of the Web, and `RemoteSigned` blocks them. Run `Unblock-File` only after the user confirms the source.

## 8. git for Windows defaults

The defaults are `core.autocrlf=true` (system), `core.symlinks=false`, `core.fileMode=false`, and no `core.longpaths`. Per repository, prefer a committed `.gitattributes` and `git config core.longpaths true`. Global changes are the user's call. Credentials go through Git Credential Manager; never put tokens in remote URLs.

## 9. WSL or native?

Use native Windows unless the project needs Linux (bash-only builds, Docker with Linux paths, Linux-only packages). Keep the files on the same side as the tools: Windows tools on `\\wsl.localhost\...` are slow, Linux tools on `/mnt/c/...` are slow, and mixing a Windows Node with a WSL project breaks native modules.

## Scripts

- `scripts/doctor.ps1 [-Json] [-Quick] [-NoRedact]`: read-only. Exit 1 if any check FAILs.
- `scripts/Add-UserPath.ps1 -Path <dir> [-Prepend] [-Remove] [-Force] [-WhatIf]`: edits the user PATH safely. Persistent, so ask first.

## More

[references/gotchas.md](references/gotchas.md) has exact messages, causes, fixes and measurements.
