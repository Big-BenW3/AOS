# Authentication and Session Management

Authentication answers one question: **whose credential is this, and is it still valid?** Every rule below exists because getting that answer wrong is the failure that costs the most — a credential is the key to everything the authorization system then decides.

`RULEBOOK/SECURITY.md` §6 is the authority; this document is its implementation depth.

## 1. The governing rule

> **Identity comes from a verified credential, never from a field the client set.**

`{"userId": "admin"}` in a request body, an `X-User-Id` header, a `?role=admin` query parameter, or a JWT you never checked the signature of are all *claims*. A claim is not identity. Identity is what remains after a credential has been verified against server-held state.

```ts
// Bad: identity asserted by the client
app.get("/api/v1/me", async (req, res) => {
  const user = await db.users.findById(req.query.userId);   // anyone, any id
  res.json(user);
});

// Good: identity resolved from a verified session, then trusted inside the request
app.get("/api/v1/me", { preHandler: authenticate }, async (req, res) => {
  res.json(toUserResponse(req.user));   // req.user came from the session lookup
});
```

## 2. Password storage

Use a current, memory-hard KDF. Nothing else.

| KDF | Parameters (OWASP Password Storage Cheat Sheet) | Notes |
|---|---|---|
| **argon2id** | m=19456 (19 MiB), t=2, p=1 | The default choice. Memory-hard, so GPU/ASIC attack cost is high |
| **scrypt** | N=2^17 (131072), r=8, p=1 | Acceptable; argon2id preferred. N, r, p trade off: N=2^15 (32 MiB) is only equivalent at p=3, so do not halve N and leave p=1 |
| **bcrypt** | work factor 10 minimum (OWASP); larger as the verification server's performance allows | Acceptable, but OWASP now scopes it to *legacy* systems where argon2 and scrypt are unavailable. "12 for new deployments" is a house practice, not an OWASP figure — measure it on your own server. Max input 72 bytes on most implementations: cap password length in the schema (`validation.md` §7) |
| **PBKDF2-HMAC-SHA-256** | 600,000 iterations (SHA-512: 220,000; SHA-1: 1,400,000) | Not the first choice, but the required answer where FIPS-140-validated implementations must be used (NIST SP 800-63B-4 / OWASP) |
| Plain SHA-256, MD5, a custom scheme | — | **Never.** A plain hash is a lookup-table hit, not a password store |

```ts
import argon2 from "argon2";

// Cost parameters are a deployment decision, not a library default you inherit
const HASH_OPTIONS = {
  type: argon2.argon2id,
  memoryCost: 19456,      // 19 MiB
  timeCost: 2,
  parallelism: 1,
};

export async function hashPassword(plain: string): Promise<string> {
  return argon2.hash(plain, HASH_OPTIONS);
}

export async function verifyPassword(hash: string, plain: string): Promise<boolean> {
  return argon2.verify(hash, plain);   // parses the parameters from the stored hash
}
```

Two rules that follow from the library, not from preference:

- **Store the parameters in the hash string.** `argon2.verify` and `bcrypt.compare` read them from the stored value, so raising the cost later only affects newly written hashes — and old hashes keep verifying. Rehash on successful login when the parameters change.
- **Prefer a native binding.** A pure-JavaScript or pure-Python KDF runs on the event loop / holds the GIL for the full cost (`skills/backend/references/typescript-backends.md` §7, `python-backends.md` §8). `argon2`, `bcrypt`, and `argon2-cffi` release it.

Never store a reversible encryption of a password, never log one, and never compare with `===`.

## 3. Constant-time comparison

Any comparison of a secret — a password hash, a reset token, an API key, a webhook signature — must take the same time whether it matches or not. A `===` on strings returns at the first differing byte, and that timing difference is measurable remotely.

```ts
import { timingSafeEqual } from "node:crypto";

// Bad: returns at the first mismatched byte
if (providedToken === storedToken) { /* ... */ }

// Good: constant time, and length-normalized so the compare always runs
export function safeEqual(a: string, b: string): boolean {
  const ab = Buffer.from(a, "utf8");
  const bb = Buffer.from(b, "utf8");
  if (ab.length !== bb.length) {
    // Compare against a dummy of the same length so the branch is not the oracle
    timingSafeEqual(ab, ab);
    return false;
  }
  return timingSafeEqual(ab, bb);
}
```

