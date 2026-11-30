# Async Programming

Asyncio is not "async Python". It is a single-threaded event loop that runs coroutines cooperatively: **a coroutine runs until it awaits something that is not ready, and only then does another run.** Everything in this document follows from that sentence.

## 1. The event loop and `await`

```python
import asyncio

async def fetch_all(hosts: list[str]) -> list[bytes]:
    await asyncio.sleep(0)          # a yield point; gives other tasks a turn
    return [await fetch(h) for h in hosts]   # sequential, one at a time
```

- `await` is a **suspension point**. It hands control back to the loop and resumes when the awaited future completes. Between the `await`s, your code runs atomically — no other coroutine can interrupt it.
- `asyncio.run(main())` creates and closes the loop. It must be called at most once per program from synchronous code; call it at the entry point, not deep in a module.
- `await` is legal only inside `async def`. A coroutine object that is never awaited does nothing except emit a `RuntimeWarning` and hold the reference.
- **`async` is not threads.** There is one thread. Two coroutines never execute simultaneously; concurrency is interleaving at `await` points.

## 2. Coroutines, tasks, and why they differ

```python
async def work(delay: float) -> str:
    await asyncio.sleep(delay)
    return "done"

coro = work(1.0)                     # nothing has run yet
task = asyncio.create_task(coro)     # scheduled; the loop will run it at the next suspension point
result = await work(1.0)             # runs now, suspends this caller until complete
```

A coroutine is the recipe; a task is the running instance scheduled on the loop. Three consequences:

- `asyncio.create_task(...)` requires an **running loop** — it is valid only inside `async def`. Creating tasks from synchronous code is a bug; use `loop.run_in_executor` or a real thread.
- An un-awaited task that raises an exception is silently swallowed until it is ever inspected. Keep a reference to every task you create, and await it, or use `TaskGroup` (below), which handles this for you.
- A task keeps running after the coroutine that created it returns. There is no scope-based cancellation in plain asyncio; that is what `TaskGroup` adds.

## 3. `gather` vs `TaskGroup`

```python
# gather — fire-and-collect, no error propagation by default.
results = await asyncio.gather(fetch(a), fetch(b), fetch(c))

# gather — a failure in any one raises immediately, leaving the others orphaned.
first = await asyncio.gather(fetch(a), fetch(b), return_exceptions=True)  # all results or exceptions
```

Prefer `asyncio.TaskGroup` (Python 3.11+; version-dependent) for structured fan-out:

```python
async def load_all(urls: list[str]) -> list[dict]:
    async with asyncio.TaskGroup() as group:
        tasks = [group.create_task(fetch_json(u)) for u in urls]
        # group exits when every task completes
    # if any task raised, the exception group propagates here and siblings were cancelled
    return [t.result() for t in tasks]
```

`TaskGroup` gives you: cancellation of siblings on the first failure, collection of all exceptions into an `ExceptionGroup`, and a guaranteed point where everything is done. That is the structure worth reaching for. `gather` remains correct for fan-out where you want `return_exceptions=True` and no sibling cancellation — say so in a comment.

## 4. Cancellation and `CancelledError`

- **`asyncio.CancelledError` derives from `BaseException`, not `Exception` (3.8+).** A `try/except Exception` will not catch it. That is deliberate: cancellation is not an error condition you may swallow.
- Respond to cancellation by cleaning up in `finally` and re-raising. Swallowing `CancelledError` breaks `asyncio.timeout` and `TaskGroup`, which both depend on it to abandon work.
- A coroutine that catches `Exception` and returns normally can defeat a timeout's purpose. Structure cleanup as `finally`, and never convert cancellation into a success value.

```python
async def locked_op(client: Client) -> None:
    async with client.session() as session:      # released even on cancellation
        try:
            await session.execute()
        except asyncio.CancelledError:
            await session.record_aborted()
            raise                               # cancellation keeps propagating
```

## 5. Timeouts

```python
async def with_timeout() -> bytes:
    async with asyncio.timeout(5.0):            # 3.11+; cancels the body on expiry
        return await slow_download()
    # on expiry, raises asyncio.TimeoutError at this point
```

Rules:

- `asyncio.timeout` (3.11+) is the current mechanism. `asyncio.wait_for(coro, timeout)` is the older one and still correct, but it wraps the coroutine in a task each time.
- A timeout must cover **the whole operation**, not one await. Two nested timeouts with different budgets are confusing — one, at the outermost boundary.
- On timeout, the inner work is cancelled. If that work commits a side effect before it observes cancellation, you now have a half-completed operation — that is a design problem, not an asyncio problem.
- `asyncio.timeout_at` (3.11+) sets an absolute deadline for retry loops that share a budget.

## 6. Blocking calls in async code — the commonest defect

The rule is absolute: **never call a blocking function inside a coroutine.** The event loop is one thread; a blocking call freezes every other coroutine, including timeouts that were supposed to cancel it.

```python
# Bad: blocks the entire loop for the duration of the request.
async def fetch_json(url: str) -> dict:
    response = requests.get(url)          # synchronous socket call, no yield point
    return response.json()


# Good: the socket is awaited, the loop stays live.
async def fetch_json(url: str) -> dict:
    async with httpx.AsyncClient() as client:
        response = await client.get(url)
        response.raise_for_status()
        return response.json()
```

