# Submodules and Monorepos

How code is distributed across repositories is a structural decision with a permanent cost. It is not a style preference.

This reference covers submodules and what they cost, subtrees as the alternative, monorepo versus polyrepo and the real trade-offs, monorepo tooling and scoped builds, and the rule that governs all of it: **the structure follows the organisation's coupling, not a preference.**

Cross-reference `skills/system-design/references/modular-monoliths.md` — module boundaries drawn inside a codebase are the ones you would later turn into services, and the same reasoning decides repository boundaries.

## 1. The governing rule

> **The repository structure follows the organisation's coupling.**

Which parts of the system are developed by the same people, released together, and changed together — and which are not — determines whether they belong in one repository or several. Getting this backwards produces a structure where every change requires coordinating across boundaries, and the coordination is paid on every commit forever.

| Coupling | Structure |
|---|---|
| Same team, released together, changed together | **One repository** — one module, one deployment |
| Same team, released together, changed together, large | **One repository, multiple modules** — a modular monolith (`skills/system-design/references/modular-monoliths.md`) |
| Different teams, different release cadences, different failure domains | **Separate repositories** — and the boundary is a versioned contract |
| Different teams on *one* repository, path-scoped ownership | **One monorepo** with scoped builds and code ownership |
| A genuinely external dependency, versioned and released independently | **A separate repository, consumed as a dependency** — not a submodule |

The last row is the one submodules are wrongly used for. A dependency that has its own release lifecycle is consumed through a package registry, not pinned as a source checkout.

## 2. Submodules

A submodule records a commit SHA from another repository. That is the whole mechanism: a gitlink entry in a tree, whose SHA is the commit of the nested repository.

```console
$ git submodule add git@github.com:org/shared-lib.git libs/shared
$ git submodule update --init --recursive
$ git submodule status
 3c8a9d0 libs/shared (heads/main)
$ git submodule update --remote      # advance to the recorded branch's tip
```

### What they cost

| Cost | The mechanism |
|---|---|
| **Detached-HEAD confusion** | A submodule is checked out at a specific commit, not at a branch. Committing inside a submodule creates an orphan unless you branch first |
| **Nested update** | `submodule update --init` does nothing recursive by default. A nested submodule two levels deep needs `--recursive`, and forgetting it produces a partial checkout that builds on one machine and not another |
| **CI complexity** | A CI system must be told to fetch submodules, recursively, at the pinned SHAs. Default shallow fetches silently produce an empty directory |
| **Two repositories per change** | A change touching the outer repo and a submodule is two branches, two PRs, and a fixed order — the outer PR cannot merge before the inner one |
| **No atomic rollback** | The outer repository's commit references a submodule SHA that may not be on any branch or pushed anywhere if the submodule change was local |
| **`git clone` is not enough** | `git clone --recursive`, or a post-clone `submodule update --init --recursive`. Without it, the build fails with a missing directory and no explanation |
| **A `gitlink` and a real directory disagree** | The recorded SHA and what is checked out can differ. `git submodule status` shows a leading `+` when they do |

**Use a submodule when:**

- You genuinely need a pinned commit of *source* from another repository, not a built artifact.
- The nested repository is not publishable as a package — an internal vendor drop, a vendored configuration repo, a component with no release process.
- All consumers accept the pinned-SHA semantics.

**Never use a submodule when:**

- The dependency has a release process. Use the package registry.
- Two teams need to change it independently on different cadences. It becomes a merge tax.
- You need atomic cross-repository changes.

### Alternatives

