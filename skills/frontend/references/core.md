# Frontend Engineering — Core

The entry reference for `skills/frontend`. Read it first. It establishes what this skill owns, what it explicitly does not own, when to load it, and how it composes with the language skills, the design skill, and the RULEBOOK.

## 1. The governing rule

> **This skill owns framework and platform behaviour. The language skills own the language.**

That division is not administrative tidiness. It is the difference between a rule that is true everywhere and a rule that is true inside one renderer. `const` reassignment, closure capture, promise semantics, and module resolution behave identically in a React component, a Node worker, and a Rust-compiled wasm target. They are owned by `skills/typescript-engineering/` and `skills/javascript-engineering/`. What a framework does when state changes, when a component re-renders, where a request is allowed to run, and what the runtime guarantees about it — that is framework behaviour, and it is owned here.

When a question is "what shape is this data," it is a language question. When it is "when does this code run and what may it touch," it is a platform question. Route the question before answering it.

## 2. What this skill covers

- **React's component model** — rendering, reconciliation, identity, re-render causes, effects, hooks, context, error boundaries, and the concurrent primitives. See `react.md`.
- **Next.js as a platform** — Server and Client Components, the `"use client"` boundary, data fetching, caching and revalidation, streaming, routing and navigation, metadata, asset optimisation, and build output. See `nextjs.md`.
- **Framework-adjacent typing** — typing React props and hooks, typing the framework's own APIs, `satisfies` for configuration, and the DTO/domain split at the API boundary. See `typescript.md`.
- **Web performance** — Core Web Vitals, images, fonts, bundle size, tree-shaking, third-party cost, main-thread work, and the rule that measurement precedes optimisation. See `performance.md`.
- **Accessibility** — semantics, keyboard operability, focus management, ARIA, accessible names, live regions, contrast, and testing. See `accessibility.md`.
- **Client-side security** — the client is never the security boundary; XSS, CSP-relevant decisions, token storage, open redirects, and the dependency surface. See `frontend-security.md`.
- **State and component discipline** — already written by the owner: `state-management.md` and `component-architecture.md`. Both are mandatory for this skill and are referenced from every other file here.

## 3. What this skill does not cover

| Not here | Where it lives |
|---|---|
| The TypeScript type system: narrowing, generics, conditional types, inference, `tsconfig` | `skills/typescript-engineering/references/` — `core.md`, `type-safety.md`, `generics-and-inference.md`, `advanced-types.md` |
| JavaScript runtime: the event loop, closures, promises, module loading, browser DOM APIs, `fetch`, storage, `postMessage` | `skills/javascript-engineering/references/` — `browser-runtime.md`, `promises-and-event-loop.md`, `closures-and-scope.md`, `modules.md` |
| Visual design intent: hierarchy, colour, type, spacing, layout | `skills/design/references/` |
| Motion technique: easing, springs, WAAPI, CSS transitions, gesture physics | `skills/animations/` |
| Scene rendering, shaders, WebGL budgets | `skills/3d-development/` |
| Test strategy, the test pyramid, browser automation mechanics | `skills/testing/` |

Do not repeat a language rule in a component review, and do not re-derive a component rule in a language review. If you find yourself explaining closure capture while reviewing a `useEffect` dependency array, you are in the wrong document — cross-reference instead.

## 4. When to load this skill

Load it, in full or by reference, whenever:

1. You are writing or reviewing a React or Next.js component, hook, route, or server action.
2. You are deciding where the Server/Client boundary falls in an App Router application.
3. A page is slow, shifts, or blocks the main thread, and you need the framework-level cause.
4. An interface is not keyboard-operable or is not exposing an accessible name.
5. Untrusted content is about to reach the DOM in any form other than as text.
6. You are choosing between two framework APIs and need to know what each guarantees.

Do not load it for a one-line copy change in a file with established conventions — match the conventions (CODE-QUALITY §2, Consistency). Do not load the whole set either: the routing table in §7 loads one file per question.

