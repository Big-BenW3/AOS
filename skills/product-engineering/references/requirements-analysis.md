# Requirements Analysis

Requirements analysis is Lifecycle Stages 1 and 3. Stage 1 finds out what is established and what is not. Stage 3 turns what is established into a precise engineering problem and resolves — or explicitly records — everything that is not.

The purpose is not to produce a longer document than the PRD. It is to find the specific places where the requirement, the constraints, and the implementation disagree, before anyone has built anything.

## 1. The frame: inspection, not discovery

`RULEBOOK/CORE.md` §3.2 and §3.1 govern. A complete PRD means requirements and most analysis are already established. You must **not** rewrite the PRD, re-run product discovery, or ask questions the PRD already answers. Stage 3 is an inspection stage: read it, find what it does not say, validate what it does say.

The failure modes on both sides:

| Failure | What it looks like | Cost |
|---|---|---|
| **Restarting discovery** | A week of questions the PRD answered on page two | The Owner's time and their confidence |
| **Accepting the PRD as complete** | A contradiction discovered at Stage 6, or a missing constraint discovered at Stage 7 | Rework at the most expensive point |

`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §12.1 and §12.3 govern the surrounding movement: skip what is sound, revisit when new information invalidates an output.

## 2. Reading a PRD without restarting discovery

Work in this order. It takes minutes for a short PRD and an afternoon for a long one.

1. **Read it once, end to end, without taking notes.** You are building the shape, not extracting details.
2. **Read it again with a pen.** Mark every sentence that is a requirement, every sentence that is an implementation suggestion, and every sentence that is a goal.
3. **Inventory what is established** (`RULEBOOK/CORE.md` §3.2). Product scope, target users, and priorities are settled. Do not re-open them.
4. **List the constraints** that are actually stated: platform, existing stack, performance expectations, deadline, data sensitivity, things that must not change.
5. **Extract the acceptance condition.** For each major requirement: how will we know this works?
6. **Mark every place where you had to guess.** Those guesses are the ambiguity list.

Three questions to hold throughout:

- **Which sentences describe the user's task, and which describe the system's internals?** Requirements that name tables or endpoints are usually solutions wearing a requirement's clothes.
- **What would have to be false for this requirement to be impossible?** That is where the technical risk lives.
- **What is conspicuously absent?** Failure behaviour, empty states, permissions, retention, concurrency, and the definition of done are the five most common omissions.

## 3. Requirement versus implementation suggestion

A requirement states what must be true. An implementation suggestion states one way of making it true. They arrive in the same voice and are not distinguishable by tone.

| As written | Requirement | Implementation suggestion |
|---|---|---|
| "Users should be able to filter projects by status" | A user can narrow the visible project set to one status | — |
| "Build a projects page with a dropdown filter" | A user can narrow the visible project set to one status | A dropdown, on a page |
| "Use a relational database for the audit log" | Audit entries are queryable by actor and by time range | A relational database |
| "Add a webhook for Slack notifications" | A team event notifies a channel in Slack | A webhook |

**The rule:** extract the requirement, record the suggestion separately, and keep the suggestion subordinate. When a requirement changes, the suggestion dies; the requirement survives. When the suggestion is technically wrong, the requirement is unaffected.

Two corollaries:

- **A named technology in a brief is not automatically a decision.** It is a strong hint about the Owner's expectation, and it is a Level 3 decision if it is fundamental (`RULEBOOK/CORE.md` §4.2). Record it as an assumption and check it.
- **A named library is a hypothesis about the shape of the problem.** Test it against `skills/product-engineering/references/technology-selection.md` §7 rather than adopting it.

## 4. What the requirement does not say

Requirements are written in the language of the happy path. Six categories are regularly absent, and each one is a defect you will find later if you do not find it now.

| Missing | The question to ask | Why it surfaces later |
|---|---|---|
| **Failure behaviour** | What does the user see when this fails? What is retried? | The error path is written last, which means never |
| **Empty state** | What does this screen show with zero items? | The most commonly broken and least commonly tested state |
| **Permissions** | Who may do this, to which objects, and who may not? | Authorisation added as an afterthought is authorisation with holes |
| **Concurrency** | What happens when two people do this at once? | The race is invisible in single-user testing |
| **Retention and deletion** | How long is this kept, and can it be deleted? | A retention decision made by accident is a compliance problem |
| **Limits** | What is the maximum? What happens at it? | Unbounded collection, unbounded query, unbounded file |

A requirement that says none of these is not necessarily defective. It may simply expect you to apply the defaults. **Say which defaults you applied**, in the ambiguity list, so the Owner can correct them.

## 5. Detecting contradictions and impossible scope

Requirement defects are found by checking three things against each other.

**Consistency.** Do two requirements describe incompatible behaviour for the same input? Common shapes:

- One requirement says a record is immutable; another requires it to be editable.
- One says the list is real-time; another says results are cached for a minute.
- One says only owners may delete; another says any member may delete.
- Two requirements name the same field with two different formats.

**Feasibility.** Can this be built with the stated constraints — platform, stack, deadline, data sensitivity, existing integrations? A requirement for exact real-time sync over a constraint of a single server with no websocket support is a contradiction between requirement and constraint, and it is your job to name it.

**Fit.** Does the scope fit the constraints? Total scope that exceeds the stated deadline or team is a Level 3 issue, not a scheduling detail. `RULEBOOK/CORE.md` §4.2 makes a major scope change — adding or dropping a requirement that changes cost, time, or risk profile — requiring explicit approval. Discovering at Stage 3 that the scope does not fit is exactly when this is cheap.

When you find a defect, raise it with the specifics, per `RULEBOOK/COMMUNICATION.md` §6: what the two requirements say, what they make impossible, and what you propose. Do not resolve it by picking the one you prefer.

## 6. Finding the acceptance condition

An acceptance condition is a sentence that can be executed and observed. The test: *could a person who has never seen the code determine pass or fail without asking you anything?*

| Not an acceptance condition | Why it fails | An acceptance condition |
|---|---|---|
| "The feature works correctly" | No input, no action, no result | "Given a signed-in member, when they submit the invite form with a valid email, the invitee receives mail and appears in the member list as pending" |
| "Performance is acceptable" | No number, no method | "The projects list returns in under 200ms at p95 with 1,000 projects for one user, measured with the seeded dataset" |
| "It is intuitive" | Not checkable | "A user who has never seen the app completes sign-up and creates their first project in under two minutes without assistance" |
| "Errors are handled" | No specific error | "Given a 409 from the invite endpoint, the form shows the specific conflict and preserves the typed email" |

Derive it in four steps: name the actor, name the state they start in, name the action, name the observable result. If any of the four requires a guess, that guess is an ambiguity.

Every acceptance condition becomes a test case or a manual verification step at Stage 7. If you cannot imagine executing it, it is not a condition — it is a hope.

## 7. Separating product questions from technical questions

`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §4 requires this separation, and it determines who answers.