| Instead of | Use |
|---|---|
| A submodule for a publishable dependency | The package registry, with a lockfile |
| A submodule for a small shared library | Duplicate it, or a package. `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6 — duplication is cheaper than the wrong abstraction |
| A submodule for coordination | A subtree |

## 3. Subtrees

A subtree merges another repository's history into a subdirectory of yours. No submodule bookkeeping, no pinned SHA, no recursive update.

```console
$ git subtree add --prefix=libs/shared git@github.com:org/shared-lib.git main --squash
$ git subtree pull --prefix=libs/shared git@github.com:org/shared-lib.git main --squash
$ git subtree push --prefix=libs/shared git@github.com:org/shared-lib.git main
```

| | Subtree | Submodule |
|---|---|---|
| **What is checked out** | Real files, committable inline | A pinned commit, changed only in the nested repo |
| **Clone** | `git clone` — nothing extra | `--recursive`, or a post-clone init |
| **CI** | No special handling | Recursive submodule fetch, or a silent empty dir |
| **Change flow** | Change inline and push back, or change upstream and pull | Two branches, two PRs, ordering constraint |
| **Atomicity** | One commit contains both sides | Two commits in two repositories |
| **History** | Interleaved into one repository, unless `--squash` | Separate |
| **Cost** | Merges are larger; upstream history becomes yours | Coordination, and a checkout that surprises people |

**The rule:** prefer a subtree when you need another repository's source in your tree and the coordination cost of a submodule is not justified. Prefer a package when the dependency is publishable. Prefer a submodule only when a pinned commit of *unpublishable source* is genuinely what you need.

`git subtree` is a contrib command, not core git — documented at `https://github.com/git/git/tree/master/contrib/subtree`. **Verify it is installed before writing it into a workflow.**

## 4. Monorepo versus polyrepo

Both are legitimate. The question is which costs less for *this* organisation.

| Dimension | Monorepo | Polyrepo |
|---|---|---|
| **Cross-cutting change** | One commit, one PR, atomic review and revert | N PRs in N repositories, an ordering constraint, a window where nothing is consistent |
| **Atomic refactor** | Possible — rename across packages in one commit | Impossible — must be staged across releases, and needs a compatibility shim per step |
| **Visibility** | Everything readable; grep finds all uses | Only what each team chose to publish |
| **Build cost** | The whole repository is present; a naive build builds all of it | Each repository builds only itself |
| **Ownership** | Requires `CODEOWNERS` and scoped tooling to be enforceable | Natural — repository boundaries are the boundary |
| **Access control** | Coarse by default; per-path needs platform support | Coarse per repository, which is usually what is wanted |
| **Dependency versioning** | One lockfile; all packages on one version by default | Each repository pins independently; drift is possible and sometimes desirable |
| **Tooling** | Needs build orchestration, affected-only detection, remote caching | Each repository is simple; CI is per-repo |
| **Release independence** | Possible with per-package versioning, but coupling is easy to create | Natural — each repository releases on its own |
| **Onboarding** | One clone, one setup | One clone per repository; context switching between them |
| **Blast radius** | A change can affect everything; CI must be scoped to be safe | Contained by construction |

### The decision

| Choose a monorepo when | Choose polyrepos when |
|---|---|
| Changes routinely cross several of the components | Teams release on genuinely independent cadences |
| An atomic cross-component refactor is a recurring need | Access control differs sharply by component |
| One team owns most of the code | Different teams, different stacks, different compliance regimes |
| You can afford build orchestration | Build simplicity matters more than atomic change |
| A single toolchain and tool version | Components have incompatible toolchain requirements |

**The honest statement of the monorepo's main cost:** without scoped builds, every commit builds every package, so CI time grows with the repository rather than with the change. That is a solvable engineering problem, but it must be solved — a monorepo without affected-only detection degrades into a build that takes an hour and gets ignored.

**The honest statement of polyrepo's main cost:** a cross-cutting change becomes a multi-repository coordination exercise, with a window where the system is inconsistent. Every team that says "we'll just coordinate" pays that tax on every cross-cutting change, forever.

## 5. Monorepo tooling and scoped path builds

A monorepo is only viable with tooling that answers "what does this change affect?".

