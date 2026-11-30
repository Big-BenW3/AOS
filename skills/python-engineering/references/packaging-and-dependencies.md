# Packaging and Dependencies

Packaging decisions are Level 2 decisions (CORE §4.1): the tool choice is yours to recommend, and it is a decision worth recording. What is not negotiable: an isolated environment, a lockfile committed, and a justification for every dependency.

## 1. `pyproject.toml` is the source of truth

Since PEP 517/518/621 there is exactly one configuration file. A `setup.py` or `setup.cfg` in a new project is a defect — legacy compat only.

```toml
[build-system]
requires = ["setuptools>=68"]
build-backend = "setuptools.build_meta"

[project]
name = "billing-core"
version = "2.4.1"
description = "Invoice rules shared by the API and the scheduler"
readme = "README.md"
requires-python = ">=3.11"
dependencies = [
    "pydantic>=2.5,<3",
    "httpx>=0.27,<0.29",
]

[project.optional-dependencies]
postgres = ["psycopg[binary]>=3.1,<4"]

[project.scripts]
billing-cli = "billing_core.cli:main"

[tool.setuptools.packages.find]
where = ["src"]
```

The choices in that file, and why:

- **`requires-python = ">=3.11"`** — the floor this code is tested on. Do not claim 3.9 support you have never run tests on (CORE §6.1: verified, not assumed).
- **Bounds on every dependency.** `pydantic>=2.5,<3` permits patch and minor upgrades inside the current major and refuses the next one. Unbounded `>=` or bare `==` (outside the lockfile) are both wrong.
- **Extras, not forks.** Optional capability — `postgres`, `dev`, `docs` — lives in `optional-dependencies`, selected with `pip install '.[postgres]'` or the tool equivalent.
- **Entry points** (`[project.scripts]`) turn a module into a command. The target is `module:function`, and the function takes no arguments.

## 2. Layout

```
src/
  myproj/
    __init__.py          # exports the public surface; imports nothing heavy
    api.py
    core.py
tests/
  test_api.py
pyproject.toml
README.md
```

- **`src/` layout.** It makes an un-installed package impossible: `import myproj` resolves either to the installed package or fails, never silently to the working directory. This prevents the "tests pass, deployed code imports the wrong module" class of bug.
- One package per deployable unit. Do not create `myproj.lib` or `myproj.utils` holding everything — group by responsibility (CODE-QUALITY §2: `string/`, `data/`, `platform/`, not `utils/`).
- `__init__.py` declares the public surface and re-exports: `from myproj.core import Process, run`. Keep it thin. It must never import a heavy optional dependency unconditionally.
- A module-level `__all__` is the documented surface for `from module import *` — write it when the module has a public API, and prefer explicit imports anyway.
- Flat over nested: `myproj/core.py` beats `myproj/services/core/handler.py` unless a real boundary exists.

## 3. Tooling: pip, uv, poetry, pdm

| Tool | Use when |
|---|---|
| `venv` + `pip` | Scripts, small services, or wherever the repo already standardizes. Simple, universally understood, zero extra dependency. |
| `uv` | The fast path: creates the venv, installs, and **resolves and writes a lockfile** in one tool, installing from it reproducibly. Choose it when the repo admits a tool decision and install speed or lockfile discipline matters. |
| `poetry` / `pdm` | The repo already uses it. Both own the full lifecycle (deps, lock, build, publish); adopting one mid-project rewrites everyone's workflow. |

There is no single correct answer, and CODE-QUALITY §2 (consistency) means **the existing repo's tool wins**. When starting fresh, `venv` + `pip` with a lockfile is the lowest-overhead honest default; `uv` when a lockfile is not already maintainable with pip alone. Do not add a tool to solve a problem you have not had.

**Isolation is mandatory.** Never install into the system interpreter. Never rely on "it works on my machine" because a global site-packages happens to contain the dependency. `.venv/` is gitignored; the lockfile is not.

## 4. Lockfiles

A lockfile records the **resolved, exact** dependency graph, transitively, including hashes. Commit it (SECURITY §13: "lockfiles committed"). It is the difference between "installed the requirements" and "installed this exact graph, which is what was tested and what will deploy".

- Regenerate it in CI or on a dependency change with the tool's command (`uv lock`, `poetry lock`, or `pip freeze > requirements.txt` discipline for the pip route).
- An upgrade is a change to review: `uv lock --upgrade`, diff the lockfile, run the tests. CORE §4.2's irreversibility test applies to production upgrades.
- Do not hand-edit a lockfile. Do not commit `requirements.txt` and `pyproject.toml` that disagree — one source of truth.

