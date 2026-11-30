# Language Fundamentals

Coercion, truthiness, equality, reference vs value, immutability primitives, `Map`/`Set`, `Symbol`, and property descriptors. These are the constructs that decide whether everyday code is correct, and the ones most often "known" loosely.

MDN Reference: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference
MDN Guide (values and types): https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide

## Coercion rules — and why to avoid relying on them

JavaScript converts values implicitly in a fixed set of contexts: `+`, `-`, `*`, arithmetic generally; comparisons (`<`, `>` with mixed types); template literals; `Number(...)`/`String(...)` conversions. The rules are deterministic and spec-defined, but they are *dense*, and dense is not maintainable.

```js
1 + "2";        // "12"   — + is overloaded (numeric add OR string concat)
"3" * "4";      // 12     — * is numeric only, operands coerced to numbers
[] + {};        // "[object Object]"
null + 1;       // 1      — null coerces to 0
undefined + 1;  // NaN
"5" - 3;        // 2
[] == false;    // true   — (yes, really)
```

Rules:

- **Never rely on `+` for mixed types.** Concatenate deliberately (`String(x)`, template literals) and add deliberately (numbers only). The single most common coercion defect in application code is `a + b` where `a` is a counter and `b` arrives from an input field as a string.
- **Convert at the boundary, not at the point of use.** Parse input once (`Number(raw)`, `Number.parseInt(raw, 10)`, `Boolean(raw)`) at the function that receives untrusted data, then work with real types internally.
- **`+unary` and `Number()`** convert; both yield `NaN` for junk. `Number.parseInt("12px", 10)` yields `12`; `Number("12px")` yields `NaN`. Choose deliberately and reject `NaN` explicitly (`Number.isNaN`).
- Comparison operators (`<`, `>`, `<=`, `>=`) with mixed types coerce through `ToPrimitive` — consistent, but never write code the next reader must simulate.

## Truthiness

Falsy is a small, fixed set. Everything else is truthy:

```js
// The falsy values: false, 0, -0, 0n, "", null, undefined, NaN.  Everything else is truthy.
Boolean([]);            // true   — an empty array is truthy
Boolean({});            // true
Boolean("0");           // true   — a non-empty string
Boolean(NaN);           // false
Boolean(document.querySelector("#x"));  // null when absent → false. Correct DOM idiom.
```

Rules:

- `if (value)` is correct when *absence* is the condition: DOM queries, lookups, `??`-style defaults (`const port = env.PORT || 3000`, where `""` never occurs).
- `if (value)` is wrong when the falsy value is legitimate: `0`, `""`, `false` are real data. Use explicit comparisons (`value !== undefined`, `value !== null`, `value.length > 0`, `value !== ""`).
- `??` (nullish coalescing) replaces only `null`/`undefined`. `||` replaces every falsy value. Choose per semantics:

```js
const retries = config.retries ?? 3;    // 0 stays 0 — correct
const port = env.PORT ?? 3000;          // "" would stay "" — if env strings can be empty, normalise first
const count = user.count || 0;          // "0 or nothing" — correct only if 0 should become 0 anyway
```

## `===` vs `==`

`===` compares type and value with no coercion. `==` performs equality with a coercion side-show. Use `===` (and `!==`) everywhere, without exception:

```js
0 == "";       // true
0 == false;    // true
null == undefined;  // true    — the one == check with no useful === equivalent
NaN === NaN;   // false   — use Number.isNaN or Object.is
Object.is(NaN, NaN);        // true — SameValue: the === that treats NaN and signed zero honestly
```

The only interoperability you lose by banning `==` is `x == null` (matches `null` and `undefined` together). Write `x === null || x === undefined`, or `x ?? fallback`. No other case exists where `==` is the right tool. `Object.is` is for `NaN` and `-0` edge cases, not everyday comparisons.

## Reference vs value

Primitives (`number`, `string`, `boolean`, `null`, `undefined`, `bigint`, `symbol`) are compared and passed **by value**. Objects (including arrays, functions, `Date`, `Map`) are compared and passed **by reference** — the identity is the object, not the contents:

```js
const a = { id: 1 };
const b = { id: 1 };
a === b;                    // false — different identities, equal contents
const c = a;
c === a;                    // true — same identity

function addOne(obj) { obj.count += 1; }   // mutates the caller's object
const shared = { count: 0 };
addOne(shared);                           // shared.count is now 1

// Deep equality is a function, not an operator. There is no built-in.
function sameShape(a, b) {
  /* a real algorithm; or a maintained dependency — CODE-QUALITY §6 */
}
```

Rules:

- Passing an object into a function hands over the ability to mutate it. Either document the mutation or copy defensively at the boundary — and prefer not mutating.
- "Is this value still the same?" is a reference question. Snapshots of state need either immutable updates or an explicit comparison.
- `const` prevents rebinding, not mutation: `const arr = []; arr.push(1)` works. `Object.freeze` (below) is the enforcement.

## Primitive vs object — wrappers

`new String("a")`, `new Number(1)`, `new Boolean(false)` create wrapper objects that are truthy regardless of the primitive inside and behave as `object` to `typeof`. They exist for legacy reasons. Use primitives; convert with the constructor *called as a function*:

```js
typeof new String("a");    // "object"    — the trap
typeof String("a");        // "string"    — the conversion
```

`Object(primitive)` boxing happens only in property access (`"ab".length`), which is spec sugar. Never write the `new` form.

## `Object.freeze` and `structuredClone`

```js
const CONFIG = Object.freeze({ retries: 3, tags: ["a"] });   // shallow, runtime-enforced
CONFIG.retries = 99;        // silently ignored in sloppy mode, throws in strict mode
CONFIG.tags.push("b");     // freezes the property, not the array — shallow

const clone = structuredClone(document.state);   // deep clone of structured data
```

Rules:

- `Object.freeze` enforces immutability at runtime and is shallow. Freeze at the boundary where an invariant is claimed (exported constants, fixtures whose mutation must fail loudly). It is a debugging tool and a contract tool, not a general performance tool.
- `structuredClone` deep-clones anything structured-cloneable: plain data, `Date`, `Map`, `Set`, `ArrayBuffer`, typed arrays, `RegExp`, cyclical structures. It **throws** on functions, symbols, DOM nodes, and class instances whose internals are not cloneable — that throw is a useful signal that the data was not data.
- `structuredClone` is available in all evergreen browsers and Node 17+ (version-dependent — check the floor for the project's supported runtimes).
- The structured clone algorithm is also the transfer format for `postMessage` between workers, windows, and Node `worker_threads` (with `transfer` lists for `ArrayBuffer`). One mental model covers all three.

## `Symbol`

Symbols are unique, unguessable property keys and the mechanism behind well-known behaviours (`Symbol.iterator`, `Symbol.asyncIterator`, `Symbol.toStringTag`):

```js
const privateState = Symbol("state");       // unique per call
class Counter {
  [privateState] = 0;                      // not enumerable, unreachable without the symbol
  increment() { this[privateState] += 1; return this; }
}

const WELL_KNOWN = Symbol.iterator;         // registered in the global symbol registry
[1, 2][WELL_KNOWN]();                      // same as [1,2]()
```

Rules:

- Use symbols for private-by-key state (the module-level `const token = Symbol()` pattern) — no string key can collide, and the property is invisible to `JSON.stringify`, `Object.keys`, and spread.
- Use `Symbol.iterator` to make an object iterable (`for...of`, spread, destructuring) — it is the protocol, and it is cheaper to implement than to fake.
- Not for everything: a well-named string key on a closure-held object is equally private. A symbol per field is ceremony where a closure is enough.

## `Map`/`Set` vs plain objects

```js
const cache = new Map();                   // keys of any type, insertion-ordered, size, no prototype
cache.set(userObject, profile);            // object keys work
cache.get(userObject);                     // O(1)
cache.size;                                // no Object.keys(...).length

const seen = new Set();
seen.has(id);                              // O(1) membership

const weak = new WeakMap();                // keys are weakly held; entries vanish with the key
weak.set(node, handler);                   // the DOM-node-as-key pattern; no leak
```

Use a `Map` when keys are dynamic, non-string, or numerous; a `Set` for membership; a `WeakMap`/`WeakSet` when keys are objects whose lifetime you must not extend. Use a plain object only for a genuinely static, known shape (a config, a lookup table with literal keys). `map[key]` where `key` arrives from data is the prototype-pollution and shadowing defect — see `anti-patterns.md`.

Object iteration order (integer-like keys first, then insertion order) is spec-defined but surprising. `Map` has exactly the order you expect.

## Getters/setters and property descriptors

```js
const descriptor = {
  get value() { return this._v; },
  set value(next) { if (next < 0) throw new RangeError("negative"); this._v = next; },
  enumerable: true,
  configurable: true,
};

Object.defineProperty(obj, "value", { ...descriptor, set: undefined });  // read-only
Object.getOwnPropertyDescriptor(obj, "value");
```

Rules:

- Getters/setters are for computed values and validation at assignment. **No side effects in getters** (CODE-QUALITY §4.1): a getter that fires a request is an invisible async defect. A getter that derives (`get fullName() { return `${this.first} ${this.last}`; }`) is correct.
- `enumerable: false` hides a property from `Object.keys`, `for...in`, spread, and `JSON.stringify` — the right shape for internal metadata.
- Class `#private` fields, module-level symbols, and closures all provide privacy; pick one per codebase. Getters exist for *computation*, not hiding.

## Failure modes

- `+` between a number and a string from an input field, producing concatenation that parses "fine" downstream.
- `if (items)` on an array, or `if (count)` on a numeric zero — legitimate falsy data treated as absence.
- `==` for "is it null or undefined" — one habit, and the rest of the loose-equality bugs come back with it.
- `const copy = original;` believing it copied anything.
- `JSON.parse(JSON.stringify(x))` as a clone: drops `undefined`, `Map`/`Set`, `Date` fidelity, and prototype. Use `structuredClone`.
- `new String(...)` or `new Number(...)` anywhere.
- A `Map`'s keys iterated with `for...in` (nothing happens), or an object's keys iterated with `for...of` (TypeError).
- Getters that do I/O: the read looks free, and it schedules a network call.