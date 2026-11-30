# Authorization and Access Control

Authorization answers one question: **may this principal perform this operation on this object?** All three parts matter, and the third is the one that is missing when the bug is real.

`RULEBOOK/SECURITY.md` §3 is the authority; this document is its implementation depth.

## 1. The governing rule

> **Authorize server-side, on every request, against server-held state, per object. Deny by default.**

Five words in that sentence each exist because of a specific failure:

| Rule | The failure it prevents |
|---|---|
| **Server-side** | The client sends `{"role":"admin"}` and it is believed |
| **Every request** | Authorization checked once at login, then never again — so a downgraded user keeps the session's power |
| **Server-held state** | A role embedded in a token the client can influence, or in a header the client sets |
| **Per object** | "Can this user read *this record*" is a different check from "can this user hit this endpoint" |
| **Deny by default** | A new endpoint is open until someone remembers to protect it |

The client is bypassable in minutes with a modified request. Assume every client is hostile — including your own frontend.

## 2. The IDOR bug

Insecure direct object reference is the commonest real authorization bug, and it is one line wide.

```ts
// Bad: route protected, object unprotected.
// Any authenticated user reads any invoice by changing the id in the URL.
app.get("/api/v1/invoices/:id", { preHandler: authenticate }, async (req, reply) => {
  const invoice = await db.invoices.findById(req.params.id);
  if (!invoice) throw new NotFoundError("invoice");
  return reply.send(toInvoiceResponse(invoice));     // leaks every customer's billing data
});
```

The route *is* protected — a stranger gets 401. That is the trap: the check that exists feels like the check that matters. The defect is that `findById` answers "does this row exist" and the handler needed "does this row exist **for this user**".

```ts
// Good: the ownership predicate is part of the query, not a branch after it.
app.get("/api/v1/invoices/:id", { preHandler: authenticate }, async (req, reply) => {
  const invoice = await db.invoices.findByIdForTenant(req.params.id, req.user.tenantId);
  if (!invoice) throw new NotFoundError("invoice");   // "not found *for you*"
  return reply.send(toInvoiceResponse(invoice));
});
```

Two properties of the good version worth naming:

**The check is a predicate in the data access, not an `if` after the fetch.** `findByIdForTenant(id, tenantId)` cannot return another tenant's row. The bad version *could* have had an `if (invoice.ownerId !== req.user.id)` — but that branch is one place, and one place is one forgotten refactor away from being deleted. Folding ownership into the query makes the wrong shape impossible rather than forbidden.

**The unauthorized case returns 404, not 403.** A 403 with "that invoice exists" confirms the resource exists. Where disclosure matters, unauthorized and nonexistent must be **indistinguishable** — same status, same body, same timing (`skills/backend/references/api-design.md` §5, `RULEBOOK/SECURITY.md` §11).

## 3. RBAC, ABAC, and ownership

State the model. Do not leave it implicit in route order (`RULEBOOK/SECURITY.md` §3.2).

| Model | Decides by | Fits | Fails when |
|---|---|---|---|
| **RBAC** (role-based) | The user's role — `admin`, `editor`, `viewer` | A small, stable permission set where the question is "what kind of user is this" | Roles multiply — `billing_admin_eu`, `auditor_readonly` — and the matrix stops being derivable from the code |
| **ABAC** (attribute-based) | Attributes of the user, the object, and the context | Multi-tenancy, time or region scoping, "own records before 30 days" | The attributes grow unboundedly and every rule becomes a bespoke function |
| **Ownership** | Whether this user owns (or is a member of) this row | Most per-record access in ordinary applications | Used as the only model, so a shared resource has no sharing rule |

Use one, or a deliberate combination — and **write down which**. The normal shape is ownership as the base layer (can you read your own rows), with a small RBAC layer above it for cross-record administrative operations:

```ts
// Layer 1: ownership — the predicate every query carries.
async function findProject(id: ProjectId, userId: UserId): Promise<Project | null> {
  return db.oneOrNone(
    `SELECT p.* FROM projects p
       JOIN project_members m ON m.project_id = p.id
      WHERE p.id = $1 AND m.user_id = $2`,      // membership is the ownership predicate
    [id, userId],
  );
}

// Layer 2: a small, named role check for operations that cross records.
async function requireRole(userId: UserId, role: Role, action: string): Promise<void> {
  const roles = await db.many("SELECT role FROM user_roles WHERE user_id = $1", [userId]);
  if (!roles.some((r) => r.role === role)) {
    logger.warn({ event: "authz.denied", userId, action, role });
    throw new ForbiddenError(action);
  }
}
```

