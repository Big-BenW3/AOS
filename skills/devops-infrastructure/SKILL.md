---
name: devops-infrastructure
description: Use when building, changing, or reviewing the infrastructure an application runs on — Docker images, CI/CD pipelines, deployment strategies, observability, structured logging, and infrastructure security. Also use when diagnosing a failed deploy, a pipeline that is too slow to trust, a missing or untested rollback, or an infrastructure change that needs a security and authority review.
---

# DevOps and Infrastructure

## 1. Skill identity and objective

This skill covers the pipeline and the platform: how an artifact is built, how it reaches production, how it is observed once it is there, and how it is kept secure. It owns Docker, CI/CD, deployment strategy, observability, structured logging, and infrastructure security.

The governing principle:

> **Infrastructure is code. It is written, reviewed, versioned, and tested like code — and it carries the same consequences when it is wrong.**

The second principle, and the one that prevents most of the damage this skill exists to prevent:

> **No infrastructure without a stated need, and no configuration changed in production by hand.**

Every rule in the references follows from those two sentences. An unpinned base image, a pipeline that skips tests when it is slow, and a secret pasted into a console are all acts of writing code outside the codebase — where none of the review, versioning, or authority controls of `RULEBOOK/CORE.md` §4 can reach it.

## 2. Activation conditions

Load this skill when the work involves any of:

- Writing or changing a `Dockerfile`, a compose file, or a container build.
- Creating or changing a CI/CD workflow or its merge gate.
- Deploying to any environment, especially production.
- Setting up or changing monitoring, alerting, log pipelines, or dashboards.
- Managing secrets, IAM, service accounts, or network exposure.
- Responding to an incident, a failed deploy, or an outage.
- Deciding whether a piece of infrastructure is warranted at all (`references/core.md` §1).

Do not load it to run a build locally. Load it when the change crosses a boundary a user depends on; load one reference for a single-file change (`references/core.md` §9).

## 3. Engineering principles

