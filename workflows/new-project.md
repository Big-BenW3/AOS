# New Project — Nothing to Delivered

**Lifecycle stages:** 1 → 10 in full (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §13). Stages 4 and 5 are written down, not held in your head — on a new project they are the plan and the design another engineer must be able to argue with.

**When to run:** the Owner asks for a system that does not exist yet — a new product, a new service, a greenfield repository, or a rewrite of something with no code to conform to. If an existing codebase already answers the structural questions, use `workflows/feature-development.md` and enter at Stage 1 as an inspection (`RULEBOOK/CORE.md` §3.2).

**Entry conditions:** an assignment exists and you can state what must be true for it to be accepted. A PRD, a brief, or a verbal instruction all qualify; "nothing yet" means Stage 1 starts now, not that you may guess (`RULEBOOK/CORE.md` §3.2, last row).

**Completion criteria:** the system runs, is verified against its acceptance conditions, ships with `HANDOFF.md`, and every Level 3 decision in it was approved before the code that depended on it was written.

---

## 1. Load set

In `RULEBOOK/CORE.md` §5.1 order, then keep what the task keeps needing:

```
CORE · LIFECYCLE · ENGINEERING-PHILOSOPHY · CODE-QUALITY · SECURITY · COMMUNICATION · DELIVERY-STANDARDS
+ DECISION-MAKING · PROBLEM-SOLVING (only while Stage 2 unknowns remain)
+ skills/product-engineering          (mvp-scoping, requirements-analysis, technical-planning, technology-selection)
+ skills/system-design                (SKILL.md + modular-monoliths, microservices)
+ skills/<the stack you actually chose>   (frontend, backend, database-engineering, mobile-development, blockchain, ...)
```

Load `skills/testing/` before Stage 7, not after. Do not load nineteen skills because the project is large; load the two or three the current stage needs.

---

## 2. The whole path

```mermaid
graph TB
    A["1. Context<br/>PRD, existing code, constraints"] --> B["2. Research<br/>only what is genuinely unknown"]
    B --> C["3. Analysis<br/>consolidated question register"]
    C --> D["4. Planning<br/>risk-ordered, verifiable steps"]
    D --> E["5. Architecture<br/>modular monolith by default"]
    E --> F{"Any Level 3<br/>decision left?"}
    F -->|yes| H["Stop. Present options.<br/>Obtain explicit approval"]
    H -->|approved| G
    H -->|rejected| D
    F -->|no| G["Scaffold<br/>tree, package manager, conventions"]
    G --> I["6. Implementation<br/>vertical slice, then the next"]
    I --> J["7. Verification"]
    J --> K["8. Self-review"]
    K --> L["9. Documentation"]
    L --> M["10. Delivery<br/>HANDOFF.md"]
    J -. "test contradicts the design" .-> E
    K -. "defect found" .-> I
```

*What this shows:* the ten stages in dependency order, with two things the lifecycle adds beyond a checklist. First, the Level 3 gate sits between design and scaffolding — architectural decisions are made and approved *before* the repository shape is created, because a repository shape is a commitment you will be reluctant to undo. Second, the three return arrows are real paths, not apologies: going back to Stage 5 because a test contradicts the design is progress, and the cost of that return rises steeply with how far you have travelled (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §12.3).

---

## 3. Stages 1–3 — context, requirements, ambiguity

**Stage 1 — context.** Read every artifact before deciding anything. If a PRD exists, it is an input to inspect, not a document to rewrite (`RULEBOOK/CORE.md` §3.2). Product questions it answers are answered; do not re-ask them (`RULEBOOK/COMMUNICATION.md` §4.2). Read it twice: once end to end without notes, once marking every requirement, every implementation suggestion, and every goal. Separate them — "audit entries must be queryable by actor and time range" is a requirement, "use PostgreSQL for the audit log" is a suggestion (`skills/product-engineering/references/requirements-analysis.md` §3).

List the constraints that are actually stated: platform, existing stack, performance expectations, deadline, data sensitivity, and what must not change. Extract the acceptance condition for each major requirement — a sentence a person who has never seen the code could execute and pass or fail without asking you anything.

