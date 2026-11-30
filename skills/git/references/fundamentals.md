# Git Fundamentals

The commands you use every day, and precisely what each one does. `core.md` supplies the mental model — objects, the three trees, refs, the DAG. This reference is the mechanics on top of it.

**Source:** https://git-scm.com/docs — every command documents its own flags. Read the version installed, not the version you last used.

## 1. Inspecting state — the habit that prevents every mistake

Three commands, read in this order, before anything that changes state:

```console
$ git status
On branch main
Your branch is up to date with 'origin/main'.

Changes not staged for commit:
  modified:   src/api/users.ts

Untracked files:
  src/api/users.test.ts

$ git diff                       # working tree vs index — what is NOT staged
$ git diff --staged              # index vs HEAD — what WILL be committed
$ git diff HEAD                  # working tree vs HEAD — both, together
```

The variants, and what each is for:

| Command | Compares | Use it for |
|---|---|---|
| `git diff` | working tree ↔ index | "What have I changed that is not staged?" |
| `git diff --staged` (or `--cached`) | index ↔ HEAD | "What will this commit contain?" |
| `git diff HEAD` | working tree ↔ HEAD | "Everything since the last commit" |
| `git diff <commit> <commit>` | two trees | Reviewing a change between two points |
| `git diff <branch>...<branch>` | merge base ↔ branch tip | "What did this branch add, excluding merges" |
| `git diff --stat` | as above, summary only | Sizing a change before reading it |
| `git diff --name-only --name-status` | paths and status letters | Scripts and checklists |
| `git diff -w` | ignoring whitespace | When the only change is indentation |
| `git diff --cached --check` | whitespace and conflict markers | Pre-commit hygiene |

`git diff` takes **no** revision arguments in the working-tree-versus-index form. `git diff <path>` compares the working tree to the index for that path; `git diff -- <path>` is unambiguous. Use `--`.

## 2. `add` — moving working-tree content into the index

```console
$ git add src/api/users.ts src/api/users.test.ts
$ git add -p            # stage selected hunks — the reviewable way
$ git add -i            # interactive
```

- `git add` copies working-tree content into the index. It does not save.
- `git add -p` is the tool for a clean logical change: stage the lines that belong to this commit, leave the rest. Most "one logical change per commit" problems are solved here rather than by rewriting history later.
- `git add` stages content, not a path. If you stage a file, then edit it again, the index holds the *earlier* content. `git add` again to stage the current version.
- `git add .` and `git add -A` stage everything including untracked files. Run them only on a tree you have read.

## 3. `commit` — turning the index into a commit

```console
$ git commit -m "feat(api): map unique violation to 409"
$ git commit            # opens $EDITOR with the template
$ git commit -a         # stages all tracked modifications first — read status first
$ git commit --amend     # replaces the last commit, creating new objects
$ git commit --fixup=<sha>   # a commit intended to be squashed into <sha>
$ git commit --squash=<sha>  # as above, with the message kept for editing
```

Three things worth knowing:

- **`-a` stages every tracked modification.** It does not stage untracked files. On a tree you have not read, it commits things you did not intend.
- **`--amend` does not edit a commit.** It creates a new commit object and moves the branch. The old one becomes unreachable. It is therefore a history rewrite the moment the old commit has been pushed — use `--force-with-lease`, or better, do not amend what is shared.
- **`--fixup` / `--squash` with `rebase --autosquash`** is the correct mechanism for "I need to change a commit I already made" on an unshared branch.

## 4. HEAD, the DAG, and reading history

```console
$ git log --oneline --graph --decorate --all    # the shape of everything
$ git log --oneline -5
$ git log main..feature                          # in feature, not in main
$ git log feature..main                          # in main, not in feature
$ git log main...feature                        # in either, not both
$ git log -p src/api/users.ts                   # history of one path
$ git log -S "idempotencyKey"                   # pickaxe: when was this string added/removed
$ git log -G "idempotency.*key"                 # pickaxe on a regex, in the diff
$ git log --follow src/old/name.ts              # follow across renames
$ git show <sha>                                 # one commit: metadata, diff, message
$ git rev-parse HEAD                             # the hash, for scripts
$ git merge-base main feature                    # where they diverged
```

