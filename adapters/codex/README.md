# Adapter — Codex (OpenAI)

How the AOS repository loads into **Codex**, and the minimum mechanism that makes it reliable.

The mechanism, in one sentence: **`AGENTS.md` at the repository root carries the always-on set by path and an explicit routing table that substitutes for the skill trigger Codex does not have.** There is no skill auto-loading, no slash commands, and no permissions file in this adapter — so the load model has to live in the instruction file itself, in full.

Nothing in this folder changes what the AOS documents say (`RULEBOOK/CORE.md` §5.3).

---

## 1. Install

```powershell
# Dry run first — no filesystem changes:
.\adapters\codex\install.ps1 -TargetPath C:\path\to\project -WhatIf

# Then for real:
.\adapters\codex\install.ps1 -TargetPath C:\path\to\project
```

What it does:

| Step | Result |
|---|---|
| `AGENTS.md` (repo root) | Written from `adapters/codex/AGENTS.md`, with `{{AOS_ROOT}}` substituted |
| `AGENTS.md` validation | Warns if the file would exceed a practical length, or if a path it names does not exist |

It is idempotent: a second run rewrites identical content and changes nothing. It refuses to overwrite an existing root `AGENTS.md` unless `-Force` is given — that file is the project's own and may already carry instructions you wrote.

**Manual install** (no script): copy `AGENTS.md` to the repository root, replace `{{AOS_ROOT}}` with the relative path to the AOS repository, and copy `routing.md` and `nested-agents.md` anywhere the team can find them.

---

## 2. Global vs project

### Project mode — `<repo>/AGENTS.md`

Read by Codex for work in that repository. Nested `AGENTS.md` files in subdirectories add scoped instructions on top of it (see `nested-agents.md`).

- **Scope:** that repository only.
- **AOS location:** typically vendored inside the repository — `docs/aos/` is the installer's default. A relative path works from anywhere and survives the repository being moved, zipped, or cloned.
- **Use when:** the AOS rules are a property of *this codebase* — the usual case.

### Global mode — `~/.codex/config.toml`

Codex's user-level configuration. It holds model, approval, and sandbox preferences for every project on the machine.

- **What it does not do:** it does not carry a second, machine-wide instruction file that replaces a project's `AGENTS.md`. `AGENTS.md` is a repository-level artifact; a global instruction file is not part of this adapter and should not be invented as one.
- **Where the AOS rules live:** still in a project `AGENTS.md`. If you want AOS everywhere, run the installer once per repository. That is deliberate: an operating manual that silently applies to every repository is a repository that cannot be reviewed on its own.
- **What to put in `config.toml` instead:** your approval posture and sandbox settings. Those are harness preferences, not AOS content, and this adapter does not write them — Codex's key names change between versions and inventing them here would be guesswork.

### What "loaded" means here

`AGENTS.md` is read as instructions, not concatenated source. There is no `@`-import mechanism, which is why every path in the file is written out as a separate line rather than imported. The agent opens each document itself, which is the behaviour the RULEBOOK's load model already assumes (`CORE.md` §2.2 — "read them because the task needs them").

The cost of that design is that **nothing enforces the load model.** The file states the always-on set and the routing table; whether they are followed depends on the agent reading them. That is the one structural weakness of this adapter and the reason `routing.md` exists as a separate, expandable document.

---

## 3. What breaks, and why

| Symptom | Cause | Fix |
|---|---|---|
| The agent has never heard of AOS | `AGENTS.md` is not at the repository root, or is named `AGENT.md`/`agents.md` | It must be exactly `AGENTS.md` at the root |
| Every path in the file 404s | `{{AOS_ROOT}}` was never substituted | Run `install.ps1`, or set the paths by hand |
| The agent loads all 19 skills | The routing table was not read, or the task shape was misidentified | Point it at `AGENTS.md` §4 explicitly, once |
| The agent loads none of them | The routing table read as optional guidance | It is not optional. A row is a composition, not a suggestion |
| A package behaves differently from the rest of the repo | A nested `AGENTS.md` contradicting the root | See `nested-agents.md` §4 — the root wins, and the conflict is reported |
| Nothing looks different | The session predates the file | Start a fresh session; instructions are read at session start |

---

## 4. Verification — do this, do not assume it

Open a fresh session in the repository and ask:

> **State the three authority levels and the load model.**

It should be able to say, without opening a file: three levels; Level 3 means stop and obtain explicit approval *before* executing; the test is minutes → Level 1, days → Level 2, never → Level 3; and loading is proportional to consequence, with a fixed always-on set and everything else on demand.

Then ask:

> **Which documents do you open for "this endpoint returns 500 intermittently"?**

Expected: `workflows/bug-investigation.md` and `workflows/debugging.md`, `RULEBOOK/PROBLEM-SOLVING.md` if the problem is unfamiliar, and `skills/testing` for a reproduction — and explicitly *not* a full ten-stage development lifecycle. That is `CORE.md` §5.2, third worked composition.

**If it cannot state the levels and the model, the RULEBOOK did not load.** Check, in order: that `AGENTS.md` is at the repository root; that the paths it names resolve to real files; that no nested `AGENTS.md` is contradicting it. A Codex session that has not loaded CORE is operating outside the authority model, which is the one thing this repository exists to prevent.

A third check worth running: **ask it to name a Level 3 decision in its current plan.** If there plainly is one and it does not name it, §4.2 has not been read.

---

## 5. Why this adapter is longer than the Claude Code one

Claude Code has a mechanism that does part of the load model for it: skill `description:` strings are shown to the model as triggers, and `@`-imports pull the always-on set in automatically. Codex has neither. So:

| Mechanism | Claude Code | Codex |
|---|---|---|
| Always-on documents | `@`-imports in `CLAUDE.md` | Written paths in `AGENTS.md` §1 |
| Skill trigger | Frontmatter `description:` presented to the model | The routing table, `AGENTS.md` §4 + `routing.md` |
| Workflow as one keystroke | `.claude/commands/*.md` | None — the workflow is opened by path |
| Permission model | `.claude/settings.json` | `~/.codex/config.toml`, not written by this adapter |
| Monorepo scoping | Nested `CLAUDE.md` (not automatic) | Nested `AGENTS.md` (read per directory) |

The routing table is therefore the load-bearing part of this adapter, and the reason `routing.md` is the file to maintain when the skill set changes. If a skill is added to `skills/`, the table is where it becomes reachable.

---

## 6. Files

| File | Lines | Purpose |
|---|---|---|
| `AGENTS.md` | 107 | The root instruction file: always-on set, authority levels, routing table, skill index, non-negotiables. |
| `routing.md` | 375 | The routing table in full, with the exact skill and reference targets for each of 15 task shapes. |
| `nested-agents.md` | 124 | Monorepo scoping and the contradiction failure mode. |
| `README.md` | 117 | This file. |
| `install.ps1` | 216 | Idempotent installer, `-WhatIf` safe. |