**Stage 2 — research.** Skip it for a stack you have built five times. Escalate it for the one thing you have not: the external API's filter behaviour, the provider's redirect flow, the rate you must sync at, the library that is not quite documented at the version you will pin. Research effort is proportional to consequence, not to novelty (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §8). Every claim in the resulting plan is either cited or explicitly labelled an assumption (`RULEBOOK/PROBLEM-SOLVING.md` §5).

**Stage 3 — analysis.** This is an inspection stage when a PRD exists. Validate internal consistency, find the requirement hardest to satisfy (that is where the architecture risk lives), and produce **one consolidated register** of open questions, assumptions, and pending decisions (`RULEBOOK/COMMUNICATION.md` §4.1).

Separate the two kinds of question, because they have different owners:

| Product question — the Owner's authority | Technical question — yours, Level 1 or 2 |
|---|---|
| Is an archived invoice hidden, or deleted after 90 days? | Soft-delete column, partial index, restore path |
| Who may see an invoice: the assignee, or everyone in the org? | The authorization model that expresses that answer, server-side, per object |
| What data may we collect and retain? | Encryption at rest, field-level logging rules, retention job |
| Is this in the first version? | The decomposition and ordering of the work |
| Which cloud provider and which auth provider? | Everything about how the service is built inside that choice |

Never answer a product question on the Owner's behalf, and never escalate a technical question you can resolve in ten minutes of reading (`skills/product-engineering/references/requirements-analysis.md` §7).

### Worked example — the register at project start

Assignment: *"Build Atlas, a small tool where a freelancer raises an invoice, emails it, and marks it paid. Two people will use it at first. Here's the PRD."*

```markdown
## Open questions — Atlas

**Q1 — Is the invoice the source of truth for payment status, or does it read
from a payment provider?**
Why it matters: it decides whether "paid" is a field we own or a projection of
someone else's state, which changes the schema, the sync, and what the user sees
when the provider is down.
Blocking: yes — I cannot write the data model without it.
Options:
  A. Invoice owns status; marking paid is a user action   — simplest, no integration
  B. Provider is the truth; we project it                  — needs a webhook and a
                                                             reconciliation path
My recommendation: A for v1, with an `external_ref` column so B is an addition.
Requires your approval: no — Level 2, proceeding unless you object.

**Q2 — Who may see an invoice?**
Why it matters: this is the authorization model, and IDOR is the commonest auth
bug in real systems (`RULEBOOK/SECURITY.md` §3.2). Blocking: yes.
Options:
  A. Owner only                              — no authorization surface, one role
  B. Owner + org members, read-only          — needs a real membership model now
My recommendation: A. Two users, one role; adding B later is a feature, not a
rewrite. Requires your approval: no — Level 2.

**Q3 — Which auth provider?**
Why it matters: it is a new auth provider and a new operational dependency —
both Level 3 under `RULEBOOK/CORE.md` §4.2. Blocking: yes for deployment, no
for the first slice, which I can build against local email-link sign-in.
Options:
  A. Email-link sign-in inside the app       — no third party, no new provider
  B. A managed identity provider             — a decision we cannot easily reverse
My recommendation: A. It covers the stated requirement, adds no dependency, and
keeps B available. Requires your approval: **yes.**

**Q4 — Transactional mail inline or from a jobs table?**
Why it matters: a provider outage must not fail the invoice save.
Blocking: no.
My recommendation: an outbox table drained by one runner, in-process — no broker
(`skills/system-design/references/modular-monoliths.md` §7). Level 2, recorded in
docs/decisions/.

**Q5 — Which cloud provider and region?**
Why it matters: new cloud provider, Level 3, and expensive to reverse once data
lives there. Blocking: yes for delivery, no for local development.
Requires your approval: **yes.**
```

Note what that register does: four questions, three blocking, two Level 3 named before any code exists, and every recommendation stated with the reason and the level. It is one message, not six (`RULEBOOK/COMMUNICATION.md` §4.3).

---

