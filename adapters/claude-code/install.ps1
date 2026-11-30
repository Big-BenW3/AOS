<#
.SYNOPSIS
    Installs the AOS adapter for Claude Code into a target project.

.DESCRIPTION
    Idempotent installer. Safe to run repeatedly; a second run changes nothing.

    1. Writes/links .claude/skills/<name>/ for all 19 AOS skills
    2. Writes the project root CLAUDE.md from adapters/claude-code/CLAUDE.md,
       substituting {{AOS_ROOT}} with the relative path you supply
    3. Writes .claude/commands/*.md, generated from adapters/claude-code/commands.md
    4. Optionally (-Settings) writes .claude/settings.json

    It refuses to overwrite an existing project CLAUDE.md unless -Force is given:
    that file belongs to the project and may already contain your own instructions.

.PARAMETER TargetPath
    The project that should adopt AOS. Defaults to the current directory.

.PARAMETER AosPath
    Root of the AOS repository. Defaults to the repository this script lives in
    (two directories above adapters/claude-code/).

.PARAMETER AosRelative
    The path that will appear in the generated CLAUDE.md, relative to the
    project root. Default 'docs/aos' -- i.e. the AOS repository is vendored at
    <project>/docs/aos. Set this to match wherever the repository actually sits.

.PARAMETER SkillsMode
    Symlink   - directory symlink (relative target; survives the project moving
               as long as the AOS tree travels with it). On Windows this needs
               Developer Mode or an elevated shell.
    Junction  - directory junction (absolute target; works unelevated on a
               local volume; breaks if the AOS repository moves).
    Copy      - real copy. Stable everywhere, drifts unless re-run.

    Default: Symlink, with automatic fallback to Junction and then Copy if the
    symlink cannot be created. The fallback is reported.

.PARAMETER Settings
    Also write .claude/settings.json. Opt-in, because it is a permissions file
    and you should read adapters/claude-code/README.md section 5 first.

.PARAMETER Force
    Replace existing CLAUDE.md, skill links, and command files.

.EXAMPLE
    .\install.ps1 -TargetPath C:\dev\myproject -WhatIf
    Dry run. Nothing is written.

.EXAMPLE
    .\install.ps1 -TargetPath C:\dev\myproject
    Install with relative symlinks.

.EXAMPLE
    .\install.ps1 -TargetPath C:\dev\myproject -SkillsMode Copy -Settings -Force
    Copy the skills, write permissions, and replace anything already there.

.NOTES
    PowerShell 5.1 compatible. No external modules. No network access.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Low')]
param(
    [string]$TargetPath = (Get-Location).Path,
    [string]$AosPath,
    [ValidateSet('Symlink', 'Junction', 'Copy')]
    [string]$SkillsMode = 'Symlink',
    [string]$AosRelative = 'docs/aos',
    [switch]$Settings,
    [switch]$Force
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:IsWhatIf = $WhatIfPreference
$script:Changes = New-Object System.Collections.ArrayList
$script:Notes = New-Object System.Collections.ArrayList
$script:JunctionNoted = $false
$script:SymlinkFailureNoted = $false

function Write-Step {
    param([string]$Message)
    Write-Host "  $Message"
}

function Write-Change {
    param([string]$Message)
    [void]$script:Changes.Add($Message)
    Write-Host "  [done] $Message" -ForegroundColor Green
}

function Write-Note {
    param([string]$Message)
    [void]$script:Notes.Add($Message)
    Write-Host "  [note] $Message" -ForegroundColor Yellow
}

function Write-Refused {
    param([string]$Message)
    Write-Host "  [refused] $Message" -ForegroundColor Red
}

# --- Resolve the AOS repository -------------------------------------------------

if ([string]::IsNullOrWhiteSpace($AosPath)) {
    # <aos>/adapters/claude-code/install.ps1 -> <aos>
    $AosPath = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
}

if (-not (Test-Path -LiteralPath $TargetPath)) {
    throw "TargetPath does not exist: $TargetPath"
}
$TargetPath = (Resolve-Path -LiteralPath $TargetPath).Path

if (-not (Test-Path -LiteralPath $AosPath)) {
    throw "AosPath does not exist: $AosPath. Pass -AosPath explicitly."
}
$AosPath = (Resolve-Path -LiteralPath $AosPath).Path

$RulebookPath = Join-Path $AosPath 'RULEBOOK'
$SkillsSource = Join-Path $AosPath 'skills'
$WorkflowsPath = Join-Path $AosPath 'workflows'
$AdapterPath = Join-Path $AosPath 'adapters\claude-code'

foreach ($required in @((Join-Path $RulebookPath 'CORE.md'), $SkillsSource, $WorkflowsPath, $AdapterPath)) {
    if (-not (Test-Path -LiteralPath $required)) {
        throw "This does not look like the AOS repository (missing $required): $AosPath"
    }
}

$ClaudeDir = Join-Path $TargetPath '.claude'
$SkillsTarget = Join-Path $ClaudeDir 'skills'
$CommandsTarget = Join-Path $ClaudeDir 'commands'
$ProjectClaudeMd = Join-Path $TargetPath 'CLAUDE.md'
$SourceClaudeMd = Join-Path $AdapterPath 'CLAUDE.md'
$SourceCommandsDoc = Join-Path $AdapterPath 'commands.md'
$SourceSettings = Join-Path $AdapterPath 'settings.json'

Write-Host ''
Write-Host 'AOS -> Claude Code adapter' -ForegroundColor Cyan
Write-Host "  target      : $TargetPath"
Write-Host "  AOS repo    : $AosPath"
Write-Host "  AOS as seen : $AosRelative (used in the generated CLAUDE.md)"
Write-Host "  skills      : $SkillsMode"
Write-Host "  mode        : $(if ($script:IsWhatIf) { 'DRY RUN (WhatIf) - nothing will be written' } else { 'write' })"
Write-Host ''

# --- Helpers --------------------------------------------------------------------

function Get-RelativePath {
    param([string]$BasePath, [string]$Target)

    $base = (Resolve-Path -LiteralPath $BasePath).Path.TrimEnd('\')
    $dest = (Resolve-Path -LiteralPath $Target).Path.TrimEnd('\')
    if ($base -eq $dest) { return '.' }

    $baseParts = $base.Split('\')
    $destParts = $dest.Split('\')
    if ($baseParts.Count -gt 0 -and $baseParts[$baseParts.Count - 1] -eq '') { }

    $common = 0
    while ($common -lt $baseParts.Count -and $common -lt $destParts.Count -and
           $baseParts[$common] -eq $destParts[$common]) {
        $common++
    }

    $upCount = $baseParts.Count - $common
    if ($upCount -lt 0) { $upCount = 0 }
    $segments = New-Object System.Collections.ArrayList
    for ($u = 0; $u -lt $upCount; $u++) { [void]$segments.Add('..') }
    if ($common -lt $destParts.Count) {
        for ($d = $common; $d -lt $destParts.Count; $d++) { [void]$segments.Add($destParts[$d]) }
    }

    return ($segments -join '\')
}

function Test-IsLink {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.LinkType) { return $true }
        if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return $true }
    }
    catch { }
    return $false
}

function Remove-LinkOrDirectory {
    # Removes the link itself, never what it points at.
    param([string]$Path)
    if (Test-IsLink $Path) {
        # Deleting the DirectoryInfo/FileInfo of a reparse point removes the link
        # only; it does not recurse into the target.
        (Get-Item -LiteralPath $Path -Force).Delete()
        return
    }
    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Recurse -Force
    }
}

function New-SkillLink {
    param([string]$LinkPath, [string]$TargetPath, [string]$Mode)

    if ($Mode -eq 'Copy') {
        if (-not $script:IsWhatIf) { Copy-Item -LiteralPath $TargetPath -Destination $LinkPath -Recurse -Force }
        return 'Copy'
    }

    $linkTarget = $TargetPath
    if ($Mode -eq 'Symlink') {
        try {
            $linkTarget = Get-RelativePath -BasePath (Split-Path $LinkPath -Parent) -Target $TargetPath
        }
        catch {
            $linkTarget = $TargetPath
        }
    }

    $itemType = if ($Mode -eq 'Junction') { 'Junction' } else { 'SymbolicLink' }
    try {
        if (-not $script:IsWhatIf) {
            # New-Item resolves a relative -Target against the current location,
            # not against the link's parent. Create the link from the parent
            # directory so a relative target stays relative (and survives the
            # project being moved, as long as the AOS tree travels with it).
            $parent = Split-Path $LinkPath -Parent
            $leaf = Split-Path $LinkPath -Leaf
            $previous = (Get-Location).Path
            try {
                if (Test-Path -LiteralPath $parent) { Set-Location -LiteralPath $parent }
                New-Item -Path $leaf -ItemType $itemType -Target $linkTarget | Out-Null
            }
            finally {
                Set-Location -LiteralPath $previous
            }
        }
        return $Mode
    }
    catch {
        if ($script:IsWhatIf) { return 'Symlink' }
        if (-not $script:SymlinkFailureNoted) {
            $script:SymlinkFailureNoted = $true
            Write-Note "could not create a $itemType at $LinkPath ($($_.Exception.Message))"
        }
        if ($Mode -eq 'Symlink') {
            try {
                if (Test-Path -LiteralPath $LinkPath) { Remove-LinkOrDirectory -Path $LinkPath }
                New-Item -Path $LinkPath -ItemType Junction -Target $TargetPath | Out-Null
                if (-not $script:JunctionNoted) {
                    $script:JunctionNoted = $true
                    Write-Note 'fell back to a directory junction (works without Developer Mode; breaks if the AOS repository moves)'
                }
                return 'Junction'
            }
            catch {
                Write-Note "junction also failed ($($_.Exception.Message)); copying the skill instead"
            }
        }
        Copy-Item -LiteralPath $TargetPath -Destination $LinkPath -Recurse -Force
        Write-Note 'copied the skill directory (will drift unless this installer is re-run after the AOS repository changes)'
        return 'Copy'
    }
}

function Test-SkillInstallLooksComplete {
    param([string]$Path)
    return (Test-Path -LiteralPath (Join-Path $Path 'SKILL.md'))
}

# --- Step 1: .claude ------------------------------------------------------------

Write-Step 'Preparing .claude/'
if (Test-Path -LiteralPath $ClaudeDir) {
    if (-not (Test-Path -LiteralPath $ClaudeDir -PathType Container)) {
        throw "$ClaudeDir exists and is a file. Remove it and re-run."
    }
    Write-Step '  .claude/ already exists'
}
elseif ($script:IsWhatIf) {
    Write-Step "  [whatif] create $ClaudeDir"
}
else {
    New-Item -ItemType Directory -Path $ClaudeDir -Force | Out-Null
    Write-Change "created $ClaudeDir"
}

if (-not (Test-Path -LiteralPath $SkillsTarget)) {
    if ($script:IsWhatIf) { Write-Step "  [whatif] create $SkillsTarget" }
    else { New-Item -ItemType Directory -Path $SkillsTarget -Force | Out-Null }
}
if (-not (Test-Path -LiteralPath $CommandsTarget)) {
    if ($script:IsWhatIf) { Write-Step "  [whatif] create $CommandsTarget" }
    else { New-Item -ItemType Directory -Path $CommandsTarget -Force | Out-Null }
}

# --- Step 2: skills -------------------------------------------------------------

Write-Step "Installing skills ($SkillsMode)"
$skillDirs = Get-ChildItem -LiteralPath $SkillsSource -Directory |
Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SKILL.md') } |
Sort-Object Name

if (-not $skillDirs -or $skillDirs.Count -eq 0) {
    Write-Refused "no skills found under $SkillsSource"
}

$installed = 0
$unchanged = 0
$skipped = 0
$modeUsed = @{}

foreach ($skill in $skillDirs) {
    $name = $skill.Name
    $link = Join-Path $SkillsTarget $name
    $source = $skill.FullName

    if (Test-Path -LiteralPath $link) {
        if (Test-IsLink $link) {
            $actual = ''
            try { $actual = (Get-Item -LiteralPath $link -Force).Target } catch { }
            $actualFull = ''
            if ($actual) {
                $firstTarget = @($actual)[0]
                if ([System.IO.Path]::IsPathRooted($firstTarget)) {
                    $actualFull = [System.IO.Path]::GetFullPath($firstTarget)
                }
                else {
                    $linkParent = Split-Path $link -Parent
                    $actualFull = [System.IO.Path]::GetFullPath((Join-Path $linkParent $firstTarget))
                }
            }
            if ($actualFull -and ($actualFull.TrimEnd('\') -ieq $source.TrimEnd('\'))) {
                $unchanged++
                $modeUsed[$name] = 'existing'
                continue
            }
            if (-not $Force) {
                Write-Refused "$name is a link to '$actualFull' (expected $source). Re-run with -Force to replace it."
                $skipped++
                continue
            }
            if ($script:IsWhatIf) {
                Write-Step "  [whatif] replace link $name -> $source"
                $installed++
                continue
            }
            Remove-LinkOrDirectory -Path $link
        }
        elseif (Test-SkillInstallLooksComplete $link) {
            if (-not $Force) {
                Write-Step "  $name already installed (unchanged; -Force to replace)"
                $unchanged++
                $modeUsed[$name] = 'existing'
                continue
            }
            if ($script:IsWhatIf) {
                Write-Step "  [whatif] replace copy $name"
                $installed++
                continue
            }
            Remove-LinkOrDirectory -Path $link
        }
        else {
            if (-not $Force) {
                Write-Refused "$name exists at $link but has no SKILL.md. Inspect it; re-run with -Force to replace."
                $skipped++
                continue
            }
            if ($script:IsWhatIf) {
                Write-Step "  [whatif] replace incomplete $name"
                $installed++
                continue
            }
            Remove-LinkOrDirectory -Path $link
        }
    }

    $mode = New-SkillLink -LinkPath $link -TargetPath $source -Mode $SkillsMode
    $modeUsed[$name] = $mode
    $installed++
    if ($script:IsWhatIf) { Write-Step "  [whatif] $name ($mode)" }
    else { Write-Change "$name ($mode)" }
}

Write-Step "  $($skillDirs.Count) skills found; $installed installed, $unchanged already present, $skipped skipped"

# --- Step 3: the project CLAUDE.md ---------------------------------------------

Write-Step 'Writing the project CLAUDE.md'
if (-not (Test-Path -LiteralPath $SourceClaudeMd)) {
    Write-Refused "missing template $SourceClaudeMd"
}
elseif (Test-Path -LiteralPath $ProjectClaudeMd) {
    $existing = Get-Content -LiteralPath $ProjectClaudeMd -Raw -Encoding UTF8
    $isOurs = $existing -match 'Claude Code adapter'
    if ($Force -or $isOurs) {
        $body = (Get-Content -LiteralPath $SourceClaudeMd -Raw -Encoding UTF8) -replace '\{\{AOS_ROOT\}\}', $AosRelative
        if ($script:IsWhatIf) {
            Write-Step "  [whatif] overwrite $ProjectClaudeMd"
        }
        elseif ($existing -ceq $body) {
            Write-Step '  CLAUDE.md unchanged'
        }
        else {
            Set-Content -LiteralPath $ProjectClaudeMd -Value $body -NoNewline -Encoding UTF8
            Write-Change "wrote $ProjectClaudeMd (AOS_ROOT -> $AosRelative)"
        }
    }
    else {
        Write-Refused "$ProjectClaudeMd already exists and was not generated by this adapter. Re-run with -Force to replace it -- its current contents will be lost."
        Write-Note 'the existing CLAUDE.md belongs to the project. Merge by hand if it carries instructions you need; the AOS imports belong at the top.'
    }
}
elseif ($script:IsWhatIf) {
    Write-Step "  [whatif] create $ProjectClaudeMd"
}
else {
    $body = (Get-Content -LiteralPath $SourceClaudeMd -Raw -Encoding UTF8) -replace '\{\{AOS_ROOT\}\}', $AosRelative
    $parent = Split-Path $ProjectClaudeMd -Parent
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    Set-Content -LiteralPath $ProjectClaudeMd -Value $body -NoNewline -Encoding UTF8
    Write-Change "wrote $ProjectClaudeMd (AOS_ROOT -> $AosRelative)"
}

if (-not (Test-Path -LiteralPath (Join-Path $RulebookPath 'CORE.md'))) {
    Write-Refused 'RULEBOOK/CORE.md missing -- the always-on imports will not resolve'
}

# --- Step 4: slash commands -----------------------------------------------------

Write-Step 'Writing .claude/commands/'
if (-not (Test-Path -LiteralPath $SourceCommandsDoc)) {
    Write-Refused "missing template $SourceCommandsDoc"
}
else {
    $docLines = Get-Content -LiteralPath $SourceCommandsDoc -Encoding UTF8
    $pending = $null
    $inBlock = $false
    $buffer = New-Object System.Collections.ArrayList
    $parsed = @{}

    foreach ($line in $docLines) {
        if (-not $inBlock) {
            $m = [regex]::Match($line, '^\*\*File:\*\*\s+`\.claude/commands/([A-Za-z0-9_-]+)\.md`')
            if ($m.Success) { $pending = $m.Groups[1].Value; continue }
            if ($pending -and $line.Trim().StartsWith('```')) {
                $inBlock = $true
                [void]$buffer.Clear()
                continue
            }
        }
        else {
            if ($line.Trim() -eq '```') {
                $parsed[$pending] = ($buffer -join "`r`n")
                $pending = $null
                $inBlock = $false
                continue
            }
            [void]$buffer.Add($line)
        }
    }

    if ($parsed.Count -eq 0) {
        Write-Refused 'no command blocks found in commands.md -- expected a line naming the file, then a fenced block'
    }

    $expected = @('new-project', 'feature', 'investigate', 'debug', 'review', 'refactor', 'release')
    foreach ($name in $expected) {
        if (-not $parsed.ContainsKey($name)) {
            Write-Note "command '$name' was not found in commands.md; the workflow for it must be opened by path."
        }
    }

    foreach ($key in ($parsed.Keys | Sort-Object)) {
        $dest = Join-Path $CommandsTarget "$key.md"
        $body = $parsed[$key] -replace '\{\{AOS_ROOT\}\}', $AosRelative

        if (Test-Path -LiteralPath $dest) {
            $current = Get-Content -LiteralPath $dest -Raw -Encoding UTF8
            if ($current -eq $body) {
                Write-Step "  /$key unchanged"
                continue
            }
            $isOurs = $current -match 'workflows/[A-Za-z0-9_-]+\.md'
            if (-not ($Force -or $isOurs)) {
                Write-Refused "$dest exists and was not generated by this adapter. Re-run with -Force to replace it."
                continue
            }
            if ($script:IsWhatIf) {
                Write-Step "  [whatif] overwrite /$key"
                continue
            }
            Set-Content -LiteralPath $dest -Value $body -NoNewline -Encoding UTF8
            Write-Change "updated /$key"
            continue
        }

        if ($script:IsWhatIf) {
            Write-Step "  [whatif] create /$key"
            continue
        }
        Set-Content -LiteralPath $dest -Value $body -NoNewline -Encoding UTF8
        Write-Change "created /$key"
    }
}

# --- Step 5: settings (opt-in) --------------------------------------------------

Write-Step 'Settings'
$ProjectSettings = Join-Path $ClaudeDir 'settings.json'
if (-not $Settings) {
    Write-Step '  skipped (pass -Settings, and read adapters/claude-code/README.md section 5 first)'
}
elseif (-not (Test-Path -LiteralPath $SourceSettings)) {
    Write-Refused "missing template $SourceSettings"
}
elseif ((Test-Path -LiteralPath $ProjectSettings) -and -not $Force) {
    Write-Refused "$ProjectSettings exists. Re-run with -Force to replace it."
}
elseif ($script:IsWhatIf) {
    Write-Step "  [whatif] copy settings.json to $ProjectSettings"
}
else {
    Copy-Item -LiteralPath $SourceSettings -Destination $ProjectSettings -Force
    Write-Change "wrote $ProjectSettings"
}

# --- Summary -------------------------------------------------------------------

Write-Host ''
Write-Host 'Summary' -ForegroundColor Cyan
Write-Host "  skills      : $($skillDirs.Count) available, $installed installed, $unchanged already present"
$modeLine = ($modeUsed.Values | Group-Object | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ', '
if ($modeLine) { Write-Host "  skill modes : $modeLine" }
Write-Host "  CLAUDE.md   : $(if (Test-Path -LiteralPath $ProjectClaudeMd) { 'present' } else { 'not written' }) at $ProjectClaudeMd"
Write-Host "  commands    : $(@(Get-ChildItem -LiteralPath $CommandsTarget -Filter '*.md' -ErrorAction SilentlyContinue).Count) file(s) in .claude/commands/"
Write-Host "  settings    : $(if (Test-Path -LiteralPath $ProjectSettings) { 'present' } else { 'not written' })"
Write-Host "  changes     : $($script:Changes.Count)"

if ($script:Notes.Count -gt 0) {
    Write-Host ''
    Write-Host 'Notes' -ForegroundColor Cyan
    foreach ($n in $script:Notes) { Write-Host "  - $n" }
}

Write-Host ''
Write-Host 'Verify' -ForegroundColor Cyan
Write-Host '  Open a fresh session in the project and ask the agent to state the three'
Write-Host '  authority levels and the load model. If it cannot, the RULEBOOK did not'
Write-Host '  load -- check that CLAUDE.md is at the project root and that the six'
Write-Host '  @-import lines resolve to real files.'
Write-Host ''