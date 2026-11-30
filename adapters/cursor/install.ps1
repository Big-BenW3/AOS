<#
.SYNOPSIS
    Installs the AOS Cursor adapter into a Cursor project.

.DESCRIPTION
    Writes the rules in adapters/cursor/rules/ into <Target>/.cursor/rules/ so that Cursor
    loads the AOS RULEBOOK, skills, and workflows.

    Two modes:

      Copy     Rewrites the @{{AOS_ROOT}} references in each .mdc to the real path from the
               target project back to the AOS repository, then copies the files into
               <Target>/.cursor/rules/. This is the mode that works from any project
               location, including when the AOS repository sits outside the Cursor project.

      Symlink  Writes the same rewritten files to <AOS>/adapters/cursor/.generated/ and points
               <Target>/.cursor/rules/ at that directory with a directory symlink (or a
               junction, if the shell cannot create symlinks). One command then picks up every
               AOS change at once. It is NOT live: the @-paths are rewritten for the target
               project, so the installer has to run again after an AOS change.

    The installer is idempotent. It never deletes a file that is not one of its own rule files.

.PARAMETER Target
    The Cursor project directory to install into. Defaults to the current directory.
    Created if it does not exist.

.PARAMETER Mode
    Copy (default) or Symlink. See the description above.

.PARAMETER Force
    Overwrite an existing .cursor/rules directory that contains files this installer did not
    write, or refresh rules whose content changed. Without it, a foreign or stale destination is
    refused rather than clobbered.

.PARAMETER WhatIf
    Shows what would happen without writing anything.

.EXAMPLE
    .\install.ps1 -Target C:\dev\my-app

.EXAMPLE
    .\install.ps1 -Target ..\my-app -Mode Symlink -Force

.NOTES
    Windows PowerShell 5.1 compatible. No modules required.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string] $Target = (Get-Location).ProviderPath,

    [ValidateSet('Copy', 'Symlink')]
    [string] $Mode = 'Copy',

    [switch] $Force
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------------------------

function Write-Step {
    param([string] $Message)
    Write-Host "  $Message"
}

function Write-Ok {
    param([string] $Message)
    Write-Host "  " -NoNewline
    Write-Host "OK  " -ForegroundColor Green -NoNewline
    Write-Host $Message
}

function Write-Warn {
    param([string] $Message)
    Write-Host "  " -NoNewline
    Write-Host "!!  " -ForegroundColor Yellow -NoNewline
    Write-Host $Message
}

function Write-Head {
    param([string] $Message)
    Write-Host ""
    Write-Host $Message -ForegroundColor Cyan
}

function Get-FullPath {
    <# Lexically normalises a path without requiring it to exist (Resolve-Path does not). #>
    param([Parameter(Mandatory = $true)][string] $Path)

    if (-not [System.IO.Path]::IsPathRooted($Path)) {
        $Path = Join-Path (Get-Location).ProviderPath $Path
    }

    return [System.IO.Path]::GetFullPath($Path)
}

