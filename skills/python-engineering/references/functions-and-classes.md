# Functions and Classes

This document owns the most consequential judgement in Python engineering: **when a function beats a class, when a dataclass is the right record, and when an object-oriented structure genuinely earns its complexity.** Read it before designing any module with more than one file.

## 1. Function-first design

A Python module at its best is a set of well-named functions operating on plain data. Functions are the cheapest abstraction the language has: no state, no lifecycle, no instantiation order, trivially testable, trivially reusable.

Default to a function when you are about to write a class that:

- has no state, or state that is entirely a parameter;
- has exactly one public method worth calling;
- would be instantiated once at module import and never twice;
- exists so the code "has an object";
- exists to be swapped out later. There is no second implementation, and ENGINEERING-PHILOSOPHY §3 forbids the generality.

```python
# Bad: a stateless class used once — this is `render_report(rows)` wearing a costume.
class ReportService:
    def render(self, rows: list[dict]) -> str:
        ...

service = ReportService()
html = service.render(rows)


# Good: the function, named for what it does.
def render_report(rows: list[dict]) -> str:
    ...
```

A function also wins when the "objects" are a pipeline of transformations. Naming five functions beats inventing a `Stage` interface with one implementation per stage.

## 2. When a class earns its place

A class is the right tool when it owns **state with invariants plus behaviour that maintains them**. All three parts must be true:

1. **State** the instance holds across calls;
2. **Invariants** over that state that must hold after every operation;
3. **Behaviour** that exists specifically to maintain those invariants and cannot be expressed as a transformation of one input.

```python
class CircuitBreaker:
    """Calls `call`; after `threshold` failures it fails fast for `cooldown`."""

    def __init__(self, call: Callable[[str], bytes], *, threshold: int, cooldown: float) -> None:
        self._call = call
        self._threshold = threshold
        self._cooldown = cooldown
        self._failures = 0
        self._opened_at: float | None = None

    def call(self, key: str) -> bytes:
        if self._opened_at is not None:
            if time.monotonic() - self._opened_at < self._cooldown:
                raise CircuitOpenError(key)
            self._reset()
        try:
            result = self._call(key)
        except Exception:
            self._failures += 1
            if self._failures >= self._threshold:      # invariant maintained by behaviour
                self._opened_at = time.monotonic()
            raise
        self._reset()
        return result
```

The failure count, the timestamp, and the rule connecting them are inseparable. That is earned complexity — a discrete, testable unit with a contract.

What does **not** earn a class: a `Cart` whose state is a list and whose methods are `add`/`total` that could be `add(cart, item)` and `total(items)`; a `Settings` wrapper exposing `__getattr__` over a dict; a class per command with a shared `execute()` because Java said so.

## 3. Records: dataclass vs NamedTuple vs attrs vs plain class

| Candidate | Choose when |
|---|---|
| `@dataclass` | The field set is known, you want generated `__init__`/`__repr__`/`__eq__`, defaults, or post-init validation. The default record. |
| `@dataclass(frozen=True, slots=True)` | The record is a value: hashable, immutable, memory-lean. The strongest default for domain values. |
| `typing.NamedTuple` | You need tuple unpacking, tuple equality, and immutability, with no behaviour. |
| `collections.namedtuple` | Legacy code only; use the class form for anything new. |
| `attrs`/`cattrs` | The repo already depends on it, or you need validators/`converter` slots at scale. Do not add the dependency for one model. |
| Plain class with hand-written `__init__` | You need private state with invariants — that is §2, not a record. |
| `pydantic.BaseModel` | Boundary validation of external input (`type-hints.md` §8). Not for internal domain state. |

```python
from dataclasses import dataclass, field


@dataclass(frozen=True)
class Order:
    customer_id: str
    lines: tuple[Line, ...] = ()
    placed_at: datetime = field(default_factory=lambda: datetime.now(timezone.utc))

    def total(self) -> Money:
        if not self.lines:
            raise ValueError("an order needs at least one line")
        return sum(line.subtotal for line in self.lines)   # Money.__radd__/sum start value
```

`default_factory` is mandatory for mutable defaults — a plain `lines: tuple[Line, ...] = ()` is fine (tuples are immutable), but `tags: list[str] = []` is the mutable-default bug of §7.

## 4. Composition over inheritance

Prefer passing collaborators in over inheriting from a base class. Composition keeps each unit readable in isolation and testable without a fixture hierarchy.

```python
# Bad: behaviour acquired through a two-level inheritance chain.
class BaseExporter:
    def __init__(self, rows): self.rows = rows
    def write(self, target): ...

class CsvExporter(BaseExporter):
    def write(self, target): ...


# Good: one class, one collaborator it cannot do without.
class CsvExporter:
    def __init__(self, rows: Sequence[Mapping[str, object]], writer: Callable[[str, Sequence], None]) -> None:
        self._rows = rows
        self._write = writer
```

