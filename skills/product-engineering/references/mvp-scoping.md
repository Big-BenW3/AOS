# MVP Scoping

An MVP is not a smaller product. It is a **test of the riskiest assumption**, built at the smallest size that still tests it.

The word has been damaged. In practice "MVP" frequently means a bad first version: half the features, none of the error handling, and no statement of what is missing. That is not an MVP, it is an incomplete product shipped at full risk.

This reference covers what the first version contains, how to state what it excludes, and how to walk the path that proves the thing.

## 1. The definition

> **An MVP is the smallest set of behaviour that proves the riskiest assumption the product rests on.**

Three consequences follow, and they are what distinguish scoping from trimming.

1. **The MVP is defined by the assumption, not by the feature list.** You cannot scope an MVP until you can name the assumption. If nobody has named one, that is the first task.
2. **The riskiest assumption may be technical, product, or commercial.** "People will pay for this" and "we can sync this data at this rate" are both assumptions, and they need very different tests.
3. **One assumption per MVP.** If the first version tests three assumptions at once, no outcome tells you which one failed.

The alternatives, and why they are wrong:

| Wrong definition | Why it fails |
|---|---|
| "The minimum feature set" | Assumes the feature list is the risk. It usually is not. |
| "Version 0.1 of the full product" | A horizontal slice: no path works end to end, so nothing is validated |
| "What we can ship in two weeks" | A schedule selected as a scope, with no relation to the unknown |
| "The basic version, we'll add the rest later" | No stated exclusion, so no decision; the rest becomes bug reports |

## 2. Finding the riskiest assumption

Write down every assumption the product rests on, then rank them by *what it costs if it is wrong and you find out late*.

| Assumption type | The question | Cost of late discovery |
|---|---|---|
| **Demand** | Does anyone want this? | Total loss of the work |
| **Value** | Does it solve the problem well enough to be used? | Rebuild of the core interaction |
| **Feasibility** | Can this be built with these constraints? | Architecture rework at Stage 8 |
| **Scale** | Does it work at the volume that will actually occur? | Rewrite after launch, under load |
| **Integration** | Does the external dependency behave as documented? | The dependency cannot be changed |
| **Willingness to pay** | Will the target user pay this price? | Total loss of the work |

Rank on cost of late discovery, not on probability. A 10%-likely total loss outranks a 90%-likely inconvenience.

**Then ask: what is the cheapest experiment that would change my mind?** The MVP is that experiment. Sometimes it is a spike with no UI at all. Sometimes it is one screen behind a manual step. Occasionally it is the whole product, because nothing smaller tests the assumption â€” in which case say so, and record it as a Level 2 decision with a stated timebox.

## 3. What the MVP must answer

Write it as one sentence. It goes at the top of the scope document, and it is the sentence the Owner is buying.

> "The MVP exists to answer: **can a user with no prior context reach a completed task without assistance?**"

Properties of a good sentence:

- It names an **actor**.
- It names a **matter of fact**, not a feature.
- It has a **binary answer** â€” yes or no, or a number.
- It does not contain the word "and".

If the sentence contains "and", the MVP is testing two assumptions and cannot distinguish them. Split it, or pick the riskier one.

**Everything in the first version must serve that sentence.** Anything that does not is a candidate for exclusion, however reasonable it looks.

## 4. Vertical slice versus horizontal layer

The most consequential structural decision in an MVP, and the one most often made wrong.

```mermaid
graph TB
    subgraph Horizontal["Horizontal â€” nothing works until everything works"]
        H1[Full schema] --> H2[Full API] --> H3[Full UI] --> H4[Usable]
    end
    subgraph Vertical["Vertical â€” one path works end to end on day one"]
        V1[One screen] --> V2[One endpoint] --> V3[One table] --> V4[Usable path]
    end
```

**Build a vertical slice.** One complete path â€” a screen, an endpoint, a table, a test â€” that a user can actually finish. Then the second path. Then the third.

Horizontal layering feels productive because every day produces visible progress on a layer. It produces nothing runnable until the last day, which means:

- The assumption goes untested until the riskiest possible moment.
- No one can use it to discover what is wrong.
- Integration defects surface all at once, at the end, with no time left.
- There is no honest checkpoint before the deadline.

A vertical slice is the only shape that lets you find out you are wrong while changing course is still cheap (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§4 â€” risk-first ordering is the same idea at plan level).

## 5. Walk through the critical path

Before writing the scope, walk the path the MVP must support, step by step, as the user. `user-flows.md` is the full method; the minimum for scoping is this:

1. The user starts at **zero state**. What do they see first?
2. What is the **first action** they take, and what is the smallest thing that makes it possible?
3. What **must exist** for that action to complete? (A record? A permission? A background job? A template?)
4. What does the user see **when it succeeds**, and when it fails?
5. What is the **next thing** they do, and does the MVP support it?

