# Python Engineering — Core

## What this skill covers

Python 3 language and standard-library engineering: what Pythonic code is, how the data model and type system actually behave, when a function beats a class, how asyncio works rather than how it looks, how errors propagate, and how packages and dependencies are structured.

It does not cover web frameworks, ORMs, deployment, or data science stacks. Those live in `skills/backend/references/python-backends.md`, `skills/database-engineering/`, and `skills/devops-infrastructure/`.

## When to load it

Load this skill when the task writes or reviews Python: modules, packages, scripts, services, tooling, tests written in Python. Do not load it for a one-line change in a file with established conventions — match those conventions instead (CODE-QUALITY §2, Consistency).

Load order inside the skill:

```
SKILL.md                     → the decision rules and the completeness gate
references/core.md           → this document: philosophy and boundaries
references/functions-and-classes.md   → the structural judgement (read early)
references/language-fundamentals.md   → semantics you must get exactly right
references/type-hints.md              → annotations, mypy/pyright, pydantic boundaries
references/data-structures.md         → container choice and complexity
references/decorators-and-generators.md
references/async-programming.md      → only when an event loop exists
references/exception-handling.md
references/packaging-and-dependencies.md → only when touching pyproject/dependencies
references/anti-patterns.md           → during review
```

## The Python philosophy map

Python's design principles (PEP 20, visible with `import this`) are not decoration. They are the same philosophy `RULEBOOK/ENGINEERING-PHILOSOPHY.md` states in general terms:

| Principle | What it demands in code |
|---|---|
| Explicit is better than implicit | Laziness, mutation, and I/O are visible in the name (`load_users`, not `get_users`, when it reads a database). |
| Simple is better than complex | The obvious solution. If the clever one needs a comment, use the obvious one. |
| Flat is better than nested | Early returns, guard clauses, guard clauses at the top of the function. |
| Readability counts | The reader is the next engineer, who has never seen this file. |
| Errors should never pass silently | Every `except` either handles the failure or re-raises with context. |
| Now is better than never — but never is often better than *right* now | Ship the working simple version; do not build speculative generality. |

Two consequences matter most:

1. **The standard library is the design.** Python code that reaches for a dependency before `functools`, `dataclasses`, `collections`, or `pathlib` is usually solving a problem the language already solved. CODE-QUALITY §6 governs the cases where it does not.
2. **Python has one obvious way per problem.** A second mechanism — `__getattr__` where a dict works, a metaclass where a decorator works, a class where a function works — is a signal that a requirement has been invented.

## Functions are the default; classes are the exception

This is the single most consequential judgement in this skill, and it is stated in full in `references/functions-and-classes.md`. In short:

A module of pure functions operating on dataclasses is the default architecture for Python software. A class earns its place when it owns state whose invariants must hold across a series of operations, and behaviour that is inseparable from that state. Everything else — a strategy object with one implementation, a manager wrapping one function, an abstract base class with one subclass — is indirection that ENGINEERING-PHILOSOPHY §3 prohibits.

The failure mode of agent-written Python is not too little abstraction. It is too much: layered class hierarchies that mirror a Java or TypeScript shape the requirement never asked for.

### Functions first, in code

One requirement — price an order — written as the shape most agents produce and as the shape Python intends. Both run. Only one is Python.

```python
# BAD: a manager class, a strategy interface with one implementation, a factory,
# and a result wrapper — four structures for one arithmetic rule.

class PricingStrategy:
    def compute(self, total: float) -> float: ...


class DiscountPricingStrategy(PricingStrategy):
    def __init__(self, discount: float) -> None:
        self._discount = discount

    def compute(self, total: float) -> float:
        return total * (1 - self._discount)


class PricingResult:
    def __init__(self, total: float, discounted: bool) -> None:
        self.total = total
        self.discounted = discounted


class PricingManager:
    def __init__(self, strategy: PricingStrategy) -> None:
        self._strategy = strategy

    def price(self, subtotal: float) -> PricingResult:
        discounted = self._strategy.compute(subtotal)
        return PricingResult(discounted, discounted != subtotal)


def build_pricing(discount: float) -> PricingManager:      # a factory with no axis of variation
    return PricingManager(DiscountPricingStrategy(discount))
```

