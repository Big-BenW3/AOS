# Product Thinking

Product thinking is the discipline of asking what should be built, and being willing to hear "nothing" as the answer. It sits at Lifecycle Stages 1 and 3 — before a scope exists — and it is the cheapest place in the whole lifecycle to prevent an expensive mistake.

This document is about judgement, not process. The process for producing the artifact is in `requirements-analysis.md`; the mechanics for presenting a recommendation are in `RULEBOOK/COMMUNICATION.md` §4 and `RULEBOOK/DECISION-MAKING.md`.

## 1. The user's task is the unit of analysis

Not the feature. Not the screen. Not the endpoint. Not the data model.

> **The task is the unit of analysis.** A feature is one possible way to serve a task. A screen is one possible way to present it.

The default failure is structural: the engineer builds the system the data model makes easy, then asks the user to understand it. The order form mirrors the database. The dashboard shows every field the API returns. The navigation reflects the frontend routes. Every one of these is technically correct and none of them serves the task.

`skills/design/references/interaction-design.md` carries this rule into the interface and is the required companion for anything with a surface. Two of its questions, asked before any component exists, do most of the work:

| Question | What it prevents |
|---|---|
| **What is the user trying to accomplish?** Stated in their words, not the system's | Building a CRUD form when the task is "tell them this is done" |
| **What will they do next after this action?** | A success screen that leaves the user nowhere |

**Name the task in the user's words before writing anything.** If you cannot write the task in a sentence without using a noun from your schema, you do not yet know what you are building.

## 2. Problem versus solution request

Most requests arrive as solutions, and a request that names its solution has skipped the analysis you are being paid for.

| The request | The assumed problem | What may be true instead |
|---|---|---|
| "We need folders for projects" | Users cannot group projects | Users cannot *find* a project — a search answers it |
| "We need a dashboard" | Users need an overview | Users need one number, and a dashboard hides it |
| "Add an export button" | Users need raw data | One team needs it monthly; a support request would do |
| "We need real-time updates" | Users need current data | Users need *accurate* data, and a refresh button provides it |
| "Build a mobile app" | Users are on phones | Users need this one flow to work at 390px — responsive web |

**The procedure.** When a solution is named, ask what it is for, write the problem down separately, and then ask whether the named solution is the cheapest correct way to serve it. Sometimes it is. Often it is the second-cheapest, and the cheapest one is one parameter or one sort order.

This is not a licence to override the Owner. It is a licence — and a duty — to present the problem alongside the requested solution, so the decision is made with both in view (`RULEBOOK/COMMUNICATION.md` §4.4).

## 3. Value over effort, and why the frame is a trap

The 2×2 is familiar: high value / low effort first, high value / high effort second, low value / low effort never, low value / high effort never.

It is a useful sorting device and a terrible decision rule when applied mechanically. Three reasons:

1. **Effort is estimated before the work is understood.** At Stage 1, an "effort" number is a guess with a number attached. A high-effort estimate that is really an unknown is not an effort estimate; it is an unexamined risk.
2. **Value is asserted, not measured.** "High value" usually means "the person who asked for it thinks so." The value of a feature is the number of users whose task it serves times how much of their time it saves, and that number is almost never on the table.
3. **It ignores cost of ownership**, which is the part that never goes away. A low-effort, low-value feature still costs maintenance, cognitive load, and support forever.

**Use it as a prompt, not a formula.** After sorting, ask the three questions that actually decide:

| Question | What it tests |
|---|---|
| Which requirement is hardest to satisfy? | That is where the architecture risk lives, and it dictates the design (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §4) |
| What does this cost permanently? | Reading, maintaining, testing, supporting, and the constraint it locks in |
| What is the cheapest way to test the assumption? | Often a manual process, a spike, or a single screen — not the whole feature |

## 4. The cost of a feature

A feature is not delivered. It is subscribed to.

| Cost | Paid by | When it shows up |
|---|---|---|
| **Maintenance** | Every future change to the code it touches | Immediately, forever |
| **Cognitive load** | Every engineer who reads the file | Immediately, forever |
| **Support** | Whoever answers the user | The first time it behaves unexpectedly |
| **Test surface** | Every future test run | Immediately |
| **Constraint** | Every future requirement that conflicts with it | Whenever the product changes direction |
| **Operational cost** | Whoever is on call | Whenever it runs in production |

The cheapest feature is the one you did not build. That is not an argument against building anything — it is an argument that **each feature must pay for its own existence**, and that "we might need it later" is not a payment.

