# AOS bundle — the flatten-everything artifact

One file, the whole repository, for a harness that cannot load lazily. **This is a last resort, and the numbers below are why.**

Nothing here changes any AOS document. The bundle concatenates files verbatim, in a defined order, with a separator and a path header between them. It is transport (`RULEBOOK/CORE.md` §5.3).

---

## 1. What this is, and when to use it

The AOS load model is deliberately **not** "read everything" (`RULEBOOK/CORE.md` §2.2). The bundle breaks that model on purpose, because some harnesses offer no alternative:

| Harness situation | Use the bundle? |
|---|---|
| Accepts a system prompt with no file access | **Yes** — the essentials are already inline in `system-prompt.md`; the bundle is only for a harness whose prompt is enormous |
| Accepts an instructions file, can read files, but has no lazy mechanism | **Only with a partial bundle** — see §3. The full bundle will not fit. |
| Has a lazy mechanism (`@`-imports, skills, nested instructions) | **No.** Use the matching adapter: `adapters/claude-code/`, `adapters/codex/`, `adapters/cursor/`. |

**The trade is real.** A bundle guarantees the documents are loaded. It also guarantees they are all loaded, which is the specific failure `CORE.md` §2.2 names: reading all 13 skills for a one-line typo fix is waste, and it crowds out the small set of rules that actually govern the task. A bundled agent is an agent with no routing discipline — it cannot load proportional to consequence because it has no choice.

**So: bundle only when the alternative is an agent with nothing.** An agent holding §1–§8 of `system-prompt.md` and nothing else is better than an agent holding the whole repository badly summarised — but it is worse than an agent that can read files, and much worse than one with a working lazy load.

---

## 2. The size, before you decide

Measured on the repository as it stands:

| Layer | Files | Size | Approx. tokens |
|---|---|---|---|
| `RULEBOOK/` (all 9 documents) | 9 | ~127 KB | ~32,000 |
| `workflows/` (all 7) | 7 | ~210 KB | ~52,000 |
| `skills/` — `SKILL.md` only | 19 | ~368 KB | ~92,000 |
| `skills/` — `references/` | 187 | ~2.55 MB | ~637,000 |
| **Everything** | **222** | **~3.26 MB** | **~813,000** |

At roughly 4 characters per token, **the full bundle is about 813,000 tokens.** No current model carries that in one context. The bundle is not a single-context artifact; it is a retrieval *corpus* you would search, not a prompt you would paste.

`bundle.ps1` prints the real byte and token count on every run. Run it with `-WhatIf` first — it reports the size and writes nothing, so you find out what a layer costs before committing to it.

Two consequences:

- **A full bundle into a prompt will be truncated**, and a truncated RULEBOOK is worse than an unloaded one, because the agent will apply the part that survived and cite the whole. That is non-negotiable 1 (never claim something was verified when it was not) applied to loading itself.
- **A partial bundle is the honest option.** §3 gives the order.

---

## 3. Concatenation order

The order is `RULEBOOK/CORE.md` §5.1's load order, flattened. It is not arbitrary: the highest-precedence documents come first, so that if a harness truncates the tail, what it loses is depth (skill references) rather than authority.

```
1.  RULEBOOK/CORE.md
2.  RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md
3.  RULEBOOK/ENGINEERING-PHILOSOPHY.md
4.  RULEBOOK/CODE-QUALITY.md
5.  RULEBOOK/SECURITY.md
6.  RULEBOOK/COMMUNICATION.md
7.  RULEBOOK/DECISION-MAKING.md
8.  RULEBOOK/PROBLEM-SOLVING.md
9.  RULEBOOK/DELIVERY-STANDARDS.md
10. workflows/new-project.md
11. workflows/feature-development.md
12. workflows/bug-investigation.md
13. workflows/debugging.md
14. workflows/code-review.md
15. workflows/refactoring.md
16. workflows/production-readiness.md
17. skills/<name>/SKILL.md          x19, alphabetical by directory name
18. skills/<name>/references/*.md   x187, grouped by skill, alphabetical within each
```

