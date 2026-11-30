# TypeScript Anti-Patterns

The catalogue. Each entry is a defect pattern with the code that demonstrates it, why it is wrong, and the fix. This file is the review checklist; CODE-QUALITY §8 is the process checklist.

## 1. `any` creep

```ts
// Bad: any infects everything it touches.
function processEvents(events: any[]) {         // every element is now unchecked
  for (const e of events) {
    e.handler(e.payload);                       // no error if handler does not exist
  }
}
async function load() {
  try { return await api.get("/thing"); } catch (e: any) { return e.message; }
}

// Good: unknown at the boundary, narrowing inside.
type Event = { readonly type: string; readonly payload: unknown };

function processEvents(events: readonly Event[]) {
  for (const event of events) dispatch(event);
}

async function load(): Promise<Result<Thing, string>> {
  try {
    return ok(await api.get<Thing>("/thing"));
  } catch (err) {
    return err instanceof Error ? fail(err.message) : fail("unknown error");
  }
}
```

Why: one `any` disables checking for the whole expression it flows into; the boundary it came from — a response, a `JSON.parse`, a catch — is exactly where checking matters most. Requirement 1: `any` requires a narrow, commented justification.

## 2. Assertion chains

```ts
// Bad: three unproven claims stacked.
const order = (payload as HttpResponse).data as OrderDto as Order;

// Good: one validation step, then trust.
const wire = await res.json();
const dto = OrderResponseSchema.parse(wire);    // verified
const order = toOrder(dto);                     // typed conversion, no assertion
```

Why: each `as` is a separate lie; a chain multiplies them and hides the origin of the unsoundness. Requirement 4.

## 3. Non-null assertions

```ts
// Bad: absence turned into impossibility by !.
const button = document.querySelector<HTMLButtonElement>(".submit")!;
button.disabled = true;                         // TypeError when the class name drifts

// Good: handle the absent case explicitly.
const button = document.querySelector<HTMLButtonElement>(".submit");
if (!button) throw new Error("submit button missing from the page");
button.disabled = true;
```

Why: `!` silences the compiler's correct warning. The existence check is three words long and it is the check that works at 2am.

## 4. `enum` where a union suffices

```ts
// Bad: a runtime object emitted for a pure type-level distinction.
enum Status { Active = "active", Closed = "closed" }
function render(s: Status) { /* ... */ }

// Good: erased, exhaustive, error messages name the value.
type Status = "active" | "closed";
function render(s: Status) {
  switch (s) {
    case "active": return /* ... */;
    case "closed": return /* ... */;
    default: { const never: never = s; return never; }
  }
}
```

Why: the enum emits an object nobody iterates, imports a module for a type, and its reverse-mapped numeric form makes `E[0]` compile. See `performance.md` for the legitimate enum cases.

## 5. Over-generic utilities

```ts
// Bad: four parameters, one call site.
function transform<T extends object, K extends keyof T, V = T[K], R = V>(
  obj: T, key: K, map: (v: V) => R
): T & Record<K, R> { /* ... */ }

const out = transform(config, "retries", (n) => n * 2);

// Good: the one call site, stated plainly.
const out = { ...config, retries: config.retries * 2 };
```

Why: requirement 5 — the generic does not communicate the requirement better than the concrete code. It also couples the call site to the utility's parameter list, so the next change to the requirement breaks both.

## 6. Duplicated API contracts

```ts
// client/api/users.ts
type User = { id: string; email: string; role: "admin" | "user" };

// server/routes/users.ts  — a second, separately-maintained copy
interface User { id: string; email: string; role: "admin" | "user" | "owner" }
```

Why: requirement 9. The two copies drift on the next schema change; the client's green typecheck then guarantees a shape the server no longer sends. One definition, owned by the producer, imported by the consumer (or generated from a schema).

## 7. `JSON.parse` into a typed variable

```ts
// Bad: a string became Config by assertion.
const config: Config = JSON.parse(await readFile("./config.json", "utf8"));
const timeout = config.requestTimeout;          // undefined, silently

// Good: unknown, then parsed.
const parsed: unknown = JSON.parse(raw);
const config = ConfigSchema.parse(parsed);      // a missing field is an error here
const timeout = config.requestTimeout;
```

