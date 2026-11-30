# Backend Engineering

The skill owns **what the server must do and the shape it must be in**. It covers route architecture, input validation, authentication, authorization, background work, and the point at which a service stops scaling. It does not cover language syntax, framework API catalogs, or database query technique — those live elsewhere and are loaded from here.

## 1. Scope and when to load

Load this skill when the task touches any of:

| Surface | Documents to load |
|---|---|
| An HTTP endpoint, handler, or API contract | `api-design.md`, `validation.md`, `error-handling.md` |
| Login, sessions, tokens, or credentials | `authentication.md` |
| Roles, permissions, or per-record access | `authorization.md` |
| Work that must not block the request | `background-jobs.md` |
| Load, latency, pool exhaustion, or capacity | `scalability.md` |
| A Node or Python service's process model | `typescript-backends.md` or `python-backends.md` |
| Persistence and query shape | `skills/database-engineering/` |

`core.md` is the index. It is not a substitute for the specific document — an authentication change requires `authentication.md` in full, not the summary below.

Do not load the whole skill for a task that touches one of these. A validation change on one route is `validation.md` and the relevant rulebook documents, not nine references (`RULEBOOK/CORE.md` §2.2).

## 2. The division of labour

Three sets of documents overlap and each has a boundary that must not be crossed.

| Concern | Owner |
|---|---|
| **Language and framework depth** — syntax, generics, async semantics, the build toolchain, the standard library | `skills/typescript-engineering/`, `skills/python-engineering/` |
| **What the backend does** — contracts, boundaries, security mechanics, failure behaviour | `skills/backend/` (this skill) |
| **What the code must look like** — structure, typing, bloat, dependency discipline | `RULEBOOK/CODE-QUALITY.md` |
| **The floor that overrides all of it** | `RULEBOOK/SECURITY.md` |

A reference in this skill may state a TypeScript rule only where that rule is a *backend* rule — the service boundary, the process lifecycle, the translation of a domain error into a wire error. Generic TypeScript guidance belongs in `skills/typescript-engineering/` and is not repeated here. Where the two appear to conflict on a general matter, `RULEBOOK/CODE-QUALITY.md` governs; where this skill is more specific on its own subject, it governs (`RULEBOOK/CORE.md` §7).

## 3. The layered route-handler shape

A route handler is an adapter, not the application. The full layering, the anti-pattern it replaces, and the test for when a layer is justified are in `api-design.md` §2. The shape is:

```text
Route Handler       transport only: parse, authorize, delegate, map
        |
Request Validation  allowlist schema, reject unknown — SECURITY.md §4
        |
Authentication      which credential is this
        |
Authorization       may this principal do this to this object — SECURITY.md §3
        |
Domain Service      business rules, no HTTP object in sight
        |
Response Mapping    domain result -> wire format, explicit fields
```

The four things a handler does are fixed: **parse, authorize, delegate, map**. If the handler needs a fifth to stay readable, the missing piece is a domain function, not more code in the handler (`api-design.md` §7).

Errors become wire errors in **one place** — the response mapper — never in each handler (`error-handling.md` §4.3). That single translation point is what makes the `ApiError` shape and the fourteen required cases in `error-handling.md` §2 enforceable rather than aspirational.

