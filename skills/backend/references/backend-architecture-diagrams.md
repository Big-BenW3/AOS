# Backend Architecture Diagrams

Diagrams for the shapes `api-design.md`, `authentication.md`, `authorization.md`, `error-handling.md`, `background-jobs.md`, and `scalability.md` describe in prose. Each one is a claim you can check against the code: if the diagram and the handler disagree, one of them is wrong.

## 1. How to read these diagrams

**They are checkable claims.** A diagram here is not an illustration of a mood. It asserts where a responsibility lives. Read it against the code and mark every box that does not exist in your service — those are the gaps, not the diagram's.

**The level of abstraction.** One process serving HTTP, one relational database, one external dependency chain. The diagrams show request flow, responsibility boundaries, and failure state. They do not show package layout, containerisation, or the deploy topology — those live in `skills/devops-infrastructure/references/deployment-diagrams.md` and do not belong in a backend shape diagram.

**What is deliberately omitted.** No service mesh, no broker, no second datastore, no GraphQL layer. Omission is not a claim that your system lacks them; it is a claim that the diagram's question does not need them. `skills/system-design/references/modular-monoliths.md` explains why they are absent by default.

**Conventions.**

| Mark | Meaning |
|---|---|
| `( )` cylinder | A durable store — the source of truth |
| Solid arrow | A synchronous call inside one request |
| Dashed arrow | Asynchronous, eventual, or a failure edge — never assume it completed |
| `alt` / `else` block in a sequence | A branch with a distinct response, not an implementation detail |
| The vertical line between transport and domain | The boundary no HTTP object crosses |

## 2. The request lifecycle

The order is fixed, and the order is the control: nothing expensive or stateful runs before the cheap refusals.

```mermaid
sequenceDiagram
    participant C as Client
    participant H as Route handler
    participant V as Validation
    participant Au as Authentication
    participant Az as Authorization
    participant S as Domain service
    participant D as Data layer
    participant M as Response mapper

    C->>H: POST /api/v1/orders
    H->>V: body, params, query
    alt validation fails
        V-->>C: 400 / 422 with field-level details
    else valid
        H->>Au: session cookie or bearer token
        alt no verified credential
            Au-->>C: 401, generic body, no account oracle
        else verified
            H->>Az: route-level guard, then per-object check
            alt denied
                Az-->>C: 403 / 404, indistinguishable
            else permitted
                H->>S: createOrder(actorId, input)
                S->>D: BEGIN
                S->>D: INSERT order, items, outbox
                D-->>S: COMMIT
                S-->>H: domain result
                H->>M: map to explicit fields
                M-->>H: wire DTO
                H-->>C: 201 created, with requestId
            end
        end
    end
```

**What this represents.** One request from edge to response, with every refusal point visible.

**Significant elements.** The handler `H` is the only node that touches HTTP. `V`, `Au`, and `Az` are cheap and stateless — each either refuses or hands off. `S` holds the business rules and receives plain values, never `req`. `D` is a single transaction, not a sequence of them. `M` exists so the wire shape is decided once.

**Why the order makes sense.** Validation precedes authentication because a malformed body should not reach a credential path that logs and rate-limits. Authentication precedes authorization because a principal that does not exist cannot hold a permission. Authorization precedes the domain call because the domain must not be reachable by someone who may not reach it. Reversing any pair either leaks an existence signal or wastes a database round trip on a request that was going to be refused.

**Variants.** Put validation and authentication in framework middleware so they apply to every route without being remembered per route — that is the deny-by-default rule from `authorization.md` §1. Keep the object-level check in the handler or service: a middleware that runs before the handler does not have the row. The threshold for collapsing layers is real: three endpoints do not need ten layers (`api-design.md` §2).

## 3. The layered responsibility split

The shape from `api-design.md` §2, drawn as the boundary it is.

```mermaid
graph TB
    REQ["HTTP request"] --> H["Route handler<br/>transport only: parse, authorize, delegate, map"]
    H --> V["Validation<br/>allowlist schema, reject unknown fields"]
    V --> AU["Authentication<br/>whose credential, and is it still valid"]
    AU --> AZ["Authorization<br/>route-level guard plus per-object predicate"]
    AZ --> S["Order service<br/>the domain: no req, no res, no framework type"]
    S --> P1["Pricing rules"]
    S --> P2["Inventory check"]
    S --> TX[("One transaction:<br/>order, items, outbox")]
    TX --> MAP["Response mapping<br/>explicit fields, never the internal object"]
    MAP --> RES["HTTP 201 plus requestId"]
```

