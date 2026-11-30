# Anti-Patterns

Review checklist in code form. Each entry states the pattern, the defect it causes, and the fix. This is the fast reference; `SKILL.md` §15 is the gate.

---

## 1. Excessive class creation

Classes accumulate because they look like structure. They are cost: instantiation order, state lifetime, and a shape every reader must hold.

```python
# Bad: five classes, three of which exist once each, to render one report.
class RowFormatter:
    def format(self, row): ...

class HeaderFormatter:
    def format(self, columns): ...

class TableBuilder:
    def build(self, rows, columns): ...

class ReportContext:
    def __init__(self, rows, columns): self.builder = TableBuilder()

class ReportRenderer:
    def render(self, rows, columns):
        return ReportContext(rows, columns).builder.build(rows, columns)


# Good: three functions, one data direction, nothing instantiated.
def format_row(row: Mapping[str, object]) -> list[str]: ...
def format_header(columns: Sequence[str]) -> list[str]: ...
def render_report(rows: Sequence[Mapping[str, object]]) -> str: ...
```

Test: *does this class hold state with invariants and behaviour that maintains them?* If not, it is a function (`functions-and-classes.md` §2). ENGINEERING-PHILOSOPHY §3: no abstraction with one call site.

## 2. Bare `except`

```python
# Bad: catches everything, including Ctrl-C and SystemExit.
try:
    run_job()
except:
    state = "failed"


# Good: the branch that can actually occur, handled or translated.
try:
    run_job()
except JobTimeout as exc:
    logger.warning("job timed out", exc_info=True)
    state = "timeout"
except Exception as exc:
    raise JobFailedError("job execution failed") from exc
```

`except BaseException` is never correct in application code. See `exception-handling.md` §1.

## 3. Unnecessary global state

```python
# Bad: module-level mutable state, mutated from three modules.
CURRENT_USER = None

def handle(request):
    global CURRENT_USER
    CURRENT_USER = load_user(request.user_id)


# Good: the value is a parameter; stateful collaboration is an explicit object.
def handle(request, users: UserLookup) -> Response:
    current_user = users.by_id(request.user_id)
    ...
```

Module-level constants are fine. Module-level mutable state is a defect: it makes the order of imports matter, hides dependencies, and breaks every test run in sequence. For request-scoped values in async code, `contextvars` is the correct tool — explicit and scoped, not a global.

## 4. Mutable default arguments

The default is evaluated **once, when the function is defined**, and shared by every call. The bug is silent and grows state.

```python
# Bad: every call without `target` appends to the same list.
def add_item(item, into=[]):
    into.append(item)
    return into

add_item("a")            # ['a']
add_item("b")            # ['a', 'b']  <- the same list from the previous call


# Good: the default is created per call.
from dataclasses import dataclass, field

def add_item(item, into=None):
    into = [] if into is None else into
    into.append(item)
    return into


# Good: a dataclass does it right with default_factory.
@dataclass
class Bucket:
    items: list[str] = field(default_factory=list)
```

## 5. Overcomplicated inheritance

```python
# Bad: behaviour shared through a three-level chain; the base is a grab-bag.
class Base:
    def log(self): ...
    def validate(self): ...
class ServiceBase(Base):
    def __init__(self, config): ...
class AbstractProcessor(ServiceBase):
    def process(self): ...          # abstract in everything but name
class concrete_processor(AbstractProcessor):
    def process(self): return self.validate(self.log(...))


# Good: the shared code is a function; the hierarchy is one level or zero.
def validated_log(logger, config, message): ...

def concrete_process(logger, config, payload): ...
```

Composition over inheritance (`functions-and-classes.md` §4): pass the collaborator, do not inherit from a class whose only job is to hand it to you.

## 6. Unnecessary decorators

```python
# Bad: a decorator whose behaviour is needed once, which hid the call.
@timed
def nightly_sync():
    heavy_work()

nightly_sync()   # a reader of nightly_sync cannot see that timing happens


# Good: the concern is visible at the one place it matters.
def nightly_sync():
    started = time.perf_counter()
    heavy_work()
    logger.info("sync took %.3fs", time.perf_counter() - started)
```

A decorator earns its keep when the concern repeats at several call sites and is not the point of the function (`retry`, `cache`, `functools.wraps`-preserving authorization). It must always use `functools.wraps` (`decorators-and-generators.md` §1).

## 7. Improper asynchronous programming

```python
# Bad: a blocking HTTP call parked inside a coroutine; the whole loop stalls for the request.
async def load(url: str) -> dict:
    return requests.get(url).json()


# Bad: a task created and never awaited; its failure disappears until something inspects it.
async def schedule(urls):
    for u in urls:
        asyncio.create_task(fetch_one(u))


# Good: awaited concurrency with structure and a deadline.
async def load(urls: list[str]) -> list[dict]:
    async with asyncio.timeout(10):
        async with asyncio.TaskGroup() as group:
            tasks = [group.create_task(fetch_json(u)) for u in urls]
    return [t.result() for t in tasks]
```

Full rules in `async-programming.md`. The blocking-call defect is the commonest async bug in agent-written Python.

## 8. Excessive use of `Any`

```python
# Bad: Any propagates and silently disables checking for the whole module.
def merge(configs: list[Any]) -> Any:
    for key in configs[0].keys():
        configs[0][key] = configs[1][key]
    return configs[0]


# Good: the shape is declared, unvalidated data is validated at the boundary.
from pydantic import BaseModel

class SettingsModel(BaseModel):
    model_config = ConfigDict(extra="allow")

def merge(configs: list[SettingsModel]) -> SettingsModel:
    base = configs[0]
    for other in configs[1:]:
        base = base.model_copy(update=other.model_dump(exclude_unset=True))
    return base
```

