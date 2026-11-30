# Language Fundamentals

Python's semantics are simple but shallow-water deceptive. Almost every "weird" bug an agent writes traces back to one of six behaviours: names binding to objects, mutability, truthiness, scoping, identity versus equality, and the object protocol. This document makes those exact.

## Objects, names, and references

A name in Python is a binding to an object, not a container that holds one. Assignment never copies.

```python
a = [1, 2, 3]
b = a          # same object, two names
b.append(4)    # a is now [1, 2, 3, 4] — no assignment to `a` happened, yet it changed
```

Consequences you must reason about:

- Passing an argument never copies the object. A function that mutates a list argument mutates the caller's list.
- Rebinding a name inside a function never affects the caller.
- `a.append(4)` (mutation, visible through all names) and `a = a + [4]` (rebinding to a new object, invisible to other names) are different operations with the same result for one viewer.

### Copies

| Operation | Result |
|---|---|
| `list(x)` / `x[:]` / `x.copy()` | Shallow copy: a new container, the same element objects. |
| `copy.copy(x)` | Shallow copy, works for arbitrary objects that define `__copy__` or have a sane default. |
| `copy.deepcopy(x)` | Recursive copy of the object graph; use only when nested mutable state must be independent, and note it is slow and changes identity everywhere. |

Default to a shallow copy. `deepcopy` is a design smell: if nested mutable state needs independent clones, the structure probably should have been immutable.

## Mutability semantics

| Type family | Mutable | Hashable | Safe as a default argument | Safe as a `dict` key / set member |
|---|---|---|---|---|
| `int`, `float`, `bool`, `str`, `bytes`, `frozenset`, `None`, tuples of the above | No | Yes | Yes | Yes |
| `list`, `dict`, `set`, `bytearray`, custom instances | Yes | Yes | **No** | Only if you define `__hash__` consistently |
| `tuple` containing a mutable object | No (the tuple) | No | Only by accident | No |

Immutability is a design tool, not a performance trick: a tuple or `frozenset` in a signature says "this will not change under you", which makes the function's contract reviewable.

## The data model (dunder methods)

Special methods are how your objects participate in language syntax. Implementing them is how a class earns behaviour the language can use.

| Method | Invoked by | Implement when |
|---|---|---|
| `__init__(self, ...)` | `Klass(...)` | Constructing an object with required state. |
| `__repr__(self)` | `repr()`, interactive echo, tracebacks | Always on domain classes — it is what a failing test prints. |
| `__str__(self)` | `str()`, `print()` | A human-readable form differs from the debug form. |
| `__eq__(self, other)` | `==` | Value equality exists. Define `__hash__` alongside it. |
| `__hash__(self)` | `hash()`, dict/set membership | The object is immutable and used as a key. |
| `__len__`, `__bool__` | `len()`, truthiness | The object has a length that callers will test. |
| `__getitem__`, `__iter__`, `__contains__` | `x[k]`, `for x in y`, `in` | The object is a real collection. |
| `__enter__`/`__exit__` | `with` | Managed resource acquisition. |
| `__getattr__(self, name)` | attribute miss (not misses in dicts) | Proxying a real object. Rare; it also silently swallows typos everywhere else. |
| `__call__` | `obj(...)` | The object is genuinely a function. Rarely warranted. |

Non-negotiable: **if you define `__eq__` without `__hash__`, instances become unhashable** (`__hash__` is set to `None` when `__eq__` is defined). For value objects, prefer `@dataclass(frozen=True, eq=True)`, which defines both correctly.

Never implement `__getattr__`/`__setattr__`/`__getattribute__` to fake an API. They break tracebacks, linters, and IDE completion for the whole class.

## Truthiness

Truthiness follows `__bool__` first, then `__len__`. The falsy values are:

```
False, None, 0, 0.0, Decimal(0), Fraction(0, 1), "", b"", [], (), {}, set(), frozenset(), range(0)
```

Rules:

- Test values, not truthiness, when the value can legitimately be zero or empty: `if x is not None`, not `if x`, when `0` is meaningful. CODE-QUALITY §3 (honest types) is the same rule applied to signatures.
- Test with `is None` / `is not None`. `== None` is a `SyntaxWarning` in modern Python and defeats `__eq__` overloads.
- Do not define `__bool__` on domain objects. If a truthiness rule exists, name the predicate (`is_empty()`).

## Name resolution: LEGB

