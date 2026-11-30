# windows-paths-files gotchas

**Measured** entries were reproduced on Windows 10 22H2, non-admin, Developer Mode off, Windows PowerShell 5.1.19041, Git for Windows 2.26, with `LongPathsEnabled=1`. The test suite (`tests/paths.Tests.ps1`) repeats them. Messages appeared in the system language; the English text is shown here.

## Locks

### "being used by another process"
- **Symptom:** `Remove-Item` or `Move-Item` fails with `The process cannot access the file '...' because it is being used by another process.` (Measured: a second process held the file open with `FileShare.None`.)
- **Cause:** Windows refuses to delete or rename open files unless every opener allowed `FILE_SHARE_DELETE`, which few programs do.
- **Fix:** run `scripts/Find-FileLock.ps1 -Path <file>`, which uses Restart Manager and needs no admin (Measured: it reported the holder's PID). Close or stop the holder; ask the user unless you started it yourself. For brief locks from antivirus or the indexer, retry with a delay. `Remove-PathSafe.ps1` does both.

### A folder that is someone's current directory
- **Symptom:** deleting a folder fails with the same "being used by another process" error, but no file inside is open. (Measured: a process started with `-WorkingDirectory` inside the folder blocked the delete.)
- **Cause:** a process's current directory holds a handle to the folder. Restart Manager does not report this.
- **Fix:** `Set-Location` out of the folder in your own shell, then close terminals, editors and dev servers opened there.

### Locks in Python and Node
- Python `tempfile.NamedTemporaryFile()` cannot be reopened by name while it is open on Windows. Use `delete=False` and remove the file yourself, or `delete_on_close=False` (3.12+). (Documented)
- `os.rename(src, dst)` raises `FileExistsError` when `dst` exists; use `os.replace`. (Documented)
- Node `fs.rename` and `fs.rm` can fail with `EPERM` or `EBUSY` while antivirus scans a new file. Retry, or use `fs.rmSync(p, { recursive: true, force: true, maxRetries: 5 })`. (Documented)

## Deleting

### Read-only files
- **Symptom:** `Remove-Item` fails with `You do not have sufficient access rights to perform this operation.`; `-Force` succeeds. (Measured) Python `shutil.rmtree` raises `PermissionError: [WinError 5] Access is denied`.
- **Cause:** the read-only attribute. Git marks its object files read-only, so `.git` folders hit this.
- **Fix:** `Remove-Item -Recurse -Force`, `Remove-PathSafe.ps1`, or for `rmtree` an `onexc` handler that calls `os.chmod(path, stat.S_IWRITE)` and retries.

### Junctions and symlinks
- Delete the link, not the target. `[IO.Directory]::Delete($fullLinkPath)` never recurses: it removes a junction and fails on a real non-empty folder. Measured: on 5.1.19041, `Remove-Item -Recurse -Force <junction>` also left the target intact, and `Remove-PathSafe.ps1` removes links as links (tested).

### Files named `nul`, `con`, `aux`
- **Symptom:** a file named `nul` sits in the repository; Explorer and `del nul` cannot remove it. (Measured: Git Bash `echo x > nul` creates it.)
- **Fix:** `rm ./nul` in Git Bash (Measured), `[IO.File]::Delete('\\?\' + (Join-Path (Get-Location) 'nul'))` in PowerShell, or `Remove-PathSafe.ps1 -Path .\nul` (Measured). Prevent it by writing `/dev/null` in Git Bash and `$null` in PowerShell.
- In Windows PowerShell 5.1, avoid `[IO.Path]::GetFullPath('...\nul')`: .NET Framework turns it into the device path `\\.\nul`.

## Long paths

### git skips deep files silently
- **Symptom:** `git add -A` prints `warning: could not open directory '...': Filename too long`, exits 0, and stages nothing for that tree. (Measured, with `LongPathsEnabled=1`.)
- **Fix:** `git config core.longpaths true` in the repository (Measured: the file is then staged). Changing the global setting (`git config --global core.longpaths true`) is the user's call.

### `\\?\` paths
- 5.1 cmdlets reject them: `Get-ChildItem -LiteralPath '\\?\C:\...'` fails with `Cannot find drive. A drive with the name '\?\C' does not exist.` (Measured)
- .NET methods accept them: `[IO.Directory]::CreateDirectory('\\?\' + $deep)` and `[IO.File]::Delete('\\?\' + $file)` (Measured, with paths over 300 characters). They must be absolute, use backslashes, and contain no `.` or `..` segments.
- PowerShell 5.1 and .NET handled a 357-character path directly when `LongPathsEnabled=1` (Measured). Explorer, many installers and some build tools still do not. Keep repositories shallow, and clone into short paths such as `C:\src\repo`.

## Names

### Reserved device names and forbidden characters
- `CON PRN AUX NUL COM1-9 LPT1-9` are reserved with any extension and in any case: `aux.c`, `Nul.txt` and `com1.log` all break.
- `< > : " | ? *` and control characters are forbidden, so `2026-11-30T10:00:00.log` is not a valid Windows file name. Use `2026-11-30T10-00-00.log`.
- A trailing dot or space is stripped, so `dir.` and `dir` collide.
- Git for Windows refuses such paths: `error: Invalid path 'aux.c'` (Measured, from `git update-index`; `core.protectNTFS` is on by default). Rename them in the repository on Linux or macOS, or in the index with `git mv`.

### Case collisions
- `README.md` and `readme.md` in one repository: on Windows one file overwrites the other at checkout, and `git status` shows a permanent modification. Find them with `Test-PathName.ps1 -GitRepo .`, which also catches folders such as `Docs/` against `docs/`.
- Imports with the wrong case (`import x from './Utils'` for `utils.ts`) work on Windows and fail on Linux CI. The reverse also bites when porting.

### 8.3 short names
- `$env:TEMP` contained a `~1` short name on the test machine, and GitHub's Windows runners use `C:\Users\RUNNER~1\...`. Measured in 5.1: `(Get-Item -LiteralPath $env:TEMP).FullName` and `[IO.Path]::GetFullPath($env:TEMP)` return the long form; `Resolve-Path` and `Scripting.FileSystemObject` keep the short form.

## Links and permissions

- `New-Item -ItemType SymbolicLink` fails as non-admin without Developer Mode with `Administrator privilege required for this operation.` (Measured). Junctions and hard links work (Measured).
- Git Bash `ln -s` exits 0 but copies (Measured; see `windows-shell`).
- With `core.symlinks=false` (the default), repository symlinks become text files containing the target path. Code that expects a link sees a file of a few bytes.
- **Access denied** can also mean: the path is a folder and the API expected a file; the file is open; the location is protected (`C:\Program Files`, `C:\Windows`); or Defender's Controlled Folder Access blocks unknown programs from writing to Documents and Desktop. Changing any of these is the user's decision.