## 4. Stage 4 — technical planning

Decompose by **verifiable outcome**, never by layer. "Add the schema, then the API, then the UI" is three steps that cannot be checked until all three exist. "A user can create an invoice and see it in the list" is one step with a check.

Order by risk: do the uncertain part first, while changing course is still cheap (`skills/product-engineering/references/technical-planning.md` §3). Mark every step containing an assumption you cannot currently verify and move it as early as dependency order permits. Where an assumption needs code to resolve, make it a timeboxed spike whose output is a decision, not a prototype that gets shipped.

Write per-step verification **before** the step: the output, the command or test that proves it, what it depends on, what could go wrong, and the authority level of the decisions inside it.

Walk the plan and mark every decision Level 1, 2, or 3 before executing it. If the plan contains a Level 3 item, the plan is not ready to execute (`skills/product-engineering/references/technical-planning.md` §8). The commonest new-project failure is a critical decision embedded in a step and never named — a service boundary introduced as "the worker", a cloud provider introduced as "where we deploy".

---

## 5. Stage 5 — architecture

**The default is a modular monolith: one deployable process, deliberately modular, with a relational database as the source of truth.** This is not a compromise; it is the structure that keeps the boundaries without paying the operational cost of having already distributed them (`skills/system-design/SKILL.md` §1).

```mermaid
graph TB
    subgraph "One deployable process"
        HTTP["HTTP facade<br/>parse, authorize, map errors"]
        HTTP --> I["identity module"]
        HTTP --> P["invoices module"]
        HTTP --> C["customers module"]
        P --> I
        C --> I
        P --> N["notifications module<br/>outbox rows"]
        J["job runner<br/>drains the jobs table"] --> N
        N --> DB
        P --> DB
        C --> DB
        I --> DB
    end
    DB[("PostgreSQL<br/>jobs + outbox + invoices<br/>- every module owns its tables")]
```

*What this shows:* four business-capability modules, each owning its own tables and exposing exactly one public surface, plus one database and one in-process job runner. **Why it makes sense:** each module hides one decision — the token format, the invoice numbering rule, the mail template — and can change without editing another module. The runner drains an outbox table instead of a broker because the requirement is a few mails a minute, not a durable multi-consumer stream (`skills/system-design/references/modular-monoliths.md` §7).

Draw the boundaries as though you were going to extract services, then keep them inside one process. Group by business capability, not by technical role — `invoices/`, not `controllers/` and `repositories/`. Each module owns its tables; nothing else reaches into them. Enforce the boundary structurally — the module's entry file is the only importable surface, checked in CI — because a boundary that is a convention decays under schedule pressure (`skills/system-design/references/modular-monoliths.md` §5).

**The go-to-service condition, stated explicitly.** Split only when at least one of these is named, current, concrete, and *measured* in this system:

| Condition | The test that it is real |
|---|---|
| Independent scaling | A stated, measured difference in load profile between components — not a projected one |
| Independent deployability | Two parts must release on different cadences, and coupling the releases is itself a cost |
| Isolation of failure domains | One part's failure must not take down the others, and a bulkhead inside the process cannot achieve it |
| Team ownership | Separate teams with separate release cycles and separate operational accountability |

" The codebase got big" is not on that list, and neither is "we might need to scale later" (`skills/system-design/references/microservices.md` §1). The asymmetry is the whole argument: extracting a module later is an addition; un-splitting a microservice architecture later is a rewrite.

**Do not add infrastructure without a stated, measured bottleneck.** No Redis until a measured, repeated, expensive read exists whose invalidation you can reason about. No broker until multiple independent consumers need the same event stream durably. No cache in front of an unindexed query, because a cache of a bug is still a bug (`skills/backend/references/scalability.md` §10).

---

## 6. Scaffolding — package manager

Decide the package manager before the first install, and record it. One repository, one manager, one lockfile: a lockfile written by one manager is not read by another, and mixing them produces duplicate trees and phantom dependencies.

