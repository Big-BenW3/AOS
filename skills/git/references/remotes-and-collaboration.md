# Remotes and Collaboration

A remote is another copy of the repository. Everything about collaboration follows from the fact that two copies diverge the moment they are out of sync, and that git's job is to combine them safely.

This reference covers remotes and tracking refs, the fetch/pull/push distinction, forks, the pull request as a unit of review, merge strategy, and force-push etiquette.

## 1. Remotes and remote-tracking refs

```console
$ git remote -v
origin  git@github.com:org/app.git (fetch)
origin  git@github.com:org/app.git (push)
upstream        git@github.com:maintainer/app.git (fetch)
upstream        git@github.com:maintainer/app.git (push)
```

A **remote** is a nickname plus a URL. A **remote-tracking ref** (`refs/remotes/origin/main`) is your local record of where that remote's branch was, at your last fetch.

Three properties, each with a consequence:

| Property | Consequence |
|---|---|
| Remote-tracking refs are **local** | `origin/main` is your *memory* of the remote, not the remote. It is only as current as your last fetch |
| They move **only** on `fetch` and `push` | Nothing else updates them. `git merge` does not, `git status` does not |
| They cannot be checked out directly | `git switch origin/main` detaches HEAD; you cannot commit to a remote-tracking ref |

```console
$ git fetch origin                 # update all remote-tracking refs; touch nothing else
$ git fetch --all --prune          # every remote, and delete refs for deleted branches
$ git remote prune origin          # same, one remote
$ git branch -vv                   # show each branch and its upstream, with ahead/behind
```

**`--prune` matters.** Without it, deleting a branch on the remote leaves `origin/<branch>` in your repository forever, so `git branch -a` shows branches that no longer exist and `git switch` can create you a branch tracking nothing.

**The upstream relationship.** `git branch -u origin/main` (or `-u` at push time) records which remote branch a local branch tracks. This is what `git status`'s "ahead 2, behind 1" is computed from, and what `git push` and `git pull` default to. Set it.

## 2. `fetch` versus `pull` versus `push`

The distinction is the single most important operational fact in this reference.

| Command | Downloads | Writes to your working tree | Merges / rebases |
|---|---|---|---|
| **`fetch`** | Yes â€” objects and remote-tracking refs | **No** | No |
| **`pull`** | Yes | **Yes** | Yes â€” `merge` or `rebase`, depending on configuration |
| **`push`** | â€” | No | No |

**`git fetch` is always safe.** It downloads what it needs and updates `origin/*`. Your branches, index, and working tree are untouched. There is no reason not to run it.

**`git pull` is `fetch` plus a combine**, and the combine is where the damage lives:

```console
$ git pull --ff-only          # merge only if it is a fast-forward; otherwise fail
$ git pull --rebase           # replay your commits on top of the fetched ones
$ git pull --ff-only --autostash   # as above, stashing local changes automatically
```

**Prefer `fetch` then combine by hand**, especially on a branch you care about. `git log --oneline main...origin/main` and `git diff main...origin/main` tell you what arrived before it is in your working tree. `pull` gives you neither opportunity.

**`--ff-only`** refuses to create a merge commit: if your branch has diverged, it fails and you decide. It is the safe default and it makes an accidental "merge from a dirty tree" impossible.

**`--rebase`** replays your local commits, producing new SHAs. Safe on commits nobody else has; destructive on commits you already pushed (see `history-rewriting.md` Â§3).

```console
$ git push                     # push the current branch to its upstream
$ git push -u origin fix/foo   # push and set the upstream
$ git push --tags              # push tags explicitly
$ git push --force-with-lease  # see Â§6
```

**Two facts about push:** a normal push is a fast-forward only â€” a non-fast-forward push is rejected and needs `--force-with-lease` â€” and tags are never pushed by a plain `git push`.

## 3. Forks and upstreams

A fork is a separate repository, and `upstream` is the nickname for the original.

