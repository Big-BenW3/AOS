# DevOps and Infrastructure — Core

The entry reference for `skills/devops-infrastructure`. Read it first. It establishes what this skill owns, what it does not own, when to load it, the pipeline as a single chain, the environment hierarchy, infrastructure as code, and the two rules that hold everywhere: **no hand-edits in production, and no infrastructure without a stated need.**

## 1. The governing rule

> **Infrastructure is code, and a hand-edit in a console is an unversioned, unreviewed, unspecified production change.**

Everything in this skill is downstream of that sentence. A `terraform apply` typed at a terminal at 2am, a replica count bumped in a web UI, a log level changed on a live service, an outbound rule opened in a firewall: each is a change to production that exists nowhere in the repository, that no one reviewed, and that nobody can roll back by reverting a commit.

The second rule:

> **No infrastructure without a stated need. Name the concrete failure this prevents in *this* system, at *this* scale.**

This is `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3 and `skills/product-engineering/references/technology-selection.md` §3 applied to servers, queues, dashboards, and pipelines. An infrastructure component with no stated requirement is speculative generality with a monthly bill.

## 2. What this skill covers

| Reference | Owns |
|---|---|
| `docker.md` | Image layering and cache order, multi-stage builds, distroless/Alpine, secrets never in an image, `.dockerignore`, digests, reproducibility |
| `ci-cd.md` | The pipeline contract, required checks, the merge gate, speed, caching and its invalidation, matrix builds, flaky-test policy, artifact promotion, pipeline integrity |
| `deployment.md` | Rolling/blue-green/canary/shadow, rollback, database ordering, zero-downtime and draining, feature flags, health checks, post-deploy verification, the incident runbook |
| `observability.md` | Logs, metrics, traces; cardinality discipline; SLOs, SLIs, and error budgets; alerting on symptoms; tracing and sampling; the on-call question |
| `logging.md` | Structured JSON, levels, correlation IDs, the log-line schema, what must never be logged, log injection, sampling, retention, high-cardinality cost |
| `infrastructure-security.md` | Least-privilege IAM, secret rotation, network segmentation, TLS internally, patch path, pipeline integrity, drift and environment parity, the pre-change security review |

## 3. The pipeline is one chain

```text
commit ──► build ──► test ──► artifact ──► promote ──► deploy ──► observe
             │                  │                      │            │
         reproducible      the contract           the strategy   the evidence
         and pinned        every PR               and rollback   for the decision