Python resolves a name in order: **L**ocal → **E**nclosing function → **G**lobal (module) → **B**uiltin.

```python
value = 1

def outer():
    def inner():
        value = 3      # creates a local in inner; outer's `value` is untouched
        return value
    value = 2          # binding in outer
    return inner()     # 3
```

Assigning to a name anywhere in a function makes it local to that function. Use `nonlocal` deliberately to rebind an enclosing variable and `global` almost never — if you need `global`, the design is wrong.

Two traps:

- **A function parameter or local shadows a module global silently.** That is usually the bug. Use distinct names, and treat a `global` declaration as a defect to re-examine.
- **Comprehensions and generator expressions have their own scope** (PEP 227); a name bound inside a comprehension does not leak. Class bodies are the other unusual scope: methods cannot see class-level names without `self.` or the class name.

## `is` versus `==`

`is` compares identity — the same object in memory. `==` compares value, via `__eq__`.

- Use `is` for sentinels: `None`, `True`, `False`, `NotImplemented`, and module-level sentinel objects you define with `object()`.
- Use `==` for values: strings, numbers, datetimes, records.
- Never use `is` for strings, small integers outside the documented cache range, or anything you expect to equal by value. CPython interning is an implementation detail, not a contract.

## The GIL, and what it actually means

CPython executes one thread at a time per process (the GIL). Precisely:

- Threads are fine for I/O-bound work: they release the GIL while blocked, so many concurrent network calls work.
- Threads do not speed up CPU-bound Python code. Use `ProcessPoolExecutor`, a native extension that releases the GIL, or a different language.
- The GIL is a CPython implementation detail. Do not write code whose correctness depends on the GIL — protect shared mutable state explicitly with locks regardless.
- Free-threaded CPython builds (PEP 703) exist from 3.13 and are **version-dependent**. Treat them as an explicit deployment decision, never an assumption.

## Walrus, f-strings, and scoping of new syntax

- The walrus operator `:=` binds a name inside an expression. Use it to avoid recomputing a value inside a condition, and nowhere else: `while (chunk := stream.read(8192)) != b"":`. A walrus in a comprehension that is hard to read is a comprehension to rewrite.
- **f-strings** are the formatting mechanism. `f"{name}: {count}"`. Use `!r` for debug output, format specs for numbers (`{total:.2f}`, `{value:,}`), and `=` for debugging (`f"{value=}"`). Never build lazy logging with f-strings — pass the format and args to `logging` so the formatting is skipped when the level is disabled.
- **f-strings cannot contain backslashes** before 3.12 (version-dependent), and the expression inside must stay trivially readable; move complex expressions out to a local first.

## `__slots__`

Defining `__slots__ = ("a", "b")` removes the per-instance `__dict__`, giving fixed attribute layout, lower memory, and a hard error on typos:

```python
@dataclass(slots=True)   # 3.10+ — no manual __slots__ needed
class Point:
    x: float
    y: float
```

Use `slots=True` when many instances exist (millions of rows, graph nodes, events). Do not use it when the class is monkey-patched in tests, is subclassed with new attributes, or is a plugin host — slots break all three. A frozen dataclass plus slots is the cheapest honest value type Python has.

## Line-by-line hygiene

- `E402`/`E501` are style questions your formatter owns, not yours.
- Chained comparisons are legal and readable: `0 <= index < len(items)`.
- Do not use `;` to join statements, and do not write `lambda` with a name — use `def`.
- Prefer `enumerate(x)` over `range(len(x))`, and `zip(a, b, strict=True)` (3.10+) when unequal lengths are a bug.

## Rules

- Name bindings are references: mutating an argument is visible to the caller; rebinding a name is not.
- Default to shallow copies; treat `deepcopy` as a design review trigger.
- Define `__eq__` and `__hash__` together, or use `frozen=True`.
- `is` for sentinels, `==` for values.
- Threads overlap I/O; they never parallelize CPU-bound Python.
- Use `__slots__` deliberately, never reflexively.

## Failure modes

- Mutating a caller's list/dict inside a function and blaming the caller's "copy".
- Defining `__eq__` on a dataclass without `frozen=True` and then using instances as dict keys.
- A local variable silently shadowing a module-level name, producing state that "vanishes".
- `if x:` swallowing `0`, `0.0`, and `""` as if they were `None`.
- `is` comparisons on strings failing in one interpreter and passing in another because of interning.
- Assuming the GIL makes threaded code safe.