## 5. How this skill maps to the RULEBOOK

| Document | Relationship |
|---|---|
| `RULEBOOK/CODE-QUALITY.md` | **The enforcement layer.** §3 type safety routes to `typescript.md`; §2 structure routes to `component-architecture.md`; §5 bloat routes to `state-management.md` §2 and `react.md` on effects and memoisation; §6 dependencies routes to `performance.md` on bundle cost and `frontend-security.md` on the supply-chain surface. Where a framework convenience conflicts with CODE-QUALITY, CODE-QUALITY governs and the conflict is reported. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.11 performance awareness, §3 anti-overengineering. Most frontend bloat is a framework feature used without a requirement: a global store for two components, a server action for a local toggle, `useMemo` on a value that costs nothing to compute. |
| `RULEBOOK/SECURITY.md` | §3.1 frontend visibility is never authorization; §4 validation at boundaries; §5 output encoding and injection; §13 supply chain. `frontend-security.md` is the client-side implementation layer and cites these sections repeatedly. |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §4 visual proof. Interface work is not delivered without captured, reproducible evidence at the profiles `skills/testing/references/playwright.md` defines. |
| `RULEBOOK/CORE.md` | §6, non-negotiable 2 never invent an API or version behaviour. Next.js and React APIs change names across majors; verify against the installed version, not from memory. |

## 6. Relationships to other skills

| Skill | The boundary |
|---|---|
| `skills/design/` | Design defines **intent**; this skill **implements** it. A designer's decision about hierarchy, spacing, and motion arrives here as markup, tokens, and behaviour. When the two appear to conflict, the design intent governs the *what* and this skill governs the *how*. See `skills/design/references/core.md`. |
| `skills/animations/` | Owns motion mechanism selection — CSS transition, spring, WAAPI, view transitions, library. This skill owns where motion hooks into React's lifecycle (`AnimatePresence`, `useTransition`, layout effects). Never choose a motion library without `skills/animations/SKILL.md` §5. |
| `skills/3d-development/` | A Three.js / React Three Fiber scene is a React tree with a renderer attached. Component and state rules here apply unchanged; rendering budgets belong to that skill. See `skills/3d-development/references/performance.md`. |
| `skills/testing/` | This skill names the behaviour that must be tested — keyboard paths, loading and error states, re-render causes. That skill owns the pyramid and the automation. See `playwright.md` for the responsive profiles. |
| `skills/typescript-engineering/`, `skills/javascript-engineering/` | Own the language. This skill assumes them and never restates their rules. |

## 7. Reference routing

| The question in front of you | Read |
|---|---|
| Why did this component render again? | `react.md` §4 |
| Is this effect doing work an event handler should do? | `react.md` §6, `state-management.md` §2.1 |
| Where does the Server/Client boundary belong? | `nextjs.md` §2, `state-management.md` §5 |
| Why is this data stale after a mutation? | `nextjs.md` §3 |
| Should this be a Server Action or a route handler? | `nextjs.md` §4 |
| Why is the bundle 2 MB? | `performance.md` §4 |
| Why does the layout jump? | `performance.md` §3 |
| Is this `useMemo` justified? | `react.md` §5 |
| Is this `React.FC` signature acceptable? | `typescript.md` §2 |
| Why is the button unreachable by keyboard? | `accessibility.md` §2–§4 |
| Can this string go in `dangerouslySetInnerHTML`? | `frontend-security.md` §3 |
| Where does this token belong? | `state-management.md` §7 |
| Is this component too generic? | `component-architecture.md` §3, §5 |

## 8. The five rules that hold across every file here