**What this represents.** Which responsibility lives in which layer, and where the domain begins.

**Significant elements.** The chain from `H` to `S` is a narrowing funnel: each layer removes a class of edge case so the domain receives only a valid, authenticated, authorized intent. `S` fans out to the domain rules — pricing and inventory are pure and testable without a database. `TX` collapses several writes into one atomic unit. `MAP` is the single place a domain object becomes a wire object.

**Why the design makes sense.** Business logic reachable only over HTTP is logic nobody can unit-test — every test needs a request fixture. Pricing that cannot be exercised without a live payment provider is pricing nobody verifies. The layer test from `ENGINEERING-PHILOSOPHY.md` §3 applies to each box: it must hide one decision behind a stable interface, or it is indirection.

**Variants.** Collapse validation into the framework's schema hook when the framework does it once for all routes. Skip `MAP` only when there is exactly one consumer and the domain type *is* the contract — rare, and it means a schema change is a breaking API change. Never collapse `S` into `H`; that is the bloated-handler failure mode in `api-design.md` §2.

## 4. Error translation at a single point

```mermaid
graph LR
    subgraph "Thrown in the domain and the boundary"
        E1["ValidationError"]
        E2["AuthError"]
        E3["ForbiddenError"]
        E4["NotFoundError"]
        E5["ConflictError"]
        E6["Unexpected provider failure"]
    end
    E1 --> MAP["toApiError()<br/>the single translation point"]
    E2 --> MAP
    E3 --> MAP
    E4 --> MAP
    E5 --> MAP
    E6 --> MAP
    MAP --> OUT["One error shape:<br/>code, message, requestId, details"]
    MAP --> LOG["Structured log<br/>business at warn, operational at error"]
```

**What this represents.** Where every failure becomes a client-visible response.

**Significant elements.** Six sources, one mapper, one output shape. `code` is stable and machine-readable; `message` is actionable and contains no internals; `requestId` correlates to the log; `details` carries field-level validation specifics and nothing else. The two log lines differ on purpose: a business failure is a normal outcome, an operational error is a defect.

**Why the design makes sense.** Translation scattered across handlers cannot be enforced — each new route is a chance to invent another shape, and every client then branches. One mapper makes "one error shape across the API" a property of the code rather than a review aspiration (`error-handling.md` §4.3).

**Variants.** Framework error middleware is the same single point with different plumbing; what matters is that domain errors are typed (not matched on strings) and that exactly one place converts them. Add the `requestId` at the edge, before the domain runs, so even a panic produces a correlatable response.

## 5. The authentication session sequence

```mermaid
sequenceDiagram
    participant U as User
    participant H as Route handler
    participant K as KDF argon2id
    participant ST as Session store
    participant CK as Cookie

    U->>H: POST /login with email and password
    H->>K: verify(storedHash, plain) constant time
    alt match
        H->>ST: INSERT sha256(token), expiry, user id
        ST-->>H: session row
        H->>CK: __Host-session, HttpOnly, Secure, SameSite=lax
        CK-->>U: cookie set
        H-->>U: 200, session established
    else mismatch
        H-->>U: 401, identical body and timing to "no such user"
    end
    U->>H: logout with the same cookie
    H->>ST: DELETE by hashed token
    H->>CK: clear with the same attributes
    H-->>U: 200
```

The point of the logout leg is that the deletion is server-side: a `clearCookie` with no session removal leaves a token that still works if it is ever replayed. Verify it with a real request bearing the logged-out token — it must return 401.

**What this represents.** A credential becoming a session, and that session ending.

**Significant elements.** The KDF is the only thing that sees the plaintext, and the comparison is constant-time. The store holds `sha256(token)`, never the token. The cookie carries `HttpOnly` (no XSS read), `Secure` (no cleartext), `SameSite=lax` (no cross-site POST), and the `__Host-` prefix (no wider scope possible). Logout deletes a row before clearing a cookie.

**Why the design makes sense.** A session is a capability. Storing it hashed means a leaked dump contains no usable credential; setting the flags deliberately means each deviation is a named risk rather than an oversight (`authentication.md` §5).

**The three invalidation triggers, and why they converge on one column.**

```mermaid
graph TB
    L["Logout"] --> V["sessions_valid_after = now()"]
    P["Password change"] --> V
    R["Permission change or downgrade"] --> V
    V --> CHK["Every request: session.created_at >= users.sessions_valid_after"]
    CHK -->|"true"| OK["Session still valid"]
    CHK -->|"false"| NO["401, the check runs on every request"]
```

