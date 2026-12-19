---
name: disk-cleanup-organize
version: 1.2.0
description: Use when the user asks to free space on a Windows drive, clean up a full partition (e.g. "C: is full", "clean up my disk", "organize E:"), reorganize a messy drive root with mixed files and folders, or safely clean dead shortcuts, empty folders, uninstalled app leftovers, and stale registry entries. Covers the full workflow: analyze with WizTree, tier findings by safety, clean only with explicit user confirmation, move files between partitions without breaking paths (junctions), categorize a cluttered root, run one elevated batch, run optional read-only remnant scans with mandatory registry backups, and verify integrity afterward. Use alongside disk-space-analyzer (which provides the CSV analysis scripts); this skill covers the decision, move, organize, deep-clean, and verify layers.
keywords: disk cleanup, free space, organize partition, junction, move files to another drive, full disk, WizTree, disk space, tidy folders, partition organization, cleanup Windows, dead shortcuts, empty folders, app leftovers, registry cleanup
---

# Disk Cleanup & Organize (Windows)

**Core principle: organize ≠ delete.** Clean only what is proven safe and
explicitly confirmed by the user; move instead of deleting so original paths
keep working; split a mixed root into categories instead of leaving loose items.

This skill owns the *decision / move / organize / verify* layers. For the
analysis layer (WizTree export + `analyze_disk.py` categories), use the
**disk-space-analyzer** skill — do not reimplement it.

## Hard-won rules

