# Security

**Purpose** — Establish security as a fundamental engineering responsibility with universal, enforceable expectations, and define what must be checked before delivery.

**Scope** — Always on for any work involving an attack surface, data, or a user. Applies at Lifecycle Stages 5, 6, 7, and 8, and is a required review for backend services, APIs, databases, authentication systems, and third-party integrations.

**Precedence** — **Below CORE only. Above every other document, including the LIFECYCLE, convenience, deadlines, and style.** Where any other rule appears to conflict with a security rule here, the security rule holds and the conflict is reported to the Owner.

---

## 1. The security posture

Security is not a phase, a checklist, or a separate pass. It is a property of the design and the implementation, decided at Stage 5 and verified at Stage 7.

**The three governing rules:**

1. **The server is the only boundary that matters.** Everything a client sends is hostile input — from a user, a browser, a mobile app, a webhook, or your own frontend.
2. **Defence in depth on anything sensitive.** Authentication, authorization, validation, and logging each catch what the others miss. Do not rely on one.
3. **Proportionality.** Controls are sized to the actual threat model. A public read-only page and a payment system do not warrant identical treatment — but the payment system gets the full set, and the read-only page still gets its input validated and its output encoded, because those are cheap and universal.

**What this document is not:** a threat-modelling manual or an incident-response plan. It is the floor below which no delivery may go.

---

## 2. Threat model first

Before adding controls, answer these three. They determine what is proportionate.

1. **What is the valuable asset?** User data, credentials, money, availability, internal data, reputation.
2. **Who would attack it, and how?** Anonymous internet users, authenticated abusers, malicious insiders, opportunistic scanners, supply chain.
3. **What is the impact of compromise?** Data breach, financial loss, service outage, regulatory exposure, loss of trust.

Controls follow from the answers. Controls that do not map to an asset and an attacker are theatre.

---

## 3. Authorization and access control

### 3.1 The absolute rule

> **Frontend validation and UI visibility are never authorization.**

Hiding a button, disabling a form field, gating a route in a client app, or omitting a link is a *usability* feature. It is not a security control. Every sensitive operation must be authorized **server-side**, on every request, based on server-held state.

The client can be bypassed in minutes with a modified request. Assume every client is hostile.

### 3.2 Required behaviour

| Rule | Detail |
|---|---|
| **Authorize every request** | On the server, per endpoint, per operation. Not once at login, not on the page, not in middleware alone. |
| **Check the object, not just the route** | "Can this user read *this specific* record" is a different check from "can this user hit this endpoint." IDOR (insecure direct object reference) is the commonest auth bug in real systems. |
| **Deny by default** | A new endpoint has no access until explicitly granted. Never an allow-by-default list. |
| **Server-side state only** | Role and permission decisions use server-held data, never a claim, header, or field the client can set. |
| **Explicit authorization model** | State the model: RBAC, ABAC, ownership, or a combination. Do not leave it implicit in route order. |
| **Test the negative path** | For each protected operation, verify the unauthorized case actually returns 403/404 — not just that the authorized case works. |

```ts
// Bad: authorization decided by the client, checked once, on the wrong object
app.get("/api/invoices/:id", requireAuth, async (req, res) => {
  const invoice = await db.invoices.findById(req.params.id);   // no ownership check
  res.json(invoice);
});

// Good: server-side, per-object, deny-by-default, negative path tested
app.get("/api/invoices/:id", requireAuth, async (req, res) => {
  const invoice = await db.invoices.findByIdForUser(req.params.id, req.user.id);
  if (!invoice) return res.status(404).end();                   // not "found for this user"
  res.json(invoice);
});
```

---

## 4. Input validation

> **Validate at every boundary, on the server, with a schema. Always.**

**Rules:**
- **Validate on the server, always.** Client-side validation is for user experience and bandwidth. It is never a substitute (see §3.1).
- **Validate against an allowlist, not a blocklist.** Define what is acceptable; do not enumerate what is forbidden. Blocklists always miss a case.
- **Validate type, shape, range, and format.** Length, bounds, format, required/optional, unexpected fields rejected or stripped.
- **Validate once, at the boundary.** Then treat the data as trusted *in shape* within that boundary. Re-validating the same invariant in three layers means three places to fix and a false sense of depth (see CODE-QUALITY §5.1).
- **Reject unknown fields** on APIs that must not silently accept extras.
- **Validate files by content, not extension** — magic bytes, size, and dimensions where relevant. See §9.
- **Check business invariants** too: a valid-format quantity of `-5` is still invalid if the domain requires positive.

