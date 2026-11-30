# Deployment Diagrams

Diagrams for the shapes `deployment.md`, `ci-cd.md`, `observability.md`, and `infrastructure-security.md` describe in prose. A deployment is a routine event, not a project: it has a stated strategy, a tested rollback, a defined ordering against the database, health checks that gate traffic, and a post-deploy verification whose output is evidence.

## 1. How to read these diagrams

**They are checkable claims.** A pipeline diagram asserts a gate at each stage; open the workflow file and confirm each gate exists and actually asserts something. A secret-flow diagram asserts where credentials may and may not live; check the image layers and the repository history, not the intention.

**The level of abstraction.** One service, one pipeline, one environment chain, one request path. The diagrams show the path from commit to verified production and the controls on it. They do not show container internals, orchestration primitives, or infrastructure-as-code layout — `skills/devops-infrastructure/references/docker.md` and `core.md` own those.

**What is deliberately omitted.** No orchestrator-specific YAML beyond single illustrative probes, no multi-region topology, no data-tier disaster recovery. Their absence is a statement that the diagram's question does not need them.

**Conventions.**

| Mark | Meaning |
|---|---|
| `GATE:` | A stage that refuses to pass — not a stage that reports and continues |
| `( )` cylinder | A durable store, or an artifact |
| Solid arrow | The path work takes |
| Dashed arrow | A prohibited path, or a verification/observation edge |
| Subgraph | A deploy boundary — a release, not a step |
| `Note over` | A failure the sequence must prevent, drawn next to the step that prevents it |

## 2. The pipeline and its gates

```mermaid
graph LR
    CM["Commit"] --> B["Build<br/>GATE: compiles and packages for the target"]
    B --> T["Test<br/>GATE: unit, integration, negative paths"]
    T --> S["Scan<br/>GATE: dependency tree and image above threshold"]
    S --> A["Artifact<br/>GATE: immutable tag by SHA, signed"]
    A --> D["Deploy<br/>GATE: only a green pipeline deploys"]
    D --> V["Verify<br/>GATE: error rate by version, one real journey"]
    A -->|"one build, many environments"| STG["Staging"]
    STG -->|"the artifact that passed<br/>is the artifact served, bit for bit"| PRD["Production"]
    V -.->|"a failed verification"| RB["Rollback, not a hotfix"]
```

**What this represents.** The path a change takes from commit to verified production, and the control at each step.

**Significant elements.** Each `GATE:` is a required status check enforced on the branch protection ruleset, not a workflow that usually runs. `Artifact` is built once and promoted by reference: a rebuild per environment means the tested bytes are not the deployed bytes, and a base-image or dependency difference becomes production-only behaviour. `Verify` is the stage people skip and the one that produces evidence — error rate by version, latency percentiles against baseline, health endpoints, the deployment record, and one real user journey through the changed path.

**Why the gates exist.** The pipeline is the control that decides what reaches production. If it is fast it is used and it is a gate; if it is slow it is bypassed and it is decoration. A required check that does not assert anything is worse than no check, because it looks like a gate. Never weaken a check to obtain a green pipeline: disabling a test, widening a lint ignore, or relaxing an assertion is a defect with evidence attached.

**Variants.** The gate applies to everyone, including the maintainer and the person on call; a gate with an exception is not a gate. Budget the speed because speed is what keeps the gate real: PR feedback under 10 minutes, full suite under 20, deploy to staging under 15, rollback under 10.

## 3. The environment hierarchy

```mermaid
graph TB
    DEV["dev<br/>local, seeded data"] --> PREV["preview<br/>one per pull request, ephemeral"]
    PREV --> STG["staging<br/>production-shaped data, same IaC"]
    STG --> PRD["production<br/>real users, real secrets, real data"]
    DIFF["May differ: scale, instance size, replica count,<br/>names, domains, DNS, data volume, retention window"] -.-> STG
    SAME["Must match: TLS and cipher policy, IAM posture and<br/>permission boundaries, network segmentation and reachability,<br/>secret handling and the store used, dependency versions and<br/>pinned digests, debug surfaces disabled, defaults rotated"] -.-> STG
    WEAK["A staging environment with a public database<br/>and a default password is a production environment<br/>with worse publicity"] -.-> STG
```

**What this represents.** The chain an artifact is promoted through, and which properties are allowed to differ at each step.

