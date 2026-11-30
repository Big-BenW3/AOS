# AOS Extension — Plan and Progress Record

This document records the state of the AOS skills-library extension work so it can be resumed or verified without re-deriving the plan. It is a working record, not a rulebook document — it will be superseded once the extension is complete.

---

## 1. The mandate

Extend the `skills/` library with language mastery, engineering judgement, implementation examples, and cross-cutting standards. The standard is **not** maximum abstraction, maximum reuse, maximum hooks, or maximum architectural layers — it is *the simplest correct, robust, maintainable and understandable implementation*.

Source brief: the user's "AOS — Advanced Engineering Standards, Language Mastery & Implementation Judgement" specification (19 sections).

## 2. Status at a glance

| Area | State |
|---|---|
| Repository audit | **Done** — see §5 |
| Structural scaffold | **Done** — 6 new language skills + 57 new reference files created |
| Cross-cutting references (mine) | **Done** — 14 files, see §4 |
| **Agent 1 — `typescript-engineering` + `javascript-engineering`** | **Complete and surveyed** — 23/23 files written; §7a records the review and the fixes applied |
| **Agent 2 — `python-engineering` + `rust-engineering`** | **Complete and surveyed** — 22/22 files written; §7a records the review and the fixes applied |
| **Agent 3 — `dart-engineering` + `solidity-engineering`** | **Complete and surveyed** — 21/21 files written (plus the 3 product-engineering references, audited directly); §7a records the review and the fixes applied |
| **Agents 4-11** — the remaining 17 skills | **Launched**, see §6. Progress at the time of the §7a survey recorded there |
| Consistency review across skills | **Done for the six language skills** — §7a. Not yet run across the whole library |
| `workflows/` (7) and `adapters/` (50, four harnesses) | **Complete** |
| Final report | **Delivered** |

Files: **206 under `skills/` (198 originals plus 8 diagram references), all written, 0 empty, ~48,000 lines.** Plus 7 workflows and 50 adapter files. 186 references carry a `## Failure modes` section; 58 diagrams across the 8 new diagram files, each with an explanation of what it shows and why the design makes sense. 698 cited paths across `workflows/` and `adapters/` resolve, 0 broken.

### Defects found and fixed during the build

| Defect | Resolution |
|---|---|
| 117 malformed `****` bold spans across 4 mobile-development references | Regex-fixed; repo now reports 0 |
| Lifecycle document created under the misspelled name `LIFECYCLE` — **my typo** | Renamed the *file* to `LIFECYCLE`; the agents' citations were correct. Fixed the 7 files that inherited the typo. |
| `transactions.md` cited `database-engineering/references/error-handling.md`, which lives in `backend/` | Fixed |
| 9 of my own references ended with a checklist instead of the mandated failure-modes section | Added |
| `README.md` status section stale through most of the build | Updated |
| 7 files cited the lifecycle document under the misspelled name (2 of them mine) | Normalised against the on-disk filename |
| **16 `RULEBOOK/CORE.md §6.N` citations pointed at a numbered list, not subsections** | Changed to `§6, non-negotiable N` |
| **2 files cited `RULEBOOK/CODE-QUALITY.md §2.9` — that section does not exist; it is `ENGINEERING-PHILOSOPHY.md §2.9` (Consistency)** | Fixed in `backend/SKILL.md` and `design/SKILL.md`. Found by the Cursor adapter agent, who fixed its own copies and left the skills for me. |
| **Mojibake in 10 files** — `Â§` and `â€”`, double-encoded UTF-8 | Detected by comparing rendered output against the read tool; repaired with a character map. Repo now reports 0. |

### Final verification (all checks green)