```console
$ git remote add upstream git@github.com:maintainer/app.git
$ git fetch upstream
$ git switch -c fix/409 upstream/main       # branch from the true mainline, not your stale fork
$ git push -u origin fix/409                # push to your fork
```

Three rules:

1. **Branch from `upstream`, not from `origin/main`.** `origin/main` is your fork's mainline, which is behind upstream by whatever you have not synced. Branching from a stale base carries stale code into the PR.
2. **Sync with `fetch` + `rebase`, not `pull` from upstream.** Rebasing your fork's mainline onto upstream is fine (nobody else depends on your fork's mainline) and keeps your PR's base current.
3. **One remote per direction.** Your fork is `origin`; the original is `upstream`. Reversing them is the commonest fork mistake.

## 4. The pull request

A PR is the unit of review. Its quality is a function of two things: the size of the diff, and whether the description states the why.

**What the review process requires of a diff:**

| Requirement | Why |
|---|---|
| **Small** | Review quality falls off a cliff past ~400 lines. A 3,000-line PR is not reviewed; it is skimmed |
| **Focused** | One logical change. See `commit-hygiene.md` Â§2 |
| **Self-reviewed first** | Read your own diff as a reviewer (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§8) |
| **Current** | Rebased on the trunk, so the reviewer reads the change, not the conflicts |
| **Green** | Build, lint, type-check, tests â€” locally, before pushing |
| **Described** | The description says why, what was rejected, and what is not covered |

The review's obligation in return: read the whole diff, question every choice, and check the negative path â€” not only that the authorized case works (`RULEBOOK/SECURITY.md` Â§3.2).

**The size rule, stated plainly:** a PR large enough to need a summary of its parts is a PR that should have been three. Split by logical change. A series of three 120-line PRs is reviewed properly in the time one 2,000-line PR is skimmed.

## 5. The PR description is a communication artifact

`RULEBOOK/COMMUNICATION.md` Â§2 lists what is communicated before implementation: understanding, scope, ambiguities, decisions. A PR description is that same content, at the end, durable and attached to the change. Where `HANDOFF.md` is the artifact for the Owner, the PR description is the artifact for the reviewer and for whoever reads the history.

```markdown
## What this changes and why

The signup form returned a 500 on an existing email because the unique-index
violation surfaced as an unhandled constraint error. This maps it to the existing
409 ConflictError so the client can show the field-level error.

## Rejected alternative

A pre-check SELECT before insert. It is a TOCTOU race against the constraint the
database already enforces, and it would still 500 under concurrency.

## Scope

- Adds the 409 mapping to the signup route only.
- Does not touch the login route, which has no unique constraint to hit.
- No schema change.

## Not covered / known limitations

- The client shows a generic field error; a specific "email already in use"
  message needs a copy change, tracked separately.
- Not verified against the production data volume â€” the seeded local set is 40 rows.

## Verification

- `npm test` â€” 142 passed, 0 failed (full output in the CI run, not pasted here
  because it is 600 lines).
- Manual: duplicate email submitted, 409 returned with the shared error shape.

Refs: INC-2291
```

Every section of that is information the diff cannot carry. It is also the artifact a reader finds in six months when the code looks wrong and they want to know what was being defended against.

**Never write a PR description that says what the diff already says.** "This PR adds the uniqueness check" is a restatement. Say why, and say what was rejected.

## 6. Merge strategy

Three options, and what each does to history â€” and to `bisect`.

| Strategy | Mechanism | History | `bisect` | `revert` | Review comments |
|---|---|---|---|---|---|
| **Merge commit** | A real merge commit with two parents | Non-linear; the branch's commits preserved exactly | Accurate â€” each commit is a real change | Each commit revertible individually | Attached to the commits |
| **Squash merge** | All commits become one on the trunk | Linear; the branch's commits are dropped from the trunk | Land on the squash commit; the bug is "in" that one commit | One revert undoes everything | Moved onto the squash commit |
| **Rebase merge** | Commits replayed without a merge commit | Linear; commits preserved with new SHAs | Accurate | Each commit revertible individually | Attached to the replayed commits |