**Significant elements.** `preview` exists so a change is demonstrable before it is merged and is the cheapest place to catch an integration defect. `staging` is the only environment where production-shaped data, the same infrastructure definitions, and a rehearsed rollback meet. The `SAME` list is automated, not remembered: a parity check is a required, automated part of the pipeline, and a difference found by the check is a defect rather than a note.

**Why the split is drawn this way.** The security posture must not depend on which environment you are in. Scale is genuinely allowed to differ; reachability, TLS, IAM, and pinned digests are not. The most common finding in this diagram is a staging environment weaker than production and discovered by an audit rather than by the parity check.

**Variants.** Separate roles per environment — a staging deploy role must not be able to touch production. The specific secret values differ; the secret *handling* and the *store used* do not.

## 4. Deployment strategies

```mermaid
graph TB
    subgraph "Rolling — replace instances in batches"
        R1["v1"] --> R2["v1"] --> R3["v2"] --> R4["v2"]
    end
    subgraph "Blue/green — two full environments, one router switch"
        G1["blue: v1, serving traffic"]
        G2["green: v2, idle and verified"]
        G1 -.->|"the switch is one action<br/>and a single point of failure"| G2
    end
    subgraph "Canary — a small percentage, then ramp"
        C1["v1: 95 percent of traffic"]
        C2["v2: 5 percent, watched"]
        C2 -.->|"ramp, or an automatic rollback"| C1
    end
    subgraph "Shadow — real traffic, responses discarded"
        S1["v1: serves the responses"]
        S2["v2: receives a copy"]
        S1 -.->|"response diffing, no user impact,<br/>double the load on dependencies"| S2
    end
```

**What this represents.** Four strategies, their mechanisms, and the decision that selects each.

**Significant elements.** Rolling means both versions serve simultaneously, so every request path must tolerate mixed versions. Blue/green means 2× capacity during the cutover and an all-or-nothing switch. Canary requires a metric that can actually distinguish the versions and a rollback that is automatic. Shadow doubles the load on every dependency and needs response diffing, not just monitoring.

**Why the comparison is the diagram.** The decision procedure is four questions in order: what is the blast radius, what signal tells you it is bad and how fast do you see it, how fast must the rollback be, and what does the strategy cost. With no real user population yet, rolling is sufficient. With a user population and a good signal, canary at 5%. When mixed versions cannot be tolerated, blue/green. When you need real-load evidence with no risk, shadow and then canary.

**Variants.** Do not adopt blue/green where a mixed-version fleet is harmless, and do not run a canary without a signal — a canary watched for "did the pod crash" is a rolling deploy with extra steps.

## 5. Schema before code: expand/contract across two deploys

```mermaid
graph LR
    subgraph "Deploy 1"
        E["Expand<br/>ADD COLUMN nullable,<br/>CREATE INDEX CONCURRENTLY,<br/>batched backfill"]
    end
    subgraph "Deploy 2"
        DW["Dual-write both columns"]
        SW["Switch reads to the new column"]
    end
    subgraph "Deploy 3 — a separate, later release"
        CT["Contract<br/>DROP COLUMN"]
    end
    E --> DW --> SW --> CT
    OLD["The old code is still running<br/>until the rolling deploy finishes"] -.->|"which is why a drop can never share<br/>a release with the code that stops using it"| CT
```

**What this represents.** The ordering rule that keeps a deploy and a migration from failing each other.

**Significant elements.** `Expand` is safe while the old code is the only code running, because a nullable column changes nothing for code that does not read it. `Dual-write` is application code, not DDL, and it is the state in which both readers are correct. `Contract` happens in a separate, later release, after nothing reads the old column. A backfill runs separately from the schema change and in batches, because a backfill inside a migration holds locks and blocks.

**Why the order is fixed.** A deploy where the new code expects a column the migration has not yet added fails; a migration that drops a column the old code still reads fails. The reverse path is cheap for the expand steps (drop the new column) and expensive for the contract step (restore dropped data), so irreversible migrations are Level 3 and the Owner approves them before the release.

**Variants.** Apply the same shape to a `NOT NULL` constraint and to a unique constraint on existing rows: add as `NOT VALID`, then `VALIDATE CONSTRAINT` in a second statement so the table is not rewritten. Create indexes `CONCURRENTLY` so writes are not blocked for the build.