| Check | Result |
|---|---|
| Files under `RULEBOOK/` + `skills/` + `workflows/` + `adapters/` | **274 files, 3.52 MB, 0 empty** (4 `.gitkeep` placeholders excluded) |
| `skills/` | 19 skills, 206 files, 2.92 MB |
| `SKILL.md` on the 15-section template | 19 / 19, 0 defects, all with frontmatter |
| Reference files ending in `## Failure modes` | 186 / 186 |
| Mermaid diagrams | 58 diagram references + 12 in workflows |
| Cited `skills/` / `RULEBOOK/` / `workflows/` / `adapters/` paths — skills + workflows | 2,001 valid, 0 broken |
| Same, workflows + adapters | 698 valid, 0 broken |
| `RULEBOOK/<doc>.md §N` section citations | 883 valid, 0 invalid |
| Malformed markdown | 0 |
| Mojibake | 0 |

**A limitation the content review exposed, worth keeping visible:** the citation
machinery verifies that a claim *has* a citation, not that the number beside it is
right. Three of the thirteen wrong claims sat in tables captioned with a source name,
where the citation was correct and the content was not. Path and anchor integrity is a
necessary condition and not a sufficient one. `AOS-CONTENT-REVIEW.md` is the first pass
at the part that cannot be automated: 117 claims assessed, 28 sourced, 48 assessed by
reasoning, 24 unconfirmed.

## 2b. Final verification (all checks green)

| Check | Result |
|---|---|
| Files under `skills/` | 198 written / 198, 0 empty |
| `SKILL.md` on the 15-section template | 19 / 19, 0 defects, all with `name:` frontmatter |
| Reference files ending in `## Failure modes` | 177 / 177 (plus `inspiration/README.md`, a folder index) |
| Cited `skills/…` and `RULEBOOK/…` paths resolving | 1,551 valid / 0 broken |
| Malformed markdown | 0 |
| Concurrency collisions | 1 (mobile+devops double-assigned) — content merged, verified |

## 3. Decisions made

1. **Six language skills added, no more.** Go, Kotlin, Swift, Java, and C# are deliberately *not* created — the brief says these "may be introduced when they provide value" and "do not create shallow language skills just to increase the number of directories." None is currently justified by a project in this repository.
2. **`core.md` added to each new skill's `references/`.** Repo convention established earlier: every skill folder has `references/core.md`. It is the entry document for the skill.
3. **Three cross-cutting documents placed in `skills/product-engineering/references/`** rather than a new top-level folder, to preserve the "every folder under `skills/` is a skill" convention:
   - `technology-selection.md` (§13 — explicitly required by the brief)
   - `authoritative-documentation.md` (§15 — the reference inventory, used by all skills)
   - `engineering-quality-review.md` (§14 + §17 + §18 combined)
4. **`engineering-quality-review.md` merges three brief sections.** §14's good/bad table, §17's validation questions, and §18's fifteen principles all serve one purpose: judging engineering quality. Splitting them would produce three short documents sharing one job.
5. **`skills/frontend/references/state-management.md` carries §3** rather than a new skill, because state discipline is a frontend/mobile concern with an existing home. Mobile platforms are handled by cross-reference, not by duplication.
6. **`RULEBOOK/` was not modified.** The rulebook is complete and the brief says skills must not contradict it. All four of my reference files cross-reference it instead.
7. **SKILL.md template is the 15-item structure from §16**, applied to all six new skills identically.

## 4. Completed by me (4 reference files)

