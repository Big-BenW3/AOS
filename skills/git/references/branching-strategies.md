# Branching Strategies

A branching strategy is a set of rules about how work reaches the mainline. It is not a fashion choice. It is a consequence of three things: how often you release, how much risk a release carries, and how many people are working at once.

This reference covers trunk-based development, Git Flow, and GitHub Flow, the signal that actually predicts good delivery, and the mapping between branches and environments.

## 1. The signal that matters

> **Branch lifetime is the strongest predictor of good delivery.**

Not branch naming. Not which strategy is named in the README. How long a branch lives before it is merged.

The reason is mechanical. A long-lived branch accumulates divergence. Every day it is open, the trunk moves further away and the eventual merge grows: more conflicts, more rebases, a bigger diff, a harder review, and a higher chance the branch is abandoned or rewritten. A branch open for three hours is a small, reviewable change. A branch open for six weeks is a project that has to be reviewed by skimming, which means it is not reviewed.

The targets that follow:

| Signal | Target |
|---|---|
| Branch lifetime | Hours to a day. Two days is long. |
| Commits ahead of trunk | Small enough to read in one sitting |
| Time from first commit to merge | Under a day |
| Time from merge to production | As short as the release cadence permits |

Every strategy below is an arrangement for achieving this. The ones that do not achieve it are not strategies; they are procedures.

## 2. Trunk-based development

All work commits to a single mainline branch. Short-lived feature branches are optional; the default is commit-to-trunk in small increments.

```mermaid
gitGraph
   commit id: "A"
   commit id: "B" tag: "deploy"
   commit id: "C"
   commit id: "D"
   commit id: "E" tag: "deploy"
   commit id: "F"
   commit id: "G" tag: "deploy"
```

**It requires:**

- **Small, complete increments.** Every commit on the trunk is releasable, so an incomplete feature cannot sit on it. This is what feature flags are for — and `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3's rule applies: a flag needs a real need to vary it at runtime, and a partially-built feature is one.
- **A fast, reliable test suite.** The trunk is depended on continuously, so it must be green continuously.
- **Discipline about integration.** Merging daily is the mechanism. A team that merges monthly is not doing trunk-based development, whatever it is called.

**It buys:** the shortest possible branch lifetime, no long-lived divergence, the smallest merge cost, and a trunk that is always a deployment candidate.

**It costs:** partial work must be hidden behind flags, and the flags must be managed and removed. It requires test discipline — a red trunk stops the whole team, so the suite has to be trustworthy and fast.

**Fits:** teams releasing continuously, or several times a day; codebases with strong automated coverage; small-to-medium teams.

## 3. GitHub Flow

A single long-lived mainline, plus short-lived feature branches reviewed through pull requests.

```mermaid
gitGraph
   commit id: "A" tag: "v1.0.0"
   branch feature
   commit id: "B"
   commit id: "C"
   checkout main
   merge feature id: "M"
   commit id: "D" tag: "v1.1.0"
   branch fix
   commit id: "E"
   checkout main
   merge fix id: "M2"
   commit id: "F" tag: "v1.2.0"
```

**The rules:**

1. `main` is always deployable and is the branch you deploy from.
2. Create a descriptively named branch from `main` for each change.
3. Open a pull request when you want feedback or are ready to merge.
4. After review and green CI, merge into `main`.
5. Delete the branch and deploy `main`.

**It buys:** review is built into the process; branch lifetime is controlled by review speed; and it is the model most platforms natively support. It is the default recommendation for a team that wants reviewed, reviewable changes with minimal process.

**It costs:** review latency directly gates merge latency. A team whose PRs sit for two days has two-day branches, and GitHub Flow is then being used to produce the problem it was meant to solve. It does not by itself address release trains or long-lived hardening.

**Reference:** https://docs.github.com/en/get-started/using-github/github-flow

## 4. Git Flow

Feature, develop, release, and hotfix branches, each with a defined lifetime and a defined destination.

```mermaid
gitGraph
   commit id: "A"
   branch develop
   commit id: "B"
   branch feature/login
   commit id: "C"
   commit id: "D"
   checkout develop
   merge feature/login id: "M1"
   branch release/1.1
   commit id: "E"
   checkout main
   merge release/1.1 id: "R1" tag: "v1.1.0"
   checkout develop
   merge release/1.1 id: "R2"
   checkout main
   branch hotfix
   commit id: "H"
   checkout main
   merge hotfix id: "M3" tag: "v1.1.1"
   checkout develop
   merge hotfix id: "M4"