| Product question (Owner's authority) | Technical question (yours, Level 1–2) |
|---|---|
| Which users does this serve? | Which auth mechanism fits the existing system? |
| Is archive a hide or a delete? | Soft-delete column, index, and restore path |
| What happens after 30 days of inactivity? | A scheduled job or a query-time filter |
| Is this in the first version? | The decomposition and ordering of the work |
| Does a failed invite lock the account? (example from `RULEBOOK/COMMUNICATION.md` §4.3) | The rate-limit implementation and its storage |
| What data may we collect and retain? | Encryption at rest, field-level logging rules |

**The rule:** never answer a product question on the Owner's behalf, and never ask the Owner a technical question you can resolve yourself in ten minutes. A technical question raised as an open question is paralysis (`RULEBOOK/CORE.md` §4.3); a product question decided silently is recklessness.

## 8. Producing the ambiguity list

One consolidated list, not dribbled questions. `RULEBOOK/COMMUNICATION.md` §4.1 is the authority and §4.3 the format.

Each entry carries:

- **The question**, stated crisply.
- **Why it matters** — the consequence of getting it wrong.
- **Blocking: yes or no.** Blocking means you cannot proceed correctly without it.
- **Options**, with the advantage, disadvantage, and what each locks in.
- **Your recommendation**, with the reason.
- **Whether it requires approval** — and whether you are proceeding (Level 2) or stopped (Level 3).

Before adding a question, check whether it is already answered by the PRD, the codebase and its conventions, prior conversation, or an established project decision (`RULEBOOK/COMMUNICATION.md` §4.2). A re-asked question costs the Owner time and their confidence.

Non-blocking items proceed with a **labelled assumption**. The label lives in the plan, the code comment if behaviour depends on it, and the handoff (`RULEBOOK/PROBLEM-SOLVING.md` §5.2).

## 9. Worked walkthrough — a vague brief into a precise problem statement

**The brief, as received:**

> "We need a better way for people to see their projects. Right now it's a mess — everything's on one page and it takes forever to find anything. People keep asking for folders. Should we just do folders? Also it needs to work on mobile."

**Step 1 — inventory what is established.**

- There is an existing projects page (existing codebase → Stage 1, inspect it).
- There is a real, reported problem: finding a project is slow.
- Folders are a request, not a requirement.
- Mobile is a stated constraint.
- The brief says nothing about permissions, retention, limits, or failure behaviour.

**Step 2 — read the codebase before answering.** Ten minutes with the route handler answers: the list is unbounded, there is no pagination, the query is `SELECT * FROM projects WHERE owner_id = $1 ORDER BY created_at DESC`, there is no index on `name`, and the page renders every row. The problem may be entirely a missing bound and a missing sort.

**Step 3 — restate in my own words, specific enough to be wrong.**

> A project owner opens the projects page to find and open one specific project. Today the page renders every project they own, newest first, with no pagination, no search, and no index on `name`, so at 300 projects the page takes several seconds and the target project is below the fold. The requirement is that a user can locate a known project in one interaction, on desktop and on mobile.

**Step 4 — separate requirement from suggestion.**

- **Requirement:** a user can locate a specific project quickly, on a phone and on a desktop.
- **Suggestion:** folders. Folders are one answer, and they introduce a taxonomy the user must maintain — a second problem.

**Step 5 — extract acceptance conditions.**

1. Given an owner with 300 projects, the projects page renders a first page within 500ms and the total count is displayed.
2. Given a known project name, typing three characters narrows the list to matching projects, on desktop and at 390px width.
3. Given no matching project, the list shows a specific "no results for X" state with a way to clear the search.
4. Given a project name of 120 characters, the search input handles it without breaking layout.

**Step 6 — find what is missing.** Permissions (does a member see projects they are not an owner of? — the brief implies owners only), the mobile interaction (a search field above or below the list?), and retention (none — this is a view, not storage).

**Step 7 — the ambiguity list.**

```markdown
## Open questions

**Q1 — Do folders ship in this change, or is the answer search plus pagination?**
Why it matters: folders are a taxonomy the user must design and maintain; search
answers the stated problem ("find anything") directly. The two are not equivalent
and the pair costs more than either.
Blocking: no.
Options:
  A. Search + pagination only        — solves the stated problem, no new taxonomy
  B. Folders + search                — adds an organising model the user must maintain
  C. Folders only                    — adds a taxonomy and does not solve "find by name"
My recommendation: A. The brief's problem is retrieval, not organisation. Revisit
folders when a user has more projects than a search can narrow.
Requires approval: no — Level 2, proceeding unless you object.

**Q2 — Do non-owner members see projects on this page?**
Why it matters: changes the query, the index, and the authorisation check.
Blocking: yes — I cannot write the query without it.
Options:
  A. Owners only (current behaviour)  — no authorisation change, smallest diff
  B. All projects the user is a member of — matches the membership model
My recommendation: B if membership exists in the schema; A if it does not, as an
explicit scope exclusion.
Requires approval: no — Level 2.

**Q3 — Is "works on mobile" a requirement for responsive layout, or a native app?**
Why it matters: the former is this change; the latter is a different project.
Blocking: no.
Options:
  A. Responsive web, verified at 390x844   — in scope today
  B. A native application                  — Level 3, separate project
My recommendation: A, with the mobile viewport in the verification evidence.
Requires approval: no — Level 2.
```

**Step 8 — the precise problem statement, delivered.**

> **Problem.** A project owner cannot reliably locate a specific project. The list is unbounded, unsorted by name, unindexed, and unreachable on a phone. **Requirement:** locate a known project in one interaction, on desktop and mobile, with the failure and empty states defined. **In:** search, pagination, count, mobile layout, defined empty/no-result states. **Out:** folders (Q1), a native app (Q3), sharing (no requirement exists today). **Level 3 items:** none. **Blocking questions:** Q2.

The brief became three sentences, a scope table, and one blocking question. Nothing was built. That is the correct amount of work for Stage 1 and Stage 3, and it is what makes Stage 4 possible.

## 10. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/CORE.md` §3 | §3.2 the entry matrix; §4 the authority levels applied to scope |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` | §2 and §4 define the stages this reference executes |
| `RULEBOOK/COMMUNICATION.md` | §2 before implementation; §4 the consolidated question register |
| `RULEBOOK/PROBLEM-SOLVING.md` | §1 problem vs symptom; §5 facts, assumptions, speculation |
| `RULEBOOK/DECISION-MAKING.md` | §4 which level; §5 the record |
| `skills/design/references/interaction-design.md` | Once the requirement is precise, the task-not-component rule governs the interface |
| `references/mvp-scoping.md` | The in/out/later table this reference's output feeds |

## Failure modes

- **Asking a question the PRD answered** — the most common single failure, and the one that costs the most confidence.
- **Implementing the named technology as though it were the requirement.**
- **An acceptance condition that cannot fail.**
- **A product question answered on the Owner's behalf** to avoid asking it.
- **A technical question escalated** because resolving it required ten minutes of reading.
- **Requirement defects resolved silently** by choosing the reading you prefer.
- **The ambiguity list delivered in six messages** instead of one.
- **A non-blocking assumption that survives to delivery without a label** (`RULEBOOK/PROBLEM-SOLVING.md` §5.2).
- **Scope that cannot fit the constraints**, discovered at Stage 8 instead of Stage 3.
- **The codebase never opened** — the fastest source of answers, and the one most often skipped.