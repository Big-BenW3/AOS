# Git — The Core Mental Model

Git is not a versioned file system. It is a content-addressed object store with a set of refs pointing into it, and a small number of commands that move content between three trees.

Almost every confusing git behaviour becomes obvious once you can name which tree a command touches. That is what this reference is for.

**Primary source:** the Pro Git book, https://git-scm.com/book/en/v2 — chapter 10, *Git Internals*, https://git-scm.com/book/en/v2/Git-Internals-Plumbing-and-Porcelain. Every command here is documented at `https://git-scm.com/docs/git-<command>`; read the version you actually run, because flags land and change across releases.

## 1. The four object types

Everything in a repository is one of four objects, named by the SHA-1 (or SHA-256, on a repo initialised with `--object-format=sha256`) hash of its contents. The name *is* the content: change a byte and the name changes.

| Object | Contains | Analogy |
|---|---|---|
| **blob** | The contents of one file, with no name and no permissions | A file's bytes |
| **tree** | A list of names → blob or tree references, with mode bits | A directory |
| **commit** | A tree reference, parent commit references, author, committer, message | A snapshot plus history |
| **tag** (annotated) | An object reference, tagger, message, optionally a signature | A named, signed pointer |

Two properties follow and explain most of git's design:

- **Content addressing means identical content is stored once.** Two files with identical contents in two places are one blob.
- **Immutability means rewriting a commit creates new objects.** Nothing is edited in place. A "rewritten history" is a new set of objects and the old ones become unreachable — which is exactly why they can be recovered, and why force-pushing discards them deliberately.

```console
$ git cat-file -t 8e2b1f0
commit

$ git cat-file -p HEAD
tree 1f0a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a
parent 3c8a9d0b4d2f1e7a6c5b4a39281706f5e4d3c2b1
author Ada Lovelace <ada@example.com> 1733011200 +0000
committer Ada Lovelace <ada@example.com> 1733011200 +0000

feat(api): add email uniqueness check to user creation
```

Note what a commit does **not** contain: a diff. A commit is a complete snapshot, pointing at the tree that represents the entire repository at that moment. Diffs are computed on demand by comparing two trees. This is why `git show` and `git log -p` have work to do, and why comparing distant commits is cheap.

## 2. The three trees

The single most important concept. Every state-changing command is a movement between these.

```mermaid
graph LR
    W[Working tree<br/>the files on disk] -->|git add| I[Index / staging area<br/>the next commit's contents] -->|git commit| H[HEAD<br/>the current commit and its tree]
    H -->|git reset --hard / git restore --source=HEAD| W
    I -->|git restore --staged| W
    I -->|git checkout / git switch| W
    H -->|git reset --soft| I
```

| Tree | What it is | How to read it |
|---|---|---|
| **Working tree** | The actual files | `git status`, `git diff` |
| **Index** (staging area, sometimes "the cache") | A tree-in-progress: what the next commit will contain | `git status`, `git diff --staged` |
| **HEAD** | The current commit — the last snapshot on this branch | `git status`, `git log -1`, `git rev-parse HEAD` |

Three rules that follow:

1. **`git add` moves working-tree content into the index.** It does not "save" anything.
2. **`git commit` turns the index into a commit object and moves the branch ref to it.** The working tree is untouched.
3. **Only the index is committed.** Anything not staged is not in the commit — the commonest cause of "I committed the wrong thing".

Also note: **the index is not a list of files, it is a full tree**. Staging a file at three different points produces three complete snapshots, not three patches.

## 3. Refs

A ref is a name that points at an object. Branches, tags, `HEAD`, remotes, and the reflog are all refs.

| Ref | Points at | Moves when |
|---|---|---|
| `refs/heads/main` | A commit | You commit or reset on that branch |
| `HEAD` | Usually a branch, not a commit | You switch branches |
| `refs/tags/v1.2.0` | A commit (lightweight) or a tag object (annotated) | You create or delete the tag |
| `refs/remotes/origin/main` | The last known state of `origin/main` | You fetch |
| `refs/notes/*` | Notes attached to commits | You add notes |
| `refs/stash` | A stash commit | You stash, drop, or clear |
| `HEAD@{n}` | A reflog entry | Every time `HEAD` moves |

Two consequences worth internalising:

- **A branch is a 41-byte file containing a hash.** Creating a branch is nearly free, which is why branching is cheap and merging is where the work is.
- **`HEAD` usually points at a branch, and the branch points at a commit.** Committing moves the branch. This indirection is what makes `detached HEAD` a distinct state (§4).

```console
$ git rev-parse --symbolic-full-name HEAD
refs/heads/main

$ cat .git/refs/heads/main
3c8a9d0b4d2f1e7a6c5b4a39281706f5e4d3c2b1
```

Packed refs: in a repository that has been `gc`'d, refs live in `.git/packed-refs` rather than as individual files. `git show-ref` and `git for-each-ref` read both; `cat .git/refs/...` reads only one.

## 4. HEAD and detached HEAD

`HEAD` is the answer to "where am I". Normally it is a **symbolic ref** — it points at a branch name, and the branch points at a commit.

**Detached HEAD** means `HEAD` points directly at a commit, with no branch in between.

