# Conflict Resolution

A conflict is not an error. It is git asking a question it cannot answer: two changes touched the same lines, and only a human knows which survives.

Everything in this reference follows from that framing. The mechanics matter less than the obligation that comes with it: **a resolved conflict is a change you made, and it must build and pass tests before anyone looks at it.**

## 1. What a conflict actually is

A merge join takes two snapshots and combines them. For most files, one side changed and the other did not, and the combination is trivial. For a file where both sides changed the **same region**, git cannot decide which change represents the intent.

```console
$ git merge feature
Auto-merging src/api/users.ts
CONFLICT (content): Merge conflict in src/api/users.ts
Automatic merge failed; fix conflicts and then commit the result.
```

Three facts that follow:

1. **A conflict is a region, not a file.** Ten files changed and one file conflicts; the other nine are already merged and staged.
2. **The conflict is between two *changes*, not two files.** The merge base â€” `git merge-base` â€” is the third party in the room. Both sides' changes are measured against it.
3. **A clean merge is not a correct merge.** Git merging cleanly means only that the edits did not overlap textually. Semantically conflicting changes merge without complaint (see Â§5).

## 2. Reading a conflict marker

```text
<<<<<<< HEAD
  const name = user.profile.name;
=======
  const name = user.profile?.name ?? user.name;
>>>>>>> feature/optional-profile-name
```

| Marker | Meaning |
|---|---|
| `<<<<<<< HEAD` | Start of the conflict. What follows is **ours** â€” the current branch (`HEAD`) |
| `=======` | Separator |
| `>>>>>>> <label>` | **Theirs** â€” the branch being merged in |
| `\|\|\|\|\|\|\| base` | (with `merge.conflictStyle=diff3`) The **merge base** version â€” what both sides started from |

**Set `merge.conflictStyle` to `diff3`.** It shows the common ancestor, which is the only way to answer the question properly. Without it you see two competing answers and must guess what the original was.

```console
$ git config --global merge.conflictStyle diff3
```

With diff3:

```text
<<<<<<< HEAD
  const name = user.profile.name;
||||||| merged common ancestors
  const name = user.name;
=======
  const name = user.profile?.name ?? user.name;
>>>>>>> feature/optional-profile-name
```

Now the question is answerable: the base said `user.name`, ours generalised to `user.profile.name`, theirs made the profile optional and fell back to `user.name`. The correct resolution is neither side verbatim.

## 3. The resolution options

| Option | Command | Use when |
|---|---|---|
| **Take the whole file from one side** | `git checkout --ours <path>` / `--theirs <path>` | One side's version is unambiguously correct for the whole file. Rare, and it is a decision â€” test it |
| **Take a hunk from one side** | `git checkout --ours` / `--theirs` after `git add`/`git reset --patch` | Part of the file is a clean conflict, part is not |
| **Edit by hand and write a new resolution** | Edit the file, remove markers, `git add` | The common case, and the correct one when both changes carry information |
| **Abort entirely** | `git merge --abort` / `git rebase --abort` | You need to stop and think, or gather information |
| **Defer** | Commit only what you are sure of; leave the conflict for a second pass | Almost never. A half-merged state is hard to reason about |

**The procedure for the common case:**

```console
$ git status                       # what conflicts, and what is already merged
$ git diff                         # both sides of every conflict, with context
$ git diff --diff-filter=U --name-only
$ git ls-files -u                  # the raw three stages: 1=base, 2=ours, 3=theirs
```

1. **Read both sides' changes**, then read the base. Understand what each side *intended*, not what it typed.
2. **Write the resolution.** Usually it is neither side verbatim. If it is one side verbatim, check whether the other side's change is now lost â€” and if so, whether that was intended.
3. **Remove every marker.** `git diff --check` finds leftover conflict markers and whitespace errors. Run it. A marker left in a source file is a syntax error.
4. **`git add` the file** â€” resolving marks the file resolved in the index.
5. **Build and test before doing anything else.** See Â§6.

