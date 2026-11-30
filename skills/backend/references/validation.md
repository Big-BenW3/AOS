# Validation

Validation is where the server decides what it is willing to believe. `RULEBOOK/SECURITY.md` §4 is the authority; this document is its implementation depth — the allowlist discipline, the full boundary list, and the distinction between a valid *format* and a valid *business state*.

## 1. The governing rule

> **Validate at every boundary, on the server, with a schema. Always.**

Three aspects of that sentence each carry weight:

**Every boundary.** Not just the request body. A webhook, a queue payload, an environment variable, and a response from a payment provider are all boundaries, and all of them eventually receive something you did not write.

**On the server.** Client-side validation is for user experience and bandwidth — it saves a round trip and gives an instant error. It is never a substitute, because it is trivially bypassed (`RULEBOOK/SECURITY.md` §3.1).

**With a schema.** A hand-written `if (typeof x.age !== "number")` chain is not a schema: it cannot be reused, cannot be tested as a unit, cannot generate documentation, and silently misses the field you forgot to check.

## 2. Allowlist, not blocklist

```ts
// Bad: a blocklist. Always misses a case — and the list is infinite.
const DANGEROUS = ["<script>", "javascript:", "onerror", "../"];
function isSafeFilename(name: string): boolean {
  return !DANGEROUS.some((d) => name.toLowerCase().includes(d));
}
// Passes: "<svg onload=alert(1)>", "jaVasCript:alert(1)", "....//", "\x00"

// Good: an allowlist. Anything not named is refused.
const FILENAME = z.string()
  .regex(/^[a-z0-9][a-z0-9._-]{0,63}$/i, "invalid filename characters")
  .refine((n) => !n.includes(".."), "path separators are not allowed");
```

The blocklist fails because the set of dangerous inputs is unbounded and attacker-controlled; the allowlist succeeds because the set of *acceptable* inputs is bounded and yours. Encodings, case variants, Unicode confusables, and NUL bytes are the standard escape from any blocklist.

The allowlist applies at every level, not just to strings:

- **Fields** — reject unknown fields rather than ignoring them.
- **Values** — a `Literal`/enum/`oneOf`, not "not one of these three bad values".
- **Characters** — a character class the input must match, not a substitution that removes the bad ones.
- **Methods, headers, content types** — an explicit allowlist, never "everything except POST" (`RULEBOOK/SECURITY.md` §10).

## 3. Type, shape, range, and format

Four orthogonal things, all required. A schema library does all four at once; a hand-written check usually does the first and stops.

| Aspect | Question | Example rule |
|---|---|---|
| **Type** | Is it the kind of thing I expect? | `z.string()`, `z.number()`, `z.boolean()`, `z.object({...})` |
| **Shape** | Does it have exactly the fields it should? | `.strict()` — no unknown keys, no missing required keys |
| **Range** | Is the value inside a bound? | `min`, `max`, `minLength`, `maxLength`, `nonnegative`, `multipleOf` |
| **Format** | Does the string match the required syntax? | `z.email()`, `z.uuid()`, `z.url()`, `z.iso.datetime()`, a pinned regex |

```ts
import { z } from "zod";

export const createOrderSchema = z.object({
  items: z.array(z.object({
    productId: z.uuid(),
    quantity: z.int().positive().max(1000),          // range AND type
  })).min(1).max(200),

  currency: z.enum(["EUR", "USD", "GBP"]),            // allowlist, not a blocklist
  couponCode: z.string().regex(/^[A-Z0-9]{4,12}$/).optional(),
  notes: z.string().max(2000).optional(),             // bounded, or it is a storage DoS

  shipTo: z.object({
    country: z.string().length(2).toUpperCase(),     // format
    postcode: z.string().max(16),
  }),

  // Reject anything not named above — the allowlist made executable
}).strict();
```

`.strict()` (Zod) / `extra="forbid"` (Pydantic v2) / `forbidNonWhitelisted` or an explicit allowlist in the body parser is what makes the schema an allowlist of *fields* as well as of values.

**Version-dependent:** the exact spellings above are library- and major-version-specific — `forbidNonWhitelisted` was removed in express-validator 7, `class Config: extra = "forbid"` became `model_config = ConfigDict(extra="forbid")` in Pydantic v2, `.strict()` replaced `.strictObject()` in Zod 3. Verify the pinned major version in the target project before relying on one (`RULEBOOK/PROBLEM-SOLVING.md` §5).

## 4. Validate once at the boundary, then trust the shape

> **Validate once, at the boundary. Then treat the data as trusted *in shape* within that boundary.** (`RULEBOOK/SECURITY.md` §4)

The instinct to re-validate in the service is well-meant and wrong. Re-validating the same invariant in three layers means three places to fix when it changes, and a false sense of depth — the three checks are identical, so two of them protect nothing (`RULEBOOK/CODE-QUALITY.md` §5.1).

