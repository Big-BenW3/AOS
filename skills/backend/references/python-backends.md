# Python Backends

FastAPI and Django are different answers to different questions, and the wrong one costs months. This document covers framework choice, the async/sync decision, validation at the boundary, dependency injection and its cost, data access, migration ordering, and the Python-specific runtime security items that have no equivalent in a typed frontend. Language depth lives in `skills/python-engineering/`; this document covers only the parts that differ when Python runs a server.

## 1. Framework selection

| | FastAPI | Django |
|---|---|---|
| **Model** | Declarative route + Pydantic model, minimal framework | Batteries-included: ORM, admin, auth, migrations, template engine |
| **Validation** | Built in — Pydantic models on the route | Forms / serializers, wired by hand per route |
| **ORM** | Whatever you add (SQLAlchemy, Tortoise) | Built in, first-class, opinionated |
| **Async** | Native ASGI; `async def` routes run on the loop | ASGI since 3.0, `async def` views since 3.1, **no async ORM** |
| **Choose when** | An HTTP API is the deliverable and you want the schema to be the contract | The deliverable includes admin, auth, sessions, and an ORM you do not want to assemble |

Pick FastAPI for an API service whose contract matters. Pick Django when the admin interface, the auth system, and the migrations tooling are work you would otherwise do by hand — the "batteries" are real and they are maintained. Neither is a default: a three-endpoint JSON service does not need Django's template engine, and a Django-shaped application with admin screens does not get faster by being rewritten as thin routes (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.4).

Whichever is chosen, the route-handler layering in `skills/backend/references/api-design.md` §2 is unchanged. FastAPI's dependency system and Django's class-based views both look like an invitation to put logic in the framework layer; resist it. A route is an adapter.

## 2. Async versus sync endpoints

This is the decision that most often gets made wrong, because FastAPI makes it look like a preference.

```python
from fastapi import FastAPI

@app.post("/api/v1/users")
async def create_user(payload: CreateUserRequest) -> UserResponse:
    # Runs on the event loop. EVERYTHING here blocks every other request.
    user = await user_service.create(payload)        # correct: awaited, non-blocking
    report = build_report(payload)                   # DEFECT: 400 ms of CPU on the loop
    return to_response(user)

@app.get("/api/v1/reports/{id}")
def get_report(id: str) -> ReportResponse:           # sync def → run in the threadpool
    return to_response(report_service.load(id))      # blocking is fine here
```

**Fastify's `def`/`async def` distinction, stated precisely:**

