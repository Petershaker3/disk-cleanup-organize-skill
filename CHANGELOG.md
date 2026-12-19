# Changelog

All notable changes to **disk-cleanup-organize-skill** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.0] - 2026-12-19

### Added
- **Empty folders detection** in `skills/disk-cleanup-organize/scripts/scan-remnants.ps1`:
  - Bounded read-only scan with `-EmptyRoots` (default: User `Desktop`, `Documents`, `Downloads`), `-EmptyMaxDepth` (default: `3`), and `-TopEmpty` (default: `40`).
  - Strictly checks `Get-ChildItem -Force` count `0` (including hidden/system files) and skips `ReparsePoint`, `System`, OS folders, and dev internals (`.git`, `node_modules`, `target`, `venv`, `.gradle`, `bin`, `obj`, etc.).
- **Empty folders section** in `skills/disk-cleanup-organize/references/deep-clean-windows.md` with placeholder-folder warnings and a re-verified safe deletion snippet.

### Changed
- Bumped `version: 1.2.0` in `SKILL.md` and updated `README.md` (EN / AR) with empty-folder scanning examples.

## [1.1.0] - 2026-12-19

### Added
- **Read-only remnants scanner** (`skills/disk-cleanup-organize/scripts/scan-remnants.ps1`) detecting:
  - Dead `.lnk` shortcuts across User/Public Desktop, Start Menu, Startup, and Taskbar pinned folders (skipping empty targets, shell links, UNC paths, and unmounted drives).
  - Potential uninstalled app leftover folders in `ProgramData`, `%LOCALAPPDATA%`, and `%APPDATA%` with size, age, and confidence metadata.
  - Surgical dead registry references (`Uninstall` ghost entries, dead `Run`/`RunOnce`, broken `App Paths`) while excluding `SystemComponent=1` and `WindowsInstaller=1`.
- **Deep clean reference** (`skills/disk-cleanup-organize/references/deep-clean-windows.md`) covering Microsoft's registry-cleaner policy, allowed vs forbidden registry scopes, mandatory `reg export` backups, optional System Restore Point, and rollback commands.
- **Real-world false-positive guards** discovered during live Windows dry-run testing:
  - 30-day recency gate (`-MinAgeDays 30`, override with `-IncludeRecent`) to avoid flagging active portable/CLI tools.
  - Segment-based whitelist matching for dotted/hyphenated names (e.g. `ai.opencode.desktop`) plus `npm`, `ms-playwright-mcp`, and common dev/runtime folders.
  - Environment-variable relocation detection (`POSSIBLE_RELOCATION`) for `Uninstall` entries whose toolchains were moved (e.g. `Rustup`).
  - Full non-truncated output (`Format-List`) for dead shortcuts and registry keys.
- `version` metadata field in `SKILL.md` frontmatter matching the Git release tag.

### Changed
- Reorganized `SKILL.md` to reference Phase B deep clean (`references/deep-clean-windows.md` and `scripts/scan-remnants.ps1`) without bloating the core workflow.
- Updated `README.md` (EN / AR) with `v1.1.0` capabilities, repository tree, and Semantic Versioning notes.

## [1.0.0] - 2026-12-19

### Added
- Initial public release of **disk-cleanup-organize-skill** for Windows.
- Safety-tiered disk cleanup workflow (`🟢 Safe` / `🟡 Check first` / `🔴 Admin / system`).
- Safe cross-partition moves with directory junctions and ACL-split `robocopy /E /MOVE` recovery.
- Env-bound dev toolchain protection, running-process deferral, OneDrive guardrails, case-insensitive Windows path handling, and target name collision protection.
- `WizTree /admin=0` fallback folder sizing via `robocopy /L`.
- Mandatory Integrity Gate and bilingual `README.md` (English / Arabic) with complete installation instructions.