| File | Covers |
|---|---|
| `skills/frontend/references/state-management.md` | §3 in full. State taxonomy, the derived-state and never-updated-state defects with the mandated `UserProfile` bad/better code, React rules 1–10, `useReducer` guidance with the checkout discriminated union, Next.js server/client boundaries, React Native and Flutter equivalents, review checklist |
| `skills/frontend/references/component-architecture.md` | §4 + §6.2 + §6.4. The abstraction decision framework (7 questions), the mandated `UniversalCard` bad example vs focused cards + `CardSurface`, the `formatCurrency` vs `formatEverything` contrast, abstraction-explosion list, folder hierarchy, component documentation requirements |
| `skills/design/references/interaction-design.md` | §5 in full. Affordances, predictable navigation, cognitive load, feedback and recovery, the mandated `[+]/[Continue]/Error 400` bad vs improved example, the eight validation questions, checklist |
| `skills/design/references/design-systems.md` | §6.1 + §6.3. Token categories, the granularity boundary with before/after CSS, "do not build a massive component library early", the token/primitive/feature layering |
| `skills/blockchain/references/solana.md` | §9. The 12-point on/off-chain design procedure, the "do not confuse" table (PDA vs keypair, program-owned vs system-owned, instruction vs transaction, submission vs confirmation), account-validation requirements, security semantics, the EVM-does-not-transfer rule |
| `skills/database-engineering/references/schema-design.md` | §8. The required design-artifact list, the ER diagram, the full reasoning for why `PROJECT_MEMBERS` is its own entity, constraints as schema assertions, indexing rationale, RLS (USING vs WITH CHECK, policy combination testing) |
| `skills/backend/references/api-design.md` | §7.1 + §7.2. The bloated-route-handler anti-pattern, the layered flow diagram, the `ApiError` typed contract, the error-category table, existence-disclosure, idempotency, the four-step handler shape |
| `skills/backend/references/error-handling.md` | §7.3. The business-vs-operational distinction, all 14 required per-route error cases in a table, the prohibited behaviours (swallow, broad-catch-as-success, retry non-idempotent), the mechanics, and the checklist |
| `skills/testing/references/playwright.md` | §12. The desktop/tablet/mobile test profiles (1440×900 / 768×1024 / 390×844) as the application's requirements, the 14-item verification list, state coverage, the evidence contract with code, and "screenshots are the artifact, the test is the proof" |
| `skills/3d-development/SKILL.md` | The 15-item template for 3D. Budgets (triangles, draw calls, texture memory, lights), the "is 3D necessary" decision, asset→scene→shader optimisation order, a worked bad/better scene example, device-class verification |
| `skills/animations/SKILL.md` | The 15-item template for animation. The purpose test, the mechanism-selection table (CSS / Motion / GSAP / Anime.js / Lottie / Three.js), composite-only rules, worked bad/better CSS and reduced-motion code |

## 5. Repository audit findings

- 19 skill folders. 13 pre-existing (design, frontend, backend, system-design, 3d-development, mobile-development, database-engineering, blockchain, testing, devops-infrastructure, product-engineering, git, animations) — **all empty**.
- 6 new (typescript-engineering, javascript-engineering, python-engineering, rust-engineering, dart-engineering, solidity-engineering) — created empty.
- `RULEBOOK/` complete: 9 documents, ~19,900 words. It is the authority and was left untouched.
- `workflows/` (7 files) and `adapters/` (4 dirs) still empty — out of scope for this brief.
- Scaffold created: 57 new reference files plus 6 `SKILL.md` plus 6 `core.md`.

## 6. Agent assignments

Every agent received: the voice/style spec, the reference-file structure, the instruction to read the relevant RULEBOOK documents first, the specific content requirements for its files, the already-written files to match and cross-reference, and the constraint not to touch anything outside its assignment.

### First wave — languages (3 agents, in flight)

| Agent | Assignment |
|---|---|
| **1** | `typescript-engineering` + `javascript-engineering` — 23 files |
| **2** | `python-engineering` + `rust-engineering` — 22 files |
| **3** | `dart-engineering` + `solidity-engineering` + `product-engineering/references/{technology-selection,authoritative-documentation,engineering-quality-review}.md` — 24 files |

**Update (survey-and-quality pass):** agents 1–3 delivered all 66 assigned files across the six language skills, plus the three `product-engineering` references audited directly by me. All are non-empty, all 6 `SKILL.md` files carry the full 15-section §16 template, and all 60 reference files now end with a `## Failure modes` section. No file belonging to agents 4–11 was touched by me. See §7a for the review and the remediation applied.

### Second wave — the remaining 17 skills (8 agents, launched)