Why: `JSON.parse` returns `any`; annotating it is the same lie with more syntax. Requirement 3.

## 8. Index signatures as escape hatch

```ts
// Bad: "some object" smuggled through a Record.
function render(props: Record<string, any>) {
  return Object.entries(props).map(([k, v]) => `${k}: ${v}`).join(", ");
}

// Good: the shape is known — state it.
type RenderProps = { readonly title: string; readonly subtitle?: string };
function render({ title, subtitle }: RenderProps) {
  return subtitle ? `${title} — ${subtitle}` : title;
}
```

Why: `Record<string, any>` is `any` with a wrapper; it disables typo detection on every key and turns missing fields into silent `undefined`. If the keys are genuinely open, the value should be `unknown` and the rendering must handle every value type.

## 9. `object`, `{}`, and `Function` types

```ts
// Bad: three types that check almost nothing.
function log(v: object) { /* v is literally anything non-primitive */ }
let data: {};                    // accepts numbers, strings, symbols
let cb: Function;                // uncallable signature — no parameter or return checks
data(123);                       // compiles

// Good: precise.
function log(v: unknown) { console.log(v); }
let data: unknown;
let cb: (reason: string) => void;
```

Why: `object` excludes primitives and accepts everything else; `{}` accepts literally every non-null value; `Function` erases parameter and return types, so any call compiles. All three are `unknown` that the compiler cannot help with — write `unknown` for unconstrained input and a real signature for constrained input.

## 10. Ignoring `noUncheckedIndexedAccess`

```ts
// Bad: the cast exists to pretend the flag is off.
const [first] = rows as [Row, ...Row[]];
const latest = rows[rows.length - 1] as Row;

// Good: the hole is in the type and handled in the code.
const first = rows.length > 0 ? rows[0] : undefined;
const latest = rows.at(-1);                    // also Row | undefined under the flag
```

Why: the flag surfaces real bugs — empty arrays, off-by-one, out-of-range lookups. Casting it away reintroduces the class of defect while paying the compile-time cost of the check. Handle the empty case or fail early.

## 11. Unvalidated boundary input

Covered repeatedly (requirements 3, and `type-safety.md`); the shape of the defect:

```ts
// Bad
const body = (await req.json()) as CreateOrderRequest;
const order = await createOrder(body);

// Good
const body: unknown = await req.json();
const command = CreateOrderRequestSchema.parse(body);   // SECURITY §4 satisfied here
const order = await createOrder(command);
```

## 12. Type gymnastics at application level

```ts
// Bad: 20 lines of conditional types to derive a key set that a lookup table states in 3.
type DeepRequired<T> = /* eight nested conditional lines */
type Paths<T> = /* twenty more */

// Good
const VALID_TABS = ["general", "billing", "members"] as const;
type Tab = (typeof VALID_TABS)[number];
```

Why: the reader cost is permanent and the type-checking benefit is speculative. Requirement 5; ENGINEERING-PHILOSOPHY §6.1's three questions apply verbatim.

## 13. Suppression as strategy

```ts
// @ts-ignore
const value = maybeMissing.field;      // why? nobody knows, and the line never comes back

// Better, in production: narrowing. In tests: @ts-expect-error WITH the reason.
// @ts-expect-error — asserting the validator rejects a null payload
parseOrder(null);
```

Why: `@ts-ignore` suppresses every following error on the line and does not fail when the error disappears. `@ts-expect-error` is an assertion that rots loudly — that is what makes it acceptable in a test.

## 14. Dishonest function signatures

```ts
// Bad: three lies in one signature.
function getUser(id: string): User {}        // actually returns null when missing;
                                             // id should be UserId; failure is a throw

// Good
function getUser(id: UserId): User | null {}
```

Why: CODE-QUALITY §3, "honest types." A type describing the happy path is believed, and the belief is what makes it worse than no type.

## Failure modes

- Reviewing a diff for behaviour and not for `any`/`as`/`!`. These three are how every other defect in this list enters.
- Fixing the compiler error instead of the defect it found — a cast is the canonical wrong fix.
- Treating the anti-patterns as style preferences. Each maps to a defect class that has caused a production incident somewhere.
- Believing the type system makes tests unnecessary. It proves shape; `not-found`, timeout, and permission failures all pass the compiler perfectly.