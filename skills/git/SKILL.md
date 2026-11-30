---
name: git
description: Use when working with git — the object model, branching strategy, commit and history hygiene, conflict resolution, remotes and PR workflows, tags and releases, hooks, submodules and monorepos — and when history, merges, or a leaked secret must be reasoned about rather than guessed at.
---

# Git

## 1. Skill identity and objective

Git is the system of record for change. It is not a save button. What a reviewer reads first is the diff, and what a future engineer reads when something breaks is the history of how it got that way. Both are produced by the choices you make at the terminal.

The governing principle of this skill: **history is for readers, and an unreadable history is a maintenance cost.** Every rule below is either about making the change reviewable or about making the history truthful.

The objective is not fluency in commands. It is that a commit, a branch, and a merge can each be understood by someone who was not there — and that nothing irreversible happens by reflex.

## 2. Activation conditions

Load this skill when:

- Choosing a branching strategy or a merge policy for a repository
- Writing a commit, cleaning up a commit series, or rebasing
- Resolving a merge or rebase conflict
- Deciding whether to force-push, and to what
- Teaching or reviewing PR hygiene, review scope, or merge strategy
- Tagging a release, or building an artifact from a tag
- Adding a hook, a CI enforcement point, or automation to a repository
- Working with submodules, subtrees, or deciding monorepo versus polyrepo
- **Any time a secret may have been committed** — see §11
- Diagnosing a bisect, a `reflog`, or history that no longer makes sense

Do not load it for a routine `git add`/`git commit` inside an existing, well-understood flow. Do load `references/fundamentals.md` if you are about to use `reset`, `restore`, `checkout`, or `switch` and are not certain which tree each one touches.

## 3. Engineering principles

1. **History is for readers.** A commit message says *why*; the diff says *what*. If the diff does not explain itself, fix the diff, not the message.
2. **One logical change per commit.** Atomicity is what makes `bisect`, `revert`, and `cherry-pick` work. A commit that does three things cannot be reverted without collateral damage.
3. **Merged is not the same as correct.** Treat the mainline as something others depend on.
4. **Rewrite only what is not yet shared.** Shared history belongs to everyone who has it.
5. **`--force-with-lease`, never plain `--force`.** Plain force deletes work you did not know existed. The lease refuses only when the remote has moved.
6. **A conflict is not an error.** It is git asking a question it cannot answer. Answer it, then build and test before anyone looks.
7. **A hook is a convenience, never a control.** Client hooks are locally bypassable; enforcement lives in CI.
8. **Secrets never go into source control.** If one did, rotate first and scrub second — scrubbing does not un-leak a secret (`RULEBOOK/SECURITY.md` §7).
9. **The tag is the deployment.** Release from a tag, and only from a tag.
10. **Structure follows the organisation's coupling**, not a preference — monorepo, polyrepo, and submodules are consequences of a constraint, not styles.

## 4. Domain-specific technical requirements

| Area | What must hold |
|---|---|
| Object model | You can say what a blob, a tree, a commit, and a ref are, and which tree each command moves |
| Working state | `status`, `diff --staged`, and `diff` are read before any state-changing command |
| Branching | Branch lifetime is short, the trunk is releasable, and the merge strategy is deliberate |
| Commits | One logical change, a subject line that says why, no WIP, no secrets, no debug code |
| Rewriting | Applied only to unshared history; `--force-with-lease` for any push that follows |
| Conflicts | Every resolution builds and passes tests before it is reviewed |
| Remotes | `fetch` and `pull` are distinct; PRs are small, focused, and described |
| Releases | Annotated tags, semantic versioning where it is warranted, one artifact per tag |
| Automation | Enforcement in CI; hooks as local convenience only |
| Repo layout | Submodules, subtrees, and monorepos chosen against a stated coupling, and recorded |
| Secrets | Nothing sensitive committed; rotate-then-scrub on exposure |

## 5. Decision-making guidance

