# Infrastructure Security

This reference is the implementation layer for `RULEBOOK/SECURITY.md` §13 (dependencies and supply chain), §14 (infrastructure and deployment security), and §16 (the pre-delivery checklist). It does not restate the floor; it supplies the depth and the concrete configuration that makes the floor real.

**Precedence.** `RULEBOOK/SECURITY.md` is below only `RULEBOOK/CORE.md` and above everything else. Where this document and SECURITY appear to disagree, **SECURITY holds** and the conflict is reported (`RULEBOOK/CORE.md` §7). Where a deployment convenience, a deadline, or an architecture preference conflicts with a rule here, this document holds.

## 1. Why infrastructure is different

> **Infrastructure is where a small misconfiguration becomes a total compromise.**

In application code, a defect is usually a defect in one path. In infrastructure, a defect is a posture: an open port, a wildcard IAM role, a default credential, a debug endpoint — each of which removes the boundary entirely. There is no partial credit and no "the user only reached it by accident."

Three properties make it worse:

1. **Infrastructure changes are applied broadly.** One `terraform apply` changes every environment at once.
2. **Infrastructure is trusted implicitly.** A compromise at the platform layer inherits every credential and every dataset the platform can reach.
3. **The blast radius is not visible from the diff.** A one-line change to a network rule or a role's trust policy reads as an implementation detail and is a total exposure.

The consequence for conduct: **every infrastructure change gets a security review before it is applied** (`RULEBOOK/SECURITY.md` §15). This is not optional for "small" changes; small is where the exposure hides.

## 2. Least-privilege service accounts and IAM

> **Every identity gets the minimum set of permissions that lets it do its one job, and nothing else.**

| Identity | The rule |
|---|---|
| **Application runtime role** | Read its own configuration, write to its own bucket/queue, connect to its own database. Not `AdministratorAccess`. Not `*` on `s3:*`. |
| **CI/CD pipeline role** | Push one image to one repository; deploy one service in one environment. Read-only elsewhere. Assumed via OIDC, not a stored key. |
| **Human operator** | Console access with MFA, scoped by role, with a break-glass account that alarms on use. |
| **Database user** | The application user is not the superuser and has no DDL rights at runtime (`RULEBOOK/SECURITY.md` §12). |
| **Third-party service account** | Scoped to one resource, with an expiry and a rotation date. |

Controls that make least privilege real rather than aspirational:

