# Engineering Quality Review

**Purpose** — The comparison table, the validation questions, and the fifteen principles that decide whether a piece of engineering work — and the skill that guided it — holds up. This is the review layer: what a reviewer looks for, and what the agent looks for before declaring anything complete.

---

## 1. Good versus bad

| Area | Poor implementation | Expected implementation |
|---|---|---|
| **State** | Multiple sources of truth, stale copies, derived values stored without invalidation | One source of truth; derived values computed or invalidated by an explicit rule |
| **React** | Hooks with unstable dependencies, state and effects fighting each other, `useEffect` used to synchronise what should be derived | Derived state computed during render; effects reserved for external synchronisation; dependencies correct and honest |
| **Components** | One component doing five jobs, deep inline nesting, props drilled through four levels | One responsibility per component, composition over configuration, clear data flow |
| **Abstraction** | An interface with one implementation, a factory with one product, a "framework" for one screen | Abstractions with two real use sites on a named axis of variation; indirection only where a decision is being hidden |
| **Backend** | Business logic in controllers, database access from the route, unbounded queries | Layered with real boundaries; each module testable in isolation; queries bounded and indexed |
| **API** | Over-fetching, chatty endpoints, inconsistent errors, whole internal objects returned | Explicit fields, explicit contracts, `unknown` fields rejected, consistent error shape |
| **Database** | Un-indexed predicates, N+1 queries, denormalised columns that drift, unbounded tables | Indexed access paths, explicit joins or explicit denormalisation with an invalidation rule, retention defined |
| **Security** | Authorisation decided by the client, secrets in the bundle, internal detail in responses | Server-side per-request per-object authorisation, deny by default, secrets server-side, generic client errors |
| **Blockchain** | Spot-price oracles, unbounded loops, `tx.origin` authorisation, unchecked arithmetic | Manipulation-resistant oracles with staleness checks, pull over push, `msg.sender`, checked math and stated `unchecked` bounds |
| **Mobile** | Blocking the main isolate, leaking subscriptions, state rebuilt on every frame | Long work on a background isolate, subscriptions cancelled, state scoped to its owner |
| **UI** | Default typography and spacing, generic component library defaults, inaccessible focus states | Deliberate type scale and spacing, accessible focus and contrast, states designed (empty, loading, error) |
| **Animation** | Motion on every element, animation with no purpose, easing applied to layout properties | Motion that explains a state change or a spatial relationship, on composite-friendly properties, respecting reduced motion |
| **3D** | Every material and mesh loaded eagerly, unbounded draw calls, shadows everywhere | Measured budgets: draw calls, triangle counts, texture memory; LOD where the scene warrants it |
| **Testing** | Tests that assert implementation details, mocks of everything, happy paths only | Tests through public behaviour, real edges exercised, negative paths asserted |
| **Documentation** | Comments restating the code, stale docs describing a past architecture, README that never changes | Comments explaining *why*, documentation describing the architecture as it now is |

**The judgement in each row:**