**Boundaries requiring validation:** HTTP request bodies, query and path parameters, headers used as input, cookies, file uploads, message-queue payloads, webhook payloads, environment variables, third-party API responses, database rows from an untyped source, `JSON.parse` output.

---

## 5. Output encoding and injection prevention

Encode on output, for the target context. A value safe in HTML is not safe in a URL, an attribute, JavaScript, a shell, or a SQL string.

| Threat | Control |
|---|---|
| **SQL injection** | Parameterized queries or a properly used ORM — never string concatenation or template interpolation into SQL. Never interpolate table or column names; use an allowlist. |
| **XSS** | Escape/encode for the output context. Prefer framework auto-escaping. Never `innerHTML` with untrusted data; never `eval`, `new Function`, or dynamic script construction. `dangerouslySetInnerHTML` requires sanitization with a vetted library and a comment justifying it. |
| **Command injection** | Avoid shell execution of dynamic strings. Use argument arrays, never a shell with concatenated input. |
| **Path traversal** | Normalize and confine to an allowlisted base directory. Reject `..`, absolute paths, and symlink escapes. |
| **LDAP / XML / template injection** | Parameterized or safely-templated APIs; disable external entity resolution for XML. |
| **SSRF** | Validate and allowlist outbound URLs; block internal/private IP ranges and DNS rebinding to them; do not follow redirects blindly; do not let user input choose the host. |
| **Open redirect** | Allowlist redirect targets; never redirect to a user-supplied absolute URL without validation. |
| **Header injection** | Reject newlines in header values; use framework APIs that enforce this. |
| **NoSQL injection** | Same principle: never build query objects from raw client input. |
| **Log injection** | Strip newlines from untrusted values before logging. |

---

## 6. Authentication and session management

Owned in depth by `skills/backend/references/authentication.md`; the requirements below are universal.

| Requirement | Rule |
|---|---|
| **Password storage** | A current, memory-hard KDF (argon2id, scrypt, bcrypt) with correct cost parameters. Never a plain hash, never a reversible encryption, never a custom scheme. |
| **Credential comparison** | Constant-time comparison for secrets and tokens. |
| **Session tokens** | Cryptographically random, sufficient entropy, opaque to the client, stored server-side or as signed/encrypted tokens with a server-checkable validity window. |
| **Cookie flags** | `HttpOnly`, `Secure`, `SameSite` set deliberately, with an explicit reason for any deviation. |
| **Token lifetime** | Short-lived access tokens with a defined refresh path. Long-lived credentials need a revocation story. |
| **Session invalidation** | Logout, password change, and permission change must actually invalidate existing sessions. |
| **Brute-force protection** | Rate limiting and lockout on authentication endpoints. |
| **MFA where warranted** | Required for administrative or high-value accounts, per the threat model. |
| **Never trust a client-asserted identity** | Identity comes from a verified credential, not a JSON field. |

---

## 7. Secrets and configuration

- **No secrets in source control.** Not in code, not in comments, not in test fixtures, not in `.env` committed to the repo. `.gitignore` covers the env file; the *example* file contains placeholder values only.
- **Secrets come from the environment or a secret manager** at runtime, not from the image or the bundle.
- **Never log a secret.** Not the value, not a prefix of it. Scrub tokens, keys, and passwords from structured logs.
- **Never return a secret to a client.** API keys, tokens, and internal identifiers stay server-side.
- **Rotate on exposure.** A committed secret is compromised. Rotate first, then scrub history — scrubbing alone does not un-leak it.
- **Fail closed on configuration.** A missing secret is an error at startup, not a silently disabled security feature.
- **Least privilege on every credential**, including database users and third-party API keys.

---

## 8. Cryptography and sensitive data