| Decision | Level | Behaviour |
|---|---|---|
| Commit message wording, local branch name, `.gitignore` entry | 1 | Proceed; mention in one line |
| Rebasing or squashing your own unshared branch | 1 | Proceed |
| Merge strategy for a PR (squash / merge commit) | 2 | Recommend, communicate, record |
| Adding a client hook or changing its scope | 2 | Recommend, proceed; state what it does not enforce |
| Adding a CI check that blocks merges | 2 | Recommend, proceed — this is where enforcement belongs |
| **Rewriting shared history** (force-push to a shared branch, `filter-repo` on a shared repo) | **3** | Stop. Present options with the coordination cost. Await approval |
| **Changing the branching strategy** the whole team works by | **3** | Stop. Await approval |
| **A new submodule, or a monorepo split/merge** | **3** | Stop. It changes everyone's workflow and CI |
| **Rotating or removing a committed credential** | **3** | Stop, and rotate first — see §11 |

Most day-to-day git decisions are Level 1. Decide them and move on (`RULEBOOK/CORE.md` §4.3).

## 6. Native language/framework capabilities

Use what git provides before building around it:

- **`switch` and `restore`** (git ≥ 2.23) replaced the ambiguous `checkout` for branch and file work. Use them; they say which tree they touch.
- **`reflog`** — the local safety net. Nearly every "I lost my work" is recoverable through it.
- **`git bisect`** with `run` — the definitive tool for "this recently broke" (`RULEBOOK/PROBLEM-SOLVING.md` §4).
- **`git worktree`** — multiple working trees from one clone, instead of cloning twice or stashing.
- **`git rerere`** — records how you resolved a conflict so a repeat resolves itself.
- **`git range-diff`** (≥ 2.19) — compares two versions of a commit series, for reviewing a rebase.
- **`git notes`** — metadata attached to a commit without changing it.
- **`git maintenance`** (≥ 2.29) — scheduled repo housekeeping, instead of a cron job nobody owns.
- **`git replace`** — temporarily substitutes one object for another, for local experiments.
- **`git commit --fixup=` / `--squash=` with `rebase --autosquash`** — the standard mechanism for amending a commit you have already made.
- **Plumbing (`cat-file`, `ls-tree`, `rev-parse`, `hash-object`)** — for inspecting what git actually holds, when porcelain has an opinion about it.

## 7. Recommended implementation patterns

- **Read state before changing it.** `git status`, `git diff`, `git diff --staged`. Never a state-changing command on an unexamined tree.
- **Branch from the trunk, keep it under a day, delete it on merge.** Branch lifetime is the strongest predictor of good delivery (`references/branching-strategies.md`).
- **Commit the smallest thing that works.** Then the next thing. Never a commit that exists only to record that you were interrupted.
- **Write the message as an answer to "why does this exist".**
- **Rebase your own unshared branch freely; force-push with a lease.** `git push --force-with-lease`.
- **Resolve conflicts completely, then build and test, then review.** A resolved conflict that has not been compiled is not resolved.
- **Keep PRs small and described.** A large PR is reviewed by skimming, which means it is not reviewed.
- **Release from an annotated tag, and cut the tag at the commit that was actually verified.**
- **Enforce in CI.** Hooks for local speed; CI for anything that must hold.
- **Write the exclusion in `.gitignore` at the moment the file appears**, not after it has been committed.

## 8. Anti-patterns

- **`git push --force`** — deletes commits you did not know about.
- **A commit message that restates the diff** — "update files", "fixes", "wip".
- **A mergeable commit containing WIP**, commented-out code, debug logging, or a generated artifact.
- **Rewriting history that others have** — it breaks their clones and their trust.
- **Resolving a conflict by picking a side without reading both.**
- **A pre-commit hook that blocks commits for two seconds**, which will be bypassed by everyone within a week.
- **`git stash` as a long-term store** — stashes are unreferenced by name and are lost by `gc`.
- **Committing `.env`, a key, a token, or a certificate** — ever.
- **Tags that move.** A moved tag means a deployment references the wrong commit.
- **A submodule added for a "small shared library"** that then costs more to coordinate than to duplicate.
- **Detached HEAD work that is committed and never given a branch.**
- **`git commit -a` on a tree you have not read.**

## 9. Good and bad examples

### Bad — a commit that cannot be reviewed or reverted

```console
$ git log --oneline -3
9f2c1ab wip
4b8d0e3 fix tests
a71e9c2 update files
```

```console
$ git show --stat 9f2c1ab
 src/api/users.ts          | 41 ++++++++-----
 src/api/orders.ts         |  6 +--
 src/db/migrations/0042.sql| 18 ++++++
 src/db/schema.sql         |  4 +-
 .env.local                |  3 +++
 package.json              |  5 ++--
 README.md                 |  2 +-
```

