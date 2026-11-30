---
name: frontend
description: Use when building, changing, or reviewing web interfaces with React and Next.js — component architecture, state management, the Server/Client boundary, rendering and effects, performance and Core Web Vitals, accessibility, and client-side security. Also use when a page shifts, re-renders unexpectedly, is slow, is unreachable by keyboard, or when a component boundary or abstraction needs deciding.
---

# Frontend Engineering

## 1. Skill identity and objective

This skill owns **framework and platform behaviour**: what React does when state changes, when a component re-renders, where a request is allowed to run, and what the runtime guarantees about it.

The governing rule:

> **This skill owns framework and platform behaviour. The language skills own the language.**

That division is not administrative tidiness. `const` reassignment, closure capture, promise semantics, and module resolution behave identically in a React component, a Node worker, and a Rust-compiled wasm target — those belong to `skills/typescript-engineering/` and `skills/javascript-engineering/`. What a framework does with them belongs here. Route the question before answering it: "what shape is this data" is a language question; "when does this code run and what may it touch" is a platform question (`references/core.md` §1).

`RULEBOOK/CODE-QUALITY.md` is the enforcement layer for this skill: §3 type safety routes to `references/typescript.md`, §2 structure to `references/component-architecture.md`, §5 bloat to `references/state-management.md` §2 and `references/react.md` on effects and memoisation, §6 dependencies to `references/performance.md` and `references/frontend-security.md`. Where a framework convenience conflicts with CODE-QUALITY, CODE-QUALITY governs and the conflict is reported.

## 2. Activation conditions

Load this skill when the work involves any of:

- Writing or reviewing a React or Next.js component, hook, route, or server action.
- Deciding where the Server/Client boundary falls in an App Router application.
- A page that is slow, shifts, or blocks the main thread, where you need the framework-level cause.
- An interface that is not keyboard-operable or is not exposing an accessible name, or untrusted content about to reach the DOM in any form other than as text.
- Choosing between two framework APIs and needing to know what each guarantees, or any value that persists across renders (`references/state-management.md` is mandatory).

Do not load it for a one-line copy change in a file with established conventions — match the conventions. Do not load the whole set either: the routing table in `references/core.md` §7 loads one file per question.

## 3. Engineering principles

1. **One way to change a thing.** If a value has two update paths, it has no invariant. Derive it, or give it exactly one owner (`references/state-management.md` §1).
2. **Render is a function of state, not a lifecycle event.** Effects synchronise; they do not compute (`references/react.md` §6).
3. **Push work to the server by default.** A Client Component is a boundary you crossed for a reason, not the default (`references/nextjs.md` §2).
4. **Measure before optimising, and record what you measured.** An unmeasured optimisation is a guess with a comment (`references/performance.md` §1).
5. **The client is never a security boundary.** Nothing sensitive is decided, hidden, or validated on the client (`references/frontend-security.md` §1, `RULEBOOK/SECURITY.md` §3.1).
6. **Answer the four ownership questions before creating state** — who owns it, why does it change, how does it change, what does it affect — and never name an API from a previous project's version, because React and Next.js renamed public surfaces across their last majors (`references/state-management.md` §1, `RULEBOOK/CORE.md` §6, non-negotiable 2).

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Components and state | One responsibility each, abstraction extracted only at a real second call site; local, shared, server, URL, and form state each placed in its correct kind; derived values computed, never stored |
| Rendering and boundaries | No effect that computes and no effect that does an event handler's work; dependencies honest; the `"use client"` boundary as low in the tree as it can be; server data fetched on the server, in parallel |
| Data | Caching and revalidation explicit; loading and error boundaries defined; streaming where it shortens time to first byte |
| Performance | Core Web Vitals measured before and after; bundle budget stated; images and fonts optimised; long tasks broken up |
| Accessibility | Semantics first, keyboard operability with visible focus, managed focus in overlays, accessible names on every control, live regions where content announces itself |
| Security and typing | No dynamic code execution; no untrusted HTML without sanitisation; tokens not in `localStorage`; props typed without `React.FC`, against the installed version |

## 5. Decision-making guidance

The first decision is which kind of state this is.

