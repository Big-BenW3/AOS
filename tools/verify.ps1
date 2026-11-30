<#
.SYNOPSIS
    AOS repository integrity verifier.

.DESCRIPTION
    Read-only verification of the AOS repository. Runs eight groups of checks
    and exits non-zero when any of them fails, so CI can gate on it.

    What this proves and what it does not: a PASS means the repository is
    coherent - paths resolve, anchors exist, templates are complete, every
    adapter loads the same constitution. It does not prove that any technical
    claim in any document is true. Path integrity verifies that a claim has a
    citation, not that the number beside it is correct. Treat a PASS as a
    necessary condition, never a sufficient one.

    Designed for Windows PowerShell 5.1 (Desktop edition). No PowerShell 7+
    syntax: no ternary operator, no null-coalescing operator, and every text
    read for comparison uses an explicit -Encoding UTF8 (the 5.1 default is
    ANSI, which mangles the section sign on re-read - that defect happened
    once already, which is why this line is here).

.PARAMETER Path
    Repository root to verify. Defaults to the repository containing this
    script (the parent of the tools/ directory), so the script runs correctly
    from any working directory.

.PARAMETER WhatIf
    Reports what the script would check and against which repository, then
    exits without running any check. Nothing is ever modified, so -WhatIf is
    the safe dry run and always exits 0.