1. **Infrastructure is code.** A change made by hand in a console is an unversioned, unreviewed, unspecified production change (`references/core.md` §6).
2. **No infrastructure without a stated need.** `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 and `skills/product-engineering/references/technology-selection.md` §3 apply verbatim to servers, queues, services, and dashboards. Name the concrete failure this prevents in *this* system, at *this* scale.
3. **Production changes are Level 3.** `RULEBOOK/CORE.md` §4.2 — irreversible operations and decisions with substantial operational consequences require the Owner's explicit approval **before** execution.
4. **Secret management is the floor, not a feature.** `RULEBOOK/SECURITY.md` §7 and §14: secrets come from a secret manager at runtime, never from an image, a repo, or a log.
5. **Every change has a rollback that has been executed.** A rollback path that has been written but never exercised is a hope (`references/deployment.md` §2).
6. **The pipeline is a security boundary.** Whatever the pipeline can read, the pipeline can exfiltrate (`references/ci-cd.md` §9).
7. **Alert on symptoms, not causes.** A page must describe something a user is experiencing and something the on-call can act on (`references/observability.md` §4).
8. **The pipeline has one shape: build → test → deploy → observe.** Every stage has an owner, an input, and a gate; a stage that can be skipped silently is not a stage (`references/core.md` §3).
9. **Small, frequent, reversible.** A deployment is a routine event, not a project.

## 4. Domain-specific technical requirements

| Area | Requirement |
|---|---|
| Build | Reproducible, pinned inputs, layered for cache correctness, no build-time secret in the image |
| Pipeline | Every commit builds; every PR runs the required checks; short-lived credentials (OIDC) over long-lived keys; actions and images pinned |
| Deploy | A stated strategy (rolling, blue/green, canary, shadow), a **tested** rollback, and post-deploy verification evidence |
| Data | Schema before code, expand/contract, forward and reverse migrations both executed |
| Observability | Logs, metrics, and traces with a correlation ID across all three; SLO-driven dashboards |
| Security | Least privilege, no publicly reachable internal services, TLS internally where the network is not trusted, patch path defined |
| Environments | Explicit promotion path with defined parity; staging is not production and its differences are named |
| Authority | Every production change assessed against `RULEBOOK/CORE.md` §4.2 before it is executed |

## 5. Decision-making guidance

The first decision is whether the infrastructure is needed at all.

| Symptom | Correct answer |
|---|---|
| "We should probably add Redis" | Not until a measured, repeated, expensive read exists whose invalidation you can reason about (`technology-selection.md` §5) |
| "Kafka would future-proof this" | Not until multiple independent consumers need the same event stream durably |
| "Microservices for scale" | Not until there is a stated reason it cannot be a module — deployability, scaling profile, or failure isolation |
| "A cache layer will help" | Not until the measurement shows the read is hot and expensive |
| "A new monitoring stack" | Not until you can name the question the current one cannot answer |
| "A second environment would be safer" | Not until the first environment's promotion path is defined and tested |

**Then** the mechanism decisions — base image, Dockerfile shape, deployment strategy, pipeline structure, log and metric tooling — are Level 2: investigate, recommend, state the trade-off, proceed, and record it (`RULEBOOK/DECISION-MAKING.md` §5). The deployment *strategy* for a production system is Level 3 when it changes the blast radius of a failure, as is any new service boundary, cloud provider, or infrastructure component the team must operate.

## 6. Native language/framework capabilities

- **Docker** — multi-stage builds, layer ordering, `--mount=type=secret`, distroless and Alpine trade-offs, digest pinning (`references/docker.md`).
- **CI/CD** — GitHub Actions, GitLab CI, or equivalent: the pipeline contract, the merge gate, caching, matrix builds, flaky-test policy, artifact promotion (`references/ci-cd.md`).
- **Deployment** — rolling, blue/green, canary, shadow; database ordering; feature flags; readiness vs liveness probes (`references/deployment.md`).
- **Infrastructure as code** — Terraform, Pulumi, CloudFormation, or an equivalent: `plan` in CI, state protection, drift detection (`references/core.md` §5).
- **Observability and logging** — the three pillars, cardinality, SLOs, error budgets, tracing; structured JSON, levels, correlation IDs, a schema, sampling (`references/observability.md`, `references/logging.md`).
- **Security** — IAM, secret rotation, network segmentation, TLS, pipeline integrity, patch path (`references/infrastructure-security.md`).

## 7. Recommended implementation patterns

- **A declarative source of truth for every environment.** The environment is described in a file; the file is the artifact.
- **Build once, promote the artifact.** An image is built a single time with an immutable tag and promoted through environments (`references/ci-cd.md` §7).
- **Plan and validate in CI.** Every infrastructure change runs its plan/diff on every pull request, where the blast radius is zero.
- **Feature flags for behaviour, deploys for code.** Ship the code, enable the behaviour separately (`references/deployment.md` §5).
- **Health checks with distinct readiness and liveness** so a starting container is not killed for being slow and a broken container is not sent traffic.
- **Structured logs with a correlation ID** propagated from the edge to the datastore (`references/logging.md` §3).
- **SLOs that drive the dashboards and the alerts**, so the alert describes a user-visible symptom (`references/observability.md` §5).
- **Staging exists to be broken.** It is the environment where the deploy, the migration, and the rollback are rehearsed so that production is not where they are discovered (`references/core.md` §4).

## 8. Anti-patterns

Each row shows the artifact that betrays it. Every one of these has shipped to production.

- **Hand-editing a production console** and calling it a fix — `aws ecs update-service ...` run against a live cluster that no `.tf` file describes, or a `kubectl set env deployment/api` that is overwritten on the next apply.
- **A base image on a floating tag**, so tomorrow's build is not today's build — `FROM node:latest`, `FROM postgres:16`.
- **A secret baked into an image, a repo, or a CI log** — `ENV DATABASE_URL=postgres://admin:hunter2@db.internal/app` (visible in `docker history`), `.env` committed, `echo $TOKEN` in a step.
- **A pipeline with a tolerant step** — `continue-on-error: true`, `jest --silent`, `pytest -p no:cacheprovider --tb=no`, a `|| true` after the test command.
- **Deploying directly to production** because staging is inconvenient, with the staging branch deleted rather than fixed.
- **A migration applied to production** before the code that tolerates it exists — `DROP COLUMN email` deployed ahead of the release that stops reading it.
- **A rollback that has never been executed** — `docs/rollback.md` written, never run; no evidence of `terraform destroy` or `kubectl rollout undo` in any log.
- **Alerting on causes**, so an on-call is paged for a saturated disk that is not affecting anyone, and the error-rate alert is missing.
- **Vanity dashboards** — CPU graphs with no user-visible metric beside them.
- **Two environments that differ in a way nobody has written down** — a feature enabled in one `terraform.tfvars` and absent from the other.
- **An internal admin port reachable from the internet** — `docker run -p 9229:9229` (Node inspector), `-p 6379:6379` (Redis), `-p 5432:5432` (Postgres) on a public host.
- **Deleting a flaky test** to make the gate green.

## 9. Good and bad examples

### Bad — unpinned, secret-bearing, no rollback

```dockerfile
FROM node:latest
COPY . .
RUN npm install
ENV DATABASE_URL=postgres://admin:hunter2@db.internal/app
CMD ["node", "server.js"]
```

Five defects: a floating tag, a secret in an image layer (`docker history` shows it), no `.dockerignore`, running as root, and no build/test separation.

### Bad — a pipeline whose gate is decorative

