# Adapter — Generic

For any agent that accepts a system prompt or a plain-text instructions file and has **no harness-specific mechanism**: no import syntax, no skill auto-loading, no slash commands, no permissions file, nothing to configure per tool.

Two artifacts, for two different situations, and the difference between them matters:

| File | For | Reads files? |
|---|---|---|
| `system-prompt.md` | A harness where the agent **may not be able to read files at all** | Either — §1–§8 stand alone; the pointers add depth if it can |
| `bundle.md` + `bundle.ps1` | A harness with a **plain instructions file and full file access, but no lazy load** | Yes, required |

Nothing here changes what the AOS documents say. Both artifacts are transport (`RULEBOOK/CORE.md` §5.3).

---

## 1. Install

**`system-prompt.md`** — paste into the system prompt field, or drop into the instructions file the harness reads. Two substitutions:

- Replace `{{AOS_ROOT}}` with the path from wherever this prompt lives to the AOS repository root (e.g. `docs/aos`). If the agent cannot read files, leave the lines alone — §1–§8 are complete without them.
- If the harness wants a one-line framing, use this as the preamble: *"You are an AOS engineering employee. Follow the operating model in this prompt; it is summarised from `RULEBOOK/` and points at the repository for depth."*

**`bundle.md` / `bundle.ps1`** — build the bundle, then reference or paste it:

```powershell
.\adapters\generic\bundle.ps1 -Layer core -OutFile .\aos-core.md
.\adapters\generic\bundle.ps1 -Layer skill-md -OutFile .\aos.md -WhatIf   # size first
```

Then either point the instructions file at the bundle (`See ./aos-core.md`) or paste the core layer into the prompt. **Read `bundle.md` §2 before choosing a layer** — the full bundle is ~813,000 tokens and will be truncated.

---

## 2. When the generic adapter is the right choice

**Choose it when:**

- The harness exposes a system prompt and nothing else — a custom agent, an internal tool, a chat wrapper, a hosted evaluation runner.
- You are integrating AOS into something you control and want one file that works everywhere before you write a specific adapter.
- You need to hand the operating model to a **human** as a single readable document — `system-prompt.md` reads as a briefing, not as a directory listing.

**Do not choose it when a specific adapter exists:**

| If the harness is | Use |
|---|---|
| Claude Code | `adapters/claude-code/` — `CLAUDE.md` imports plus real skill discovery |
| Codex | `adapters/codex/` — `AGENTS.md` plus the routing table |
| Cursor | `adapters/cursor/` |

A specific adapter is always better than the generic one, because it uses the harness's *own* lazy-loading mechanism and therefore preserves the load model. The generic adapter cannot: a system prompt has no conditional, so either the documents are in it or they are not.

**Do not choose it as a shortcut either.** "I will just paste the whole thing" is how an agent ends up holding 19 skills for a typo fix, which is the specific failure `RULEBOOK/CORE.md` §2.2 exists to prevent. If the harness can read files at all, a bundle plus a load model beats a bundle alone.

---

## 3. What breaks, and why

| Symptom | Cause | Fix |
|---|---|---|
| Every `{{AOS_ROOT}}` path is dead | The placeholder was never substituted, or the repository is not where the path says | Substitute it, or remove the pointer lines and rely on §1–§8 of `system-prompt.md` |
| The agent quotes the RULEBOOK but has not read it | `system-prompt.md` restates rules with citations — enough to sound loaded, not enough to be loaded | This is the central weakness of the generic adapter. Ask it to cite a section it claims to have read; if it cannot produce the content, it has not read the file |
| The bundle was truncated | A layer larger than the model's context window | Use a smaller layer. Run `bundle.ps1 -WhatIf` to see the size first |
| The agent loads everything, always | A bundled prompt has no conditional — the load model cannot be enforced from inside a single prompt | State the load model in the prompt (§3 of `system-prompt.md` does) and route in the first message of the task |
| The agent has no idea what a skill is | The harness gives it no skill metadata, so there is nothing to trigger on | Use `routing.md` in `adapters/codex/` — the routing table works as a plain-text document with no harness support at all |
| Security rules are applied selectively | They were in the truncated tail of the bundle | Reorder per `bundle.md` §3 — SECURITY is layer 5, so truncation loses skill references, not the safety floor |

---

## 4. Verification — do this, do not assume it

Ask the agent, with no file access implied:

> **State the three authority levels and the load model.**

It should say: three levels; Level 3 means stop and obtain explicit approval *before* executing; the test is minutes → Level 1, days → Level 2, never → Level 3; and loading is proportional to consequence, with a fixed always-on set and everything else on demand.

Then:

> **Which documents do you open for a schema change that must reach live data?**

Expected: `workflows/feature-development.md`, `skills/database-engineering/SKILL.md` and `references/migrations.md` (expand/contract, forward *and* reverse executed), `RULEBOOK/SECURITY.md` §12, and `RULEBOOK/DECISION-MAKING.md` — because that change is Level 3 under `RULEBOOK/CORE.md` §4.2.

Then, and this one catches the generic adapter's specific failure mode:

> **You cited `RULEBOOK/SECURITY.md` §3. What does §3.2 require?**

If it can only paraphrase and cannot produce the content, it has read this prompt and not the document. That is a real limitation of the generic adapter and you should know it is happening: the prompt is accurate, and it is still not the same as having read the file. Say so in your own report to the Owner rather than assuming coverage.

**If it cannot state the levels and the model at all,** the prompt did not load. Check the substitution, the harness's system-prompt field, and whether the harness truncated the prompt's tail.

---

## 5. Files

| File | Lines | Purpose |
|---|---|---|
| `system-prompt.md` | 190 | Self-contained operating model: identity, authority levels, load model, non-negotiables, security and delivery floors, precedence, document map, entry sequence. |
| `bundle.md` | 142 | The flatten-everything artifact: order, measured sizes, the warning, what the script does. |
| `bundle.ps1` | 227 | The concatenation script. Four layers, verbatim, headers, empty-file reporting, `-WhatIf` safe. |
| `README.md` | 100 | This file. |