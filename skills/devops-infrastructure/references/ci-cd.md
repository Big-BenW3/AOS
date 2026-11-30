# CI/CD

The pipeline is the control that decides what reaches production. If it is fast, it is used and it is a gate. If it is slow, it is bypassed, and it is decoration. This reference covers the pipeline contract, the required checks, the merge gate, speed, caching, matrix builds, flaky-test policy, artifact promotion, and pipeline integrity.

**Reference source:** GitHub Actions https://docs.github.com/actions

## 1. The pipeline contract

Three obligations, in order of consequence:

1. **Every commit builds.** A commit that does not build is a broken main.
2. **Every pull request runs the required checks.** A PR that has not passed them is not mergeable.
3. **Only a green pipeline deploys.** Nothing reaches production that the pipeline did not verify.

Everything else — parallelism, caching, notifications, matrix builds — is in service of keeping those three true and fast.

```yaml
name: CI
on:
  pull_request:
  push:
    branches: [main]

jobs:
  verify:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4.2.2          # pinned by tag, verified below
      - uses: actions/setup-node@v4.1.0
        with:
          node-version-file: .nvmrc           # not "22", read from the repo
          cache: npm
      - run: npm ci
      - run: npm run lint
      - run: npm run typecheck
      - run: npm test -- --coverage
      - run: docker build --target build -t app:${{ github.sha }} .
```

## 2. The required checks and what they must prove

A required check that does not assert anything is worse than no check: it looks like a gate.

| Check | What it must prove | What it must not do |
|---|---|---|
| **Build** | The code compiles and packages for the target | Pass because the build was skipped |
| **Lint / format** | The code conforms to the agreed standard | Be `continue-on-error` |
| **Type check** | The types are honest (CODE-QUALITY §3) | Be narrowed to make a green result |
| **Unit tests** | The behaviour, including the negative paths, at the unit level | Assert implementation details |
| **Integration tests** | The real boundaries — the database, the queue, the external call | Mock the thing under test |
| **Security scan** | The declared dependency tree has no known vulnerability above the agreed threshold | Be advisory |
| **Infra plan/diff** | Exactly what the change will do to each environment (`core.md` §5) | Be a diff nobody reads |
| **Image scan** | The built image has no known vulnerability and no secret layer | Be skipped when the cache is warm |

**Never weaken a check to obtain a green pipeline** (`RULEBOOK/CORE.md` §6, non-negotiable 8; `skills/product-engineering/references/engineering-quality-review.md` principle 10). Disabling a test, widening a lint ignore, or relaxing an assertion to make the build pass is a defect with evidence attached.

## 3. The merge gate

- **Required status checks, enforced on the branch protection ruleset** — not "we usually check."
- **A linear history with an up-to-date branch** before merge, so the merge commit is the thing that was tested.
- **Review required.** A self-approval is not a review.
- **No force-push to a protected branch.** Ever.
- **The gate applies to everyone,** including the person on call and the maintainer. A gate with an exception is not a gate.

```yaml
# The gate is declared, not hoped for.
# Branch protection (repository settings), not a workflow:
#   required_status_checks: verify, security-scan, infra-plan
#   required_pull_request_reviews: 1
#   enforce_admins: true
#   restrictions on force-push and deletion: enabled
```

## 4. The speed obligation

> **A slow pipeline gets bypassed, and a bypassed pipeline protects nothing.**

Budgets that make the gate usable:

| Stage | Target | If over |
|---|---|---|
| PR feedback (build + unit + lint) | < 10 minutes | Parallelise, shard tests, cache dependencies |
| Full suite | < 20 minutes | Split unit and integration; run integration as a separate required job |
| Deploy to staging | < 15 minutes | Cache the build layers; promote the artifact instead of rebuilding |
| Rollback | < 10 minutes | Pre-stage the previous artifact |

- **Parallelise independent jobs.** Lint, typecheck, unit tests, and the image build do not depend on each other.
- **Shard the test suite** across runners and merge the results.
- **Publish a partial result early.** A failing lint result in 90 seconds is more useful than a complete result in 20 minutes.
- **Measure the pipeline's own duration** and treat a regression as a regression.

## 5. Caching and its invalidation danger

```yaml
- uses: actions/cache@v4
  with:
    path: |
      ~/.npm
      node_modules
    key: ${{ runner.os }}-node-${{ hashFiles('**/package-lock.json') }}
    restore-keys: |
      ${{ runner.os }}-node-
```

Rules:

- **Key the cache on the lockfile, not on the branch.** A cache keyed on the branch never reuses anything across PRs.
- **`restore-keys` is a fallback, not the primary key.** It restores a partial match and then runs the install to correct it — which costs time and is easy to get wrong.
- **A stale cache is a silent correctness bug** — a restored `node_modules` with an incompatible tree produces failures that only appear on a machine that rebuilt from scratch.
- **Cache the dependency store, not the install output,** where the toolchain allows it (`~/.npm` over `node_modules`), so the install step is cheap and correct.
- **Invalidate deliberately** when the toolchain version changes — include it in the key.

## 6. Flaky tests: quarantine, never delete

