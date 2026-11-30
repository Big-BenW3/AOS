# API Design and Route Architecture

An API is a contract. This document covers what the contract must look like and — more importantly — where the responsibilities live inside the code that serves it.

## 1. The governing rule

> **A route handler is an adapter, not the application.**

Its job is to translate HTTP into domain language and back. Everything between those two translations belongs somewhere else. A handler that contains the business logic contains it in a place that can only be reached over the network, which makes it hard to test, hard to reuse, and impossible to reason about independently of the transport.

## 2. Avoid bloated route handlers

The anti-pattern:

```ts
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

Ten responsibilities in one function. None of them can be tested without constructing an HTTP request. The pricing rules are unreachable from anywhere else. The stock arithmetic cannot be exercised without a live payment provider. A change to taxes requires editing a route file.

### The layered shape

```text
POST /api/v1/orders
        |
        v
   Route Handler            (transport only: parse, authorize, delegate, map)
        |
        v
 Request Validation         (schema, allowlist, reject unknown — RULEBOOK/SECURITY.md §4)
        |
        v
 Authentication             (who is this credential)
        |
        v
  Authorization              (may they do this — server-side, per object)
        |
        v
  Order Service              (the domain: no HTTP, no res, no req)
        |
        +---- Product Validation
        |
        +---- Pricing Rules
        |
        +---- Inventory Check
        |
        +---- Database Transaction
        |
        +---- Payment Integration
        |
        v
 Response Mapping             (domain result -> wire format)
        |
        v
 HTTP Response
```

**The precise separation depends on the backend framework and the application's complexity.** A three-endpoint service does not need a ten-layer architecture, and adding layers to it would violate `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3.

**Do not create a separate service for every function without justification.** One function that only forwards is not separation — it is indirection (see `RULEBOOK/CODE-QUALITY.md` §5.1). The test for a layer is the same as for any abstraction: does it hide one decision, at one place, behind a stable interface?

## 3. Typed response contracts

Use predictable response structures, defined once and shared.

```ts
type ApiError = {
  code: string;
  message: string;
  requestId?: string;
  details?: unknown;
};
```

Rules:

- **One error shape for the whole API.** Different formats per route means every client must branch, and every new route is a chance to invent another shape.
- **A stable, documented `code`** — a machine-readable string the client can branch on, not a free-text message.
- **A human-readable `message`** — what happened, in terms the caller can act on.
- **A `requestId`** so a failure can be traced to a log line, without the log leaking into the response.
- **`details` for validation specifics**, with the boundary defined — field-level errors are useful; internal stack traces are not.

**Do not expose stack traces or sensitive internal error details.** See `RULEBOOK/SECURITY.md` §11. `details` is for the caller, not for the developer.

## 4. Distinguish error categories

Validation failure, authorization failure, and unexpected server failure are three different things and must be distinguishable — by code, by status, and by what the response contains.

| Category | Meaning | Typical status | Contains |
|---|---|---|---|
| **Validation** | The request was well-formed but wrong | 400 / 422 | Field-level `details` |
| **Authentication** | We do not know who you are | 401 | Generic message |
| **Authorization** | We know, and you may not | 403 / 404 | Generic message — see §5 |
| **Not found** | No such resource *for you* | 404 | Generic message |
| **Conflict** | The state forbids this | 409 | The conflicting condition |
| **Rate limited** | Too many requests | 429 | Retry guidance |
| **Server failure** | Unexpected | 500 | Generic message + `requestId` |

Never collapse these into one shape with one message. A client that cannot distinguish "you need to authenticate" from "your request was malformed" cannot respond correctly to either.

## 5. Do not leak existence

When an unauthorized request asks for a resource it may not see, returning `403` with "that invoice exists" confirms the resource exists. Returning `404` leaks nothing. Where disclosure matters, the unauthorized and nonexistent cases must be **indistinguishable** — the same status, the same body, the same timing (see `RULEBOOK/SECURITY.md` §11).

## 6. Request and response design

- **Version deliberately.** A breaking change to a live API is a decision with consumers, not a refactor — see `RULEBOOK/DECISION-MAKING.md`. Additive changes do not require a new version.
- **One representation per resource**, with explicit field lists. Serialise what the contract says, never a whole internal object.
- **Pagination on anything that can grow.** Cursor-based for large sets; offset for small, stable ones.
- **Filtering, sorting, and field selection** through an explicit allowlist, never through arbitrary query parameters passed to the data layer.
- **Idempotency for anything that acts.** A retried `POST` that creates two records is a defect. Accept and honour an idempotency key (`RULEBOOK/CODE-QUALITY.md` §5.3 worked example).
- **Explicit content negotiation.** No method accepted by default.
- **Rate limits on authentication, expensive operations, and public endpoints** (`RULEBOOK/SECURITY.md` §10).

**Standards:** OpenAPI https://spec.openapis.org/oas/latest.html · HTTP Semantics https://www.rfc-editor.org/rfc/rfc9110 · OWASP API Security https://owasp.org/www-project-api-security/

## 7. Handler shape

The handler's body reads as four steps and nothing else:

```ts
app.post("/api/v1/orders", { schema: createOrderSchema }, async (req, reply) => {
  const user = req.user;                                    // authentication done upstream
  const input = req.body;                                   // validated by schema

  const denied = await canCreateOrder(user, input);          // authorization, per object
  if (denied) return reply.code(403).send(deniedToError(denied));

  const order = await createOrder(user.id, input);           // the domain, no HTTP in sight

  return reply.code(201).send(toOrderResponse(order));       // domain -> wire format
});
```

If the handler needs more than this to be readable, the missing piece is a domain function, not more code in the handler.

## 8. Review checklist

- [ ] The handler parses, authorizes, delegates, and maps — nothing else.
- [ ] No business logic reachable only over HTTP.
- [ ] Validation happens against an allowlist schema, server-side, before any domain work.
- [ ] Authorization is server-side and per-object.
- [ ] One error shape, one `code` vocabulary, machine-readable.
- [ ] Validation, authentication, authorization, and server failure are distinguishable.
- [ ] Unauthorized and nonexistent are indistinguishable where disclosure matters.
- [ ] Explicit field serialisation; no whole internal objects in responses.
- [ ] Acting endpoints accept and honour idempotency keys.
- [ ] Anything that can grow is paginated.
- [ ] Rate limits configured where §6 requires them.

## 9. Failure modes

- **The handler as the application** — business logic reachable only over HTTP, untestable without a request.
- **A service for every function** — separation that is pure indirection.
- **A different error shape per route** — every client branches, every new route re-invents the contract.
- **Client-side authorization** checked because the UI hides the button.
- **`403` confirming that a resource exists.**
- **Serialising a whole internal object** — leaked fields are an avoidable information disclosure.
- **A non-idempotent acting endpoint** — a retry creates a second order.
- **An unbounded list endpoint.**
- **Unvalidated body, params, or a third-party response** crossing the boundary.
- **A breaking change shipped as a refactor** — a versioning decision made by accident.

## 10. Related documents

| Document | Relationship |
|---|---|
| `skills/backend/references/error-handling.md` | The error taxonomy in full detail |
| `RULEBOOK/SECURITY.md` | §4 validation, §10 API security, §11 disclosure |
| `RULEBOOK/CODE-QUALITY.md` | §4.1 functions — the handler's shape; §5 bloated code |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §3 — when a layer is justified |
| `skills/backend/references/validation.md`, `authentication.md`, `authorization.md`, `scalability.md` | The rest of the backend references |
| `skills/database-engineering/references/schema-design.md` | What the API exposes |