```

**The branches:**

| Branch | Lifetime | Destination |
|---|---|---|
| `main` | Permanent | Production; only receives merges from `release` and `hotfix` |
| `develop` | Permanent | Integration; receives merges from `feature` |
| `feature/*` | Until the feature is complete | `develop` |
| `release/*` | The hardening window | `main` (tagged) **and** `develop` |
| `hotfix/*` | Hours | `main` (tagged) **and** `develop` |

**It buys:** explicit, versioned releases; production and integration as separate concerns; a release branch gives a place to harden and fix without disturbing integration.

**It costs:** this is the expensive strategy, and the cost lands on exactly the metric that predicts good delivery. `feature/*` branches live until a feature is complete — often weeks. `develop` diverges from `main` and holds unreleased work. Every feature merge is therefore a larger merge. And `release/*` must be merged into both `main` and `develop`: two merges per release plus a recurring source of conflict.

**Fits:** products with a scheduled release train and a real hardening window — versioned software shipped to customers, mobile applications with a store review cycle, anything where the released artifact is fixed and supportable. It fits poorly with continuous deployment.

**Reference:** https://nvie.com/posts/a-successful-git-branching-model/ — the original post, including its own "use with care" caveat.

## 5. The comparison

Real trade-offs, on the dimensions that decide.

| Dimension | Trunk-based | GitHub Flow | Git Flow |
|---|---|---|---|
| **Branch lifetime** (the signal) | Hours | Hours to a day | Days to weeks (`feature/*`) |
| **Review built in?** | Optional; team convention | Yes — the PR is the mechanism | Yes, plus release review |
| **Mainline always deployable** | Yes, by construction | Yes | `main` yes; `develop` is ahead of it |
| **Supports continuous delivery** | Yes, natively | Yes | Poorly — a release train is required |
| **Supports scheduled, hardened releases** | Awkward | Awkward | Yes — this is its purpose |
| **Merge cost** | Lowest | Low | Highest — two merges per release |
| **Long-lived divergence** | None | None | `feature/*` and `develop` |
| **Concept count** | 1–2 | 2 | 4, with rules about which merges where |
| **Partial work on the mainline** | Forbidden — needs flags | Forbidden — needs flags | Allowed, held on `develop` |
| **Failure mode** | A team without test discipline pollutes the trunk | Review latency turns branches long | Ceremony that produces long branches anyway |
| **Fits when** | Shipping continuously, strong CI, small team | Want reviewable changes, minimal process, deploy on merge | Versioned artifacts, store review cycles, real hardening windows |

**How to choose.** Start from the release cadence and the risk tolerance, not from the diagram:

| If you... | Use |
|---|---|
| Deploy on merge, several times a week or more, and your suite is trustworthy | **Trunk-based** |
| Deploy on merge, want a reviewed diff per change, one team | **GitHub Flow** — the default recommendation |
| Ship versioned artifacts on a fixed schedule, with a hardening window | **Git Flow** |
| Cannot yet make the mainline releasable at every commit | **GitHub Flow** first; fix the gap before pretending to do trunk-based |
| Have more than a handful of teams on one repository | Reconsider the boundaries before the branching model — `references/submodules-and-monorepos.md` |

**Changing the strategy is a Level 3 decision.** It changes what every team member does daily, what CI checks, and what a release means. Present the options with the coordination cost, obtain approval, and record the decision (`RULEBOOK/DECISION-MAKING.md` §5).

## 6. Release branches and their cost

A release branch is a long-lived branch that exists to stabilise a version. It is the point of Git Flow and the source of its expense.

**What it genuinely provides:**

- A place to fix release-blocking defects without waiting for in-progress features to finish.
- A branch that can be tagged and built from repeatedly, reproducibly.
- A separation between "what is being built" and "what is being shipped".

**What it actually costs:**

| Cost | Mechanism |
|---|---|
| **Two merges per release** | The release branch must be merged into `main` *and* back into `develop`, and the second merge routinely conflicts |
| **Cherry-pick drift** | A fix applied on the release branch must be cherry-picked to `develop`; the two copies can diverge |
| **The branch is a second truth** | Once a release branch exists, "the code" is ambiguous — which branch is the source? |
| **Hardening becomes optional** | A release branch with no exit criteria never closes and becomes a de-facto long-lived branch |

**The rule:** create a release branch only when there is a real hardening window — a store review cycle, a customer-facing version schedule, a required regression pass that takes longer than the release cadence. If you deploy on merge, you do not need one, and a release branch you do not need is a long-lived branch you must maintain.

## 7. Branch → environment mapping

The question "which environment does this branch deploy to" is separate from the branching strategy and is more often wrong.

**The mapping that works at scale is tag → environment, not branch → environment.**

| Model | How it works | Cost |
|---|---|---|
| **Branch → environment** (deploy on push to a branch) | Every push to `develop` deploys to staging | Every branch is a potential deployment. Two open branches on the same service collide. You cannot deploy a commit that is not a branch tip. |
| **Tag → environment** (deploy a tag) | The verified commit is tagged; the tag is deployed | Requires discipline at the cut. Requires an artifact, not a rebuild. |
| **Commit SHA → environment** | Explicit deploy of a specific SHA | Most precise. Needs tooling to record which SHA is in which environment. |

**Why branch → environment fails:** a branch pointer moves. Deploying "staging" from `develop` means staging is whatever `develop` currently points at, and that changes underneath you while it is deployed. The deployment references a moving target, so you cannot reproduce it, roll back to it, or say which commit is live.

**Why tag → environment is right:** the tag is immutable. `v1.4.2` points at one commit forever, so the deployment is reproducible, the rollback target is exact, and the artifact and the source agree. This is the argument in `references/tags-and-releases.md`, applied to deployment.

**The correlation with branching:** branch → environment reinforces short-lived branches, because a branch exists only as long as its deployment. That is a genuine benefit of GitHub Flow. But it is the tag, not the branch, that a deployment should reference.

## 8. Branch naming

A convention that encodes state, not a taxonomy of the org chart.

| Pattern | For | Example |
|---|---|---|
| `<type>/<thing>` | The generic form | `fix/409-on-duplicate-email` |
| `<user>/<thing>` | Solo work where ownership is the useful signal | `ada/experiment-serializer` |
| `hotfix/<thing>` | An urgent production fix | `hotfix/null-session-crash` |
| `release/<version>` | Git Flow release branches only | `release/1.4.0` |

The types match Conventional Commits (`feat/`, `fix/`, `refactor/`, `chore/`, `docs/`, `test/`, `perf/`), so the branch name and the commit subject agree. **Keep names out of the history of the branch itself** — rename the branch (`git branch -m`) freely while it is local and unshared. Branch names are not data and nothing depends on them after merge.

The one rule that is not a preference: **a branch name must say what the branch does.** `fix`, `wip`, `test`, and `ada2` do not.

## 9. Related documents

| Document | Relationship |
|---|---|
| `references/commit-hygiene.md` | What a commit on any of these branches must contain |
| `references/remotes-and-collaboration.md` | The PR workflow GitHub Flow is built on; squash vs merge |
| `references/tags-and-releases.md` | The tag as the deployment reference (§7 here) |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the chosen strategy and the rejected alternatives |
| `RULEBOOK/COMMUNICATION.md` §3 | Branches are work in progress; report the plan, not the branch |
| `references/submodules-and-monorepos.md` | When the repository structure should change instead of the branching model |

## Failure modes

- **A strategy chosen from a diagram** rather than from the release cadence.
- **`feature/*` branches living for weeks**, with every one of the costs that implies.
- **Git Flow ceremony** on a team that deploys on merge.
- **Deploying a branch instead of a tag or a SHA**, so the deployment references a moving target.
- **A release branch with no exit criteria**, which never closes.
- **A cherry-pick that never reaches `develop`.**
- **Two branches deploying to the same environment at once.**
- **Branch naming as taxonomy** — four levels of folder encoding the org chart and no signal.
- **Review latency treated as normal**, producing branches that are long regardless of the strategy.
- **Changing the branching strategy** without presenting the coordination cost.
- **Believing a branch is owned by its author** — after merge it is history, and it belongs to whoever reads it.