- **Use vetted, standard primitives.** Never implement a cryptographic primitive, a custom hash, or a custom key schedule. Never roll your own "encryption."
- **Use current algorithms and parameters.** AES-GCM or ChaCha20-Poly1305 for symmetric; RSA-OAEP or ECDH for asymmetric; SHA-256+ or SHA-3 for hashes. Flag anything you find that uses MD5, SHA-1, DES, or ECB mode as a defect to raise.
- **Generate randomness from a cryptographic source only.** `Math.random()`, timestamps, and PIDs are not random.
- **Sensitive data handling:** minimise what is stored, encrypt at rest where warranted, and define a retention and deletion policy. Do not log it, do not put it in URLs (which end up in logs, referrers, and history), and do not send it to third parties without explicit approval.
- **Transport security:** TLS everywhere, including internal service-to-service traffic where the network is not fully trusted. Verify certificates.

---

## 9. File upload security

- **Validate by content**, not by declared type or extension.
- **Enforce size and count limits.**
- **Store outside the web root**, or serve from a separate origin/domain so uploaded content cannot execute in your application's origin.
- **Rename files** to server-generated names; never use client-supplied paths.
- **Never execute or include uploaded content.**
- **Scan where warranted**, and serve with a restrictive `Content-Type` plus `Content-Disposition: attachment` where appropriate.
- **Path traversal** is the failure mode to explicitly test for here.

---

## 10. API security

| Requirement | Rule |
|---|---|
| **Rate limiting** | On authentication, expensive operations, and public endpoints. Sized to the threat model. |
| **Request size limits** | Reject oversized bodies before buffering them. |
| **CSRF** | For cookie-based auth, use `SameSite` plus an anti-CSRF token, or move to a non-cookie auth scheme. |
| **CORS** | Explicit allowlist of origins. Never `*` with credentials. |
| **Verb and content negotiation** | No unexpected method accepted by default. |
| **Serialization** | Serialize explicit fields, never whole internal objects — leaked internal fields are a common and avoidable information disclosure. |
| **Versioned, explicit contracts** | Breaking changes are a decision, not an accident. |

---

## 11. Errors, logging, and information disclosure

- **Fail closed.** An error must not open a path that a success would have closed.
- **Never return internal detail to clients** — stack traces, SQL, internal IPs, file paths, library versions, or user identifiers beyond what the client legitimately owns.
- **Log the detail server-side, scrubbed.** The client sees a generic message and a correlation ID; the log has the specifics.
- **Log security-relevant events:** authentication successes and failures, authorization denials, privilege changes, and sensitive data access. This is what makes an incident investigable.
- **Never log secrets, credentials, tokens, full request bodies, or personal data** beyond what an incident investigation strictly requires.
- **Consistent error responses** so that behaviour does not leak resource existence or internal state through different error codes for the same outcome.

```ts
// Bad: two different answers disclose whether the account exists
if (!user) return res.status(404).json({ error: "No such user" });
if (!await verifyPassword(pw, user)) return res.status(401).json({ error: "Wrong password" });

// Good: one answer, detail stays server-side
if (!user || !(await verifyPassword(pw, user))) {
  logger.warn({ event: "auth.failed", userId: attempted, ip });
  return res.status(401).json({ error: "Invalid credentials" });
}
```

---

## 12. Database and data-layer security

- Least-privilege database roles: the application user is not the superuser, and does not need DDL rights at runtime.
- No dynamic SQL from client input; parameterize everything.
- Encrypt sensitive columns where warranted, with keys held outside the database.
- Row-level security or enforced application-level ownership checks — not one or the other by accident, but a chosen model.
- Backups encrypted and access-controlled, with a tested restore path.
- Connection strings and credentials from the secret store, never hardcoded.

---

## 13. Dependencies and supply chain

- **Inventory dependencies.** Know what ships, including transitive dependencies.
- **Check for known vulnerabilities** before adding a dependency, and periodically after. A new dependency is a permanent security commitment.
- **Prefer fewer, better-maintained dependencies.**
- **Pin and lock** versions; review what an upgrade actually changes before adopting it.
- **No dependency introduced just for convenience** — every one is attack surface you now own (CODE-QUALITY §6).
- **Verify integrity** — packages from official registry sources, lockfiles committed, suspicious package names treated as hostile.

---

## 14. Infrastructure and deployment security