**`git log --graph --oneline --decorate --all` is the cheapest orientation available.** Run it whenever the repository stops making sense. It shows the DAG, which branch each ref is on, and where a merge happened — in one line of output.

Two habits that pay for themselves:

- **`git log -S` / `-G` (the pickaxe)** answers "when did this line appear" without reading history. Far cheaper than scrolling.
- **`git blame -w -C -C -C <file>`** ignores whitespace and follows code moved between files. Plain `git blame` on refactored code lies about who wrote what.

## 5. `reset` vs `restore` vs `checkout` vs `switch`

The single most common source of damage, and the one place where the modern vocabulary genuinely helps. Since git 2.23, `checkout`'s two unrelated jobs were split.

| Command | Job | Trees affected | Result |
|---|---|---|---|
| **`git switch <branch>`** | Change branch | working tree, index, HEAD | Both trees rewritten to the target branch's HEAD |
| **`git switch -c <new>`** | Create and switch | — | New branch atcurrent commit |
| **`git switch --detach <ref>`** | Detach | — | HEAD points directly at a commit |
| **`git restore <path>`** | Discard working-tree changes | working tree | File restored **from the index** |
| **`git restore --source=<commit> <path>`** | Restore from elsewhere | working tree | File restored from that commit |
| **`git restore --staged <path>`** | Unstage | index | Index entry reset to HEAD; **working tree untouched** |
| **`git restore --staged --worktree <path>`** | Both | index, working tree | Unstage and discard — hard to justify |
| **`git checkout <branch>`** | Switch branch (legacy) | working tree, index, HEAD | Same as `switch` |
| **`git checkout <commit> -- <path>`** | Restore a file from a commit | working tree, index | Legacy form of `restore --source=<commit>` |
| **`git reset [--soft\|--mixed\|--hard] <commit>`** | Move the branch | varies by mode | See below |

`git reset`'s three modes, precisely:

```console
$ git reset --soft HEAD~1     # undo the commit, keep everything staged
$ git reset --mixed HEAD~1    # default: undo the commit and unstage, keep the changes
$ git reset HEAD~1            # same as --mixed
$ git reset --hard HEAD~1     # undo the commit AND discard the changes. Destructive.
```

| Mode | Working tree | Index | Branch |
|---|---|---|---|
| `--soft` | untouched | untouched | **moves** |
| `--mixed` (default) | untouched | reset to target | **moves** |
| `--hard` | **discarded** | reset to target | **moves** |

**`--hard` is the only command in this reference that destroys work with no recovery path inside git.** Everything else has a reflog entry. Run `git status` first; if there is anything staged or modified that you have not read, use `--soft` or `--mixed`.

`git reset` with no commit is `git reset --mixed HEAD` — that is, unstaging.

## 6. `stash` and its limits

```console
$ git stash push -m "wip: experiments in the serializer"
$ git stash list
$ git stash show -p stash@{0}
$ git stash pop                 # apply and drop
$ git stash apply               # apply, keep the entry
$ git stash drop stash@{1}
$ git stash branch <name> stash@{0}
```

`stash` creates commits and points refs at them: `refs/stash` is the stack, and the working tree and index are stored as two commits whose parent is the commit you were on.

**The limits, which matter more than the commands:**

- **Stashes are named by position, not by content.** `stash@{2}` is only `stash@{2}` until you pop. `-m` a message, always.
- **Stashes are not pushed.** A stash is local, forever. It will not be in the colleague's clone, and it will not be in CI.
- **`git stash pop` can conflict**, like any merge — the stash is a merge, mechanically.
- **Stashes are eventually collected.** `refs/stash` entries survive reflog expiry and are prunable. `git stash` is not a shelf.
- **`git stash branch` is the escape hatch.** It creates a branch at the stash's base commit and applies it there, which is how you recover a stash that conflicts with later work.

**Prefer a real commit on a throwaway branch.** `git switch -c wip && git add -p && git commit` costs the same, is recoverable by name, and can be pushed. Use `stash` for genuinely short interruptions.

