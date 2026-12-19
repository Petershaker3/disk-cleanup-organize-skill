# Deep Clean Reference (Windows)

Optional Phase B workflow for cleaning **dead shortcuts**, **uninstalled app
leftover folders**, and **surgical dead registry entries** safely.

**Always start with the read-only dry-run scanner:**

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\scan-remnants.ps1"
```

Pass `-IncludeRecent` only if you want to inspect folders modified in the last
30 days (default hides recent folders to avoid flagging active portable/CLI tools).
Pass `-AsJson` for machine-readable output.

---

## 1. Dead shortcuts (`.lnk`)

**Scanned locations:**
- User & Public `Desktop`
- User & Public `Start Menu\Programs`
- User & Public `Startup`
- `%APPDATA%\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar`

**Guardrails (false positives):**
- Skip empty `TargetPath` (shell virtual links, UWP apps, URLs).
- Skip unmounted drives and UNC network paths.
- Expand environment variables before `Test-Path -LiteralPath`.
- Ghost pinned icons on the Taskbar / Windows 11 Start Menu are backed by layout
  caches (`Taskband`), not just `.lnk` files — unpin them manually rather than
  wiping `Taskband` automatically.

**Safety tier:** `🟡 Check first` — always show full `Shortcut` + `Target` paths.
Note that a shortcut may be broken simply because the target app was moved during
partition reorganization (update or remove only after user confirmation).

---

## 2. Uninstalled app leftover folders

**Scanned locations:** `ProgramData`, `%LOCALAPPDATA%`, `%APPDATA%`.

**How detection works:**
- Builds an installed-app token index from all 3 `Uninstall` registry hives
  (`HKLM`, `WOW6432Node`, `HKCU`: `DisplayName`, `Publisher`, `InstallLocation`
  leaf) plus currently running process names and executable parent folders.
- Applies an exact + segment-based whitelist for OS, runtimes, dev tools, CLIs,
  and MCP directories (e.g. `npm`, `ms-playwright-mcp`, `ai.opencode.desktop`).
- Applies a **30-day recency gate** (`-MinAgeDays 30`) so active tools are hidden.

**Critical false-positive warning:**
- **Portable apps** do not register in `Uninstall` and may appear as candidates.
- **Vendor vs app name mismatch** (e.g. `VLC` → `VideoLAN`).
- **Never bulk-delete.** Confirm each folder explicitly by name, path, size, and
  `LastWriteTime`. Prefer sending leftovers to the Recycle Bin when uncertain.

---

## 3. Surgical dead registry entries

### Microsoft official policy

Microsoft **does not support** automated "registry cleaner" sweeps. Aggressive
registry cleaning can break installed software or prevent Windows from booting,
while orphaned keys occupy negligible space and rarely affect Windows 10/11
performance.

Therefore, this skill uses a **strictly surgical scope** — inspect and offer
only concrete, dead path references with evidence, never "Select All".

| Allowed (surgical, read-only scan + explicit approval) | Forbidden (never touch) |
|---|---|
| `Uninstall` (`HKLM`, `WOW6432Node`, `HKCU`) — ghost entries whose `InstallLocation`, `UninstallString`, and `DisplayIcon` are **all** missing (skipping `SystemComponent=1` & `WindowsInstaller=1`) | `HKCR` (`CLSID` / `COM` / file associations) |
| `Run` / `RunOnce` (`HKCU`, `HKLM`, `WOW6432Node`) — values pointing to a missing `.exe` | `HKLM\SYSTEM\CurrentControlSet` (drivers/services) |
| `App Paths` (`HKCU`, `HKLM`) — `(Default)` pointing to a missing `.exe` | `HKLM\SAM` / `HKLM\SECURITY` / `SharedDLLs` |
| Keys for a **single user-named removed app** | Blanket keyword sweeps across the registry |

**Relocation check:** Before removing a dead `Uninstall` entry, check whether it
is referenced by environment variables (`CARGO_HOME`, `RUSTUP_HOME`, `JAVA_HOME`,
`ANDROID_HOME`, etc.). `scan-remnants.ps1` flags these as `POSSIBLE_RELOCATION`.

### Mandatory backup before any registry deletion

1. Export every targeted key to a **persistent** backup folder (not `%TEMP%`):

   ```powershell
   $backupDir = Join-Path $env:USERPROFILE "Backups\Registry\$(Get-Date -Format 'yyyy-MM-dd_HHmm')"
   New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
   reg export "HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" "$backupDir\HKCU_Run.reg" /y
   reg export "<full HKLM/HKCU key path>" "$backupDir\entry_name.reg" /y
   ```

2. Optional (admin): attempt a System Restore Point (Windows throttles to 1 per
   24 hours by default):

   ```powershell
   Checkpoint-Computer -Description "Before Registry Cleanup" -RestorePointType MODIFY_SETTINGS
   ```

3. Batch any `HKLM` / `ProgramData` / `Public` deletions into **one** elevated
   PowerShell script with `Log()` (Rule 7 in `SKILL.md`).
4. **Always re-run `scripts\scan-remnants.ps1`** afterward to confirm zero
   unintended changes.

### Rollback

```powershell
reg import "$env:USERPROFILE\Backups\Registry\<timestamp>\entry_name.reg"
```

---

## 4. Empty folders

**Default scan scope:** User `Desktop`, `Documents`, `Downloads` (up to depth
`3`). Pass `-EmptyRoots 'D:\,E:\'` and `-EmptyMaxDepth 4` to inspect data
drives safely.

**Mandatory safety guards:**
- Verify `(Get-ChildItem -LiteralPath $dir -Force).Count -eq 0` so hidden and
  system files are never missed.
- Skip `ReparsePoint` (junctions/symlinks) and `System` folders.
- Skip OS/dev internals (`$RECYCLE.BIN`, `System Volume Information`, `found.*`,
  `Windows`, `Program Files`, `WindowsApps`, `WpSystem`, `.git`, `node_modules`,
  `target`, `venv`, `.gradle`, `bin`, `obj`, etc.).
- **Safety tier:** `🟡 Check first` — some apps expect empty placeholder folders
  (e.g. `AVD`, `Uploads`, `Logs`, `Templates`), so list paths and `LastWriteTime`
  and delete **only** after user confirmation.

**Safe deletion (re-verifies emptiness right before deleting):**

```powershell
foreach ($dir in $approvedEmptyDirs) {
  if ((Test-Path -LiteralPath $dir) -and
      -not ((Get-Item -LiteralPath $dir -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -and
      @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue).Count -eq 0) {
    Remove-Item -LiteralPath $dir -Force
  }
}
```

---

## Common PowerShell pitfall

Inside `try { ... } catch { ... }`, `$_` is replaced by the error record. Always
capture `$lnkPath = $lnkFile.FullName` before the `try` block when logging items
that need elevation.
