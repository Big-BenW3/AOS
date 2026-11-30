# Exception Handling

Failures are part of the design, not the debris. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.2 requires you to state the failure behaviour before implementation: which type, what the caller sees, what is logged, whether it is retryable. This document is the mechanism.

## 1. The exception hierarchy

```
BaseException
├── SystemExit          # interpreter exit: raised by sys.exit()
├── KeyboardInterrupt   # Ctrl-C
├── GeneratorExit       # a generator being closed
└── Exception           # catch this, never BaseException
     ├── ArithmeticError
     │    ├── ZeroDivisionError
     │    └── OverflowError
     ├── LookupError
     │    ├── IndexError
     │    └── KeyError
     ├── OSError
     │    ├── FileNotFoundError
     │    ├── PermissionError
     │    └── ConnectionError      # parent of network errors
     ├── RuntimeError
     ├── StopIteration
     ├── TypeError / ValueError / AttributeError / NameError
     ├── UnicodeDecodeError
     ├── TimeoutError
     └── asyncio.CancelledError     # inherits BaseException in all current versions (3.8+)
```

Rules that follow from the tree:

- **Catch `Exception`, or a narrower class. Never `BaseException`.** Catching `BaseException` swallows Ctrl-C and `SystemExit`, and converts an operator's stop into a silent hang.
- **Never bare `except:`.** In Python 3 it means `except BaseException:`. It is a `SyntaxWarning` for a reason.
- Catch the narrowest class you can actually handle: `except OSError` for a file operation, `except ValueError` for a parse, `except KeyError` when the missing-key case is the branch you are implementing.
- A `finally` block runs on every path — success, exception, `return`, `continue`, `break`. A `except` block that re-raises must not forget the `finally` cleanup.

## 2. Custom exception design

Design the error types before writing the raising code. Ask: what does the caller *do* differently for each failure?

```python
class UserNotFound(Exception):
    """Raised when no user matches the requested id."""


class DuplicateUser(Exception):
    def __init__(self, email: str) -> None:
        super().__init__(email)
        self.email = email


class StorageUnavailable(Exception):
    """Retryable: the backing store failed. Carries no user data."""
```

Rules:

- **One exception per distinct failure the caller handles differently.** Three failures that all mean "the write did not happen" are one type. Twenty subclasses of one handler are noise.
- Derive from `Exception`, or from your module's own base (`class StorageError(Exception)`) so callers can catch a family.
- Carry the data needed to act — `user_id`, `key`, `row_number` — as attributes, not baked into a formatted string. A message is for humans; attributes are for code.
- **No control flow by exception.** `try: d[k] except KeyError:` is a lookup — use `d.get(k, sentinel)` or `in`.
- Keep exception names ending in `Error`, matching stdlib convention.

## 3. `raise ... from`, and hiding chains

```python
def load_config(path: Path) -> Config:
    try:
        raw = path.read_bytes()
        return Config.model_validate_json(raw)
    except FileNotFoundError:
        raise                       # propagate unchanged: the caller needs this exact type
    except ValidationError as exc:
        raise ConfigInvalidError(f"config at {path} is invalid") from exc   # context kept
    except OSError as exc:
        raise StorageUnavailable(str(path)) from exc                        # domain meaning, cause shown
```

- `raise NewError(...) from exc` sets `__cause__`; the traceback prints "The above exception was the direct cause of the following exception". Use it whenever you translate an exception type.
- `raise NewError(...) from None` suppresses the original. Use it only when the original is noise the caller must not see — and note it also hides it from your logs, so log it first.
- Plain `raise NewError(...)` inside an `except` still sets `__context__` implicitly ("During handling of the above exception, another exception occurred"). Explicit is better: state `from` deliberately.
- Never re-raise the *type* only and drop the instance: `raise ValueError` loses the message.

## 4. `try` / `except` / `else` / `finally`

```python
try:
    value = parse(raw)                # narrow: only the operation that can fail
except ValueError:
    logger.warning("parse failed for %r", raw[:50])
    raise ParseError(raw)             # translate, never swallow
else:
    commit(value)                     # runs only on success — the success path stays out of the risk zone
finally:
    release_lock()                    # always — undo the acquisition
```

Use `else` to keep the success path visually separate from the except body; use `finally` (or a context manager) for cleanup that must happen either way. Do not write cleanup logic in `except` and assume it also runs on success — that asymmetry is the bug.

**Context managers are the preferred cleanup mechanism** (`decorators-and-generators.md` §3) because the pairing cannot be forgotten. Use raw `try/finally` only when the acquisition is conditional and dynamic (`ExitStack`).

## 5. Exception groups

`ExceptionGroup` and `except*` (Python 3.11+; version-dependent) exist for when several failures happen at once — `asyncio.TaskGroup` fan-out, `concurrent.futures` batches.

