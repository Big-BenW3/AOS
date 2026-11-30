# Technology Selection

**Purpose** — Establish how a technology, language, framework, or significant dependency is chosen, and prevent the two most common selection failures: choosing by fashion, and accumulating infrastructure without a requirement.

**Precedence** — This reference implements `RULEBOOK/DECISION-MAKING.md` and `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2–3 for the specific act of picking a stack. It may not widen the authority levels those documents define.

---

## 1. The evaluation matrix

Read this as **an evaluation matrix, not a mandate.** It is a starting point for a search, not a decision. Nothing here obliges a React project to become Next.js or a Flutter project to choose the listed tool; the point is that these are the options worth *evaluating* when a requirement in the left column is actual.

| Project requirement | Technologies to evaluate | Read this as |
|---|---|---|
| Web frontend | TypeScript, React, Next.js | TypeScript first — a JavaScript web frontend is a choice to forgo static checking. React for component composition. Next.js only when server rendering, routing conventions, or its build pipeline solve a stated problem. |
| Cross-platform mobile | React Native, Expo, Flutter | React Native/Expo when the team already ships TypeScript web. Flutter when the required fidelity, performance, or platform behaviour is worth a second language (`skills/dart-engineering/`). Evaluate — do not default by habit. |
| Node backend | TypeScript, Node.js, NestJS, Fastify | Node + Fastify for a lean HTTP service. NestJS only when its DI/decorator structure maps to a real team-size or modularity requirement, not as a default. |
| Python backend | Python, FastAPI, Django | FastAPI for an async API surface with typed contracts. Django when its ORM, admin, batteries, and migration workflow are the reason you chose Python. |
| High-performance systems | Rust, Go, Java, C++ where appropriate | Go for operational simplicity and a fast build. Rust for memory safety and tight control at a cost in build time and team ramp-up. C++ only for a measured requirement no other language meets. |
| Solana programs | Rust, Anchor | Rust is mandatory; Anchor is an evaluated convenience that adds a dependency and a codegen step. Choose it deliberately (`skills/blockchain/references/anchor.md`). |
| EVM smart contracts | Solidity | The only realistic option. See `skills/solidity-engineering/` for how to write it correctly. |
| Database | PostgreSQL, Redis, appropriate alternatives | PostgreSQL is the default until a stated requirement says otherwise. Redis is a cache or a rate-limit counter, not a database and not a queue. |
| 3D web | Three.js, React Three Fiber | Three.js for a custom renderer. React Three Fiber when the scene composes with a React component tree and the reconciler removes more code than it adds. |
| Web animation | GSAP, Motion, Anime.js | See the animation selection table in §2. These overlap heavily; introducing more than one is usually a defect. |
| 3D games | Appropriate engine and rendering technologies | A game engine (e.g. a web-native or offline-native engine appropriate to the target) when the requirement is a game, not a scene. A 3D marketing site is not a game. |

## 2. Consideration list

Evaluate each dimension **to the extent it matters for this decision**. Most decisions need three or four; weighing all ten equally on a choice of HTTP client is ceremony (RULEBOOK/DECISION-MAKING.md §2).

| Consideration | The question |
|---|---|
| **Performance** | What is the cost on the paths that are actually hot, at the load that will actually occur? |
| **Team expertise** | Can this team build and operate this correctly, not just this agent? |
| **Ecosystem maturity** | Is it maintained? What is the security history? What is the hire/answer pool? |
| **Deployment** | Where does it run, who operates it, and what breaks when it does? |
| **Security** | What does it expose, and can its controls be verified? (SECURITY overrides everything.) |
| **Maintainability** | Can the next engineer understand, change, and test it? |
| **Development speed** | Faster to *first delivery*, or faster to *correct* — they are not the same. |
| **Platform support** | Does it meet the actual target platforms and versions? |
| **Existing repository constraints** | What is already in the repo, and what does a second stack cost permanently? |

The last row is the one most often skipped. An existing codebase has conventions that are worth more than a marginal improvement (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9).

## 3. The rule

> **A new language or framework must not be introduced without a meaningful reason.**

A meaningful reason is a named, current, concrete problem in *this* system that the new technology solves and the existing tools do not — stated in a sentence that survives scrutiny. "It is the modern approach", "it is what the industry is doing", and "it is what we used before" are not reasons (`RULEBOOK/DECISION-MAKING.md` §3).

A new language or core framework is a **Level 3 decision** requiring the Owner's explicit approval (CORE §4.2). The same applies to a new database engine, cloud provider, auth provider, or service boundary. A library choice inside an approved stack is Level 2: recommend, state the trade-offs, proceed, record it.

## 4. Worked example — animation libraries

Do not introduce GSAP, Anime.js, Motion, and Lottie into the same project just because they exist. They overlap substantially, and four animation libraries in one bundle is four dependency trees, four APIs to learn, four upgrade paths, and four places for a bug to hide.

Start from **what the animation actually is**, not from what the library can do.

| Need | Reach for | Why |
|---|---|---|
| A simple hover, focus, or open/close transition | CSS transitions / keyframes | No JavaScript, no dependency, no bundle cost, honours `prefers-reduced-motion` by default (`skills/animations/references/css-transitions.md`). |
| React component transitions, enter/exit, layout changes, shared-element | Motion (`motion.dev`) | Declarative, React-native, and handles the cases CSS cannot (exit animations, layout projection) (`skills/animations/references/framer-motion.md`). |
| Complex, coordinated, scrub-linked timelines across many elements | GSAP | Timeline control, scrubbing, and precise sequencing is what it is built for (`skills/animations/references/scroll-driven-animations.md`). |
| Lightweight, simple property animation with minimal API | Anime.js | A small API for simple property tweens. |
| Designer-created vector animations, exported from the design tool | Lottie | Plays the exported format; it is not a substitute for authored motion. |
| 3D scene animation | Three.js / React Three Fiber | A 2D animation library cannot animate a scene graph (`skills/3d-development/references/`). |

**These are starting points, not rigid rules.** The agent must evaluate the actual complexity, the integration cost, the bundle impact, and what the project already has. If the project already ships Motion and the requirement is a coordinated timeline, evaluate whether Motion's timeline features are sufficient before adding GSAP — a second animation library in an existing project requires a stronger reason than a first one.

**The rule:** prefer the smallest tool that covers the real requirement. A CSS transition used where it works is a decision to ship nothing.

## 5. Worked example — backend architecture

Do not add Redis, Kafka, microservices, several ORM layers, and multiple database systems without a justified requirement. Start from the actual data flow and the actual operational needs, and add infrastructure only where it earns its keep.

What each additional component actually provides:

| Component | What it provides | Add it when |
|---|---|---|
| **Redis as a cache** | A shared, sub-millisecond read for a repeated, expensive query | A measured, repeated, expensive read whose invalidation you can reason about (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3) |
| **Redis as a rate limiter** | Distributed counters with an expiry | The requirement is genuinely cross-instance limiting, not a single-process limit |
| **Kafka / a message bus** | Durable, multi-consumer, ordered event streaming | Multiple independent consumers need the same event stream, durably and at volume |
| **A queue / background jobs** | Work that must not block the caller | The work is genuinely asynchronous or the caller cannot tolerate the latency or failure |
| **Microservices** | Independent deployability, scaling, and failure isolation | A stated reason it cannot be a module — deployability, scaling profile, isolation of failure, or team ownership |
| **A second database** | A different access pattern or a different durability model | A measured requirement the current engine cannot meet |
| **Multiple ORM layers** | Nothing | Never. Raw SQL, one query layer, or one ORM |

**The procedure.** Write down the data flow first: what entities exist, who reads them, who writes them, at what rate, with what consistency requirement, and with what failure behaviour. Only then decide what infrastructure exists. An architecture diagram with a box you cannot fill with a requirement is a box to delete.

**A modular monolith** (`skills/system-design/references/modular-monoliths.md`) is the correct starting shape for the vast majority of systems. Graduating to services requires a stated reason, and the reason is rarely "the codebase got big" — it is "these two parts must deploy independently" or "these two parts fail independently" (`skills/system-design/references/microservices.md`).

## 6. Worked example — state management

Do not install Redux, Zustand, or several state libraries before establishing what the actual problem is.

| Requirement | Answer |
|---|---|
| Local component state | `useState` / local widget state. No library. |
| State shared by a parent and children | Lift it, or use context/`InheritedWidget` deliberately. |
| Server data (fetched, cached, invalidated) | A server-state library or a data-fetching hook, **not** a global client store |
| Genuinely global, client-owned, long-lived state | A store — but state first, library second |

**Simple local state does not require global state management.** **Server state does not automatically require a global client store.** Those are two of the most expensive mistakes available in frontend work: a Redux store holding API responses is a cache you wrote, must invalidate, and must debug, instead of using a tool built for exactly that.

Cross-reference `skills/frontend/references/state-management.md`. The procedure is: name the state, name who reads it and who writes it, name where it lives and how long it lives. Then pick the smallest mechanism that covers it. Most applications need one library; many need none.

## 7. Decision procedure for a significant dependency

Apply in order. Any "no" that cannot be justified ends the evaluation.

1. **Why is it needed?** Name the concrete problem in this system, today. Not a hypothetical.
2. **What problem does it solve** that the existing code, the framework, or the standard library cannot? Answer with a comparison, not a preference.
3. **Does the framework already provide it?** React, Next.js, Flutter, Django, and Rails in particular ship capabilities that are routinely re-added as dependencies.
4. **Is a native API sufficient?** `fetch` over a HTTP client; `Intl` over a formatting library; `crypto.subtle` over a hashing dependency.
5. **Is it maintained?** Last release, open-issue response time, and whether the maintainer has an active fork or a successor.
6. **Is it compatible** with the current framework, runtime, and build tooling, at the versions pinned here?
7. **What are the security implications?** Its history, its native/binary surface, what it can execute, and what it pulls in transitively. A new dependency is a permanent security commitment (`RULEBOOK/SECURITY.md` §13).
8. **What is the bundle or runtime impact?** Actual measured size, not the claim on the landing page.
9. **What are the alternatives?** At least one, compared on the dimensions that matter here — including "write it ourselves" (`RULEBOOK/CODE-QUALITY.md` §6).
10. **What does it cost to remove?** Reversibility is a criterion in its own right (`RULEBOOK/DECISION-MAKING.md` §2).

If the evaluation passes, record it (`RULEBOOK/DECISION-MAKING.md` §5) and pin the version. If it fails, write down what you did instead and why.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/DECISION-MAKING.md` | The authority levels, the evaluation dimensions, and the decision-record template this reference applies. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.6 reusability, §2.7 appropriate abstraction, §3 the anti-overengineering rules — the source of the prohibitions here. |
| `RULEBOOK/CORE.md` | §4 the three authority levels; §4.2 makes a new core technology a Level 3 decision. |
| `RULEBOOK/CODE-QUALITY.md` | §6 dependency discipline. |
| `RULEBOOK/SECURITY.md` | §13 dependencies and supply chain — overrides every selection preference. |
| `skills/system-design/references/modular-monoliths.md`, `microservices.md` | The backend architecture decision this reference points to rather than duplicates. |
| `skills/frontend/references/state-management.md` | The state-management models the worked example defers to. |
| `skills/dart-engineering/`, `skills/solidity-engineering/`, `skills/rust-engineering/` | Language-level standards for the matrix's language rows. |

## Failure modes

- **Choosing by fashion**, and then defending the choice after the fact.
- **Adding infrastructure to a diagram** before writing down a data flow.
- **A new language introduced for a greenfield subproject** that the existing team cannot maintain.
- **Four animation libraries, two state libraries, three database engines** in one project, each added "for one thing".
- **A global client store holding server cache.**
- **Dependency added for a native API** the platform already provides.
- **A second database** chosen before the first one has been measured.
- **A dependency's bundle impact taken from its README** rather than measured.
- **The existing codebase ignored** because a different stack would be "cleaner" (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9).
- **Making a Level 3 decision** — a new core technology — without presenting options and obtaining approval.