**The trade-offs that actually decide it:**

| You need | Choose |
|---|---|
| Maximum bisect accuracy, per-commit revert | **Merge commit** or **rebase merge** |
| A clean linear trunk with one commit per PR | **Squash merge** |
| Clean commit messages in the trunk | **Squash merge** â€” it forces you to write one good message per change |
| Full history of the branch's WIP | **Merge commit** â€” but this is usually what you do not want |
| The ability to revert part of a change | **Merge commit** or **rebase merge** |

**The honest cost of squash merge:** it destroys information. The branch's commit boundaries â€” which are where "one logical change" was recorded â€” are gone, and a bisect lands on a commit containing multiple changes. In exchange, the trunk becomes a sequence of well-formed commits that each correspond to one reviewable change, which is exactly what most teams want the trunk to be.

**The honest cost of merge commit:** every trivial branch leaves a merge commit and possibly a "wip" commit in the permanent history. The information is preserved, including the information nobody wanted.

**The rule for this project:** pick one, write it down as a policy (`RULEBOOK/DECISION-MAKING.md` Â§5), and apply it consistently. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` Â§2.9 â€” consistency with the codebase is worth more than your personal preference. Mixed strategies produce a history that is linear in some places and forked in others, which is the worst of both.

**The squash-merge consequence to plan for:** if you squash-merge, the *commits* on your branch are disposable, so hygiene there is about the final message, not the series. If you merge-commit, hygiene in the series is permanent and `commit-hygiene.md` applies to every commit.

## 7. Force-push etiquette

Covered in full in `history-rewriting.md` Â§4. The collaboration-specific rules:

1. **`--force-with-lease`, always.** Plain `--force` overwrites commits you never saw.
2. **Never force-push a branch under review without announcing it.** It invalidates every comment location and every reviewer's mental model.
3. **Never force-push `main` or a release branch** â€” that is a Level 3 decision and it breaks everyone's clone.
4. **On your own fork, with no open PR, nobody watching** â€” force-push freely.
5. **After force-pushing, give the reviewer the range-diff** so they can see what changed rather than re-reading the whole PR:

```console
$ git range-diff origin/main@{1}...origin/main@{0} HEAD
```

## 8. Related documents

| Document | Relationship |
|---|---|
| `references/fundamentals.md` | The three trees; the local half of every remote operation |
| `references/history-rewriting.md` Â§4 | Force-push mechanics and `--force-with-lease` |
| `references/branching-strategies.md` Â§5 | GitHub Flow, which is built on the PR |
| `references/tags-and-releases.md` | Pushing a tag, and the release artifact |
| `references/commit-hygiene.md` | What a commit in a reviewed branch must contain |
| `RULEBOOK/COMMUNICATION.md` Â§2, Â§4 | The before/after communication the PR description carries |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§8 | Self-review before requesting another's |
| `workflows/code-review.md` | The review procedure this reference's output feeds |

## Failure modes

- **`git pull` as a reflex**, merging whatever arrived into a tree you never read.
- **Believing `origin/main` is the remote.** It is your memory of it. Fetch.
- **No `--prune`**, so deleted remote branches linger forever.
- **Branching a fork from a stale `origin/main`** instead of `upstream/main`.
- **A PR large enough to need a summary of its parts.**
- **A PR description that restates the diff.**
- **Requesting review before self-review.**
- **A mixed merge policy**, producing a history that is neither linear nor honest.
- **`git push --force`** where `--force-with-lease` was available.
- **Force-pushing a branch under review** without telling the reviewer.
- **Squash-merging and then wondering why `bisect` is useless.**
- **Forgetting that tags are never pushed by `git push`.**