**What this represents.** One mechanism covering three events that must each kill existing sessions.

**Significant elements.** `sessions_valid_after` is one column, checked on every request against the session's own creation time. A logout, a password change, and a permission downgrade all bump it.

**Why the design makes sense.** Deleting rows per session does not scale and does not cover sessions you did not enumerate. One timestamp is O(1) to write and covers every session including ones issued after an attacker's login. The reason it must be a server-side column rather than a client-side flag is the next-request rule: a downgrade applies to the next request, not the next login.

**Variants.** Split access and refresh tokens when a third party must verify a claim; then refresh rotates and reuse detection revokes the family. Do not use a JWT as your own session — an unrevocable token is a logout that only works from the browser (`authentication.md` §4).

## 6. Authorization: route-level and object-level

```mermaid
graph TB
    subgraph "Route-level only — the IDOR shape"
        A1["authenticate middleware"] --> A2["findById(id)"]
        A2 --> A3["Return the row"]
    end
    subgraph "Route-level plus object-level"
        B1["authenticate plus requireAdmin"] --> B2["findByIdForTenant(id, tenantId)"]
        B2 -->|"no row"| B3["404, indistinguishable from nonexistent"]
        B2 -->|"row"| B4["Proceed"]
    end
```

**What this represents.** The difference between protecting a route and protecting an object.

**Significant elements.** The top row protects the route: a stranger gets 401 and believes the endpoint is safe. `findById` answers "does this row exist," and the handler needed "does this row exist for this user." The bottom row folds ownership into the predicate, so the wrong row cannot be returned. `403` in the denied branch is deliberately shown as `404`: where disclosure matters, unauthorized and nonexistent must be the same status, body, and timing.

**Why the design makes sense.** A middleware that runs before the handler cannot see the row, so a middleware-only design fails object-level checks by construction. An `if (invoice.ownerId !== user.id)` after the fetch *works*, but it is one place, and one place is one forgotten refactor from being deleted. Folding the predicate into the query makes the wrong shape impossible rather than forbidden.

**Variants.** Express the predicate in the database as row-level security (`schema-design.md` §6) when multiple services touch the same tables — but choose deliberately, and never treat RLS as a substitute for the application check or the reverse. Test the denied path with a real request; a check that exists and has never refused anything is not a control.

## 7. Idempotency at an acting endpoint

```mermaid
sequenceDiagram
    participant C as Client
    participant H as Route handler
    participant DB as PostgreSQL

    C->>H: POST /orders with Idempotency-Key 8f3a
    H->>DB: BEGIN
    H->>DB: SELECT order WHERE idempotency_key = '8f3a'
    alt already exists
        DB-->>H: existing order
        H-->>C: 200 with the original order, no duplicate
    else new
        H->>DB: INSERT order, items, outbox
        DB-->>H: COMMIT
        H-->>C: 201 created
    end
    C->>H: retry after a timeout, same key
    H->>DB: SELECT order WHERE idempotency_key = '8f3a'
    DB-->>H: the same order
    H-->>C: 200, same body as the first success
```

**What this represents.** Why a retry cannot create a second order.

**Significant elements.** The key belongs to the caller, so a genuine second order is distinguishable from a retry. The check and the insert share one transaction, which is the only thing that prevents two concurrent retries from both seeing "not found" and both inserting. The outbox insert rides the same transaction, so the event cannot outlive or precede the order.

**Why the design makes sense.** The two-generals problem is unsolvable; the engineering answer is to accept the uncertainty, make the action idempotent, and make the queryable result the resolution (`skills/system-design/references/distributed-systems.md` §2). A check outside the transaction races. A key the server generates conflates a retry with a new intent.

**Variants.** Apply the same shape at the job boundary with a unique constraint on `idempotency_key` in a `job_results` table (`background-jobs.md` §3) — a check-then-act read is a race under concurrent consumers, and the race sends the email twice.

## 8. The background job lifecycle

```mermaid
stateDiagram-v2
    [*] --> pending: enqueued in the same transaction as the business write
    pending --> running: claimed with FOR UPDATE SKIP LOCKED
    running --> done: effect committed, then acknowledged
    running --> pending: lease expired, worker died, visibility timeout
    running --> retry_scheduled: transient failure, backoff with jitter
    retry_scheduled --> running: run_after reached
    running --> dead: permanent failure or attempts exhausted
    dead --> pending: explicit, tested reprocessing operation
    done --> [*]
```