| Need | Mechanism |
|---|---|
| **Affected-only builds and tests** | A task graph derived from declared dependencies plus a diff → affected set. Turborepo, Nx, Bazel, or a custom graph + `git diff --name-only` |
| **Remote caching** | Content-hash the task inputs; reuse a previous result across machines |
| **Declared dependencies** | Explicit per-package manifests, so the graph is real, not inferred from imports |
| **Path-scoped CI** | Derive the affected set and run only those jobs; the rest is a no-op |
| **Path ownership** | `CODEOWNERS` mapping paths → teams, so review routing is automatic |
| **Consistent tooling versions** | Pinned at the root; a package with its own version is a defect |
| **Versioning policy** | Lockstep (one version for all) or independent per package — chosen, not both |

The mechanics with git alone:

```console
$ git diff --name-only main...HEAD                    # what this branch touches
$ git diff --name-only main...HEAD -- '*src/**'       # scoped to a path
```

That is the input to every affected-only system. A monorepo tool whose graph does not match the imports is a tool that will build the wrong thing.

**The non-negotiable:** a monorepo's CI must be scoped. Full-repository CI on every commit means every commit pays for every package, and the result is a CI pipeline that nobody waits for and therefore nobody trusts.

## 6. Security and access

| Concern | Monorepo | Polyrepo | Submodules |
|---|---|---|---|
| Read access | Coarse by default; per-path support varies by platform | Per repository, naturally | Per repository, naturally |
| Secret scoping | One place, which must be strictly scoped | Naturally separated | Per repository |
| Dependency surface | One lockfile — one audit covers everything | N audits, N upgrade cycles | N lockfiles plus the outer one |
| Clone depth | Everything is present | Only what is needed | Only what is needed, if `--recursive` is right |

**Two submodule-specific security notes from `RULEBOOK/SECURITY.md` §8 and supply-chain practice:**

- **`protocol.file.allow` exists because `file://` submodule URLs are a real attack vector.** A malicious repository can reference a local path that overwrites files outside the clone. Do not loosen this globally to make a clone work; fix the URL.
- **`safe.directory` (git ≥ 2.35.2) exists for a shared-ownership case**, not as a general bypass. A repository owned by another user legitimately refuses to operate. Configure it per repository, never globally.

A new submodule, or a monorepo split or merge, is a **Level 3 decision**: it changes everyone's workflow, CI, and access, and it is expensive to reverse.

## 7. Related documents

| Document | Relationship |
|---|---|
| `skills/system-design/references/modular-monoliths.md` | Module boundaries inside one deployable — the boundaries you would later extract |
| `skills/system-design/references/microservices.md` | When a boundary genuinely must become a service, and what that costs |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the structure and the rejected alternative |
| `RULEBOOK/CORE.md` §4.2 | A new submodule or repository restructure is Level 3 |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §2.6 | Duplication is cheaper than the wrong abstraction |
| `RULEBOOK/SECURITY.md` §8, §13 | Transport and dependency surface per repository |
| `references/branching-strategies.md` | The branching model a repository's shape implies |

## Failure modes

- **A submodule for a publishable dependency**, paying coordination for a package registry feature.
- **`git clone` without `--recursive`**, producing an empty directory and a confusing build failure.
- **A nested submodule not updated recursively**, building on one machine and not another.
- **Committing inside a submodule** in detached HEAD, producing an orphan and a broken build for everyone else.
- **A submodule change that was never pushed**, so the outer repository references a SHA nobody else can fetch.
- **A monorepo without affected-only detection**, so CI time grows with the repository and gets ignored.
- **A monorepo without `CODEOWNERS`**, so every change is offered to everyone and nobody reviews it.
- **Lockstep and independent versioning in one monorepo**, with no policy for which is which.
- **A polyrepo split justified by "separation of concerns"** when the coupling is total, producing a multi-repo change for every feature.
- **A monorepo merge justified by visibility** when the access-control requirement is sharp.
- **Loosening `protocol.file.allow` globally** to make a submodule clone work.
- **A repository restructure** made without approval, because "it's just moving files".