```python
try:
    async with asyncio.TaskGroup() as group:
        tasks = [group.create_task(fetch_one(u)) for u in urls]
except* StorageUnavailable as eg:
    for exc in eg.exceptions:                 # matches by subgroup; non-matching siblings propagate
        logger.warning("store failed: %s", exc)
```

- An `ExceptionGroup` wraps a list of exceptions; `exc.exceptions` gives them back, and nesting is plain groups of groups.
- `except* TypeError` catches only that member of the group and re-raises the rest. It can appear multiple times, in any order, and runs all matching blocks.
- A `BaseExceptionGroup` (not `ExceptionGroup`) is the base for groups containing non-`Exception` members such as `CancelledError`. Do not add `except BaseExceptionGroup` to "be safe" — it defeats the exception hierarchy exactly as bare `except` does.
- Libraries and new code: raise a plain exception unless you truly have several simultaneous failures. Do not wrap every error in a group.

## 6. Never swallow, always decide

Every `except` block must do one of exactly three things:

1. **Handle it.** The failure is expected, the response is defined, and the code continues correctly on that path.
2. **Translate and raise.** The failure becomes a domain error, carrying context and the original cause.
3. **Re-raise unchanged.** The caller owns this type.

What is forbidden: `except Exception: pass`, `except Exception: continue`, `except Exception: logger.error(...)` followed by falling off the end, `except Exception: return None` (the caller cannot distinguish failure from a legitimate `None`), and bare `except:`. An empty or comment-only handler is a defect per CODE-QUALITY §4.2.

```python
# Bad: silent partial data loss; the caller cannot tell it happened.
try:
    rows = read_csv(path)
except OSError:
    logger.error("could not read %s", path)


# Good: the dependency failure is the caller's decision to make.
def read_rows_or_raise(path: Path) -> list[dict]:
    try:
        with path.open() as fh:
            return list(csv.DictReader(fh))
    except OSError as exc:
        raise SourceUnavailable(str(path)) from exc
```

Narrow exceptions for control flow are legitimate and different from swallowing:

```python
try:
    value = table[key]
except KeyError:
    value = default
```

That is not error handling. It is a lookup, and `table.get(key, default)` says so more plainly.

## 7. Logging versus raising

- **Log where the information exists; raise where the decision is made.** A deep function knows the row number; the caller knows whether to retry.
- **Do not log an exception you are re-raising** at every level. One log line at the boundary that decides the outcome, with `exc_info=True` (or `logger.exception(..., )` inside an `except`).
- **Never log secrets, tokens, full request bodies, or personal data** (SECURITY §11). Include identifying, non-sensitive fields and a correlation id.
- **Log injection:** strip newlines from untrusted values before putting them in a log record.
- `logging` calls take the format string and args separately: `logger.error("failed for %s", user_id)`, never `logger.error(f"failed for {user_id}")` — the f-string formats even when the level is disabled, and it defeats structured log processors.

## 8. When not to use exceptions

Use a return value when the outcome is a **normal, expected, non-exceptional result** and the caller will branch on it routinely:

```python
def parse_int(text: str) -> int | None:      # a value or absence; not a failure
    try:
        return int(text)
    except ValueError:
        return None
```

That is legitimate: `None` is the "not a number" answer, and the caller's `if value is None:` is the contract.

The `Result`-style pattern (returning a union of value/error) is a real option for a library whose callers branch on failure constantly — it makes failure paths visible in the type — but it is **not** the Pythonic default, and hand-rolling it in application code fails CODE-QUALITY §5 (unnecessary wrapper) unless two real call sites need it. Exceptions plus narrow types are the default mechanism.

Also: an exception class with a hierarchy deeper than two levels is a design smell. If there are `NotFoundError` variants for every table, you have namespaced by type what a field could name.

## Rules

- Catch `Exception` or narrower. Never `BaseException`, never bare `except:`.
- Each `except` handles, translates with `from`, or re-raises — nothing else.
- `raise ... from exc` whenever you change type; `from None` only when the original must be hidden, and log it first.
- `finally` (or `with`) for cleanup; never cleanup only in the `except` path.
- Failure is a normal return value only when the caller branches on it routinely.
- Log once, at the decision boundary, without secrets and without f-strings.

## Failure modes

- `except Exception:` around a block that also contains `await`, swallowing `CancelledError`'s siblings and masking a real bug.
- `raise ValueError(f"cannot process {x}")` from inside a `try` whose `except ValueError` then catches its own new exception.
- `logger.exception` in a loop, producing 10 000 identical traces for one failure.
- An error message containing the full payload, including secrets (SECURITY §11).
- Deep class hierarchies of exception types, so a caller must catch six classes to handle one failure.
- A bare `except: return None` on a function typed `-> dict`, so the failure is indistinguishable from an empty response.