`Any` belongs at one narrow point, immediately narrowed (`type-hints.md` §3). CODE-QUALITY §3 requires `unknown`-plus-narrowing over assertion; Python's equivalent is `object` plus a guard, or a validator.

---

## Additional patterns that produce the same class of defect

### Star imports

```python
# Bad: the name's origin is unknowable, and it collides silently.
from os import *


# Good: explicit names, so collisions are loud.
from os import getenv
```

### Late-binding closures in loops

```python
# Bad: every lambda captures the same final `handler`.
handlers = []
for handler_name in ("a", "b", "c"):
    handlers.append(lambda: run(handler_name))     # all three run "c"

# Good: capture the value at definition time.
handlers.append(lambda name=handler_name: run(name))
```

### Shadowing builtins

```python
# Bad: `list`, `dict`, `id`, `type`, `input`, `format`, `max` as local names.
def build(type: str, id: int, list: list[dict]) -> dict: ...
```

Rename the local. Shadowing a builtin breaks the builtin for the rest of the function and misleads the reader.

### `except Exception: pass`

Not a pattern — a defect (CODE-QUALITY §4.2). Every failure that reaches a handler must be handled, translated with `raise ... from`, or re-raised.

### Comparing singletons with `==`

```python
# Bad: calls __eq__, which a suboptimal type may overload to something surprising.
if config.get("timeout") == None:

# Good.
if config.get("timeout") is None:
```

### Deeply nested comprehension abuse

```python
# Bad: two loops and a condition and a nested call, in one expression.
result = [f"{a}{b}" for a in xs for b in ys if b not in a and len(a + b) > 3 and a.isalpha() and b.isalpha()]
```

Split it into a generator pipeline or a small loop with a named predicate. A comprehension is a map or a filter, not a program.

### Class-level mutable attributes

```python
# Bad: the attribute belongs to the class, so every instance shares one registry.
class Registry:
    entries = {}          # all instances mutate the same dict

    def add(self, k, v):
        self.entries[k] = v     # looks like instance state, is class state


# Good: per-instance state created in __init__.
class Registry:
    def __init__(self) -> None:
        self.entries: dict[str, object] = {}
```

### Stringly-typed APIs

```python
# Bad: valid values are discovered by reading the implementation.
def connect(mode: str, region: str) -> Client: ...

# Good: a closed, checked set.
Mode = Literal["read", "write"]
REGIONS = frozenset({"eu-west-1", "us-east-1"})

def connect(mode: Mode, region: str) -> Client:
    if region not in REGIONS:
        raise ValueError(f"unknown region: {region!r}")
```

### The over-verbose variant

A final note in the opposite direction (CODE-QUALITY §5.3): the fix for long code is not always short code. Removing error handling to make a function shorter is the most expensive style error in Python. Hand-rolled `try/finally` plus narrow `except` plus translated exceptions is **longer** than `except Exception: pass`, and correct. Length follows the requirements; it never leads them.

## Failure modes

The review-grade list. Each entry is a defect you can name in a diff without reading the ticket.

- **A class that holds one method and no state.** `class ReportGenerator: def generate(self, rows): ...` is `def generate(rows)`. See §1.
- **A mutable default argument.** `def append_to(item, target=[])` shares one list across every call, forever. Use `None` plus an explicit default inside the body. See §4.
- **A bare `except:` or `except Exception: pass`.** Swallows `KeyboardInterrupt`, `SystemExit`, and every real defect. See §2.
- **Mutable module-level state.** `CACHE = {}` at module scope, mutated by whoever imports it. Pass it explicitly, or use `contextvars` for request scope.
- **`from x import *`.** The origin of every name becomes unknowable and collisions are silent. See the additional patterns.
- **A class-level mutable attribute.** `class Registry: entries = {}` gives every instance the same dict. See the additional patterns.
- **Annotations treated as validation.** `def set_discount(user_id: int, percent: float)` receiving raw request args — the names lie, the runtime does not check. Validate with a schema at the boundary.
- **A blocking call inside a coroutine.** `requests.get` under `async def` freezes the loop for the duration. See §7.
- **`asyncio.gather` without a cancellation/exception policy.** One task fails, the rest are orphaned, and the exception surfaces from a place unrelated to the cause.
- **`global` anywhere in application code.** A `global` declaration is a signal the function should be a method, or the value should be a parameter.
- **`is` on a value that is not a sentinel.** `x is "admin"` depends on CPython interning, an implementation detail. Use `==` for values, `is` for `None`/`True`/`False`/your own `object()` sentinel.
- **A `lambda` assigned to a name.** It is a `def` with worse tracebacks and no docstring.
- **A comprehension carrying two loops, a condition, and a nested call.** A comprehension maps or filters; it is not a program.
- **`Any` at a boundary and never narrowed.** `Any` disables the checker for everything downstream. Narrow to `object` plus a guard, or validate. See §8.
- **A decorator that adds a frame and nothing else.** `@log_arguments` on a one-line function is cost with no benefit. See §6.
- **A generator exhausted and then iterated again.** The second pass yields nothing and the bug appears far from the generator.
- **`os.path` strings where `pathlib.Path` works.** Path concatenation by `+` breaks on Windows and is unreadable.
- **`except` around a block that should not fail.** A defensive branch for an unreachable failure adds an untested path (CODE-QUALITY §5.1).
- **Error handling deleted to make a function shorter.** The single most expensive "fix" available in Python.
- **A second mechanism for a job the standard library does.** `__getattr__` where a dict works, a metaclass where a decorator works. Name the requirement that forced it, or delete it.