```console
$ git diff --check                # catch leftover conflict markers
$ git add src/api/users.ts
$ git commit                      # or: git merge --continue / git rebase --continue
```

## 4. The markers, and what they do not tell you

A conflict marker records **lines**. It says nothing about intent, and it misses three classes of real problem.

**Whitespace and formatting.** Two sides reformatted the same file differently. The textual conflict is noise; the resolution is a decision about which formatting to adopt for the whole file. Do it as one pass, and consider reverting the formatting change instead.

**Generated files.** Conflicts in `package-lock.json`, migrations, or a lockfile are mechanical. Regenerate or take the tool's own resolution, then verify.

**Binary files.** Git cannot merge them. `git checkout --ours` or `--theirs`, decide deliberately, and rebuild or re-export to verify.

## 5. Conflicts git cannot detect

The most dangerous category, because git reports success.

| Kind | What happens | Detection |
|---|---|---|
| **Semantic conflict** | Both sides edit different lines that mean the same thing, or one side deletes the function the other now calls. Merges cleanly | The build and the tests; nothing else |
| **Rename/modify** | One side renames `utils/format.ts` â†’ `lib/format.ts`; the other edits it in place. Git merges with `merge.renames` on, but semantics can be lost | `git status` shows the rename; check that the modifications survived |
| **Delete/modify** | One side deletes the file; the other edits it. Git **keeps the modified version** and warns in `git status` | Read the status output. This is not silent, but it is easy to skim past |
| **Function moved or extracted** | One side extracts a helper; the other adds a call to the original. Merges cleanly with a duplicate | The build, or `git log -S` on the duplicate's name |
| **Config and schema drift** | Both sides add an env var or a column with the same name and different meanings | Nothing in git. Requires reading both changes |
| **Ordering** | Both sides add a case to a switch, or a route, and the resulting order is wrong | Tests, and reading |

**The rule:** `git merge` reporting success means the *text* combined. It never means the *behaviour* combined. `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§7 â€” regression check â€” is the only thing that catches these, and it is not optional.

```console
$ git merge --no-commit --no-ff    # inspect the merge before committing it
$ git diff --cached                # read the merged result, both sides at once
$ git log --oneline main...feature # what the branch is bringing
$ git merge --abort                # escape, if what you read is wrong
```

## 6. `git rerere`

`rerere` â€” *reuse recorded resolution* â€” records how you resolved a conflict so a repeat resolves itself.

```console
$ git config --global rerere.enabled true
```

**When it earns its keep:**

| Situation | Why rerere helps |
|---|---|
| Rebasing a long branch repeatedly, onto a moving trunk | The same conflict recurs at each rebase |
| Merging a long-lived branch more than once | The same region conflicts at each merge |
| A stack of branches touching the same file | Each rebase re-hits it |
| Repeatedly merging a release branch back and forth | Both directions, the same conflict |

**How it works:** on `rerere.enabled`, git records the conflict and your resolution. When the identical conflict appears again, it applies the recorded resolution automatically and marks the file resolved.

**The limits, which matter:**

- **It only replays resolutions, it does not verify them.** A wrong resolution is replayed just as faithfully. If the surrounding code changed, the recorded resolution may now be wrong.
- **It is local.** `.git/rr-cache` is per-clone. The cache can be shared via `git config rerere.sharing`, but the default is per-clone and nothing propagates.
- **It is invisible.** A file arrives already resolved, so the absence of a marker is not evidence of a correct resolution.
- **A new hand-written resolution is required whenever the context differs.** Treat every auto-resolution as a suggestion to read, not a done conflict.

**Use it when the same conflict recurs and you have already resolved it correctly once.** Then read the auto-resolution anyway.

## 7. The test obligation

> **A resolved conflict must build and pass tests before anyone looks at it.**

This is the whole discipline of this reference, and it is where most conflict defects are prevented.

- **A conflict resolution is a change you made**, not a merge of two changes. It is un-reviewed, un-tested code in the middle of a merge commit.
- **Both sides' tests must pass**, not just the current branch's. The conflict resolution is the only place where both sides' assumptions are in the same file.
- **During a rebase, each commit must still build.** A resolution that fixes the final commit can break an intermediate one. `rebase --exec` runs a command at each step and aborts if it fails.

```console
$ git rebase --exec "npm test" main     # abort on the first broken commit
```

- **`git diff --check` for leftover markers.** A conflict marker is a syntax error. A single `<<<<<<<` in a source file will be caught by the build, but not always in a comment or a string.
- **The full suite, not the affected test.** A conflict resolves a region both sides touched, and the region's callers are exactly what a merge can break (`RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§7).