## 5. Version pinning strategy

| Where | Format | Reason |
|---|---|---|
| `pyproject.toml` `dependencies` | `pkg>=min,<next-major` | Permits bugfixes; refuses untested breaking changes. |
| Lockfile | `pkg==1.2.3` | The exact graph that was tested. |
| CI / Docker images | Installed *from* the lockfile | The deployed artifact is the tested graph. |
| Internals shared between your own repos | Version constraint plus a lockfile | Same rule as a third-party dependency. |

Never pin a transitive dependency in `pyproject.toml` to force a resolution; fix the direct dependency or file an issue. Never fork a dependency because a patch is slow.

## 6. Dependency justification discipline

Before adding anything, answer all five questions in CODE-QUALITY §6, in writing, in the PR or commit:

1. Can the standard library or existing project code do this correctly, in reasonable lines?
2. Is it maintained, and what is its security history?
3. What is the licence, and is it compatible with this project's?
4. What does it pull in transitively?
5. Is its API the shape you want, or will you fight it?

The Python-specific tests:

- **Weight classes.** A "small" Python package can pull a framework: check the dependency tree (`pipdeptree`, `uv tree`), not the description page.
- **Typosquatting is a real threat.** Confirm the distribution name on PyPI against the project's own README (SECURITY §13: "suspicious package names treated as hostile"). Installing `reqeusts` instead of `requests` is a security incident, not a typo.
- **A new dependency is a permanent security commitment** (SECURITY §13). One convenience import is not worth a permanent CVE to watch.
- Vendor the code only when there is no acceptable alternative and the vendored file is attributed, licensed, and isolated — and this is a Level 2 decision to record.

Typical outcomes: `pydantic` for boundary validation (a big, well-justified dependency); `httpx` for async HTTP (or `urllib` for three lines of it); `pytest` for tests (the standard); `python-dateutil` for parsing arbitrary dates (when the format is genuinely unknown); `tenacity` for retries (or 12 lines of your own — CODE-QUALITY §5's bloat rule cuts both ways).

## 7. Application packaging and distribution

- **Build**: `python -m build` produces an sdist and wheel into `dist/`. Run it before delivery, per CODE-QUALITY §8 (build clean, inspect).
- **Docker**: multi-stage — `pip install` into a venv, copy the venv into a slim runtime image. No build tools, no compilers, and no source in the final layer. The lockfile drives the install.
- **Pin the runtime image by digest** in CI/Dockerfiles (SECURITY §14: "pinned action versions" applies to base images too). Label it as version-dependent in the comment.
- **Internal shared code** goes in a private index or an internal package, not a `pip install git+https://...` line in production — unpinned VCS dependencies are an unverified artifact (CORE §6.1).

## 8. Environment and configuration

- **Secrets come from the environment or a secret manager** (SECURITY §7). No secrets in `pyproject.toml`, no defaults for security-relevant values.
- **Fail closed on configuration** (SECURITY §7): a missing required setting raises at startup, not a silent default that disables a control.
- One `.env.example` with placeholder values, gitignored `.env`, and a documented loader (`python-dotenv`) — never a committed real one.
- Distinguish *build-time* config (installed packages) from *run-time* config (env vars). Run-time variation is a deployment concern; environment variables are its standard mechanism.

## Rules

- `pyproject.toml` is the only config; `src/` layout; `__init__.py` declares a thin public surface.
- One tool per repo, chosen by consistency, and an isolated environment every time.
- A committed lockfile is the tested dependency graph; upgrades are reviewed changes.
- Every dependency passes CODE-QUALITY §6 with the answers recorded; verify the package name on PyPI before installing.
- Build the artifact before delivery; the deployed artifact is built from the lockfile.

## Failure modes

- Installing into the system interpreter so "it works here" and fails on every other machine.
- `pip install requests` from a README without confirming the package, then committing the transitive surprise.
- A `requirements.txt` pinned to concrete versions while `pyproject.toml` still says `>=` — the two never agree, and neither is authoritative.
- `setup.py` with logic (version detection, conditional imports, custom commands) that fails on a different interpreter.
- A "lightweight" library that drags a web framework into a CLI tool.
- An optional import at module level that turns an extra into a hard requirement, crashing every user who did not install it.
- Copy-pasting dependency versions between projects with no lockfile, so two environments drift apart.