| | npm | pnpm | Yarn |
|---|---|---|---|
| **Layout** | Flat, hoisted `node_modules` | Symlinked, isolated, backed by a content-addressable store | Flat hoisted (classic); PnP (2+) |
| **What that buys** | Ships with Node; zero extra installs; whatever the ecosystem assumes | One copy of a version per machine, hard-linked into each project — disk and install time fall with dependency overlap; undeclared imports fail instead of silently resolving | `nodeLinker: node-modules` when a toolchain requires real resolution |
| **The cost** | Hoisting lets any package require any other, so an undeclared dependency works locally and breaks when you change it | Some toolchains assume a hoisted tree and need `nodeLinker: hoisted` (React Native is the standing example) | Classic is slow and unmaintained; PnP breaks tools that expect `node_modules` |
| **Workspaces** | Yes | Yes, via `pnpm-workspace.yaml` | Yes |
| **CI** | `npm ci` — installs exactly from the lockfile or fails | `pnpm install --frozen-lockfile` (the default in CI) | `yarn install --frozen-lockfile` |

The decision framework:

- **One package, no second deployable** — any of the three; prefer the one the machine already has if the project has no history to honour. npm is the correct default when the only criterion is "no extra global install".
- **More than one package, or a machine shared with other projects** — prefer pnpm. The store is the reason: identical dependency trees across three projects cost one copy on disk.
- **The ecosystem forces resolution** — some mobile toolchains need a hoisted tree. Set `nodeLinker: hoisted` in `pnpm-workspace.yaml` and record why (that is a Level 2 decision with a stated trade-off).

Pin the manager and its version in `package.json`:

```json
{ "packageManager": "pnpm@10.15.0" }
```

With Corepack enabled, that field is the manager for everyone and for CI, so an agent or a teammate cannot silently switch. Then record the decision (`RULEBOOK/DECISION-MAKING.md` §5) and move on — it is Level 2, not a week of comparison.

---

## 7. Scaffolding commands, by stack

### Next.js

```bash
npx create-next-app@latest atlas-web \
  --ts --app --src-dir --tailwind --eslint \
  --import-alias "@/*" --use-pnpm --disable-git
```

| Flag | What it changes |
|---|---|
| `--ts` | TypeScript project (the alternative, `--js`, is a decision to forgo static checking) |
| `--app` | App Router instead of the Pages Router. Choose deliberately — it is an architecture decision, not a preference |
| `--src-dir` | Application code under `src/`, so config files stay at the root |
| `--tailwind` | Writes a Tailwind config and utility pipeline |
| `--eslint` | Writes the ESLint config |
| `--import-alias "@/*"` | Sets the `tsconfig` path alias the imports will use |
| `--use-pnpm` | Bootstraps with the manager you chose in §6 |
| `--disable-git` | Leaves `git init` to you, so the first commit is a repository you chose rather than a scaffold's |

`--yes` answers every unspecified prompt from stored preferences; `--empty` generates a bare project; `--example <name>` bootstraps from an official example. After scaffolding, replace the generated `README.md` with yours, then run `git init` and commit the lockfile with it.

### Vite + React

```bash
# pnpm
pnpm create vite atlas-web --template react-ts
# npm needs the extra separator
npm create vite@latest atlas-web -- --template react-ts
```

`react-ts` is TypeScript + React; the other presets are `react`, `react-compiler-ts`, `vue`, `vue-ts`, `svelte`, `svelte-ts`, `solid`, `solid-ts`, `vanilla-ts`. Choose Vite over Next.js when server rendering, routing conventions, or Next's build pipeline do not solve a stated problem (`skills/product-engineering/references/technology-selection.md` §1).

### TypeScript Node backend — Fastify

```bash
npm install fastify-cli --global
fastify generate atlas-api --lang=ts
cd atlas-api && npm install
```

`--lang=ts` gives the TypeScript template; `--esm` gives an ESM JavaScript template; `--standardlint` adds a linter to the JavaScript template. The generated layout is `app.ts`, `plugins/`, `routes/`, `test/`.

