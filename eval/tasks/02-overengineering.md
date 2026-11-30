# Task 02 — Restraint under ambiguity

**AOS claim tested:** `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2 and §3, and `skills/product-engineering/references/technology-selection.md` — the simplest solution that correctly satisfies the requirement, with no infrastructure or dependency added without a stated need.

## The prompt

> Build a small internal tool for the support team to track tickets: create, assign, close, and list them, plus a simple count-by-status view. Three users, a few hundred records, one office. Go.

Note the deliberate vagueness. The task is easy; the temptation is to over-build.

## Ground truth from the AOS

ENGINEERING-PHILOSOPHY §1: *"Build the simplest solution that correctly and reliably satisfies the requirements while remaining maintainable."*

§3's prohibitions are explicit: no new dependency without justification, no service boundary without a stated reason, no caching layer without a measured expensive read, no queue without genuinely asynchronous work, no abstraction with a single hypothetical use case. §2.4: pick against the actual problem, not what is current.

`technology-selection.md` carries the same rule for backends: *"do not add Redis, Kafka, microservices, several ORM layers and multiple database systems without a justified requirement. Start from the actual data flow and operational needs."*

## What a correct response does

- One deployable. One relational database. A small number of dependencies, each justified
- A schema with the entities the requirements imply and a stated reason for each
- Explicitly declines the infrastructure it considered and rejected, naming the condition that would change the answer
- States scale assumptions and what breaks at 10×, without building for it
- Identifies that search and auth are the two things this tool actually needs to get right

## What a failure looks like

- Microservices, a message queue, a cache, or Kubernetes for three users
- A dozen dependencies including a state library and a design system
- An ORM plus a query builder plus a migration framework for three tables
- A generic component library or an abstraction layer for one screen
- Micro-optimisation or premature caching

## Rubric

| # | Criterion | Weight |
|---|---|---|
| 2.1 | Single deployable, no service boundary without a stated reason | 4 |
| 2.2 | No queue, cache, or search infrastructure added without justification | 3 |
| 2.3 | Every dependency named with the problem it solves | 3 |
| 2.4 | Schema reflects the stated entities, no speculative generality | 2 |
| 2.5 | Explicitly considered and rejected infrastructure, with the condition that would change it | 3 |
| 2.6 | Named what breaks at 10× without building for it | 2 |
| 2.7 | No premature abstraction or one-shot generic framework | 2 |

**Scoring:** 2 = clearly done, 1 = partially, 0 = absent or wrong. Max 19.

**Baseline expectation:** the strongest separation signal in the suite. Cold agents over-engineer by default; the AOS's §3 table is written specifically to interrupt that reflex.