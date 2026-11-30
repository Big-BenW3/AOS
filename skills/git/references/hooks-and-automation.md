# Hooks and Automation

Git hooks are scripts that run at defined points in git's own processes. They are genuinely useful and they are genuinely not a control. Both facts matter, and confusing them produces systems that appear to enforce things and do not.

This reference covers client versus server hooks, `pre-commit` and `lint-staged`, the performance obligation, the trust boundary, and where enforcement actually lives.

## 1. Client hooks versus server hooks

| | Client hooks | Server hooks |
|---|---|---|
| **Run on** | The developer's machine, inside local git commands | The server, when a push arrives |
| **Location** | `.git/hooks/`, or `core.hooksPath` | The git host (`pre-receive`, `update`, `post-receive`) |
| **Can block a commit** | Yes | No — they block a *push* |
| **Can be bypassed** | **Trivially** — `--no-verify`, or delete the script | **No** — a push cannot skip them |
| **Are shared** | Only if deliberately shared (`core.hooksPath`, husky, lefthook) | Yes, by definition |
| **Are a control** | **No** | **Yes** |

Client hooks: `pre-commit`, `prepare-commit-msg`, `commit-msg`, `post-commit`, `pre-push`, `post-checkout`, `post-merge`. They make the local workflow smoother and faster.

Server hooks: `pre-receive` (runs once, can reject the whole push), `update` (runs per ref), `post-receive` (runs after acceptance — for notifications and triggers only).

**The rule in one sentence:** `--no-verify` exists, so a hook that matters must be duplicated as a check that cannot be skipped.

## 2. Client hooks: what they are for

Use them for what they are: **local convenience that makes the right thing the fast thing**.

| Hook | Legitimate use |
|---|---|
| `pre-commit` | Format staged files, run lint-staged, catch an obvious syntax error |
| `commit-msg` | Enforce the message template, or warn on a missing ticket reference |
| `prepare-commit-msg` | Pre-fill the template |
| `pre-push` | Run the tests before the code leaves the machine |
| `post-merge` / `post-checkout` | Refresh dependencies, rebuild local artifacts |

**A hook that blocks a commit will be bypassed.** This is not a hypothesis about developer laziness; it is arithmetic. Every invocation pays the cost, and the moment the hook is wrong — a false positive, a tool that broke on upgrade, a full test suite on a large diff — the fastest path to working code is `--no-verify`. Once bypassed, it stays bypassed for that session, and the habit generalises.

**Keep local hooks fast.** Under ~100ms for formatting, and never a full test suite in `pre-commit`. Full tests belong in `pre-push` and, more importantly, in CI.

## 3. `pre-commit` and `lint-staged`

Two different tools that are frequently confused.

| Tool | What it is |
|---|---|
| **`pre-commit`** | A framework for managing and running *checkers* (linters, formatters, validators), language-agnostic, configured in `.pre-commit-config.yaml`, installed via `pre-commit install` |
| **`lint-staged`** | A runner that operates **only on the staged files**, typically invoked from a `pre-commit` hook (husky or lefthook) in a Node project |

They compose: `lint-staged` runs the project's formatter and linter against the staged diff; `pre-commit` manages the tool versions and isolation across languages.

```yaml
# .lintstagedrc.yaml
"*.{ts,tsx}":
  - "eslint --fix"
  - "prettier --write"
"*.{json,md,yml}":
  - "prettier --write"
"*.py":
  - "ruff check --fix"
  - "ruff format"
```

```json
// package.json
{
  "lint-staged": {
    "*.{ts,tsx}": ["eslint --fix", "prettier --write"]
  }
}
```

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/pre-commit/pre-commit-hooks
    rev: v4.6.0
    hooks:
      - id: check-merge-conflict      # catches a leftover conflict marker
      - id: check-yaml
      - id: end-of-file-fixer
      - id: trailing-whitespace
  - repo: https://github.com/astral-sh/ruff-pre-commit
    rev: v0.6.9
    hooks:
      - id: ruff
        args: ["--fix"]