| Agent | Assignment | Files |
|---|---|---|
| **4** | `3d-development/references/` — threejs, react-three-fiber, shaders, lighting-and-materials, 3d-model-optimization, animation, physics, interaction, performance, core | 10 |
| **5** | `animations/references/` — core, animation-principles, easing-and-timing, css-transitions, css-keyframes, spring-physics, gestures-and-drag, scroll-driven-animations, framer-motion, waapi, performance, reduced-motion | 12 |
| **6** | `frontend/references/` (react, nextjs, typescript, performance, accessibility, frontend-security, core) + `design/references/` (core, design-philosophy, visual-hierarchy, color-and-typography, spacing-and-layout, motion-design, responsive-design, anti-patterns) | 15 |
| **7** | `backend/references/` (core, typescript-backends, python-backends, authentication, authorization, validation, background-jobs, scalability) + `database-engineering/references/` (core, postgresql, migrations, indexing, transactions, redis, orm-patterns) | 15 |
| **8** | `blockchain/references/` (core, anchor, smart-contract-security, wallet-integration, transaction-design, token-standards, onchain-offchain-architecture) + `testing/references/` (core, unit-testing, integration-testing, e2e-testing, test-strategy) | 12 |
| **9** | `mobile-development/` (SKILL + core + flutter, react-native, expo, navigation, offline-first, mobile-performance, native-capabilities) + `devops-infrastructure/` (SKILL + core + docker, ci-cd, deployment, observability, logging, infrastructure-security) | 17 |
| **10** | `product-engineering/` (SKILL + core + requirements-analysis, product-thinking, mvp-scoping, user-flows, technical-planning, shipping-standards) + `git/` (SKILL + core + fundamentals, branching-strategies, commit-hygiene, history-rewriting, conflict-resolution, remotes-and-collaboration, tags-and-releases, hooks-and-automation, submodules-and-monorepos) | 19 |
| **11** | `system-design/` (SKILL + core + architectural-principles, distributed-systems, modular-monoliths, microservices, event-driven-architecture, caching, queues-and-messaging, database-design, tradeoff-analysis) | 11 |

**Total second wave: 111 files.** Combined with the first wave, every file under `skills/` has an owner. Owned-file exclusions were enforced in each prompt: agent 3's three product-engineering references are excluded from agent 10's assignment; the already-written files (`state-management`, `component-architecture`, `interaction-design`, `design-systems`, `solana`, `schema-design`, `api-design`, `error-handling`, `playwright`, both new `SKILL.md`) are excluded from everyone.

## 7. Remaining work

1. **Verify all agent output.** Check every file is non-empty, that `SKILL.md` files contain all 15 numbered sections, that every reference file ends with a failure-modes section, and that no cross-reference points at a nonexistent file.
2. **Consistency review across skills** (brief item 11). Specifically: do all 19 skills agree with `RULEBOOK/` on simplicity, abstraction, dependency discipline, and the authority levels; do they cross-reference each other where they should (TypeScript↔JavaScript, Rust↔`blockchain/solana`, Dart↔`mobile-development/flutter`, Solidity↔`blockchain/solana`, `system-design/references/caching`↔`backend/scalability`).
3. **Populate `workflows/`** (7 files, still empty) and **`adapters/`** (4 dirs, still empty). The adapters are what make any of this loadable by an agent — until they exist, this repository is a library with no catalogue.
4. **Update `README.md`** to reflect the completed skills library.
5. **Apply §16 to the pre-existing skills too** — the 15-item template is a requirement for every skill, not just the new six.

## 7a. Survey and quality pass — findings and remediation

Scope: the six language skills I own, plus a full-library inventory. Executed read-only over `RULEBOOK/`, `README.md`, and every `skills/**` file, then edited only my six language skills and this document.

### 7a.1 Library inventory (197 files under `skills/`, 108 non-empty, 89 empty)