```ts
// Bad: the same invariant enforced four times
app.post("/api/v1/orders", async (req, res) => {
  if (typeof req.body.quantity !== "number") return res.status(400).end();   // 1
  const order = await createOrder(req.body);                                // 2
});
async function createOrder(input: CreateOrderInput) {
  if (typeof input.quantity !== "number") throw new Error("bad");           // 3
  await charge(input);                                                      // 4
}

// Good: once, at the edge, then the shape is trusted inside the boundary
app.post("/api/v1/orders", { schema: createOrderSchema }, async (req, reply) => {
  const order = await createOrder(req.body);   // typed, bounded, unknown keys rejected
  return reply.code(201).send(toOrderResponse(order));
});
```

The boundary gives the inside a **narrower** trust than it looks: it trusts the *shape*, not the *meaning*. A `quantity` of `-5` has a valid shape and an invalid business state, and that check belongs to the domain (§6), not to the schema. Get this split right and the schema stays small and stable while the business rules change freely.

The one place re-validation is not redundant is a **second boundary**: a worker that consumes a queue payload must re-validate it, because the queue is a boundary even if the producer was typed (`RULEBOOK/SECURITY.md` §4).

## 5. The full boundary list

```text
HTTP request body            — the canonical case
HTTP query parameters        — strings from the URL, always parsed, never typed
HTTP path parameters         — :id, validated for format before any lookup
HTTP headers used as input   — If-None-Match, X-Request-Id, pagination cursors
Cookies                      — a signed cookie is not a validated cookie's contents
File uploads                 — magic bytes, size, count, dimensions; never extension (§9)
Message-queue payloads       — the producer was typed; the queue is still a boundary
Webhook payloads             — attacker-controlled by definition, and unsigned ones fully
Environment variables        — a missing or malformed one is a startup failure, not a default
Third-party API responses    — the contract is theirs and it drifted without telling you
Rows from an untyped source  — legacy table, CSV import, a JSONB column
JSON.parse output            — parse returns unknown, not your type
```

```ts
// Query parameters and path parameters are boundaries too
const listQuerySchema = z.object({
  cursor: z.string().max(64).optional(),       // opaque, never parsed for meaning
  limit: z.coerce.number().int().min(1).max(100).default(20),
  sort: z.enum(["created_at", "name"]).default("created_at"),
  order: z.enum(["asc", "desc"]).default("desc"),
}).strict();

const idParamSchema = z.object({ id: z.uuid() });   // malformed → 400, never a 500

// Environment variables: fail closed at startup
const envSchema = z.object({
  DATABASE_URL: z.string().url(),
  SESSION_SECRET: z.string().min(32),       // a missing secret is an error, not a default
  NODE_ENV: z.enum(["development", "test", "production"]),
});
export const env = envSchema.parse(process.env);    // before the server binds a port
```

**Uploads are validated by content, not by name or declared type** — magic bytes, size, and dimensions where relevant. An `.png` extension is not a content check (`RULEBOOK/SECURITY.md` §9).

## 6. Business invariants versus format validity

The distinction that determines whether the schema or the domain owns a rule:

| | Format validity | Business invariant |
|---|---|---|
| **Question** | Is this the right shape of data? | Is this permissible in the world? |
| **Example** | `age` is an integer between 13 and 120 | This user is old enough to *hold this account type* |
| **Owned by** | The schema, at the boundary | The domain service, inside the transaction |
| **Depends on** | The field alone | Other rows, other services, time, state |
| **Failure** | 400/422 with field details | 409/422 with the conflicting condition |

```ts
// The schema owns the shape
const transferSchema = z.object({
  toAccountId: z.uuid(),
  amount: z.int().positive().max(1_000_000_00),
});

// The domain owns the invariant — the schema cannot check the balance
async function transfer(from: AccountId, input: TransferInput, idempotencyKey: string) {
  return db.transaction(async (tx) => {
    const src = await tx.one("SELECT * FROM accounts WHERE id = $1 FOR UPDATE", [from]);
    if (src.balance < input.amount) throw new InsufficientFundsError(from);   // business
    if (src.owner_id === input.toAccountId) throw new SameAccountError();     // business
    await tx.none("UPDATE accounts SET balance = balance - $1 WHERE id = $2",
      [input.amount, from]);
    await tx.none("UPDATE accounts SET balance = balance + $1 WHERE id = $2",
      [input.amount, input.toAccountId]);
  });
}
```

The rule of thumb: if the check can be made from the request alone, it belongs in the schema; if it needs the database, it belongs in the domain. Putting a balance check in a schema is impossible; putting a "must be an integer" check in a service is duplicated work.