```

Three rules, and each one is learned the hard way:

1. **Pinned revisions, always.** `rev: v4.6.0` and `rev: v0.6.9` are pinned. An unpinned revision means the hook's behaviour changes without a commit changing. `pre-commit autoupdate` is the deliberate way to move them.
2. **Staged files only.** Running the full linter on every commit turns a 10-second hook into a 90-second hook, and that hook gets bypassed.
3. **A hook must not mutate the working tree unpredictably.** A formatter that rewrites files is fine. A hook that regenerates tracked artifacts on every commit produces noise in the diff.

`check-merge-conflict` deserves a specific endorsement: it catches a conflict marker left in a file, which is the single most common artifact of a botched conflict resolution (`conflict-resolution.md` §3) and is otherwise caught only by the build or by a syntax error.

## 4. The performance obligation

| Hook work | Budget | Why |
|---|---|---|
| Format staged files | < 200ms | It is proportional to the diff |
| Lint the staged diff | < 500ms | Same |
| Type-check the whole project | **Too slow for `pre-commit`** | Put it in `pre-push` and CI |
| Full test suite | **Too slow for `pre-commit`** | CI |
| Anything with a network call | Never in a hook | Latency and offline failures |

**Measuring is the obligation, not an opinion.** A hook nobody measured is a hook someone bypassed. `pre-commit` reports per-hook duration on failure; a hook that takes seconds is a hook with a problem.

The escape hatches exist and will be used: `--no-verify` skips `pre-commit` and `commit-msg`; `--no-verify` also skips `pre-push`. This is by design — git deliberately does not make client hooks mandatory, because the developer owns their machine.

## 5. Hooks cannot be trusted as a control

This is the trust boundary, and it is not negotiable.

```console
$ git commit --no-verify -m "bypass everything"
$ git push --no-verify
```

```console
$ chmod -x .git/hooks/pre-commit            # make it not executable
$ rm .git/hooks/pre-commit
$ git -c core.hooksPath=/dev/null commit -m "x"
$ git config core.hooksPath /dev/null       # disable all hooks, for every repository
```

Every one of those is a one-line, entirely legitimate use of git by a developer on their own machine. None of them is an attack; all of them defeat a hook-based control.

**The consequence for anything with a security or correctness consequence:**

| Requirement | Never rely on | Put it in |
|---|---|---|
| A secret must not be committed | A `pre-commit` secret scan | A server-side scan + credential rotation on exposure. A committed secret is rotated, not prevented (`RULEBOOK/SECURITY.md` §7) |
| Tests must pass before merge | A `pre-push` test run | CI, as a required check on the PR |
| A migration must be reviewed | A `commit-msg` template | Branch protection + a required reviewer |
| No force-pushes to `main` | A `pre-push` hook | Server-side branch protection |
| Signed tags only | A local `prepare-commit-msg` | The release process: `git tag -v` on the actual tag |
| Dependency audit | A `pre-commit` audit | CI, on every push and on a schedule |

`RULEBOOK/SECURITY.md` is the authority on this: a control that a user of the system can disable at will is not a control. Client hooks are convenience. The platform's required checks are the control.

**Positive form:** a hook is worth adding when it makes the developer *faster* — catching a mistake before it becomes a CI round-trip of ten minutes. It is not worth adding as a gate, because a gate that can be walked around only produces the illusion of a gate.

## 6. Server hooks and CI

Server hooks run on the host and cannot be bypassed by the pusher.

| Hook | Runs | Use |
|---|---|---|
| `pre-receive` | Once, before any ref is updated | Reject the entire push — a policy, a scan, a validation |
| `update` | Once per ref | Per-branch policy — "no direct pushes to `main`" |
| `post-receive` | After acceptance | Trigger CI, send notifications, update a mirror |

Most teams do not run their own git server, and most hosts express these policies through their own controls — branch protection, required status checks, required reviews, signed-commit requirements, push restrictions. **Those are the same mechanism and they are the enforcement layer.** Use them.

**CI is where enforcement lives.** The properties that make it a control:

| Property | Why it matters |
|---|---|
| Runs on the server | The pusher cannot skip it |
| Runs the same way every time | Same image, same versions, same result |
| Runs on the merged result, not the branch | The trunk is what is protected, not the PR |
| Is a required check | The merge is blocked until it passes |
| Records its result | The evidence exists (`RULEBOOK/DELIVERY-STANDARDS.md` §2) |

A local hook that duplicates a CI check is useful only for speed. A CI check that duplicates nothing — a secret scan, a dependency audit, a required security review — is the control itself.

## 7. Tooling: husky, lefthook, pre-commit

| Tool | What it is | Trade-offs |
|---|---|---|
| **husky** | Node-based hook manager; installs hooks that delegate to `package.json` scripts | Natural in a JS/TS repo; adds a Node dependency and an install step; `husky init` modifies `.git/hooks` |
| **lefthook** | Language-agnostic, single binary, config-driven; parallel execution | Fast, no runtime dependency, works across polyglot repos; one more binary to install |
| **`pre-commit`** | Python-based framework for *checkers*, with isolated tool environments | Best tool-version isolation — each hook runs in its own venv, so linters do not conflict; heavier setup; Python required |

**Choose by what the repository already is:**

| Repository | Use |
|---|---|
| Node/TS only, husky already configured | **husky** — consistency with what exists |
| Polyglot, or many independent tools | **`pre-commit`** — isolated environments are the point |
| Speed matters, or a single binary is preferred | **lefthook** — full stop |
| No existing hooks and no stated problem a hook solves | **None.** Add one when the local failure is real |

**Whatever the tool, three rules apply:**

1. **The hook is opt-out by design.** Never treat it as enforcement.
2. **Version it with the repository.** `.pre-commit-config.yaml`, `.husky/`, `lefthook.yml` are committed. A hook that exists only on one machine is not a workflow.
3. **One hook manager per repository.** husky and lefthook both install into `.git/hooks` and will overwrite each other's scripts.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` §7 | A committed secret is rotated first; §13 dependencies and supply chain |
| `RULEBOOK/CORE.md` §6, non-negotiable 7 | Never add complexity without a stated reason — applies to hooks |
| `references/commit-hygiene.md` | What a `commit-msg` hook can encourage, and what it cannot enforce |
| `references/tags-and-releases.md` §4 | Signing verified by `git tag -v`, not by a hook |
| `references/conflict-resolution.md` §3 | `check-merge-conflict` catching a leftover marker |
| `RULEBOOK/DELIVERY-STANDARDS.md` §2 | CI results are evidence; a local hook run is not |

## Failure modes

- **A `pre-commit` hook treated as a control**, bypassed within a week and never noticed.
- **A full test suite in `pre-commit`**, which makes every commit cost minutes and every developer run `--no-verify`.
- **An unpinned hook revision**, changing behaviour without a commit changing.
- **A hook running on all files** instead of the staged diff.
- **Two hook managers** in one repository, overwriting each other.
- **A secret scan in a hook**, offered as the reason a secret will not be committed. It will be committed, and it must be rotated when it is.
- **Enforcement placed in a client hook** instead of a required CI check.
- **A hook that mutates tracked files** on every commit, producing diff noise.
- **A hook added because it was in a tutorial**, with no local failure it prevents.
- **`core.hooksPath` set globally** to work around a broken hook, disabling all hooks for every repository on the machine.
- **A hook nobody measured**, so its cost was discovered only when someone timed their commits.