`crypto.timingSafeEqual` throws on length mismatch, which is itself a timing signal — normalize the length first. In Python, `hmac.compare_digest` is constant-time for both `str` and `bytes`; `secrets.compare_digest` is an alias.

Verify the HMAC of a webhook over the **raw body**, before parsing — and compare that signature with a constant-time function.

## 4. Token entropy and storage

A session token is a capability. Treat it like one.

- **Generate from a cryptographic source only.** 32 bytes (256 bits) from `crypto.randomBytes` or `secrets.token_urlsafe(32)`. Never `Math.random()`, `Date.now()`, a counter, or a UUID built from a timestamp (`RULEBOOK/SECURITY.md` §8).
- **Make it opaque.** The client should learn nothing from the token's bytes — no embedded user id, no role, no expiry it can read.
- **Store it hashed server-side.** Write `SHA-256(token)` to the session table, not the token. A database dump or a leaked backup then contains no usable credential.
- **A bearer token is a bearer credential.** It is a password with a shorter memory. Keep it out of URLs (which end up in logs, referrers, and browser history), out of logs, and out of error messages.

```ts
import { createHash, randomBytes } from "node:crypto";

export function newSessionToken(): { token: string; tokenHash: string; expiresAt: Date } {
  const token = randomBytes(32).toString("base64url");
  const tokenHash = createHash("sha256").update(token).digest("hex");
  return { token, tokenHash, expiresAt: new Date(Date.now() + 30 * 24 * 3600 * 1000) };
}
```

**On JWTs.** A signed JWT is not a session. It is a claim you cannot revoke before its `exp` without a server-side lookup — so you do the lookup anyway, and now you have an opaque token with worse properties. Use a JWT when a *third party* must verify a claim (an ID token from an identity provider, a short-lived service-to-service assertion with a known JWKS) and use an opaque server-side session for your own users. If you do use a JWT for your own sessions, it needs a revocation list, which means the database, which means it was not stateless.

## 5. Cookie flags and what each deviation means

```ts
reply.setCookie("session", token, {
  httpOnly: true,                                  // not readable from JavaScript
  secure: true,                                    // not sent over plaintext
  sameSite: "lax",                                 // not sent on cross-site POSTs
  path: "/",
  maxAge: 30 * 24 * 60 * 60,                       // seconds; the session's own window
  // domain: omit — a Domain attribute widens the cookie to every subdomain
});
```

Every attribute is a decision, and each omission has a specific meaning:

| Attribute | Deviation means |
|---|---|
| `HttpOnly` | An XSS anywhere in the app reads the session token and sends it to an attacker. No mitigating measure compensates |
| `Secure` | The token travels in cleartext on any HTTP request — a captive portal, a stale bookmark, a mixed-content page |
| `SameSite` | Without it the cookie is sent on cross-site requests, which is the precondition for CSRF. `SameSite=None` **requires** `Secure` and re-opens CSRF entirely |
| `Domain` | A `Domain=example.com` cookie is sent to every subdomain, so one compromised subdomain reads every session |
| `__Host-` prefix | `__Host-Session` requires `Secure`, `Path=/`, and no `Domain`. Use it — it makes a wider-scoped cookie impossible to set |

The CSRF consequence: with cookie-based auth, `SameSite` alone is not enough for a state-changing request. Add a synchronizer token or a `Origin`/`Sec-Fetch-Site` check (`RULEBOOK/SECURITY.md` §10).

## 6. Token lifetimes and refresh

| Credential | Lifetime | Rationale |
|---|---|---|
| Access token (if you split them) | 5–15 minutes | Short enough that a theft is a narrow window |
| Refresh token | Days to weeks, **rotating**, stored hashed, with reuse detection | Long enough to be usable, revocable |
| Opaque session cookie | Idle timeout 30 min – 24 h, absolute timeout 7–30 days | Idle bounds the stolen-cookie window; absolute bounds the never-log-out case |
| Password reset token | 15–60 minutes, single use | A reset link that lives for a week is a permanent key |
| Email verification token | Days, single use | Lower consequence, but still single use |
| API key (a user-created long-lived credential) | Until explicitly revoked | Needs a revocation story — an admin list and a delete button |