The order is fixed: **resolve, build, test, then commit, then review.**

## 8. The abort escape hatch

`--abort` returns the working tree to exactly the state before the merge or rebase began. It costs nothing, and it is always available.

```console
$ git merge --abort
$ git rebase --abort
```

**Use it when:**

- The conflict involves a change you do not understand.
- The correct resolution needs information you do not have â€” a decision, a spec, a colleague.
- You are resolving by picking a side and hoping.
- The same conflict keeps resolving differently.

**Aborting is not failure.** A merge you abandon and re-approach with the information is progress. A merge you resolve by guessing produces a merge commit that looks authoritative and is wrong.

Before aborting a rebase, note: `--abort` restores the pre-rebase state, including the original branch and the original commit SHAs. Your `reflog` has both, but you do not need it â€” `--abort` is exact.

## 9. The full sequence

```console
$ git status                                   # 1. what conflicts, and what is already merged
$ git config --global merge.conflictStyle diff3   # 2. once, long before
$ git diff --diff-filter=U                     # 3. read both sides, with the base
$ # 4. edit each file: understand, resolve, remove every marker
$ git diff --check                             # 5. no markers left, no whitespace errors
$ git add <resolved files>                     # 6. mark resolved
$ git diff --cached                            # 7. re-read the merged result
$ npm run build && npm test                    # 8. build and test BEFORE committing
$ git commit                                   # 9. or: merge --continue / rebase --continue
```

Steps 1, 7, and 8 are the ones most often skipped, and each one catches a different class of defect: an unread file list, a resolution that only looked right, and a resolution that does not compile.

## 10. Related documents

| Document | Relationship |
|---|---|
| `references/fundamentals.md` Â§5 | Which tree each resolution command touches |
| `references/history-rewriting.md` Â§3 | Conflicts during a rebase, and the per-commit build obligation |
| `references/remotes-and-collaboration.md` | Conflicts during `pull` and PR merges; the merge strategy |
| `RULEBOOK/SOFTWARE-DEVELOPMENT-LIFECYCLE.md` Â§7 | The regression check that catches semantic conflicts |
| `RULEBOOK/CODE-QUALITY.md` Â§4 | The quality standard the resolution is held to |
| `RULEBOOK/COMMUNICATION.md` Â§3, Â§6 | Report a merge that changed behaviour; report a conflict you could not resolve |

## Failure modes

- **Resolving by picking a side** without reading the base and both intents.
- **A conflict marker left in the file** â€” a build error, or worse, inside a string.
- **Committing the resolution before building and testing it.**
- **Treating a clean merge as a correct merge** â€” semantic conflicts are invisible to git.
- **Skimming `git status`** past a delete/modify resolution.
- **`merge.conflictStyle` left at the default**, so the base is invisible.
- **Resolving a rebase's final commit** while breaking an intermediate one.
- **Trusting an automatic `rerere` resolution** without reading it.
- **Resolving two conflicting semantics for the same config key.**
- **Hoping instead of aborting**, when the information to resolve correctly is a question away.
- **A large conflict resolved in one pass**, instead of a readable series of resolutions.