| Symptom | Correct answer |
|---|---|
| A value computed from props or other state | A derived expression, not state. Storing it creates a second source of truth (`references/state-management.md` §2.1). |
| Server data mirrored into a store, or filter/tab/dialog state | Server state in a data layer with an invalidation rule — not app state with a synchronisation effect; URL state where it is shareable and restorable (`references/state-management.md` §3.1–§3.2). |
| Everything in one global store | Not until two components genuinely share it. A store for two components is a global reachable from two places. |
| `useMemo` on a computed value, or a `useEffect` that updates state on prop change | Not until you can name the cost the memo removes; the effect is an event handler or a derived value (`references/react.md` §5–§6). |
| A Server Action or a route handler | `references/nextjs.md` §4; a local toggle needs neither. A motion library is chosen in `skills/animations/SKILL.md` §5 — this skill owns where motion hooks into React's lifecycle, not which library. |
| An abstraction after one similar component | Not yet. A second real call site is the evidence (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6). |

Framework and platform choices inside an approved stack are Level 2. A change to what an existing user experiences, a security trade-off, or a new core dependency is Level 3 (`RULEBOOK/CORE.md` §4.2).

## 6. Native language/framework capabilities

- **React** — the component model, rendering and reconciliation, one-way data flow, re-render causes, `memo`/`useMemo`/`useCallback`, effects and the reasoning that governs them, refs, custom hooks, context and its re-render cost, error boundaries, concurrent features, Strict Mode (`references/react.md`).
- **Next.js** — the App Router mental model, Server and Client Components, data fetching, caching and revalidation, streaming and Suspense, route handlers vs server actions, routing and navigation, metadata, `next/image`, `next/font`, middleware, build output (`references/nextjs.md`).
- **Framework-adjacent typing and state** — typing components and hooks, typed event handlers, typing Next's own APIs, `satisfies` for configuration, the DTO/domain split at the API boundary (`references/typescript.md`); the ownership questions, what must not be state, server/URL/form state, `useReducer`, controlled vs uncontrolled (`references/state-management.md`).
- **Performance tooling** — Core Web Vitals, bundle analysis, tree-shaking, image and font loading, main-thread and long-task work (`references/performance.md`).
- **Accessibility mechanics** — the accessibility tree, ARIA and its first rule, accessible names, live regions, forms, contrast, testing (`references/accessibility.md`).
- **Client security** — XSS classes, CSP-relevant decisions, `postMessage` origin checks, token storage, open redirects, supply-chain surface (`references/frontend-security.md`).

## 7. Recommended implementation patterns

- **Derive, never duplicate.** A value with exactly one correct answer given its inputs is computed during render (`references/state-management.md` §2.1).
- **Keep the client boundary at the leaf.** Pass server data down into the smallest Client Component; the propagation cost of a boundary high in the tree is paid by every child (`references/nextjs.md` §2).
- **Fetch on the server, in parallel.** Data fetching belongs in server components and route loaders, not in a `useEffect` that runs after the tree has already rendered empty (`references/nextjs.md` §3).
- **Effects for synchronisation only, and memoise with a stated cost.** Subscriptions, timers, and imperative DOM work — never for computing values or replacing event handlers (`references/react.md` §6); if you cannot say what a memo prevents, delete it.
- **Role and accessible-name locators in tests**, and error boundaries around every route that can fail (`references/react.md` §10`, `skills/testing/references/playwright.md` §7).
- **Designed loading, empty, and error states** for every view, because they are the states users hit first (`RULEBOOK/DELIVERY-STANDARDS.md` §4.2).

## 8. Anti-patterns

- **State stored so it can be synchronised by an effect** — two sources of truth that must agree on every render (see the worked case in §9), and an effect doing an event handler's work:

```tsx
useEffect(() => {
  if (isSubmitted) api.post("/orders", values);
}, [isSubmitted, values]);
```

- **Client-side authorization** — the route is guarded in the router and the API trusts it:

```tsx
// Bad: the client decides. The server must authorize per request, per object.
if (!user.roles.includes("admin")) return <Navigate to="/login" />;
```

- **Untrusted HTML and tokens in web storage**:

```tsx
// Bad: dynamic code execution and a token in localStorage are both reachable
<div dangerouslySetInnerHTML={{ __html: userBio }} />
localStorage.setItem("session", token);   // XSS reads this
```

- **`React.FC`, a boolean-prop explosion** instead of a discriminated union, an abstraction extracted after one similar component, `useMemo` because a tutorial did, and a screenshot as the only test of an interactive flow (`references/typescript.md` §2)).

## 9. Good and bad examples

### Bad — derived state in an effect, boundary high in the tree, untyped props

```tsx
"use client";                                       // the whole page is a Client Component

export default function ProjectPage({ params }: any) {   // no params type
  const [projects, setProjects] = useState<Project[] | null>(null);
  const [total, setTotal] = useState(0);               // derived, stored

  useEffect(() => { api.getProjects().then(setProjects); }, []);      // fetch after render
  useEffect(() => { setTotal(projects?.length ?? 0); }, [projects]); // derived, again

  return <div>{total} projects</div>;
}
```

### Good — server-rendered shell, derived during render, typed, boundary at the leaf

```tsx
import { ProjectList } from "./project-list";

type PageProps = { params: { workspaceId: string } };

// Server Component: the boundary stays at the leaf, data is fetched on the server
export default async function ProjectPage({ params }: PageProps) {
  const projects = await getProjects(params.workspaceId);   // awaited on the server

  return (
    <main>
      <h1>{projects.length} projects</h1>                  {/* derived, never stored */}
      <ProjectList projects={projects} />                   {/* the only Client boundary */}
    </main>
  );
}
```

```tsx
"use client";                                              // the leaf that needs interactivity
type ProjectListProps = { projects: readonly Project[] };

export function ProjectList({ projects }: ProjectListProps) {
  const [filter, setFilter] = useState("");                // URL state if it must be shareable
  const shown = projects.filter((p) => p.name.includes(filter));   // derived during render
  return <ul>{shown.map((p) => <ProjectRow key={p.id} project={p} />)}</ul>;
}
```

No effect computes, no effect fetches, the derived value has one owner, and the client boundary is the list rather than the page (`references/nextjs.md` §2, `references/state-management.md` §2).

## 10. Performance considerations

- **Measurement precedes optimisation.** LCP, INP, and CLS measured on the actual page, with the numbers recorded, before anything is changed (`references/performance.md` §1–§2).
- **Layout shift is a defect, not a detail.** Reserve space for images, fonts, and injected content (`references/performance.md` §3).
- **Bundle size is a budget.** Find out what you are shipping, split at route and feature boundaries, and prefer the smaller dependency; images and fonts dominate page weight, so `next/image` and `next/font` are the default with the shipped sizes checked (`references/performance.md` §4–§6).
- **Long tasks are the INP.** Break up main-thread work, virtualise long lists, and be sceptical of `loading="lazy"` below the fold (`references/performance.md` §8).
- **Third-party scripts are your performance and your attack surface** (`references/performance.md` §9`, `references/frontend-security.md` §7)).