Refresh rotation is not optional for a split-token design: on every use of a refresh token, issue a new one and invalidate the old. If a **revoked** refresh token is presented, treat it as theft — the token was replayed, so revoke the whole session family and alert the user.

```ts
async function refresh(refreshToken: string): Promise<Session> {
  const session = await sessions.findByHash(sha256(refreshToken));
  if (!session) throw new AuthError("invalid_refresh_token");
  if (session.revokedAt) {
    // A revoked token was replayed: revoke every session in this family.
    await sessions.revokeFamily(session.familyId);
    logger.warn({ event: "auth.refresh_reuse", familyId: session.familyId });
    throw new AuthError("invalid_refresh_token");
  }
  return sessions.rotate(session);   // new token, old one revoked, in one transaction
}
```

## 7. Invalidation — logout, password change, permission change

A session that survives these three events is a defect, and each one has a specific mechanism:

| Event | Required effect | Mechanism |
|---|---|---|
| **Logout** | This session ends now | Delete the session row; clear the cookie with the same attributes it was set with |
| **Password change** | Every session ends, not just the current one | Delete all sessions for that user, or bump a `sessions_valid_after` timestamp |
| **Permission change** | Elevated sessions end before the elevation expires | Same: revoke on write, or bump a version the token check reads |
| **Account compromise** | Everything ends, including refresh tokens | Revoke the whole session family and force a re-login |

The `sessions_valid_after` pattern is the one that scales, because it is one column:

```ts
async function revokeAllSessions(userId: UserId, except?: SessionId): Promise<void> {
  await db.none(
    `UPDATE sessions SET revoked_at = now()
      WHERE user_id = $1 AND revoked_at IS NULL AND id <> $2`,
    [userId, except ?? null],
  );
  await db.none(
    "UPDATE users SET sessions_valid_after = now() WHERE id = $1",   // belt and braces
    [userId],
  );
}
```

**Logout is a server-side state change, not a client-side cookie delete.** A `res.clearCookie` with no session deletion leaves a token that still works if it is ever replayed. Verify the denied path: a request bearing the logged-out token must return 401 (`skills/backend/references/authorization.md` §6).

## 8. Rate limiting and brute-force protection

Authentication endpoints are rate limited per account *and* per IP, with a backoff that outlasts the attacker's patience.

```ts
const loginLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 10,                       // per IP
  keyGenerator: (req) => clientIp(req),
  handler: (req, res) => {
    logger.warn({ event: "auth.rate_limited", ip: clientIp(req) });
    res.code(429).send({ code: "rate_limited", message: "Too many attempts. Try later.", retryAfter: 900 });
  },
});
```

Rules that follow:

- **Two limiters, not one.** Per-IP stops a distributed attack on one account; per-account stops one account being hammered from a botnet.
- **Never reveal whether the account exists.** Same status, same body, same timing for "no such user" and "wrong password" (`RULEBOOK/SECURITY.md` §11).
- **Lockout is a denial-of-service if it is permanent.** Prefer exponential backoff on the account and a CAPTCHA over a hard lock, or an attacker locks out a real user by guessing wrong on purpose.
- **Rate limit the password-reset endpoint too** — it is an email-sending surface and an account-enumeration one.
- **Count and log failures.** Authentication successes and failures are security-relevant events (`RULEBOOK/SECURITY.md` §11).

## 9. MFA: TOTP and WebAuthn

Required for administrative and high-value accounts, sized by the threat model (`RULEBOOK/SECURITY.md` §2).