```console
$ git switch --detach v1.2.0     # or: git checkout v1.2.0
HEAD is now at 3c8a9d0 feat(api): add email uniqueness check

$ git rev-parse --symbolic-full-name HEAD
HEAD                                  # ← not a ref; it is content-addressed directly

$ git commit -m "fix"
[detached HEAD 9f2c1ab] fix
 1 file changed, 1 insertion(+)

$ git switch main
Warning: you are leaving 1 commit behind, detached at HEAD 9f2c1ab:
  fix
```

**The rule:** detached HEAD is fine for looking around, testing, and bisecting. Committing in it is a way to lose work, because the commit has no branch pointing at it and switching away orphans it. Nothing is deleted immediately — `git reflog` and `git fsck --lost-found` can recover it — but nothing tells you it happened.

**Before committing in a detached state, create the branch:** `git switch -c my-work`. That turns the orphan into a branch, costs nothing, and removes the failure mode entirely.

## 5. The DAG

Commits point at their parents. That is the whole history structure: a directed acyclic graph, not a sequence.

```mermaid
gitGraph
   commit id: "A"
   commit id: "B"
   branch feature
   commit id: "C"
   commit id: "D"
   checkout main
   commit id: "E"
   merge feature id: "M"
   commit id: "F"
```

Three things this makes visible that a "list of versions" model does not:

- **A merge commit has two parents.** That is the entire definition of a merge. Nothing about it is magic; it is a commit with two parent references.
- **Branches are just labels on a node.** There is no branch *object* that owns commits. Deleting a branch deletes a label; commits become unreachable and are eventually collected.
- **`git log` is a traversal, not a record.** Its order is topological by default, which is why an interleaved history with merges can read confusingly.

The three parents of any commit are what `git log --graph --oneline --decorate --all` is showing you. Run it. It is the cheapest orientation available.

## 6. What commands actually move

A precise table, because this is where reflexes cause damage. `fundamentals.md` expands each one.

| Command | Working tree | Index | HEAD / branch | Shared? |
|---|---|---|---|---|
| `git add <path>` | — | **written** from working tree | — | — |
| `git commit` | — | — | **moves to a new commit from the index** | on push |
| `git switch <branch>` | **rewritten** to match | reset to HEAD | **moves** | — |
| `git restore <path>` | **rewritten** from index | — | — | — |
| `git restore --staged <path>` | — | **reset to HEAD** | — | — |
| `git reset --soft <commit>` | — | — | **branch moves; index and tree untouched** | no |
| `git reset --mixed <commit>` (default) | — | **reset to the commit** | **branch moves** | no |
| `git reset --hard <commit>` | **discarded** | reset to the commit | **branch moves** | no, and it destroys uncommitted work |
| `git checkout <ref>` | rewritten | reset | moves (or detaches) | — |
| `git stash push` | **cleaned** | reset to HEAD | — | no |
| `git stash pop` | **restored** | — | — | no |
| `git rebase <base>` | rewritten per commit | — | **branch moves to new commits** | on push — and it is a rewrite |
| `git merge <ref>` | written | — | **moves to a merge commit** | no |
| `git pull` | = `fetch` + `merge` or `rebase` | | | no |
| `git push` | — | — | updates the remote ref | **yes** |

Row 6 is the one to remember: **`git reset --hard` is the only command in the list that destroys work with no recovery path inside git.** Everything else can be undone with `git reflog`.

## 7. Plumbing and porcelain

Porcelain commands (`add`, `commit`, `merge`, `switch`) are the friendly layer. Plumbing (`cat-file`, `hash-object`, `ls-tree`, `rev-parse`, `update-ref`, `write-tree`, `read-tree`) is the layer they are built on, and it never guesses.

Reach for plumbing when:

- **You need to know exactly what git holds**, not what it reports: `git cat-file -p <sha>`, `git ls-tree -r HEAD`.
- **You need to compare a ref against a commit you can only name by hash:** `git rev-parse`.
- **Porcelain's output has an opinion** that you need to see past. `git status` compresses; `git diff --name-status` does not.
- **You are writing a script** whose correctness depends on machine-readable output: `--porcelain`, `--porcelain=v2`, `-z`.

Two rules:

- **Plumbing output is stable enough to parse; porcelain output is not** across versions. Prefer `--porcelain`, `-z`, and `for-each-ref` in anything automated.
- **Never invent a flag.** Read `https://git-scm.com/docs/git-<command>` at your version. Git flags land, change names, and get removed.

## 8. Related documents

| Document | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` §7 | Secrets never in source control; rotate first, then scrub |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the merge policy and the branching strategy |
| `references/fundamentals.md` | Each command in §6 in depth |
| `references/conflict-resolution.md` | What a conflict is and the test obligation |
| `references/history-rewriting.md` | Rewriting, and why scrubbing is not rotation |
| `references/remotes-and-collaboration.md` | Refs that live on other machines |

## Failure modes

- **Believing a commit stores a diff.** It stores a snapshot; the diff is computed.
- **Believing `git add` saves.** It stages.
- **Believing the index is a list of files.** It is a whole tree.
- **Believing a branch owns commits.** A branch owns one commit; the graph owns the rest.
- **Committing in detached HEAD**, then switching away and losing the orphan.
- **`git reset --hard` on an unexamined tree.**
- **Reading `.git/refs/heads/main` to check a branch** in a `gc`'d repository.
- **Parsing porcelain output** in a script, then being surprised when it changes.
- **Reaching for a flag from memory** that does not exist in the installed version.
- **Treating git as a backup system.** Unreachable objects are collected; the reflog expires; `gc` runs.