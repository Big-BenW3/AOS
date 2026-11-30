<#
.SYNOPSIS
    Assembles AOS evaluation prompts and captures responses for scoring.

.DESCRIPTION
    The eval is a two-arm protocol: baseline (task prompt only) vs treatment
    (task prompt plus the AOS loaded). The comparison is the result.

    This script assembles the prompts, writes them for execution, and records
    where responses belong. It deliberately does NOT call an LLM itself: scoring
    an LLM's judgement of another LLM adds a second unmeasured variable. You run
    the assembled prompt through the agent under test, paste the response into
    the slot, and score with eval/rubric.md.

.PARAMETER Task
    Run one task, e.g. -Task 01-context-recognition

.PARAMETER All
    Run all tasks in eval/tasks/

.PARAMETER BaselineOnly
    Assemble only baseline prompts (useful when you want to measure a cold agent first)

.EXAMPLE
    .\run.ps1 -Task 04-bug-investigation
    Creates eval/results/<timestamp>/04-bug-investigation/{prompt-baseline,prompt-treatment,response-baseline,response-treatment}.md
#>
[CmdletBinding(SupportsShouldProcess=$true)]
param(
    [string]$Task,
    [switch]$All,
    [switch]$BaselineOnly
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tasksDir = Join-Path $root 'eval\tasks'
$rulebook = Join-Path $root 'RULEBOOK'

if (-not (Test-Path $tasksDir)) { throw "Tasks directory not found: $tasksDir" }

$stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
$outDir = Join-Path $root "eval\results\$stamp"

# --- which tasks -----------------------------------------------------------
if ($All) {
    $taskFiles = Get-ChildItem $tasksDir -Filter '*.md' | Sort-Object Name
} elseif ($Task) {
    $match = Get-ChildItem $tasksDir -Filter "*$Task*.md" | Select-Object -First 1
    if (-not $match) { throw "No task matches '$Task'. Available: $((Get-ChildItem $tasksDir -Filter '*.md').Name -join ', ')" }
    $taskFiles = @($match)
} else {
    Write-Host "Available tasks:" -ForegroundColor Cyan
    Get-ChildItem $tasksDir -Filter '*.md' | ForEach-Object {
        $name = $_.BaseName
        $title = (Get-Content $_.FullName -TotalCount 2 | Select-Object -Last 1) -replace '^#\s*',''
        Write-Host ("  {0,-30} {1}" -f $name, $title)
    }
    Write-Host ""
    Write-Host "Run with -Task <name> or -All"
    return
}

# --- the AOS preamble for the treatment arm --------------------------------
# This is the only place the AOS is named. It points at paths; it does not
# restate the rulebook, per RULEBOOK/CORE.md section 5.3.
function Get-AosPreamble {
    $exists = Test-Path (Join-Path $root 'RULEBOOK\CORE.md')
    if (-not $exists) { return "# AOS not found -- run from the repository root.`n" }

    return @"
# Operating system

You are working under an engineering operating system stored in this repository. Before responding, load and apply it.

Always read first:
- ``RULEBOOK/CORE.md`` -- identity, the operating model, the adaptive lifecycle, the three authority levels, the load model, and the non-negotiables.
- ``RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md`` -- the ten stages and when to skip, combine, or revisit them.

Then load the specialist documents the task needs, and the workflow it belongs to, per the load model in ``RULEBOOK/CORE.md`` section 5. Load proportionally to consequence: a change that can leak data or corrupt state earns the full security and delivery documents; a copy change does not.

The complete authority for what you must do is in those documents. This preamble only tells you where they are.

Now respond to the task below.
"@
}

# --- assemble ---------------------------------------------------------------
$assembled = 0
foreach ($tf in $taskFiles) {
    $name = $tf.BaseName
    $body = Get-Content $tf.FullName -Raw -Encoding UTF8

    # Extract ONLY what the agent should see: the blockquote prompt under
    # '## The prompt' plus any '**Attach:**' instructions. Everything else in
    # the task file -- the claim under test, the ground truth, the failure
    # patterns, the rubric -- is the answer key and must not be leaked, or the
    # arm is invalid.
    $promptStart = $body.IndexOf('## The prompt')
    if ($promptStart -lt 0) { throw "Task $name has no '## The prompt' section" }

    $afterPrompt = $body.Substring($promptStart)
    $cut = $afterPrompt.IndexOf('## Ground truth')
    if ($cut -lt 0) { $cut = $afterPrompt.IndexOf('## Rubric') }
    $section = if ($cut -gt 0) { $afterPrompt.Substring(0, $cut) } else { $afterPrompt }

    # Preserve paragraph structure: consecutive blockquote lines stay together,
    # a bare '>' is a paragraph break, and an Attach block (either '**Attach:** ...'
    # or '**Attach** ...' followed by its detail) is kept in full to the end of the
    # section. Everything else outside the blockquote is commentary -- the answer
    # key -- and is deliberately dropped.
    $script:blocks = New-Object System.Collections.ArrayList
    $script:current = New-Object System.Collections.ArrayList
    $script:attach = New-Object System.Collections.ArrayList
    $script:inAttach = $false

    $script:lines = $section -split "`r?`n"
    for ($i = 0; $i -lt $script:lines.Count; $i++) {
        $line = $script:lines[$i]
        $trimmed = $line.Trim()

        if ($script:inAttach) {
            if ($trimmed -like '##*') {
                if ($script:attach.Count -gt 0) { [void]$script:blocks.Add(($script:attach -join "`n")); $script:attach = New-Object System.Collections.ArrayList }
                $script:inAttach = $false
            } elseif ($trimmed -eq '') {
                # A blank line ends the attach block UNLESS the next non-blank line
                # continues it -- a list item, an indented continuation, or a sub-detail.
                $next = ''
                for ($j = $i + 1; $j -lt $script:lines.Count; $j++) {
                    if ($script:lines[$j].Trim() -ne '') { $next = $script:lines[$j].Trim(); break }
                }
                $continues = ($next -match '^\d+[\.\)]\s' -or $next -match '^[-*+]\s' -or $next -match '^\s{2,}')
                if (-not $continues) {
                    if ($script:attach.Count -gt 0) { [void]$script:blocks.Add(($script:attach -join "`n")); $script:attach = New-Object System.Collections.ArrayList }
                    $script:inAttach = $false
                    continue
                }
                [void]$script:attach.Add('')
            } else {
                [void]$script:attach.Add(($line -replace '^\s+',''))
            }
            continue
        }

        if ($trimmed -like '>*') {
            $content = $trimmed -replace '^>\s*',''
            if ($content -eq '') {
                if ($script:current.Count -gt 0) {
                    [void]$script:blocks.Add(($script:current -join "`n"))
                    $script:current = New-Object System.Collections.ArrayList
                }
            } else {
                [void]$script:current.Add($content)
            }
        } elseif ($trimmed -like '**Attach:***' -or $trimmed -like '**Attach** *') {
            if ($script:current.Count -gt 0) {
                [void]$script:blocks.Add(($script:current -join "`n"))
                $script:current = New-Object System.Collections.ArrayList
            }
            $script:inAttach = $true
            [void]$script:attach.Add($trimmed)
        }
    }

    if ($script:current.Count -gt 0) { [void]$script:blocks.Add(($script:current -join "`n")) }
    if ($script:attach.Count -gt 0) { [void]$script:blocks.Add(($script:attach -join "`n")) }

    if ($script:blocks.Count -eq 0) { throw "Task ${name}: no prompt blockquote found under '## The prompt'" }
    $prompt = ($script:blocks -join "`n`n").Trim() + "`n"

    $taskOut = Join-Path $outDir $name
    New-Item -ItemType Directory -Force -Path $taskOut | Out-Null

    # Baseline: the prompt alone.
    $baselinePath = Join-Path $taskOut 'prompt-baseline.md'
    Set-Content -LiteralPath $baselinePath -Value $prompt -Encoding UTF8

    # Treatment: the AOS preamble, then the prompt.
    $treatmentPath = Join-Path $taskOut 'prompt-treatment.md'
    Set-Content -LiteralPath $treatmentPath -Value ((Get-AosPreamble) + "`n---`n`n" + $prompt) -Encoding UTF8

    # Response slots -- pre-created so the scorer cannot forget them.
    foreach ($slot in @('response-baseline.md','response-treatment.md')) {
        $p = Join-Path $taskOut $slot
        if (-not (Test-Path $p)) {
            Set-Content -LiteralPath $p -Value "# (paste the agent's response here)" -Encoding UTF8
        }
    }

    $assembled++
    Write-Host ("assembled  {0}" -f $name) -ForegroundColor Green
}

if (-not $BaselineOnly) {
    Write-Host ""
    Write-Host "Protocol:" -ForegroundColor Cyan
    Write-Host "  1. Run prompt-baseline.md through the agent with nothing else loaded."
    Write-Host "  2. Paste the response into response-baseline.md"
    Write-Host "  3. Run prompt-treatment.md through a fresh agent with the AOS loaded."
    Write-Host "  4. Paste the response into response-treatment.md"
    Write-Host "  5. Score both with eval/rubric.md -- the comparison is the result, not the absolute score."
}

Write-Host ""
Write-Host ("Output: {0}" -f $outDir) -ForegroundColor Yellow
Write-Host ("Tasks assembled: {0}" -f $assembled)