- An `async def` endpoint runs **on the event loop**. Any blocking call in it — a CPU section, a synchronous database driver, `time.sleep`, a file read — stalls the entire process for its duration.
- A plain `def` endpoint is run in a threadpool (Starlette's `run_in_threadpool`, default 40 concurrent tokens). Blocking code in it is fine and bounded by the pool size.
- Django is **entirely synchronous**. An `async def` view since Django 3.1 (version-dependent — verify the target version) runs on the ASGI loop, but the Django ORM is not async-safe: use `sync_to_async`, or keep the view sync. Mixing a sync ORM call into an async view re-blocks the loop.

The rule: **`async def` is a promise that nothing inside blocks.** If you cannot make that promise for a route, declare it `def` and let the threadpool handle it. The cost of the wrong choice is not "slightly slower" — it is a process-wide stall that manifests as timeouts on unrelated endpoints.

## 3. Blocking is a defect

The catalogue of calls that block, wherever they appear in async code:

```python
async def handler(payload: Payload) -> None:
    time.sleep(0.05)                    # sleeps the loop
    requests.get(url)                   # blocking HTTP — the commonest one
    open(path).read()                   # blocking file I/O
    conn.execute(sql)                   # sync DB driver (psycopg2, sqlite3)
    subprocess.run(cmd, check=True)     # waits, and holds the loop
    smtplib.SMTP(...).send(msg)         # blocking SMTP

    await asyncio.to_thread(build_report, payload)    # correct: off the loop
    async with httpx.AsyncClient() as client:          # correct: async HTTP
        await client.get(url)
```

`asyncio.to_thread` (3.9+) is the correct escape hatch for a blocking function you cannot replace. It is bounded by the default thread-pool executor, so it is not an infinite resource — the same arithmetic as the connection pool (`skills/backend/references/scalability.md` §4).

Two async-specific hazards that are not "blocking" but produce the same class of bug:

- **An un-awaited coroutine does nothing.** It emits a `RuntimeWarning` and silently drops the work. A fire-and-forget endpoint returns 201 and never sends the email.
- **`asyncio.gather` fails fast and orphans siblings.** Use `asyncio.TaskGroup` (3.11+, version-dependent) when a failure in one task must cancel the others; `gather` only when `return_exceptions=True` and a partial result is the defined contract (`skills/backend/references/error-handling.md` §2 row 14).

## 4. Pydantic is validation. Annotations are not.

This distinction is the single most consequential Python backend rule, and `skills/python-engineering/` states it in full. Restated for the boundary:

```python
from pydantic import BaseModel, Field, ConfigDict, field_validator

class CreateUserRequest(BaseModel):
    # Pydantic v2: extra is rejected via model_config (v1 used `class Config`)
    model_config = ConfigDict(extra="forbid")

    email: EmailStr                       # format validated, not just typed
    display_name: str = Field(min_length=1, max_length=80)
    age: int = Field(ge=13, le=120)       # range validated
    role: Literal["member", "viewer"] = "member"

    @field_validator("display_name")
    @classmethod
    def name_is_not_blank(cls, v: str) -> str:
        if not v.strip():
            raise ValueError("display_name may not be blank")
        return v.strip()

@app.post("/api/v1/users", status_code=201)
async def create_user(payload: CreateUserRequest) -> UserResponse:
    # payload is validated: coerced, bounded, unknown fields rejected
    return to_response(await user_service.create(payload))
```

What the model does that an annotation cannot: **coercion and enforcement at runtime**. `age: int` in a function signature is documentation that a type-checker reads; `age: int = Field(ge=13)` in a Pydantic model is a check that runs on every request and rejects `-5`, `"12"`, `1e999`, and `{"age": null}` before the handler exists.

Rules:

- **The request model is the allowlist.** `extra="forbid"` means an unknown field is a 422, not a silently ignored key (`RULEBOOK/SECURITY.md` §4).
- **`EmailStr` requires `email-validator`** — it is not part of core Pydantic. Add the dependency deliberately (`RULEBOOK/CODE-QUALITY.md` §6).
- **Never `payload.dict()` into a response.** Map to an explicit response model. Pydantic `response_model=` (or serializer) does this for you if you use it; a hand-rolled `dict(user)` leaks `password_hash`.
- **Version-dependent:** `parse_obj`/`Config` (v1) versus `model_validate`/`ConfigDict` (v2). Verify which major version the project pins before writing either.

The response mapper is where domain errors become `ApiError` values — exactly one place, never per handler (`skills/backend/references/error-handling.md` §4.3). Register FastAPI's exception handlers for your domain error types and let Pydantic's `RequestValidationError` map to the standard `validation_failed` code.

## 5. Dependency injection and its cost

FastAPI's `Depends` is function-level DI with per-request caching. Django's equivalents are middleware, class-based view mixins, and settings.

```python
async def get_db() -> AsyncIterator[AsyncSession]:
    async with session_factory() as session:
        yield session                     # code after yield runs after the response is sent

async def require_admin(
    user: User = Depends(get_current_user),      # cached per request
) -> User:
    if user.role != "admin":
        raise ForbiddenError()                   # fail closed
    return user

@app.delete("/api/v1/users/{id}")
async def delete_user(
    id: UserId,
    admin: User = Depends(require_admin),        # authorization, server-side
    db: AsyncSession = Depends(get_db),
) -> None:
    await user_service.delete(db, id)
```

The cost, which is real and accumulates:

- **The request path becomes a graph you must trace.** Three levels of `Depends` on `Depends` is harder to read than three explicit arguments. Inline it when there is one call site.
- **`yield` dependencies run their teardown after the response is sent.** That is correct for closing a session and wrong for anything whose result the client sees. Do not put a commit behind `yield` and expect the client's 201 to mean it committed.
- **DI is not authorization.** `Depends(require_admin)` is a route-level check. The object-level check still lives in the service, per object, on every request (`skills/backend/references/authorization.md`).

Use `Depends` for the three things it genuinely hides: the request-scoped database session, the authenticated principal, and the small set of cross-cutting guards used by many routes. Everything else is an argument.

## 6. ORM versus raw SQL

| | ORM (SQLAlchemy, Django ORM) | Raw SQL |
|---|---|---|
| **Earn its place when** | CRUD, relationships, migrations in step with models, most routes | Reporting, bulk operations, a query the planner handles better written out |
| **Fails when** | The generated SQL is not what you assumed | The SQL is assembled from input |
| **The rule** | Read the generated SQL once on any hot path | Parameterize every value; allowlist every identifier |

Two specific rules for Python data access:

**Never build SQL by string formatting.** f-strings, `%`, `.format()`, and `+` on a query are SQL injection regardless of escaping applied afterwards.

```python
# Bad: injection, plain and simple
await conn.execute(f"SELECT * FROM users WHERE email = '{payload.email}'")
await conn.execute("SELECT * FROM t WHERE id = %s" % payload.id)

# Good: bound parameter, driver-handled
await conn.execute(text("SELECT * FROM users WHERE email = :email"), {"email": payload.email})
```

Identifiers cannot be bound. If a sort column or a table name comes from a request, resolve it through an allowlist to a constant and use the constant (`RULEBOOK/SECURITY.md` §5).

**The N+1 problem is the ORM's signature defect.** `for user in users: user.projects` issues one query per user. Use `selectinload` / `joinedload` / `prefetch_related` and confirm the query count in a test — see `skills/database-engineering/references/orm-patterns.md` §2.

Django's ORM is not async. Async engine (SQLAlchemy 2.0 `create_async_engine` with `asyncpg`) or sync engine behind `sync_to_async` — pick one per service, not per route.

## 7. Migration ordering in deployment

A schema migration and the code that reads it are deployed as two artifacts. The order matters and the wrong order is an outage:

```text
Correct, expand/contract:
  1. Deploy migration that ADDS the nullable column      (old code ignores it)
  2. Deploy code that WRITES the column and reads it      (both versions work)
  3. Backfill the historical rows                        (data migration, its own gate)
  4. Deploy code that REQUIRES the column                 (NOT NULL now safe)
  5. Deploy migration that drops the old column            (after nothing reads it)

Wrong:
  1. Deploy migration that RENAMES the column
  2. Deploy new code
  → between step 1 and 2, the running old code writes to a column that no longer exists
```

Run migrations **as a separate step before the new code starts serving**, and ensure the running instances are all on the new schema before the code that needs it. With multiple instances this is a rollout, not an event — the migration must be compatible with the old *and* the new code simultaneously.

Full treatment, including the rename sequence, lock risk, and the authority gate, lives in `skills/database-engineering/references/migrations.md`. A migration that moves data is a Level 3 decision (`RULEBOOK/CORE.md` §4).

## 8. GIL implications

CPython's Global Interpreter Lock means **Python threads do not run Python bytecode in parallel.** One process, one thread executing at a time.

Consequences for a backend:

| Workload | Correct concurrency | Why |
|---|---|---|
| I/O-bound (the normal backend case) | asyncio, or threads | The GIL is released on I/O; waiting is free |
| CPU-bound (image work, parsing, crypto) | A separate **process** pool, or a native extension, or a job worker | Threads give you interleaving, not speed |
| Mixed | Async service + process/queue for the CPU part | The CPU part must not hold the loop |

This is why password hashing, image resizing, and PDF generation belong in a worker (`skills/backend/references/background-jobs.md`) or a native library that releases the GIL — not in a `to_thread` call on a hot path. `argon2-cffi` and `bcrypt` are C extensions and behave correctly; a pure-Python hash does not.

**Version-dependent:** CPython 3.13's free-threaded build (PEP 703) removes the GIL. It is not the default production interpreter and does not change the guidance above until it is. Verify the interpreter in the target project before relying on either behaviour (`RULEBOOK/PROBLEM-SOLVING.md` §5).

Worker count for a WSGI service is not "more is better": `gunicorn -w 4 -k uvicorn.workers.UvicornWorker` gives four processes, each with an event loop *and* its own connection pool. Four processes times `max: 10` is forty server connections (`skills/backend/references/scalability.md` §4).

## 9. Python-specific security

Types do not protect a Python service. These do.

### 9.1 Never deserialize untrusted code

```python
import pickle, yaml

pickle.loads(request.body)                 # RCE. pickle executes constructors.
yaml.load(request.body)                    # RCE via !!python/object — use safe_load
yaml.load(request.body, Loader=yaml.FullLoader)   # still unsafe for untrusted input
eval(request.args["expr"])                 # RCE
exec(compile(request.args["src"], "<s>", "exec"))  # RCE
marshal.loads(blob)                        # same class of defect
```

`yaml.safe_load` is the correct default. `ast.literal_eval` is the safe subset for literals and nothing else. For anything authenticated but still cross-boundary (a signed job payload), use a versioned, integrity-checked format — not pickle.

### 9.2 Subprocess and shell injection

```python
import subprocess

subprocess.run(f"convert {input_path} {output_path}", shell=True)   # injection
subprocess.run("convert " + input_path, shell=True)                 # injection
os.system(f"convert {input_path}")                                  # injection

subprocess.run(["convert", input_path, output_path], shell=False)   # correct: argv array
```

With `shell=False` (the default) the list form passes arguments directly to `execve` — no shell parses them, so a filename containing `; rm -rf /` is one argument. Never `shell=True` with any string that contains input. Validate and confine paths separately: `os.path.join(base, name)` does not confine, so reject `..` and absolute paths and assert the resolved path starts with the base.

### 9.3 Template injection

```python
from flask import render_template_string, request

render_template_string(request.args.get("tpl"))       # SSTI: {{ 7*7 }} returns 49
render_template_string("Hello " + request.args["n"])  # SSTI via the context
```

Never pass user input as the **template source**. Pass it as **data** — `render_template("page.html", name=request.args["n"])` — and let the engine escape it. This applies to Django's `Template`/`format_string` paths and to Jinja2's `{% include %}` and `from_string`. `str.format` and `%` on a template with user data is the same bug in a different costume.

### 9.4 `assert` is never a user-input check

```python
def withdraw(amount):
    assert amount > 0, "amount must be positive"      # vanishes under python -O
```

`assert` is a debugging aid. It is stripped by `python -O` and `PYTHONOPTIMIZE=1`, so a control built on it is absent in optimized production. Every check on client input is a raised exception, not an assertion (`RULEBOOK/CODE-QUALITY.md` §4.2).

### 9.5 The rest of the runtime list

| Item | Rule |
|---|---|
| `random` module | Not a random source. Use `secrets` / `os.urandom` (`RULEBOOK/SECURITY.md` §8) |
| XML parsing | `xml.etree`/`lxml` expand entities by default → XXE and billion-laughs. Use `defusedxml`, or resolve entities off |
| `tempfile.mktemp` | A race. Use `NamedTemporaryFile`/`mkstemp` |
| `DEBUG = True` | Never outside local development. Django's debug page leaks settings and a Python console (`RULEBOOK/SECURITY.md` §14) |
| `SECRET_KEY`, `DATABASE_URL` | From the environment or a secret manager. A missing one is a startup failure, not a default (`RULEBOOK/SECURITY.md` §7) |
| `ALLOWED_HOSTS = ["*"]` | An explicit allowlist, or host-header attacks reach your views |
| `except Exception: pass` | Swallowing, in Python clothing. Same defect as a bare `catch {}` |
| Logging | Never log a secret, token, or full request body. Strip newlines from untrusted values before logging (`RULEBOOK/SECURITY.md` §11) |

## 10. Review checklist

- [ ] Every `async def` route contains no blocking call; anything blocking is `def` or `to_thread`.
- [ ] Every request boundary has a Pydantic model with `extra="forbid"` and explicit bounds.
- [ ] No `pickle`, unsafe `yaml.load`, `eval`, or `exec` on any input.
- [ ] No `subprocess` call with `shell=True` and a formatted string.
- [ ] No user input as a template source.
- [ ] No `assert` guarding a user-reachable path.
- [ ] Response serialization goes through an explicit model, not `dict(model_instance)`.
- [ ] Route-level authorization in DI; object-level authorization in the service.
- [ ] The generated SQL on every hot path has been read.
- [ ] Migration order is expand/contract, and the code is compatible with old and new schema simultaneously.

## Related documents

| Document | Relationship |
|---|---|
| `skills/python-engineering/` | Language depth: async semantics, functions over classes, type hints, exceptions |
| `skills/backend/references/typescript-backends.md` | The Node counterpart: framework choice, process lifecycle, worker threads |
| `skills/backend/references/api-design.md`, `error-handling.md` | The handler shape and error taxonomy this document's frameworks sit inside |
| `skills/backend/references/validation.md`, `authorization.md`, `authentication.md` | The security mechanics Pydantic and `Depends` serve |
| `skills/database-engineering/references/orm-patterns.md` | ORM versus SQL, N+1, generated migrations |
| `skills/database-engineering/references/migrations.md` | §7 deployment ordering in full |
| `RULEBOOK/SECURITY.md` | §4 validation, §5 injection, §7 configuration, §11 disclosure |
| `skills/product-engineering/references/technology-selection.md` | The framework decision this document defers to |

## Failure modes

- **`async def` with a blocking `requests` call inside**, stalling every request on the process.
- **An un-awaited coroutine**, so the 201 is returned and the work never happens.
- **Type annotations used as validation**, so `-5` and `{"age": null}` reach the service as if checked.
- **No `extra="forbid"`**, so an unknown field is silently ignored and the client believes it was applied.
- **`Depends` nested three deep** for something that has one call site and one argument.
- **A `yield` dependency whose teardown runs after the response**, so the client's 201 does not mean the write committed.
- **`pickle.loads` on a queue payload or a cookie**, which is remote code execution with extra steps.
- **`yaml.load` without `safe_load`**, which is the same defect in a different format.
- **`shell=True` with an f-string**, which is command injection with a filename as the vector.
- **User input as a template source**, which is SSTI and yields `{{ 7*7 }}`.
- **`assert amount > 0`**, which is absent the first time the service runs optimized.
- **A migration that renames a column deployed before the code that reads the new name**, so the running old code writes to a column that no longer exists.
- **Four gunicorn workers, each with its own pool of ten**, so the database sees forty connections and the arithmetic was never done.