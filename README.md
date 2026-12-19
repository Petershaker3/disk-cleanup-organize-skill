# disk-cleanup-organize-skill

> **English** below / [العربية بالأسفل](#العربية)

An Agent Skill (compatible with **OpenCode**, **Antigravity**, and any agent supporting `~/.agents/skills/`) for safely **analyzing, cleaning, moving, and organizing Windows partitions**.

**Core principle: organize ≠ delete.** Clean only what is proven safe and explicitly confirmed by the user; move between partitions using directory junctions so existing paths keep working; update environment variables when reorganizing dev toolchains; and verify integrity before claiming success.

## What's inside

```text
skills/disk-cleanup-organize/
└── SKILL.md    # Rules, safety tiers, workflow, and verified PowerShell snippets
```

## Key features

- **Safety-tiered findings** before touching anything:
  - `🟢 Safe` (regenerates): Temp, updater caches, build artifacts (`target/`, `debug/`), package/browser caches.
  - `🟡 Check first` (does not regenerate): duplicate archives (verified against extracted folder counts & uncompressed bytes), empty folders, logs, backups, old installers, unknown large files.
  - `🔴 Admin / system`: batched into **one** elevated PowerShell script with logging (`DISM /StartComponentCleanup` for `WinSxS`, never direct delete).
- **Safe cross-partition moves with junctions** — captures baseline file count/bytes before moving, recovers ACL-split moves safely via `takeown`/`icacls` + re-running `robocopy /E /MOVE` + verifying counts before removing empty sources.
- **Env-bound dev toolchain protection** — checks `Process`/`User`/`Machine` scopes and running processes (`cargo`, `rustc`, `node`, `java`, `python`), defers if locked, updates env vars in the same step, and smoke-tests binaries from the new path.
- **Collision & Windows-specific guardrails** — detects existing junction targets, OneDrive-redirected folders, case-insensitive folder matches (`backups` vs `Backups`), existing target folder name collisions, and `WizTree /admin=0` fallback sizing via `robocopy /L`.
- **Mandatory Integrity Gate** — verifies file counts/bytes, junction targets, CLI tool smoke tests, before/after drive free space, and cleans temporary analysis files.

Works alongside `disk-space-analyzer` (for WizTree CSV analysis scripts).

## Install

### OpenCode

```powershell
Copy-Item -Recurse "skills\disk-cleanup-organize" "$env:USERPROFILE\.config\opencode\skills\"
```

### Shared Agents (`~/.agents/skills/`)

```powershell
Copy-Item -Recurse "skills\disk-cleanup-organize" "$env:USERPROFILE\.agents\skills\"
```

## License

[MIT](LICENSE)

---

<div dir="rtl" style="text-align: right;">

## العربية

مهارة لوكلاء البرمجة (`OpenCode` و `Antigravity` وأي أداة تدعم `~/.agents/skills/`) لتنظيف وترتيب بارتشنات `Windows` بأمان.

**المبدأ الأساسي: الترتيب مش حذف.** المهارة بتفحص الأول للقراءة فقط، وتقسّم النتائج حسب مستوى الأمان، وما بتمسحش أي ملف من غير موافقة صريحة منك، وبتحمي المسارات بـ `Junctions` وبتحدّث متغيرات البيئة (`env vars`) لما تنقل أدوات تطوير، وبتنفذ فحص سلامة إلزامي قبل ما تقول "خلصت".

### أهم اللي بتغطيه

- **تقسيم النتائج لـ 3 مستويات أمان:** `🟢` آمن (بيتجدد تلقائياً)، `🟡` يحتاج مراجعة وتأكيد (أرشيفات مكررة بعد التحقق، مجلدات فاضية، نسخ احتياطية، ملفات ضخمة مجهولة)، `🔴` نظام/أدمن (في سكربت UAC واحد فقط مع لوج).
- **نقل آمن بين البارتشنات بـ `Junctions`:** بياخد عدد وحجم الملفات قبل النقل، ولو حصل فشل صلاحيات (`ACL`) بيصلّح الصلاحيات ويعيد `robocopy /E /MOVE` ويتحقق من التطابق قبل حذف أي مصدر فاضي.
- **حماية أدوات التطوير والملفات الحساسة:** بيفحص متغيرات البيئة والعمليات الشغالة (`cargo`, `rustc`, `node`, `java`, `python`)، ومجلدات `OneDrive`، وتطابق حالة الحروف في ويندوز، وتعارض الأسماء جوه مجلدات الفئات.
- **بديل تلقائي لـ `WizTree`:** لو `WizTree /admin=0` ما طلعش ملف CSV، بيستخدم `robocopy /L` لحساب أحجام المجلدات بسرعة وأمان.
- **فحص سلامة إلزامي (`Integrity Gate`)** في النهاية + عرض المساحة قبل وبعد.

### التثبيت

```powershell
# لـ OpenCode
Copy-Item -Recurse "skills\disk-cleanup-organize" "$env:USERPROFILE\.config\opencode\skills\"

# لـ Shared Agents (~/.agents/skills/)
Copy-Item -Recurse "skills\disk-cleanup-organize" "$env:USERPROFILE\.agents\skills\"
```

</div>
