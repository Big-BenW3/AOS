# Commit Hygiene

A commit is a unit of change that another person will read. Most of them read it months later, with no context, trying to answer one of three questions: what changed, why, and what happens if I revert this.

Commit hygiene is the discipline of making all three answerable. It is not a style preference â€” a bad commit is a maintenance cost paid by everyone who touches the code afterwards.

## 1. What makes a commit reviewable

Four properties, in order of importance.

| Property | Test | Without it |
|---|---|---|
| **One logical change** | Can you describe the change in one sentence without "and"? | It cannot be reviewed, reverted, or bisected |
| **A message that says why** | Does the body explain the reason, not the mechanism? | A future engineer has to reconstruct your reasoning from a diff |
| **Completeness** | Does it build and pass tests as committed? | The trunk is not green; `bisect` is useless |
| **No unrelated content** | Is every changed file part of that one change? | The diff is read by skimming, i.e. not read |

**The first property is the one that matters.** "Add email uniqueness check and bump pg and fix the README typo" is three commits. Each can be reverted separately; combined, reverting one reverts all three, and a bug introduced by the migration is indistinguishable from a bug introduced by the dependency bump.

## 2. One logical change

How to decide whether two changes are one:

| Test | One change | Two changes |
|---|---|---|
| Would a reviewer's approval of one imply approval of the other? | Yes | No |
| Would you revert them together? | Yes | No |
| Do they serve the same stated reason? | Yes | No |
| Did one become necessary because of the other? | Yes | No |
| Are they both required for the commit to build? | Yes | No |

The last row is the operative one for refactoring: a pure refactor that must precede a feature change is a **separate** commit, because it stands alone. `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§6 states it: related changes together, unrelated changes separate. `workflows/refactoring.md` exists because a refactor mixed with a behaviour change is unreviewable.

The practical mechanism is `git add -p`: stage the hunks that belong to this commit, commit, then stage the rest. Most hygiene problems are solved here, before any history rewriting is needed.

## 3. A message that says why

> **The diff says what. The message says why.**

A message that restates the diff is worthless â€” the reader can already see the diff. The message exists for the information the diff cannot carry:

- **The problem this change addresses.**
- **The alternative rejected, and why.** This is the highest-value line in most commit bodies, because it is the one nobody can reconstruct.
- **The constraint that forced the shape.** The bug being worked around, the external behaviour that is not what the docs say.
- **The consequence that is not obvious.** A migration that takes time, a new dependency, a behaviour change users will notice.

### The template

```text
<type>(<scope>): <subject>

<why: the problem this change addresses. One to three sentences.>

<what was rejected, and why.>
<the non-obvious consequence.>

<references: ticket, ADR, incident>
```

Rules for each part:

| Part | Rule |
|---|---|
| **Subject** | Imperative mood ("add", not "added" or "adds"). Under ~72 characters. No trailing period. |
| **Type** | One of the Conventional Commits set (Â§4) where the repository uses them. |
| **Scope** | The affected component, in the project's own vocabulary. Optional. |
| **Body** | Wrapped at ~72 characters. Explains *why*, in full sentences. |
| **Reference** | Ticket, ADR, or incident ID â€” the place the full discussion lives. |

## 4. Conventional Commits, and when it earns its keep

The format: `<type>(<scope>): <subject>`, with types `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`. Optional `!` after the scope (or `BREAKING CHANGE:` in the footer) marks a breaking change.

**Reference:** https://www.conventionalcommits.org/en/v1.0.0/

**It earns its keep when:**

| Condition | Why |
|---|---|
| Changelog generation is wired to it | The type *is* the input to the tool |
| Automated semantic-version bumping is used | `feat` vs `fix` drives the version (`references/tags-and-releases.md`) |
| Review routing or CI scope depends on the type | `refactor` can skip the docs check; `feat` cannot |
| A large team commits to one trunk | A consistent vocabulary scales; free-form does not |

**It does not earn its keep when:** the repository is small, releases are not derived from the log, and the only consumer of the `type` field is the author. Then the prefix is noise that adds nothing to the why. Use it anyway if the repository already does â€” consistency with the codebase is worth more than your preference (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` Â§2.9).

**Never** let the type become the message. `fix: fix` and `chore: update` are the same defect as `wip`: the reason is missing.

## 5. Atomicity, and no WIP in a mergeable commit

A mergeable commit is complete and green. The following are not mergeable:

| Content | Why it is a defect |
|---|---|
| `wip` in the subject | The commit was never finished; it is a note |
| A test that fails | The trunk is not green; `bisect` lands on it and tells you nothing |
| A commented-out block | The reader cannot tell whether it is wanted |
| Debug logging, `console.log`, a `TODO` with no ticket | Noise that survives for years |
| A TODO comment with no owner and no ticket | An open question nobody will ever close |

**A commit that is not ready is not a commit. It is a branch.** `git add -p` and an unshared branch hold partial work without polluting the trunk.

## 6. What must never be in a commit

| Never | Because |
|---|---|
| **Secrets** â€” keys, tokens, passwords, certificates, a real `.env` | History is public to anyone with the repo or a fork. Rotate first, then scrub (`RULEBOOK/SECURITY.md` Â§7) |
| **Generated artifacts** â€” build output, `node_modules/`, `dist/`, `.next/` | They bloat every clone and are never what the diff is about |
| **Editor and OS files** â€” `.DS_Store`, `.idea/`, `*.swp` | Noise |
| **Large binaries without a stated reason** | Clone-time cost, and the history grows forever |
| **Credential-bearing test fixtures** with real values | Same as secrets â€” the fixture gets copied to a mock |
| **Commented-out code** | The history already has it; `git log -S` finds it |
| **Unrelated formatting churn** | It drowns the change in whitespace and makes `blame` useless |

