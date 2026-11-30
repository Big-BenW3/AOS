---
name: backend
description: Use when building, changing, or reviewing server-side code — HTTP APIs, route handlers, authentication, authorization, validation, background jobs, and the point at which a service stops scaling. Also use when a handler is bloated, an endpoint returns the wrong error category, a denied path was never tested, or a security-sensitive surface needs review before delivery.
---

# Backend Engineering

## 1. Skill identity and objective

This skill covers what the server must do and the shape it must be in: route architecture, request validation, authentication, authorization, background work, error contracts, and the point at which a service stops scaling. It owns the boundary, the security mechanics that guard it, and the failure behaviour behind it.

The governing rule:

> **A route handler is an adapter, not the application.**

Its job is to translate transport into domain language and back. Everything between those two translations belongs somewhere else — in a place testable without constructing an HTTP request, and reusable by something other than a network call (`references/api-design.md` §1).

The division of labour is explicit and must not be crossed. `skills/typescript-engineering/` and `skills/python-engineering/` own the languages — syntax, generics, async semantics, the toolchain. This skill owns architecture, security, and API behaviour; `RULEBOOK/CODE-QUALITY.md` owns what the code looks like; `RULEBOOK/SECURITY.md` is the floor that overrides all of it.

## 2. Activation conditions

Load this skill when the work involves any of:

- An HTTP endpoint, route handler, or API contract (`references/api-design.md`, `validation.md`, `error-handling.md`).
- Login, sessions, tokens, credentials, or OAuth flows (`references/authentication.md`); roles, permissions, or per-record access (`references/authorization.md`).
- Work that must not block the request (`references/background-jobs.md`); load, latency, pool exhaustion, or capacity (`references/scalability.md`).
- A Node or Python service's process model (`references/typescript-backends.md`, `python-backends.md`).
- Persistence and query shape — load `skills/database-engineering/` alongside this skill.

Do not load the whole skill for a task that touches one of these: a validation change on one route is `references/validation.md` plus the relevant RULEBOOK documents, not nine further references (`RULEBOOK/CORE.md` §2.2). Do not load it for a one-line copy change in a handler that already follows the local convention — match the convention (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.9).

## 3. Engineering principles

1. **The handler parses, authorizes, delegates, maps — and does nothing else.** If a fifth responsibility is needed to keep it readable, the missing piece is a domain function (`references/api-design.md` §7).
2. **Every boundary is validated server-side, against an allowlist.** Client validation is a usability feature and a bandwidth saving; it is never a control (`references/validation.md` §1).
3. **Authorization is per request, per object, server-side, deny by default.** Hiding a button is not authorization (`RULEBOOK/SECURITY.md` §3.1, `references/authorization.md` §6).
4. **Errors become wire errors in exactly one place** — the response mapper. One error shape, one `code` vocabulary, distinguishable categories (`references/error-handling.md` §4.3).
5. **Do not leak existence, and never ship a whole object.** Where disclosure matters the unauthorized and nonexistent responses are indistinguishable (`references/api-design.md` §5), and every acting endpoint accepts an idempotency key (§6).
6. **Write the layer the task needs, not the layer on a diagram.** A three-endpoint service does not acquire a ten-layer stack (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3), and a queue is not the default answer to latency — it is the answer when the caller cannot tolerate it (`references/background-jobs.md` §9).
7. **Backend work produces evidence, not assertions.** The request/response pair is the deliverable (`RULEBOOK/DELIVERY-STANDARDS.md` §5).

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Contracts | One representation per resource, explicit field lists, typed response shapes, stable machine-readable error codes |
| Validation | Allowlist schema at every boundary — request, webhook, queue payload, env var, third-party response — rejecting unknown fields |
| Authentication | Verified credential, session invalidation on logout / password change / permission change, brute-force protection |
| Authorization | Object-level check on every request, explicit model (RBAC/ABAC/ownership), denied path returns 403 or 404 |
| Error handling | Distinct validation / authentication / authorization / not-found / conflict / rate-limit / server-failure categories; no internal detail in responses |
| Async work | Idempotency keys, bounded retries with backoff, dead-lettering, failure notification |
| Process model | Graceful shutdown, connection pools bounded per process, fatal handlers, no blocking call on the event loop |
| Scale and authority | Measured before scaled, with rate limits and load shedding defined; every change to an auth, authorization, or public-surface component reviewed under `RULEBOOK/SECURITY.md` §15 before delivery |