## 7. `reflog` — the safety net

```console
$ git reflog
3c8a9d0 (HEAD -> main, origin/main) HEAD@{0}: commit: feat(api): 409 mapping
9f2c1ab HEAD@{1}: reset: moving to HEAD~1
8e2b1f0 HEAD@{2}: commit: fix
a71e9c2 HEAD@{3}: checkout: moving from a71e9c2 to main
b4d2f1e HEAD@{4}: commit (amend): wip
9f2c1ab HEAD@{5}: commit: wip
```

Every time `HEAD` moves, an entry is written. Every time a branch ref moves, an entry is written for that branch (`git reflog show <branch>`).

**This is where "I lost my work" is answered.** If you ran a bad reset, amended a commit you wanted, deleted a branch, or committed in detached HEAD, the object still exists and `reflog` names it.

```console
$ git switch -c recovered 3c8a9d0        # give the recovered commit a branch
```

Two limits, and they are absolute:

- **The reflog is local.** It records what *this clone* did. It knows nothing about work on another machine.
- **The reflog expires.** Defaults are 90 days for reachable entries and 30 days for unreachable ones, governed by `gc.reflogExpire` and `gc.reflogExpireUnreachable`. After that, `git gc` can collect the objects. Recover promptly.

## 8. Detached HEAD, worktrees, and clean

**Detached HEAD** — see `core.md` §4. The rule: look around freely, create a branch before committing.

**Multiple working trees** — the alternative to cloning twice:

```console
$ git worktree add ../app-hotfix main
$ git worktree list
$ git worktree remove ../app-hotfix
```

One clone, one object store, one index per working tree. Useful for reviewing a change while another builds, or for bisecting without disturbing your working state. **The worktree shares the object database and the refs** — committing in one is visible in all.

**Clean** — removing untracked files, destructively:

```console
$ git clean -nd          # dry run. Always this first.
$ git clean -fd          # -d directories, -f force (required for a reason)
$ git clean -ndX         # only ignored files
```

`-n` first, always. The dry run tells you what will be deleted while it is still recoverable.

## 9. The daily sequence

The shape of a normal, uneventful session:

```console
$ git status && git diff && git diff --staged    # 1. read
$ git switch main && git pull --ff-only          # 2. get current
$ git switch -c fix/409-on-duplicate-email       # 3. branch
$ git add -p                                     # 4. stage one logical change
$ git diff --staged                              # 5. read it back
$ git commit                                     # 6. commit with a why-message
$ git push -u origin fix/409-on-duplicate-email  # 7. share
```

Then, before review: rebase onto the current trunk, run the suite, and re-read the whole diff as a reviewer rather than an author (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` §8).

## 10. Related documents

| Document | Relationship |
|---|---|
| `core.md` | The model: objects, three trees, refs, the DAG |
| `references/commit-hygiene.md` | What goes into the commit at step 6 |
| `references/branching-strategies.md` | What to branch from at step 3 |
| `references/history-rewriting.md` | `rebase -i`, `--amend`, `--force-with-lease` |
| `references/conflict-resolution.md` | What to do when steps 2 and 7 disagree |
| `references/remotes-and-collaboration.md` | Steps 2 and 7 in depth |
| `RULEBOOK/DELIVERY-STANDARDS.md` §2 | "Run it" means run it — the same standard applies to git commands |

## Failure modes

- **A state-changing command on an unexamined tree.**
- **`git reset --hard` with uncommitted work you have not read.**
- **`git commit -a` after a long session** that quietly commits a debug edit.
- **`git add .` on a tree containing a generated artifact, a `.env`, or build output.**
- **`git stash` used as long-term storage.**
- **Waiting to check the reflog** after a mistake, past the expiry window.
- **Committing in detached HEAD** and switching away.
- **`git checkout <commit> -- <path>`** believed to be "just restore a file" — it also stages.
- **`git clean -fd` without `-n` first.**
- **Believing `git pull` is safe** — it merges (or rebases) whatever arrived.
- **`git log -p` on a binary file**, producing pages of noise instead of `git log --stat`.