**The fix is prevention.** Put the pattern in `.gitignore` at the moment the file appears, not after it has been committed. A `.gitignore` entry added after the file is in history does nothing about the history.

**The `.env` rule:** the *real* env file is ignored; the *example* file (`.env.example`) is committed with placeholder values only, and it documents which variables are required.

## 7. Why a clean history makes `bisect` and `revert` work

Both tools depend on exactly one property: **each commit changes one thing.**

**`git bisect`** relies on every commit being individually good or bad. It does a binary search over the range, checking out each midpoint and asking whether the bug is present. The answer is only meaningful if a commit is one change â€” otherwise the first commit you land on contains a migration *and* a dependency bump *and* a UI change, and "the bug is present" tells you nothing about which.

```console
$ git bisect start
$ git bisect bad                    # HEAD is bad
$ git bisect good v1.2.0
$ git bisect run ./test-should-not-be-broken.sh
```

`git bisect run` takes a script and automates the whole search. It is the definitive tool for "this recently broke" (`RULEBOOK/PROBLEM-SOLVING.md` Â§4) â€” *provided* the history it searches is clean.

**`git revert`** reverts one commit's change. On an atomic commit, that is exact. On a commit that does three things, reverting it reverts all three, and the two you wanted to keep must be re-applied by hand.

```console
$ git revert --no-commit <sha>       # stage the reversal without committing
$ git revert <sha>                   # or a plain revert, with its own message
```

**`git cherry-pick` and `git rebase --onto`** depend on the same property, and both are how a fix moves from a release branch to a mainline without drift.

## 8. Good and bad commit messages

### Bad

```text
fix

update files

wip

fix tests

fixed the bug the user reported

feat(api): add endpoint

refactor: cleanup
```

Every one of these restates something already visible in the diff, or records nothing at all. Six months from now, none of them answers "why".

### Good

```text
fix(api): return 409 on duplicate signup email

The signup form returned a 500 on an existing email because the unique-index
violation surfaced as an unhandled constraint error. Map it to the existing
409 ConflictError so the client can show the field-level error.

Rejected a pre-check SELECT: it is a TOCTOU race against the constraint the
database already enforces, and it would still 500 under concurrency.

Refs: INC-2291
```

```text
perf(projects): bound the project list query at 50

The list query was unbounded and rendered every project a user owned. At 300
projects the endpoint took ~4s and the page was unusable on a phone.

LIMIT 50 plus a count query, rather than keyset pagination: the UI shows a
"Load more" action today and the count is needed regardless. Keyset is the
better long-term shape and is deferred until there is a real skip-to-page
requirement.

Refs: docs/decisions/2026-11-project-list-pagination.md
```

```text
chore(deps): bump pg from 8.11.0 to 8.12.2

Patch release. Addresses CVE-2026-XXXXX in the connection parser; no API
change. No code change required, verified by the passing integration suite.
```

Note what each one does: names the problem, names the rejected alternative, states the consequence, and links to where the full discussion lives. Three sentences. The diff is still required reading â€” the message is what the diff cannot say.

## 9. The commit-time checklist

```markdown
- [ ] One logical change â€” describable in one sentence without "and"
- [ ] It builds and the relevant tests pass at this commit (`git stash` the rest)
- [ ] No secret, no generated artifact, no commented-out code, no debug logging
- [ ] No unrelated formatting or file touched
- [ ] Subject: imperative, under ~72 characters, no trailing period
- [ ] Body: why, the rejected alternative, the non-obvious consequence
- [ ] `git show --stat` read back â€” does the file list match the intent?
```

`git show --stat` is the cheapest review available: the file list should match the sentence you just wrote in the subject. When it does not, the commit is not what you think it is.

## 10. Related documents

| Document | Relationship |
|---|---|
| `references/fundamentals.md` | `add -p`, `commit --amend`, `--fixup`/`--squash` |
| `references/history-rewriting.md` | Fixing a series after the fact, and the limits of doing so |
| `references/branching-strategies.md` | Which branch this commit lands on, and how long it lives |
| `references/tags-and-releases.md` | Where Conventional Commits drives versioning and changelogs |
| `references/remotes-and-collaboration.md` | The PR as the unit of review |
| `RULEBOOK/SECURITY.md` Â§7 | Secrets: no secrets in source control; rotate first, then scrub |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§6, Â§8 | Reviewable increments; preparing a diff so review is cheap |
| `RULEBOOK/CODE-QUALITY.md` Â§4 | What the code in the commit must look like |

## Failure modes

- **A subject that restates the diff** â€” "update files", "fix".
- **Three changes in one commit**, none revertible alone.
- **A commit that does not build**, which poisons `bisect` for everyone afterwards.
- **WIP reaching a mergeable branch.**
- **A secret committed** â€” and then only scrubbed, without rotation.
- **Commented-out code** left "in case it is needed"; `git log -S` would have found it.
- **A `.gitignore` entry added after** the file was already committed.
- **The Conventional Commit type as the entire message.**
- **A body that says what instead of why**, duplicating the diff.
- **Unrelated formatting churn** that makes `blame` useless.
- **An atomic commit whose `git show --stat` was never read.**