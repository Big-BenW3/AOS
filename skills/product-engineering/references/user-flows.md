# User Flows

A user flow is the map of a task from the user's first intent to the point where they are done. It is produced before screens are built, not after, because the flow is what tells you which screens are needed and what state each must handle.

Build the flow and the screens fall out of it. Build the screens and you will discover the flow during implementation, which is the most expensive place to discover anything.

## 1. Why the flow comes first

A screen is a container for one step of a task. Until you know the steps, you cannot know the screens, and every screen you invent without the flow is a guess that somebody will re-layout later.

The rule from `skills/design/references/interaction-design.md` applies with full force here: **design around the user's task, not around the available technical components.** The flow is where that rule is enforced, because the flow is written in the user's verbs, not the system's nouns.

Two practical consequences:

- **The flow names the states.** Empty, loading, error, partial, and success are states of a *step*, and you only find them by walking the step.
- **The flow names the edges.** What happens after success, what happens on failure, what happens when the user goes back — all invisible at the screen level, all sources of the defects users report.

## 2. Mapping a task end to end

Write the flow before any component, using this sequence for each step.

| Element | The question | What you are preventing |
|---|---|---|
| **Entry** | What was the user doing before this? Where do they arrive from? | A flow that only makes sense to someone who started at step 1 |
| **Trigger** | What does the user do to start? | An action only discoverable by accident |
| **Prerequisites** | What must already be true? | A flow that fails on the first visit |
| **State** | What does the user see here — empty, loading, populated, error? | The blank panel |
| **Decision** | What choice does the user make here, and do they have the information to make it? | A guess presented as input |
| **Action** | What happens on the server, and how long does it take? | A submit button with no feedback |
| **Result** | What does the user see on success and on failure? | A success screen that leaves them nowhere |
| **Next** | Where do they go now, and is that where they want to go? | A dead end |
| **Exit** | How does the task end, and is the end visible? | Duplicate submissions |

**Write it in the user's language.** "Alice checks whether her teammate accepted" is a step. "GET /api/memberships?projectId=..." is not — it is an implementation of a step, and it will change.

## 3. Enumerate the paths — including the ones nobody wants

One happy path is not a flow. It is one fifth of a flow. For every step, enumerate:

| Path | Definition | Commonly missed because |
|---|---|---|
| **Happy** | Everything succeeds, first attempt | It is the one you are thinking about |
| **Empty** | There is nothing yet — no items, no results, no history | The dev database has data |
| **Loading** | The result is not back yet | Local responses are instant |
| **Error — recoverable** | Validation failed, a conflict, a timeout; the user can retry | The happy path works locally |
| **Error — terminal** | Not authorised, not found, permission denied, deleted | Testing with an admin account |
| **Partial** | Some of it succeeded, some failed | Requires multiple entities |
| **Interrupted** | The user navigates away or hits back mid-step | Requires deliberate effort |
| **Concurrent** | Someone else changed the data while the user worked | Single-user testing |
| **Boundary** | Maximum length, maximum count, minimum values | Seed data is always reasonable |
| **Repeat** | The user does the same thing twice | It works the first time |

The test for whether you have found them all: **for each step, ask what you would do if you were the user and this went wrong.** Then check whether the flow contains that path.

## 4. The dominance of the happy path is a defect

When a flow contains one path and it is the happy one, the following defects are already present, whether or not they have been observed:

- **No empty state.** The first-time user sees a blank panel with no way forward. This is the single most commonly broken state in any interface.
- **No failure message.** The user retries, because nothing told them it failed.
- **No feedback while waiting.** The user clicks submit three times.
- **A success with no destination.** The task completed and the user does not know what to do next.
- **Back loses work.** The user presses back, the form is empty, and the submission happened twice or zero times.
- **The unauthorized path is undefined.** It either works (a security defect) or 500s (an information leak).

Every one of those is found by walking the path on paper for ten minutes. Every one of them costs a bug report, a support message, or a security finding if it is not.