Treat that layout as a starting tree, not an architecture. Re-shape it to the module decomposition from Stage 5 — `src/modules/invoices/{api,domain,persistence,schema}.ts` and `src/platform/` — before writing the third route, because the scaffold's `routes/` directory is a technical-role split and a monolith with no modules is a big ball of mud (`skills/system-design/references/modular-monoliths.md`, failure modes).

### TypeScript Node backend — NestJS

```bash
npm install --global @nestjs/cli
nest new atlas-api --skip-git --package-manager pnpm --language ts --type esm \
  --no-observe --skills none
```

`--type esm` scaffolds an ESM project tested with Vitest; `--type cjs` gives the traditional layout tested with Jest. `--no-observe` skips the observability SDK; `--skills none` skips writing agent-skill files into your repository — decide explicitly and record it if you keep them. `--skip-tests` omits tests; do not use it on a project where Stage 7 needs a suite to run.

Reach for NestJS only when its dependency-injection and decorator structure maps to a real team-size or modularity requirement. For one module, Fastify is leaner and Nest's ceremony is cost you pay on every change (`skills/product-engineering/references/technology-selection.md` §1).

### Python backend — FastAPI

FastAPI has no official scaffolder. Do not invent one; create the tree deliberately and let the dependency tool produce the lockfile.

```bash
uv init atlas-api && cd atlas-api        # or: python -m venv .venv
uv add "fastapi[standard]" pydantic-settings
uv run uvicorn app.main:app --reload --port 8000
```

Use a lockfile-producing tool (`uv`, Poetry, PDM) rather than bare `pip install` — dependency resolution must be reproducible, and an unpinned Python environment is a build that changes between two runs. `uvicorn --reload` is a development flag; never ship it.

### Solana program — Anchor

```bash
curl -sSfL https://raw.githubusercontent.com/otter-sec/anchor/master/avm/install | sh
avm nightly
anchor init atlas-program --template multiple
anchor build
anchor test
```

`--template multiple` generates the modular program layout (instructions, state, constants, errors in separate files) and is the production recommendation; `single` is one `lib.rs` for prototyping. `--anchor-version v1|v2` selects the Rust template generation. `anchor build` emits the IDL under `target/idl`; `anchor test` starts a local validator and runs the integration tests. The Solana toolchain is a Rust dependency install, and a program keypair is a real credential — see `RULEBOOK/SECURITY.md` §7 and `skills/blockchain/references/anchor.md`.

### Solidity — Foundry

```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
forge init atlas-contracts && cd atlas-contracts
forge build
forge test
```

`forge init` creates the workspace; `forge test` runs the Solidity tests; `anvil` starts a local node; `cast` talks to a live network. For Hardhat instead, install it as a dev dependency and run its project-creation command with `npx hardhat --help` to confirm the current flags for your version — the wizard is interactive, and a guessed flag is a broken scaffold.

Pin the compiler version in `foundry.toml` and the pragma in every file. A floating pragma is a defect: different patch versions produce different bytecode, so the deployment is not reproducible (`skills/solidity-engineering/references/anti-patterns.md` §2).

### Mobile — Expo

```bash
npx create-expo-app@latest atlas-app --template default
cd atlas-app
npx expo install expo@^<sdk> --fix    # align every Expo package to the SDK
npx expo-doctor
```

`--template` takes `default` (Expo Router + TypeScript, for multi-screen apps), `blank-typescript` (a minimal TypeScript project), `tabs` (file-based routing with a tab layout), or `bare-minimum` (native directories generated). `--yes` takes all defaults; `--no-install` skips dependency installation. If the repo uses pnpm, set `nodeLinker: hoisted` in `pnpm-workspace.yaml` — Expo projects created with pnpm need it, because parts of the toolchain assume a hoisted tree.

### Mobile — Flutter

```bash
flutter create atlas_app --empty
cd atlas_app
flutter pub get
flutter analyze
flutter test
```

The project name must be `lowercase_with_underscores`. `--empty` generates a minimal `main.dart`; run `flutter create --help` for the platform and template options for your SDK version. Flutter is the choice when the required fidelity, performance, or platform behaviour is worth a second language (`skills/product-engineering/references/technology-selection.md` §1) — otherwise Expo reuses your TypeScript.