.PARAMETER ZeroByteAllowlist
    File names, or repository-relative paths, that are permitted to be zero
    bytes. Defaults to .gitkeep. workflows/*.md is deliberately NOT in this
    list: those files are written content, not placeholders.

.PARAMETER NoColor
    Suppress colour, for CI logs that do not want escape codes.

.EXAMPLE
    .\tools\verify.ps1

.EXAMPLE
    .\tools\verify.ps1 -Verbose

.EXAMPLE
    .\tools\verify.ps1 -Path C:\some\other\aos -WhatIf
#>
[CmdletBinding()]
param(
    [string]$Path,
    [switch]$WhatIf,
    [string[]]$ZeroByteAllowlist = @('.gitkeep'),
    [switch]$NoColor
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

$script:Areas = @('RULEBOOK', 'skills', 'workflows', 'adapters')

# The fifteen required SKILL.md sections, in order. Section 6 is matched on the
# prefix 'Native language' because one skill writes 'language and framework'
# where the brief says 'language/framework' - both spellings are correct.
$script:SkillSections = @(
    '1. Skill identity and objective',
    '2. Activation conditions',
    '3. Engineering principles',
    '4. Domain-specific technical requirements',
    '5. Decision-making guidance',
    '6. Native language',
    '7. Recommended implementation patterns',
    '8. Anti-patterns',
    '9. Good and bad examples',
    '10. Performance considerations',
    '11. Security considerations',
    '12. Testing expectations',
    '13. Related skills',
    '14. Required reference documents',
    '15. Completion and quality criteria'
)

# RULEBOOK filename -> the always-on short names used by the generic adapter.
$script:AlwaysOnAliases = [ordered]@{
    'CORE'                   = 'CORE.md'
    'LIFECYCLE'              = 'SOFTWARE-DEVELOPMENT-LIFECYCLE.md'
    'ENGINEERING-PHILOSOPHY' = 'ENGINEERING-PHILOSOPHY.md'
    'SECURITY'               = 'SECURITY.md'
    'COMMUNICATION'          = 'COMMUNICATION.md'
    'DELIVERY-STANDARDS'     = 'DELIVERY-STANDARDS.md'
}

# Every RULEBOOK document that must be always-on in every adapter. The union of
# the six aliases above.
$script:ExpectedAlwaysOn = @(
    'CORE.md',
    'SOFTWARE-DEVELOPMENT-LIFECYCLE.md',
    'ENGINEERING-PHILOSOPHY.md',
    'SECURITY.md',
    'COMMUNICATION.md',
    'DELIVERY-STANDARDS.md'
)

# Double-encoded UTF-8. Lead byte C2/C3 (or the three-byte E2 82 AC sequence)
# followed by the Windows-1252 rendering of a UTF-8 continuation byte. Covers
# the brief's list (A-s, a-EUR, A-c) plus the two forms that actually occur in
# this repository and that the brief's list misses: C3 followed by U+2014 (a
# mangled multiplication sign) and C2 followed by U+00B1 (a mangled plus/minus).
$script:MojibakePattern = '(?:[\u00c2\u00c3][\u00a0-\u00ff]|[\u00c2\u00c3][\u0152\u0153\u0160\u0161\u0178\u017d\u017e\u0192\u02c6\u02dc\u2013\u2014\u2018-\u201e\u2020-\u2022\u2026\u2030\u2039\u203a\u20ac\u2122]|\u00e2\u20ac|[\u0080-\u009f])'

# Malformed bold: four asterisks followed by a word character. Legitimate bold
# is exactly two asterisks. Built by concatenation because a literal backtick
# and a dollar sign inside a single-quoted regex string are awkward to read.
$script:BoldBombPattern = '\*\*\*\*(?=[A-Za-z' + [char]96 + '$])'

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------

$script:UseColor = -not $NoColor

function Write-Out {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text,
        [string]$Color = 'Gray'
    )
    if ($script:UseColor) {
        Write-Host -Object $Text -ForegroundColor $Color
    }
    else {
        Write-Host -Object $Text
    }
}

function Write-CheckHeader {
    param([string]$Number, [string]$Title)
    Write-Out ''
    Write-Out ("--- {0}. {1} " -f $Number, $Title) -Color 'Cyan'
    Write-Out ('-' * 74) -Color 'DarkCyan'
}

function Write-Detail {
    param([string]$Text)
    Write-Out ("    {0}" -f $Text) -Color 'DarkGray'
}

function Write-Issue {
    param([string]$Text)
    Write-Out ("    ! {0}" -f $Text) -Color 'Red'
}

function Write-Ok {
    param([string]$Text)
    Write-Out ("    ok {0}" -f $Text) -Color 'Green'
}

# ---------------------------------------------------------------------------
# Small utilities
# ---------------------------------------------------------------------------

function Truncate {
    param([string]$Text, [int]$Max = 110)
    if ($null -eq $Text) { return '' }
    $t = $Text.Trim()
    if ($t.Length -le $Max) { return $t }
    return ($t.Substring(0, $Max) + '...')
}

function Split-InlineCodeSpans {
    <#
      Returns a boolean array marking every character position inside an inline
      code span (`...`) on this line. A backtick-quoted run is shown literally
      by every markdown renderer, so neither bold parsing nor mojibake applies
      to it - a literal `****` in prose, or a historical note quoting the
      mojibake it once repaired, is not a defect.
    #>
    param([string]$Line)
    $len = $Line.Length
    $inside = New-Object bool[] $len
    if ($len -eq 0) { return ,$inside }
    foreach ($m in [regex]::Matches($Line, [char]96 + '[^' + [char]96 + ']*' + [char]96)) {
        for ($i = [int]$m.Index; $i -lt ([int]$m.Index + $m.Length) -and $i -lt $len; $i++) {
            $inside[$i] = $true
        }
    }
    return ,$inside
}

function Get-RelativePath {
    param([string]$FullPath)
    if ($FullPath.StartsWith($script:RepoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        $rel = $FullPath.Substring($script:RepoRoot.Length).TrimStart('\', '/')
        if ($rel -eq '') { return '.' }
        return ($rel -replace '\\', '/')
    }
    return $FullPath
}

function ConvertTo-Set {
    <#
      Deduplicated, sorted array. The unary comma is load-bearing: without it
      PowerShell unwraps a single-element result to a scalar on the output
      stream, and every downstream .Count then throws under Set-StrictMode.
    #>
    param([string[]]$Values)
    $set = New-Object System.Collections.Generic.HashSet[string]
    foreach ($v in $Values) {
        if ($null -ne $v -and $v.Trim() -ne '') { [void]$set.Add($v.Trim()) }
    }
    return ,($set | Sort-Object)
}

function To-Array {
    <# Normalises any value to an array so .Count is always safe. #>
    param($Value)
    return ,@($Value)
}

# ---------------------------------------------------------------------------
# Repository resolution and file cache
# ---------------------------------------------------------------------------

$script:RepoRoot = $null
$script:LineCache = @{}
$script:TextCache = @{}

function Resolve-RepoRoot {
    <#
    .SYNOPSIS
        Resolves the repository root. -Path wins; otherwise the repository
        containing this script.
    .DESCRIPTION
        Takes the caller's bound parameter as an argument rather than reading
        $PSBoundParameters from inside this function. That automatic variable
        is scope-local: inside a function with no declared parameters it is
        always empty, so a -Path passed at the script level was silently
        ignored and the script verified its own repository instead of the one
        requested. In CI that is the worst possible failure -- a green run
        against the wrong tree.
    #>
    param(
        [AllowNull()][string]$RequestedPath
    )

    $resolved = $null
    if (-not [string]::IsNullOrWhiteSpace($RequestedPath)) {
        if (-not (Test-Path -LiteralPath $RequestedPath)) {
            throw "The path passed to -Path does not exist: $RequestedPath"
        }
        $item = Get-Item -LiteralPath $RequestedPath -Force
        if (-not $item.PSIsContainer) {
            throw "The path passed to -Path is a file, not a directory: $RequestedPath"
        }
        $resolved = $item.FullName
    }
    else {
        $scriptDir = $PSScriptRoot
        if ([string]::IsNullOrEmpty($scriptDir)) {
            $scriptDir = Split-Path -Path $MyInvocation.MyCommand.Path -Parent
        }
        $resolved = Split-Path -Path $scriptDir -Parent
    }
    return (Get-Item -LiteralPath $resolved -Force).FullName
}

function Test-RepoLayout {
    param([string]$Root)
    foreach ($area in $script:Areas) {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $area))) {
            return $false
        }
    }
    return $true
}

function Get-RepoFiles {
    <# Every file in the repository except version-control and dependency noise. #>
    $all = @(Get-ChildItem -LiteralPath $script:RepoRoot -Recurse -File -Force |
        Where-Object {
            $_.FullName -notlike '*\.git\*' -and
            $_.FullName -notlike '*\node_modules\*' -and
            $_.FullName -notlike '*\.vs\*'
        })
    # -NoEnumerate keeps the array an array on the output stream. A bare
    # "return $all" would stream the elements individually, and the unary
    # comma would nest them; both break parameter binding downstream.
    Write-Output -NoEnumerate $all
}

function Get-MarkdownFiles {
    param([System.IO.FileInfo[]]$RepoFiles)
    $result = @()
    foreach ($f in $RepoFiles) {
        if ($f.Extension -eq '.md' -or $f.Extension -eq '.mdc') { $result += $f }
    }
    Write-Output -NoEnumerate $result
}

function Get-FileLines {
    <#
    .SYNOPSIS
        Cached line array for a file, or an empty array if it does not exist.
    .DESCRIPTION
        Always UTF8: the 5.1 default encoding is ANSI, which mangles the
        section sign on re-read -- that defect happened once already.

        Returns @() for a missing file rather than throwing. Several checks
        look for optional adapter files and rely on this; an exception here
        aborted the whole script mid-run on a partial tree instead of
        reporting the missing adapter as a finding.
    #>
    param([string]$FullPath)
    if (-not $script:LineCache.ContainsKey($FullPath)) {
        $lines = @()
        if (Test-Path -LiteralPath $FullPath) {
            $lines = @(Get-Content -LiteralPath $FullPath -Encoding UTF8)
        }
        $script:LineCache[$FullPath] = $lines
    }
    # Unary comma: keeps a single-line file's result an array.
    return ,$script:LineCache[$FullPath]
}

function Get-RulebookHeadingLines {
    <# Cached heading lines for a RULEBOOK document, used by the section check. #>
    param([string]$DocName)
    if (-not $script:TextCache.ContainsKey("RBH:$DocName")) {
        $full = Join-Path $script:RepoRoot ('RULEBOOK/' + $DocName)
        $hdrs = @()
        if (Test-Path -LiteralPath $full) {
            $lines = Get-FileLines $full
            foreach ($l in $lines) {
                if ($l -match '^#{1,6}\s') { $hdrs += $l }
            }
        }
        $script:TextCache["RBH:$DocName"] = @($hdrs)
    }
    return ,$script:TextCache["RBH:$DocName"]
}

# ---------------------------------------------------------------------------
# Check 1 - Inventory
# ---------------------------------------------------------------------------

function Invoke-InventoryCheck {
    param([System.IO.FileInfo[]]$RepoFiles)

    $rows = @()
    $totalFiles = 0
    $totalBytes = [long]0

    foreach ($area in $script:Areas) {
        $areaPrefix = (Join-Path $script:RepoRoot $area) + '\'
        $files = @($RepoFiles | Where-Object {
            $_.FullName.StartsWith($areaPrefix, [System.StringComparison]::OrdinalIgnoreCase)
        })
        $count = $files.Count
        $bytes = [long]0
        foreach ($f in $files) { $bytes += [long]$f.Length }
        $totalFiles += $count
        $totalBytes += $bytes
        $rows += [pscustomobject]@{ Area = ($area + '/'); Files = $count; Bytes = $bytes }
    }

    $areaRoots = @()
    foreach ($area in $script:Areas) { $areaRoots += ((Join-Path $script:RepoRoot $area) + '\') }
    $other = @($RepoFiles | Where-Object {
        $full = $_.FullName
        $match = $false
        foreach ($root in $areaRoots) {
            if ($full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) { $match = $true; break }
        }
        -not $match
    })
    $otherBytes = [long]0
    foreach ($f in $other) { $otherBytes += [long]$f.Length }

    $zero = @($RepoFiles | Where-Object { [long]$_.Length -eq 0 })
    $flagged = @()
    $allowed = @()
    foreach ($f in $zero) {
        $rel = Get-RelativePath $f.FullName
        $isAllowed = $false
        foreach ($a in $ZeroByteAllowlist) {
            if ($a -eq '') { continue }
            if ($f.Name -eq $a -or $rel -eq $a -or $rel.EndsWith('/' + $a)) { $isAllowed = $true; break }
        }
        if ($isAllowed) { $allowed += $rel } else { $flagged += ($rel + '  (0 bytes)') }
    }

    $issues = @()
    foreach ($f in $flagged) { $issues += $f }

    $details = @()
    foreach ($r in $rows) {
        $details += ('{0,-12} {1,5} files {2,12} bytes' -f $r.Area, $r.Files, $r.Bytes)
    }
    $details += ('{0,-12} {1,5} files {2,12} bytes' -f 'TOTAL', $totalFiles, $totalBytes)
    $details += ('{0,-12} {1,5} files {2,12} bytes' -f 'other', $other.Count, $otherBytes)
    if (@($allowed).Count -gt 0) {
        $details += ('allowed empty: ' + ($allowed -join ', '))
    }
    if (@($issues).Count -gt 0) {
        $details += ('unexpected empty files: ' + ($flagged -join ', '))
    }

    $pass = (@($issues).Count -eq 0)
    return [pscustomobject]@{
        Number  = 1
        Name    = 'Inventory'
        Pass    = $pass
        Summary = ('{0} files, {1} empty' -f $totalFiles, @($issues).Count)
        Details = @($details)
        Issues  = @($issues)
    }
}

# ---------------------------------------------------------------------------
# Check 2 - SKILL.md template
# ---------------------------------------------------------------------------

function Test-FrontmatterBlock {
    <# Returns the frontmatter lines of a YAML-ish block, or $null when absent. #>
    param([string[]]$Lines)

    if ($null -eq $Lines -or $Lines.Count -lt 3) { return $null }
    if ($Lines[0].Trim() -ne '---') { return $null }
    for ($i = 1; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i].Trim() -eq '---') {
            $block = @()
            if ($i -gt 1) { $block = $Lines[1..($i - 1)] }
            return ,$block
        }
    }
    return $null
}

function Get-FrontmatterValue {
    param([string[]]$Frontmatter, [string]$Key)
    if ($null -eq $Frontmatter) { return $null }
    $prefix = $Key + ':'
    foreach ($line in $Frontmatter) {
        if ($line.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
            $value = $line.Substring($prefix.Length).Trim()
            if ($value.Length -gt 1 -and $value.StartsWith('"') -and $value.EndsWith('"')) {
                $value = $value.Substring(1, $value.Length - 2)
            }
            return $value
        }
    }
    return $null
}

function Invoke-SkillTemplateCheck {
    $issues = @()
    $details = @()
    $verbose = @()

    $skillsRoot = Join-Path $script:RepoRoot 'skills'
    $dirs = @(Get-ChildItem -LiteralPath $skillsRoot -Directory | Sort-Object Name)
    $conforming = 0
    $checked = 0

    foreach ($dir in $dirs) {
        $checked++
        $skillPath = Join-Path $dir.FullName 'SKILL.md'
        $relPath = Get-RelativePath $skillPath
        $problems = @()

        if (-not (Test-Path -LiteralPath $skillPath)) {
            $issues += ($relPath + ': missing')
            continue
        }

        $lines = Get-FileLines $skillPath
        $frontmatter = Test-FrontmatterBlock $lines
        if ($null -eq $frontmatter) {
            $problems += 'no YAML-ish frontmatter block'
        }
        else {
            $name = Get-FrontmatterValue $frontmatter 'name'
            if ($null -eq $name -or $name -eq '') {
                $problems += 'frontmatter has no name:'
            }
            elseif ($name -cne $dir.Name) {
                $problems += ('frontmatter name "' + $name + '" does not match directory "' + $dir.Name + '"')
            }
            $desc = Get-FrontmatterValue $frontmatter 'description'
            if ($null -eq $desc -or $desc -eq '') {
                $problems += 'no description: line'
            }
        }

        # Level-2 numbered headings, in document order.
        $headings = @()
        foreach ($l in $lines) {
            if ($l -match '^##\s+(\d+)\.\s+(.*)$') {
                $headings += [pscustomobject]@{ N = [int]$Matches[1]; Title = $Matches[2].Trim() }
            }
        }

        $missing = @()
        $outOfOrder = @()
        $cursor = 0
        foreach ($expected in $script:SkillSections) {
            $expectedNumber = 0
            $expectedTitle = $null
            if ($expected -match '^(\d+)\.\s+(.*)$') {
                $expectedNumber = [int]$Matches[1]
                $expectedTitle = $Matches[2]
            }
            $found = $null
            for ($i = $cursor; $i -lt @($headings).Count; $i++) {
                if ($headings[$i].N -eq $expectedNumber -and $headings[$i].Title.StartsWith($expectedTitle, [System.StringComparison]::Ordinal)) {
                    $found = $i
                    break
                }
            }
            if ($null -eq $found) {
                $missing += $expected
            }
            elseif ($found -gt $cursor) {
                $outOfOrder += ('"' + $expected + '" appears after an out-of-sequence heading')
                $cursor = $found + 1
            }
            else {
                $cursor = $found + 1
            }
        }

        foreach ($m in $missing) { $problems += ('missing section "' + $m + '"') }
        foreach ($m in $outOfOrder) { $problems += $m }

        if (@($problems).Count -eq 0) {
            $conforming++
            $verbose += ('{0,-24} ok (15 sections, frontmatter name matches directory)' -f $dir.Name)
        }
        else {
            foreach ($p in $problems) {
                $issues += ($relPath + ': ' + $p)
            }
            $details += ($relPath + ': ' + ($problems -join '; '))
        }
    }

    $details += ('{0} of {1} skills conform' -f $conforming, $checked)

    return [pscustomobject]@{
        Number  = 2
        Name    = 'SKILL.md template'
        Pass    = (@($issues).Count -eq 0)
        Summary = ('{0}/{1}' -f $conforming, $checked)
        Details = @($details + @($verbose))
        Issues  = @($issues)
    }
}

# ---------------------------------------------------------------------------
# Check 3 - Reference compliance
# ---------------------------------------------------------------------------

function Invoke-ReferenceCheck {
    $issues = @()
    $details = @()
    $verbose = @()

    $skillsRoot = Join-Path $script:RepoRoot 'skills'
    # skills/design/inspiration/ is a drop index, not a reference document. It
    # sits outside references/, so it is never scanned; its files are counted
    # and reported as excluded so the exclusion is visible rather than silent.
    $dropIndexes = @(
        (Join-Path $skillsRoot 'design\inspiration')
    )

    $checked = 0
    $conforming = 0
    $excluded = 0

    foreach ($dropRoot in $dropIndexes) {
        if (Test-Path -LiteralPath $dropRoot) {
            foreach ($f in @(Get-ChildItem -LiteralPath $dropRoot -Recurse -File -Filter *.md)) {
                $excluded++
                $verbose += ('excluded (drop index, not a reference document): ' + (Get-RelativePath $f.FullName))
            }
        }
    }

    $dirs = @(Get-ChildItem -LiteralPath $skillsRoot -Directory | Sort-Object Name)
    foreach ($dir in $dirs) {
        $refRoot = Join-Path $dir.FullName 'references'
        if (-not (Test-Path -LiteralPath $refRoot)) { continue }
        $refFiles = @(Get-ChildItem -LiteralPath $refRoot -Recurse -File -Filter *.md | Sort-Object FullName)
        foreach ($f in $refFiles) {
            $rel = Get-RelativePath $f.FullName
            $checked++
            $lines = Get-FileLines $f.FullName
            $hasFailureModes = $false
            foreach ($l in $lines) {
                if ($l -match '^#{2,3}\s+(?:\d+\.?\s+)?Failure modes') { $hasFailureModes = $true; break }
            }
            if ($hasFailureModes) {
                $conforming++
            }
            else {
                $issues += ($rel + ': no "Failure modes" heading')
                $details += ($rel + ': no "Failure modes" heading')
            }
        }
    }

    $details += ('{0} reference documents checked, {1} excluded (design/inspiration), {2} conform' -f $checked, $excluded, $conforming)

    return [pscustomobject]@{
        Number  = 3
        Name    = 'Reference compliance'
        Pass    = (@($issues).Count -eq 0)
        Summary = ('{0}/{1}' -f $conforming, $checked)
        Details = @($details + @($verbose))
        Issues  = @($issues)
    }
}

# ---------------------------------------------------------------------------
# Check 4 - Path integrity
# ---------------------------------------------------------------------------

# Extracts every repository path citation of the four supported shapes.
# Matches (plural) is load-bearing: one file may cite the same path many
# times, and an earlier version of this check used .Match and silently lost
# the second occurrence that differed from the first by one character.
$script:PathCitationPattern = '(RULEBOOK/[A-Za-z0-9._-]+\.md|skills/[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)*\.md|workflows/[A-Za-z0-9._-]+\.md|adapters/[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)*\.md)'

function Get-PathCitations {
    param([string]$Line)
    $found = @()
    foreach ($m in [regex]::Matches($Line, $script:PathCitationPattern)) {
        $found += $m.Value
    }
    # Unary comma: without it a single-element result unwraps to a scalar and
    # .Count throws under Set-StrictMode.
    return ,$found
}

function Invoke-PathIntegrityCheck {
    param([System.IO.FileInfo[]]$MarkdownFiles)

    $issues = @()
    $details = @()
    $verbose = @()

    $citationCount = 0
    $brokenCount = 0
    $perRoot = @{}
    $perFile = @()

    foreach ($f in $MarkdownFiles) {
        $fileHits = 0
        $lines = Get-FileLines $f.FullName
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $citations = Get-PathCitations $lines[$i]
            foreach ($cit in $citations) {
                $citationCount++
                $fileHits++
                $root = ($cit -split '/')[0]
                if (-not $perRoot.ContainsKey($root)) { $perRoot[$root] = 0 }
                $perRoot[$root]++
                $target = Join-Path $script:RepoRoot ($cit -replace '/', '\')
                if (-not (Test-Path -LiteralPath $target)) {
                    $brokenCount++
                    $issues += ('{0}:{1}: {2} (target does not exist)' -f (Get-RelativePath $f.FullName), ($i + 1), $cit)
                }
            }
        }
        $perFile += [pscustomobject]@{ File = $f; Hits = $fileHits }
    }

    foreach ($root in ($perRoot.Keys | Sort-Object)) {
        $details += ('  citations of {0}/ : {1}' -f $root, $perRoot[$root])
    }
    $details += ('  total citations: {0}, broken: {1}' -f $citationCount, $brokenCount)

    # Self-test: cross-check the per-line [regex]::Matches extraction against
    # Select-String -AllMatches over the richest file's whole text. The two
    # paths use different engines; if they disagree, the extraction is not
    # finding every occurrence and the check cannot be trusted.
    $worst = $null
    $worstCount = -1
    foreach ($pf in $perFile) {
        if ($pf.Hits -gt $worstCount) { $worstCount = $pf.Hits; $worst = $pf.File }
    }
    if ($null -ne $worst -and $worstCount -gt 0) {
        $joined = (Get-FileLines $worst.FullName) -join "`n"
        $hits = @(Select-String -InputObject $joined -Pattern $script:PathCitationPattern -AllMatches)
        $independent = 0
        foreach ($h in $hits) { $independent += $h.Matches.Count }
        $agree = ($independent -eq $worstCount)
        $verbose += ('self-test: {0} -> line-by-line extraction {1} citations, whole-file scan {2} ({3})' -f (Get-RelativePath $worst.FullName), $worstCount, $independent, $(if ($agree) { 'agree' } else { 'DISAGREE' }))
        if (-not $agree) {
            $issues += ('self-test failed on {0}: line-by-line extraction found {1} citations, whole-file scan found {2}' -f (Get-RelativePath $worst.FullName), $worstCount, $independent)
        }
    }

    return [pscustomobject]@{
        Number  = 4
        Name    = 'Path integrity'
        Pass    = ($brokenCount -eq 0 -and @($issues).Count -eq 0)
        Summary = ('{0} citations, {1} broken' -f $citationCount, $brokenCount)
        Details = @($details + @($verbose))
        Issues  = @($issues)
    }
}

# ---------------------------------------------------------------------------
# Check 5 - Section citation validity
# ---------------------------------------------------------------------------

$script:SectionCitationPattern = 'RULEBOOK/([A-Za-z0-9._-]+\.md)`?\s*\u00a7\s*(\d+)(?:\.(\d+))?'

function Test-SectionExists {
    param([string]$DocName, [string]$Major, [string]$Minor)

    $headings = Get-RulebookHeadingLines $DocName
    if ($null -eq $headings -or @($headings).Count -eq 0) { return $false }

    if ($Minor -eq $null -or $Minor -eq '') {
        $pattern = '^#{2,3}\s+' + [regex]::Escape($Major + '.') + '(\s|$)'
    }
    else {
        $pattern = '^#{2,3}\s+' + [regex]::Escape($Major + '.' + $Minor) + '(\s|$)'
    }

    foreach ($h in $headings) {
        if ($h -match $pattern) { return $true }
    }
    return $false
}

function Invoke-SectionCitationCheck {
    param([System.IO.FileInfo[]]$MarkdownFiles)

    $issues = @()
    $details = @()
    $verbose = @()

    $total = 0
    $valid = 0
    $invalid = 0
    $bareTail = 0

    foreach ($f in $MarkdownFiles) {
        $lines = Get-FileLines $f.FullName
        for ($i = 0; $i -lt $lines.Count; $i++) {
            foreach ($m in [regex]::Matches($lines[$i], $script:SectionCitationPattern)) {
                $total++
                $doc = $m.Groups[1].Value
                $major = $m.Groups[2].Value
                $minor = $m.Groups[3].Value
                $docPath = Join-Path $script:RepoRoot ('RULEBOOK/' + $doc)
                if (-not (Test-Path -LiteralPath $docPath)) {
                    $invalid++
                    $issues += ('{0}:{1}: RUELBOOK/{2} does not exist' -f (Get-RelativePath $f.FullName), ($i + 1), $doc)
                    continue
                }
                if (Test-SectionExists $doc $major $minor) {
                    $valid++
                    if ($minor -eq '' -and $major -eq '6' -and $doc -eq 'CORE.md') {
                        # The repaired form: section 6 is a numbered list, so
                        # "section 6, non-negotiable N" resolves to "## 6.".
                        $bareTail++
                    }
                }
                else {
                    $invalid++
                    $shown = $major
                    if ($minor -ne '') { $shown = $major + '.' + $minor }
                    $issues += ('{0}:{1}: RUELBOOK/{2} section {3} - no such heading' -f (Get-RelativePath $f.FullName), ($i + 1), $doc, $shown)
                }
            }
        }
    }

    $details += ('  total section citations: {0}' -f $total)
    $details += ('  valid: {0}, invalid: {1}' -f $valid, $invalid)
    if ($bareTail -gt 0) {
        $details += ('  accepted repair form: {0} citations of "RULEBOOK/CORE.md section 6, non-negotiable N" (section 6 is a numbered list)' -f $bareTail)
    }
    $details += '  note: CORE section 6 has no subheadings, so "section 6.N" is correctly rejected here'

    return [pscustomobject]@{
        Number  = 5
        Name    = 'Section citation validity'
        Pass    = ($invalid -eq 0)
        Summary = ('{0} citations, {1} invalid' -f $total, $invalid)
        Details = @($details + @($verbose))
        Issues  = @($issues)
    }
}

# ---------------------------------------------------------------------------
# Check 6 - Markdown hygiene
# ---------------------------------------------------------------------------

function Invoke-MarkdownHygieneCheck {
    param([System.IO.FileInfo[]]$MarkdownFiles)

    $issues = @()
    $details = @()
    $verbose = @()

    $oddFence = 0
    $boldBombs = 0
    $mojibake = 0

    foreach ($f in $MarkdownFiles) {
        $lines = Get-FileLines $f.FullName
        $rel = Get-RelativePath $f.FullName

        $fenceCount = 0
        foreach ($l in $lines) {
            foreach ($m in [regex]::Matches($l, '^(?:\s{0,3})(`{3,})')) {
                $fenceCount += ($m.Groups[1].Value.Length / 3)
            }
        }
        if ($fenceCount % 2 -ne 0) {
            $oddFence++
            $issues += ($rel + ': {0} code fences (odd - a fenced block is unclosed)' -f $fenceCount)
        }

        for ($i = 0; $i -lt $lines.Count; $i++) {
            $line = $lines[$i]
            $codeMask = Split-InlineCodeSpans $line

            foreach ($m in [regex]::Matches($line, $script:BoldBombPattern)) {
                if ($m.Index -lt $codeMask.Length -and $codeMask[$m.Index]) { continue }
                $boldBombs++
                $issues += ('{0}:{1}: malformed bold "****" near: {2}' -f $rel, ($i + 1), (Truncate $line))
            }

            foreach ($m in [regex]::Matches($line, $script:MojibakePattern)) {
                if ($m.Index -lt $codeMask.Length -and $codeMask[$m.Index]) { continue }
                $mojibake++
                $issues += ('{0}:{1}: mojibake U+{2:X4} near: {3}' -f $rel, ($i + 1), [int][char]$line[$m.Index], (Truncate $line))
            }
        }
    }

    $details += ('  fenced-code parity: {0} files with an odd fence count' -f $oddFence)
    $details += ('  malformed bold:     {0} occurrences' -f $boldBombs)
    $details += ('  mojibake:          {0} occurrences' -f $mojibake)
    $details += '  inline code spans are excluded from the bold and mojibake scans'
    if (@($issues).Count -gt 0) {
        $details += ('  total hygiene issues: {0}' -f @($issues).Count)
    }

    return [pscustomobject]@{
        Number  = 6
        Name    = 'Markdown hygiene'
        Pass    = (@($issues).Count -eq 0)
        Summary = ('{0} issues' -f @($issues).Count)
        Details = @($details + @($verbose))
        Issues  = @($issues)
    }
}

# ---------------------------------------------------------------------------
# Check 7 - Adapter integrity
# ---------------------------------------------------------------------------

function Get-CursorRuleFrontmatter {
    param([string]$FilePath)
    $lines = Get-FileLines $FilePath
    $frontmatter = Test-FrontmatterBlock $lines
    if ($null -eq $frontmatter) { return $null }
    return [pscustomobject]@{ Lines = $frontmatter }
}

function Get-ClaudeAlwaysOnSet {
    $path = Join-Path $script:RepoRoot 'adapters/claude-code/CLAUDE.md'
    $lines = Get-FileLines $path
    $found = @()
    $evidence = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        foreach ($m in [regex]::Matches($lines[$i], '@\{\{AOS_ROOT\}\}/RULEBOOK/([A-Za-z0-9._-]+\.md)')) {
            $found += $m.Groups[1].Value
            $evidence += ('  CLAUDE.md:{0}: @RULEBOOK/{1}' -f ($i + 1), $m.Groups[1].Value)
        }
    }
    return [pscustomobject]@{ Set = (ConvertTo-Set $found); Evidence = $evidence; Method = '@import lines in adapters/claude-code/CLAUDE.md' }
}

function Get-CodexAlwaysOnSet {
    $path = Join-Path $script:RepoRoot 'adapters/codex/AGENTS.md'
    $lines = Get-FileLines $path

    # Primary: numbered always-on declarations in the section headed "## 1.".
    # The brief calls these "the always-on declarations", so only numbered
    # items count; a prose sentence elsewhere in the section that re-cites
    # CORE.md is not a declaration.
    $inSection = $false
    $found = @()
    $evidence = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l -match '^#{2,}\s+1\.') { $inSection = $true; continue }
        if ($l -match '^#{2,}\s+\d+\.') { $inSection = $false; continue }
        if ($inSection -and $l -match '^\s{0,3}\d+\.\s') {
            foreach ($m in [regex]::Matches($l, 'RULEBOOK/([A-Za-z0-9._-]+\.md)')) {
                $found += $m.Groups[1].Value
                $evidence += ('  AGENTS.md:{0}: RUELBOOK/{1}' -f ($i + 1), $m.Groups[1].Value)
            }
        }
    }

    $method = 'numbered always-on declarations in section 1 of adapters/codex/AGENTS.md'

    if (@($found).Count -eq 0) {
        # Fallback: numbered declarations anywhere in the file, in case the
        # always-on section is renumbered or reworded.
        $method = 'numbered "N. RULEBOOK/<doc>.md" declarations anywhere in adapters/codex/AGENTS.md'
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '^\s{0,3}\d+\.\s') {
                foreach ($m in [regex]::Matches($lines[$i], 'RULEBOOK/([A-Za-z0-9._-]+\.md)')) {
                    $found += $m.Groups[1].Value
                    $evidence += ('  AGENTS.md:{0}: RUELBOOK/{1}' -f ($i + 1), $m.Groups[1].Value)
                }
            }
        }
    }

    return [pscustomobject]@{ Set = (ConvertTo-Set $found); Evidence = $evidence; Method = $method }
}

function Get-CursorAlwaysOnSet {
    param([ref]$AlwaysApplyFiles)

    $rulesDir = Join-Path $script:RepoRoot 'adapters/cursor/rules'
    $ruleFiles = @(Get-ChildItem -LiteralPath $rulesDir -File -Filter *.mdc | Sort-Object Name)

    $found = @()
    $evidence = @()
    $alwaysFiles = @()

    foreach ($f in $ruleFiles) {
        $fm = Get-CursorRuleFrontmatter $f.FullName
        if ($null -eq $fm) { continue }
        $alwaysApply = Get-FrontmatterValue $fm.Lines 'alwaysApply'
        if ($alwaysApply -eq 'true') {
            $alwaysFiles += $f.Name
            $lines = Get-FileLines $f.FullName
            for ($i = 0; $i -lt $lines.Count; $i++) {
                foreach ($m in [regex]::Matches($lines[$i], '@\{\{AOS_ROOT\}\}/RULEBOOK/([A-Za-z0-9._-]+\.md)')) {
                    $found += $m.Groups[1].Value
                    $evidence += ('  {0}:{1}: @RULEBOOK/{2}' -f $f.Name, ($i + 1), $m.Groups[1].Value)
                }
            }
        }
    }

    $AlwaysApplyFiles.Value = $alwaysFiles
    return [pscustomobject]@{
        Set      = (ConvertTo-Set $found)
        Evidence = $evidence
        Method   = '@RULEBOOK/ imports in the cursor rules carrying alwaysApply: true'
    }
}

function Get-GenericAlwaysOnSet {
    $path = Join-Path $script:RepoRoot 'adapters/generic/system-prompt.md'
    $lines = Get-FileLines $path

    $found = @()
    $evidence = @()

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        # Form 1: a numbered list item naming an always-on document.
        if ($l -match '^\s{0,3}\d+\.\s+([A-Z][A-Z-]+)') {
            $token = $Matches[1]
            if ($l -match '(?i)always' -and $script:AlwaysOnAliases.Contains($token)) {
                $found += $script:AlwaysOnAliases[$token]
                $evidence += ('  system-prompt.md:{0}: "{1}" -> {2}' -f ($i + 1), $token, $script:AlwaysOnAliases[$token])
            }
        }
        # Form 2: the "Always load - ..." summary line.
        if ($l -match '(?i)always\s+load') {
            foreach ($token in $script:AlwaysOnAliases.Keys) {
                if ($l -match ('(?<![A-Za-z-])' + $token + '(?![A-Za-z-])')) {
                    $found += $script:AlwaysOnAliases[$token]
                    $evidence += ('  system-prompt.md:{0}: "always load" summary names {1}' -f ($i + 1), $token)
                }
            }
        }
    }

    return [pscustomobject]@{
        Set      = (ConvertTo-Set $found)
        Evidence = $evidence
        Method   = 'documents named as always-on in adapters/generic/system-prompt.md'
    }
}

function Invoke-AdapterIntegrityCheck {
    $issues = @()
    $details = @()
    $verbose = @()

    # --- 7a. Always-on set equivalence -------------------------------------
    $claude = Get-ClaudeAlwaysOnSet
    $codex = Get-CodexAlwaysOnSet
    $cursorAlwaysFiles = @()
    $cursor = Get-CursorAlwaysOnSet ([ref]$cursorAlwaysFiles)
    $generic = Get-GenericAlwaysOnSet

    $adapters = [ordered]@{
        'claude-code' = $claude
        'codex'       = $codex
        'cursor'      = $cursor
        'generic'     = $generic
    }

    foreach ($key in $adapters.Keys) {
        $a = $adapters[$key]
        $verbose += ($key + ': ' + (@($a.Set) -join ', '))
        $verbose += ('  extracted from ' + $a.Method)
        foreach ($e in $a.Evidence) { $verbose += $e }
    }

    $reference = $claude.Set
    foreach ($key in $adapters.Keys) {
        $actual = $adapters[$key].Set
        foreach ($m in @($reference | Where-Object { $actual -notcontains $_ })) {
            $issues += ('always-on set drift: ' + $key + ' does not load ' + $m)
        }
        foreach ($e in @($actual | Where-Object { $reference -notcontains $_ })) {
            $issues += ('always-on set drift: ' + $key + ' loads ' + $e + ', which claude-code does not')
        }
    }

    $alwaysOnOk = (@($issues).Count -eq 0)
    $details += ('  always-on equivalence: {0} adapters, each loading {1} documents' -f $adapters.Keys.Count, @($reference).Count)

    # --- 7b. Cursor rule frontmatter ---------------------------------------
    $rulesDir = Join-Path $script:RepoRoot 'adapters/cursor/rules'
    $ruleFiles = @(Get-ChildItem -LiteralPath $rulesDir -File -Filter *.mdc | Sort-Object Name)
    $expectedAlways = @('00-core-rulebook.mdc', '01-load-model.mdc', '02-authority-and-non-negotiables.mdc', '03-always-engineering-discipline.mdc')

    $badFrontmatter = 0
    $foundAlways = @()
    foreach ($f in $ruleFiles) {
        $fm = Get-CursorRuleFrontmatter $f.FullName
        if ($null -eq $fm) {
            $issues += (Get-RelativePath $f.FullName + ': no frontmatter block')
            $badFrontmatter++
            continue
        }
        $desc = Get-FrontmatterValue $fm.Lines 'description'
        $always = Get-FrontmatterValue $fm.Lines 'alwaysApply'
        if ($null -eq $desc -or $desc -eq '') {
            $issues += (Get-RelativePath $f.FullName + ': frontmatter has no description:')
            $badFrontmatter++
        }
        if ($null -eq $always -or $always -eq '') {
            $issues += (Get-RelativePath $f.FullName + ': frontmatter has no alwaysApply:')
            $badFrontmatter++
        }
        if ($always -eq 'true') { $foundAlways += $f.Name }
        $verbose += ('  {0,-44} alwaysApply: {1}' -f $f.Name, $always)
    }

    $missingAlways = @($expectedAlways | Where-Object { $foundAlways -notcontains $_ })
    $unexpectedAlways = @($foundAlways | Where-Object { $expectedAlways -notcontains $_ })
    foreach ($m in $missingAlways) { $issues += ('cursor rules: expected ' + $m + ' to be alwaysApply: true') }
    foreach ($u in $unexpectedAlways) { $issues += ('cursor rules: ' + $u + ' is alwaysApply: true but is not one of the four foundation rules') }
    if (@($foundAlways).Count -ne $expectedAlways.Count) {
        $issues += ('cursor rules: expected exactly 4 alwaysApply: true files, found {0}' -f @($foundAlways).Count)
    }

    $frontmatterOk = ($badFrontmatter -eq 0 -and @($missingAlways).Count -eq 0 -and @($unexpectedAlways).Count -eq 0)
    $details += ('  cursor frontmatter: {0} rules, {1} alwaysApply: true ({2})' -f $ruleFiles.Count, @($foundAlways).Count, ($foundAlways -join ', '))

    # --- 7c. Cursor description fidelity -----------------------------------
    $descChecked = 0
    $descOk = 0
    foreach ($f in $ruleFiles) {
        if ($f.Name -notmatch '^10-skill-(.+)\.mdc$') { continue }
        $skillName = $Matches[1]
        $descChecked++
        $fm = Get-CursorRuleFrontmatter $f.FullName
        $cursorDesc = ''
        if ($null -ne $fm) { $cursorDesc = Get-FrontmatterValue $fm.Lines 'description' }
        $skillPath = Join-Path $script:RepoRoot ("skills/$skillName/SKILL.md")
        if (-not (Test-Path -LiteralPath $skillPath)) {
            $issues += (Get-RelativePath $f.FullName + ': no skills/' + $skillName + '/SKILL.md to compare against')
            continue
        }
        $skillFm = Test-FrontmatterBlock (Get-FileLines $skillPath)
        $skillDesc = ''
        if ($null -ne $skillFm) { $skillDesc = Get-FrontmatterValue $skillFm 'description' }
        if ($null -eq $skillDesc) { $skillDesc = '' }
        if ($cursorDesc -ceq $skillDesc) {
            $descOk++
            $verbose += ('  {0,-44} description matches SKILL.md byte-for-byte' -f $f.Name)
        }
        else {
            $issues += (Get-RelativePath $f.FullName + ': description: does not appear byte-for-byte in skills/' + $skillName + '/SKILL.md')
            $details += (Get-RelativePath $f.FullName + ': description differs from SKILL.md')
            $details += ('    cursor: ' + (Truncate $cursorDesc 160))
            $details += ('    skill : ' + (Truncate $skillDesc 160))
        }
    }
    $details += ('  cursor description fidelity: {0} of {1} skill rules match SKILL.md exactly' -f $descOk, $descChecked)

    # --- 7d. Adapter script syntax -----------------------------------------
    $psFiles = @(Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'adapters') -Recurse -File -Filter *.ps1 | Sort-Object FullName)
    $psOk = 0
    foreach ($p in $psFiles) {
        $text = Get-Content -LiteralPath $p.FullName -Raw -Encoding UTF8
        $parseErrors = $null
        $tokens = $null
        try {
            $tokens = [System.Management.Automation.PSParser]::Tokenize($text, [ref]$parseErrors)
        }
        catch {
            $issues += (Get-RelativePath $p.FullName + ': PowerShell parser threw: ' + $_.Exception.Message)
            continue
        }
        if ($null -ne $parseErrors -and $parseErrors.Count -gt 0) {
            foreach ($pe in $parseErrors) {
                $issues += ('{0}:{1}: {2}' -f (Get-RelativePath $p.FullName), $pe.Token.StartLine, $pe.Message)
            }
        }
        else {
            $psOk++
            $verbose += ('  {0} parses cleanly ({1} tokens)' -f (Get-RelativePath $p.FullName), $tokens.Count)
        }
    }

    $details += ('  adapter scripts: {0} of {1} parse cleanly' -f $psOk, $psFiles.Count)

    $subChecksPassed = 0
    if ($alwaysOnOk) { $subChecksPassed++; $verbose += '  sub-check 7a always-on equivalence: PASS' } else { $verbose += '  sub-check 7a always-on equivalence: FAIL' }
    if ($frontmatterOk) { $subChecksPassed++; $verbose += '  sub-check 7b cursor rule frontmatter: PASS' } else { $verbose += '  sub-check 7b cursor rule frontmatter: FAIL' }
    if ($descChecked -gt 0 -and $descOk -eq $descChecked) { $subChecksPassed++; $verbose += '  sub-check 7c cursor description fidelity: PASS' } else { $verbose += '  sub-check 7c cursor description fidelity: FAIL' }
    if ($psFiles.Count -gt 0 -and $psOk -eq $psFiles.Count) { $subChecksPassed++; $verbose += '  sub-check 7d adapter script syntax: PASS' } else { $verbose += '  sub-check 7d adapter script syntax: FAIL' }

    return [pscustomobject]@{
        Number  = 7
        Name    = 'Adapter integrity'
        Pass    = (@($issues).Count -eq 0)
        Summary = ('{0}/4 sub-checks' -f $subChecksPassed)
        Details = @($details + @($verbose))
        Issues  = @($issues)
    }
}

# ---------------------------------------------------------------------------
# Check 8 - Cross-layer coverage
# ---------------------------------------------------------------------------

function Get-AdapterReferenceText {
    $parts = @()
    $root = Join-Path $script:RepoRoot 'adapters'
    $files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Include *.md, *.mdc)
    foreach ($f in $files) {
        $lines = Get-FileLines $f.FullName
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $parts += ($f.Name + ':' + ($i + 1) + ': ' + $lines[$i])
        }
    }
    return ($parts -join "`n")
}

function Get-SectionBody {
    <# Lines of the body of a heading, selected by a regex on the heading line. #>
    param([string]$FilePath, [string]$HeadingPattern)
    $lines = Get-FileLines $FilePath
    $body = @()
    $inSection = $false
    foreach ($l in $lines) {
        if ($l -match '^#{1,6}\s') {
            if ($l -match $HeadingPattern) { $inSection = $true } elseif ($inSection) { break }
            continue
        }
        if ($inSection) { $body += $l }
    }
    return ,$body
}

function Invoke-CrossLayerCheck {
    $issues = @()
    $details = @()
    $verbose = @()

    $skillsRoot = Join-Path $script:RepoRoot 'skills'
    $skillNames = @(Get-ChildItem -LiteralPath $skillsRoot -Directory | ForEach-Object { $_.Name })
    $skillSet = ConvertTo-Set $skillNames

    $workflowNames = @(Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'workflows') -File -Filter *.md | ForEach-Object { $_.BaseName })
    $workflowSet = ConvertTo-Set $workflowNames

    # --- 8a. Skills named in CORE 5.2 worked compositions exist -------------
    $corePath = Join-Path $script:RepoRoot 'RULEBOOK/CORE.md'
    $coreBody = Get-SectionBody -FilePath $corePath -HeadingPattern '^#{2,}\s*5\.2\s'
    $coreCited = @()
    foreach ($l in $coreBody) {
        foreach ($m in [regex]::Matches($l, 'skills/([a-z0-9][a-z0-9-]*)')) {
            $coreCited += $m.Groups[1].Value
        }
    }
    $coreCited = ConvertTo-Set $coreCited
    foreach ($s in $coreCited) {
        if ($skillSet -notcontains $s) {
            $issues += ('RULEBOOK/CORE.md 5.2 cites skills/' + $s + ', which does not exist')
        }
        else {
            $verbose += ('  CORE 5.2 names skills/' + $s + ' - directory exists')
        }
    }
    $details += ('  CORE.md 5.2 names {0} skills, all of which exist' -f @($coreCited).Count)

    # --- 8b/8c. Adapter reachability ---------------------------------------
    $adapterText = Get-AdapterReferenceText

    $adapterSkillRefs = @()
    foreach ($m in [regex]::Matches($adapterText, 'skills/([a-z0-9][a-z0-9-]*)')) {
        $adapterSkillRefs += $m.Groups[1].Value
    }
    $adapterSkillSet = ConvertTo-Set $adapterSkillRefs
    foreach ($s in $adapterSkillSet) {
        if ($skillSet -notcontains $s) {
            $issues += ('adapters cite skills/' + $s + ', which does not exist')
        }
    }

    $unreachableSkills = @()
    foreach ($s in $skillNames) {
        if ($adapterSkillSet -notcontains $s) {
            $unreachableSkills += $s
            $issues += ('skills/' + $s + '/SKILL.md is not referenced by any adapter')
        }
        else {
            $verbose += ('  skills/' + $s + '/SKILL.md reachable from at least one adapter')
        }
    }
    $details += ('  skills reachable from adapters: {0} of {1}' -f ($skillNames.Count - @($unreachableSkills).Count), $skillNames.Count)

    $adapterWorkflowRefs = @()
    foreach ($m in [regex]::Matches($adapterText, 'workflows/([a-z0-9][a-z0-9-]*)')) {
        $adapterWorkflowRefs += $m.Groups[1].Value
    }
    $adapterWorkflowSet = ConvertTo-Set $adapterWorkflowRefs
    foreach ($w in $adapterWorkflowSet) {
        if ($workflowSet -notcontains $w) {
            $issues += ('adapters cite workflows/' + $w + '.md, which does not exist')
        }
    }

    $unroutedWorkflows = @()
    foreach ($w in $workflowNames) {
        if ($adapterWorkflowSet -notcontains $w) {
            $unroutedWorkflows += $w
            $issues += ('workflows/' + $w + '.md is not referenced by any adapter')
        }
        else {
            $verbose += ('  workflows/' + $w + '.md referenced by an adapter')
        }
    }
    $details += ('  workflows routed by adapters: {0} of {1}' -f ($workflowNames.Count - @($unroutedWorkflows).Count), $workflowNames.Count)

    return [pscustomobject]@{
        Number  = 8
        Name    = 'Cross-layer coverage'
        Pass    = (@($issues).Count -eq 0)
        Summary = ('{0} skills, {1} workflows' -f $skillNames.Count, $workflowNames.Count)
        Details = @($details + @($verbose))
        Issues  = @($issues)
    }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

$script:RepoRoot = Resolve-RepoRoot -RequestedPath $Path

if (-not (Test-RepoLayout $script:RepoRoot)) {
    Write-Out ('Not an AOS repository root: {0}' -f $script:RepoRoot) -Color 'Red'
    Write-Out 'Expected subdirectories: RULEBOOK/, skills/, workflows/, adapters/' -Color 'Red'
    Write-Out 'Pass -Path <repo-root> to override.' -Color 'Red'
    exit 2
}

$script:RepoFiles = Get-RepoFiles
$script:MarkdownFiles = Get-MarkdownFiles -RepoFiles $script:RepoFiles
$script:IssueTotal = 0

function Show-Result {
    param([pscustomobject]$Result)

    Write-CheckHeader -Number $Result.Number -Title $Result.Name

    # Details behind a PASS appear only with -Verbose; the numbers behind a
    # FAIL always appear, because a failing check with no evidence is not
    # actionable.
    $showDetails = ($VerbosePreference -eq 'Continue')
    if (-not $Result.Pass) { $showDetails = $true }

    if ($showDetails) {
        foreach ($d in $Result.Details) {
            if ($d -ne $null -and $d.Trim() -ne '') { Write-Detail $d }
        }
    }

    if ($Result.Pass) {
        Write-Ok $Result.Summary
    }
    else {
        foreach ($i in $Result.Issues) {
            Write-Issue $i
        }
        Write-Out ('    FAIL  ' + $Result.Summary) -Color 'Red'
    }

    $script:IssueTotal += @($Result.Issues).Count
    return $Result
}

$script:Results = New-Object System.Collections.ArrayList

if ($WhatIf) {
    Write-Out 'AOS repository verifier  -  WHAT-IF (no checks executed)' -Color 'Yellow'
    Write-Out ('Repository root: {0}' -f $script:RepoRoot) -Color 'Yellow'
    Write-Out ('Markdown files in scope: {0} (.md and .mdc, .git excluded)' -f $script:MarkdownFiles.Count) -Color 'Yellow'
    Write-Out ''
    Write-Out 'Checks that would run:' -Color 'Yellow'
    Write-Out '  1. Inventory                  - file counts and byte totals per area, zero-byte files' -Color 'Gray'
    Write-Out '  2. SKILL.md template          - frontmatter and the 15 numbered sections in order' -Color 'Gray'
    Write-Out '  3. Reference compliance       - every references/*.md carries a "Failure modes" heading' -Color 'Gray'
    Write-Out '  4. Path integrity            - every RULEBOOK/, skills/, workflows/, adapters/ citation resolves' -Color 'Gray'
    Write-Out '  5. Section citation validity - every section N.M citation resolves to a heading' -Color 'Gray'
    Write-Out '  6. Markdown hygiene          - fence parity, malformed bold, double-encoded UTF-8' -Color 'Gray'
    Write-Out '  7. Adapter integrity         - always-on set equivalence, cursor frontmatter and descriptions' -Color 'Gray'
    Write-Out '  8. Cross-layer coverage      - every skill and workflow is reachable from an adapter' -Color 'Gray'
    Write-Out ''
    Write-Out 'This script is read-only. Nothing was modified.' -Color 'Yellow'
    exit 0
}

Write-Out ''
Write-Out ('AOS repository verifier  -  {0}' -f $script:RepoRoot) -Color 'White'
Write-Out ('{0} files in scope, {1} of them markdown' -f $script:RepoFiles.Count, $script:MarkdownFiles.Count) -Color 'DarkGray'

[void]$script:Results.Add((Show-Result (Invoke-InventoryCheck $script:RepoFiles)))
[void]$script:Results.Add((Show-Result (Invoke-SkillTemplateCheck)))
[void]$script:Results.Add((Show-Result (Invoke-ReferenceCheck)))
[void]$script:Results.Add((Show-Result (Invoke-PathIntegrityCheck $script:MarkdownFiles)))
[void]$script:Results.Add((Show-Result (Invoke-SectionCitationCheck $script:MarkdownFiles)))
[void]$script:Results.Add((Show-Result (Invoke-MarkdownHygieneCheck $script:MarkdownFiles)))
[void]$script:Results.Add((Show-Result (Invoke-AdapterIntegrityCheck)))
[void]$script:Results.Add((Show-Result (Invoke-CrossLayerCheck)))

# --- Summary table -----------------------------------------------------------
Write-Out ''
Write-Out ('=' * 74) -Color 'White'
Write-Out 'SUMMARY' -Color 'White'
Write-Out ('=' * 74) -Color 'White'
Write-Out ''
Write-Out 'Check                          Result' -Color 'White'
foreach ($r in $script:Results) {
    $label = ('{0}. {1}' -f $r.Number, $r.Name)
    $status = 'PASS'
    $color = 'Green'
    if (-not $r.Pass) { $status = 'FAIL'; $color = 'Red' }
    $line = ('{0,-31} {1,-6} {2}' -f $label, $status, $r.Summary)
    Write-Out $line -Color $color
}
Write-Out ''

if ($script:IssueTotal -eq 0) {
    Write-Out 'RESULT: PASS' -Color 'Green'
    exit 0
}
else {
    Write-Out ('RESULT: FAIL ({0} issues)' -f $script:IssueTotal) -Color 'Red'
    exit 1
}