**TOTP (RFC 6238).** A shared secret, 6 digits, 30-second step, verified with a window of ±1 step to absorb clock drift. The 30-second step is the RFC's own default (§4.1, restated §5.2); the ±1 window matches its "at most one time step is allowed as the network delay" (§5.2). The digit count is *not* in the RFC — it is a system parameter, and its reference implementation prints 8-digit test vectors; 6 digits is the authenticator-app de facto. Choose it for interop and record that you did. The 20-byte secret follows §5.1's "keys SHOULD be of the length of the HMAC output" for HMAC-SHA-1.

```ts
import { createHmac, randomBytes } from "node:crypto";

function hotp(secret: Buffer, counter: bigint): number {
  const buf = Buffer.alloc(8);
  buf.writeBigUInt64BE(counter);
  const digest = createHmac("sha1", secret).update(buf).digest();
  const offset = digest[digest.length - 1] & 0x0f;
  const bin = (digest[offset] & 0x7f) * 2 ** 24
    + digest[offset + 1] * 2 ** 16
    + digest[offset + 2] * 2 ** 8
    + digest[offset + 3];
  return bin % 1_000_000;
}

// 160-bit secret, base32-encoded for the authenticator app
const secret = randomBytes(20);
```

Two things a naive TOTP implementation gets wrong, both exploitable:

- **No replay protection.** A code is valid for 30 seconds and can be captured and reused within that window. Store the last successfully used time-step and reject anything at or before it.
- **The secret is a credential.** Encrypt it at rest with a key held outside the database, never log it, and never return it after enrollment.

**WebAuthn / passkeys.** Prefer it where you can: it is phishing-resistant by construction (the credential is bound to the origin), it has no shared secret to phish or replay, and the browser does the ceremony. Enrollment is `navigator.credentials.create()`, assertion is `navigator.credentials.get()`, and the server stores a public key plus a signature counter — verifying the counter increments to detect a cloned authenticator.

**Recovery codes are the real weak point.** Generate ten single-use codes, store them hashed, display them once at enrollment, and treat "use a recovery code" as an event worth alerting on.

## 10. OAuth / OIDC and its failure modes

The authorization code flow, and nothing else, for a server-side application.

```text
1. Client → /authorize?response_type=code&client_id=...&redirect_uri=...&state=...&code_challenge=...&code_challenge_method=S256
2. User authenticates with the provider
3. Provider → your redirect_uri with ?code=...&state=...
4. Your server exchanges code + code_verifier for tokens, server-to-server
5. Your server validates the ID token, then establishes ITS OWN session
```

The failure modes, each of which has shipped in production:

| Failure | Control |
|---|---|
| **No `state`, or a `state` that is not checked** | CSRF on the callback: the attacker's code is linked to the victim's account. Generate a random `state`, store it server-side, and compare on return |
| **No PKCE on a public client** | An intercepted authorization code is redeemed by the attacker. Always S256, even for confidential clients |
| **Redirect URI matched loosely** | An allowlist and an **exact** match. Prefix matching and open redirects turn your callback into a token-exfiltration endpoint |
| **Implicit or hybrid flow** | Deprecated. Tokens in URLs land in logs and history |
| **ID token not validated** | Check `iss`, `aud`, `exp`, `iat`, and `nonce` against the provider's published JWKS. An unvalidated ID token is an assertion from an attacker |
| **The provider's token used as your session** | Exchange it, then issue your own session. Otherwise you have no logout and no revocation |
| **Token exchange in the browser** | The code and the client secret belong on the server. A browser-visible client secret is not a secret |

The step that matters most architecturally: **you own the session after the callback.** The provider authenticated the user once; your session is your own credential, with your own lifetime, your own invalidation, and your own logout.

## 11. The negative-path test

For each of these, an actual request must produce a refusal — reasoned about as a design, verified as delivery evidence (`RULEBOOK/SECURITY.md` §15, `RULEBOOK/DELIVERY-STANDARDS.md` §5):

```text
No credential                          → 401, generic body
Expired session cookie                  → 401, and the session is not revived
Revoked session (post-logout)           → 401
Revoked session (post-password-change)  → 401
Session after permission downgrade      → 403, without the cached role honored
Malformed / tampered token              → 401, never 500
Reused refresh token                    → 401, and the family is revoked
Replayed TOTP code                      → 401
Wrong password, no such user            → identical response, identical timing
```