function Get-RelativePath {
    <#
      Path from one directory to another, using forward slashes, so the result is usable both
      in a file path and inside a Cursor @-reference. Lexical rather than filesystem-based, so
      it still answers correctly under -WhatIf when the target directory has not been created
      yet. .NET Framework 4.x has no [System.IO.Path]::GetRelativePath to lean on.
    #>
    param(
        [Parameter(Mandatory = $true)][string] $FromDirectory,
        [Parameter(Mandatory = $true)][string] $ToDirectory
    )

    $from = (Get-FullPath $FromDirectory).TrimEnd('\', '/')
    $to   = (Get-FullPath $ToDirectory).TrimEnd('\', '/')

    if ($from -eq $to) { return '.' }

    $fromParts = $from.Split('\')
    $toParts   = $to.Split('\')

    $common = 0
    while ($common -lt $fromParts.Length -and $common -lt $toParts.Length -and
           [string]::Equals($fromParts[$common], $toParts[$common],
                            [System.StringComparison]::OrdinalIgnoreCase)) {
        $common++
    }

    # No common root at all, i.e. a different drive: no relative path exists, so use absolute.
    if ($common -eq 0) { return ($to -replace '\\', '/') }

    $segments = @()
    for ($i = 0; $i -lt ($fromParts.Length - $common); $i++) { $segments += '..' }
    for ($i = $common; $i -lt $toParts.Length; $i++) { $segments += $toParts[$i] }

    if ($segments.Count -eq 0) { return '.' }
    return ($segments -join '/')
}

function Get-LinkInfo {
    <# Returns whether a path is a symbolic link or junction, and what it points at. #>
    param([Parameter(Mandatory = $true)][string] $Path)

    $item = Get-Item -LiteralPath $Path -Force
    if ($null -eq $item.LinkType) {
        return [pscustomobject]@{
            IsLink   = $false
            LinkType = ''
            Target   = $null
        }
    }

    $targetPath = $null
    try { $targetPath = $item.Target } catch { $targetPath = $null }

    return [pscustomobject]@{
        IsLink   = $true
        LinkType = [string] $item.LinkType
        Target   = $targetPath
    }
}

function New-DirectoryLink {
    <#
      Creates a directory symbolic link. Falls back to a junction, which needs no elevation on
      NTFS, when the shell or the OS refuses the symlink. Returns the kind that was created.
    #>
    param(
        [Parameter(Mandatory = $true)][string] $LinkPath,
        [Parameter(Mandatory = $true)][string] $PointTo
    )

    $symbolicLinkFailure = $null

    try {
        New-Item -Path $LinkPath -ItemType SymbolicLink -Target $PointTo -ErrorAction Stop |
            Out-Null
        return 'SymbolicLink'
    }
    catch {
        $symbolicLinkFailure = $_.Exception.Message
    }

    try {
        New-Item -Path $LinkPath -ItemType SymbolicLink -Value $PointTo -ErrorAction Stop |
            Out-Null
        return 'SymbolicLink'
    }
    catch {
        # fall through to the junction
    }

    try {
        New-Item -Path $LinkPath -ItemType Junction -Target $PointTo -ErrorAction Stop |
            Out-Null
        Write-Warn ("Could not create a symbolic link ({0})." -f $symbolicLinkFailure)
        Write-Warn "Created a junction instead - it needs no elevation, but it is not a symlink."
        Write-Warn "Developer Mode (Windows 10 1703+) or an elevated shell will give a real symlink."
        return 'Junction'
    }
    catch {
        throw ("Could not create a directory link at '{0}'. {1}" -f $LinkPath, $_.Exception.Message)
    }
}

function Remove-DirectoryLink {
    <#
      Deletes a symbolic link or junction, and only that. Remove-Item is unreliable on a
      reparse point in Windows PowerShell 5.1, so this goes through DirectoryInfo.Delete(),
      which removes the link rather than its target.
    #>
    param([Parameter(Mandatory = $true)][string] $LinkPath)

    $item = Get-Item -LiteralPath $LinkPath -Force
    if ($null -eq $item.LinkType) {
        throw "Refusing to remove '$LinkPath': it is a real directory, not a link."
    }

    try {
        $item.Delete()
    }
    catch {
        Remove-Item -LiteralPath $LinkPath -Force
    }
}

function Convert-DirectoryToLink {
    <#
      Symlink mode needs the destination to be a link, not a real directory. When there is
      already a real directory there, move it aside rather than deleting it - the files in it
      are the user's.
    #>
    param(
        [Parameter(Mandatory = $true)][string] $DirectoryPath
    )

    if (-not (Test-Path -LiteralPath $DirectoryPath)) { return $null }

    $info = Get-LinkInfo -Path $DirectoryPath
    if ($info.IsLink) {
        if ($PSCmdlet.ShouldProcess($DirectoryPath, 'Replace destination link')) {
            Remove-DirectoryLink -LinkPath $DirectoryPath
        }
        return $null
    }

    if (-not $Force) {
        throw ("Symlink mode needs '{0}' to be a link, but it is a real directory containing " +
               "your own files. Re-run with -Force to move it aside and replace it with a link.") -f $DirectoryPath
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $moved = "{0}.backup-{1}" -f $DirectoryPath, $stamp
    if ($PSCmdlet.ShouldProcess($DirectoryPath, "Move existing directory aside as '$moved'")) {
        Move-Item -LiteralPath $DirectoryPath -Destination $moved
        Write-Warn "Moved the existing directory to '$moved'"
        Write-Warn "Nothing was deleted. Move anything you want from it back, then delete it."
    }
    return $moved
}

# ---------------------------------------------------------------------------------------------
# Locate the two roots
# ---------------------------------------------------------------------------------------------

Write-Head 'AOS Cursor adapter - install'

# $PSScriptRoot is adapters/cursor. The AOS repository root is two levels up.
$aosRoot = Get-FullPath (Join-Path $PSScriptRoot '..\..')

if (-not (Test-Path -LiteralPath (Join-Path $aosRoot 'RULEBOOK\CORE.md'))) {
    throw ("The AOS repository root was not found above this script (looked at '{0}'). " +
           "Run this from inside an AOS checkout.") -f $aosRoot
}

$rulesSource = Join-Path $aosRoot 'adapters\cursor\rules'
if (-not (Test-Path -LiteralPath $rulesSource)) {
    throw "No rules directory at '$rulesSource'."
}

if (-not (Test-Path -LiteralPath $Target)) {
    if ($PSCmdlet.ShouldProcess($Target, 'Create target directory')) {
        New-Item -Path $Target -ItemType Directory -Force | Out-Null
        Write-Ok "Created target directory '$Target'"
    }
}

$targetRoot = Get-FullPath $Target
$destDir    = Join-Path $targetRoot '.cursor\rules'

Write-Step ("AOS repository : {0}" -f $aosRoot)
Write-Step ("Rules source   : {0}" -f $rulesSource)
Write-Step ("Target project : {0}" -f $targetRoot)
Write-Step ("Destination    : {0}" -f $destDir)
Write-Step ("Mode           : {0}" -f $Mode)

# ---------------------------------------------------------------------------------------------
# The relative path that replaces {{AOS_ROOT}} in every .mdc file
# ---------------------------------------------------------------------------------------------

$relativeAos = Get-RelativePath -FromDirectory $targetRoot -ToDirectory $aosRoot
$prefixWithSlash = if ($relativeAos -eq '.') { '' } else { "$relativeAos/" }

Write-Step ("@-path prefix  : '{0}'" -f $relativeAos)
if ($relativeAos -match '^[A-Za-z]:') {
    Write-Warn "The AOS repository is outside the target project."
    Write-Warn "The @-references now hold absolute paths - moving either directory breaks them."
}

$sourceFiles = @(Get-ChildItem -LiteralPath $rulesSource -Filter '*.mdc' -File | Sort-Object Name)
if ($sourceFiles.Count -eq 0) {
    throw "No .mdc files found in '$rulesSource'."
}

$manifest = @($sourceFiles | ForEach-Object { $_.Name })

function Get-RuleContent {
    param([Parameter(Mandatory = $true)][System.IO.FileInfo] $File)

    $text = [System.IO.File]::ReadAllText($File.FullName, [System.Text.Encoding]::UTF8)
    $text = $text.Replace('{{AOS_ROOT}}/', $prefixWithSlash)
    $text = $text.Replace('{{AOS_ROOT}}', $relativeAos)

    if ($text.Contains('{{AOS_ROOT}}')) {
        throw ("Unresolved placeholder remains in '{0}'. The installer did not rewrite it." -f $File.Name)
    }

    return $text
}

# ---------------------------------------------------------------------------------------------
# Work out whether the destination is ours to write
# ---------------------------------------------------------------------------------------------

$destIsLink   = $false
$destLinkKind = ''
$destContents = @()
$foreignFiles = @()
$staleFiles   = @()
$freshCount   = 0

if (Test-Path -LiteralPath $destDir) {
    $linkInfo = Get-LinkInfo -Path $destDir

    if ($linkInfo.IsLink) {
        $destIsLink   = $true
        $destLinkKind = $linkInfo.LinkType
    }
    else {
        $destContents = @(Get-ChildItem -LiteralPath $destDir -Force | Select-Object -ExpandProperty Name)
        $foreignFiles = @($destContents | Where-Object { $manifest -notcontains $_ })

        foreach ($name in $manifest) {
            $path = Join-Path $destDir $name
            if (-not (Test-Path -LiteralPath $path)) {
                $staleFiles += $name
                continue
            }

            $source  = ($sourceFiles | Where-Object { $_.Name -eq $name })
            $onDisk  = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
            $planned = Get-RuleContent -File $source
            if ($onDisk -ne $planned) { $staleFiles += $name }
            else { $freshCount++ }
        }
    }
}

if (-not $destIsLink -and $destContents.Count -gt 0 -and -not $Force) {
    if ($foreignFiles.Count -gt 0) {
        throw ("'{0}' already contains rules that are not part of this adapter: {1}. " +
               "The installer will not clobber them. Move them aside, or re-run with -Force " +
               "to install over them, leaving the files named above untouched.") -f $destDir, ($foreignFiles -join ', ')
    }

    if ($staleFiles.Count -gt 0) {
        throw ("{0} rule(s) in '{1}' are out of date or missing: {2}. Re-run with -Force to " +
               "refresh them.") -f $staleFiles.Count, $destDir, ($staleFiles -join ', ')
    }

    Write-Ok ("Already installed and up to date ({0} rule(s)). Nothing to do." -f $freshCount)
    Write-Host ""
    Write-Host "Verify: ask the agent in the target project to state the load model and the" -ForegroundColor DarkGray
    Write-Host "three authority levels. If it cannot, the always-on layer is not in context." -ForegroundColor DarkGray
    return
}

# ---------------------------------------------------------------------------------------------
# Materialise the rules
# ---------------------------------------------------------------------------------------------

$encoding = New-Object System.Text.UTF8Encoding($false)   # no BOM: a BOM breaks YAML frontmatter
$written  = 0

if ($Mode -eq 'Copy') {

    if (-not (Test-Path -LiteralPath $destDir)) {
        if ($PSCmdlet.ShouldProcess($destDir, 'Create destination directory')) {
            New-Item -Path $destDir -ItemType Directory -Force | Out-Null
        }
    }

    foreach ($file in $sourceFiles) {
        $outPath = Join-Path $destDir $file.Name
        $content = Get-RuleContent -File $file

        if ($PSCmdlet.ShouldProcess($outPath, 'Write rule')) {
            [System.IO.File]::WriteAllText($outPath, $content, $encoding)
            $written++
        }
    }

    if ($written -gt 0) {
        Write-Ok ("Wrote {0} rule file(s) to {1}" -f $written, $destDir)
    }
}
else {

    $generatedDir = Join-Path $aosRoot 'adapters\cursor\.generated'

    if (-not (Test-Path -LiteralPath $generatedDir)) {
        if ($PSCmdlet.ShouldProcess($generatedDir, 'Create staging directory')) {
            New-Item -Path $generatedDir -ItemType Directory -Force | Out-Null
        }
    }

    # Remove rules that no longer exist in the source, so the staging directory cannot go stale.
    foreach ($stale in @(Get-ChildItem -LiteralPath $generatedDir -Filter '*.mdc' -File -ErrorAction SilentlyContinue)) {
        if ($manifest -notcontains $stale.Name) {
            if ($PSCmdlet.ShouldProcess($stale.FullName, 'Remove obsolete generated rule')) {
                Remove-Item -LiteralPath $stale.FullName -Force
            }
        }
    }

    foreach ($file in $sourceFiles) {
        $outPath = Join-Path $generatedDir $file.Name
        $content = Get-RuleContent -File $file

        if ($PSCmdlet.ShouldProcess($outPath, 'Write rule')) {
            [System.IO.File]::WriteAllText($outPath, $content, $encoding)
            $written++
        }
    }

    if (Test-Path -LiteralPath $destDir) {
        Convert-DirectoryToLink -DirectoryPath $destDir | Out-Null
    }

    if (-not (Test-Path -LiteralPath $destDir)) {
        if ($PSCmdlet.ShouldProcess($destDir, 'Create link to staging directory')) {
            $kind = New-DirectoryLink -LinkPath $destDir -PointTo $generatedDir
            $destLinkKind = $kind
            $destIsLink = $true
        }
    }

    if ($written -gt 0) {
        Write-Ok ("Wrote {0} rule file(s) to {1}" -f $written, $generatedDir)
    }
    if ($destIsLink) {
        Write-Ok ("Linked {0} -> {1} ({2})" -f $destDir, $generatedDir, $destLinkKind)
        Write-Warn "Symlink mode is not live: the @-paths above were rewritten for this project."
        Write-Warn "Re-run this command after any AOS change to refresh the link's contents."
    }
}

# ---------------------------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------------------------

Write-Head 'Installed'

$alwaysOn = @($manifest | Where-Object { $_ -match '^0[0-3]-' })
$skillRules = @($manifest | Where-Object { $_ -match '^10-skill-' })
$workflowRules = @($manifest | Where-Object { $_ -match '^50-workflow-' })

Write-Step ("{0} rule file(s) total" -f $manifest.Count)
Write-Step ("  always-on    : {0}" -f ($alwaysOn -join ', '))
Write-Step ("  skills      : {0}" -f ($skillRules -join ', '))
Write-Step ("  workflows   : {0}" -f ($workflowRules -join ', '))

Write-Head 'Verify'
Write-Host "  1. Restart Cursor, or reopen the project, so the rules are re-read."
Write-Host "  2. Ask the agent: ""state the load model and the three authority levels"". If it"
Write-Host "     cannot, the always-on layer did not load - check the destination path above."
Write-Host "  3. Ask the agent: ""which rules are in your context right now?"" A rule that"
Write-Host "     should be attached but is not, usually has a glob that does not match."
Write-Host "  4. Tune the globs for your project. They are a starting point, not a conclusion:"
Write-Host ("     {0}" -f (Join-Path $aosRoot 'adapters\cursor\README.md'))

if ($foreignFiles.Count -gt 0 -and $Force) {
    Write-Warn ("Installed over {0} pre-existing file(s) in the destination: {1}" -f $foreignFiles.Count, ($foreignFiles -join ', '))
}

Write-Host ""