- **Access advisor and `last used` data, reviewed quarterly.** An unused permission is a permanent exposure with no benefit.
- **No wildcards in a production role.** `"Resource": "*"` in a policy means the policy grants everything the service can grant.
- **Separate roles per environment.** A staging deploy role must not be able to touch production.
- **A permission boundary** so a role cannot escalate itself.
- **Break-glass credentials stored offline, alarmed on use, and reviewed after every use.**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "WriteOwnPrefixOnly",
      "Effect": "Allow",
      "Action": ["s3:PutObject"],
      "Resource": "arn:aws:s3:::app-uploads/${aws:PrincipalTag/tenant}/*"
    }
  ]
}
```

## 3. Secrets management and rotation

- **A secret manager, with versioning, access control, and an audit trail.** Not a file in the repo, not an environment variable in a manifest, not a build argument, not a console note.
- **Rotation is scheduled, not reactive.** Every secret has an owner, an age, and a rotation date. A rotation procedure that has never been executed is untested (`RULEBOOK/SECURITY.md` §7, §14).
- **Rotation is a coordinated, reversible operation.** Rolling a signing key or a database credential that live clients depend on is a Level 3 decision under `RULEBOOK/CORE.md` §4.2 — it can break live clients, and the plan must include the cutover window.
- **Fail closed on configuration.** A missing secret is a startup error, never a silently disabled security feature.
- **Rotate on exposure first, scrub second.** A committed or logged secret is compromised; scrubbing the history does not un-leak it.

## 4. Network segmentation and reachability

> **Internal services are not publicly reachable by default.**

The controls, in order of how often each is missing:

- **Private subnets for everything that is not an ingress.** A database, a cache, a queue, and an internal API live on a private subnet with no route to an internet gateway.
- **No public IP and no `0.0.0.0/0` ingress** on a non-ingress resource. A "temporary" public database is the classic total-compromise configuration.
- **A security group that names its peers,** not its CIDR by habit. `sg-app` can talk to `sg-db`; the world cannot talk to `sg-db`.
- **No egress to the internet from a workload that has no reason to have it.** An allowlist of outbound destinations is both a security control and an SSRF control (`RULEBOOK/SECURITY.md` §5).
- **A bastion or an SSM-session manager, not an open SSH port.** `22/tcp` open to `0.0.0.0/0` is scanned within minutes.
- **Private connectivity for administrative access,** and an audit trail for every session.

```hcl
# Deny by default; allow only what the application needs.
resource "aws_security_group_rule" "db_ingress" {
  type                     = "ingress"
  from_port                = 5432
  to_port                  = 5432
  protocol                 = "tcp"
  security_group_id        = aws_security_group.db.id
  source_security_group_id = aws_security_group.app.id     # a peer, not a CIDR
}
```

## 5. No exposed debug or admin surfaces

`RULEBOOK/SECURITY.md` §14 states it directly: **no exposed database ports, no debug endpoints, no default credentials, no sample data.

- **Admin interfaces (a database UI, a management console, a metrics UI, a message-broker dashboard) are private and authenticated,** never public, never with a default password.
- **Profiler and debug endpoints are compiled out or feature-gated off in production.** A `/_debug/pprof` or an `actuator/` endpoint reachable from the internet is an information-disclosure and an RCE primitive.
- **Default credentials are changed before the first deploy,** not after. The first action on any new service is to disable or rotate its default account.
- **Sample data, seed data, and demo accounts are removed.** A demo admin account is a credential with a known password.
- **Error responses carry no internal detail** — no stack traces, no SQL, no internal IPs, no library versions (`RULEBOOK/SECURITY.md` §11).
- **Directory listing, status pages, and version endpoints are off.**

## 6. TLS everywhere, including internally

`RULEBOOK/SECURITY.md` §8 states it: TLS everywhere, including internal service-to-service traffic where the network is not fully trusted.

- **Terminate at the edge and re-encrypt to the service,** or use a service mesh with mTLS. Never a plaintext hop "because it is inside the VPC."
- **Verify certificates.** `verify=False`, `InsecureSkipVerify`, and a disabled trust store turn TLS into obfuscation.
- **Never disable the platform's cleartext restrictions** — Android's `usesCleartextTraffic`, a browser's mixed-content blocking, a load balancer's TLS policy — to make a development URL work (`skills/mobile-development/references/expo.md` §3).
- **Current protocol versions and cipher suites only,** with an automated expiry on certificates.

## 7. The patch and upgrade path

`RULEBOOK/SECURITY.md` §14 requires a defined patch and upgrade path for the runtime and the OS. Defined means:

- **An inventory** of every runtime, base image, and system package in production (`RULEBOOK/SECURITY.md` §13).
- **A scan on every build** (`docker.md`, `ci-cd.md` §2) with a threshold that blocks the merge, not one that advises.
- **A scheduled cadence** for base-image updates, with the pinned digests renewed (`docker.md` §9).
- **An owner per component,** so "upgrading Postgres" is a person's scheduled work and not a hope.
- **A tested upgrade procedure** — the same discipline as a deploy, with a rollback.
- **A record of what is deliberately not patched,** and why.

An unpinned, unscanned, unowned base image is not a speed decision. It is a standing, undated vulnerability.

## 8. Environment parity

The security posture must not depend on which environment you are in. Parity checks are automated, not remembered.

| Must match across environments | May differ |
|---|---|
| TLS configuration, cipher policy | Scale, instance size, replica count |
| IAM posture and permission boundaries | Names, domains, DNS |
| Network segmentation and reachability rules | Data volume, retention window |
| Secret handling and the secret store used | The specific secret values |
| Dependency versions and pinned digests | Nothing |
| Debug surfaces disabled, defaults rotated | Nothing |

**A staging environment with a public database and a default password is a production environment with worse publicity.** The parity check is a required, automated part of the pipeline (`core.md` §5) — and a difference found by the check is a defect, not a note.

## 9. CI/CD pipeline integrity

Cross-reference `references/ci-cd.md` §9 for the full treatment. The non-negotiables from `RULEBOOK/SECURITY.md` §14:

- **Protected branches and required checks,** enforced for everyone including administrators.
- **Pinned action versions,** by tag or SHA — never `@main`. A third party controls that pointer.
- **No secrets in build logs.** Mask the values; check presence, not value.
- **OIDC over long-lived credentials** wherever the platform supports it.
- **Least privilege on the pipeline's identity** (see §2).
- **No untrusted code executed in a job that holds a credential.**
- **Artifact signing and verification at deploy time.**
- **The pipeline is treated as the production path.** A deploy that bypasses it is an unversioned, unreviewed production change (`core.md` §6).

## 10. The rollback-tested requirement

`RULEBOOK/SECURITY.md` §14 requires a rollback path that has actually been tested, not merely written down. The full discipline is `references/deployment.md` §2. From the security side, the requirement is about exposure over time:

- **A vulnerability introduced by a deploy must be removable in minutes,** not in the next sprint. That is only true if the rollback is fast and has been executed.
- **A rollback that depends on a database change is not a rollback** (`deployment.md` §3).
- **The rollback is rehearsed as part of the change,** in staging, with the execution time recorded as evidence (`RULEBOOK/DELIVERY-STANDARDS.md` §5).

## 11. The security review that must precede any infrastructure change

`RULEBOOK/SECURITY.md` §15 defines when a review is required. For infrastructure work, treat it as required whenever the change touches any of: an attack surface, data at rest, a credential, a network boundary, a dependency, or the pipeline itself — which is essentially every infrastructure change.

The review consists of:

1. **Walk §16's checklist** for the surface touched. Answer every item; state why an item does not apply.
2. **Verify reachability with an actual request,** not by reasoning that a rule exists: attempt the connection from outside the boundary and confirm it is refused.
3. **Confirm no secret appears in the image, the log, the repository, or the artifact.**
4. **Confirm error paths fail closed** and disclose nothing internal.
5. **Record what was reviewed and what was found — including "nothing found"** — in the handoff (`RULEBOOK/DELIVERY-STANDARDS.md` §3).

```bash
# Verify reachability, do not reason about it.
nc -vz db.internal 5432            # must fail from outside the boundary
curl -sS -o /dev/null -w '%{http_code}\n' https://api.example.com/actuator/env
```

## 12. Failure modes

- **A public database port** introduced "temporarily" and never removed.
- **An IAM role with a `*` wildcard** because a permission error was faster to fix than to research.
- **A secret in an image layer, a build argument, or a log line** — recoverable and permanent.
- **An admin dashboard on the public internet** with a default password.
- **Sample data and a demo account shipped in the production seed.**
- **A debug or profiler endpoint reachable externally** to diagnose a problem in production.
- **Plaintext service-to-service traffic** "because it is inside the VPC."
- **An unpinned, unscanned base image** with no owner and no update cadence.
- **An action referenced by `@main`** in a pipeline that holds production credentials.
- **A staging environment with a weaker posture than production,** discovered only by an audit.
- **A rollback documented and never executed,** found broken during the one incident that needed it.
- **A network rule added by hand** and never codified, so drift detection never sees it.
- **A security review skipped** because the change was "just a config tweak."