```yaml
# .github/workflows/deploy.yml
- name: Test
  run: npm test || true            # the gate is gone, silently
- name: Deploy
  run: aws ecs update-service --cluster prod --service api --force-new-deployment
```

No build of an immutable artifact, no rollback step, no post-deploy verification, and a production change executed by a workflow with no approval on it.

### Better — pinned, multi-stage, secret mounted, non-root, reproducible

```dockerfile
# syntax=docker/dockerfile:1.7
FROM node:22-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN --mount=type=cache,target=/root/.npm npm ci --omit=dev

FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN --mount=type=cache,target=/root/.npm npm ci
COPY . .
RUN npm run build && npm run test

FROM node:22-alpine@sha256:<digest-resolved-with-docker-inspect> AS runtime
ENV NODE_ENV=production
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
USER node
EXPOSE 3000
HEALTHCHECK CMD node healthcheck.js
CMD ["node", "dist/server.js"]
```

```bash
docker build \
  --pull \
  --secret id=npmrc,src=$HOME/.npmrc \
  -t registry.example.com/app:$GIT_SHA .
```

The full reasoning, the distroless alternative, and the `.dockerignore` that must accompany this are in `references/docker.md`.

### Better — a pipeline that promotes an artifact and proves the deploy

```yaml
on: [pull_request, push]              # push limited to branches: [main]
permissions: { contents: read }       # least privilege; widen per job, never globally
jobs:
  build:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@<40-char-sha>      # v4.2.2 — pinned by digest
      - uses: actions/setup-node@<40-char-sha>    # v4.1.0
        with: { node-version-file: .nvmrc, cache: npm }
      - run: npm ci
      - run: npm run typecheck && npm run lint -- --max-warnings=0 && npm test -- --ci
      - uses: docker/build-push-action@<40-char-sha>   # v6.9.0
        with: { context: ., push: false }   # PRs prove the build; only main promotes
  deploy:
    needs: build
    if: github.ref == 'refs/heads/main'
    environment: production        # required reviewers live here, on record
    permissions: { id-token: write }       # OIDC, never a stored cloud key
    steps:
      - uses: docker/build-push-action@<40-char-sha>
        with: { push: true, tags: registry.example.com/app:${{ github.sha }} }
      - run: ./scripts/promote-image.sh   # promote the digest built above
      - run: ./scripts/verify-deploy.sh   # exits non-zero on a bad deploy
      - if: failure()
        run: ./scripts/rollback.sh       # rehearsed, and reachable from here
```

## 10. Performance considerations

- **Build time is developer time and deploy latency.** A pipeline that takes 45 minutes gets bypassed, and a bypassed pipeline is a pipeline that is no longer a control (`references/ci-cd.md` §4).
- **Layer cache order is a build-performance decision** — dependencies before source, so a code change rebuilds only the last layer (`references/docker.md` §1).
- **Runtime performance belongs to the service skills** (`skills/backend/`, `skills/system-design/`), but the deployment strategy determines how quickly a performance regression is detected and reverted (`references/deployment.md` §1).
- **Image size is a deploy-time cost** — pull time, registry storage, and attack surface scale with it (`references/docker.md` §4).
- **Cost is an engineering property.** A fleet sized by guess is a permanent expense. Size from measurement, record the measurement, and treat a cost ceiling breach as a reportable finding, not a surprise (`RULEBOOK/COMMUNICATION.md` §6).

## 11. Security considerations

This section is governed by `RULEBOOK/SECURITY.md`, and specifically:

- **§13 Dependencies and supply chain** — inventory what ships, pin and lock versions, verify integrity, and treat every new dependency as a permanent security commitment.
- **§14 Infrastructure and deployment security** — secrets via the secret manager, least-privilege service accounts, CI/CD pipeline integrity, no exposed debug or admin surface, network segmentation, a defined patch path, and **a rollback path that has actually been tested**.
- **§16 Pre-delivery security checklist** — the floor every infrastructure change answers before delivery.

The implementation depth lives in `references/infrastructure-security.md`:

- **A small misconfiguration becomes a total compromise.** An open database port, a default credential, a sample dataset, or a `0.0.0.0/0` rule is not a minor hygiene issue — it is the whole system.
- **The pipeline is a security boundary.** Whatever it can read, it can exfiltrate; whatever it can push, it can push maliciously. Protected branches, required checks, pinned versions, and no secrets in logs are the controls.
- **A security review precedes any infrastructure change** that touches a surface, data, or a user (`RULEBOOK/SECURITY.md` §15), and its findings are recorded — including "nothing found."

Where this skill and `RULEBOOK/SECURITY.md` appear to conflict, **SECURITY holds** and the conflict is reported (`RULEBOOK/CORE.md` §7).

## 12. Testing expectations

Infrastructure is tested, and the tests are not optional:

- **Plan and validate in CI.** Every infrastructure change produces a plan/diff on every pull request. An unreviewed diff is an unreviewed production change.
- **Drift detection.** A scheduled job compares the declared state against reality and fails when they diverge. Undetected drift is how a hand-edit becomes a permanent, undocumented feature of production.
- **Staging before production — and staging exists to be broken.** The change runs in an environment that shares the promotion path, with the differences from production named. Rehearse the deploy, the migration, and the rollback there; the point of staging is that it absorbs the failure production would otherwise absorb.
- **The pipeline's own checks, and environment parity.** Every commit builds; every PR runs the required checks; a pipeline that tolerates failure is not a pipeline. A scheduled job compares the settings that must match between environments and fails when they diverge.
- **The deploy itself is a test of the rollback.** Execute rollback in staging as part of the change, not as a separate exercise.
- **Flaky tests are quarantined, never deleted.** A quarantined test with an owner and a removal date is a known gap; a deleted test is an invented result (`skills/product-engineering/references/engineering-quality-review.md` principle 10).
- **Evidence.** Per `RULEBOOK/DELIVERY-STANDARDS.md` §5, an infrastructure delivery includes the deployment result, the health checks, and the rollback exercised.

## 13. Related skills

| Skill | Relationship |
|---|---|
| `RULEBOOK/SECURITY.md` | §13, §14, §16 govern this skill entirely; `references/infrastructure-security.md` is their implementation layer |
| `RULEBOOK/CORE.md` | §4.2 the Level 3 gate for production changes; §7 precedence |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §5 the infrastructure evidence table; §2.3 the prohibitions on invented results |
| `RULEBOOK/DECISION-MAKING.md` | §5 decision records; §4 authority — a pipeline change is not automatically Level 1 |
| `skills/product-engineering/references/technology-selection.md` | The "no infrastructure without a stated need" procedure |
| `skills/backend/`, `skills/database-engineering/references/migrations.md` | The application this infrastructure runs, and the schema-before-code ordering its deploys depend on |
| `skills/system-design/references/` — `caching.md`, `queues-and-messaging.md`, `microservices.md` | Caching, queues, and service boundaries create the infrastructure obligations this skill operates |
| `skills/mobile-development/references/expo.md` | The mobile release pipeline that parallels this one for OTA |
| `workflows/production-readiness.md` | The deep exit gate before a release |

## 14. Required reference documents

| Reference | Provides | Read when |
|---|---|---|
| `references/core.md` | The entry doc: the pipeline shape, the environment hierarchy, infrastructure as code, the authority gate, and the no-hand-edits rule | Starting any infrastructure work |
| `references/docker.md` | Layering, multi-stage builds, secrets, non-root, digests, reproducibility, base-image trade-offs | Writing or reviewing a `Dockerfile` |
| `references/ci-cd.md` | The pipeline contract, the merge gate, caching, matrix builds, flaky-test policy, pipeline integrity, artifact promotion | Building or changing a pipeline |
| `references/deployment.md` | Strategies, rollback, database ordering, zero-downtime, feature flags, health checks, post-deploy verification | Any deploy |
| `references/observability.md` | The three pillars, cardinality, SLOs and error budgets, alerting on symptoms, tracing | Setting up or fixing monitoring |
| `references/logging.md` | Structured JSON, levels, correlation IDs, the log schema, what must never be logged | Any logging work |
| `references/infrastructure-security.md` | Least privilege, secret rotation, segmentation, TLS, pipeline integrity, patch path, the pre-change security review | Any infrastructure change |

## 15. Completion and quality criteria

An infrastructure change is complete when:

- [ ] Every addition has a stated need that survives `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3.
- [ ] The change exists in a declarative source of truth; nothing was changed by hand in a console.
- [ ] Every input is pinned by digest or an immutable version, and no secret exists in an image, a repo, a config file, or a log.
- [ ] The pipeline plan/diff was produced in CI and reviewed, and drift detection covers the changed surface.
- [ ] Staging ran the change, the rollback was executed there, and the differences from production are named.
- [ ] Health checks distinguish readiness from liveness.
- [ ] Post-deploy verification ran, with real evidence recorded (`RULEBOOK/DELIVERY-STANDARDS.md` §5).
- [ ] A security review per `RULEBOOK/SECURITY.md` §15 was performed, including §16's checklist, with findings recorded — including "nothing found."
- [ ] The authority level was respected: any Level 3 change was approved before execution.
- [ ] What could not be verified is stated plainly (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2).

**Reference sources:** Docker https://docs.docker.com/ · GitHub Actions https://docs.github.com/actions · Terraform https://developer.hashicorp.com/terraform/docs · Node.js https://nodejs.org/docs · PostgreSQL https://www.postgresql.org/docs/ · OpenTelemetry https://opentelemetry.io/docs/