**Business invariants that must hold regardless of application code belong in the database as constraints.** A `CHECK (balance >= 0)` survives a bug in the service, a concurrent writer, and direct SQL by an operator. Application validation gives the fast, user-facing failure; the constraint gives the guarantee (`skills/database-engineering/references/schema-design.md` §4).

## 7. A complete schema example

```ts
import { z } from "zod";

// One schema per boundary, named for the request it validates
export const registerSchema = z.object({
  email: z.email().max(254).toLowerCase().trim(),
  password: z.string()
    .min(12, "at least 12 characters")            // length, not composition rules
    .max(128, "bcrypt truncates; reject early"),
  displayName: z.string().min(1).max(80).trim(),
  acceptTerms: z.literal(true),                    // must be exactly true
  marketingOptIn: z.boolean().default(false),
  // An unknown field is a 422 — the allowlist, enforced
}).strict();

export type RegisterRequest = z.infer<typeof registerSchema>;

// Validation runs once, in the route's schema option, before the handler body exists.
// The handler receives a typed, bounded, unknown-free value.
app.post("/api/v1/auth/register", { schema: registerSchema }, async (req, reply) => {
  const result = await authService.register(req.body);
  if (result instanceof EmailTakenError) {
    // Same status and body as a wrong password would give — no enumeration
    return reply.code(409).send({ code: "email_taken", message: "Unable to register." });
  }
  return reply.code(201).send(toUserResponse(result.user));
});
```

Two notes on that example that are easy to miss:

**Password length is bounded, and the upper bound is not arbitrary.** bcrypt silently truncates at 72 bytes; argon2 handles longer inputs but hashing a megabyte is a denial of service. Reject over-long passwords in the schema rather than discovering the truncation.

**Composition rules are weaker than length.** "One uppercase, one number, one symbol" produces `Password1!` and annoys everyone. A NIST-800-63B-style length minimum plus a breach check is stronger and cheaper.

## 8. Review checklist

- [ ] Every boundary in §5 has a schema, including queue payloads, webhooks, env vars, and third-party responses.
- [ ] Every schema is an allowlist — of values, and of fields (`.strict()` / `extra="forbid"`).
- [ ] Type, shape, range, and format are all specified; no check stops at `typeof`.
- [ ] Validation runs once at the boundary; the invariant is not repeated in three layers.
- [ ] The second boundary (a worker consuming a queue) re-validates.
- [ ] A malformed identifier returns 400, not 500.
- [ ] Business invariants are in the domain; the invariants that must always hold are database constraints.
- [ ] Uploads are validated by magic bytes and size, never by extension.
- [ ] Environment configuration is parsed and fails closed at startup.
- [ ] The library and major version were confirmed before relying on a specific modifier.

## Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §4 the authority; §5 injection (what validation prevents); §9 uploads; §10 API security |
| `RULEBOOK/CODE-QUALITY.md` | §3 typing at boundaries; §5.1 repeated validation as a prohibited pattern |
| `skills/backend/references/api-design.md` | §2 the layering validation sits in; §6 request design |
| `skills/backend/references/error-handling.md` | §2 row 1–3 — validation failures as distinguishable business failures |
| `skills/backend/references/authorization.md` | Validation answers "is this well-formed", authorization answers "may you" |
| `skills/backend/references/typescript-backends.md` | §5 boundary typing; §6 Zod at the route edge |
| `skills/backend/references/python-backends.md` | §4 Pydantic models as validation, and annotations as documentation |
| `skills/python-engineering/references/type-hints.md` | Why an annotation is not a runtime check |
| `skills/database-engineering/references/schema-design.md` | §4 constraints as the schema's assertions |

## Failure modes

- **A blocklist of dangerous strings**, bypassed by the first encoding variant.
- **A schema with no `.strict()`**, so unknown fields are silently dropped and the client believes they were applied.
- **`typeof` and nothing else** — the type is checked, the length is not, so a 10 MB string reaches the service.
- **Validating in three layers** so the invariant is now fixed in three places and none of them is authoritative.
- **Trusting the shape inside the boundary and forgetting the meaning** — `quantity: -5` passes every schema rule and empties the inventory.
- **A business invariant checked only in the application** and then violated by a concurrent writer because no constraint exists.
- **An upload accepted by extension**, so a `.png` containing an HTML payload is served from the application origin.
- **A webhook parsed without validation** because "the producer is trusted" — it is not, and it changed its payload shape last Tuesday.
- **A queue payload not re-validated** because the producer was typed; the queue is still a boundary.
- **An environment variable read with a default**, so a missing secret silently disables the control that needed it.
- **A malformed UUID reaching a query as a parameter**, which is a 500 instead of a 400 and fills the error log with noise.
- **A signed cookie trusted for its *contents*** — the signature proves the server wrote it, not that the fields still satisfy today's schema.
- **A library modifier used without checking the pinned major version**, so the unknown-field rejection silently became a no-op on upgrade.