**What this represents.** Every state a durable job can occupy, and the transitions that are design decisions rather than accidents.

**Significant elements.** The first transition is an outbox write, not a broker publish: the job and the business change commit together, so a crash cannot lose one without the other. `running` has three exits — success, a lease expiry that puts it back in the queue, and a classified retry. `dead` is a to-do list, not a trash can.

**Why the design makes sense.** The lease exists because a worker that dies mid-job must not leave the row in `running` forever; the "stuck in running" queue that grows by one every incident is exactly the failure this prevents. The classification exists because retrying a deterministic failure forever converts a bug into an outage. The transition back from `dead` is explicit because reprocessing is an operation with an owner, not a script written at 2am.

**Variants.** An in-process scheduler is enough when losing one tick is harmless and nothing must survive the process — and it is wrong the moment the second instance deploys. Cron is enough when overlap is impossible; use a lock if it is not. A dedicated broker is a Level 3 operational dependency and is justified by volume, fan-out, or cross-service topology stated as a number (`background-jobs.md` §2, §9).

## 9. Read/write splitting

```mermaid
graph LR
    subgraph "Reads"
        R1["List, dashboard, export, search"] --> REPL[("Read replica<br/>eventually consistent")]
        R2["Read-your-writes: the row just saved"] --> PRIM[("Primary PostgreSQL<br/>source of truth")]
        R3["Any authorization decision"] --> PRIM
    end
    subgraph "Writes"
        W1["Every write"] --> PRIM
    end
    PRIM -->|"streaming replication, lag measured and alerted"| REPL
```

**What this represents.** Which reads may be stale-tolerated and which may not.

**Significant elements.** Two read classes and one write class. `R1` is the class a replica serves. `R2` and `R3` go to the primary: the first because a user who saves and reloads will not accept their own data disappearing, the second because a stale permission check is a security defect, not a latency one. The dashed edge is replication, with lag as a measured quantity rather than an assumption.

**Why the design makes sense.** A replica does not help writes and does not help point lookups the primary serves in microseconds. Splitting reads before a measurement just adds a failure mode. When you do split, the read-your-writes answer is a routing decision in the application — a watermark until `pg_last_xact_replay_timestamp()` catches up, or a session that reads the primary for a bounded interval — not a replica setting.

**Variants.** Vertical scaling first whenever it buys the time you need; it is one change and one deploy. Connection pooling is the constraint that actually binds: 8 instances × pool 10 plus 2 workers plus a migration runner exceeds a default `max_connections` of 100 long before the CPU does (`scalability.md` §4).

## 11. Failure modes

- **Reading the layered shape as a pipeline.** The diagram shows responsibility, not control flow. A handler that skips validation because "the diagram has it after auth" is wrong.
- **Treating the single error-translation point as optional.** Scattering `toApiError` calls across handlers is the defect this diagram exists to prevent.
- **Assuming the diagram shows every call.** An unlabelled arrow is not an absent dependency; it is one the diagram did not draw. Check the code.
- **Believing the IDOR shape is the correct shape** because both appear in the same figure. One of them is the bug.
- **Reading the background-job state diagram as complete.** Retry and DLQ behaviour not shown still exists and still needs a test.
- **Using the read/write split diagram to justify a split you have not measured.**

## 12. Related documents

| Document | Relationship |
|---|---|
| `skills/backend/references/api-design.md` | §2 the layered shape diagrammed in §3; §3 the error contract in §4; §6 idempotency |
| `skills/backend/references/authentication.md` | The session sequence and the three invalidation events in §5 |
| `skills/backend/references/authorization.md` | Route-level versus object-level, and the IDOR shape in §6 |
| `skills/backend/references/error-handling.md` | §4.3 the single translation point; §2 the required cases per route |
| `skills/backend/references/background-jobs.md` | The job lifecycle in §8: claiming, leases, backoff, dead-lettering |
| `skills/backend/references/scalability.md` | §5 read replicas and read-your-writes; §4 pooling, in §9 |
| `skills/database-engineering/references/transactions.md` | §7 the outbox; §2 the isolation levels the diagrams assume |
| `skills/system-design/references/distributed-systems.md` | §2 two generals and idempotency; §5 circuit breakers |
| `RULEBOOK/COMMUNICATION.md` §5 | The rule that governs every diagram in this file |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §6 | Stage 5, which requires these diagrams exist and are explained |