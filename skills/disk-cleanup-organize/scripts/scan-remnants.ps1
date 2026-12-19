#Requires -Version 5.1
<#
.SYNOPSIS
    Read-only dry-run scanner for Windows dead shortcuts, potential uninstalled
    app leftover folders, empty folders, and surgical dead registry references.
    NEVER deletes or modifies any file or registry key.
.PARAMETER MinAgeDays
    Hide AppData/ProgramData folders modified within the last N days (default: 30)
    to avoid flagging active portable/CLI/dev tools.
.PARAMETER IncludeRecent
    Show recently modified candidate folders as well (overrides MinAgeDays filter).
.PARAMETER EmptyRoots
    Comma-separated directories to scan for empty folders (default: Desktop, Documents, Downloads).
    Example: -EmptyRoots 'D:\,E:\'
.PARAMETER EmptyMaxDepth
    Maximum recursion depth when scanning for empty folders (default: 3).
.PARAMETER TopLeftovers
    Maximum number of candidate leftover folders to display in console output (default: 25).
.PARAMETER TopEmpty
    Maximum number of empty folders to display in console output (default: 40).
.PARAMETER AsJson
    Output structured JSON instead of console tables.
#>
param(
    [int]$MinAgeDays = 30,
    [switch]$IncludeRecent,
    [string]$EmptyRoots = '',
    [int]$EmptyMaxDepth = 3,
    [int]$TopLeftovers = 25,
    [int]$TopEmpty = 40,
    [switch]$AsJson
)

$ErrorActionPreference = 'Continue'

function Resolve-ExePath {
    param([string]$RawCommand)
    if ([string]::IsNullOrWhiteSpace($RawCommand)) { return $null }
    $cmd = [Environment]::ExpandEnvironmentVariables($RawCommand.Trim())
    # Skip wrapper commands referencing built-in Windows hosts
    if ($cmd -match '^(msiexec|rundll32|regsvr32|cmd\.exe|powershell|pwsh|wscript|cscript)(\.exe)?\b') { return $null }
    if ($cmd -match '^"([^"]+)"') {
        $p = $Matches[1]
    } elseif ($cmd -match '^([A-Za-z]:\\[^"]*?\.(exe|bat|cmd|msi|com|scr))(\s|$)') {
        $p = $Matches[1]
    } elseif ($cmd -match '^([A-Za-z]:\\[^\s]+)') {
        $p = $Matches[1]
    } else {
        return $null
    }
    $p = $p.Trim().TrimEnd(',')
    $p = $p -replace ',\s*-?\d+$', ''
    if ($p -match '^[A-Za-z]:\\') { return $p }
    return $null
}