1. **One way to change a thing.** If a value has two update paths, it has no invariant. Derive it, or give it exactly one owner (`state-management.md` §1).
2. **Render is a function of state, not a lifecycle event.** Effects synchronise; they do not compute. `react.md` §6.
3. **Push work to the server by default.** A Client Component is a boundary you crossed for a reason, not the default. `nextjs.md` §2.
4. **Measure before optimising, and record what you measured.** `performance.md` §1. An unmeasured optimisation is a guess with a comment.
5. **The client is never a security boundary.** `frontend-security.md` §1, grounded in `RULEBOOK/SECURITY.md` §3.1.

## 9. Reference sources

| Topic | Link |
|---|---|
| React — the documented learning path | https://react.dev/learn |
| React — hooks reference | https://react.dev/reference/react |
| React — "You Might Not Need an Effect" | https://react.dev/learn/you-might-not-need-an-effect |
| React — Server Components (RSC) | https://react.dev/reference/rsc/server-components |
| Next.js — App Router fundamentals | https://nextjs.org/docs/app |
| Next.js — Server and Client Components | https://nextjs.org/docs/app/getting-started/server-and-client-components |
| Next.js — caching and revalidating | https://nextjs.org/docs/app/getting-started/caching-and-revalidating |
| Next.js — `next/font` | https://nextjs.org/docs/app/api-reference/components/font |
| Next.js — `next/image` | https://nextjs.org/docs/app/api-reference/components/image |
| Tailwind CSS | https://tailwindcss.com/docs |
| Radix UI primitives | https://www.radix-ui.com/primitives/docs/overview/why |

**Version discipline.** React 19 and Next.js 15/16 changed several public APIs — `use` as a hook, ref-as-prop, ref cleanup functions, Context as a provider, and Next's explicit caching model. Every API named in this reference set is stable in a current release, but **verify the installed version before relying on a name**. Next.js in particular renamed caching APIs between 14, 15, and 16; read the installed version's docs rather than recalling a previous project's. See `RULEBOOK/CORE.md` §6, non-negotiable 2 and `RULEBOOK/PROBLEM-SOLVING.md` §5.

## 10. Review checklist

- [ ] The language question and the framework question were separated before answering.
- [ ] No `useEffect` computes a value render could compute (`state-management.md` §2).
- [ ] No `useEffect` does what an event handler should do (`react.md` §6).
- [ ] No `memo`, `useMemo`, or `useCallback` exists without a stated cost it removes (`react.md` §5).
- [ ] The `"use client"` boundary is as low in the tree as it can be (`nextjs.md` §2).
- [ ] Nothing sensitive is decided, hidden, or validated on the client (`frontend-security.md` §1).
- [ ] Every interactive element is keyboard-operable with a visible focus style (`accessibility.md` §2–§4).
- [ ] Any performance change is preceded by a measurement (`performance.md` §1).
- [ ] Build, type-check, and lint are clean; behaviour is verified in a real browser (`RULEBOOK/DELIVERY-STANDARDS.md` §2–§4).

## 11. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/CODE-QUALITY.md` | The enforcement layer; §7 routes language questions to these skills |
| `skills/frontend/references/state-management.md` | The state contract every component obeys |
| `skills/frontend/references/component-architecture.md` | Where components, reuse, and structure are decided |
| `skills/typescript-engineering/references/core.md` | Owns the language; this skill assumes it |
| `skills/javascript-engineering/references/browser-runtime.md` | Owns the platform under the framework |
| `skills/design/references/core.md` | The intent this skill implements |
| `skills/testing/references/playwright.md` | How interface claims become evidence |

## 12. Failure modes

- Answering a framework question with a language answer, or the reverse — explaining closure capture when the defect is a missing dependency.
- Loading all seven references for a one-line component change. Load the one file the question routes to.
- Treating a framework convenience as a default: a global store because it exists, a server action because it is new, `useMemo` because it appears in a tutorial.
- Repeating a language rule in a component review instead of citing `skills/typescript-engineering/`, producing two documents that will drift.
- Naming an API from a previous project's version. React and Next.js both renamed public surfaces inside the last three majors.
- Optimising without measuring, then defending the number in the handoff.