# Decorators and Generators

Both mechanisms are smaller than they look. A decorator is a function that takes a callable and returns a callable. A generator is a function that suspends. Once those are exact, the bugs they cause — lost metadata, lazy surprises, coroutines never awaited — disappear.

## 1. How decorators actually work

```python
def trace(func):                       # takes a callable
    @functools.wraps(func)             # copies __name__, __doc__, __module__, __wrapped__
    def wrapper(*args, **kwargs):
        print(func.__name__)           # runs before
        return func(*args, **kwargs)   # runs the original
    return wrapper                     # returns a callable
```

`@trace` above `def send(...)` is exactly `send = trace(send)`. There is no decorator protocol, no registry, no meta-object. Consequences:

- The decorated name is bound to the *new* function, at module import time, once.
- `wrapper` replaces the original everywhere, including inside the module that defines it and in tracebacks — hence `functools.wraps`, which restores the identity a debugger and a reader need. Without it, `help()` and tracebacks report `wrapper`.
- A decorator that mutates or drops the return value changes the contract. That must be stated in the docstring, because the signature no longer tells the truth.
- Decorators evaluate once at definition. State accumulated in the decorator scope is module-global state; think hard before adding it.

### Decorators with arguments

```python
def retry(times: int = 3, backoff: float = 0.5):
    def decorator(func):                      # the real decorator
        @functools.wraps(func)
        def wrapper(*args, **kwargs):
            for attempt in range(times):
                try:
                    return func(*args, **kwargs)
                except Exception:
                    if attempt == times - 1:
                        raise
                    time.sleep(backoff * (2 ** attempt))
        return wrapper
    return decorator


@retry(times=5, backoff=1.0)
def fetch(url: str) -> bytes: ...
```

`@retry(times=5)` calls `retry`, which returns the decorator. If the argument form is not needed, the one-argument form above is simpler — do not write the three-level version for the sake of symmetry.

### Stacking order

```python
@a
@b
def f(): ...
# is f = a(b(f)) — b applies first, a second.
```

Order matters when both wrap behaviour (the inner one runs closest to the call). Put the outermost decorator first, and keep stacks to one. A stack of three decorators is three places the traceback must be read through.

### Class decorators

```python
def register(cls):
    REGISTRY[cls.__name__] = cls          # registration without a metaclass
    return cls

@register
class JsonHandler: ...
```

Legitimate uses: registration, adding a class to a `__all__`-adjacent structure, `dataclasses.dataclass` itself. Illegitimate: injecting methods or rewriting behaviour — that is a metaclass's job, and both belong in a framework, not application code.

### When a decorator is the wrong tool

Use a plain call when the wrapping adds nothing. A decorator earns its place when it removes a repeated, *load-bearing* concern at several call sites: retries with backoff, timing metrics, authorization on every endpoint handler, `functools.cache`. One call site is just an inline wrapper.

```python
# Bad: a decorator for behaviour used once, which hid the call entirely.
@log_start
def square(n: int) -> int:
    return n * n


# Good: the behaviour is visible where it happens.
def square(n: int) -> int:
    logger.debug("squaring %d", n)
    return n * n
```

Never use a decorator to: validate a function's body, mutate its arguments silently, convert exceptions to values without saying so in the docstring, or implement a singleton.

## 2. Generators, generator functions, coroutines

Three different things that use the same syntax:

| Term | What it is |
|---|---|
| Generator function | A `def` containing `yield`. Calling it returns a generator immediately and runs no body code. |
| Generator | The iterator the call returned. Suspends at each `yield` and resumes at `next()`. |
| Coroutine | `async def`. A different mechanism entirely — resumed by the event loop. |

```python
def read_lines(path: Path) -> Iterator[str]:      # a generator function
    with path.open() as fh:
        for line in fh:
            yield line.strip()                    # suspends here, one line at a time

for line in read_lines(log):                      # constant memory, lazy
    if "ERROR" in line:
        print(line)
```

Rules:

- **A generator's body does not run until the first `next()`.** Placing side effects outside the loop is the classic surprise; if you need eager validation, validate explicitly at the top of the function and return a generator, or write the function eagerly.
- **A generator is exhausted once.** Iterating twice yields nothing the second time. Re-create it, or use `itertools.tee` deliberately.
- **A generator never raises until iterated.** Exceptions inside it surface at the consumer's `next()`, which can be a different stack frame, a different function, or a different thread.
- **`return` in a generator ends it** (raising `StopIteration` to the consumer). It cannot return a value.
- **`yield from`** delegates to a sub-iterable, transparently forwarding `send`, `throw`, and `close`. Use it for wrapping: `yield from inner_source()`, not a `for` loop that forwards values and drops exceptions.

