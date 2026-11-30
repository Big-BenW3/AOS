# Type Hints

Python's type system is **gradual**: annotations are optional, erased at runtime unless explicitly enforced, and checked by a static analyzer you run separately. That is the whole design (PEP 484). It means two very different things, and conflating them is the defect this document exists to prevent:

1. **Types are documentation and static verification.** They make the contract reviewable and let mypy/pyright catch whole classes of defect before execution. This is their job, and it is worth doing.
2. **Types are not runtime validation.** `def f(x: int)` raises nothing when called with a string. A boundary that trusts its annotations is an unvalidated boundary, and `RULEBOOK/SECURITY.md` §4 treats it as such. Enforcement is a separate, explicit act — pydantic, `attrs` validators, or a hand-written parser at the boundary.

## 1. The gradual typing model

Annotate from the outside in: the public surface of a module, then the functions you touch. Do not stop a bug fix to annotate 2000 lines of legacy internals — that adds review risk and no verification value.

Configure the checker once, in the repo:

```toml
# pyproject.toml
[tool.mypy]
python_version = "3.11"
strict = true
warn_unreachable = true
disallow_any_generics = true
```

`strict = true` turns on `--disallow-untyped-defs`, `--disallow-incomplete-defs`, `--warn-redundant-casts`, and friends. On an existing codebase, start with a narrower set and widen it; a checker that reports 40 000 errors checks nothing. Pyright is the alternative (`[tool.pyright]` with `typeCheckingMode = "strict"` in VS Code or CLI); pick one per repo, not both.

`from __future__ import annotations` (PEP 563) makes every annotation a string, which is what 3.9–3.10 needs for `list[int]` in older signatures and what forward references always needed. On 3.11+ it is still worth adding for import cost and to make forward references uniform.

## 2. Builtin generics, not `typing.List`

PEP 585 (3.9+) made the `typing` aliases `List`, `Dict`, `Tuple`, `Type`, `Set`, `FrozenSet` deprecated aliases for builtins. Write modern style:

```python
# Obsolete
from typing import List, Dict, Optional

def group(items: List[str]) -> Dict[str, List[int]]: ...
def first(xs: List[str]) -> Optional[str]: ...


# Current
def group(items: list[str]) -> dict[str, list[int]]: ...
def first(xs: list[str]) -> str | None: ...
```

For abstract containers, annotate with the `collections.abc` protocols — they since 3.9 support `[]`:

```python
from collections.abc import Iterable, Mapping, Sequence, Callable

def totals(rows: Iterable[Mapping[str, int]]) -> int: ...
```

Annotate with the **widest type that supports the operations you perform**. `Iterable[str]` for a parameter accepts lists, generators, and dict keys; `list[str]` refuses them. `Sequence` when you need indexing and `len`. This is not pedantry: the wide annotation is what makes the function usable and its contract honest.

## 3. `Any`, `object`, and honest escape hatches

| Use | When |
|---|---|
| `Any` | Truly dynamic data (JSON blobs, plugin attributes) at a narrow point, immediately narrowed by a guard or validator. `Any` is viral: it silently disables checking for everything it touches. |
| `object` | A value of unknown type you will *not* inspect. It accepts anything and permits no operations, which forces an explicit check. |
| `Unknown` | Not a Python construct — the TypeScript name for "check me before use". The Python equivalents are `object` plus a guard, or a pydantic `TypeAdapter` at the boundary. |

CODE-QUALITY §3 requires `unknown`-plus-narrowing over a cast. In Python, that means:

```python
# Bad: a lie the compiler believes for the rest of the function
payload = json.loads(body)["config"]["retry"]  # Any
retry: int = payload["max"]  # unchecked, no validation


# Good: the unknown is inspected at the boundary, once
from pydantic import BaseModel


class RetryConfig(BaseModel):
    max: int


envelope = json.loads(body)  # Any
retry = RetryConfig.model_validate(envelope["config"]).max
```

`cast(typ, value)` is `Any`'s sibling: it silences the checker without adding a runtime check. Each `cast` needs a comment stating the invariant the checker cannot see, exactly as CODE-QUALITY §3 requires for assertions. There is no `!` non-null operator in Python; the equivalents are `assert x is not None` (controlled by `-O`) and an explicit `raise`.

## 4. Type variables and bounds

```python
from typing import TypeVar
from collections.abc import Sequence

T = TypeVar("T")
Number = TypeVar("Number", bound=int | float)  # bound = "must be one of these"

def first(seq: Sequence[T]) -> T | None:
    return seq[0] if seq else None

def sum_values(values: Sequence[Number]) -> Number:
    ...
```

Rules:

- `bound` constrains the concrete type; `constraints` (positional args to `TypeVar`) enumerate allowed types. Prefer `bound`.
- A `TypeVar` used once in a signature adds nothing — that parameter may as well be its bound directly.
- `ParamSpec` (`P`) and `Concatenate` (`P.args, P.kwargs`) are the correct tools for typing higher-order functions and decorators precisely. Use them when a decorator must preserve the wrapped callable's signature (see `decorators-and-generators.md`).

## 5. `Protocol` — structural typing

```python
from typing import Protocol


class SupportsRead(Protocol):
    def read(self, n: int = -1) -> bytes: ...

def save(source: SupportsRead, path: Path) -> None: ...
```

`Protocol` describes what a caller does with the data, not what the value inherits from. It is the right annotation for "anything that can read bytes" — a file object, a socket, an in-memory buffer, a mock. Prefer it over:

- an ABC with `@abstractmethod`, which forces inheritance on callers that already work;
- `Any`, which accepts things that will crash at `source.read`;
- a concrete class name, which rejects valid duck types.

Use `@runtime_checkable` only when you actually want `isinstance` checks — and know it checks attribute *presence*, not signature.

## 6. Literal, Final, TypedDict, NewType, TypeAlias

```python
from typing import Final, Literal, NewType, TypedDict, TypeAlias

Mode = Literal["read", "write", "append"]        # a closed set of string values
MAX_RETRIES: Final = 3                            # reassignment is a type error
UserId = NewType("UserId", int)                   # a distinct type; runs as plain int


class DbRow(TypedDict):
    id: int
    email: str
    nickname: str | None                            # NotRequired: total=False variant


MODE_DEFAULT: Mode = "read"                        # version-dependent: okay on 3.11+
Handler: TypeAlias = Callable[[Event], None]
```

- `Literal` turns stringly-typed parameters into a checked set; adding a wrong string becomes an error. It is the fix for the `config_value(key, env)` anti-pattern.
- `Final` marks constants and marks attributes that must not be reassigned after `__init__`.
- `NewType` gives a distinct name for a primitive with domain meaning. At runtime it is the identity function (no cost, no validation) — pair it with boundary validation for the check.
- `TypedDict` describes a *known dict shape*, which is exactly what `json.loads` and CSV rows produce. `total=False` makes all keys optional; `Required`/`NotRequired` (3.11+) do it per key.
- `TypeAlias` (3.10+) makes a type alias explicit and checkable, instead of a bare assignment.

## 7. `@overload` and `Self`

`@overload` declares signatures the implementation does not have, for code whose return type depends on its input type. It exists for the reader and the checker, not the runtime.

```python
from typing import Literal, overload


@overload
def fetch(url: str, as_json: Literal[True]) -> dict: ...
@overload
def fetch(url: str, as_json: Literal[False]) -> bytes: ...
def fetch(url: str, as_json: bool) -> dict | bytes:
    data = _download(url)
    return json.loads(data) if as_json else data
```

`Self` (3.11+, `typing.Self`) types methods returning the receiver — `copy`, `with_x`, builder chains — correctly under subclassing, where a hardcoded class name lies. On older versions, annotate `-> Self` via the class name and accept the imprecision.

## 8. Runtime enforcement with pydantic

Annotations are not validation. When you need validation, say so with a real check:

```python
from pydantic import BaseModel, ConfigDict, EmailStr, Field, ValidationError


class SignupRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    email: EmailStr
    age: int = Field(ge=13, le=120)
    tags: list[str] = Field(default_factory=list, max_length=20)


def handle(payload: bytes) -> str:
    try:
        req = SignupRequest.model_validate_json(payload)
    except ValidationError as exc:
        raise InvalidRequest(f"signup payload invalid: {exc.error_count()} errors") from exc
    return create_user(req.email, req.age, req.tags)
```

Rules for boundary models:

- Validate **once, at the boundary**, then pass typed values inward (SECURITY §4). Re-validating the same invariant three layers deep is CODE-QUALITY §5.1's "repeated validation".
- `extra="forbid"` on public API models so unexpected fields are rejected, not silently ignored.
- Domain objects deeper in the system do not need to be pydantic models. Use frozen dataclasses for internal state; pydantic at the edge.
- Never use a pydantic model as a database row mapper without saying why.

## 9. Generics in classes

```python
from dataclasses import dataclass


@dataclass(frozen=True)
class Result(Generic[T]):
    value: T | None
    error: str | None

    @property
    def ok(self) -> bool:
        return self.error is None
```

A generic class is justified when the container genuinely holds a type the caller chooses (a repository, a page of results, a result envelope). It is not justified when the "generic" parameter has exactly one concrete type in the codebase — that is a `TypeVar` used once, and the class should just name the type.

## 10. Common checker findings and what they mean

| Finding | Meaning | Fix |
|---|---|---|
| `Missing type parameters for generic type "list"` | `list` alone means `list[Any]` | Parameterize, or annotate `list[object]` |
| `Returning Any from function declared to return "X"` | `Any` leaked through a boundary | Validate/narrow at the boundary that produced it |
| `Argument has incompatible type` | A real contract violation | Fix the call site, do not cast |
| `Need type annotation for "x"` | The checker cannot infer the element type | Add an annotation; do not `cast` |
| `unreachable` warning | A branch is provably dead after narrowing | Delete the branch or question the narrowing |

Treat findings as defects (CODE-QUALITY §1). The two illegitimate escapes are `# type: ignore` and `cast` — both require a same-line comment stating the invariant that justifies them.

## Rules

- Annotate public signatures first; widen coverage outward, not file-by-file.
- Use builtin generics and `X | Y`; the `typing.List`/`Optional` style is obsolete.
- `Any` is confined to boundary data and narrowed immediately; `object` when the value stays unexamined.
- Each `cast` and `# type: ignore` carries a comment stating the invariant.
- Validation is a runtime act with a validator; annotations never substitute for it.
- Prefer `Protocol` over ABCs and `Any` for structural parameters.

## Failure modes

- Believing `def f(x: int)` rejects a caller passing `"5"` — it does not, ever.
- `# type: ignore` pasted over a real contract violation, then never revisited.
- `Any` on a JSON payload propagating through a module, disabling checking everywhere downstream.
- An ABC with one subclass and one abstract method, where a `Protocol` or a plain function would do.
- `Optional[X]` everywhere while the code `assert`s non-null at the top — an honest signature would have said `X`.
- A `TypedDict` for data that is actually a record with behaviour; that is a dataclass.