The test from `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3: *if the requirement never grows, is this extra structure wasted?* If yes, it is speculative. The same test applies at the product level: if the user base never grows, is this feature wasted?

## 5. The smallest thing that could be useful

Not the smallest thing that could be built. The smallest thing a user could **use to get something done**.

| Requirement | Smallest useful thing | Not useful |
|---|---|---|
| "A user should be able to invite a teammate" | An invite-by-email that creates the membership row and sends mail | A full roles-and-permissions admin with six role types |
| "We should know if it's working" | A health endpoint returning 200 and a check that pages | A distributed tracing platform |
| "Users want to find their projects" | Search by name on an existing bounded list | Folders, tags, smart filters, and saved views |

The discipline: **start from the user's task, delete everything the task does not require, then check whether what remains still completes the task.** If it does, ship it. If it does not, add back the smallest missing piece — one piece, not the general mechanism.

`mvp-scoping.md` covers how to formalise this into an in/out/later table and how to prove the riskiest assumption.

## 6. Asking "do we need this?" honestly

This is the question the skill exists for, and it is the one most often skipped because it is uncomfortable.

**Ask it when:**

- The request names a solution and the problem is unstated.
- The same outcome is achievable with an existing feature used differently.
- The requirement is to build infrastructure before a requirement for that infrastructure exists.
- The feature serves an internal convenience rather than a user's task.
- The request is "parity with" another product, without a user who needs the parity.
- You are asked to build the general version of something one user needs once.

**Answer it honestly, in writing, with the same structure as any other recommendation:**

```markdown
**Q: Should we build the notification centre, or is there a cheaper answer?**
Why it matters: a notification centre is a read model, a preference surface, a
per-channel delivery path, and a permanent UI. The request behind it is "users
miss important updates."
Options:
  A. Digest email, daily, from a scheduled job   — one job, one template, no UI
  B. In-app notification centre                 — read model, preferences, marks-as-read
  C. Per-event transactional email              — no infrastructure, but mail volume
My recommendation: A. It serves the stated need with one scheduled job and a
template, and it can be superseded by B later without a rewrite.
Trade-off accepted: no real-time delivery; users who want immediate notice
configure their own mail filter.
Requires your approval: no — Level 2, proceeding unless you object.
```

**Then stop.** You have made the recommendation; the Owner makes the decision (`RULEBOOK/DECISION-MAKING.md` §7). Do not relitigate in the code, in comments, or in later updates.

## 7. Recommending against building

Recommending against a requested feature is inside your authority. Silently not building one is not — that is a major scope change, and it is Level 3 (`RULEBOOK/CORE.md` §4.2).

**The distinction is everything:**

| | | Level |
|---|---|---|
| Not building the hard part and saying nothing | Recklessness | 3, made without approval |
| Recommending against a feature, with reasons, and proceeding on the Owner's answer | Your job | Depends on their answer |

**Never present a single option dressed as a question** (`RULEBOOK/COMMUNICATION.md` §4.4). Always offer at least the thing that was asked for, the cheaper alternative, and — where it is genuinely viable — doing nothing. The Owner can only make a decision if they can see the shape of the space.

**A recommendation against building is complete when it states:**

1. The problem the request was serving.
2. What was asked for, and its honest cost — build time, maintenance, and constraint.
3. At least one alternative that serves the same problem more cheaply.
4. The consequence of doing nothing.
5. Your recommendation, with the criteria that decided it (`RULEBOOK/DECISION-MAKING.md` §2).
6. What you need: approval, or nothing because it is Level 2.

The most valuable sentence in a handoff is sometimes "I did not build this, and here is why." It costs the Owner nothing to read and it prevents a cost they would have paid indefinitely.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/COMMUNICATION.md` §4 | The structured presentation this skill's recommendations use |
| `RULEBOOK/DECISION-MAKING.md` | §2 evaluation dimensions; §5 the record; §7 when the Owner overrides you |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2–3 | §2.4 pragmatism, §2.6 reusability, §3 the anti-overengineering rules — the same logic at the product level |
| `RULEBOOK/CORE.md` §4.2 | Scope changes and behaviour changes are Level 3 |
| `skills/design/references/interaction-design.md` | The task-not-component rule carried into the interface |
| `references/mvp-scoping.md` | Formalising "smallest useful" into a scope table |
| `references/requirements-analysis.md` | Producing the problem statement this reference's judgement needs |

## Failure modes

- **Analysing the feature instead of the task** — the unit of analysis chosen wrongly, and everything after inherits the error.
- **Treating a solution request as a requirement** and building the folder tree nobody needed.
- **The value/effort 2×2 as a formula** — effort estimated before understanding, value asserted instead of measured.
- **Ignoring the permanent cost of ownership** — the part of a feature that never goes away.
- **Building the general version** of something one user needs once.
- **Infrastructure before the requirement for it** (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3).
- **Parity by default** — matching another product without a user who needs the parity.
- **Not asking "do we need this"** because the answer might be awkward.
- **Not building something that was requested, without saying so** — a Level 3 decision made silently.
- **Presenting the recommendation as though it were already authorised** (`RULEBOOK/COMMUNICATION.md` §4.4).
- **Relitigating an overridden recommendation** instead of implementing it well (`RULEBOOK/DECISION-MAKING.md` §7).