## 5. Decision-making guidance

The first decision is whether the code belongs at this boundary at all.

| Symptom | Correct answer |
|---|---|
| "The handler is too long, let me add a service class per function" | Not until a decision is hidden behind the boundary. One function that only forwards is indirection, not separation (`references/api-design.md` §2). |
| "We should use a message queue for this" | Not until the work is genuinely asynchronous or the caller cannot tolerate the latency (`references/background-jobs.md` §9). |
| "Let's add Redis in front of the database" | Not until a measured, repeated, expensive read exists whose invalidation you can reason about (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3). |
| "Microservices for scale", "horizontal scaling" | Not until a stated reason it cannot be a module — deployability, scaling profile, failure isolation (`skills/system-design/`) — and not until the service is stateless and the pool arithmetic has been done (`references/scalability.md` §2, §4). |

Then the mechanism decisions — framework, library, token lifetime, pagination style — are Level 2: investigate, recommend, state the trade-off, proceed, record it (`RULEBOOK/DECISION-MAKING.md` §5). A core framework or auth-provider change and any irreversible operation are Level 3 and stop the work (`RULEBOOK/CORE.md` §4.2).

## 6. Native language/framework capabilities

- **Node/TypeScript** — Fastify, NestJS, Express: schema-first validation, plugin lifecycle, graceful shutdown, worker threads for CPU-bound work (`references/typescript-backends.md`).
- **Python** — FastAPI with Pydantic, Django: dependency injection and its cost, sync vs async endpoints, ORM boundaries, subprocess and template safety (`references/python-backends.md`).
- **Validation libraries** — Zod, Valibot, Pydantic: allowlist schemas, `.strict()`, range and format refinement, reusable at every boundary (`references/validation.md` §3, §7).
- **Auth primitives, HTTP semantics, queues** — Argon2id / bcrypt hashing, constant-time comparison, TOTP and WebAuthn, OIDC (`references/authentication.md`); status codes per RFC 9110, content negotiation, idempotency keys, cursor pagination (`references/api-design.md` §6); durable job stores, visibility timeouts, dead-letter queues, cron (`references/background-jobs.md` §2).

## 7. Recommended implementation patterns

- **The layered request path.** Handler → validation → authentication → authorization → domain service → response mapping. Each box is a decision; a box that hides no decision does not exist (`references/api-design.md` §2).
- **One translation point for errors.** A single mapper converts a domain error into an `ApiError` with a stable `code`; handlers return, they do not format (`references/error-handling.md` §4.3).
- **Schema-first boundaries, and idempotency at every acting endpoint.** The same schema validates the request, generates the documentation, and is reused by the tests (`references/validation.md` §7); accept a key and honour it inside the same transaction as the write (`references/api-design.md` §6).
- **Explicit field serialization.** Map the domain result to a wire DTO by name; never serialize an internal object (`references/api-design.md` §3).
- **The denied path is a test.** For each protected operation, an actual unauthorized request and its actual refusal are in the delivery (`RULEBOOK/SECURITY.md` §3.2, §15).

## 8. Anti-patterns

- **A handler containing the application**, and every handler inventing its own wire contract — pricing, stock, and payment logic reachable only over HTTP:

```ts
// Bad: ten responsibilities, none reachable without a request
app.post("/api/v1/orders", async (req, res) => {
  // Validate user
  // Check permissions
  // Validate product
  // Check stock
  // Calculate prices
  // Create payment
  // Save order
  // Update stock
  // Send email
  // Return response
});
```

- **Error translation in every handler**, so the API grows four error shapes:

```ts
// Bad: each handler invents its own wire contract
if (!user) return res.status(401).json({ error: "not logged in" });
if (!allowed) return res.status(403).json({ message: "forbidden", ok: false });
try { /* ... */ } catch (e) { res.status(500).json({ error: e.message }); }  // leaks internals
```

- **Validation by blocklist**:

```ts
// Bad: an unbounded, attacker-controlled set
const DANGEROUS = ["<script>", "javascript:", "onerror", "../"];
if (DANGEROUS.some((d) => name.toLowerCase().includes(d))) throw new Error("unsafe");
// Passes: "<svg onload=alert(1)>", "jaVasCript:alert(1)", "....//", "\x00"
```

- **A `down` migration that is a no-op** — `down: async () => {}` is a lie the tool lets you tell (`skills/database-engineering/references/migrations.md` §3).
- **A whole-object response** — `res.send(order)` ships every internal column, including the ones added next sprint.
- **The authorized path tested, the denied path reasoned about**, "the tests pass" as the handoff, and a queue added to move a 20 ms computation off the request path.