## 5. The state at each step

For each step, write the state table. This is the input to the component design and to the test cases.

```markdown
### Step: Project list (/projects)

| State | What the user sees | Action available |
|---|---|---|
| Loading | Skeleton rows matching the populated layout | None — the list is not interactive |
| Empty | Illustration-free empty state: "No projects yet", primary action "Create project" | Create project; Import (disabled, tooltip "coming soon") |
| Populated | Rows with name, member count, updated date; count in the header | Open, create, search (if ≥ 50) |
| No results | "No projects match 'xyz'" with a Clear action | Clear search |
| Error | Inline notice with a Retry action; the previous list retained if there was one | Retry |
```

Note what the state table forces:

- **The empty state is designed**, not absent — the row exists in the table, so it must be built.
- **Disabled controls have a stated reason.** A greyed-out button with no explanation is a dead end (`skills/design/references/interaction-design.md` §3).
- **The error state has a recovery action.** An error with no retry is a dead end.
- **The skeleton matches the populated layout**, so the page does not shift when data arrives.

## 6. The decisions the user makes at each step

Every step that asks the user to decide something must supply the information to decide it. Missing information produces guessed input, and guessed input is a data-quality problem that surfaces much later.

| Decision the user faces | Information required | If it is missing |
|---|---|---|
| Which project should this be filed under? | Recent projects, and the current context if any | The user picks the wrong one |
| Invite as owner or member? | What each role can do, in one line each | Every invite is owner |
| Delete or archive? | What each means for other members | Irreversible action taken by accident |
| Which export format? | What they intend to do with it | A support conversation |
| Should this notify anyone? | Who, and how often | Silence, or spam |

**Minimise the number of decisions.** Each one is a place to get stuck. A step requiring three decisions usually has two of them answerable from context the system already holds.

## 7. The "what happens next" obligation

The commonest source of duplicate submissions and abandoned tasks is a completed action with no visible outcome and no visible next step.

For every action in the flow, answer three questions in writing:

1. **Does the user know it succeeded?** A message, a state change, or a navigation — visible, not inferred.
2. **Can they undo it, and is that discoverable?** Not every action needs undo; every destructive one needs a stated consequence before it is taken.
3. **What is the next reasonable action, and is it reachable from here?** If the answer is "they will find it", the flow is incomplete.

Two specific obligations:

- **After a submit, the submit control becomes unavailable until the result is known.** Otherwise the user creates two records.
- **After a successful create, the user is taken to the thing they created.** Returning them to an unchanged list makes them wonder whether it worked.

## 8. From flow to acceptance criteria

The flow is the acceptance criteria. Each path, each state, and each decision becomes a checkable sentence, and every one of them is executed at Stage 7.

| Flow element | Acceptance condition |
|---|---|
| Happy path, step 3 | "Given a signed-in member with no projects, when they submit the create form with a valid name, the project appears in their list and they are taken to it" |
| Empty state | "Given a new user, the projects page renders the designed empty state with a working primary action" |
| Loading state | "Given a slow connection, the projects page renders skeleton rows and no layout shift occurs when data arrives" |
| Error path | "Given a 409 on create, the form shows the specific conflict and preserves the typed name" |
| Terminal path | "Given a user who is not a member, the project page returns 404 and renders no project data" |
| Boundary | "Given a project name of 120 characters, the list row truncates with an ellipsis and the detail page renders the full name" |
| Repeat action | "Given a double-submit on create, exactly one project is created" |
| Mobile | "Given a 390×844 viewport, the create flow completes without horizontal scrolling" |

Four rules for turning a flow step into a condition (`requirements-analysis.md` §6):

1. Name the **starting state** — "given...".
2. Name the **action** — "when...".
3. Name the **observable result** — "then...".
4. Make sure a person who has never seen the code could determine pass or fail.

A flow that cannot produce acceptance conditions was not walked properly.

## 9. Worked flow — the primary application path

The flow below is the spine of a substantial application, and it is the one to walk first. Walk it before any screen is designed.