## 6. The rollback sequence

```mermaid
sequenceDiagram
    participant O as On-call
    participant D as Dashboard
    participant P as Pipeline
    participant DB as Database

    O->>D: error rate by version, first three minutes after deploy
    D-->>O: only the new version is erroring
    O->>P: deploy the previous immutable artifact
    P-->>O: rollback executed, actual duration recorded
    O->>D: error rate by version returns to baseline
    O->>D: one real user journey through the changed path
    O->>DB: if there was a migration: row counts and timing
    DB-->>O: reverse path confirmed
    Note over O,P: never rebuild main; never debug in production<br/>while users are affected
```

**What this represents.** What a rollback is, and what is verified afterwards.

**Significant elements.** The first step diagnoses rather than assumes: if both versions are erroring, it is not the deploy. The rollback points at a known-good immutable artifact, not at `main`, because main may have advanced. The verification is specific — error rate by version back to baseline, one manual journey, and the migration's row counts and timing — and the execution time is recorded as evidence, because a rollback measured in hours is an incident.

**Why the sequence is mandatory.** A rollback that has been written but never executed is a hope. The requirement has three parts and all three are mandatory: it exists as one command, it has been executed in staging as part of the change that introduced the deploy path, and it is fast. A rollback that requires a database change is not a rollback — which is what §5's ordering is protecting.

**Variants.** If a feature flag gates the change, disable it first: it is faster than a redeploy. A flag that gates a security control is not a deployment flag — it is a weakened control and it is Level 3. Never debug in production while users are affected; a rollback preserves the evidence and debugging does not.

## 7. Zero-downtime: probes and connection draining

```mermaid
sequenceDiagram
    participant N as New instance
    participant LB as Load balancer
    participant DB as Connection pool

    N->>N: start, warm caches, run migrations if scheduled
    N->>LB: /healthz readiness probe — checks the real dependencies
    LB-->>N: ready, traffic begins
    Note over N,LB: liveness is separate: /livez says only<br/>that the process is responsive
    LB->>N: deregistration delay begins before shutdown
    N->>N: stop accepting new connections
    N->>LB: in-flight requests complete
    N->>DB: connection drain, pool released
    N->>N: exit
```

**What this represents.** The sequence of promises a zero-downtime deploy is made of, and the failure each one prevents.

**Significant elements.** The readiness probe answers "can this instance serve traffic right now" and checks the real dependency; traffic sent to an instance that is still warming up is the failure it prevents. The liveness probe answers only "is this process responsive"; a liveness probe that pings the database turns a brief database blip into a restart storm that makes the outage worse. The deregistration delay and the in-flight completion are what prevent a response being killed mid-write, and the connection drain is what prevents a leaked connection and an exhausted pool.

**Why the sequence is a sequence.** Each step depends on the previous one having completed. Zero-downtime is not "no errors in the log" — it is verified by watching the error rate and the latency through a real deploy and recording the number.

**Variants.** Clients must reconnect with retry, backoff, and idempotency keys, or a deploy surfaces as a hard failure for the user. A readiness probe that only returns 200 lets an unready instance receive traffic; a liveness probe with a long timeout lets a hung process serve nothing for minutes.

## 8. The observability triad and the correlation ID

```mermaid
graph TB
    REQ["A request enters at the edge"] --> CID["A correlation ID, generated or propagated"]
    CID --> L["Logs: what happened, in sequence<br/>one structured line per event, the ID on every line"]
    CID --> ME["Metrics: how the system behaves, in aggregate<br/>bounded labels, never an identifier"]
    CID --> TR["Traces: where the time went<br/>a causal tree across services"]
    L --> Q1["Why did this specific request fail"]
    ME --> Q2["Is it happening, since when, on which version, at what rate"]
    TR --> Q3["Which dependency made this request slow"]
    ME -->|"first"| ORDER["Metrics, then traces, then logs"]
    ORDER --> TR
    TR -->|"then, with the trace ID"| L
    BAD["A user ID, an order ID, a session ID, or a request ID<br/>in a metric label"] -.->|"unbounded cardinality<br/>and an unbounded bill"| ME
```

**What this represents.** The three pillars, the one identifier that joins them, and the order an investigation follows.