Write the layer the task needs, not the layer on a diagram. A service with three endpoints does not acquire a ten-layer stack; adding layers to it violates `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3.

## 4. The security floor

`RULEBOOK/SECURITY.md` is the authority. This skill is its implementation depth. The floor in one table:

| Requirement | Where it is implemented |
|---|---|
| Authorize server-side, per request, per object; deny by default | `authorization.md` |
| Validate every boundary against an allowlist, on the server | `validation.md` |
| Password storage, constant-time comparison, cookie flags, token lifetimes, session invalidation, brute-force protection, MFA, OAuth flows | `authentication.md` |
| Rate limits, size limits, CSRF, CORS, no whole-object serialization | `api-design.md` §6 |
| Error categories, `ApiError` shape, no internal detail in responses | `error-handling.md` |
| Least-privilege roles, parameterized SQL, no DDL for the app role | `skills/database-engineering/references/postgresql.md` |
| No dynamic SQL, shell, or path from client input; output encoded per context | `RULEBOOK/SECURITY.md` §5 |

Three consequences worth stating here, because they are the ones engineers reach for a shortcut around:

1. **The server is the only boundary that matters.** Everything a client sends is hostile input — from a user, a browser, a mobile app, a webhook, or your own frontend (`RULEBOOK/SECURITY.md` §1).
2. **Frontend validation is not authorization, and UI visibility is not authorization.** Hiding a button is a usability feature. Every sensitive operation is authorized server-side on every request (`authorization.md` §1).
3. **The denied path is tested, not reasoned about.** For each protected operation, an actual unauthorized request must return 403 or 404 — and that request and its response are the delivery evidence (`RULEBOOK/SECURITY.md` §15).

Any change to an authentication, authorization, or public-surface component requires the §15 security review before delivery. It is not optional and it is not a formality.

## 5. Verification and the evidence this work owes

Backend work produces evidence, not assertions. Per `RULEBOOK/DELIVERY-STANDARDS.md` §5:

| Work type | Evidence owed |
|---|---|
| API endpoint | Actual request/response pairs — method, path, headers minus secrets, body, status. Include the failure case. |
| Security change | The unauthorized request actually refused — the request and the response. |
| Migration | Forward and reverse both executed, with timing and verification of the data. |
| Background job | Job execution log, the input and output, the retry/failure path exercised. |
| Performance work | Before/after measurements, with the numbers actually measured and the method stated. |

For auth, authorization, money, data integrity, and migrations, the minimum verification is the full suite, new tests **including negative paths**, a security review, inspected logs, and a confirmed rollback (`RULEBOOK/DELIVERY-STANDARDS.md` §1). "The tests pass" is a claim; "42 passed, 0 failed, including `test_denies_cross_tenant_read`" is evidence. Never present an expected result as an observed one (`RULEBOOK/DELIVERY-STANDARDS.md` §2.3).

## 6. Runtime reference URLs

| Technology | Reference |
|---|---|
| Node.js | https://nodejs.org/docs/latest/api/ |
| Fastify | https://fastify.dev/docs/latest/ |
| NestJS | https://docs.nestjs.com/ |
| Express | https://expressjs.com/en/5x/api.html |
| FastAPI | https://fastapi.tiangolo.com/reference/ |
| Pydantic | https://docs.pydantic.dev/latest/ |
| Django | https://docs.djangoproject.com/en/stable/ |
| OWASP API Security Top 10 | https://owasp.org/www-project-api-security/ |
| OWASP Cheat Sheet Series | https://cheatsheetseries.owasp.org/ |
| RFC 9110 — HTTP Semantics | https://www.rfc-editor.org/rfc/rfc9110 |

**Version-dependent:** every document above tracks a current release. Verify the major version in the target project before relying on a specific API; this skill does not pin versions.

## 7. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | The authority this skill implements — §3 authorization, §4 validation, §6 authentication, §10 API security, §11 disclosure, §12 data layer |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §5 the technical evidence this work owes |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §3 the anti-overengineering rules that constrain every layer, queue, and cache |
| `skills/backend/references/api-design.md`, `error-handling.md` | The contract and the failure taxonomy — already the owner's reference points |
| `skills/backend/references/validation.md`, `authentication.md`, `authorization.md`, `background-jobs.md`, `scalability.md` | The rest of this skill |
| `skills/backend/references/typescript-backends.md`, `python-backends.md` | Language-specific backend technique |
| `skills/database-engineering/` | Persistence, schema, migrations, indexing, transactions |
| `skills/product-engineering/references/technology-selection.md` | §5 the backend architecture decision this skill defers to |
| `skills/system-design/references/caching.md` | Cache strategy and invalidation in depth |

## Failure modes

- **Loading all nine references** for a one-route validation change, and reading none of them closely.
- **A handler that contains the business logic**, making every pricing rule and every invariant reachable only over HTTP.
- **A layer added because a diagram had a box**, with no decision hidden behind it (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.7).
- **Authorization decided by the client** — a hidden button, a disabled field, a gated route — and no server-side check on the object.
- **Validation at the wrong boundary**, or at three boundaries so the invariant is now fixed in three places.
- **Error translation in every handler**, so the API grows four error shapes and no client can branch on them.
- **Adding a cache, a queue, and a service boundary** before anyone has named the bottleneck each one addresses.
- **Shipping an auth change** with the authorized path tested and the denied path reasoned about.
- **"The tests pass" as the handoff**, with no request/response pair for the surface that changed.
- **A security conflict resolved silently** in favour of the schedule, instead of applying the security rule and reporting the conflict.