## 9. Good and bad examples

### Bad — unvalidated, unauthorized, untyped, leaky

```ts
// POST /api/v1/orders
app.post("/api/v1/orders", async (req, res) => {
  const { items, role } = req.body;                    // no schema, no allowlist
  if (role !== "admin") return res.status(403).end();  // client-supplied role

  const order = await prisma.order.create({            // unbounded, no idempotency
    data: { items: { create: items.map((i) => ({ productId: i.productId })) } },
  });
  res.status(201).send(order);                         // whole internal object
});
```

No boundary validation, authorization decided by the request body, no idempotency key, no error category, and a response that exposes every column the schema owns.

### Good — four steps, allowlisted, per-object, one error shape

```ts
import { z } from "zod";

const createOrderSchema = z.object({
  items: z.array(z.object({
    productId: z.uuid(),
    quantity: z.int().positive().max(1000),
  })).min(1).max(200),
  idempotencyKey: z.uuid(),
}).strict();                                           // unknown fields rejected

app.post("/api/v1/orders", { schema: createOrderSchema }, async (req, reply) => {
  const user = req.user;                               // authentication done upstream
  const input = req.body;                              // validated by schema

  const denied = await canCreateOrder(user, input);    // authorization, per object
  if (denied) return reply.code(403).send(toApiError(denied));

  const order = await createOrder(user.id, input);     // the domain: no HTTP, no res, no req

  return reply.code(201).send(toOrderResponse(order)); // domain -> explicit wire fields
});
```

`createOrder` takes a user id and a validated input, checks for an existing order under `idempotencyKey` inside the same transaction, and returns a domain result — the handler never touches a price, and the error shape comes from one mapper (`references/api-design.md` §3–§7).

## 10. Performance considerations

- **Know where the cost is before optimising** (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.11): inner loops, hot paths, large data volumes, chatty I/O, unbounded queries. An unmeasured optimisation is a guess with a comment.
- **Connection pools are the multiplier.** Every process holds its own pool; horizontal scaling multiplies the database's connection count before it multiplies throughput (`references/scalability.md` §4).
- **Never block the request path.** Long work is a job with an idempotency key, not a longer timeout (`references/background-jobs.md` §1); paginate anything that can grow, cursor-first for large sets (`references/api-design.md` §6).
- **Report before/after numbers with the method.** "p95 went from 820 ms to 210 ms, measured over 10 000 requests on the staging cluster" is evidence; "it feels faster" is not (`RULEBOOK/DELIVERY-STANDARDS.md` §5).

## 11. Security considerations

`RULEBOOK/SECURITY.md` is the authority; this skill is its implementation depth.

- **§3 Authorization** — server-side, per request, per object, deny by default. The IDOR bug is the commonest auth defect in real systems (`references/authorization.md` §2, §4).
- **§4 Validation** — allowlist at every boundary; format validity is not business validity (`references/validation.md` §6).
- **§5 Injection** — no dynamic SQL, shell, or path from client input; output encoded per context (`references/python-backends.md` §9, `references/typescript-backends.md` §8).
- **§6 Authentication** — password storage, constant-time comparison, cookie flags, token lifetimes, invalidation, brute-force protection, MFA, OAuth failure modes (`references/authentication.md`).
- **§10 API security and §11 disclosure** — rate limits, size limits, CORS, CSRF, no whole-object serialization, no stack traces, no internal detail, indistinguishable unauthorized/nonexistent responses (`references/api-design.md` §5, §6).
- **§15–§16** — the pre-delivery review and checklist. Any change to an authentication, authorization, or public-surface component requires it. It is not optional and it is not a formality. Where this skill and `RULEBOOK/SECURITY.md` appear to conflict, **SECURITY holds** and the conflict is reported (`RULEBOOK/CORE.md` §7).

## 12. Testing expectations

