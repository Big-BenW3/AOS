# Error Handling

Error handling is where the difference between a demo and a service shows. This document defines the taxonomy, the required behaviours, and the two failure modes that destroy production systems: silent swallowing and blind retrying.

## 1. The governing distinction

> **Distinguish expected business failures from unexpected application errors.**

- **Expected business failure** — the request was valid, the world said no. Insufficient funds. A name already taken. A payment declined. These are normal outcomes of correct logic. They have codes, messages, and HTTP statuses. They are part of the contract.
- **Unexpected application error** — something the logic did not anticipate. A dependency threw. A constraint was violated. A null where an invariant said it could not be. These are defects or operational events. They get logged with detail, return a generic message, and must never be reported as success.

Collapsing the two is the most expensive error-handling mistake: the business failure gets logged as an exception and paged, or the application error gets swallowed and the customer sees a green check.

## 2. The required cases per route

For every important route, consider each of these:

| # | Case | Nature | Required behaviour |
|---|---|---|---|
| 1 | **Invalid request body** | Business | 400/422 with field details |
| 2 | **Missing required fields** | Business | 400/422 naming the fields |
| 3 | **Invalid identifiers** | Business | 400 — malformed, not 500 |
| 4 | **Unauthenticated request** | Business | 401, generic |
| 5 | **Unauthorized request** | Business | 403 or 404, generic, indistinguishable |
| 6 | **Missing resource** | Business | 404, generic |
| 7 | **Duplicate request** | Business | 409, or the existing resource if idempotent |
| 8 | **Conflict** | Business | 409 naming the condition |
| 9 | **Database failure** | Operational | 500 + log with detail; the transaction rolled back |
| 10 | **Timeout** | Operational | 500/504, logged, the request marked incomplete |
| 11 | **External service failure** | Operational | 500/502/503, logged, retried only where safe |
| 12 | **Rate limit** | Business | 429 with retry guidance |
| 13 | **Unexpected exception** | Operational | 500 + generic response + `requestId`; never the stack |
| 14 | **Partial success** | Design decision | Explicitly defined — do not leave it to the implementation |

The list is not a checklist to satisfy mechanically. It is the set of questions whose answers your route must already contain. If a case has no answer, the route is not finished.

## 3. Prohibited behaviours

**Never swallow.**

```ts
// Bad: the failure vanishes and the bug becomes unreproducible
try { await save(record); } catch {}
```

A broad catch that returns a generic success is worse than no catch: it converts a visible defect into silent data loss, and it removes the only evidence available to fix it.

**Never catch broadly and relabel as success.** If an operation fails, the caller must be able to tell.

**Never return a success for a failed operation**, including partial success, unless partial success is the defined contract and the response says so.

**Never retry a non-idempotent operation.** A retried charge creates a second charge. A retried email sends twice. Retry requires idempotency (see `skills/backend/references/api-design.md` §6) — and an idempotency key, not optimism.

**Never expose internal detail.** No stack traces, SQL, file paths, library versions, or internal identifiers beyond what the caller legitimately owns (`RULEBOOK/SECURITY.md` §11).

**Never fail open.** An error in the authorization path must deny, not permit.

## 4. The mechanics

### 4.1 Wrap with context, do not discard

```ts
// Bad
try { await save(record); } catch {}

// Good: context added, the failure remains observable
try {
  await save(record);
} catch (err) {
  throw new SaveFailedError(`save(record) failed for user=${record.userId}`, { cause: err });
}
```

The original error survives as `cause`; the added context is what makes the log line diagnostic a week later. See `RULEBOOK/CODE-QUALITY.md` §4.2.

### 4.2 Typed errors over strings

Prefer error types or codes over free-text matching. A client that branches on `err.message.includes("timeout")` breaks on the next improvement to the message.

### 4.3 One translation point

Domain errors become wire errors in exactly one place — the response mapper — not in every handler. This is what makes "one error shape across the API" enforceable rather than aspirational (`skills/backend/references/api-design.md` §3).

### 4.4 Log the operational, not the business

Business failures are logged at info/warn with enough to diagnose; application errors are logged with full detail. Neither logs a secret, a token, or a full request body (`RULEBOOK/SECURITY.md` §11).

### 4.5 Transactions and partial failure

Where several writes must agree, they agree in one transaction or they do not agree at all. A failure mid-sequence either rolls back the sequence or leaves a defined, recoverable intermediate state — decided at design time, not discovered at runtime. For background work, see `skills/backend/references/background-jobs.md`.

## 5. The response contract

```ts
type ApiError = {
  code: string;        // stable, machine-readable, documented
  message: string;     // human-readable, actionable, no internals
  requestId?: string;  // correlates to the server log
  details?: unknown;   // validation specifics only
};
```

The `code` vocabulary is part of the public API. Adding a code is additive; changing one is a breaking change.

## 6. Review checklist

- [ ] Every route has an answer for the §2 rows that apply to it.
- [ ] No `catch` block is empty or returns success.
- [ ] No broad catch converts a failure into a generic success.
- [ ] Non-idempotent operations do not retry.
- [ ] No response contains a stack trace or internal detail.
- [ ] Errors are typed/coded, not matched on strings.
- [ ] Domain-to-wire error translation happens in one place.
- [ ] Business failures and application errors are logged differently, and neither logs secrets.
- [ ] Authorization errors fail closed.
- [ ] Multi-write operations are transactional or explicitly resumable.

## 7. Failure modes

- **An empty `catch`** — the failure vanishes and the bug becomes unreproducible.
- **A broad catch returning a generic success** — silent data loss disguised as resilience.
- **Retrying a non-idempotent operation** — a second charge, a second email.
- **Matching on error message strings** — breaks on the next improvement to the message.
- **A stack trace in a response.**
- **Authorization failing open** under an exception.
- **Business errors logged as exceptions** and paged, or application errors swallowed and the customer shown a green check.
- **Translation scattered across handlers** — one error shape becomes aspirational.
- **Multi-write operations without a transaction** — partial state with no defined recovery.
- **A `code` vocabulary changed in place** — a breaking change shipped silently.

## 8. Related documents

| Document | Relationship |
|---|---|
| `skills/backend/references/api-design.md` | §3 the response contract, §5 disclosure, §6 idempotency |
| `RULEBOOK/SECURITY.md` | §11 errors, logging, disclosure; §12 fail-closed |
| `RULEBOOK/CODE-QUALITY.md` | §4.2 error handling mechanics |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.10 reliability — failure behaviour is a design property |
| `skills/backend/references/validation.md`, `background-jobs.md`, `scalability.md` | Adjacent backend concerns |
| `skills/backend/references/python-backends.md`, `typescript-backends.md` | Language-specific error idioms |