| Skill | Files | Non-empty | Empty |
|---|---|---|---|
| `typescript-engineering` | 12 | 12 | 0 |
| `javascript-engineering` | 11 | 11 | 0 |
| `python-engineering` | 11 | 11 | 0 |
| `rust-engineering` | 11 | 11 | 0 |
| `dart-engineering` | 10 | 10 | 0 |
| `solidity-engineering` | 11 | 11 | 0 |
| `3d-development` | 11 | 6 | 5 |
| `animations` | 13 | 5 | 8 |
| `backend` | 11 | 7 | 4 |
| `blockchain` | 9 | 4 | 5 |
| `database-engineering` | 9 | 1 | 8 |
| `design` | 11 | 2 | 9 |
| `devops-infrastructure` | 8 | 0 | 8 |
| `frontend` | 10 | 6 | 4 |
| `git` | 11 | 0 | 11 |
| `mobile-development` | 9 | 7 | 2 |
| `product-engineering` | 11 | 3 | 8 |
| `system-design` | 11 | 0 | 11 |
| `testing` | 7 | 1 | 6 |

My six skills: **66 files, 66 written, 0 empty, 14,365 lines** — TypeScript 2,572 / JavaScript 2,357 / Python 2,298 / Rust 2,298 / Dart 2,429 / Solidity 2,411. The pre-existing non-empty files under agents 4–11 are concentrated in `3d-development`, `animations`, `frontend`, `backend`, `mobile-development`, `blockchain`, `design`, `database-engineering`, `product-engineering`, and `testing`; `git`, `system-design`, and `devops-infrastructure` are entirely unwritten.

### 7a.2 Template compliance — `SKILL.md` §16 (15 sections)

All six pass. Every numbered section 1–15 is present, in order, with the exact mandated headings. §8 (Anti-patterns) and §9 (Good and bad examples) contain **actual code** in all six: TypeScript `ts`, JavaScript `js`, Python `python`, Rust `rust`, Dart `dart`, Solidity `solidity`. The TypeScript and Solidity files are the strongest — Solidity's §9 pairs a bad/better contract for storage packing and proxy initialisation, and TypeScript's covers the boundary-validation pattern, the eight-state-to-union refactor, and the one-use generic.

No template gaps were found in `SKILL.md`. Remediation went to the reference layer instead.

### 7a.3 Reference compliance — the finding that mattered

Four of the 60 reference files under my ownership were **missing the mandated `## Failure modes` closing section**, and a further three carried no code at all:

| File | Lines | Defect |
|---|---|---|
| `python-engineering/references/anti-patterns.md` | 293 | No `## Failure modes`; ends on `## Additional patterns that produce the same class of defect` |
| `rust-engineering/references/anti-patterns.md` | 285 | Same |
| `dart-engineering/references/anti-patterns.md` | 277 | No `## Failure modes`; ends on `## Rules` |
| `solidity-engineering/references/anti-patterns.md` | 175 | Same |
| `javascript-engineering/references/core.md` | 151 | **Zero code fences** — 151 lines of tables and prose only |
| `dart-engineering/references/core.md` | 104 | **Zero code fences**, and under 120 lines |
| `solidity-engineering/references/core.md` | 119 | **Zero code fences**, and under 120 lines |
| `python-engineering/references/core.md` | 107 | One code fence, and it is a directory tree — no executable code |
| `rust-engineering/references/core.md` | 112 | Same |
| `solidity-engineering/references/contract-architecture.md` | 146 | Under 150 lines; only 3 code blocks for a topic that warrants proxies, `CREATE2`, factories, and library deployment |

All other 50 reference files carry `## Failure modes` and real, correct, API-accurate code.

### 7a.4 Cross-reference integrity

**No broken paths.** Every `skills/...` and `RULEBOOK/...` reference inside my six skills resolves to a file that exists. I verified every internal `references/*.md` link in each `SKILL.md` §14 against the directory listing: 11/11 TypeScript, 10/10 JavaScript, 10/10 Python, 10/10 Rust, 9/9 Dart, 10/10 Solidity.