## 11. Security considerations

`RULEBOOK/SECURITY.md` is the authority; `references/frontend-security.md` is its client-side implementation layer.

- **The client is never the security boundary.** It can be bypassed in minutes with a modified request; assume every client is hostile (`RULEBOOK/SECURITY.md` §3.1).
- **XSS** — stored, reflected, and DOM. Untrusted content reaches the DOM as text, or sanitised before `dangerouslySetInnerHTML`. No dynamic code execution, ever (`references/frontend-security.md` §2–§4).
- **CSP-relevant decisions are made deliberately** — inline styles, `eval`, and third-party origins each have a cost (`references/frontend-security.md` §5)).
- **`postMessage` requires an origin check**, and open redirects in client routing require an allowlist (`references/frontend-security.md` §6, §9)).
- **Tokens**: prefer httpOnly cookies over `localStorage`, and understand exactly what each choice gives up. Disabling DevTools is theatre; the supply-chain surface is real — inventory what ships, pin, and lock (`references/frontend-security.md` §8, §12–§13, `RULEBOOK/SECURITY.md` §13).
- **Client-side authorization is theatre** — hiding a button is usability; the server authorizes per request, per object (`references/frontend-security.md` §10).

Where this skill and `RULEBOOK/SECURITY.md` appear to conflict, **SECURITY holds** and the conflict is reported (`RULEBOOK/CORE.md` §7)).

## 12. Testing expectations