A flaky test is a real signal. It means the code, the test, or the environment has a nondeterminism you have not understood. Deleting the test removes the signal; relaxing the assertion removes the requirement.

The policy:

1. **Never delete a flaky test.** Never disable it silently. Never skip it as a permanent state.
2. **Quarantine with an owner and a removal date.** A `@flaky` annotation plus a registry entry (owner, reason, ticket, date) makes the gap visible.
3. **Fix the nondeterminism** — the unawaited promise, the shared fixture, the time-dependent assertion, the order dependency — or mark the test as genuinely timing-dependent and document what it tolerates.
4. **A quarantined test still runs in a non-blocking job,** so its results are visible.
5. **A quarantine that has no expiry is a permanent deletion with better manners.**

```yaml
# Quarantined tests still run; they just do not block the merge.
  quarantine:
    runs-on: ubuntu-latest
    steps:
      - run: npm test -- --grep "@flaky" || echo "flaky suite failed: see registry"
```

## 7. Artifact promotion

> **Build once, promote the artifact.** Never rebuild per environment.

- **One build, one immutable tag, many environments.** The artifact that passed the checks in staging is the artifact served in production, bit for bit.
- **Tag by content, not by time.** A git SHA (or a digest) is the identity; a `latest` or a build number is a convenience alias.
- **Sign the artifact** and verify the signature at deploy time (`core.md` §5; `RULEBOOK/SECURITY.md` §13).
- **A rebuild per environment is a defect:** the tested bytes are not the deployed bytes, and a difference in a base image, a dependency, or a build machine becomes a production-only behaviour.

```yaml
# Promotion is a reference change, not a rebuild.
  promote:
    needs: [verify, security-scan]
    steps:
      - run: ./deploy.sh --image registry.example.com/app:${{ github.sha }} --env staging
```

## 8. Matrix builds

Use a matrix when the **supported** combinations are a contract, not when it multiplies runtime for free.

```yaml
strategy:
  fail-fast: false            # see every failure, not just the first
  matrix:
    os: [ubuntu-latest, macos-latest]
    node: [20, 22]
    exclude:
      - os: macos-latest
        node: 20
```

- **Set `fail-fast: false`** so one combination failing does not hide the rest.
- **Bound the matrix.** Every cell is minutes of compute and a place a failure hides. Test the supported set; do not brute-force the cross product.
- **Mobile builds are the canonical case:** one row per platform and per SDK major, not per patch version.

## 9. The pipeline is a security boundary

> **Whatever the pipeline can read, the pipeline can exfiltrate. Whatever it can push, it can push maliciously.**

This is not hypothetical. A pull request from a fork that runs arbitrary code in a job with access to production credentials is the standard supply-chain attack, and the controls are concrete:

- **Pin actions by tag or SHA,** never `uses: some/action@main`. A tag is mutable; a SHA is not.
- **Do not check out untrusted code and then run a step with secrets in the environment.** The checkout is fine; the combination is not.
- **Prefer OIDC over long-lived credentials.** A short-lived, scoped, audience-restricted token issued per job replaces a stored cloud key entirely (`RULEBOOK/SECURITY.md` §14).
- **Least privilege on the CI identity.** The pipeline's deploy role can push to one service and read nothing else.
- **No secrets in build logs.** Mask the values, and never `echo` a credential "to check it is set" — check its presence, not its value.
- **Protected branches and required checks** so the pipeline is the only path to production.

```yaml
# OIDC instead of a stored long-lived cloud key.
permissions:
  id-token: write
  contents: read

steps:
  - uses: aws-actions/configure-aws-credentials@v4.0.2
    with:
      role-to-assume: arn:aws:iam::123456789012:role/deploy-staging
      aws-region: eu-west-1
```

## 10. Secrets in CI

- **Repository and environment secrets, scoped to the environment that needs them.** A staging secret must not be readable by a job that only builds.
- **Rotate on exposure.** A secret printed to a log is compromised — rotate first, then scrub the log (`RULEBOOK/SECURITY.md` §7).
- **No secret in a pull-request-triggered workflow that can be influenced by the PR's diff.**
- **A missing secret fails the build.** It does not silently disable a security feature (`RULEBOOK/SECURITY.md` §7, fail closed).

## 11. Failure modes

- **A required check that does not assert anything**, or that is `continue-on-error` in disguise.
- **A test deleted or permanently skipped** to make the pipeline green.
- **A cache keyed on the branch,** so nothing is ever reused.
- **A stale cache** that produces failures only on clean machines.
- **An artifact rebuilt per environment,** so the tested bytes are not the shipped bytes.
- **An action referenced by `@main`** — a moving target controlled by a third party.
- **A long-lived cloud key in repository secrets** where OIDC was available.
- **Fork-PR code checked out and executed in a job holding secrets.**
- **Secret presence verified by echoing the value** into the log.
- **A pipeline that takes 45 minutes,** so everyone merges with `--no-verify` on a side branch.
- **`fail-fast: true` on a matrix,** hiding four of five failures.
- **A merge gate that has an exception for an administrator.**
- **Deploying from a laptop** because the pipeline's deploy step was broken and nobody fixed it.