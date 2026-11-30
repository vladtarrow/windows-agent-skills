---
name: windows-paths-files
description: "Use when a file operation fails or behaves oddly on native Windows: 'The process cannot access the file because it is being used by another process', 'Access to the path is denied', 'Filename too long', a folder that will not delete, a file named nul, con or aux that cannot be removed, symlinks that need admin, case-only renames, or confusion between C:\\ paths, /c/ Git Bash paths and \\\\?\\ long paths. Rules for paths, locks, long paths, permissions, junctions and case-insensitivity, with scripts that find the process holding a file, delete trees safely and check names before they reach Windows."
license: MIT
---

# Paths and files on Windows

## Paths

- **Separators.** Win32 APIs, PowerShell, Node and Python accept both `\` and `/`. cmd built-ins and some older tools need `\`. When passing a path to a native Windows program, use the native form.
- **Forms of the same place.** `C:\Users\me` in Windows, `/c/Users/me` in Git Bash (`cygpath -w`/`cygpath -u` convert), `/mnt/c/Users/me` in WSL, and `\\?\C:\Users\me` to bypass the 260-character limit. WSL files appear as `\\wsl.localhost\<distro>\...`. Tools that run on one side should keep their files on that side; crossing is slow.
- **Drive-relative traps.** `C:foo` means "foo in the current folder of drive C", and `\foo` means "foo at the root of the current drive". Build absolute paths with `Join-Path` or `[IO.Path]::Combine`.
- **Case-insensitive, case-preserving.** `README.md` and `readme.md` are one file, and `Test-Path CASE.TXT` finds `case.txt`. Case-only renames work with `Rename-Item a.txt A.txt` and `git mv Readme.md README.md` (git 2.26 tested). Two repository files that differ only by case cannot both exist in a Windows checkout.
- **Names Windows refuses:** `CON`, `PRN`, `AUX`, `NUL`, `COM1`–`COM9` and `LPT1`–`LPT9` with any extension (`aux.js`, `nul.txt`), the characters `< > : " | ? *`, and names ending in a dot or space. Git for Windows rejects them with `error: Invalid path 'aux.c'`. Check a repository with `scripts/Test-PathName.ps1 -GitRepo .`.
- **8.3 short names.** `%TEMP%` is often `C:\Users\JOHNDO~1\AppData\Local\Temp`. Compare paths only after expanding them with `(Get-Item -LiteralPath $p).FullName`.
- **Home and special folders.** Native programs often have no `HOME` variable. Use `$env:USERPROFILE`, `[Environment]::GetFolderPath('MyDocuments')` (which may point into OneDrive), `$env:TEMP` and `$env:LOCALAPPDATA`. User names can contain spaces or non-ASCII letters, so always quote paths.

## Long paths

- The limit is 260 characters (`MAX_PATH`). Since Windows 10 1607 it is lifted for programs that opt in, but only if the admin-only `LongPathsEnabled` registry value is 1. Read it with `Get-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem -Name LongPathsEnabled`.
- **git does not care about that setting.** Without `core.longpaths=true`, `git add -A` prints `Filename too long`, skips the file, and still exits 0. In testing the file was silently left unstaged. Fix it per repository with `git config core.longpaths true`; changing the global setting is the user's call.
- Windows PowerShell 5.1 cmdlets do not accept `\\?\` paths (`Cannot find drive. A drive with the name '\?\C' does not exist.`), but .NET calls do: `[IO.File]::Delete('\\?\' + $full)`. `scripts/Remove-PathSafe.ps1` uses `\\?\` for you.

## Locks and deletes

- Windows will not delete or rename a file that another process has open. A folder cannot be deleted while any process has its current directory inside it, and that includes your own shell. Both fail with `The process cannot access the file ... because it is being used by another process`.
- Usual holders: your own dev server, watcher or test runner; an editor; a terminal opened in that folder; a running `.exe` or a loaded `.dll` (for example `.venv\Scripts\python.exe` or native Node addons); and antivirus or the search indexer, briefly.
- **Find the holder:**
  ```powershell
  & <this-skill>/scripts/Find-FileLock.ps1 -Path .   # a file or a folder, e.g. .\node_modules
  ```
  It uses the Restart Manager API and needs no admin. Stop only processes you started. For anything else, ask the user.
- **Delete robustly:** `& <this-skill>/scripts/Remove-PathSafe.ps1 -Path .\dist -WhatIf`, then run it again without `-WhatIf`. It clears read-only flags (git objects are read-only), retries short-lived locks, never follows junctions or symlinks, handles paths over 260 characters, deletes files named `nul`, and names the locking process if it still fails. It refuses drive roots, anything inside or above the Windows, Program Files and ProgramData folders, the profile folder and its parents (such as `C:\Users`), and the current location, after expanding 8.3 aliases such as `C:\PROGRA~1`.
- `Remove-Item` without `-Force` fails on read-only files with `You do not have sufficient access rights to perform this operation`.
- Python: `shutil.rmtree` stops on read-only files, so pass `onexc=` (3.12+) or `onerror=` with a handler that clears the flag. `os.rename` fails if the target exists, so use `os.replace`. Node: `fs.rmSync(p, { recursive: true, force: true, maxRetries: 5 })`.
- A stray `nul` file, usually created by `> nul` in Git Bash: run `rm ./nul` in Git Bash, or `Remove-PathSafe.ps1 -Path .\nul`.

## Links and permissions

- **Symbolic links need admin or Developer Mode** (`Administrator privilege required for this operation`). Without them, use a **junction** for folders (`New-Item -ItemType Junction -Path link -Target C:ullpathdir`; PowerShell 7 requires an absolute target; local drives only) or a **hard link** for files (`New-Item -ItemType HardLink`, same volume). Both work without admin.
- Git for Windows defaults to `core.symlinks=false`, so symlinks in a repository are checked out as small text files containing the target path. List them with `git ls-files -s | Select-String '^120000'`.
- Windows has no executable bit. Git keeps one with `git update-index --chmod=+x script.sh`, which Linux and macOS users need.
- Read permissions with `icacls <path>` or `Get-Acl`. Never change ACLs, take ownership (`takeown`) or turn off Defender's Controlled Folder Access yourself. These are security decisions for the user.

## Scripts

- `scripts/Find-FileLock.ps1 -Path <file or folder> [-Json]`: read-only. Lists the processes holding the files open.
- `scripts/Remove-PathSafe.ps1 -Path <paths> [-WhatIf]`: a safe recursive delete, as described above. Exit 1 if anything is left.
- `scripts/Test-PathName.ps1 -GitRepo . | -Path <dir> | -Name <names> [-BaseLength 60] [-FailOnFinding]`: read-only and works on any OS. Reports reserved names, bad characters, trailing dots, case collisions and paths that are too long.

## More

[references/gotchas.md](references/gotchas.md) has each failure with its exact message, cause, fix and measurement.