- **Secrets and credentials via the secret manager**, never in images, environment files in the repo, or CI logs.
- **Least-privilege service accounts and IAM roles.**
- **CI/CD pipeline integrity:** protected branches, required checks, no secrets in build logs, pinned action versions.
- **No debug or admin surfaces exposed** to the public internet — no exposed database ports, no debug endpoints, no default credentials, no sample data.
- **Network segmentation:** internal services not publicly reachable by default.
- **Patch and upgrade path** defined for the runtime and OS.
- **Rollback path** that has actually been tested, not merely written down.
- Detail lives in `skills/devops-infrastructure/references/infrastructure-security.md`.

---

## 15. Security review expectations

A security review is **required** before delivery when the work involves any of:

- An authentication, authorization, or session system.
- A new or changed public API surface.
- A database schema change involving personal, financial, or otherwise sensitive data.
- File upload, import, or export.
- A new third-party integration, or new outbound request capability (SSRF surface).
- A new dependency.
- A change to encryption, key handling, or secret storage.
- Anything an unauthenticated user can reach.

**The review itself consists of:**
1. Walking §16's checklist for the affected surface.
2. Verifying each protected operation with an actual unauthorized request — not by reasoning that the check exists.
3. Confirming no secret, token, or internal identifier appears in a response or a log.
4. Confirming error paths fail closed and disclose nothing internal.
5. Recording what was reviewed and what was found, including "nothing found," in the handoff.

---

## 16. Pre-delivery security checklist

Answer every item for the surface you touched. Where an item does not apply, state why.

**Access control**
- [ ] Every sensitive operation authorized server-side, per request, per object.
- [ ] Deny by default; new endpoints are closed until explicitly granted.
- [ ] Negative paths tested with real unauthorized requests.
- [ ] No authorization decision derived from client-supplied data.

**Input**
- [ ] All boundary inputs validated server-side against an allowlist.
- [ ] No dynamic SQL, shell, or file path built from client input.
- [ ] Unknown fields rejected or stripped.

**Output and injection**
- [ ] Output encoded for its target context.
- [ ] No `innerHTML`, `eval`, or unsanitized rich content with untrusted data.
- [ ] Outbound URLs validated against an allowlist (SSRF).
- [ ] No internal detail in any response.

**Auth and sessions**
- [ ] Passwords stored with a current KDF; secrets compared in constant time.
- [ ] Cookie flags set deliberately.
- [ ] Sessions invalidated on logout, password change, and permission change.
- [ ] Authentication endpoints rate limited.

**Secrets and data**
- [ ] No secret in code, tests, fixtures, logs, or repository history.
- [ ] Sensitive data not logged, not in URLs, not returned to clients.
- [ ] Retention and deletion behaviour defined.

**Dependencies and infrastructure**
- [ ] New dependencies vulnerability-checked and justified.
- [ ] Versions pinned and locked.
- [ ] No debug/admin surface publicly exposed.
- [ ] Rollback path defined.

---

## 17. Prohibited behaviours

1. Hiding or disabling a UI element and calling it access control.
2. Validating on the client and skipping the server.
3. Building SQL, shell commands, or file paths by string concatenation with client input.
4. Committing, logging, or returning a secret, token, or key.
5. Implementing a cryptographic primitive or scheme.
6. Using a non-cryptographic random source for a security value.
7. Returning internal error detail or a stack trace to a client.
8. Adding a dependency without a vulnerability and maintenance check.
9. Accepting a file upload by extension or declared MIME type alone.
10. Shipping an authentication, authorization, upload, or new-public-surface change without the §15 review.

---

## 18. Related documents

| Document | Relationship |
|---|---|
| CORE.md | §6.3 makes this document's floor non-negotiable; §7 gives it precedence |
| LIFECYCLE.md | Applied at Stages 5, 6, 7, 8 |
| CODE-QUALITY.md | Validation and error-handling mechanics this document requires |
| DELIVERY-STANDARDS.md | The exit gate; §2 requires verified security behaviour |
| `skills/backend/references/authentication.md`, `authorization.md`, `validation.md`, `error-handling.md` | Implementation depth |
| `skills/devops-infrastructure/references/infrastructure-security.md` | Infrastructure depth |