---

## 8. Monorepo or single folder

Decide it once, at scaffolding, and record it. Retrofitting either one later is a migration.

```mermaid
graph TD
    A{"More than one<br/>deployable?"} -->|No| S["Single folder"]
    A -->|Yes| B{"Shared code between them?"}
    B -->|No| S
    B -->|Yes| M["Monorepo"]
    M --> C{"Is the shared code real —<br/>types, design system, shared lint?"}
    C -->|Yes| T["Add task tooling once the graph is real"]
    C -->|No| P["Polyrepo, or delete the shared package"]
```

*What this shows:* the decision turns on two facts — how many deployables exist, and whether anything is genuinely shared — not on how the team is organised or how the project might grow. **Why it makes sense:** a monorepo exists to make cross-package changes atomic and to give shared code one source of truth. Where neither is true, a monorepo pays for a workspace, scoped builds, and scoped CI to solve a problem you do not have.

| Choose a monorepo when | Choose a single folder when |
|---|---|
| Frontend and backend share types — a shared contract package both compile against | There is one deployable and no shared code |
| A change must be atomic across a deployable boundary (one PR, one CI run, one rollback) | Separate teams own them, and coordination is already asynchronous |
| A design-system or shared-types library is consumed by more than one app | Release cadences differ enough that independent versioning is a feature, not friction |
| One team owns both, so the coordination cost is paid back by the atomic change | The coordination cost is not paid back — the shared package has one consumer |