- **Unit-test the domain, not the handler.** The layer that contains no HTTP object is the layer that can be tested at all (`skills/testing/references/unit-testing.md`).
- **Test the contract at the boundary** — status, error `code`, and body — not that an internal function was called (`references/api-design.md` §4).
- **Test every denied path** with a real unauthorized request and capture the actual refusal (`RULEBOOK/SECURITY.md` §3.2); test the failure paths of background work — retry, backoff, dead-letter, duplicate delivery (`references/background-jobs.md` §3–§5).
- **Evidence owed per work type** (`RULEBOOK/DELIVERY-STANDARDS.md` §5): request/response pairs minus secrets; the security change's refused request; migration forward and reverse with timing; job input, output, and failure path; before/after measurements with the method stated.
- **For auth, money, data integrity, and migrations**, the minimum is the full suite, new tests including negative paths, a security review, inspected logs, and a confirmed rollback (`RULEBOOK/DELIVERY-STANDARDS.md` §1).

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | The authority this skill implements — §3, §4, §5, §6, §10, §11, §15, §16 |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §1 consequence table, §2.2–§2.3 reporting and prohibitions, §5 the evidence this work owes |
| `RULEBOOK/CODE-QUALITY.md` | §4.1 functions and §5 bloat — the enforcement layer for handler shape |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md`, `RULEBOOK/DECISION-MAKING.md` | §2.2 correctness over superficial speed and §3 anti-overengineering; §4–§5 authority levels and decision records |
| `skills/typescript-engineering/`, `skills/python-engineering/` | Own the languages; this skill never restates their rules |
| `skills/database-engineering/` | Persistence, schema, migrations, indexing, transactions — the other side of the boundary |
| `skills/system-design/` | Caching, queues, service boundaries, and the decomposition decision this skill defers to |
| `skills/frontend/` | The consumer of the contract; client-side validation is never authorization |
| `skills/testing/` | The pyramid, the automation, and the evidence discipline; `skills/blockchain/references/wallet-integration.md` for a verified wallet signature becoming a server-side session |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: scope, division of labour, the layered shape, the security floor, the evidence owed, runtime URLs | Starting any backend work |
| `references/api-design.md` | Route handlers as adapters, the layered shape, typed response contracts, error categories, non-disclosure, request/response rules, the four-step handler | Writing or reviewing any endpoint |
| `references/validation.md` | The allowlist rule, the full boundary list, type/shape/range/format, a complete schema example | Any boundary receives data |
| `references/authentication.md` | Password storage, constant-time comparison, cookie flags, token lifetimes, refresh and invalidation, rate limiting, MFA, OAuth/OIDC, the negative-path test | Any login, session, or credential work |
| `references/authorization.md` | The IDOR bug, RBAC/ABAC/ownership, route-level vs object-level, where authorization lives, why hidden UI is not authorization, testing the denied path | Any roles, permissions, or per-record access |
| `references/error-handling.md` | The governing distinction, the required cases per route, prohibited behaviours, one translation point, the response contract | Defining or changing failure behaviour |
| `references/background-jobs.md` | When async is genuine, queues vs cron, idempotency keys, retry and backoff, visibility timeouts, dead-lettering, resumability, the justification rule | Work must not block the request |
| `references/scalability.md` | Where the cost is, horizontal vs vertical, statelessness, pool arithmetic, read replicas, caching, partitioning, rate limiting, capacity measurement | Load, latency, or capacity is in question |
| `references/typescript-backends.md` | Framework selection, async patterns, pool lifecycle and graceful shutdown, streams, the service boundary, worker threads, Node-specific security | Any Node service |
| `references/python-backends.md` | Framework selection, sync vs async, blocking as a defect, Pydantic validation, DI cost, ORM boundaries, GIL, Python-specific security | Any Python service |

## 15. Completion and quality criteria

A backend change is complete when:

- [ ] The handler parses, authorizes, delegates, and maps — nothing else is in it, and no business logic is reachable only over HTTP.
- [ ] Every boundary that received data was validated against an allowlist schema, server-side.
- [ ] Authorization is per request, per object, server-side, deny by default, with the model named; unauthorized and nonexistent responses are indistinguishable where disclosure matters.
- [ ] One error shape and one `code` vocabulary; validation, authentication, authorization, conflict, rate-limit, and server failure are distinguishable.
- [ ] Every acting endpoint accepts and honours an idempotency key; responses serialize explicit fields.
- [ ] Background work has idempotency keys, bounded retries, a dead-letter path, and failure notification.
- [ ] The denied path was executed, not reasoned about, and its response is in the delivery.
- [ ] A `RULEBOOK/SECURITY.md` §15 review was performed on any auth, authorization, or public-surface change, with findings recorded — including "nothing found."
- [ ] The authority level was respected: Level 3 changes were approved before execution.
- [ ] The evidence is real and verbatim — the command, the output, the request/response pair — with what could not be verified named (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2, §5).