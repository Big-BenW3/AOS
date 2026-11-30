# Tools

## `verify.ps1`

Read-only structural verification for this repository. Eight check families, non-zero exit on failure, safe to run from any directory and safe to wire into CI.

```powershell
.\tools\verify.ps1                  # verify this repository
.\tools\verify.ps1 -Verbose         # show the evidence behind every PASS
.\tools\verify.ps1 -WhatIf          # report scope, execute nothing, always exit 0
.\tools\verify.ps1 -NoColor         # CI logs, no escape codes
.\tools\verify.ps1 -Path <dir>      # verify a different repository
```

### What it proves — and what it does not

**It proves the repository is coherent.** Paths resolve, anchors exist, templates are complete, every adapter loads the same constitution, and every workflow and skill is reachable from at least one adapter.

**It does not prove any technical claim is true.** Path integrity verifies that a claim *has* a citation, not that the number beside it is right. Three wrong claims once sat in tables captioned with a source name, where the citation was correct and the content was not. Treat `RESULT: PASS` as a necessary condition, never a sufficient one. Checking the claims is `AOS-CONTENT-REVIEW.md`'s job, and it is not automatable.

### The checks

| # | Check | Asserts | Typical failure |
|---|---|---|---|
| 1 | **Inventory** | Every file under `RULEBOOK/`, `skills/`, `workflows/`, `adapters/` is non-empty, except an allowlist of intentional placeholders (default `.gitkeep`). `workflows/*.md` is deliberately *not* allowlisted — those are written content. | A file created but never written. |
| 2 | **SKILL.md template** | All 19 skills have `name:` and `description:` frontmatter, `name:` matches the directory, and all 15 sections present in order. Section 6 is matched as `Native language` because one skill writes `language and framework` where the template says `language/framework`. | A skill hand-edited out of template conformance. |
| 3 | **Reference compliance** | Every `skills/*/references/*.md` ends with a `## Failure modes` heading. `design/inspiration/` is excluded — it is a drop index, not a reference document. | A new reference added without the closing section. |
| 4 | **Path integrity** | Every `RULEBOOK/…`, `skills/…`, `workflows/…`, `adapters/…` citation in every `.md` and `.mdc` resolves. Uses `Matches`, not `Match` — one file may cite the same path many times, and an earlier version of this check read only the first, missing a second occurrence that differed by one character for the whole build. | A file renamed or a path typo'd. |
| 5 | **Section anchors** | Every `RULEBOOK/<doc>.md §N` or `§N.M` cites a heading that exists in that document. Accepts `§6, non-negotiable N` because CORE §6 is a **numbered list**, and rejects `§6.N`, which points at a heading that does not exist. | A document renumbered after something cited it. |
| 6 | **Markdown hygiene** | Balanced code fences, no `****` malformed bold, no double-encoded UTF-8 (`Â§`, `â€"`, `Ã—`, `Ã¢`, `”“`). Inline code spans are excluded from the bold and mojibake scans. | An agent wrote the file with the wrong encoding. |
| 7 | **Adapter integrity** | Four sub-checks: **always-on set equivalence** across all four adapters; Cursor rule frontmatter well-formed with exactly four `alwaysApply: true`; every Cursor skill rule's `description:` present byte-for-byte in its `SKILL.md`; every adapter `.ps1` parses. | **The high-value one.** Someone edits one adapter's always-on set and not the others, so one harness silently loads a different constitution. |
| 8 | **Cross-layer coverage** | Every workflow and every skill is referenced by at least one adapter. An unreferenced skill is unreachable in practice, whatever the folder says. | A skill added without an adapter rule. |

### When a check fails

| Failure | Most likely cause | Fix |
|---|---|---|
| Path integrity, 1–2 citations | A renamed or moved document | Update the citation, not the file — the moved file is usually right |
| Path integrity, dozens | A bulk rename | `git log` the rename and sweep the citations in one commit |
| Section anchors, `§N` invalid | The cited document was renumbered or the `§N.N` spelling crept back in | Renumber, or use `§N, item N` where the section is a list |
| SKILL.md template, section missing | A section renumbered by hand | Restore the template order; the numbering is load-bearing for cross-references |
| Reference compliance | A reference written without the closing section | Append `## Failure modes` and list the concrete ways this topic goes wrong |
| Markdown hygiene, mojibake | Written by a tool that used the wrong code page | Repair the character map (`Â±`→`±`, `Ã—`→`×`, `—`→`—`, `§`→`§`), then re-run; do not retype the paragraph |
| Adapter integrity, always-on set | One adapter edited without the others | Reconcile to the six in `RULEBOOK/CORE.md` §2.1 |
| Adapter integrity, Cursor count | A fifth rule made `alwaysApply: true` | Only the four `0*.mdc` files belong there |
| Cross-layer coverage | A skill or workflow with no adapter rule | Add the rule — it is unreachable otherwise |

### Wiring it into CI

```yaml
name: verify
on: [push, pull_request]
jobs:
  verify:
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4
      - name: Verify AOS structure
        shell: pwsh
        run: .\tools\verify.ps1 -NoColor
```

The script exits 1 on any issue, so the job fails and the build stops.

### Proving it works

A verifier that always reports PASS is worse than no verifier, so the negative case was executed rather than assumed. A throwaway fixture was built with deliberate defects: a `SKILL.md` with the wrong frontmatter name and fourteen missing sections, two references with no failure-modes heading, a citation to a non-existent file, an anchor to a section that does not exist, and an unclosed code fence.

**Result: 6 of 8 checks failed and 30 defects were reported with file and line, exit code 1.** Nothing was silently passed.

That test found two real bugs in the script itself, both now fixed:

1. **`-Path` was silently ignored.** It read `$PSBoundParameters` from inside a function with no declared parameters, where that variable is always empty — so the script verified its own repository regardless. In CI this is the worst possible failure mode: a green run against the wrong tree.
2. **A missing adapter file aborted the script mid-run** instead of being reported. `Get-FileLines` threw rather than returning an empty array.

If you change the script, re-run a negative fixture before trusting a green result. The two behaviours worth confirming are exactly the two above: that `-Path` changes what is verified, and that a broken tree produces findings rather than an exception.