- **Unit-test the component's behaviour, not its internals** — what the caller sees, not which function ran (`skills/testing/references/unit-testing.md`) — and integration-test across the seam you changed: the query, the mutation, the route (`skills/testing/references/integration-testing.md`).
- **E2E only for critical paths**, and the keyboard pass is part of it: tab order, visible focus, focus trapped in overlays, and dismiss on outside click (`skills/testing/references/e2e-testing.md`, `references/accessibility.md` §4).
- **Responsive verification at the profiles** — desktop, tablet, mobile — covering the states that break: initial, populated with realistic content, empty, loading, error, interactive (`skills/testing/references/playwright.md` §2–§5).
- **Evidence carries assertions**, and the build, type-check, and lint are clean: a screenshot without an assertion is decoration, an assertion without a screenshot is invisible to the reviewer, and a type error is a delivery blocker, not a note (`skills/testing/references/playwright.md` §5, `RULEBOOK/DELIVERY-STANDARDS.md` §2.1).

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/CODE-QUALITY.md` | The enforcement layer; §7 routes language questions out of this skill |
| `RULEBOOK/SECURITY.md` | §3.1 client visibility is never authorization; §4 validation; §5 injection; §13 supply chain |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.11 performance awareness; §3 anti-overengineering — most frontend bloat is a framework feature used without a requirement |
| `RULEBOOK/CORE.md`, `RULEBOOK/DELIVERY-STANDARDS.md` | §6, non-negotiable 2 never invent an API or version behaviour — verify the installed React and Next.js versions; §4 visual proof, §5 technical evidence |
| `skills/typescript-engineering/`, `skills/javascript-engineering/` | Own the language. This skill assumes them and never restates their rules. |
| `skills/design/` | Design defines intent; this skill implements it. Where they conflict, design governs the *what* and this skill governs the *how*. |
| `skills/animations/` | Owns motion mechanism selection; this skill owns where motion hooks into React's lifecycle |
| `skills/3d-development/` | A Three.js / React Three Fiber scene is a React tree with a renderer attached |
| `skills/testing/`, `skills/mobile-development/` | The behaviour that must be tested and where; the same state contract on a different renderer |
| `skills/backend/` | The API the client consumes, and the only boundary that authorizes |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: the governing rule, what this skill covers and does not, when to load it, the RULEBOOK mapping, the skill boundaries, reference routing, and the five rules that hold across every file | Starting any frontend work |
| `references/react.md` | The component model, rendering and reconciliation, one-way data flow, re-render causes, `memo`/`useMemo`/`useCallback`, effects and the reasoning that governs them, refs, custom hooks, context cost, error boundaries, concurrent features, Strict Mode | Any component, hook, or rendering question |
| `references/nextjs.md` | The App Router mental model, Server and Client Components and where the boundary belongs, data fetching and caching and revalidation, streaming, route handlers vs server actions, routing and navigation, metadata, images and fonts, middleware, build output | Any Next.js App Router work |
| `references/state-management.md` | The four ownership questions, what must not be state, selecting the correct kind of state, React-specific standards, Next.js server/client responsibilities, the state review checklist | Any value that persists across renders |
| `references/component-architecture.md` | The abstraction decision framework, when extraction is justified, abstraction explosion, component organisation and documentation | Deciding how to structure or extract components |
| `references/typescript.md` | The boundary with the language skills, typing components and hooks, typed Next.js APIs, `satisfies` for configuration, DTO vs domain at the API boundary | Typing a component, hook, or framework API |
| `references/performance.md` | Measurement before optimisation, Core Web Vitals, layout shift, bundle size and code splitting, images and fonts, measuring in the browser, main thread and long tasks, third-party scripts | Anything is slow, shifts, or too heavy |
| `references/accessibility.md` | Semantics first, the accessibility tree, keyboard operability and focus order, focus management, ARIA and its first rule, accessible names, live regions, forms, contrast, images and media, reduced motion, testing | Any interactive element or interface review |
| `references/frontend-security.md` | The client is never the security boundary, XSS classes, no dynamic code execution, CSP-relevant decisions, `postMessage` origin checks, third-party script risk, token storage, open redirects, client-side authorization theatre, dependency surface | Untrusted content, tokens, or any sensitive flow |

## 15. Completion and quality criteria

A frontend change is complete when:

- [ ] The language question and the framework question were separated before answering.
- [ ] No `useEffect` computes a value render could compute, and no effect does an event handler's work.
- [ ] No `memo`, `useMemo`, or `useCallback` exists without a stated cost it removes.
- [ ] Every value that persists across renders passed the four ownership questions; derived values are computed, not stored.
- [ ] The `"use client"` boundary is as low in the tree as it can be, and data fetching happens on the server, in parallel.
- [ ] Every interactive element is keyboard-operable with a visible focus style, and overlays trap and restore focus.
- [ ] Nothing sensitive is decided, hidden, or validated on the client; no untrusted HTML reaches the DOM unsanitised; no token sits in web storage without a stated reason.
- [ ] Loading, empty, and error states are designed and captured for the view, and any performance change is preceded by a measurement with the before and after numbers recorded.
- [ ] Build, type-check, and lint are clean; behaviour verified in a real browser, and evidence captured at the responsive profiles with assertions (`RULEBOOK/DELIVERY-STANDARDS.md` §4).