The rule for choosing: **ownership answers "whose is this"; roles answer "what kind of operation is this".** Most services need both, and most services also need to keep the role set small enough to enumerate in a table rather than to compute.

## 4. Route-level versus object-level

These are different checks and neither substitutes for the other.

| | Route-level | Object-level |
|---|---|---|
| **Question** | May this principal reach this endpoint at all? | May this principal touch *this specific row*? |
| **Example** | `requireAdmin` on `DELETE /api/v1/users/:id` | The same admin may delete users in their tenant only |
| **Where it lives** | Middleware, guard, or a DI dependency — cheap, declarative, applied once | In the query or in the service, per object |
| **Failure when alone** | An admin deletes every tenant's users | Nobody can reach an endpoint that should be closed entirely |

A middleware-only design fails object-level checks by construction, because a middleware that runs before the handler does not have the row. A service-only design fails the deny-by-default rule, because each route must remember to call the check.

Put both. Route-level in the framework's guard layer; object-level in the data access or the service, on the specific object.

## 5. Where authorization lives in the layered flow

From `skills/backend/references/api-design.md` §2:

```text
Route Handler       parse, authorize, delegate, map
  ↓
Request Validation  allowlist schema, reject unknown
  ↓
Authentication      which credential is this
  ↓
Authorization       may this principal do this to this object  ←  two checks, two places
  ↓
Domain Service      business rules, no HTTP object in sight
  ↓
Response Mapping    explicit fields, never the internal object
```

In the handler:

```ts
app.post("/api/v1/projects/:projectId/invoices", { schema: createInvoiceSchema },
  { preHandler: [authenticate, requireProjectMember] }, async (req, reply) => {
  const input = req.body;                                   // validated by schema

  const denied = await canCreateInvoice(req.user, req.params.projectId, input);
  if (denied) return reply.code(403).send(deniedToError(denied));   // fail closed

  const invoice = await createInvoice(req.user.id, req.params.projectId, input);

  return reply.code(201).send(toInvoiceResponse(invoice));
});
```

`requireProjectMember` is route-level (does this user belong to this project). `canCreateInvoice` is object-level and business-rule-aware (may this *member* — as opposed to a viewer — issue an invoice here). Both run on every request. Neither is cached across requests, because a permission change must take effect immediately (§7).

**The domain service never re-derives identity from the request.** It receives `req.user.id` as a parameter and reasons about the domain. A service that reads a global `currentUser` or an HTTP context cannot be tested without constructing a request.

## 6. Why hiding a button is not authorization

> **Frontend validation and UI visibility are never authorization.** (`RULEBOOK/SECURITY.md` §3.1)

Hiding a button, disabling a form field, gating a client route, or omitting a nav link is a usability feature. Each of the following is an access-control *decision* made in a place that has no security meaning:

- A "Delete" button rendered only for admins. The endpoint still answers `DELETE`.
- A form field marked `disabled`. The field still posts.
- A React route guard. The API route is separate.
- A `canEdit` boolean computed on the client and posted with the payload.
- A response field omitted in the UI but present in the JSON, which the client chooses not to display.

The last one is worth calling out: **a response is a data transfer, not a policy.** If the JSON contains the field, the field is disclosed. Authorization governs what the server *includes*, not what the client renders.

The correct framing: the UI reflects the policy so the user is not confused; the server enforces the policy so the user cannot exceed it. When the two disagree, the server is right.

## 7. Testing the denied path

The negative path is tested with a **real request**, not by reasoning that a check exists (`RULEBOOK/SECURITY.md` §15, item 2).