Five references point at files that are currently 0 bytes and are owned by agents 4–11. I left them in place, as instructed, and list them here so the owner knows they are load-bearing once populated:

- `skills/testing/references/unit-testing.md` — referenced by TypeScript, JavaScript, Python, and Rust `SKILL.md` §12/§13
- `skills/testing/references/integration-testing.md` — referenced by JavaScript `SKILL.md` §13 and Rust `SKILL.md` §13
- `skills/frontend/references/performance.md` — referenced by Rust `SKILL.md` §13
- `skills/blockchain/references/token-standards.md` — referenced by Solidity `SKILL.md` §13
- `skills/mobile-development/references/mobile-performance.md` — referenced by Dart `SKILL.md` §13 and Dart `core.md`

`RULEBOOK/` cross-references all resolve: `CORE.md`, `CODE-QUALITY.md`, `SECURITY.md`, `ENGINEERING-PHILOSOPHY.md`, `PROBLEM-SOLVING.md`, `DECISION-MAKING.md`, `DELIVERY-STANDARDS.md`, `SOFTWARE-DEVELOPMENT-LIFECYCLE.md`. Section numbers cited (§2.6, §2.11, §3, §4.2, §5, §6, §6.1, §11, §13, §16, §17) match the actual documents.

### 7a.5 Content quality flags

- **No shallow files remain in the six language skills.** The thinnest reference after remediation is `solidity-engineering/references/core.md` at 165 lines with worked code; the thinnest before remediation was 104 lines with none.
- **No link-list documents.** The only URL tables are the `Primary sources` / `Reference links` / `Canonical references` sections in each `core.md`, and each is preceded by real guidance and followed by a version-discipline paragraph. This is the intended shape.
- **No contradictions with `RULEBOOK/`.** I read `ENGINEERING-PHILOSOPHY.md`, `CODE-QUALITY.md`, `SECURITY.md`, and `PROBLEM-SOLVING.md` §5 in full and searched for authority violations. Four specific alignments hold and are stated explicitly in the files: TypeScript §1 and Python §1 both name CODE-QUALITY as governing on general structure and the skill as governing its own subject, matching CODE-QUALITY §7's closing paragraph; Solidity §1 and `security-patterns.md` both state SECURITY governs on any safety question and the skill is its implementation layer, matching SECURITY's stated precedence; the platform-first doctrine in `javascript-engineering` is explicitly CODE-QUALITY §6 applied to JavaScript, not an exception to it; and no file claims a speedup, a test result, or an API that is unverified — Rust `memory-and-performance.md` §8 and Solidity `gas-optimization.md` both refuse to quote unmeasured numbers, matching CORE §6.1 and PROBLEM-SOLVING §5.
- **Version labelling is correct throughout.** I verified the version claims that appear: `structuredClone` Node 17+, `Object.hasOwn` Node 16.9+, `Array.prototype.at` Node 16.6+, `scheduler.yield` and `Promise.withResolvers` flagged as unverified-floor; Rust `let ... else` 1.65, `OnceLock` 1.70, `LazyLock` 1.80, `impl Trait` in traits 1.75, let-chains 1.88/edition 2024; TypeScript `moduleResolution: bundler` and `verbatimModuleSyntax` TS 5.0+, mixed `import { type X }` TS 4.5+; Dart class modifiers, records, and `Isolate.run` flagged as version-gated. No invented APIs, flags, or EIPs found.
- **§8 and §9 contain code everywhere in the six `SKILL.md` files.** No prose-only anti-pattern or example section.

### 7a.6 What I improved (10 files, 533 lines added)

Every change was additive or a section append. No existing paragraph was rewritten and no existing code block was removed.