Why the RULEBOOK order differs from §5.1's numbered list: §5.1 is a *load* order with a conditional in it (SECURITY only "if surface/data/user involved"), and a concatenation has no conditionals. Rules 1–9 are therefore ordered by `RULEBOOK/CORE.md` §7's precedence chain rather than by trigger, with SECURITY early (it is second only to CORE) and the three on-demand documents (CODE-QUALITY, DECISION-MAKING, PROBLEM-SOLVING) placed where their precedence puts them rather than at the end.

Why skills come after workflows: a skill is technique for a specific domain; a workflow is procedure that names the skills it needs. Read out of context, a workflow still tells you what to load next; a skill read out of context tells you nothing about whether it applies.

### The three bundles worth building

| Bundle | Contents | Approx. tokens | When |
|---|---|---|---|
| **Core** | `RULEBOOK/` only — 9 files | ~32,000 | The default when a harness has no file access. This plus `system-prompt.md` §1–§8 covers the operating model completely. |
| **Core + procedures** | RULEBOOK + all 7 workflows — 16 files | ~87,000 | When the harness can also hold procedure, and the tasks are recurring shapes. |
| **Core + skills** | RULEBOOK + workflows + all 19 `SKILL.md` — 35 files | ~180,000 | When domain technique is needed across many domains and no lazy mechanism exists. Needs a large-context model and leaves modest room to work. |
| **Everything** | All 222 files | ~813,000 | Only as a retrieval corpus. Never as a prompt. |

**`SKILL.md` without `references/` is a deliberate choice.** Each `SKILL.md` §14 names the references the skill requires, so an agent holding §17 knows what it is missing and can ask. Holding all 187 references is 690,000 tokens of depth nobody asked for.

---

## 4. The concatenation script

`adapters/generic/bundle.ps1` (next to this file) builds any of the four bundles. PowerShell 5.1, idempotent, `-WhatIf` safe.

```powershell
# Core only — the default, the one that fits:
.\bundle.ps1 -Layer core -OutFile .\aos-core.md

# Core + procedures:
.\bundle.ps1 -Layer workflows -OutFile .\aos-core-workflows.md

# Core + workflows + every SKILL.md:
.\bundle.ps1 -Layer skill-md -OutFile .\aos-core-skills.md

# Everything, as a retrieval corpus (expect ~3.3 MB):
.\bundle.ps1 -Layer everything -OutFile .\aos-everything.md

# Dry run — reports the size and file count, writes nothing:
.\bundle.ps1 -Layer skill-md -OutFile .\aos.md -WhatIf
```

What it does, exactly:

- Concatenates **verbatim**. No summarising, no rewriting, no reformatting, no frontmatter stripping. An adapter changes how documents are loaded, never what they say (`RULEBOOK/CORE.md` §5.3).
- Writes a separator and a path header before each file, so any line in the output can be traced back to its source:

  ```
  ========================================================================
  # SOURCE: RULEBOOK/CORE.md
  # AOS bundle layer 1 of 9 | generated <timestamp> | do not edit this file
  ========================================================================
  ```

- **Skips empty files** and reports them. A 0-byte workflow must not be silently concatenated — its absence should be visible.
- Reports the output's byte count and approximate token count (~4 chars/token) on every run, so you find out before the harness does.
- Is deterministic: the same input produces the same output, so two agents on the same bundle are comparably loaded.
- **Never silently drops a document.** A `RULEBOOK/*.md` or `workflows/*.md` file that is not in the explicit order is still appended (alphabetically, after the ordered set), so a newly written document reaches the bundle rather than going missing.

### If the script is not usable

The order in §3 is the whole contract. A `Get-ChildItem` + `Get-Content -Raw` loop in any language reproduces it, and the headers above are the only convention that matters.

---

## 5. Verification

After producing a bundle, check three things before handing it to an agent:

1. **The first document is `RULEBOOK/CORE.md`, complete.** `head -50` on the output should show the CORE header and §1. If the bundle starts mid-document, the ordering is wrong.
2. **No truncation.** The last file in the order is present in full. A bundle that lost its tail is the failure mode described in §2.
3. **The load model is stated in the bundle.** §5 of the bundle (from `CORE.md` §2.2 and §5.1) tells the agent that it is holding more than it should act on, and that a task should still be routed. Without that caveat, a bundled agent will read all 19 skills for a typo fix and call it diligence.

Then ask the agent: *state the three authority levels and the load model.* If it cannot, the bundle is truncated or the order is wrong.