| # | Trap | Rule |
|---|------|------|
| 1 | Cross-partition `Move-Item` copies files, then fails on delete (ACL), leaving data **split** between source and dest | Capture original file count + byte sum **before** moving. On mismatch/split: fix ACLs first (`takeown`/`icacls` if admin needed), **re-run `robocopy /E /MOVE`**, check `$LASTEXITCODE -lt 8`, verify source has 0 files AND dest count/sum matches original, **only then** remove empty source tree and create the junction. |
| 2 | Moving a folder off `C:` breaks shortcuts, PATH entries, scheduled tasks, launchers | Replace cross-partition moves with a **directory junction** at the old path (`New-Item -ItemType Junction -Path <old> -Target <new>`). Exception: root-reorganization moves on a data drive whose env vars are updated (Rule 3) do **not** leave a root junction, so the root stays clean. |
| 3 | Dev toolchains are bound to env vars or locked by running processes | Check `Process`, `User`, and `Machine` env scopes for paths pointing into the folder (`CARGO_HOME`, `RUSTUP_HOME`, `Path`, etc.) AND check running processes (`cargo`, `rustc`, `node`, `java`, `python`). **If a process is running, defer and ask the user** — never kill it unasked. When clear: move, update env vars in the owning scope in the same step, and smoke-test the binary from its new path. |
| 4 | Existing junction targets or OneDrive-redirected folders break silently | Inspect existing reparse points before reorganizing. Never dump unrelated apps into a single-folder junction target (e.g. if `C:\Tools\my-tool -> E:\Tools`, do not move `MyTool` into `E:\Tools\` or move `E:\Tools` itself). Check whether `Documents`/`Desktop`/`Pictures` is redirected to `$env:OneDrive` before replacing a folder there with a junction (can break sync or trigger cloud deletion). |
| 5 | A huge unknown file may be dead weight or live data | Probe before deciding: (a) `LastWriteTime`; (b) lock test distinguishing `UnauthorizedAccessException` from sharing violation; (c) check sibling sidecars (e.g. `-wal`, `-shm` for SQLite); (d) search for an **active twin** across `%USERPROFILE%`, `%LOCALAPPDATA%`, `%APPDATA%`. Present evidence; never delete on size alone. |
| 6 | `E:\backups` → `E:\Backups` fails on Windows | Windows paths are case-insensitive: names differing only by case are **the same folder**. Compare with `OrdinalIgnoreCase` before moving; matching = skip (nothing to do). |
| 7 | Admin work triggers repeated UAC prompts if done piecemeal | Batch ALL elevated work into **one script** under `$env:TEMP\disk-cleanup-organize\` with a `Log()` function, launch via `Start-Process powershell.exe -Verb RunAs ... -Wait -PassThru` (quoting the script path), then read the log. Exclude that workdir if cleaning `%TEMP%` afterward. |
| 8 | Blanket urgency ("just delete everything big and unused") | Never treat a blanket prompt as approval for `🟡` or `🔴` items (or unverified archives). Run read-only recon first, then send **one** concise confirmation prompt grouped by tier. |
| 9 | Never claim success before the integrity gate | Step 8 is mandatory before reporting "done". |
| 10 | `WizTree64.exe /admin=0` may exit or hang without writing a CSV, and moving into an existing category folder can collide (e.g. `D:\SomeTool` vs `D:\Software\SomeTool`) | If WizTree produces no CSV, fall back to `robocopy <dir> NULL /L /E /BYTES /XJ /R:0 /W:0 /NFL /NDL /NJH /NP` to size top-level folders safely. Before every `Move-Item` into an existing folder, check `Test-Path -LiteralPath $dst`; on collision, give the moved folder a distinct suffix (e.g. `-2026`) — never merge blindly. |

## Safety tiers — delete nothing without explicit confirmation

- **🟢 Safe (regenerates)**: Temp (excluding the script workdir), updater caches,
  `*.old`, build artifacts (`target/`, `debug/`, `node_modules/` when user
  confirms rebuild is ok), browser/package caches.
- **🟡 Check first (does NOT regenerate)**:
  - Duplicate archives (e.g. `.zip` beside an extracted folder) — **verify** zip
    entry count & uncompressed bytes match the extracted folder first; never
    assume from folder existence alone.
  - Empty folders — verify `(Get-ChildItem -Force).Count -eq 0` (includes
    hidden/system items) AND not a `ReparsePoint`; list them once and delete
    only when confirmed.
  - Logs, backups, old installers in `Downloads`, unknown big files (Rule 5).
- **🔴 Admin / system (single elevated batch, Rule 7)**:
  - `WinSxS`: **only** `Dism.exe /online /Cleanup-Image /StartComponentCleanup`
    (never delete directly).
  - `SoftwareDistribution`, Windows CBS/temp logs: safe admin cleanup.
  - `Program Files` / `WindowsApps` / `WpSystem`: **never** wipe or move manually.
  - `pagefile.sys` / `hiberfil.sys`: **skip by default** — mention only as an
    optional extra if the user asks for OS-level tweaks (disabling hibernation
    turns off Fast Startup; shrinking/disabling pagefile risks OOM/lost dumps).

## Workflow

1. **Measure + analyze** — free space per drive (`Get-PSDrive`); WizTree CSV
   export; run disk-space-analyzer's `summary` / `cleanable` / `top-folders`.
   Drill into the user profile folder (usually the biggest lever).
2. **Survey the mess (read-only)** — list cluttered root items with sizes,
   existing junctions/reparse points (Rule 4), OneDrive redirection (Rule 4),
   env bindings + running processes (Rule 3), and Rule 5 forensics on unknown
   large files. Verify any suspected duplicate archives before listing them.
3. **Present one tier-grouped plan** with sizes, blockers (e.g. running
   `cargo.exe`, junction target collisions), and expected reclaim; ask the user
   which items/tiers to execute in **one** multi-select question.
4. **Clean approved 🟢 (and confirmed 🟡) items** (one non-elevated script,
   preserving `$env:TEMP\disk-cleanup-organize` if staging elevated work) →
   report freed GB.
5. **Move off `C:` with junctions** (Rules 1, 2, 4): capture `$orig` stats
   first, create category dirs on the destination (avoiding existing junction
   targets), move, verify counts/sizes, queue any ACL-split failures for Step 6,
   create junctions only after source is completely gone.
6. **One elevated batch** (Rule 7): ACL fix + `robocopy /E /MOVE` + count/size
   verification + empty-source cleanup + junction creation, plus any approved
   `🔴` cleanup (and optional OS tweaks only if explicitly requested). Read log.
7. **Organize the data-drive root** into category folders, e.g.:
   `Games\ Projects\ Apps\ DevEnv\ Phone-Firmware\ Installers\ Backups\ Media\`
   (keeping any existing single-folder junction target like `Tools\` untouched,
   Rule 4). Skip case-insensitive self-moves (Rule 6). Defer env-bound folders if
   a process is using them (Rule 3). Leave system dirs alone (`$RECYCLE.BIN`,
   `System Volume Information`, `WindowsApps`, `WpSystem`, `Program Files`,
   `found.000`, `bootTel.dat`, `DumpStack.*`).
8. **Integrity gate (mandatory, Rule 9)**:
   - Every moved folder: dest **file count and total bytes match `$orig`**.
   - Every junction: `Get-Item -Force` shows `ReparsePoint` and target resolves.
   - Every env-bound tool: binary runs from its new path.
   - Report before/after free space per drive.
   - Delete temporary WizTree CSVs (and script workdir once done).

## Quick reference

```powershell
# Smoke-test env-bound tools without $ErrorActionPreference='Stop' aborting on stderr (e.g. java -version)
$ErrorActionPreference = 'Continue'

# Fast read-only folder sizing fallback if WizTree /admin=0 outputs no CSV
$out = & robocopy.exe $dir 'NULL' /L /E /BYTES /XJ /R:0 /W:0 /NFL /NDL /NJH /NP 2>$null
$bytes = if (($out | Where-Object { $_ -match '^\s*Bytes\s*:' } | Select-Object -First 1) -match 'Bytes\s*:\s*(\d+)') { [int64]$Matches[1] } else { 0 }

# Inspect existing junctions + env scopes (Rules 3 & 4)
Get-ChildItem -LiteralPath 'C:\Tools' -Force |
  Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } |
  Select-Object FullName, LinkType, Target