Eight files, one commit. A revert of this reverts a migration, a dependency bump, and a documentation edit. A `bisect` lands on it and tells you nothing. And `.env.local` is now in history.

### Good — the same work, reviewable

```console
$ git log --oneline -5
b4d2f1e docs(README): document the local .env.example requirement
3c8a9d0 chore(deps): bump pg from 8.11.0 to 8.12.2
7e1a4c2 feat(api): add email uniqueness check to user creation
5a0b6d3 refactor(api): extract the shared validation guard
```

```text
feat(api): add email uniqueness check to user creation

The signup form returned a 500 on a duplicate email because the unique index
violation surfaced as an unhandled constraint error. Map it to the existing
409 ConflictError so the client shows the field error.

Rejected: a pre-check SELECT, which is a TOCTOU race against the constraint
the database already enforces.
```

Four separate concerns. Each can be reverted alone. The subject says what; the body says why, names the rejected alternative, and the diff says exactly which lines.

### Bad — a force-push that destroyed work

```console
$ git push --force
To github.com:org/app.git
 + a71e9c2...3c8a9d0 main -> main (forced update)
```

A teammate pushed a commit three minutes earlier. It is gone from the remote. Their clone has it; yours does not.

### Good — the same intent, safe

```console
$ git push --force-with-lease
To github.com:org/app.git
 ! [rejected]        main -> main (stale info)
error: failed to push some refs to 'github.com:org/app.git'
hint: Updates were rejected because the remote contains work that you do
hint: not have locally.
```

The lease refused, because the remote moved. Fetch, inspect, decide. Nothing was lost.

### Bad — a shared-history rewrite done as if it were local

```bash
git filter-repo --path .env --invert-paths
git push --force
```

Ninety commits rewritten, every clone in the team broken, and the secret is still live — scrubbing history does not un-leak a secret. See §11 and `references/history-rewriting.md`.

## 10. Performance considerations

- **Repository size is a clone-time cost.** Large binaries, long histories, and many submodules make every clone slow. Keep them out.
- **Shallow clones cost you history.** `git describe` lies on a shallow clone (`references/tags-and-releases.md`), and `bisect` cannot cross a boundary that does not exist.
- **Index and working-tree operations are local and fast; network operations are not.** Batch: one `fetch` for many branches, one `push` for many commits.
- **Hooks run on every invocation.** A hook over ~100ms will be bypassed (`references/hooks-and-automation.md`).
- **`git log -S` / `-G` (pickaxe) and `git blame -w -C`** are the cheapest way to find when a line appeared and where it came from — far cheaper than reading the whole history.
- **`git maintenance`** keeps `gc`, `commit-graph`, and packed refs cheap on large repositories.

## 11. Security considerations

- **Secrets never go into source control.** Not in code, not in comments, not in test fixtures, not in a committed `.env`. `.gitignore` covers the env file; the *example* file contains placeholders only (`RULEBOOK/SECURITY.md` §7).
- **Secrets come from the environment or a secret manager at runtime**, never from the image or the bundle, and are never logged.
- **A secret in a commit, in *any* commit, in *any* branch, is compromised.** History is not a safe place. If a credential has been pushed anywhere, treat it as public.
- **When a secret is committed: rotate first, then scrub.** Rotate the credential so it is no longer valid, *then* rewrite history to remove it. Rewriting first and rotating later leaves a window in which the old value still works and has already been cloned.
- **Scrubbing does not un-leak a secret.** `filter-repo` and `filter-branch` change what your repository contains; they cannot change what a fork, a mirror, a CI cache, a local clone, or a fetched-then-deleted remote contains. Rotation is the only thing that ends the exposure.
- **Never force-push a rewritten history over a shared branch** without explicit approval — it is a Level 3 decision, and it destroys others' work while achieving nothing about the credential.
- **A tag can carry a signature.** `git tag -s` and `git tag -v` are the mechanism; an unsigned tag is a claim, not a proof (`references/tags-and-releases.md`).
- **`protocol.file.allow` and `safe.directory`** exist because submodule and recursive clone paths are a real attack surface. Do not disable them globally to make a clone work.
- **A commit is not an identity.** A committer name and email are strings anyone can set. Authorization and provenance come from the platform's authenticated PR, from signed tags and signed commits, and from server-side checks — never from the commit metadata alone (`RULEBOOK/SECURITY.md` §4).

