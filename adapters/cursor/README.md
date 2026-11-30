# AOS — Cursor adapter

This is the layer that makes ~230 AOS documents loadable by Cursor. It turns the AOS repository
into a set of Cursor project rules without changing what any document says — `RULEBOOK/CORE.md`
§5.3: adapters change *how* documents are loaded, never *what* they say.

---

## What Cursor rules are

Cursor reads its project context from `.cursor/rules/*.mdc` — Markdown files with a small YAML
frontmatter block (`description`, `globs`, `alwaysApply`) followed by a Markdown body. Each rule
is injected into context either on every request (`alwaysApply: true`) or when a file matching its
`globs` is open or referenced in the conversation. A rule can also `@`-reference another file, in
which case the referenced file's contents are concatenated in — which is precisely the mechanism
needed to load a 315-line RULEBOOK document without copying a word of it into a rule.

**`alwaysApply: true` is the most expensive feature in this adapter, and this repository spends it
carefully.** There are exactly four always-on rules, and they are pointer-shaped: they name
documents, they never restate them. Everything else attaches on demand, which is what Cursor's
`globs` are for and what the rest of this file covers.

---

## What is in here

```
adapters/cursor/
  README.md                        this file
  install.ps1                      the installer
  .gitignore                       ignores .generated/, the symlink-mode staging directory
  rules/
    00-core-rulebook.mdc             always on — CORE, LIFECYCLE, ENGINEERING-PHILOSOPHY
    01-load-model.mdc                always on — the load model and the routing table
    02-authority-and-non-negotiables.mdc   always on — the three levels and the eight rules
    03-always-engineering-discipline.mdc   always on — SECURITY, COMMUNICATION, DELIVERY-STANDARDS
    10-skill-<domain>.mdc            19 files — one per skill, attached by file glob
    50-workflow-<name>.mdc           7 files — one per workflow, attached by task shape
```

30 rule files: 4 always-on, 19 skills, 7 workflows.

---

## Installation

```powershell
# from the AOS repository root
.\adapters\cursor\install.ps1 -Target C:\path\to\your\project

# preview without writing anything
.\adapters\cursor\install.ps1 -Target C:\path\to\your\project -WhatIf

# instead of copying, link the rules in
.\adapters\cursor\install.ps1 -Target C:\path\to\your\project -Mode Symlink -Force
```

`-Target` is created if it does not exist. The installer is idempotent: running it twice with no
change in between does nothing. It refuses to clobber a `.cursor/rules/` directory containing
rules it did not write unless you pass `-Force`, and it never deletes a file that is not one of
its own.

The installer rewrites the `{{AOS_ROOT}}` placeholder in every `.mdc` into the real path from the
target project back to the AOS repository. That is where the `@`-references point, and it is the
only thing the installer changes.

---

## Copy or symlink — the honest trade-off

| | `Copy` (default) | `Symlink` |
|---|---|---|
| Single source of truth | No — the installed copy drifts | Yes — `rules/` is the only copy |
| Works when AOS is outside the project | Yes | Yes, but the link breaks if either directory moves |
| Works when AOS is not on disk at all | No (`@`-references need the files) | No |
| Picks up an AOS change | Re-run the installer, or re-copy | Re-run the installer |
| Adds a symlink or junction to the project | No | Yes |
| Leaves a `.generated/` staging directory in the repo | No | Yes |
| If the AOS repo moves | Installed copies keep working until you replace them | The link dangles and rules silently stop loading |

**The part that surprises people:** symlink mode is *not* live, even though the folder is a link.
A rule's `@`-reference is resolved against the project, not against the rule file that contains
it, so the path has to be rewritten for the project that consumes it. That rewriting happens in
`adapters/cursor/.generated/`, and `.cursor/rules` is linked to that. The symlink still buys you
something real — one command picks up every AOS change at once, and you can re-point the link at
another directory without touching Cursor — but an edit to `rules/*.mdc` does not appear in Cursor
until the installer runs again.