```mermaid
flowchart TD
    L[Landing] --> A{Signed in?}
    A -- no --> S{Has an account?}
    S -- no --> SU[Sign Up]
    S -- yes --> SI[Sign In]
    SU --> SI
    SU --> OB[Onboarding]
    SI --> OB
    OB --> D[Dashboard]
    OB --> P[Projects]
    D --> P
    P --> PD[Project Details]
    P --> NP[New Project]
    NP --> PD
    PD --> TM[Team Management]
    PD --> ST[Settings]
    D --> ST
    D --> N[Notifications]
    ST --> N
    N --> PD
    TM --> PD
    ST --> D
    PD --> P
```

**What this diagram shows:** nine destinations and the transitions between them. Every arrow is a transition that needs a design, a state, and a verification step. Nothing in it is a screen — screens are what each node turns into once its state table exists.

**Walking it, and what each node must define:**

| Node | Empty / first-visit state | The decision the user makes | What happens next |
|---|---|---|---|
| **Landing** | Not applicable — it is a marketing surface | Whether to start, and which of two CTAs | Sign Up or Sign In; both preserve the return path |
| **Sign Up / Sign In** | Empty form; the error state for a wrong password, an unknown email, and an expired link | Which method to use | Onboarding on first sign-in, Dashboard on every later one |
| **Onboarding** | The first-run state; skipped entirely on the second visit | What to call their first project, or to skip | Dashboard or Projects — never back to Onboarding |
| **Dashboard** | A new user's dashboard is empty; it must not look like a broken popular one | Nothing — it is a starting point | Projects, or the most recent project |
| **Projects** | The designed empty state with a working primary action | Which project to open | Project Details |
| **Project Details** | A new project has no activity and one member | Whether to invite, rename, or archive | Team Management, Settings, or back to Projects |
| **Team Management** | "No one else has access yet", with the invite CTA | Invite, and at what role | Project Details; the invitee's pending state must be visible |
| **Settings** | Defaults, all visible | Which preference to change | Save confirmation, and a state that survives reload |
| **Notifications** | "No notifications yet" — an inbox with zero items | Whether to act on one, or mark it read | The project the notification refers to |

Two things this walk finds immediately, and that screen-first design does not:

- **Onboarding must be skippable and must not reappear.** Without that requirement written, the second visit is a broken flow.
- **An empty Dashboard is the first screen a new user sees.** If it is designed as a populated view, the first-run experience is a blank page.

**Every arrow is a test.** Nineteen arrows means nineteen acceptance conditions, plus the empty, loading, error, and repeat states for each of the nine nodes. That is the real size of the work, and it is visible before any of it is built.

## 10. Related documents

| Document | Relationship |
|---|---|
| `skills/design/references/interaction-design.md` | Affordances, navigation, and the task-not-component rule this flow feeds into |
| `references/requirements-analysis.md` §6 | How a condition becomes checkable |
| `references/mvp-scoping.md` §5 | Walking the critical path that the vertical slice must support |
| `references/technical-planning.md` | Turning the walked flow into ordered steps with verification |
| `references/shipping-standards.md` | The states that must be rendered as evidence at Stage 7 |
| `RULEBOOK/DELIVERY-STANDARDS.md` §4 | The states a visual evidence capture must cover |

## Failure modes

- **One flow, one path**, and the happy one at that.
- **No empty state** on the first screen a new user sees.
- **No error state**, or an error with no recovery action.
- **A submit control that stays enabled** until it is clicked three times.
- **A success with no destination**, leaving the user to guess whether it worked.
- **A flow written in the system's nouns** — endpoints and tables instead of the user's verbs.
- **A step whose decision requires information the screen does not show.**
- **Back that loses work** and produces a duplicate or a lost submission.
- **A dead end at the boundary of the MVP**, never designed.
- **Screens designed before the flow**, then re-laid-out when the flow surfaces a missing state.
- **A flow that produces no acceptance conditions** — which means it was not really walked.