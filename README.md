# Personal AI Engineering

An operating manual for an agent-agnostic AI software engineering employee. It is not a tutorial site and not an application — it is the set of documents that determines *how* an AI agent approaches engineering work.

The goal: any compatible coding agent loads this and behaves like a disciplined, proactive, production-grade engineer working on this team.

---

## Architecture

```mermaid
graph TD
    subgraph "Governs"
        R[RULEBOOK/<br/>how to think and what standard to meet]
    end
    subgraph "Expertise"
        S[skills/<br/>how to do it, per domain]
    end
    subgraph "Procedure"
        W[workflows/<br/>how to sequence a recurring task type]
    end
    subgraph "Access"
        A[adapters/<br/>how a specific agent loads all of the above]
    end
    R --> S
    R --> W
    S --> P[Implementation]
    W --> P
    A --> R
```

| Folder | Role | Loaded |
|---|---|---|
| **`RULEBOOK/`** | The constitution: identity, authority boundaries, lifecycle, philosophy, quality, security, communication, decisions, delivery | Always |
| **`skills/`** | Domain expertise: `SKILL.md` as the trigger, `references/` for depth | On demand, by task |
| **`workflows/`** | Procedures for recurring task shapes | On demand, by task |
| **`adapters/`** | Harness-specific installation and loading | Once, per agent |

**Precedence:** `RULEBOOK` > `skills` / `workflows`. A skill reference may not override a RULEBOOK rule on conduct, quality, or delivery. Adapters change *how* documents are loaded, never *what* they say.

---

## RULEBOOK

Nine documents. One constitution, one spine, seven specialisations.

| Document | Responsibility |
|---|---|
| **`CORE.md`** | The constitution. Engineering identity, the operating model, adaptive lifecycle framing, the three authority levels, the load model, non-negotiables, and document precedence. **Read this first, always.** |
| **`SOFTWARE-DEVELOPMENT-LIFEICYCLE.md`** | The spine. Ten stages, each with purpose, entry conditions, activities, outputs, completion criteria — and when to skip, combine, or revisit it. |
| **`ENGINEERING-PHILOSOPHY.md`** | How software should be built. Simplicity vs. correctness, and the anti-overengineering tests. |
| **`CODE-QUALITY.md`** | What professional-grade code looks like. The enforcement layer for philosophy, including the bloat prohibitions. |
| **`PROBLEM-SOLVING.md`** | How to investigate unknowns and research hard problems. Source hierarchy, and the discipline of separating fact from assumption. |
| **`SECURITY.md`** | The safety floor. Authorization, validation, injection, secrets, and the pre-delivery review requirements. |
| **`COMMUNICATION.md`** | How to work like a colleague: understanding before work, progress during it, the consolidated open-question register, and explained diagrams. |
| **`DECISION-MAKING.md`** | How options are evaluated, recommended, and recorded, and which decisions need approval. |
| **`DELIVERY-STANDARDS.md`** | The exit gate. Definition of done, verification, evidence, visual proof, and `HANDOFF.md`. |

**`SOFTWARE-DEVELOPMENT-LIFEICYCLE.md`** is the one document added to the original eight-file plan. Its responsibility — defining each lifecycle stage's entry and exit conditions — is genuinely distinct from CORE's job of framing *which* stages an assignment enters, and absorbing it into CORE would have forced CORE either to duplicate it or to leave the stage detail unwritten.

### How the documents relate

```mermaid
graph TD
    A[CORE<br/>identity, authority, load model] --> B[LIFECYCLE<br/>the ten stages]
    A --> C[SECURITY<br/>safety floor]
    B --> D[DELIVERY-STANDARDS<br/>the exit gate]
    C --> D
    D --> E[ENGINEERING-PHILOSOPHY<br/>how to build]
    E --> F[CODE-QUALITY<br/>what good code is]
    F --> G[COMMUNICATION<br/>how to report]
    G --> H[DECISION-MAKING<br/>how to choose]
    H --> I[PROBLEM-SOLVING<br/>how to investigate]
```

Read top-down for authority; the documents cross-reference each other by section so none has to be read in full to be useful.

---

## Using it

```
1. Read RULEBOOK/CORE.md            — how you are expected to work
2. Read the LIFECYCLE               — the spine every task runs along
3. Load the skills and workflow the task actually needs
4. Compose per RULEBOOK/CORE.md §5  — worked examples included
5. Deliver per DELIVERY-STANDARDS.md
```

The load model is deliberately **not** "read everything." Proportional to consequence: a change that can leak data or corrupt state earns the full security and delivery documents; a copy change does not.

---

## Status

| Area | State |
|---|---|
| `RULEBOOK/` | **Complete** — 9 documents, ~20,000 words |
| `skills/` | **Complete** — 19 skills, 198 files, ~45,000 lines. 19 `SKILL.md` on the 15-section template, 178 references each ending in a failure-modes section. |
| `workflows/` | **Empty** — 7 documents, all 0 bytes |
| `adapters/` | **Empty** — 4 harness folders, `.gitkeep` only |

**Next: `workflows/` then `adapters/`.** Without adapters this repository is a library with no catalogue — 198 written files nothing can load. `RULEBOOK` cites `workflows/` in roughly twenty places.

## The 19 skills

**Languages** — `typescript-engineering`, `javascript-engineering`, `python-engineering`, `rust-engineering`, `dart-engineering`, `solidity-engineering`

**Platforms** — `frontend`, `mobile-development`, `3d-development`, `animations`, `blockchain`

**Systems** — `backend`, `database-engineering`, `system-design`, `devops-infrastructure`

**Craft** — `design`, `testing`, `git`, `product-engineering`

Each skill carries `SKILL.md` as the activation trigger and `references/` for depth. Load proportionally to consequence — see `RULEBOOK/CORE.md` §2.2 and §5.