Common blocking calls that must be wrapped or avoided: `requests`, `psycopg2`/`pymysql` (sync drivers), `open().read()` on a large file, `time.sleep`, `subprocess.run`, `hashlib` on bulk data, `socket.recv`.

The legitimate escape is a thread pool, for genuinely blocking code you cannot replace:

```python
result = await asyncio.get_running_loop().run_in_executor(None, blocking_fn, arg)
```

That moves the block off the loop but does not make it free: the default executor has a bounded thread count, so a hundred concurrent `run_in_executor` calls queue anyway. Prefer the async library over the executor. Prefer `ProcessPoolExecutor` over the thread pool when the work is CPU-bound (see §8).

Also: **do not run CPU-bound pure-Python work in a coroutine at all**. A tight loop with no `await` hogs the loop and starves everything, including the timeout that was meant to stop it.

## 7. Async generators and async context managers

```python
async def stream(path: Path) -> AsyncIterator[bytes]:
    async with aiofiles.open(path, "rb") as fh:
        while chunk := await fh.read(8192):
            yield chunk
```

- Consume with `async for` / `async with`, only inside `async def`.
- An async generator's `finally` runs when it is closed. Close it explicitly with `aclose()`, or run it under `asyncio.timeout`/`TaskGroup`, which do so on exit. An abandoned async generator raises `Task was destroyed but it is pending` and holds its resource.
- `@asynccontextmanager` is the async form of `contextmanager` — everything after `yield` runs on `__aexit__`, including on cancellation.
- Async generators combined with cancellation are where leaks live: the generator that owns a connection must close it in `finally`, and the consumer must trigger that `finally`.

## 8. Structured concurrency, in form

The rule: a coroutine owns the tasks it starts, and nothing outlives its `async with`.

```python
async def process_batch(items: list[Item]) -> list[Result]:
    async with asyncio.TaskGroup() as group:          # the concurrency boundary
        sem = asyncio.Semaphore(32)                  # bounded fan-out
        async def one(item: Item) -> Result:
            async with sem:
                return await handle(item)
        tasks = [group.create_task(one(i)) for i in items]
    return [t.result() for t in tasks]
```

The semaphore is not speculative generality — an unbounded fan-out on an unknown input size is a resource-exhaustion bug. Size it against the dependency you are calling, not against your CPU count.

Async iteration without `TaskGroup` (rare, e.g. subscribing to a stream) requires an explicit lifetime contract: start, stop event, and cleanup in `finally`. Write that contract in a comment stating who closes the iterator.

## 9. Threads and processes, from an async mind

| Mechanism | Use when |
|---|---|
| Coroutines on one loop | Thousands of I/O-bound operations, one process. The default for I/O-bound concurrency. |
| `run_in_executor` (default ThreadPool) | Wrapping blocking calls you cannot escape. Not a scaling strategy. |
| `asyncio.to_thread(fn, *args)` (3.9+) | The readable spelling of the above for one-off calls. |
| `ProcessPoolExecutor` | CPU-bound Python work. Real parallelism; serializes the arguments. |
| Multiple loops in multiple threads | A real design decision with a cost — `asyncio.run_coroutine_threadsafe`, and loop-local state. Raise it before doing it (CORE §4.2). |

Mixing sync and async code in one function is the structural defect: either the call chain is async and everything is awaited, or the entry point is synchronous and drives one loop. A hybrid `def maybe_async()` that behaves differently based on `asyncio.iscoroutinefunction` is a defect.

## 10. Debugging async code

- `asyncio.all_tasks()` and `task.get_name()`/`set_name()` — name your tasks when a failure needs tracing.
- Enable debug mode in development (`PYTHONASYNCIODEBUG` or `loop.set_debug(True)`) — slow callbacks and un-awaited coroutines become warnings.
- "Loop closed with pending tasks" means a task outlived its owner. Fix the ownership, do not silence it.
- Slow-callback and `Executing <Task...> took X seconds` warnings are the loop telling you a blocking call slipped in. Believe them.

## Rules

- No blocking calls inside a coroutine, ever. Wrap or replace them.
- Coroutines that must be awaited are awaited; tasks created are tracked.
- `TaskGroup` for fan-out; `asyncio.timeout` for deadlines; `CancelledError` propagates after cleanup.
- Bound the fan-out with a semaphore sized to the dependency.
- One async style per process; sync code drives one loop from the entry point.

## Failure modes

- `requests.get()` in an async handler, freezing every other request on the loop.
- `asyncio.create_task` inside a loop that never joins it, so failures and lifetimes vanish.
- `except Exception` catching and swallowing `CancelledError` (it cannot — `BaseException`), so timeouts stop working and nobody notices for a year.
- `await asyncio.sleep(0)` sprinkled around as if it made code concurrent.
- An async generator abandoned without closing, leaking the connection it holds.
- Retry loops with a per-attempt timeout and no overall deadline — total latency unbounded.
- Faking concurrency by wrapping `time.sleep` in `run_in_executor` inside a `TaskGroup` of 500 tasks, exhausting the thread pool.