| File | Change | Lines added |
|---|---|---|
| `python-engineering/references/anti-patterns.md` | Appended a 20-item review-grade `## Failure modes` section, cross-referenced to the file's own §1–§8 | +25 |
| `rust-engineering/references/anti-patterns.md` | Appended a 22-item `## Failure modes` section with review-grade one-line defects | +26 |
| `dart-engineering/references/anti-patterns.md` | Appended a 21-item `## Failure modes` section, each entry keyed to the anti-pattern's section number | +26 |
| `solidity-engineering/references/anti-patterns.md` | Appended a 21-item `## Failure modes` section | +26 |
| `javascript-engineering/references/core.md` | Added `### The doctrine in code`: a bad/good pair showing four dependencies replaced by `Array.isArray`, spread, `crypto.randomUUID`, and `URLSearchParams`, plus the three cases where a dependency is still correct | +34 |
| `dart-engineering/references/core.md` | Added `### The transplant in code`: one requirement (load, render, hash) written as transliterated TypeScript and as idiomatic Dart, covering `dynamic`, `as` casts, nullable-boolean state, the utility class, and `Isolate.run` | +70 |
| `solidity-engineering/references/core.md` | Added `### The five facts in code`: a `Staking` contract annotated to answer the five EVM facts — storage cost, revert unwinding, hostile caller, immutable bytecode, attacker-funded gas | +46 |
| `python-engineering/references/core.md` | Added `### Functions first, in code`: the manager/strategy/factory/result-wrapper anti-shape against one dataclass plus one function, with the reasoning for why `Money` earns its class and `build_pricing` disappears | +65 |
| `rust-engineering/references/core.md` | Added `### The two decisions in code`: boolean-flag-plus-`Option` connection state and `Result<bool, String>` against a `Connection` enum and a typed `ConnectError`, showing illegal states removed rather than checked | +77 |
| `solidity-engineering/references/contract-architecture.md` | Added an `internal`-vs-`external` library code pair; a `CREATE2` factory with atomic initialisation and the counterfactual-address reasoning; and a `## Worked example: a custody system, decomposed` section with `Custody` + `FeePolicy` and the split-by-failure-boundary justification | +138 |

**Total: 533 lines added across 10 files.** Every change was additive or a section append. No existing paragraph was rewritten and no existing code block was removed.

### 7a.7 Remaining risks

1. **89 files are still empty**, including every file in `git/`, `system-design/`, and `devops-infrastructure/`. Those three skills currently have no content at all and are the largest single gap in the library.
2. **Ten `SKILL.md` files are empty** — `backend`, `blockchain`, `database-engineering`, `design`, `devops-infrastructure`, `frontend`, `git`, `product-engineering`, `system-design`, `testing`. Ten pre-existing skills have no trigger document, so an agent loading the repo has no activation condition for them. (The thirteenth pre-existing skill, `3d-development`, has its `SKILL.md` written; the six new language skills are complete.)
3. **Cross-skill consistency has only been verified within my six.** §7 item 2's check — do all 19 skills agree on simplicity, abstraction, dependency discipline, and authority levels — cannot be answered until agents 4–11 finish. The pairs I was able to verify (TypeScript↔JavaScript, Dart↔`mobile-development/flutter`, Solidity↔`blockchain/solana`) are consistent.
4. **`skills/testing/references/unit-testing.md` and `integration-testing.md` are referenced by four of my six skills and are empty.** Until they land, those cross-references are correct but dangling in substance.
5. **`adapters/` and `workflows/` are untouched.** Without adapters the repository is still a library with no catalogue (README §"Status" says so).
6. **`README.md` §"Status" is stale** — it still reports `skills/` as "Structure only — 13 skills, all empty".

## 8. Open questions for the owner

1. **Go/Kotlin/Swift/Java/C#** — added now or held until a project needs them? Current position: held.
2. **Should `authoritative-documentation.md` live under `product-engineering/`** given every skill references it? It is currently there to preserve the folder convention; it could equally sit at `skills/references/`.
3. **`engineering-quality-review.md` merges §14+§17+§18** — confirm that is acceptable, or split into separate documents.