```ts
// A test that fails if the ownership predicate is ever removed
it("denies reading another tenant's invoice", async () => {
  const other = await seedInvoice({ tenantId: "tenant-b" });

  const res = await request(app)
    .get(`/api/v1/invoices/${other.id}`)
    .set("Cookie", sessionFor({ tenantId: "tenant-a" }));

  expect(res.status).toBe(404);            // indistinguishable from nonexistent
  expect(res.body.code).toBe("not_found"); // not a different code that confirms existence
});

it("denies creating an invoice as a viewer", async () => {
  const res = await request(app)
    .post("/api/v1/projects/p1/invoices")
    .set("Cookie", sessionForViewerOf("p1"))
    .send({ amount: 100, currency: "EUR" });
  expect(res.status).toBe(403);
});
```

The matrix to cover, per protected operation:

| Test | Expectation |
|---|---|
| No credential | 401 |
| Authenticated, wrong tenant/owner | 404 or 403 — the same as nonexistent |
| Authenticated, correct owner, insufficient role | 403 |
| Permission changed mid-session | The new restriction applies to the **next** request |
| Direct object reference by id enumeration | Every id outside the user's scope is refused |
| A newer, overlooked endpoint | Refused — the deny-by-default rule is what catches it |

The last row is the reason to run this as a suite against every route rather than as a spot check: a new endpoint that nobody remembered to protect is caught by the test, not by the incident.

## 8. Database-level authorization

Where PostgreSQL row-level security is used, the same rules apply and the same test is required (`skills/database-engineering/references/schema-design.md` §6):

```sql
ALTER TABLE invoices ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON invoices
  USING (tenant_id = current_setting('app.tenant_id')::uuid);
```

- **RLS is not a substitute for application checks, and application checks are not a substitute for RLS.** Choose the model deliberately (`RULEBOOK/SECURITY.md` §12) — an accident between the two is the common failure.
- **`ENABLE ROW LEVEL SECURITY` without a `FORCE` does not apply to the table owner.** The application role must not be the owner.
- **A service credential that bypasses RLS must never reach a client.** It is a key to every row.
- **`USING (true)` is the most dangerous line in a policy file.** Test cross-user access with a real session, per operation, as in §7.

## 9. Review checklist

- [ ] The authorization model is stated: RBAC, ABAC, ownership, or a named combination.
- [ ] Every sensitive operation authorizes server-side, per request, per object.
- [ ] New endpoints are closed until explicitly granted.
- [ ] Ownership predicates live in the data access, not in an `if` after the fetch.
- [ ] Unauthorized and nonexistent responses are indistinguishable where disclosure matters.
- [ ] No decision reads a role, tenant, or permission from a client-supplied field.
- [ ] Permission changes take effect on the next request, not at the next login.
- [ ] Route-level guards and object-level checks both exist, in their separate places.
- [ ] An authorization error fails closed — an exception in the path denies, never permits.
- [ ] The negative path is tested with real requests, and the responses are the delivery evidence.

## Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §3 the authority; §15 the review; §16 the pre-delivery checklist |
| `skills/backend/references/authentication.md` | Establishes the principal this document authorizes |
| `skills/backend/references/api-design.md` | §2 the layering authorization sits in; §5 non-disclosure |
| `skills/backend/references/error-handling.md` | Authorization failures as distinguishable business failures |
| `skills/database-engineering/references/schema-design.md` | §6 RLS — authorization expressed in the database |
| `skills/database-engineering/references/orm-patterns.md` | §2 scoping a query by ownership predicate |
| `skills/frontend/references/react.md` | UI that *reflects* the policy without enforcing it |

## Failure modes

- **A route protected, an object unprotected** — authentication present, IDOR present, billing data leaked.
- **The ownership check as an `if` after the fetch**, one forgotten refactor away from being deleted.
- **403 where 404 belongs**, so the response body confirms the resource exists.
- **A role read from the request body**, a header, or an unchecked claim.
- **Authorization checked once at login**, so a permission change waits for the next session.
- **Middleware as the only authorization layer**, so nothing checks the row because the middleware cannot see it.
- **A service that reads a global `currentUser`**, so it can only be tested over HTTP and the check is invisible to the caller.
- **A new endpoint that nobody remembered to protect**, because nothing enumerates the routes.
- **An authorization error that throws and is caught into a permissive path**, so the failure opens access (`RULEBOOK/SECURITY.md` §11).
- **RLS enabled with no `FORCE` and an owning application role**, so the policy applies to nobody who matters.
- **A response containing the field the UI chose not to render**, so the data was disclosed regardless.
- **The denied path "verified" by reading the code** instead of by issuing the request and capturing the response.