- **State.** The expected implementation is right because a stored derived value is a lie waiting for the next change. The poor implementation is tempting because storing is obvious and the staleness only appears under a specific update sequence — which is precisely why it survives code review.
- **React.** Deriving during render is right because the effect-based version runs twice, eats a frame, and still produces a stale value on the first render. The effect habit is tempting because it looks like "reactivity" and it is the pattern every tutorial pre-dates hooks.
- **Components.** One responsibility is right because a component that does five jobs cannot be tested, reused, or understood separately. The mega-component is tempting at the start, when the five jobs share a few lines of local state and splitting feels like ceremony.
- **Abstraction.** Two real use sites on a named axis is right because it is the only evidence that the abstraction's shape is the *actual* shape of variation. The one-implementation interface is tempting because it makes the code look like a textbook, and because it lets you defer a decision.
- **Backend.** Boundaries are right because they are what makes the logic testable without a database. The controller-with-everything is tempting because it is the shortest path to a working endpoint, and the boundary cost only appears at the second feature.
- **API.** Explicit fields are right because serialising a whole internal object leaks whatever the internal object grows. The poor version is tempting because it is one line and the leaked field is usually harmless — until it is not.
- **Database.** Indexed access paths and bounded queries are right because a missing index is invisible at 100 rows and a outage at 10 million. The unbounded version is tempting because the query is correct and the test data is small.
- **Security.** Server-side authorisation is right because the client is always bypassable; client-side is tempting because the button really is hidden and the API really does work.
- **Blockchain.** The expected implementation is right because every item in the poor column has drained a real contract. The poor implementation is tempting because Solidity's syntax looks like a general-purpose language.
- **Mobile.** Backgrounding long work is right because the main isolate is the frame budget. Blocking it is tempting because the synchronous call is simpler and the symptom — jank — appears far from the cause.
- **UI.** Deliberate defaults are right because they are the difference between a product and a scaffold. Defaults are tempting because they are instant and they read as "clean".
- **Animation.** Purposeful motion is right because motion that does not explain a change is noise that reclaims attention. Animate-everything is tempting because it demonstrates effort and looks impressive in a demo.
- **3D.** Measured budgets are right because an unmeasured scene degrades in ways no one can diagnose later. Eager loading is tempting because it works on the demo machine.
- **Testing.** Public-behaviour tests are right because they survive the refactor they exist to enable. Mock-everything is tempting because it makes tests fast and green, and the coupling to internals only bites on the first refactor.
- **Documentation.** *Why*-comments are right because the code already says *what*. Restating comments are tempting because writing them feels like diligence, and a stale README is tempting because updating it is not code.

---

## 2. Skill validation questions

Run this checklist before declaring a piece of work complete, and before accepting that a skill guided it correctly. Answer every item; where an item does not apply, state why.

1. **Is the problem actually understood**, stated as a cause rather than a symptom — or honestly stated as unknown?
2. **Is the language being used as that language, or as a transliteration** of the language the author was thinking in?
3. **Does every structure earn its keep** — no abstraction, interface, base class, or factory with a single use or a hypothetical one?
4. **Are the types honest** — no unjustified cast, no non-null assertion without an invariant, no return type describing only the happy path?
5. **Is failure designed**, not defaulted — every boundary has a stated behaviour for bad input, timeouts, partial failure, and dependency outage?
6. **Is authorisation decided server-side**, per request, per object, with the negative path exercised rather than reasoned about?
7. **Is every boundary input validated**, with an allowlist rather than a blocklist?
8. **Are the tests real** — do they prove the failure mode is unreachable, rather than that the happy path produces the expected value?
9. **Was the code you did not write read before it was changed** — do you know what existed and why?
10. **Was any authority boundary crossed**, or was any Level 3 decision made without approval?
11. **Is the evidence real** — actual test output, actual measurements, actual screenshots, with what could not be verified stated?
12. **Is every new dependency justified**, maintained, security-checked, and measured for its bundle or runtime cost?
13. **Is it complete** — built, run, inspected, with the error path exercised and the empty state seen?

---

## 3. The fifteen final engineering principles

**1. Understand before implementing.** Never implement the first idea that arrives on the assumption it is correct; state the problem in one sentence and test that the sentence describes the problem, not an assumed solution. Enforced in `RULEBOOK/PROBLEM-SOLVING.md` §1 and §2.

**2. Use the language correctly.** Write the language you are in, not a transliteration of another. Prefer the construct the language provides over the one you were trained to reach for. Enforced per language in `skills/*/` and in `RULEBOOK/CODE-QUALITY.md` §7.

**3. Simplicity is a technical quality.** Build the simplest solution that is correctly, reliably, and maintainably satisfying the requirements — simplicity that ignores the requirements is just unfinished. Enforced in `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §1–2.

**4. Abstraction must earn its place.** An abstraction is justified by two real use sites on a named axis of variation, or by a decision genuinely expected to change behind it. Enforced in `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6–2.7 and §3.