**Significant elements.** The correlation ID is generated or propagated at the edge and appears on every log line and every span. Metrics carry bounded labels — dimensions you will aggregate by — and never an identifier. A trace is sampled, which is why it is the middle step rather than the first. The investigation order is deliberate: metrics say whether it is happening, traces say where, logs say what exactly.

**Why the ID is the join.** Without propagation, correlated events in two services are two unrelated events, and an outage that spans four services is diagnosed by reading source code. A log with no trace ID is content with no timeline; a trace with no logs is a timeline with no content.

**Variants.** Head sampling at 5–10% plus 100% error retention is the right starting point — uniform head sampling discards exactly the rare slow request you want, so add tail-based sampling when latency outliers matter. Alert on symptoms, not causes: error rate above 1% for three minutes pages someone for something they can act on, and CPU above 70% does not.

## 9. The secret flow

```mermaid
graph LR
    SM[("Secret manager<br/>versioned, access-controlled, audited"] -->|"at runtime, scoped per environment"| ENV["Runtime environment<br/>never the image, never the repository"]
    ENV -->|"read at startup"| APP["Application process"]
    APP -->|"fail closed"| ERR["A missing secret is a startup error,<br/>never a silently disabled security feature"]
    BADI["A secret in an image layer,<br/>a build argument, or a commit"] -.->|"recoverable and permanent:<br/>rotate first, scrub second"| ROT["Rotate on exposure"]
    BADO["A secret printed into a build log"] -.-> ROT
    OIDC["OIDC: a short-lived, scoped, audience-restricted<br/>token issued per job"] -.->|"prefer over a stored key"| CI["The pipeline identity"]
    CI -->|"least privilege: push one image,<br/>deploy one service in one environment"| SM
```

**What this represents.** Where a secret is allowed to be, and every path it must not take.

**Significant elements.** The secret manager holds the secret; the runtime environment receives it, scoped to the environment that needs it. The application reads it at startup and fails closed when it is absent — a missing secret must never silently disable a security feature. The two `BAD` paths both end in the same place: rotate first, scrub second, because scrubbing history does not un-leak a value.

**Why the flow is directed.** A secret in an image layer is recoverable and permanent, and an image is a public artifact if the registry is. A build argument persists in the layer metadata. A long-lived cloud key in repository secrets is replaceable entirely by a short-lived, audience-restricted token issued per job. Whatever the pipeline can read, it can exfiltrate — so untrusted code, such as a pull request from a fork, must never be checked out and executed in a job that holds a credential.

**Variants.** Repository and environment secrets are scoped to the environment that needs them, and no secret appears in a pull-request-triggered workflow that can be influenced by the PR's diff. Verify presence, never value: never `echo` a credential to check that it is set. Rotate on a schedule with an owner, and treat a rotation that can break live clients as Level 3.

## 11. Failure modes

- **Treating the pipeline gates as decoration.** A gate nobody enforces is a stage, not a gate.
- **Assuming the environment difference list is complete.** Undocumented differences are discovered in production.
- **Choosing a deployment strategy from the diagram rather than from rollback need.** The question is "what do we revert," not "which diagram looks modern."
- **Reading expand/contract as two deploys that always work.** It needs the backfill sized and the reverse tested.
- **Believing the rollback sequence has been rehearsed.** It has not, until it has.
- **Confusing the observability triad's correlation ID with tracing you have not enabled.**

## 12. Related documents

| Document | Relationship |
|---|---|
| `skills/devops-infrastructure/references/deployment.md` | §1 strategies, §2 rollback, §3 schema ordering, §7 post-deploy verification |
| `skills/devops-infrastructure/references/ci-cd.md` | §1–3 the contract and the merge gate, §7 artifact promotion, §9–10 secrets |
| `skills/devops-infrastructure/references/observability.md` | §1 the three pillars, §2 cardinality, §6 tracing, in §7 |
| `skills/devops-infrastructure/references/infrastructure-security.md` | §3 secrets and rotation, §8 environment parity, §9 pipeline integrity |
| `skills/database-engineering/references/migrations.md` | §2 expand/contract in full; §5 live-table operations |
| `skills/backend/references/scalability.md` | §8 backpressure and load shedding — what the queue depth says |
| `RULEBOOK/DELIVERY-STANDARDS.md` | §5 the evidence obligation each verification produces |
| `RULEBOOK/COMMUNICATION.md` §5 | The rule that governs every diagram in this file |