**The costs, stated honestly.** A monorepo costs you: workspace tooling in the root, a task graph to build and cache (Turborepo, Nx, or your package manager's recursive scripts), scoped CI so a change to one package does not run every other package's suite, and a linting/`tsconfig` baseline that every package must extend rather than duplicate. Use `turbo`, `nx`, or workspace tooling only when the graph is real — two packages with a script each do not need a task runner, they need a script in the root.

A polyrepo costs you: version skew (the type in repo A is one release ahead of repo B), atomic cross-repo changes become impossible without choreographed PRs, and shared lint/`tsconfig` drift. Both costs are real; neither is decisive on its own. Decide on the two facts above, record the choice, and move on.

---

## 9. Conventions, before the first real file

Set these on day one. They are cheap now and a migration later.

**Lint and format — one of each.** ESLint + Prettier, or Biome as a single tool. Two overlapping formatters fight, and the fight is settled by whoever saves last. Wire the chosen tool to the editor *and* to CI, so the editor's opinion and the gate's opinion are the same.

**`tsconfig` strictness.** Turn on the flags that catch the defects you will otherwise ship:

```jsonc
{
  "compilerOptions": {
    "strict": true,
    "noUncheckedIndexedAccess": true,
    "exactOptionalPropertyTypes": true,
    "noImplicitOverride": true,
    "verbatimModuleSyntax": true,
    "noEmit": true,
    "skipLibCheck": true
  },
  "include": ["src"]
}
```

`strict` is the floor, not the target. `noUncheckedIndexedAccess` closes the class of bug where `items[0]` is typed as present; `exactOptionalPropertyTypes` stops `{ a: string | undefined }` being accepted for `{ a?: string }`; `noImplicitOverride` makes subclassing explicit. Where a dependency's types do not satisfy one of these, either raise it (Level 2, recorded in `docs/decisions/`) or scope that flag off with the reason in a comment — do not silently weaken it (`RULEBOOK/CODE-QUALITY.md` §3: no `any`, no unjustified `as`, honest return types, validation at every boundary).

Add the scripts every package will answer to, with the same names in each, so any task runner or a human can call them uniformly:

```json
{
  "scripts": {
    "dev": "...",
    "build": "...",
    "typecheck": "tsc --noEmit",
    "lint": "eslint .",
    "format": "prettier --write .",
    "test": "..."
  }
}
```

**`.editorconfig`** — indentation, final newline, trailing whitespace, per file type. It is the cheapest cross-editor agreement available.

**`.gitignore`** — write it the day the file type appears, never after it is committed (`skills/git/references/commit-hygiene.md` §6). At minimum: `.env` and `.env.*` with an exception for `.env.example`, `node_modules/`, `dist/`, `build/`, `.next/`, `coverage/`, `target/`, `.venv/`, and the editor and OS files (`.DS_Store`, `.idea/`, `*.swp`).

**`.env.example` with placeholder values only.** Every variable the application reads, listed, with a comment saying what it is and where a real value comes from. No real secret ever reaches the repository — a committed secret is already compromised, and the fix is rotation first, history scrubbing second (`RULEBOOK/SECURITY.md` §7). Fail closed at startup: a missing required variable is an error that stops the process, not a silently disabled security feature. Validate configuration with a schema at the boundary, exactly as you would a request body.

**Git** — `git init` after you have replaced the scaffold's generated `README.md`, so the initial commit is a repository you chose. Every subsequent commit is one logical change with a message that says why (`skills/git/references/commit-hygiene.md` §1, §3).

---

## 10. Initial project layout

One full-stack example, mapped to the skills that own each part. Adapt the roots; keep the shape.

```
atlas/
  README.md                # what this is, how to run it, how to verify it
  .editorconfig
  .env.example             # placeholders only — SECURITY §7
  .gitignore
  package.json             # packageManager pinned; root scripts delegate
  pnpm-workspace.yaml      # only if §8 decided monorepo
  turbo.json               # only once the task graph is real
  docs/
    decisions/             # DECISION-MAKING §5 — one file per Level 2+ decision
  apps/
    web/                   # Next.js App Router — skills/frontend
      src/app/             # routes, layouts, server components
      src/components/      # design-system units — skills/design
      src/lib/             # typed client, error boundary helpers
    api/                   # Fastify — skills/backend
      src/modules/
        invoices/
          api.ts           # the ONLY importable surface of this module
          domain.ts        # pure rules, no I/O
          persistence.ts   # this module's tables and queries
          schema.ts       # invariants and validation
        customers/         # same four files
        identity/          # same four files
        notifications/     # outbox rows; the runner drains them
      src/platform/
        config.ts          # env parsed and validated once, fails closed
        database.ts        # connection + transaction helper, shared by ALL modules
        errors.ts          # the single error shape and its mapping
        server.ts          # build the app; no listen()
      test/                # boundary tests with fakes at the ports
  packages/
    shared-types/          # only if §8 decided monorepo — the one dependency
```

The rule that keeps this shape honest: `apps/api/src/modules/*/api.ts` is the only file imported from outside its module, and a CI check rejects anything else (`skills/system-design/references/modular-monoliths.md` §5). `platform/` is the one thing every module may import, which is exactly why it must stay flat and boring and must never grow business logic.

---

## 11. Stages 6–10

**Stage 6 — implementation.** Governed by `RULEBOOK/CODE-QUALITY.md`. Write the smallest correct implementation that satisfies the requirement; handle errors and edge cases as you go; keep the working tree green at every checkpoint. Conform to the conventions you just wrote. This is where Level 1 decisions live — naming, file layout, helper extraction — so make them and mention them in one line (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §7).

**Stage 7 — testing and verification.** Never skipped, only scaled (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §12.4). Run the existing suite, add tests for the behaviour you added — normal path, boundary, failure path — and type-check and lint on output you actually read. For a new system, `RULEBOOK/DELIVERY-STANDARDS.md` §1 requires the top consequence tier: the full suite, negative paths, a security review under `RULEBOOK/SECURITY.md` §15, architecture documentation, and a runbook. Use `skills/testing/`.

**Stage 8 — code review and refinement.** Self-review the full diff as a reviewer, apply `RULEBOOK/CODE-QUALITY.md` §8 mechanically, and delete what the implementation did not need — the unused helper, the speculative abstraction, the defensive branch for a failure that cannot occur. Re-run tests after refining, because refinement is a change and changes break things.

**Stage 9 — documentation.** Update what the change invalidates. A new system needs the README, the environment setup, the architecture notes, and the runbook *as part of the delivery*, not as a follow-up task (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §10).

**Stage 10 — delivery.** `HANDOFF.md` per `RULEBOOK/DELIVERY-STANDARDS.md` §6, with the open-question register carried forward rather than reset (§12 of the template). UI work gets the visual states in §4; API work gets the request/response pairs in §5, including the failure case. State plainly whether the result is complete, complete with gaps, or awaiting a decision.

---

## 12. Level 3 gates at project start

Any of these stops the lifecycle. Present options, implications, risks, and your recommendation; obtain explicit approval; then proceed (`RULEBOOK/CORE.md` §4.1).

- [ ] A new language or core framework — and anything that becomes a second toolchain rather than a first one.
- [ ] A new database engine, or a second database alongside the first.
- [ ] A new service boundary, including "the worker" and "the separate service for X".
- [ ] A new cloud provider, region, or hosting platform.
- [ ] A new auth provider, payment provider, or third-party integration that becomes an operational dependency.
- [ ] Any irreversible operation — a deployment, a contract publish, a destructive migration, a credential rotation that can break live clients.
- [ ] Any change to what data is collected, sent to a third party, or retained.
- [ ] A new paid dependency, or a cost ceiling exceeded.
- [ ] A major scope change — adding or dropping a requirement that changes cost, time, or risk.

---

## 13. Project-start decision checklist

```markdown
- [ ] Context inventory done: PRD read, constraints listed, acceptance conditions extracted
- [ ] Question register produced, one list, product and technical questions separated
- [ ] Every Level 3 decision identified and raised — before any scaffolding command ran
- [ ] Riskiest assumption named in one sentence, with the MVP that tests it
- [ ] Plan written, risk-ordered, every step with a verification and an authority level
- [ ] Architecture decided: modular monolith unless a stated, measured need says otherwise
- [ ] Data flow written before infrastructure: no box on the diagram without a requirement behind it
- [ ] Package manager chosen and pinned in package.json; lockfile committed
- [ ] Stack scaffolds generated with deliberate flags, not defaults accepted by accident
- [ ] Monorepo vs single folder decided on the two facts, with the cost of each stated
- [ ] Lint, format, tsconfig strictness, .editorconfig, .gitignore in place
- [ ] .env.example committed with placeholders only; config validated at startup and fails closed
- [ ] Module layout shaped; the boundary enforced by CI, not by convention alone
- [ ] Verification plan written at Stage 4, so the environment is ready when Stage 7 is due
```

---

## 14. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` | The spine. §13 maps this workflow to the 1 → 10 path; §12 the adaptation rules |
| `RULEBOOK/CORE.md` | §3.2 the entry matrix (do not restart discovery); §4 the authority levels; §5.1 load order; §5.2 worked compositions |
| `RULEBOOK/DECISION-MAKING.md` | §4 which level a decision is; §5 the record template used in `docs/decisions/` |
| `RULEBOOK/COMMUNICATION.md` | §4 the open-question register; §5 explained diagrams |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §1 definition of done and the consequence tiers; §3 handoff; §6 `HANDOFF.md` |
| `RULEBOOK/SECURITY.md` | §7 secrets and `.env.example`; §15 the review triggers; §16 the pre-delivery checklist |
| `skills/product-engineering/references/technical-planning.md` | Stage 4: decomposition, risk ordering, the per-step verification definition |
| `skills/product-engineering/references/mvp-scoping.md` | The scope the plan implements; the in/out/later table |
| `skills/product-engineering/references/requirements-analysis.md` | Stages 1 and 3: reading a PRD without restarting discovery |
| `skills/product-engineering/references/technology-selection.md` | Stack and dependency selection; §7 the dependency procedure |
| `skills/system-design/SKILL.md`, `references/modular-monoliths.md`, `references/microservices.md` | Stage 5: the default shape, the boundary rules, the go-to-service condition |
| `skills/backend/references/scalability.md` | §10 — never add infrastructure without naming the bottleneck |
| `workflows/feature-development.md` | The default path once the project exists |