## 12. Testing expectations

- **A commit that does not build is not a commit; it is a note to self.** The trunk is expected to be green at every commit (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §6).
- **Before pushing:** build, type-check, lint, and run the affected tests locally. Read the output.
- **After resolving any conflict:** build and run the full suite. The resolution is a change, and changes break things (`references/conflict-resolution.md`).
- **After rewriting history:** verify every commit in the series still builds. `rebase -i` can produce a series in which each commit individually is broken.
- **CI is the enforcement**, and it is the only thing that can be relied on for content that must hold.
- **Evidence at delivery** is per `RULEBOOK/DELIVERY-STANDARDS.md` — git history is not evidence that behaviour works.

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` §7 | Secrets and configuration: rotate first, then scrub |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §6, §8 | Reviewable increments; preparing a diff so review is cheap |
| `RULEBOOK/COMMUNICATION.md` | A PR description is a communication artifact (§7 tone, §4 structured presentation) |
| `RULEBOOK/DECISION-MAKING.md` §5 | Recording the merge policy, the branching strategy, the hook scope |
| `skills/system-design/references/modular-monoliths.md` | Repository structure follows the module boundaries you drew |
| `skills/product-engineering/references/shipping-standards.md` | What "shipped" means once the tag exists |
| `workflows/code-review.md` | What the reviewer expects of a diff |
| `workflows/refactoring.md` | Why a refactor must be its own commit series |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The mental model: objects, the three trees, refs, and what commands actually move | Any confusion about git's behaviour |
| `references/fundamentals.md` | `add`, `commit`, the DAG, HEAD, `reset` vs `restore` vs `checkout` vs `switch`, `diff` variants, `stash`, `reflog`, detached HEAD | Daily use; before any state-changing command |
| `references/branching-strategies.md` | Trunk-based vs Git Flow vs GitHub Flow, branch lifetime, release branches, branch→environment mapping | Starting a repository or changing its policy |
| `references/commit-hygiene.md` | What makes a commit reviewable; the message template; what must never be in a commit | Writing or reviewing a commit |
| `references/history-rewriting.md` | `rebase -i` in full, `--force-with-lease`, `filter-repo`, and why scrubbing is not rotation | Cleaning a series or considering a rewrite |
| `references/conflict-resolution.md` | What a conflict is, marker anatomy, semantic conflicts, `rerere`, the test obligation | Any conflict, merge or rebase |
| `references/remotes-and-collaboration.md` | Remotes, tracking refs, `fetch`/`pull`/`push`, forks, PR workflow, squash vs merge | Collaborating, or setting a merge policy |
| `references/tags-and-releases.md` | Annotated vs lightweight, semver, signing, `git describe`, release artifacts | Cutting a release |
| `references/hooks-and-automation.md` | Client vs server hooks, `pre-commit`, `lint-staged`, husky/lefthook, CI as the real control | Automating anything |
| `references/submodules-and-monorepos.md` | Submodules, subtrees, monorepo vs polyrepo, scoped path builds | Structuring a repository |

## 15. Completion and quality criteria

Git work is complete when:

- [ ] Every commit contains one logical change and builds.
- [ ] No commit contains a secret, debug code, commented-out code, or a generated artifact.
- [ ] Commit messages say why; none is "wip", "fix", or "update files".
- [ ] The branch was rebased on the current trunk before review, and its lifetime was measured in hours or days.
- [ ] History was rewritten only where it was unshared.
- [ ] Any force-push used `--force-with-lease`.
- [ ] Every conflict resolution built and passed tests before review.
- [ ] The diff is small, focused, and described; the PR describes the why.
- [ ] The release references an annotated tag pointing at the commit that was verified.
- [ ] Enforcement of anything that must hold lives in CI, not a local hook.
- [ ] Any submodule, subtree, or repo-layout decision is recorded against a stated coupling, and was Level 3 approved if new.
- [ ] No secret exists in any reachable commit; if one did, the credential was rotated first.
- [ ] The merge policy and the branching strategy are written down where the next engineer will find them.