**The failure mode of symlink mode is silent.** A dangling `.cursor/rules` link means Cursor
finds no rules, and the agent gives no sign that anything is missing. Check the link with
`Get-Item .cursor\rules -Force | Select-Object LinkType, Target` after moving either directory.

**The failure mode of copy mode is drift.** You edit `rules/10-skill-frontend.mdc`, Cursor does
not notice, and you are debugging a rule that no longer exists in the form you think it does.
When you change an AOS rule, re-run the installer. This is why the installer is idempotent rather
than merely repeatable.

If neither is acceptable — because you want a plain directory symlink to `rules/` with no
generation step — that works only while the AOS repository sits at a fixed path relative to the
project. Edit the 30 files once to hardcode that path, remove `{{AOS_ROOT}}`, and link
`.cursor/rules` straight at `adapters/cursor/rules`. The installer will then refuse to touch the
destination (it is not one of its own), which is the correct behaviour for a hand-maintained
install.

---

## Project rules vs user rules

- **Project rules** live in `<project>/.cursor/rules/`. They are in context for this project only,
  and this is where the AOS rules belong — they are project decisions, not personal ones.
- **User rules** live in `~/.cursor/rules/`. They apply across every project you open in Cursor.

Do not put the AOS rules in `~/.cursor/rules/` unless you genuinely want the same operating model
on every project you touch, including ones with different conventions. The adapter is designed to
be installed per project, because the rules are written to defer to an existing codebase
(`RULEBOOK/CORE.md` §3.2) rather than to impose one from outside.

A legacy path, `.cursorrules` at the project root, is **deprecated** by Cursor. This adapter does
not use it and never will. If you find a `.cursorrules` in a project, it is a leftover: read it,
move what it still needs into `.cursor/rules/`, and delete it.

---

## Tuning the globs — the most common failure