"The check exists" is not evidence. The request and its response are.

## 12. Reference URLs

| Technology | Reference |
|---|---|
| OWASP Password Storage Cheat Sheet | https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html |
| OWASP Session Management Cheat Sheet | https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html |
| OWASP Authentication Cheat Sheet | https://cheatsheetseries.owasp.org/cheatsheets/Authentication_Cheat_Sheet.html |
| RFC 6238 — TOTP | https://www.rfc-editor.org/rfc/rfc6238 |
| WebAuthn Level 2 | https://www.w3.org/TR/webauthn-2/ |
| OAuth 2.1 (draft) / RFC 7636 PKCE | https://www.rfc-editor.org/rfc/rfc7636 |
| OpenID Connect Core 1.0 | https://openid.net/specs/openid-connect-core-1_0.html |

## 13. Review checklist

- [ ] Passwords stored with argon2id (or scrypt/bcrypt) at stated cost parameters; never a plain hash. PBKDF2 is acceptable only where FIPS-140 validation is required, at 600k iterations for HMAC-SHA-256.
- [ ] Every secret comparison is constant-time and length-normalized.
- [ ] Tokens are 256-bit, opaque, generated from a cryptographic source, and stored hashed.
- [ ] Cookie flags set deliberately, with a stated reason for every deviation; `__Host-` prefix used.
- [ ] Access/session lifetimes short; refresh rotates and detects reuse.
- [ ] Logout, password change, and permission change each invalidate existing sessions server-side.
- [ ] Authentication endpoints rate limited per IP and per account; failures logged.
- [ ] MFA enforced for administrative and high-value accounts; TOTP replay-protected.
- [ ] OAuth: `state` generated and verified, PKCE S256, exact redirect match, ID token validated, own session issued.
- [ ] No authorization decision reads a client-supplied field.
- [ ] Every row of §11 exercised with a real request, and the responses captured.

## Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §6 the requirements this document implements; §8 crypto and randomness; §11 timing and disclosure; §15 the review |
| `skills/backend/references/authorization.md` | What happens once identity is established — per object, per request |
| `skills/backend/references/validation.md` | The boundary the credentials arrive through |
| `skills/backend/references/api-design.md` | §6 idempotency, rate limits, CSRF; §7 handler shape |
| `skills/backend/references/error-handling.md` | Auth failures as business failures, distinguishable by code |
| `skills/backend/references/typescript-backends.md`, `python-backends.md` | Where the KDF runs so it does not block the process |
| `skills/database-engineering/references/schema-design.md` | §6 RLS — authorization expressed in the database |

## Failure modes

- **A SHA-256 of a password**, because "it's hashed." It is a lookup-table hit, not a password store.
- **`===` on a reset token or an API key**, leaking the match byte by byte through timing.
- **A session token built from a user id and a timestamp**, so it is predictable and readable.
- **Storing the raw session token in the database**, so one leaked dump is every live session.
- **A JWT used as a session token**, so logout is a client-side cookie delete and the token keeps working until `exp`.
- **A cookie without `HttpOnly`**, so one XSS anywhere exfiltrates every session.
- **`SameSite=None` without `Secure`**, which browsers reject and which re-opens CSRF when they do not.
- **`res.clearCookie()` with no session deletion**, so the logged-out token still works if replayed.
- **A password change that invalidates only the current session**, leaving the attacker's session alive.
- **A role read from the JWT on every request without a server-side check**, so a downgrade takes effect at the next login.
- **Login that answers "no such user" and "wrong password" differently**, so the endpoint is an account-enumeration oracle.
- **A permanent lockout after N failures**, which is a denial-of-service an attacker triggers at will.
- **A TOTP code accepted twice**, because the time step was not remembered.
- **An OAuth callback with no `state` check**, so a forged code is linked to a victim's account.
- **An OAuth redirect URI matched by prefix**, so an attacker's path qualifies.
- **The provider's ID token used as the application session**, so there is no logout and no revocation.
- **The denied path never tested** — the check exists in a middleware nobody has exercised with a real revoked session.