```

Each arrow is a boundary with an owner and a failure mode:

| Stage | What it must guarantee | Read |
|---|---|---|
| **Build** | The same commit produces the same artifact. Pinned inputs, no build-time secrets, a layered cache that is correct rather than merely fast. | `docker.md` |
| **Test** | Every commit builds; every PR runs the required checks. A red pipeline stops the merge. | `ci-cd.md` |
| **Artifact** | Build once. An immutable, content-addressed artifact is promoted — never rebuilt per environment. | `ci-cd.md` §7 |
| **Deploy** | A stated strategy, a tested rollback, schema before code, readiness gating traffic. | `deployment.md` |
| **Observe** | The questions the pipeline and the service must answer: what happened, how is it behaving, where did the time go. | `observability.md`, `logging.md` |

Break the chain anywhere and the whole thing is theatre. A build with an unpinned base image is not reproducible; a test suite that is skipped when the pipeline is slow is not a gate; a deploy without a rollback is not reversible; an observable system that only records CPU is not observable.

## 4. The environment hierarchy

| Environment | Purpose | What may differ from production |
|---|---|---|
| **dev / local** | Fast feedback on a developer's machine | Almost everything: scale, data, credentials, cost |
| **preview** | One ephemeral environment per pull request, for review | Scale and cost; behaviour and configuration must match |
| **staging** | The last gate before production. Runs real deployments, real migrations, real traffic shapes | Scale and production data volume — and **nothing else that is not written down** |
| **production** | Users | Nothing. It is the reference. |

**The rule that matters: every difference between staging and production is named, written down, and justified.** "Staging is the same except the domain and the database size" is a healthy statement. "Staging is the same" when it is not is how a production deploy introduces a defect nobody has seen. Environment-parity checks automate the list (`infrastructure-security.md` §8).

Nothing that works only in dev is a feature. A configuration value that only exists in production is a production-only defect waiting for a cold start.

## 5. Infrastructure as code

Declare the environment in files; let the files be the artifact.

- **One declarative source per environment.** Terraform, Pulumi, CloudFormation, Kubernetes manifests, or an equivalent — one, not a collection of overlapping tools that each claim ownership of the same resource.
- **Version it, review it, and never apply from a laptop.** The apply runs in the pipeline, from the merge, under an identity with a recorded audit trail.
- **Plan in CI, apply in CI.** Every PR produces a plan/diff; the merge applies it (`ci-cd.md` §3).
- **Protect the state.** Remote state with locking and access control; state is a production asset and it contains values.
- **Detect drift.** A scheduled job compares declared against actual and fails when they diverge. Drift is the fingerprint of a hand-edit.
- **Make it reversible.** Deleting is as much a production change as creating. A destroy plan gets the same review as a create plan (`RULEBOOK/CORE.md` §4.2).

```hcl
# The environment is a file, not a console session.
resource "aws_db_instance" "app" {
  identifier             = "app-${var.environment}"
  engine                 = "postgres"
  engine_version         = "16.4"                 # pinned, not "latest"
  instance_class         = var.db_instance_class
  db_subnet_group_name   = aws_db_subnet_group.private.name
  publicly_accessible    = false                  # no public reachability, ever
  storage_encrypted      = true
  backup_retention_period = var.environment == "production" ? 30 : 7
  deletion_protection    = var.environment == "production"
}
```

The two booleans on the last lines are infrastructure-as-code doing a security job: a public database is the single fastest route from misconfiguration to total compromise.

## 6. No configuration is changed in production by hand

This deserves its own section because it is the rule most often broken under pressure.

| The pressure | The hand-edit | What it costs |
|---|---|---|
| "It's a one-line fix at 2am" | A console change | The next `apply` reverts it, silently and at an inconvenient time |
| "Just for this incident" | A manual scale-up | The replica count is now unknown and undeclared |
| "We'll codify it later" | An outbound rule opened in a firewall | A permanent, undocumented attack surface that no drift check will flag |
| "The pipeline is too slow" | A direct push | A change that never ran the required checks |

**The correct sequence under pressure:** make the change in code, apply through the pipeline, and if that is genuinely impossible, record the manual action in the incident timeline and codify it before the incident closes. A manual action that is never codified becomes a permanent unmanaged difference — the exact class of difference that turns into an outage.

## 7. What this skill does not own

| Not here | Where it lives |
|---|---|
| Application architecture, service boundaries, caching and queue design | `skills/system-design/` |
| The API, the schema, the queries | `skills/backend/`, `skills/database-engineering/` |
| Mobile app release and OTA | `skills/mobile-development/references/expo.md` |
| Test strategy, the pyramid, and automation | `skills/testing/` |
| Application-level security controls | `RULEBOOK/SECURITY.md` and `skills/backend/` |

The boundary is deliberate: this skill owns **the platform and the pipeline**. It does not own the application, and it does not own the security floor — that is `RULEBOOK/SECURITY.md`, which governs this skill and overrides it on every safety question (`RULEBOOK/CORE.md` §7).

## 8. When to load this skill

Load it, in full or by reference, whenever:

1. You are writing or reviewing a `Dockerfile`, a compose file, or a build pipeline.
2. You are creating or changing any environment.
3. You are deploying, or designing a deployment strategy.
4. You are setting up or changing monitoring, alerting, or a log pipeline.
5. You are managing secrets, credentials, IAM, or network exposure.
6. A deploy failed, a pipeline is too slow to trust, or a production difference has appeared.
7. You are deciding whether a piece of infrastructure is warranted.

Do not load the whole set to bump a replica count in a file with established conventions. §9 routes the question to one file.

## 9. Reference routing

| The question in front of you | Read |
|---|---|
| Is this Dockerfile correct, and why is the image 2 GB? | `docker.md` |
| Why did the cache not help? | `docker.md` §2, `ci-cd.md` §5 |
| Is this pipeline a real gate? | `ci-cd.md` §2–§4 |
| A test is flaky — can we skip it? | `ci-cd.md` §6 (never) |
| Which deployment strategy? | `deployment.md` §1 |
| How do we roll this back? | `deployment.md` §2 |
| The migration will break the running app | `deployment.md` §3 |
| Are we paged for the right things? | `observability.md` §4 |
| What is our error budget? | `observability.md` §5 |
| Are these logs queryable? | `logging.md` §1–§3 |
| Can I log this field? | `logging.md` §5, `RULEBOOK/SECURITY.md` §11 |
| Who can reach this service? | `infrastructure-security.md` §4 |
| Who is allowed to do this in production? | `infrastructure-security.md` §2 |
| Staging behaves differently from production | `core.md` §4, `infrastructure-security.md` §8 |

## 10. How this skill maps to the RULEBOOK

| Document | Relationship |
|---|---|
| `RULEBOOK/CORE.md` | §4.2 makes production changes with substantial operational consequences Level 3 — stop, present options, get approval, then act. §7 precedence: where this skill and SECURITY disagree, SECURITY holds and the conflict is reported. |
| `RULEBOOK/SECURITY.md` | §13 (dependencies and supply chain), §14 (infrastructure and deployment security), §15–§16 (the review and the pre-delivery checklist). `references/infrastructure-security.md` is their implementation layer and cites them by section. |
| `RULEBOOK/ENGINEERING-PHILOSOPHY.md` | §3 the anti-overengineering rules — "no infrastructure without a stated need" is exactly this document applied to servers. §2.11 performance awareness, §2.12 prefer decisions that can be undone. |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §5 requires real technical evidence for infrastructure work: the deployment result, the health checks, and the rollback exercised. §2 prohibits claiming a verification that was not run. |
| `RULEBOOK/COMMUNICATION.md` | §6: report a failed deploy, a discovered exposure, or a drift finding early and plainly, not at delivery. |

## 11. The five rules that hold across every file here

1. **One declarative source of truth per environment, applied only from the pipeline.**
2. **No secret in an image, a repository, a config file, or a log — ever** (`RULEBOOK/SECURITY.md` §7).
3. **Every production change is Level 3 until proven otherwise**, and every change has a rollback that has been executed.
4. **Schema before code, always expand/contract** (`skills/database-engineering/references/migrations.md`).
5. **Alert on a user-visible symptom** or do not alert at all (`observability.md` §4).

## 12. Reference sources

| Topic | Link |
|---|---|
| Node.js | https://nodejs.org/docs/latest/api/ |
| Docker | https://docs.docker.com/ |
| GitHub Actions | https://docs.github.com/actions |
| Terraform | https://developer.hashicorp.com/terraform/docs |
| PostgreSQL | https://www.postgresql.org/docs/ |

**Version discipline.** Container runtimes, orchestration platforms, and CI products change default behaviour between minor versions — build cache semantics, `HEALTHCHECK` inheritance, action deprecations, and engine defaults. Every name in this reference set is stable in a current release, but **verify against the installed version before relying on a default** (`RULEBOOK/CORE.md` §6, non-negotiable 2).

## 13. Review checklist

- [ ] Every addition has a stated need that survives `RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3.
- [ ] The change exists in the declarative source of truth; nothing was changed by hand.
- [ ] Inputs are pinned by digest or immutable version.
- [ ] No secret in an image, a repo, a config, or a log.
- [ ] The plan/diff was produced in CI and reviewed.
- [ ] Staging ran the change; its differences from production are named.
- [ ] The rollback was executed, not merely written.
- [ ] Logs are structured with a correlation ID; metrics have bounded cardinality.
- [ ] The security review (`RULEBOOK/SECURITY.md` §15–§16) was performed and its findings recorded.
- [ ] The authority level was respected.
- [ ] Evidence is real: deployment result, health checks, rollback exercised (`RULEBOOK/DELIVERY-STANDARDS.md` §5).

## 14. Failure modes

- **A console change at 2am** that is never codified and is silently reverted by the next apply.
- **Infrastructure added to a diagram** before a data flow was written down.
- **Staging treated as "the same as production"** when it differs in a way nobody has listed.
- **An artifact rebuilt per environment** instead of promoted, so the tested bytes are not the shipped bytes.
- **A secret in a build argument**, an image layer, or a CI log — the commonest infrastructure security defect there is.
- **A rollback documented but never executed**, discovered to be broken during an incident.
- **A monitoring stack chosen** before the question it must answer was stated.
- **The pipeline skipped** because it was slow, which makes the slow pipeline the permanent state.
- **A `0.0.0.0/0` rule or a public database port** introduced "temporarily."
- **Two infrastructure tools each owning part of the same resource**, so neither is the source of truth.