Globs are a **starting point, and they are the thing you will change first.** Cursor globs match
file paths against the project root; they cannot see inside a file. That has one consequence worth
internalising: *a rule that should attach on content ("this CSS file has a keyframe animation in
it") can only be approximated by a pattern that matches the file kind.*

The failure modes, in order of how often they happen:

1. **The rule never attaches.** The directory has a name the glob does not anticipate. A Next.js
   project with `src/app/**/page.tsx` matches `**/app/**/page.tsx`; one with `src/(marketing)/`
   and `src/(app)/` route groups does not match `**/app/**/page.tsx`. Add your own directory
   names to the `globs:` line.
2. **The rule attaches on everything.** `**/*.tsx` on `mobile-development` is deliberate — a React
   Native screen and a Next.js page are both `.tsx`, and Cursor cannot tell them apart. If your
   project is web-only, drop `**/*.tsx` and `**/*.jsx` from that rule's `globs:` line. The same
   reasoning applies to `**/*.css` on `animations` and `design`.
3. **Too many rules attach on one file.** Open a `.tsx` file in a React project and you will get
   `frontend`, `typescript-engineering`, `animations`, `design`, `mobile-development`, and possibly
   `3d-development`. That is usually correct — they are complementary, and Cursor is designed for
   it — but it is context, and context has a cost. Narrow the rule you trust least.

### How to check whether a rule is actually attaching

There are two checks, and the first is the reliable one:

1. **Ask the model.** In a Cursor chat, ask: *"which rules are in your context right now?"* The
   model can list the rules it has been given. If a rule you expect is absent, its `globs` do not
   match the file you have open.
2. **Look at the rules indicator.** Cursor shows the active rules alongside the message you are
   composing. A rule that is not listed there is not in context, whatever its file says.

A rule that is not in context is not "mostly loaded" — it is absent. There is no partial
attachment, which is why `description:` text matters as much as `globs:` for the workflow rules
that carry no globs at all.

### The globs as shipped

| Rule | `globs:` as shipped | Deliberate over/under-reach |
|---|---|---|
| `10-skill-typescript-engineering` | `**/*.ts`, `**/*.tsx`, `**/*.mts`, `**/*.cts`, `**/tsconfig.json`, `**/tsconfig.*.json` | — |
| `10-skill-javascript-engineering` | `**/*.js`, `**/*.mjs`, `**/*.cjs`, `**/*.jsx`, `**/package.json` | `**/*.jsx` overlaps `frontend`, correctly |
| `10-skill-python-engineering` | `**/*.py`, `**/*.pyi`, `**/pyproject.toml`, `**/requirements*.txt`, `**/setup.py`, `**/setup.cfg` | — |
| `10-skill-rust-engineering` | `**/*.rs`, `**/Cargo.toml` | — |
| `10-skill-dart-engineering` | `**/*.dart`, `**/pubspec.yaml`, `**/pubspec.lock` | — |
| `10-skill-solidity-engineering` | `**/*.sol`, `**/foundry.toml`, `**/hardhat.config.*` | — |
| `10-skill-frontend` | `**/*.tsx`, `**/*.jsx`, `**/next.config.*`, `**/app/**/page.tsx`, `**/app/**/layout.tsx`, `**/app/**/loading.tsx`, `**/app/**/error.tsx` | Route-group projects (`app/(marketing)/`) match only the `*.tsx` part |
| `10-skill-mobile-development` | `app.json`, `**/app.json`, `**/*.dart`, `**/*.tsx`, `**/*.jsx`, `**/react-native.config.*`, `**/eas.json` | `**/*.tsx` / `**/*.dart` match web React too — drop them if web-only |
| `10-skill-3d-development` | `**/3d*/**`, `**/r3f/**`, `**/scene*/**`, `**/three*.*`, `**/use-three*.*`, `**/*.glb`, `**/*.gltf`, `**/*.frag`, `**/*.vert`, `**/*.glsl`, `**/*.shader.*` | Needs the project's own scene directory added; no filename can identify a scene |
| `10-skill-animations` | `**/*.css`, `**/*.scss`, `**/*.less`, `**/*.lottie`, `**/*.riv`, `**/animations/**`, `**/motion/**`, `**/*.anim.*`, `**/*.motion.*` | `**/*.css` is the widest glob in the adapter; see above |
| `10-skill-blockchain` | `**/programs/**`, `**/idls/**`, `**/Anchor.toml`, `**/*.sol`, `**/*.sol.ts` | Overlaps `solidity-engineering` and `rust-engineering`, correctly |
| `10-skill-backend` | `**/api/**`, `**/routes/**`, `**/server/**`, `**/*.controller.ts`, `**/route.ts`, `**/app/**/route.ts`, `**/pages/api/**`, `**/main.py`, `**/app.py` | — |
| `10-skill-database-engineering` | `**/*.sql`, `**/migrations/**`, `**/schema.prisma`, `**/prisma/**`, `**/drizzle/**`, `**/drizzle.config.*`, `**/*.model.ts`, `**/models/**`, `**/db/**` | `**/models/**` and `**/db/**` are the loosest here |
| `10-skill-system-design` | `**/docs/architecture/**`, `**/docs/adr/**`, `**/adr/**`, `**/adrs/**`, `**/*.puml`, `**/*.plantuml`, `**/architecture.md`, `**/system-design*` | Only matches written design output, not the decision in someone's head |
| `10-skill-devops-infrastructure` | `**/Dockerfile`, `**/Dockerfile.*`, `**/docker-compose*`, `**/.github/workflows/**`, `**/.gitlab-ci.yml`, `**/*.tf`, `**/*.tfvars`, `**/k8s/**`, `**/helm/**`, `**/chart/**`, `**/Makefile` | — |
| `10-skill-design` | `**/*.css`, `**/*.scss`, `**/*.less`, `**/tailwind.config.*`, `**/design-tokens/**`, `**/tokens/**`, `**/theme*`, `**/*.stories.tsx` | — |
| `10-skill-testing` | `**/*.test.ts`, `**/*.test.tsx`, `**/*.spec.ts`, `**/*.spec.tsx`, `**/*.test.js`, `**/*.spec.js`, `**/tests/**`, `**/test/**`, `**/e2e/**`, `**/__tests__/**`, `**/playwright.config.*`, `**/vitest.config.*`, `**/jest.config.*` | — |
| `10-skill-git` | *(none — instruction-matched)* | Git questions are about history, not open files |
| `10-skill-product-engineering` | `**/PRD*`, `**/docs/product/**`, `**/docs/prd/**` | Primarily instruction-matched; the globs are a bonus |
| `50-workflow-*` (all 7) | *(none — instruction-matched)* | Workflows are task-shaped, not file-shaped |

**A glob that matches everything is worse than no glob.** A rule attached to every file costs
context on every request and earns it on almost none. If you cannot name the situation in which a
glob should *not* attach, the glob is too wide.

### The verification step

**Ask the agent to state the three authority levels and the load model.** If it cannot, the
always-on layer did not load — check that `.cursor/rules/` is where you think it is, that the
files are being read, and that the `@`-references resolve. The four `0*-*.mdc` rules are the whole
always-on layer; nothing else is in context unconditionally.

---

## Troubleshooting

| Symptom | Likely cause | What to do |
|---|---|---|
| A rule never attaches | Its `globs` do not match any open or referenced file | Add your project's directory names to that rule's `globs:` line |
| Every rule attaches to every file | `alwaysApply: true`, or a glob that matches the project root | Only the four `0*-*.mdc` files should be `alwaysApply: true`; check you have not edited one |
| The agent ignores the AOS documents | The `@`-references do not resolve — AOS moved, or is not inside the project | Re-run `install.ps1` against the current path; if AOS is outside the project, note that `@`-paths are now absolute and fragile |
| The whole always-on layer is missing | `.cursor/rules` is a dangling symlink, or the folder is in the wrong place | `Get-Item .cursor\rules -Force` and check `LinkType`/`Target`; re-run the installer |
| The agent contradicts a RULEBOOK rule on quality or conduct | A rule or a project convention is overriding it | Check `RULEBOOK/CORE.md` §7 precedence. A RULEBOOK document beats a skill reference; adapters beat nothing |
| Your project's conventions disagree with an AOS rule | The AOS rule is generic and your codebase has a reason | **This is the intended behaviour.** Match the established convention and record the deviation (`RULEBOOK/CORE.md` §3.2). Report the conflict in the handoff, do not resolve it silently |
| `install.ps1` refuses to run | `.cursor/rules` already contains rules that are not the adapter's | Move them aside, or pass `-Force` to install over them |
| `install.ps1 -Mode Symlink` says "Administrator privilege required" | Windows needs elevation or Developer Mode to create a symlink | Enable Developer Mode, run the shell as Administrator, or accept the junction fallback the installer reports |
| Context is huge and responses are slow | Too many always-on rules, or too many globs matching one file | Audit the `0*-*.mdc` files first — they are the only ones with an unconditional cost |

---

## Notes on the rules themselves

- **The `description:` of each `10-skill-*.mdc` is the `description:` from that skill's
  `SKILL.md`, verbatim.** It is the activation trigger the skill was written with, and rewriting
  it would move the boundary the skill was designed around. The adapter's job is to get it in
  front of the model at the right moment, not to improve it.
- **The body of each rule never summarises the skill.** It names the path and states in one line
  when the skill outranks general knowledge. The skill's own text is the only place its content
  is spelled out.
- **`rules/01-load-model.mdc` carries the routing table** (task shape → RULEBOOK documents →
  skills → workflow). `adapters/codex/routing.md` carries the same routing in the Codex adapter's
  shape with the reasoning spelled out, and `01-load-model.mdc` points at it. The two tables agree
  on what a task earns; where they appear to disagree, `RULEBOOK/CORE.md` §5 governs.
- **The 19 skill rules are attached by glob; the 7 workflow rules carry no globs.** Workflows are
  task-shaped, not file-shaped — "review this diff" has no file signature — so they are matched on
  their `description:` instead.
- **Each workflow rule `@`-references the workflow and then names the RULEBOOK documents and
  skills that task type needs, pointing at the workflow's own load-set section rather than
  restating it.** All seven `workflows/*.md` files were written after this adapter was first
  authored, so the rules now name the real lifecycle stage paths and cite each workflow's first
  section. The rules do not duplicate the procedure — the procedure is the workflow's.