```python
# GOOD: a dataclass where an invariant lives, and a function for the logic.

from dataclasses import dataclass


@dataclass(frozen=True)
class Money:
    cents: int
    currency: str

    def __post_init__(self) -> None:                      # the invariant is checked, not assumed
        if self.cents < 0:
            raise ValueError("money cannot be negative")


def price(subtotal: Money, discount_bp: int) -> Money:
    if not 0 <= discount_bp <= 10_000:
        raise ValueError("discount_bp must be within [0, 10000]")
    if subtotal.cents == 0:
        return subtotal
    return Money(subtotal.cents - subtotal.cents * discount_bp // 10_000, subtotal.currency)
```

Four structures became one class and one function. The class earns its place: it owns an invariant (`cents >= 0`) checked at construction and a currency that must be consistent across every operation. The function earns nothing extra — it is arithmetic, and arithmetic is a function. `build_pricing` disappears because there is exactly one strategy, and one implementation is not an abstraction (ENGINEERING-PHILOSOPHY §2.6, §3).

## What this skill is not

- **Not a framework guide.** FastAPI, Django, Flask, and SQLAlchemy appear only as boundary examples.
- **Not a data-science guide.** `pandas`/`numpy` appear only as the point where Python loops stop being the right tool.
- **Not an exhaustive language reference.** It teaches the parts of the language that carry engineering risk: mutability, scoping, the type system, laziness, concurrency, and error propagation.

## Relationship to the RULEBOOK

| Document | Relationship |
|---|---|
| `RULEBOOK/CODE-QUALITY.md` | §3 (type safety) is enforced here by §4 of `references/type-hints.md`; §5 (bloat) by §7 of `references/anti-patterns.md`; §6 (dependencies) by `references/packaging-and-dependencies.md`. CODE-QUALITY wins on general structure. |
| `RULEBOOK/SECURITY.md` | §4 (validation at boundaries) is the reason this skill insists that annotations are not validation. §5 (injection) applies to SQL, shell, and paths built in Python. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §2.6 and §3 are the tests applied to classes, decorators, and abstractions throughout. |
| `RULEBOOK/PROBLEM-SOLVING.md` | §5 (facts vs assumptions, version-dependent behaviour) is the reason version-sensitive constructs are labelled as such here. |
| `skills/backend/references/python-backends.md` | Framework and API depth. When a task is a Python backend, load both — this skill for the language, that one for the framework. |
| `skills/testing/references/unit-testing.md` | Test design. This skill only states language-specific expectations (`pytest`, async tests). |

## Reference links

Authoritative sources, in the order to consult them:

| Topic | Link |
|---|---|
| Official tutorial | https://docs.python.org/3/tutorial/ |
| Language and library reference | https://docs.python.org/3/library/ |
| `typing` module | https://docs.python.org/3/library/typing.html |
| PEP index (PEP 8 style, PEP 20 principles, PEP 484 typing) | https://peps.python.org/ |
| PEP 8 — style guide | https://peps.python.org/pep-0008/ |
| Packaging user guide | https://packaging.python.org/ |
| `asyncio` | https://docs.python.org/3/library/asyncio.html |
| mypy documentation | https://mypy.readthedocs.io/ |
| pyright documentation | https://github.com/microsoft/pyright |
| pydantic documentation | https://docs.pydantic.dev/ |
| pytest documentation | https://docs.pytest.org/ |

**Version discipline.** Python behaviour below 3.11 is not assumed. Where a feature is version-dependent (`asyncio.timeout`, `ExceptionGroup`, `tomllib`, `StrEnum`, `enum.StrEnum`, `itertools.batched`, free-threaded builds), this skill labels it. Verify the target interpreter before using it, per `RULEBOOK/PROBLEM-SOLVING.md` §5 — never assume a version from memory.

## Rules

- Functions first, classes on merit, abstractions on the second real call site.
- Every boundary input is validated by a schema; annotations are documentation, not verification.
- Blocking calls never execute inside a coroutine.
- Exceptions are specific, raised with context, and never swallowed.
- The standard library is the default dependency; each addition answers CODE-QUALITY §6.
- Prefer `pathlib`, f-strings, dataclasses, and context managers over their older equivalents in new code.

## Failure modes

- Writing Python that reads like Java, TypeScript, or Go — manager classes, namespace objects, one-impl interfaces, `getX()` accessors.
- Adding a class to a module that was three functions and would have stayed three functions.
- Treating type annotations as a validation layer and shipping unvalidated input.
- Building an async architecture for a synchronous problem, or calling `requests` inside an event loop.
- Choosing a data structure by shape ("a dict looks right") rather than by the operations it must support.