function Test-DriveMounted {
    param([string]$Path)
    if ($Path -match '^([A-Za-z]):\\') {
        return [System.IO.Directory]::Exists($Matches[1] + ':\')
    }
    # Skip UNC/network paths to avoid hangs
    if ($Path -match '^\\\\') { return $false }
    return $true
}

# Collect env-bound folder hints across scopes (to detect relocated dev tools like Rustup)
$envValues = New-Object System.Collections.Generic.List[object]
foreach ($scope in 'Process','User','Machine') {
    [Environment]::GetEnvironmentVariables($scope).GetEnumerator() | ForEach-Object {
        $v = [string]$_.Value
        if ($v -match '[A-Za-z]:\\') {
            $envValues.Add([pscustomobject]@{ Scope = $scope; Key = [string]$_.Key; Value = $v })
        }
    }
}

# ==============================================================================
# 1. DEAD SHORTCUTS (.lnk)
# ==============================================================================
$shortcutRoots = @(
    [pscustomobject]@{ Label = 'User Desktop';       Path = [Environment]::GetFolderPath('Desktop') }
    [pscustomobject]@{ Label = 'Public Desktop';     Path = [Environment]::GetFolderPath('CommonDesktopDirectory') }
    [pscustomobject]@{ Label = 'User Start Menu';    Path = [Environment]::GetFolderPath('Programs') }
    [pscustomobject]@{ Label = 'Public Start Menu';  Path = [Environment]::GetFolderPath('CommonPrograms') }
    [pscustomobject]@{ Label = 'User Startup';       Path = [Environment]::GetFolderPath('Startup') }
    [pscustomobject]@{ Label = 'Public Startup';     Path = [Environment]::GetFolderPath('CommonStartup') }
    [pscustomobject]@{ Label = 'Taskbar Pinned';     Path = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar' }
)

$wsh = New-Object -ComObject WScript.Shell
$deadShortcuts = New-Object System.Collections.Generic.List[object]
$skippedUnmounted = 0
$totalShortcuts = 0

foreach ($root in $shortcutRoots) {
    if (-not $root.Path -or -not (Test-Path -LiteralPath $root.Path)) { continue }
    $links = Get-ChildItem -LiteralPath $root.Path -Filter '*.lnk' -Recurse -File -Force -ErrorAction SilentlyContinue
    foreach ($lnkFile in $links) {
        $totalShortcuts++
        $lnkPath = $lnkFile.FullName
        try {
            $sc = $wsh.CreateShortcut($lnkPath)
            $rawTarget = $sc.TargetPath
            if ([string]::IsNullOrWhiteSpace($rawTarget)) { continue }
            $target = [Environment]::ExpandEnvironmentVariables($rawTarget)
            if ($target -notmatch '^[A-Za-z]:\\') { continue }
            if (-not (Test-DriveMounted $target)) {
                $skippedUnmounted++
                continue
            }
            if (-not (Test-Path -LiteralPath $target)) {
                $deadShortcuts.Add([pscustomobject]@{
                    Location  = $root.Label
                    Shortcut  = $lnkPath
                    Target    = $target
                    LastWrite = $lnkFile.LastWriteTime.ToString('yyyy-MM-dd')
                })
            }
        } catch {
            # Ignore unreadable shortcuts
        }
    }
}

# ==============================================================================
# 2. INSTALLED APPS INDEX (Uninstall + Running Procs)
# ==============================================================================
$uninstallRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

$installedEntries = Get-ItemProperty -Path $uninstallRoots -ErrorAction SilentlyContinue
$tokens = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

foreach ($entry in $installedEntries) {
    foreach ($field in @($entry.DisplayName, $entry.Publisher)) {
        if (-not [string]::IsNullOrWhiteSpace($field)) {
            $clean = $field.Trim()
            [void]$tokens.Add($clean)
            $clean -split '[\s\-_.,()]+' | Where-Object { $_.Length -ge 3 } | ForEach-Object {
                [void]$tokens.Add($_)
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($entry.InstallLocation)) {
        $loc = $entry.InstallLocation.Trim().Trim('"').TrimEnd('\')
        if ($loc) {
            $leaf = Split-Path -Path $loc -Leaf -ErrorAction SilentlyContinue
            if ($leaf -and $leaf.Length -ge 3) { [void]$tokens.Add($leaf) }
        }
    }
}

# Also protect running process names and folders (active portable apps)
Get-Process -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_.ProcessName.Length -ge 3) { [void]$tokens.Add($_.ProcessName) }
    if ($_.Path) {
        $dir = Split-Path -Path $_.Path -Parent -ErrorAction SilentlyContinue
        if ($dir) {
            $leaf = Split-Path -Path $dir -Leaf -ErrorAction SilentlyContinue
            if ($leaf -and $leaf.Length -ge 3) { [void]$tokens.Add($leaf) }
        }
    }
}

# ==============================================================================
# 3. POTENTIAL LEFTOVER APP FOLDERS (ProgramData / LocalAppData / Roaming)
# ==============================================================================
# Exact + dot/hyphen/underscore segment whitelist for OS, runtimes, dev tools & CLIs
$exactWhitelist = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
@(
    'Microsoft','Windows','Packages','Publishers','Package Cache','Common Files',
    'Application Data','Desktop','Documents','Templates','Start Menu','Startup',
    'Temp','Tmp','CrashDumps','ConnectedDevicesPlatform','Comms','D3DSCache',
    'Diagnostics','ElevatedDiagnostics','Google','Mozilla','Mozilla-1de4eec8-1241-4177-a864-e594e8d1fb38',
    'NVIDIA','NVIDIA Corporation','AMD','ATI','Intel','Realtek','Adobe',
    'VirtualStore','PlaceholderTileLogoFolder','PeerDistRepub','Programs',
    'SquirrelTemp','PackageManagement','WindowsApps','USOPrivate','USOShared',
    'ssh','SoftwareDistribution','regid.1991-06.com.microsoft','OneDrive',
    'Microsoft Help','IdentityNexusIntegration','History','FontCache','cache',
    'npm','npm-cache','npm-global','npx','nvm','volta','fnm','pip','uv','pyenv',
    'conda','IconCache','Low','CEFCache','DBG','dotnet','NuGet','Yarn','pnpm',
    'cargo','rustup','node-gyp','Python','git','Go','bun','tauri','playwright',
    'ms-playwright','ms-playwright-mcp','puppeteer','OpenAI','Anthropic','claude',
    'codex','cursor','zed','obsidian','FirefoxPWA','LocalSend','Discord',
    'Telegram Desktop','Slack','Spotify','Steam','Epic','UnrealEngine','DirectX',
    'Vulkan','OpenGL','Apple','Apple Computer','iTunes','Docker','WSL','OpenSSH',
    'Chocolatey','choco','winget','WinGet','Code','VisualStudio','JetBrains',
    'InstallShield Installation Information','WindowsHolographicDevices',
    'Windows Defender','Windows Defender Advanced Threat Protection',
    'antigravity','opencode','t3code','t3','tinyruntime'
) | ForEach-Object { [void]$exactWhitelist.Add($_) }

# Segment tokens matched inside dotted/hyphenated names (e.g. ai.opencode.desktop -> opencode)
$segmentWhitelist = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
@(
    'microsoft','windows','google','mozilla','nvidia','intel','adobe','playwright',
    'openai','anthropic','claude','codex','cursor','opencode','antigravity',
    't3code','vscode','jetbrains','docker','chocolatey','winget','steam','epic',
    'firefoxpwa','dotnet','nuget','python','cargo','rustup','tauri'
) | ForEach-Object { [void]$segmentWhitelist.Add($_) }

$appRoots = @(
    [pscustomobject]@{ Label = 'ProgramData';  Path = $env:ProgramData }
    [pscustomobject]@{ Label = 'LocalAppData'; Path = $env:LOCALAPPDATA }
    [pscustomobject]@{ Label = 'AppData';      Path = $env:APPDATA }
)

$leftovers = New-Object System.Collections.Generic.List[object]
$skippedRecent = 0

foreach ($ar in $appRoots) {
    if (-not $ar.Path -or -not (Test-Path -LiteralPath $ar.Path)) { continue }
    $dirs = Get-ChildItem -LiteralPath $ar.Path -Directory -Force -ErrorAction SilentlyContinue
    foreach ($d in $dirs) {
        if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($d.Attributes -band [IO.FileAttributes]::System) { continue }
        $name = $d.Name
        if ($name -match '^\.' -or $name -match '^\{[0-9A-Fa-f\-]+\}$') { continue }
        if ($exactWhitelist.Contains($name)) { continue }

        # Segment-based whitelist check (catches ai.opencode.desktop, rune-opencode.stable, etc.)
        $segments = $name -split '[\s\-_.]+'
        $segHit = $false
        foreach ($seg in $segments) {
            if ($seg.Length -ge 3 -and $segmentWhitelist.Contains($seg)) {
                $segHit = $true
                break
            }
        }
        if ($segHit) { continue }

        # Cross-reference installed apps / running processes
        $matched = $false
        $cleanName = ($name -replace '[\s\-_.]', '')
        foreach ($tok in $tokens) {
            if ($tok.Length -lt 4 -and -not $name.Equals($tok, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $cleanTok = ($tok -replace '[\s\-_.]', '')
            if ($cleanTok.Length -lt 3) { continue }
            if ($name.Equals($tok, [StringComparison]::OrdinalIgnoreCase) -or
                $cleanName.Contains($cleanTok) -or
                $cleanTok.Contains($cleanName)) {
                $matched = $true
                break
            }
        }
        if ($matched) { continue }

        # Recency gate: skip recently modified folders unless -IncludeRecent is set
        $ageDays = [int]((Get-Date) - $d.LastWriteTime).TotalDays
        if (-not $IncludeRecent -and $ageDays -lt $MinAgeDays) {
            $skippedRecent++
            continue
        }

        $out = & robocopy.exe $d.FullName 'NULL' /L /E /BYTES /XJ /R:0 /W:0 /NFL /NDL /NJH /NP 2>$null
        $bl = $out | Where-Object { $_ -match '^\s*Bytes\s*:' } | Select-Object -First 1
        $bytes = if ($bl -match 'Bytes\s*:\s*(\d+)') { [int64]$Matches[1] } else { 0 }

        $confidence = if ($ageDays -gt 180) { 'Medium' } elseif ($ageDays -ge $MinAgeDays) { 'Low (check portable)' } else { 'Active/Recent' }

        $leftovers.Add([pscustomobject]@{
            Location   = $ar.Label
            Folder     = $name
            Path       = $d.FullName
            SizeMB     = [math]::Round($bytes / 1MB, 2)
            LastWrite  = $d.LastWriteTime.ToString('yyyy-MM-dd')
            AgeDays    = $ageDays
            Confidence = $confidence
        })
    }
}

# ==============================================================================
# 4. SURGICAL DEAD REGISTRY ENTRIES (Read-only!)
# ==============================================================================
$deadUninstall = New-Object System.Collections.Generic.List[object]
foreach ($entry in $installedEntries) {
    if ($entry.SystemComponent -eq 1) { continue }
    if ($entry.WindowsInstaller -eq 1) { continue }
    if ([string]::IsNullOrWhiteSpace($entry.DisplayName)) { continue }

    $locRaw = if ($entry.InstallLocation) { [Environment]::ExpandEnvironmentVariables($entry.InstallLocation.Trim().Trim('"')) } else { $null }
    $uninstExe = Resolve-ExePath $entry.UninstallString
    $iconExe = Resolve-ExePath $entry.DisplayIcon

    $checks = @()
    if ($locRaw -and $locRaw -match '^[A-Za-z]:\\' -and (Test-DriveMounted $locRaw)) {
        $checks += [pscustomobject]@{ Kind = 'InstallLocation'; Path = $locRaw; Exists = (Test-Path -LiteralPath $locRaw) }
    }
    if ($uninstExe -and (Test-DriveMounted $uninstExe)) {
        $checks += [pscustomobject]@{ Kind = 'UninstallString'; Path = $uninstExe; Exists = (Test-Path -LiteralPath $uninstExe) }
    }
    if ($iconExe -and (Test-DriveMounted $iconExe)) {
        $checks += [pscustomobject]@{ Kind = 'DisplayIcon'; Path = $iconExe; Exists = (Test-Path -LiteralPath $iconExe) }
    }

    if ($checks.Count -gt 0 -and ($checks | Where-Object { $_.Exists }).Count -eq 0) {
        # Detect possible relocation via env vars (e.g. Rustup moved to E:\DevEnv\Rust)
        $note = 'Verify not portable/relocated'
        $nameWords = $entry.DisplayName -split '[\s:\-_,]+' | Where-Object { $_.Length -ge 4 }
        foreach ($ev in $envValues) {
            foreach ($w in $nameWords) {
                if ($ev.Key -match [regex]::Escape($w) -or $ev.Value -match [regex]::Escape($w)) {
                    $note = "POSSIBLE_RELOCATION ($($ev.Key)=$($ev.Value)) — DO NOT DELETE"
                    break
                }
            }
            if ($note -like 'POSSIBLE_RELOCATION*') { break }
        }

        $deadUninstall.Add([pscustomobject]@{
            DisplayName = $entry.DisplayName
            Publisher   = $entry.Publisher
            KeyPath     = ($entry.PSPath -replace '^Microsoft\.PowerShell\.Core\\Registry::', '')
            Missing     = ($checks | ForEach-Object { "$($_.Kind): $($_.Path)" }) -join ' | '
            Note        = $note
        })
    }
}

$runRoots = @(
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce'
)

$deadRun = New-Object System.Collections.Generic.List[object]
foreach ($rr in $runRoots) {
    if (-not (Test-Path -LiteralPath $rr)) { continue }
    $props = Get-ItemProperty -LiteralPath $rr -ErrorAction SilentlyContinue
    if (-not $props) { continue }
    foreach ($p in $props.PSObject.Properties) {
        if ($p.Name -in @('PSPath','PSParentPath','PSChildName','PSDrive','PSProvider')) { continue }
        $exe = Resolve-ExePath ([string]$p.Value)
        if (-not $exe) { continue }
        if (-not (Test-DriveMounted $exe)) { continue }
        if (-not (Test-Path -LiteralPath $exe)) {
            $deadRun.Add([pscustomobject]@{
                KeyPath = $rr
                Name    = $p.Name
                RawCmd  = [string]$p.Value
                Missing = $exe
            })
        }
    }
}

$appPathRoots = @(
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths'
)

$deadAppPaths = New-Object System.Collections.Generic.List[object]
foreach ($apr in $appPathRoots) {
    if (-not (Test-Path -LiteralPath $apr)) { continue }
    $subs = Get-ChildItem -LiteralPath $apr -ErrorAction SilentlyContinue
    foreach ($s in $subs) {
        $def = (Get-ItemProperty -LiteralPath $s.PSPath -Name '(Default)' -ErrorAction SilentlyContinue).'(Default)'
        $exe = Resolve-ExePath ([string]$def)
        if (-not $exe) { continue }
        if (-not (Test-DriveMounted $exe)) { continue }
        if (-not (Test-Path -LiteralPath $exe)) {
            $deadAppPaths.Add([pscustomobject]@{
                KeyPath = ($s.PSPath -replace '^Microsoft\.PowerShell\.Core\\Registry::', '')
                AppName = $s.PSChildName
                Missing = $exe
            })
        }
    }
}

# ==============================================================================
# 5. EMPTY FOLDERS (Bounded, read-only, skips system/dev/reparse dirs)
# ==============================================================================
if ([string]::IsNullOrWhiteSpace($EmptyRoots)) {
    $emptyRootList = @(
        [Environment]::GetFolderPath('Desktop'),
        [Environment]::GetFolderPath('MyDocuments'),
        (Join-Path $env:USERPROFILE 'Downloads')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
} else {
    $emptyRootList = @($EmptyRoots -split ',' | ForEach-Object { $_.Trim().Trim('"').Trim("'") } | Where-Object { $_ })
}

$emptySkipNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
@(
    '$RECYCLE.BIN','System Volume Information','Windows','Program Files',
    'Program Files (x86)','ProgramData','WindowsApps','WpSystem','WUDownloadCache',
    'PerfLogs','Recovery','Config.Msi','MSOCache','Documents and Settings',
    'node_modules','.git','.svn','.hg','.venv','venv','__pycache__','target',
    'dist','build','obj','bin','.gradle','.next','.nuxt','AppData'
) | ForEach-Object { [void]$emptySkipNames.Add($_) }

$emptyFolders = New-Object System.Collections.Generic.List[object]
$seenEmpty = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

function Find-EmptyDirs {
    param([string]$RootPath, [int]$Depth, [int]$MaxDepth)
    if ($Depth -gt $MaxDepth) { return }
    $children = Get-ChildItem -LiteralPath $RootPath -Directory -Force -ErrorAction SilentlyContinue
    foreach ($d in $children) {
        if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($d.Attributes -band [IO.FileAttributes]::System) { continue }
        if ($emptySkipNames.Contains($d.Name)) { continue }
        if ($d.Name -match '^found\.\d+$') { continue }
        $path = $d.FullName
        $allItems = @(Get-ChildItem -LiteralPath $path -Force -ErrorAction SilentlyContinue)
        if ($allItems.Count -eq 0) {
            if ($seenEmpty.Add($path)) {
                $emptyFolders.Add([pscustomobject]@{
                    Path      = $path
                    LastWrite = $d.LastWriteTime.ToString('yyyy-MM-dd')
                    AgeDays   = [int]((Get-Date) - $d.LastWriteTime).TotalDays
                })
            }
        } elseif ($Depth -lt $MaxDepth) {
            Find-EmptyDirs -RootPath $path -Depth ($Depth + 1) -MaxDepth $MaxDepth
        }
    }
}

foreach ($er in $emptyRootList) {
    if ($er -and (Test-Path -LiteralPath $er)) {
        Find-EmptyDirs -RootPath $er -Depth 1 -MaxDepth $EmptyMaxDepth
    }
}

# ==============================================================================
# REPORT
# ==============================================================================
$sortedLeftovers = $leftovers | Sort-Object SizeMB -Descending
$sortedEmpty = $emptyFolders | Sort-Object AgeDays -Descending
$report = [pscustomobject]@{
    MinAgeDays       = $MinAgeDays
    IncludeRecent    = [bool]$IncludeRecent
    EmptyRoots       = $emptyRootList
    EmptyMaxDepth    = $EmptyMaxDepth
    ScannedShortcuts = $totalShortcuts
    SkippedUnmounted = $skippedUnmounted
    SkippedRecent    = $skippedRecent
    DeadShortcuts    = $deadShortcuts
    Leftovers        = $sortedLeftovers
    EmptyFolders     = $sortedEmpty
    DeadUninstall    = $deadUninstall
    DeadRun          = $deadRun
    DeadAppPaths     = $deadAppPaths
}

if ($AsJson) {
    $report | ConvertTo-Json -Depth 5
    exit 0
}

Write-Host "=== SUMMARY (READ-ONLY DRY-RUN) ===" -ForegroundColor Cyan
Write-Host ("Shortcuts scanned   : {0} (skipped unmounted: {1})" -f $totalShortcuts, $skippedUnmounted)
Write-Host ("Dead shortcuts      : {0}" -f $deadShortcuts.Count)
Write-Host ("Candidate leftovers : {0} (total: {1:N2} MB; skipped recent <{2}d: {3})" -f $leftovers.Count, (($leftovers | Measure-Object SizeMB -Sum).Sum), $MinAgeDays, $skippedRecent)
Write-Host ("Empty folders       : {0} (max depth: {1})" -f $emptyFolders.Count, $EmptyMaxDepth)
Write-Host ("Dead Uninstall      : {0}" -f $deadUninstall.Count)
Write-Host ("Dead Run/RunOnce    : {0}" -f $deadRun.Count)
Write-Host ("Dead App Paths      : {0}" -f $deadAppPaths.Count)

if ($deadShortcuts.Count -gt 0) {
    Write-Host "`n=== DEAD SHORTCUTS (FULL TARGET PATHS) ===" -ForegroundColor Yellow
    $deadShortcuts | Format-List Location, Shortcut, Target, LastWrite
}

if ($sortedLeftovers.Count -gt 0) {
    Write-Host "`n=== TOP $TopLeftovers CANDIDATE LEFTOVER FOLDERS (REVIEW — PORTABLE APPS MAY APPEAR) ===" -ForegroundColor Yellow
    $sortedLeftovers | Select-Object -First $TopLeftovers |
        Format-Table Location, Folder, SizeMB, LastWrite, AgeDays, Confidence -AutoSize
}

if ($deadUninstall.Count -gt 0) {
    Write-Host "`n=== DEAD UNINSTALL REGISTRY ENTRIES ===" -ForegroundColor Yellow
    $deadUninstall | Format-List DisplayName, Publisher, KeyPath, Missing, Note
}

if ($deadRun.Count -gt 0) {
    Write-Host "`n=== DEAD RUN / RUNONCE ENTRIES ===" -ForegroundColor Yellow
    $deadRun | Format-List KeyPath, Name, Missing, RawCmd
}

if ($deadAppPaths.Count -gt 0) {
    Write-Host "`n=== DEAD APP PATHS ===" -ForegroundColor Yellow
    $deadAppPaths | Format-List AppName, KeyPath, Missing
}

if ($sortedEmpty.Count -gt 0) {
    Write-Host "`n=== TOP $TopEmpty EMPTY FOLDERS (REVIEW — SOME APPS EXPECT EMPTY DIRS) ===" -ForegroundColor Yellow
    $sortedEmpty | Select-Object -First $TopEmpty |
        Format-Table LastWrite, AgeDays, Path -AutoSize
}