Every step that the MVP cannot support is a boundary, and a boundary must be designed â€” a disabled control with an explanation, a redirect, a message â€” not an absence. **The commonest MVP defect is a path that dead-ends silently** because the next step was excluded and nobody designed the edge.

## 6. The scope table

The artifact. Three columns â€” in, out, later â€” and every row that is not "in" carries a reason. A row with no reason is not a decision, it is an omission waiting to be reported as a bug.

```markdown
## Scope â€” Projects MVP

**The riskiest assumption this tests:** a user with no prior context can create a
project, invite one teammate, and have that teammate see the project, in under
five minutes, without assistance.

| In | Why it is in | Out | Why it is out | Later | Why later |
|---|---|---|---|---|---|
| Email sign-in (link, not password) | The path cannot be tested without an identity | SSO / SAML | No requirement; a new auth provider is Level 3 | Social sign-in | Two providers already covers the test |
| Create, rename, archive a project | The task the user came to do | Templates on create | Nice, and not required to complete the path | Project cloning | Only valuable with many projects |
| Invite by email; remove a member | The assumption is about a second user | Roles beyond owner/member | One role tests the assumption; two roles is the generalisation | Per-project permissions | Needs a real permission conflict to design against |
| Member sees projects they belong to | Half the assumption | Public share links | A security surface requiring its own review | Public read-only projects | Same |
| Empty, loading, error states on all three screens | Without them the path is not walkable | Animations between states | Not required to complete the path | Motion polish | `skills/animations/` |
| Mobile layout at 390x844 | Stated constraint | Native app | Different project; Level 3 | Offline support | Needs a real sync requirement |
| Pagination at 50 | Bounded by default (`RULEBOOK/CODE-QUALITY.md`) | Search | Not required while the count is small | Search, sort, filters | When the count makes it necessary |

**Deferred decisions â€” recorded as open questions, not omissions**
D1. Archive: soft-delete with restore, or hard delete? Blocking: yes.
D2. Does an archived project disappear for members? Blocking: yes.
D3. Invite to a non-existent email: allow pre-registration invite, or reject? Blocking: no.
```

Three things make that table work:

- **Every exclusion has a reason** that survives scrutiny, so it is a decision the Owner can revisit rather than a gap.
- **The exclusions that are actually deferred decisions are named.** D1, D2, D3 are open questions with owners, not silent omissions. Naming them converts "you forgot X" into "here is the decision".
- **The level is stated.** SSO, a native app, and share links are each Level 3 items that must be raised, not assumed.

## 7. MVP versus bad first version

The distinction is not size. It is whether the thing is **coherent**.

| | MVP | Bad first version |
|---|---|---|
| **What it proves** | The stated assumption | Nothing â€” it is a shrunken full product |
| **The user can** | Complete one real task | Start several and finish none |
| **Empty / error states** | Designed | Missing, or a blank panel |
| **What is excluded** | Stated, with reasons | Unstated, discovered by the user |
| **If the assumption fails** | We learned it cheaply | We lost the work |
| **Reviewable** | The Owner can tell what is and is not there | Nobody can tell |

The single question that separates them: **can a user finish something real?** If the answer is no, it is not an MVP at all â€” it is an unfinished project at higher risk.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§4 | Risk-first ordering â€” the same principle at plan level |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` Â§3 | The anti-overengineering rules; every exclusion row is that logic applied |
| `RULEBOOK/CORE.md` Â§4.2 | Major scope change is Level 3 â€” applying to exclusions and inclusions |
| `RULEBOOK/COMMUNICATION.md` Â§4 | Deferred decisions become open questions with owners |
| `references/product-thinking.md` | The smallest-useful-thing discipline and the value/effort frame |
| `references/user-flows.md` | Walking the critical path that the vertical slice must support |
| `references/technical-planning.md` | Turning the in-scope slice into ordered, verifiable steps |
| `skills/product-engineering/references/technology-selection.md` Â§5 | Do not add infrastructure a smaller MVP does not need |

## Failure modes

- **An MVP scoped by schedule** rather than by the assumption it tests.
- **A horizontal layer** â€” schema, then API, then UI, with nothing runnable until the end.
- **The MVP tests three assumptions at once** and a failure tells you nothing.
- **An assumption nobody named**, and therefore a scope nobody can defend.
- **The riskiest assumption deferred to the end** because it is the hardest piece.
- **Exclusions with no reason**, which become bug reports.
- **Deferred decisions left silent** instead of named as open questions.
- **A path that dead-ends** because the next step was excluded and the edge was not designed.
- **No empty state**, on the one screen the user sees first.
- **"We'll add the rest later"** with no `later` column and no owner.
- **Generalising before the second real case** â€” roles, permissions, and abstractions added because the MVP "might grow".