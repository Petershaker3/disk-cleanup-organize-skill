# disk-cleanup-organize-skill

> **Version:** `v1.2.0` · [Changelog](CHANGELOG.md) · **English** below · [العربية بالأسفل](#العربية)

An **Agent Skill** for safely **analyzing, cleaning, moving, and organizing Windows partitions** — plus optional **dead shortcuts, empty folders, app leftovers, and surgical registry cleanup** — compatible with **OpenCode**, **Antigravity**, **Claude Code**, **Codex**, and any agent supporting `~/.agents/skills/`.

> **Core principle: organize ≠ delete.**
> Inspect read-only first, group findings by safety tier, never delete without explicit confirmation, move across partitions with directory junctions so existing paths keep working, update environment variables when relocating dev toolchains, and pass an integrity gate before reporting done.

---

## Table of contents

- [What's inside](#whats-inside)
- [Requirements](#requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Safety tiers](#safety-tiers)
- [Workflow](#workflow)
- [Built-in guardrails](#built-in-guardrails)
- [License](#license)
- [العربية](#العربية)

---

## What's inside

```text
disk-cleanup-organize-skill/
├── skills/
│   └── disk-cleanup-organize/
│       ├── SKILL.md                         # Core rules, safety tiers, workflow (v1.2.0)
│       ├── references/
│       │   └── deep-clean-windows.md        # Dead shortcuts, empty folders, leftovers & registry guide
│       └── scripts/
│           └── scan-remnants.ps1            # Read-only dry-run scanner (never deletes)
├── .gitignore
├── CHANGELOG.md                             # Keep a Changelog history
├── LICENSE                                  # MIT
└── README.md
```

## Requirements

| Requirement | Notes |
|---|---|
| **Windows 10 / 11** | Built for NTFS drives, directory junctions, and Windows ACLs |
| **PowerShell 5.1+** | Default Windows PowerShell is supported (no pwsh 7+ required) |
| **WizTree** *(optional)* | Recommended for fast CSV scans alongside the `disk-space-analyzer` skill |
| **Fallback built in** | If `WizTree /admin=0` outputs no CSV, the skill falls back to `robocopy /L` |

---

## Installation

### Option 1 — Quick install (`npx skills`)

```powershell
npx skills add Petershaker3/disk-cleanup-organize-skill
```

### Option 2 — Clone & install manually (PowerShell)

First, clone the repository:

```powershell
git clone https://github.com/Petershaker3/disk-cleanup-organize-skill.git
cd disk-cleanup-organize-skill
```

Then copy the skill folder to your agent's skills directory:

```powershell
# OpenCode
New-Item -ItemType Directory -Force "$env:USERPROFILE\.config\opencode\skills" | Out-Null
Copy-Item -Recurse -Force "skills\disk-cleanup-organize" "$env:USERPROFILE\.config\opencode\skills\"

# Shared Agents (~/.agents/skills/ — Antigravity, Codex, etc.)
New-Item -ItemType Directory -Force "$env:USERPROFILE\.agents\skills" | Out-Null
Copy-Item -Recurse -Force "skills\disk-cleanup-organize" "$env:USERPROFILE\.agents\skills\"

# Claude Code
New-Item -ItemType Directory -Force "$env:USERPROFILE\.claude\skills" | Out-Null
Copy-Item -Recurse -Force "skills\disk-cleanup-organize" "$env:USERPROFILE\.claude\skills\"
```

### Install paths at a glance

| Tool | Target directory |
|---|---|
| **OpenCode** | `%USERPROFILE%\.config\opencode\skills\disk-cleanup-organize\SKILL.md` |
| **Shared Agents** (Antigravity, Codex, etc.) | `%USERPROFILE%\.agents\skills\disk-cleanup-organize\SKILL.md` |
| **Claude Code** | `%USERPROFILE%\.claude\skills\disk-cleanup-organize\SKILL.md` |
| **Workspace-local** (single project) | `<project>\.agents\skills\disk-cleanup-organize\SKILL.md` |

### Verify installation

```powershell
Test-Path "$env:USERPROFILE\.config\opencode\skills\disk-cleanup-organize\SKILL.md"
Test-Path "$env:USERPROFILE\.agents\skills\disk-cleanup-organize\SKILL.md"
```

### Update

```powershell
cd disk-cleanup-organize-skill
git pull
# Then re-run the Copy-Item command above for your tool
```

### Uninstall

```powershell
Remove-Item -Recurse -Force "$env:USERPROFILE\.config\opencode\skills\disk-cleanup-organize" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "$env:USERPROFILE\.agents\skills\disk-cleanup-organize" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "$env:USERPROFILE\.claude\skills\disk-cleanup-organize" -ErrorAction SilentlyContinue
```

> **Companion skill (recommended):** Pair with `disk-space-analyzer` for WizTree CSV export and `analyze_disk.py` reporting.

---

## Usage

Once installed, the skill triggers automatically from natural prompts — no slash command required:

- *"C: only has 3 GB free — analyze it and show me what's safe to clean."*
- *"Organize E: into clean category folders without breaking any paths."*
- *"Move my large tool folders from C: to E: using junctions."*
- *"Scan for dead shortcuts, app leftovers, and stale registry keys (dry-run first)."*
- *"نظّف بارتشن D ورتّبه من غير ما تمسح حاجة إلا بموافقتي."*

### Deep-clean dry-run scanner (`v1.2.0`)

```powershell
# Read-only scan (hides folders modified in the last 30 days by default)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "skills\disk-cleanup-organize\scripts\scan-remnants.ps1"

# Also scan data drives for empty folders (bounded depth)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "skills\disk-cleanup-organize\scripts\scan-remnants.ps1" -EmptyRoots 'D:\,E:\' -EmptyMaxDepth 3

# Include recent folders or export JSON
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "skills\disk-cleanup-organize\scripts\scan-remnants.ps1" -IncludeRecent -AsJson
```

---

## Safety tiers

Nothing is deleted until you confirm the specific tier or items.

| Tier | Description | Examples | Action |
|---|---|---|---|
| **🟢 Safe** | Regenerates automatically | Temp (excluding script workdir), updater caches, `*.old`, build artifacts (`target/`, `debug/`), browser/package caches | One non-elevated script after confirmation |
| **🟡 Check first** | Does **not** regenerate | Duplicate archives (verified by entry count + uncompressed bytes vs extracted folder), empty folders (verified with `-Force` & non-reparse), logs, backups, old installers, unknown large files | Investigated with evidence, then confirmed |
| **🔴 Admin / system** | Requires elevation or OS tool | `WinSxS` (`DISM /StartComponentCleanup` only), `SoftwareDistribution`, Windows logs. (`pagefile.sys` / `hiberfil.sys` skipped unless asked; `Program Files` / `WindowsApps` never wiped) | Batched into **one** elevated PowerShell script with logging |

---

## Workflow

1. **Measure & analyze** — Check free space per drive (`Get-PSDrive`), export WizTree CSV (or fall back to `robocopy /L`), drill into the biggest folders.
2. **Survey (read-only)** — List loose root items, existing junctions/reparse points, OneDrive redirection, env bindings, running processes, duplicate archive matches, and forensics on unknown large files.
3. **Present one plan** — Group findings by safety tier with sizes, blockers, and expected reclaim; ask **one** multi-select question.
4. **Clean approved items** — Execute non-elevated deletions for confirmed `🟢` (and confirmed `🟡`) items, preserving the script workdir if staging elevated work.
5. **Move off `C:` with junctions** — Capture baseline count/bytes **first**, move cross-partition, verify counts/bytes, and queue ACL-split failures for the elevated batch.
6. **One elevated batch** — Fix ACLs, re-run `robocopy /E /MOVE`, verify source=0 & dest=baseline, remove empty source dirs, create junctions, and run approved `🔴` cleanup.
7. **Organize the data-drive root** — Group into clear categories (e.g. `Games\`, `Projects\`, `Apps\`, `DevEnv\`, `Phone-Firmware\`, `Installers\`, `Backups\`, `Media\`), skipping system folders and case-insensitive self-moves.
8. **Integrity gate (mandatory)** — Verify file counts/bytes, junction `ReparsePoint` targets, CLI smoke tests (`java`, `rustc`, etc.), before/after free space, and delete temporary CSV/log files.

---

## Built-in guardrails

- **No silent data loss on ACL-split moves** — Never runs `rd /s /q` until `robocopy /E /MOVE` is re-run after `takeown`/`icacls`, `$LASTEXITCODE -lt 8`, source file count is `0`, and destination matches the pre-move baseline.
- **Urgency-resistant** — Even *"delete everything big and unused"* triggers read-only recon and one confirmation prompt first.
- **Env-bound dev toolchains** — Checks `Process`, `User`, and `Machine` scopes and defers instead of killing active processes (`cargo`, `rustc`, `node`, `java`, `python`).
- **Existing junctions & OneDrive protection** — Refuses to dump unrelated apps into a single-folder junction target or replace OneDrive-redirected folders with junctions.
- **Windows path traps** — Handles case-insensitive matches (`backups` vs `Backups`), existing target folder name collisions (adds a suffix like `-2026` instead of merging blindly), and stderr output during CLI smoke tests (e.g. `java -version`).
- **Unknown file forensics** — Distinguishes `UnauthorizedAccessException` from active locks, checks SQLite sidecars (`-wal`, `-shm`), and searches for active twins in `%USERPROFILE%`, `%LOCALAPPDATA%`, and `%APPDATA%`.

---

## Versioning & Releases

This project follows [Semantic Versioning](https://semver.org/) (`MAJOR.MINOR.PATCH`) and [Keep a Changelog](https://keepachangelog.com/):

- **Git tags** (`v1.0.0`, `v1.1.0`, ...) are the source of truth, synced with `version` in `SKILL.md`.
- Full release notes live in [CHANGELOG.md](CHANGELOG.md) and [GitHub Releases](https://github.com/Petershaker3/disk-cleanup-organize-skill/releases).

## License

[MIT](LICENSE)

---

<a id="العربية"></a>
<div dir="rtl" style="text-align: right;">

# disk-cleanup-organize-skill — بالعربي

> **الإصدار:** `v1.2.0` · [سجل التغييرات](CHANGELOG.md)

مهارة لوكلاء البرمجة لتنظيف وترتيب بارتشنات `Windows` بأمان — بالإضافة لفحص وتنظيف **الاختصارات الميتة والفولدرات الفاضية وبواقي البرامج والريجستري الميت بنطاق جراحي آمن** — متوافقة مع `OpenCode` و `Antigravity` و `Claude Code` و `Codex` وأي أداة تدعم `~/.agents/skills/`.

> **المبدأ الأساسي: الترتيب مش حذف.**
> افحص للقراءة فقط الأول، قسّم النتائج حسب مستوى الأمان، ما تمسحش أي ملف من غير موافقة صريحة، انقل بين البارتشنات بـ `Junctions` عشان المسارات القديمة تفضل شغالة، حدّث متغيرات البيئة لو نقلت أدوات تطوير، وتأكد من سلامة كل حاجة قبل ما تقول "خلصت".

---

## المتطلبات

| المتطلب | ملاحظة |
|---|---|
| `Windows 10 / 11` | مصممة لأقراص `NTFS` و الـ `Junctions` وصلاحيات `ACL` |
| `PowerShell 5.1+` | بتشتغل على PowerShell الافتراضي في ويندوز |
| `WizTree` *(اختياري)* | ممتاز للفحص السريع مع مهارة `disk-space-analyzer` |
| **بديل مدمج** | لو `WizTree /admin=0` ما طلعش CSV، بتستخدم `robocopy /L` تلقائياً |

---

## طريقة التثبيت

### الطريقة الأولى — أمر واحد (`npx skills`)

```powershell
npx skills add Petershaker3/disk-cleanup-organize-skill
```

### الطريقة الثانية — `git clone` ثم نسخ يدوي (PowerShell)

أولاً اعمل `clone` للريبو:

```powershell
git clone https://github.com/Petershaker3/disk-cleanup-organize-skill.git
cd disk-cleanup-organize-skill
```

بعدين انسخ المهارة لمسار الأداة اللي بتستخدمها:

```powershell
# OpenCode
New-Item -ItemType Directory -Force "$env:USERPROFILE\.config\opencode\skills" | Out-Null
Copy-Item -Recurse -Force "skills\disk-cleanup-organize" "$env:USERPROFILE\.config\opencode\skills\"

# Shared Agents (~/.agents/skills/ — Antigravity و Codex وغيرها)
New-Item -ItemType Directory -Force "$env:USERPROFILE\.agents\skills" | Out-Null
Copy-Item -Recurse -Force "skills\disk-cleanup-organize" "$env:USERPROFILE\.agents\skills\"

# Claude Code
New-Item -ItemType Directory -Force "$env:USERPROFILE\.claude\skills" | Out-Null
Copy-Item -Recurse -Force "skills\disk-cleanup-organize" "$env:USERPROFILE\.claude\skills\"
```

### ملخص مسارات التثبيت

| الأداة | المسار النهائي |
|---|---|
| `OpenCode` | `%USERPROFILE%\.config\opencode\skills\disk-cleanup-organize\SKILL.md` |
| `Shared Agents` (`Antigravity` / `Codex`) | `%USERPROFILE%\.agents\skills\disk-cleanup-organize\SKILL.md` |
| `Claude Code` | `%USERPROFILE%\.claude\skills\disk-cleanup-organize\SKILL.md` |
| **مشروع واحد فقط** | `<project>\.agents\skills\disk-cleanup-organize\SKILL.md` |

### التأكد من التثبيت

```powershell
Test-Path "$env:USERPROFILE\.config\opencode\skills\disk-cleanup-organize\SKILL.md"
Test-Path "$env:USERPROFILE\.agents\skills\disk-cleanup-organize\SKILL.md"
```

### التحديث

```powershell
cd disk-cleanup-organize-skill
git pull
# ثم أعد تنفيذ أمر Copy-Item الخاص بأداتك
```

### الحذف

```powershell
Remove-Item -Recurse -Force "$env:USERPROFILE\.config\opencode\skills\disk-cleanup-organize" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "$env:USERPROFILE\.agents\skills\disk-cleanup-organize" -ErrorAction SilentlyContinue
Remove-Item -Recurse -Force "$env:USERPROFILE\.claude\skills\disk-cleanup-organize" -ErrorAction SilentlyContinue
```

> **نصيحة:** استخدمها جنب مهارة `disk-space-analyzer` عشان تستفيد من سكربتات تحليل تقارير `WizTree`.

---

## الاستخدام

بعد التثبيت، المهارة بتشتغل تلقائياً لما تطلب أي حاجة زي:

- *"بارتشن C فاضل فيه 3 جيجا بس — افحصه وقولي إيه الآمن يتمسح."*
- *"رتّب بارتشن E في فولدرات منظمة من غير ما تكسر أي مسار."*
- *"انقل فولدرات الأدوات الكبيرة من C لـ E بـ Junction."*
- *"افحص الاختصارات الميتة وبواقي البرامج والريجستري الميت (قراءة فقط الأول)."*
- *"نظّف بارتشن D ورتّبه بموافقتي الأول."*

### فاحص البواقي والفولدرات الفاضية (`v1.2.0` — قراءة فقط)

```powershell
# فحص آمن لا يحذف شيئاً (يستبعد المجلدات المعدّلة في آخر 30 يوم افتراضياً)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "skills\disk-cleanup-organize\scripts\scan-remnants.ps1"

# فحص الفولدرات الفاضية على أقراص البيانات أيضاً (بعمق محدد)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "skills\disk-cleanup-organize\scripts\scan-remnants.ps1" -EmptyRoots 'D:\,E:\' -EmptyMaxDepth 3
```

---

## نظام الإصدارات

يتبع المشروع [Semantic Versioning](https://semver.org/) (`MAJOR.MINOR.PATCH`):

- كل إصدار له `git tag` رسمي (`v1.0.0`, `v1.1.0`, ...) متزامن مع حقل `version` في `SKILL.md`.
- راجع [CHANGELOG.md](CHANGELOG.md) أو صفحة [GitHub Releases](https://github.com/Petershaker3/disk-cleanup-organize-skill/releases) للتفاصيل.

---

## مستويات الأمان

مفيش أي ملف بيتمسح غير بعد موافقتك الصريحة.

| المستوى | الوصف | أمثلة | الإجراء |
|---|---|---|---|
| **🟢 آمن** | بيتجدد تلقائياً | `Temp` (بدون مجلد السكربت)، كاش المحدّثين، `*.old`، مخلفات البناء (`target/`, `debug/`)، كاش المتصفح والحزم | سكربت واحد بدون أدمن بعد الموافقة |
| **🟡 راجعه الأول** | **مش** بيتجدد لوحده | أرشيفات مكررة (بعد التحقق من العدد والحجم غير المضغوط)، مجلدات فاضية (بـ `-Force` وغير `ReparsePoint`)، `logs`، نسخ احتياطية، مثبتات قديمة، ملفات ضخمة مجهولة | يُفحص بالأدلة ثم يُعرض عليك |
| **🔴 أدمن / نظام** | يحتاج صلاحيات أو أداة ويندوز | `WinSxS` (بـ `DISM /StartComponentCleanup` فقط)، `SoftwareDistribution`، سجلات ويندوز. (`pagefile.sys` و `hiberfil.sys` متسابين إلا لو طلبتهم؛ `Program Files` و `WindowsApps` ممنوع لمسهم) | سكربت `UAC` واحد فقط مع ملف لوج |

---

## خطوات العمل

1. **القياس والتحليل** — معرفة المساحة الفاضية (`Get-PSDrive`) + تصدير `WizTree` (أو بديل `robocopy /L`) وتحليل أكبر الفولدرات.
2. **مسح شامل للقراءة فقط** — فحص الجذر، الـ `Junctions` الموجودة، `OneDrive`، متغيرات البيئة، العمليات الشغالة، تطابق الأرشيفات، وفحص الملفات الضخمة المجهولة.
3. **عرض خطة واحدة** — مرتبة حسب مستويات الأمان مع الأحجام وأي عوائق + سؤال اختيار متعدد واحد.
4. **تنظيف العناصر المعتمدة** — تنفيذ حذف `🟢` (وما وافقت عليه من `🟡`) مع حماية مجلد السكربت داخل `%TEMP%`.
5. **النقل من `C:` بـ `Junctions`** — حفظ عدد وحجم الملفات **قبل** النقل، التحقق بعد النقل، وتأجيل أي فشل صلاحيات (`ACL`) لمرحلة الأدمن.
6. **دفعة أدمن واحدة** — إصلاح الصلاحيات + إعادة `robocopy /E /MOVE` + التحقق من التطابق قبل حذف المصدر الفاضي + إنشاء الـ `Junctions` + تنظيف `🔴` المعتمد.
7. **ترتيب جذر القرص** — تقسيم الفولدرات لفئات واضحة (مع احترام مجلدات النظام، وعدم دمج المجلدات المتعارضة في الاسم، وتجاهل تطابق حالة الحروف زي `backups` و `Backups`).
8. **فحص السلامة الإلزامي (`Integrity Gate`)** — مطابقة الأعداد والأحجام، فحص روابط `ReparsePoint`، اختبار الأدوات (`java`, `rustc`...)، عرض المساحة قبل وبعد، وحذف الملفات المؤقتة.

---

## الرخصة

[MIT](LICENSE)

</div>
