# Nested `AGENTS.md` — monorepo scoping

How to give a monorepo's packages their own scoped instructions while inheriting the AOS root file, and the failure mode to avoid.

---

## 1. The model

A single `AGENTS.md` at the repository root governs every directory under it. A second `AGENTS.md` inside a package directory adds instructions scoped to that package. Codex reads the root file, and additionally reads any `AGENTS.md` in the directories on the path to the files being worked on — the effect is that a package's file carries both the root's instructions and its own.

The consequence for AOS: **the root file carries the load model, the authority levels, and the always-on set. A nested file never needs to repeat them, and must not contradict them.** A nested file's job is to narrow the routing: to say which of the 19 skills this package actually uses, so the agent does not have to infer it from the directory name.

This is an adapter concern, not an AOS concern. `RULEBOOK/CORE.md` §5.3 — adapters change *how* documents are loaded, never *what* they say.

---

## 2. What a nested file should contain

Short. Three to ten lines. It answers one question: **in this package, which skills and workflows apply?**

```markdown
# Package: packages/api

AOS routing for this package only. The root AGENTS.md governs identity,
authority, the load model, and the always-on set — it is not repeated here.

## Skills that apply here

- `{{AOS_ROOT}}/skills/backend/SKILL.md` — HTTP handlers, auth, validation
- `{{AOS_ROOT}}/skills/database-engineering/SKILL.md` — schema, migrations
- `{{AOS_ROOT}}/skills/testing/SKILL.md` — the API's test suite
- `{{AOS_ROOT}}/RULEBOOK/CODE-QUALITY.md` — always, this is implementation work

## Routes that do not apply here

Do not load frontend, design, animations, mobile-development, or 3d-development
for changes under this directory. They are not wrong; they are not this package.

## Package conventions worth loading on entry

Read `docs/api-conventions.md` before changing a handler.
```

The "routes that do not apply" section is the highest-value line in a monorepo. Nineteen skills with no scoping means every task in a package risks loading eighteen irrelevant ones.

### What a nested file must not contain

- A restatement of the authority levels. The root file owns them; two copies drift.
- A different load model. "Load everything in this package" contradicts `CORE.md` §2.2 and is exactly the failure mode the RULEBOOK exists to prevent.
- A weaker security posture. `RULEBOOK/CORE.md` §7 — SECURITY is second only to CORE. A package file may *add* a security expectation; it may not subtract one.
- A copy of the skill text. Point at the path.

---

## 3. Worked layout

```
repo/
  AGENTS.md                        <- AOS root adapter (install.ps1 writes this)
  docs/aos/                        <- the AOS repository, vendored
  packages/
    api/
      AGENTS.md                    <- backend + database + testing
      src/
    web/
      AGENTS.md                    <- frontend + design (+ animations if it has motion)
      src/
    mobile/
      AGENTS.md                    <- mobile-development + testing
      src/
    contracts/
      AGENTS.md                    <- blockchain + solidity-engineering + SECURITY
      src/
    infra/
      AGENTS.md                    <- devops-infrastructure + production-readiness
  services/
    worker/
      AGENTS.md                    <- backend (background jobs) + testing
```

`{{AOS_ROOT}}` resolves to `docs/aos` from any of these, because the path is relative to the repository root — the same token the root file uses.

---

## 4. The failure mode: a nested file that contradicts the root

A nested `AGENTS.md` is loaded alongside the root, not instead of it. So a contradiction does not shadow the root's rule; it sits next to it, and the agent is left choosing between two instructions that both appear to be project policy.

The realistic version of this is not malice, it is drift:

1. The root says Level 3 requires explicit approval.
2. A package file, written under release pressure by someone who wanted fewer prompts, says "proceed without asking on routine changes in this package."
3. The agent reads both. "Routine" is undefined. A schema migration is routine to the person who wrote the file and Level 3 to `CORE.md` §4.2.
4. Either the agent follows the local file — a Level 3 decision has been made silently, which is `CORE.md` §6.4 — or it follows the root and the local file is noise nobody trusts.

**The rule:** a nested file may narrow *which documents to load*. It may never narrow *what authority a decision carries*, and it may never relax a non-negotiable. `RULEBOOK/CORE.md` §7: when two documents disagree, apply the highest-precedence rule, note the conflict in the handoff under "Open issues", and tell the Owner. Do not resolve it silently and do not stall.

### Detection

A cheap check, worth running in CI or on a schedule:

```powershell
# Every nested AGENTS.md must not redefine the authority model.
Get-ChildItem -Recurse -Filter AGENTS.md |
  Where-Object { $_.FullName -ne (Join-Path $PWD 'AGENTS.md') } |
  ForEach-Object {
    $text = Get-Content $_.FullName -Raw
    foreach ($term in @('Level 3', 'authority', 'without asking', 'permission')) {
      if ($text -match $term) {
        "REVIEW: $($_.FullName) mentions '$term' — confirm it does not redefine the load model or the authority levels"
      }
    }
  }
```

Not a lint rule. A prompt to read the file.

---

## 5. What to do when the root file is not enough

If a package needs genuinely different behaviour — a different build command, a different verification bar — that is a **project** instruction and belongs in the project's own file, not an AOS adapter artifact. The AOS root adapter is transport for AOS content; project conventions are the project's own content and can live in a nested `AGENTS.md` alongside it.

The separation to hold: **AOS content is pointed at, never restated. Project content is stated.** A nested file that mixes both is the one that drifts.