```python
def filtered(source: Iterable[str], needle: str) -> Iterator[str]:
    yield from (line for line in source if needle in line)  # transparent delegation
```

Never `yield from` a list — that is a `for` loop's job and reads worse.

### Generators as pipelines

```python
def parse(lines: Iterable[str]) -> Iterator[dict]:
    for line in lines:
        yield dict(zip(HEADERS, line.split(",")))

def keep_valid(rows: Iterable[dict]) -> Iterator[dict]:
    for row in rows:
        if row["id"].isdigit():
            yield row

rows = keep_valid(parse(read_lines(path)))    # one pass, no intermediate lists
```

This is composition without classes: three functions, one data direction, each independently testable. It is also lazy — the last row of a gigabyte file costs nothing until asked for.

## 3. Context managers

A context manager pairs acquisition with guaranteed release, and puts the pairing in the syntax instead of the reader's memory.

- Use `with` for every resource with a close/release step: files, locks, sockets, database transactions, temporary directories.
- Use `with` plus multiple items in one statement when they share a lifetime.
- `contextlib.contextmanager` writes a context manager as a generator: everything before `yield` runs on `__enter__`, everything after on `__exit__` — **including on the exception path**.

```python
from contextlib import contextmanager
from pathlib import Path


@contextmanager
def atomic_write(path: Path):
    tmp = path.with_suffix(".tmp")
    fh = tmp.open("w")
    try:
        yield fh
        fh.flush()
        fh.close()
        tmp.replace(path)          # only on clean exit
    finally:
        fh.close()                 # idempotent; the replace above already closed it
```

```python
@contextmanager
def timed(label: str):
    start = time.perf_counter()
    try:
        yield
    finally:
        logger.info("%s took %.3fs", label, time.perf_counter() - start)
```

- **`async with`** for resources whose release is asynchronous: `contextlib.asynccontextmanager`, async sessions, connection pools. Write `await` before the `yield` in the async variant.
- **`ExitStack`** for a dynamic number of context managers acquired in a loop. `with ExitStack() as stack:` then `stack.enter_context(...)` — all are released in reverse order on exit, including on exceptions.
- **`contextlib.suppress(exc)`** is an explicit, narrow swallow. It is correct only when the exception is genuinely and entirely expected — and the intent is stated in a comment. It is not a substitute for error handling.
- Never write a context manager whose `__enter__` acquires something that cannot be released by `__exit__` in every path (an external lock, a subprocess with no `kill`). That pairing is a leak with syntax.

## 4. Async generators and async context managers

```python
async def stream_rows(query: str) -> AsyncIterator[dict]:
    async with db.cursor(query) as cur:
        async for row in cur:            # suspends per row; the cursor closes with the loop
            yield dict(row)
```

Rules:

- `async for` / `async with` only in `async def`. A regular `for` over an `AsyncIterator` never terminates or errors — it just returns a corrupted object.
- **Close async generators explicitly** (`aclose()`), or run them under `asyncio.timeout()`/`TaskGroup` so the loop closes them. An unclosed async generator leaves a pending task behind, which is where "loop never finishes" bugs come from.
- `@asynccontextmanager` covers async `with`; see `async-programming.md` for cancellation, timeouts, and TaskGroup semantics that determine whether the finally-block cleanup actually runs.

## Rules

- A decorator is a function taking a callable and returning one. `functools.wraps` on every one.
- Decorators with arguments are a factory of decorators — write the three-level shape only when the argument form is actually needed.
- A generator's body runs on the first `next()`, never at call time.
- `with` for every resource pairing; `contextmanager` when the pairing is one block; `ExitStack` when the count is dynamic.
- `async with`/`async for` never appear in synchronous code, and async generators get closed.

## Failure modes

- A decorator without `functools.wraps`, breaking tracebacks and introspection.
- A decorator that mutates a global registry and is then applied twice, or not applied because the module was imported differently.
- A generator with eager validation deferred into the loop body, so the error surfaces 5 000 lines later.
- Iterating a generator twice and getting nothing the second time.
- A `contextmanager` that acquires a lock before `yield` and releases a *different* one after.
- `async for` written in a sync function, or an async generator abandoned without `aclose()`.