foreach ($scope in 'Process','User','Machine') {
  [Environment]::GetEnvironmentVariables($scope).GetEnumerator() |
    Where-Object { $_.Value -match 'E:\\Rust' } |
    Select-Object @{N='Scope';E={$scope}}, Key, Value
}

# Cross-partition move (capture baseline FIRST, verify before junction)
$orig = Get-ChildItem -LiteralPath $src -Recurse -File -Force | Measure-Object Length -Sum
& robocopy.exe $src $dst /E /MOVE /R:1 /W:1 /NFL /NDL /NJH /NP
$rc = $LASTEXITCODE  # 0-7 = OK; >=8 = copy/ACL failure (do NOT delete $src!)
$rem = if (Test-Path -LiteralPath $src) { (Get-ChildItem -LiteralPath $src -Recurse -File -Force).Count } else { 0 }
$dm  = Get-ChildItem -LiteralPath $dst -Recurse -File -Force | Measure-Object Length -Sum
if ($rc -lt 8 -and $rem -eq 0 -and $dm.Count -eq $orig.Count -and $dm.Sum -eq $orig.Sum) {
  if (Test-Path -LiteralPath $src) { & cmd.exe /c rd /s /q "`"$src`"" }
  if (-not (Test-Path -LiteralPath $src)) { New-Item -ItemType Junction -Path $src -Target $dst | Out-Null }
} else {
  Write-Warning "Move incomplete (rc=$rc, rem=$rem, dst=$($dm.Count)/$($dm.Sum) vs orig=$($orig.Count)/$($orig.Sum))"
}

# Fixing ACL-split leftovers INSIDE the elevated batch:
# 1) takeown + icacls FIRST, 2) RE-RUN robocopy /E /MOVE, 3) verify $rc -lt 8 & $rem -eq 0 & match $orig,
# 4) ONLY THEN rd /s /q empty $src and create junction. NEVER rd /s /q before re-copy + verify!
& takeown.exe /F $src /R /D Y | Out-Null
& icacls.exe $src /grant "*S-1-5-32-544:(F)" /T /C /Q | Out-Null
& robocopy.exe $src $dst /E /MOVE /R:1 /W:1 /NFL /NDL /NJH /NP
$rc = $LASTEXITCODE
# ...then run the exact same verification guard above before rd /s /q and junction!

# Update env vars when reorganizing an unblocked dev toolchain on the same drive
Move-Item -LiteralPath 'E:\Rust' -Destination 'E:\DevEnv\Rust'
[Environment]::SetEnvironmentVariable('CARGO_HOME',  'E:\DevEnv\Rust\cargo',  'User')
[Environment]::SetEnvironmentVariable('RUSTUP_HOME', 'E:\DevEnv\Rust\rustup', 'User')
$p = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($p -match 'E:\\Rust') {
  [Environment]::SetEnvironmentVariable('Path', ($p -replace 'E:\\Rust','E:\DevEnv\Rust'), 'User')
}

# Single elevated batch with quoted script path + agent-neutral log
$work = Join-Path $env:TEMP 'disk-cleanup-organize'
New-Item -ItemType Directory -Path $work -Force | Out-Null
$script = Join-Path $work 'elevated.ps1'   # writes Log() to $work\run.log, ends `exit 0`
Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$script`"" -Wait -PassThru
Get-Content -LiteralPath (Join-Path $work 'run.log')

# Unknown big file forensics (Rule 5)
Get-Item -LiteralPath $f -Force | Select-Object FullName, Length, LastWriteTime
Get-ChildItem -LiteralPath (Split-Path $f) -Filter "$(Split-Path $f -Leaf)*" -Force | Select-Object Name, Length
try { $fs = [IO.File]::Open($f,'Open','ReadWrite','None'); $fs.Close(); 'NOT_LOCKED' }
catch [System.UnauthorizedAccessException] { 'READONLY_OR_ACCESS_DENIED' }
catch { 'LOCKED_OR_IN_USE' }
Get-ChildItem -Path $env:USERPROFILE,$env:LOCALAPPDATA,$env:APPDATA -Filter (Split-Path $f -Leaf) -Recurse -Force -ErrorAction SilentlyContinue |
  Select-Object FullName, Length, LastWriteTime

# Verify duplicate zip against extracted folder before proposing deletion
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::OpenRead($zipPath)
$ze = $z.Entries | Where-Object { $_.FullName -notmatch '/$' }
$zStats = [pscustomobject]@{ Count = $ze.Count; Bytes = ($ze | Measure-Object Length -Sum).Sum }
$z.Dispose()
$dStats = Get-ChildItem -LiteralPath $dirPath -Recurse -File -Force | Measure-Object Length -Sum
[pscustomobject]@{ ZipCount=$zStats.Count; ZipBytes=$zStats.Bytes; DirCount=$dStats.Count; DirBytes=$dStats.Sum }
```

## Phase B — Deep clean (optional): dead shortcuts, empty folders, app leftovers & surgical registry

For removing broken `.lnk` shortcuts, empty folders, uninstalled app leftover
folders, or stale registry references (`Uninstall` ghost entries, dead
`Run`/`RunOnce`, broken `App Paths`), **read [references/deep-clean-windows.md](references/deep-clean-windows.md)**
and start with the read-only dry-run scanner:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\scan-remnants.ps1"
# Optional: scan data drives for empty folders too
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\scan-remnants.ps1" -EmptyRoots 'D:\,E:\' -EmptyMaxDepth 3
```

- **Never** run blanket registry cleaners (Microsoft does not support them).
- **Always** export targeted keys with `reg export` to a persistent backup
  folder (`%USERPROFILE%\Backups\Registry\<timestamp>\`) before any deletion.
- Respect the 30-day recency gate and `POSSIBLE_RELOCATION` warnings (portable
  and relocated apps like `Rustup` must not be deleted blindly).
- Re-run `scripts\scan-remnants.ps1` after cleanup to verify results.

## Common mistakes

- Running `rd /s /q "$src"` right after `takeown`/`icacls` without re-running `robocopy` and verifying `$dst` matches `$orig` — **permanent data loss**.
- Comparing `$dst` to an uncaptured "original" count after `Move-Item` already finished.
- Moving into or renaming a folder that is already a junction target (Rule 4).
- Moving env-bound toolchains without checking running processes and updating the owning env scope (Rule 3).
- Treating `zip` next to a folder as automatically safe to delete without verifying entry count and uncompressed bytes.
- Treating same-name-different-case as a conflict (Rule 6).
- Deleting `%TEMP%` after staging the elevated script/log inside it without excluding the workdir.
- Reporting done without passing the Step 8 integrity gate.