Inheritance earns its place when the subclass genuinely *is a* kind of the base with a stable contract that depends on the base (an `Employee`/`Manager` pair sharing payroll rules; a template method whose skeleton is fixed and whose steps vary). It is a liability when the base exists to share code — sharing code is what functions and composition do.

A single inheritance level is manageable. Three is archaeology. If you find `super().__init__()` in a class that also defines `__init__` in a base that defines it in its base, stop and restructure.

## 5. Mixins, `__init_subclass__`, metaclasses

- **Mixins**: a mixin is a bag of methods expecting the host class to provide attributes. Every mixin hides a dependency on unknown attributes and couples the host's shape to the mixin's. Use one only when two unrelated hierarchies genuinely need the identical behaviour set — and prefer a plain function call even then. Mixin Method Resolution Order surprises are a tax on every future maintainer.
- **`__init_subclass__`**: runs code when a subclass is defined — registration, validation of subclass shape. Acceptable when you are building a plugin framework with real, named requirements. As a substitute for a decorator, it is worse.
- **Metaclasses**: last resort. Orm libraries, abstract registration systems, and nothing else in application code. A metaclass in business logic is a defect, not a pattern.

## 6. `staticmethod`, `classmethod`, properties

| Member | Use |
|---|---|
| `@staticmethod` | A function that belongs in the class's namespace for discoverability. In modern Python, prefer a module-level function — `staticmethod` is inherited namespace, not behaviour. |
| `@classmethod` | A named constructor or factory that must vary per subclass (`cls` is the receiver). `Order.from_row(row)`; `date.fromisoformat(s)`. |
| `@property` | A computed attribute with a noun name and no side effects. `total`, `is_open`. A property that does I/O, mutates, or takes arguments is a defect (CODE-QUALITY §4.1). |
| `@functools.cached_property` | An expensive computed value memoized per instance. Only when recomputation is measurably expensive and invalidation is genuinely not needed. |

Rules: properties are read-only unless you write a setter; never use `@property` to make an operation look like data; `staticmethod` on a class nobody subclasses is a module function.

## 7. Slots, `total_ordering`, and size tools

```python
from dataclasses import dataclass
from functools import cached_property, total_ordering


@dataclass(frozen=True, slots=True)                  # 3.10+: no manual __slots__
class Matrix2:
    a: int
    b: int

    @cached_property
    def determinant(self) -> int:
        return self.a * self.b


@total_ordering                                   # defines __lt__, __le__, __gt__, __ge__ from __eq__ + __lt__
class Version:
    def __init__(self, major: int, minor: int) -> None:
        self.major, self.minor = major, minor

    def __eq__(self, other: object) -> bool:
        return isinstance(other, Version) and (self.major, self.minor) == (other.major, other.minor)

    def __lt__(self, other: "Version") -> bool:
        return (self.major, self.minor) < (other.major, other.minor)

    def __hash__(self) -> int:
        return hash((self.major, self.minor))
```

`slots` trade flexibility for memory and speed — use it for high-volume records, never on classes that are subclassed with new fields or monkey-patched in tests. `total_ordering` removes three duplicated comparisons; write `__eq__` and `__lt__` and let it fill in the rest. Defining ordering without `__hash__` is the standard defect — keep them consistent.

## 8. Designing the public surface

A module's surface is its functions, its exported classes, and its `__all__`. Everything else is private by convention (`_name`).

- **Name the level of abstraction.** `load_user()` reads a database; `get_user()` computes from given data. The difference is load-bearing for the reader (CODE-QUALITY §4.1).
- **Three or fewer parameters.** Beyond that, take an options object or a dataclass.
- **Return early, guard at the top.** The happy path reads as a straight line.
- **Do not expose an internal dataclass as a return type unless it is the contract.** Return the caller's type, and convert at the module boundary.

## Rules

- Functions first. Classes on demonstrated need for state + invariants + inseparable behaviour.
- `frozen=True` dataclasses for records; behaviour that mutates them lives in functions unless the invariant belongs to the state.
- Composition over inheritance; one inheritance level maximum in application code.
- No metaclass, no mixin, no `__init_subclass__` without two real hierarchies needing identical behaviour.
- `staticmethod` is not behaviour — prefer a module function.

## Failure modes

- A `Manager`/`Service`/`Handler` class per module holding one method and no state.
- An ABC with one subclass and an abstract method that is never called polymorphically.
- `@dataclass` on a class whose fields are set by three different methods afterwards — the fields are not a record, the class is a state machine.
- Deep inheritance where the base class exists to share code, with `super()` calls unwinding through four levels.
- A `@property` doing a database read, so the caller's `if obj.x:` triggers I/O.
- `total_ordering`'s sibling: rich comparisons written out by hand, with `__eq__` and `__hash__` disagreeing.