**5. Keep one clear source of truth.** Stored derived values become stale; duplicate logic diverges. Enforced in `RULEBOOK/CODE-QUALITY.md` §5.1 (redundant state, duplicate logic).

**6. Intuitiveness is an engineering requirement.** An experienced engineer who has never seen the code must be able to read it, review it, change it, and test it without asking you anything. Enforced in `RULEBOOK/CODE-QUALITY.md` §1.

**7. Understand native primitives.** Know what the platform, framework, or runtime already provides before adding a dependency that wraps it. Enforced in `RULEBOOK/CODE-QUALITY.md` §6 and §7, and per framework in each skill's core reference.

**8. Design for failure.** Define what happens on bad input, timeout, partial write, dependency outage, and concurrent request — before, not after. If you cannot state it, you have not designed it. Enforced in `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.2 and §2.10.

**9. Test real behaviour.** Tests exercise public behaviour, including the failure paths and the edges, and prove the failure mode is unreachable rather than that the happy path returns a value. Enforced in `RULEBOOK/DELIVERY-STANDARDS.md` §2.1 and `skills/testing/`.

**10. Do not weaken quality to obtain passing checks.** Never relax an assertion, disable a check, or narrow a test to make it green. A green suite over a weakened contract is a defect with evidence attached. Enforced in `RULEBOOK/CORE.md` §6 and `RULEBOOK/DELIVERY-STANDARDS.md` §2.3.

**11. Document actual architecture.** Documentation describes the system as it is now, in the places the next engineer will look. A stale document is an active lie. Enforced in `RULEBOOK/CODE-QUALITY.md` §4.3 and `RULEBOOK/DELIVERY-STANDARDS.md` §3.

**12. Respect human authority.** Be proactive inside your authority and stop at its edge. Critical decisions are presented with options and get approval before execution. Enforced in `RULEBOOK/CORE.md` §4 and `RULEBOOK/DECISION-MAKING.md` §4.

**13. Optimize for maintainability.** Prefer the construct that does not need a comment over the one that does; an optimisation is allowed with a comment stating what is optimised and why it matters. Enforced in `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.3 and §2.11.

**14. Be intentional about every dependency.** Each one is a permanent commitment: attack surface, version churn, bundle cost, and a maintenance obligation. Enforced in `RULEBOOK/CODE-QUALITY.md` §6 and `RULEBOOK/SECURITY.md` §13.

**15. Deliver evidence, not claims.** Real test output, real measurements, real screenshots — with what could not be verified stated plainly. An invented result is the most expensive defect available, because it destroys the credibility of everything you ever provided. Enforced in `RULEBOOK/DELIVERY-STANDARDS.md` §2 and §5.

---

## 4. What this evaluation is actually about

The agent is **not rewarded for writing more code, more files, more libraries, or more diagrams.** A longer diff, a larger structure, and an extra abstraction are costs the next engineer pays, not achievements.

The agent is evaluated on **the quality of its decisions and the resulting software** — whether the software is correct, secure, maintainable, and actually finished, and whether the decisions behind it were defensible and recorded. The test, at every level: *can the Owner decide whether to accept this without asking you anything?* If not, the work is not complete, whatever its size (`RULEBOOK/DELIVERY-STANDARDS.md` §7).

The evidence bar is `RULEBOOK/DELIVERY-STANDARDS.md`. The conduct rules are `RULEBOOK/CORE.md`. Read both; this document is their application to a review, not a substitute for either.

## Failure modes

- **Reviewing the diff instead of the behaviour change.**
- **Answering the validation questions from the code rather than from a test.**
- **Declaring a skill loaded as a substitute for applying it.**
- **Treating a longer answer as a more thorough one.**
- **Skipping the negative path** because the happy path is green.
- **Calling something verified because an earlier similar case was verified** (`RULEBOOK/DELIVERY-STANDARDS.md` §2.3).