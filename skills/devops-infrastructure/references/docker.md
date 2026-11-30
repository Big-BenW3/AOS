# Docker Images

A `Dockerfile` is production code. It is reviewed, versioned, and tested like production code, and a defect in it is a defect in the running system — not a build detail. This reference covers layering and cache order, multi-stage builds, base-image choice, layer count, secrets, `.dockerignore`, pinning, reproducibility, and the review standard a Dockerfile is held to.

**Reference source:** Docker https://docs.docker.com/ — verify every flag and default against the BuildKit version pinned by the `# syntax=` line.

## 1. Layer ordering is the cache

Docker caches each instruction. A layer is reused only if the instruction is unchanged **and every layer below it is unchanged**. That makes instruction order a correctness and a performance decision.

```dockerfile
FROM node:22-alpine
WORKDIR /app

# BAD: source changes invalidate the dependency install on every build.
COPY . .
RUN npm ci

# GOOD: dependencies change rarely, source changes constantly.
COPY package*.json ./
RUN --mount=type=cache,target=/root/.npm npm ci --omit=dev
COPY . .
```

Rules:

- **Order by stability, least stable last.** Lockfiles, then the dependency install, then the source.
- **`COPY` the narrowest path.** `COPY . .` re-runs on any file change; `COPY src ./src` does not.
- **Never let `RUN apt-get update` sit alone.** Without an install on the same line (or an explicit cache flush), the package index it cached is stale and unverifiable.
- **`--mount=type=cache` for package-manager state** so the cache lives outside the layer and does not bloat the image.
- **A changed `FROM` invalidates everything below it.** Pinning a digest makes that explicit: a base-image bump is a full rebuild, which is the correct behaviour.

The payoff is real: dependency resolution is the slowest step in most builds, and this ordering removes it from the loop a developer runs fifty times a day.

## 2. Multi-stage builds

A multi-stage build keeps the build toolchain out of the shipped image. The final stage contains only the runtime and the artifacts.

```dockerfile
# syntax=docker/dockerfile:1.7

# ---- stage 1: dependencies, prod only
FROM node:22-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN --mount=type=cache,target=/root/.npm npm ci --omit=dev

# ---- stage 2: build and test
FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN --mount=type=cache,target=/root/.npm npm ci
COPY . .
RUN npm run lint && npm run typecheck && npm test && npm run build

# ---- stage 3: runtime
FROM gcr.io/distroless/nodejs22-debian12:nonroot AS runtime
ENV NODE_ENV=production
WORKDIR /app
COPY --from=deps  /app/node_modules ./node_modules
COPY --from=build /app/dist          ./dist
COPY --from=build /app/package.json ./package.json
USER 65532:65532
EXPOSE 3000
CMD ["node", "dist/server.js"]
```

What each rule buys:

- **The test stage runs in the pipeline.** `npm test` inside the image build means a passing image is a tested image.
- **`--target` lets one Dockerfile serve CI and production** (`docker build --target build`), which removes the drift between "what CI builds" and "what we ship."
- **The runtime stage has no compiler, no dev dependencies, and no source.** `node_modules` with dev dependencies removed shrinks the image and removes supply-chain surface.
- **Never run tests in the final stage.** A test framework in a production image is code you ship, scan, and patch that cannot help a single user.

Distroless removes the shell too, so `HEALTHCHECK CMD ...` is unavailable there: configure the orchestrator's `livenessProbe`/`readinessProbe` instead (`deployment.md` §6). Verify the exact tag against the registry — distroless tag sets change with runtime versions.

## 3. Base image choice

| Base | Size | Shell/tools | Choose when |
|---|---|---|---|
| **Full OS** (`ubuntu:24.04`) | ~80 MB+ | Everything | You need system packages or debugging tools and the size is irrelevant |
| **Alpine** | ~7 MB | BusyBox, musl libc | Small, and no glibc-specific dependency. Watch for musl/JDK/native-module mismatches. |
| **Distroless** (`gcr.io/distroless/nodejs22-debian12`) | ~20–50 MB, no shell | None by design | Production services where a shell is an attack surface you do not want |
| **`scratch`** | Nothing | Nothing | A statically linked binary. No debugging, no `sh`. |

- **Prefer distroless for a production service.** Without a shell, an RCE cannot `cat` a secret or `curl` a payload.
- **Alpine and musl are a real compatibility risk** for native modules, JDK-based runtimes, and anything linking glibc. Test the actual binary; do not assume.
- **Match the base image's major version to the runtime you intend**, and do not use a language-version `-slim` tag that lags the security baseline.
- **If you must `exec` in during an incident, you need a shell** — either a distro base, or a distroless `:debug` variant. Decide before the incident, not during it.

## 4. Layer count and image size

Layer count is a cost in pull time, registry storage, and — most importantly — the ability to reason about what changed. Forty `RUN` commands are forty places for a defect to hide and forty entries in `docker history`.

- **Combine related `RUN` steps** (`&&`-chained), but not unrelated ones: a combined layer hides which command produced which file and invalidates the cache more often.
- **Delete in the same layer.** `RUN apt-get install -y x && rm -rf /var/lib/apt/lists/*` works; removing in a *later* layer does not shrink the image, because the earlier layer still contains the file.
- **Break large layers into the stage that uses them**, so they never reach the runtime image.
- **A 2 GB image is not only slow to pull** — it is a long cold start and a large attack surface.
- **`--omit=dev` on the production install.** A dev dependency tree is often larger than the production one.
- **Track the size in CI** and fail on an unexplained increase. A 200 MB jump between two releases is either a new dependency worth naming or an accident worth finding.

Inspect what you produced: `docker history --no-trunc <image>` and `dive <image>` show which layer carries which bytes.

## 5. `COPY` versus `ADD`

- **Use `COPY`** for local files. It is explicit, and it does not smuggle a URL.
- **`ADD` silently accepts a URL and auto-extracts archives.** That implicit behaviour is a supply-chain and path-traversal risk: a remote URL in an `ADD` is fetched at build time with no integrity check, and an archive extraction can write outside the intended directory.
- **If extraction is genuinely needed**, do it explicitly in a `RUN` step whose behaviour you can read, and never from a user-supplied archive.

```dockerfile
COPY src/ ./src/                 # explicit
# ADD https://example.com/x.tar.gz /tmp/   # avoid: implicit fetch + implicit extraction
```

## 6. Non-root users and `USER`

The default user in most base images is root. A container that runs as root with a writable filesystem is a container escape waiting for a kernel or runtime bug.

```dockerfile
FROM node:22-alpine AS runtime
WORKDIR /app
COPY --from=build --chown=node:node /app/dist ./dist
USER node                      # never ship with this omitted
```

- **Set `USER` explicitly in the runtime stage.** `node` exists in the official Node images; create a dedicated user otherwise, or use a distroless `:nonroot` tag (uid 65532).
- **`--chown` on `COPY`** so the runtime user owns the files it needs, and the build user does not leave them root-owned.
- **A port below 1024 needs `CAP_NET_BIND_SERVICE`** or root. Bind 3000 or 8080 instead.
- **Filesystem read-only where possible** (`--read-only` at runtime, with a `tmpfs` for the writable paths) — a related control with the same goal.
- **Never use `--privileged`, and never mount the Docker socket** into a service container. Mounting `/var/run/docker.sock` is equivalent to root on the host.

## 7. Secrets never enter the image

```dockerfile
# BAD: the secret is a permanent part of the image history.
ARG NPM_TOKEN
ENV DATABASE_URL=postgres://admin:hunter2@db.internal/app
RUN echo "//registry.npmjs.org/:_authToken=${NPM_TOKEN}" > ~/.npmrc && npm ci
```

A build argument, an environment variable, and a shell-redirected file each leave the value in a layer — recoverable with `docker history` and `docker save`. There is no way to remove it.

```dockerfile
# GOOD: a secret mount exists only for the duration of that RUN.
RUN --mount=type=secret,id=npmrc,target=/root/.npmrc \
    npm ci --omit=dev
```

```bash
docker build --secret id=npmrc,src="$HOME/.npmrc" -t app:$GIT_SHA .
```

Rules:

- **Secrets come from the environment or a secret manager at runtime**, not from the image or the bundle (`RULEBOOK/SECURITY.md` §7). A missing secret is a startup failure, not a silently degraded feature.
- **Never `ENV` a credential** in a runtime stage either. Runtime configuration enters through the environment injected by the orchestrator, sourced from the secret store.
- **A `.npmrc`, a service-account key, and a database URL in a layer are all the same defect.**
- **A secret that ever touched a build log is compromised.** Rotate first, then scrub history — scrubbing alone does not un-leak it.

## 8. `.dockerignore`

The build context is uploaded to the daemon. Without a `.dockerignore`, the context includes everything not excluded — and it is available to every `COPY`.

```
# .dockerignore
.git
.gitignore
.env
.env.*
node_modules
dist
coverage
*.log
*.pem
tmp
Dockerfile
.dockerignore
```

What its absence leaks:

- **`.git`** — the full history, often including secrets that were later removed from the working tree.
- **`.env` and `.env.production`** — real credentials.
- **A local database file or a cache** — user data and, frequently, personal data.
- **`node_modules`** — the host's platform-specific binaries, which then get copied into a layer of the wrong architecture and invalidate the dependency layer on every local install.

The `.dockerignore` is reviewed with the `Dockerfile`. It is a security control, not a build-hygiene nicety.

## 9. Pinning: digests versus tags

```
# BAD: tomorrow's build is not today's build.
FROM node:22-alpine

# GOOD: the exact same bytes, always.
FROM node:22.11-alpine@sha256:3f1c8b9d2e...
```

- **Pin by digest for base images.** A digest is immutable; a tag is a moving pointer that its maintainer controls.
- **Resolve the digest, and record how.**

```bash
docker buildx imagetools inspect node:22-alpine | head -20
# Digest: sha256:…
```

- **A digest is not a security control on its own** — it pins bytes, and you are trusting whoever produced them. Pair it with a vulnerability scan and a defined update path.
- **Pin the runtime versions inside the image too** (system packages, the language runtime). `apt-get install` without a version installs whatever the repository currently serves.
- **Automate the update.** A pinned digest with no renewal process is a permanent unpatched image, which is its own defect (`RULEBOOK/SECURITY.md` §14). Bump the digest in a pull request, run the suite, record the CVE delta.

## 10. Build reproducibility

Two builds of the same commit should produce a functionally identical image.

- **Pin every input:** base-image digest, dependency lockfile, system-package versions, and any fetched artifact.
- **Bake in `SOURCE_DATE_EPOCH`** and let timestamps derive from the commit, so filesystem metadata does not leak build time. BuildKit honours it for the parts it can, and several official images use it — check the behaviour for your base image rather than assuming it.
- **Do not bake a build timestamp into the bytecode as the only version marker.** Use the git SHA, passed as a label.
- **Verify the result.** A `docker build` digest comparison in CI (or an equivalent reproducible-build check) turns "it should be the same" into a check.
- **Build for the platform you deploy to** (`docker buildx build --platform linux/amd64,linux/arm64`) and confirm the promoted digest is the one you tested.

```bash
docker build \
  --pull \
  --build-arg SOURCE_DATE_EPOCH=$(git log -1 --pretty=%ct) \
  --label org.opencontainers.image.revision=$(git rev-parse HEAD) \
  -t registry.example.com/app:$(git rev-parse --short HEAD) .
```

`--pull` matters: without it, a locally cached base image with the same tag masks an upstream change that has already been published under the tag.

## 11. The Dockerfile is production code

- **Reviewed like any other change**, with the same standard (`RULEBOOK/CODE-QUALITY.md` §1 — the next engineer must be able to read, review, change, and test it).
- **No unexplained flag, no copy-pasted stage, no `--privileged`** added "to make it work."
- **A comment states why an unusual step exists** — the non-obvious constraint, the bug it works around (CODE-QUALITY §4.3).
- **A change is verified by building and running** the image, per `RULEBOOK/DELIVERY-STANDARDS.md` §5: the build output, the container's health, and the rollback exercised.
- **Lint it** (`hadolint Dockerfile`) and **scan** the result (`docker scout cves` or an equivalent) before merging.

## 12. Good and bad, complete, side by side

```dockerfile
# ── Bad ───────────────────────────────────────────────────────────
FROM node:latest
COPY . .
RUN npm install
ENV DATABASE_URL=postgres://admin:hunter2@db.internal/app
ENV API_KEY=sk-live-4f8a2b
CMD ["npm", "start"]
```

Seven defects: a floating tag; `COPY . .` before install, so the cache never works; `npm install` instead of a lockfile install; two secrets in image metadata; running as root; no build/test separation; no health check.

```dockerfile
# ── Good ──────────────────────────────────────────────────────────
# syntax=docker/dockerfile:1.7

# dependencies, keyed on the lockfile only
FROM node:22-alpine@sha256:<digest> AS deps
WORKDIR /app
COPY package*.json ./
RUN --mount=type=cache,target=/root/.npm npm ci --omit=dev

# full toolchain: build, lint, and test — then discarded
FROM node:22-alpine@sha256:<digest> AS build
WORKDIR /app
COPY package*.json ./
RUN --mount=type=cache,target=/root/.npm npm ci
COPY . .
RUN npm run lint && npm run typecheck && npm test && npm run build

# runtime: no compiler, no dev dependencies, no source, no shell
FROM gcr.io/distroless/nodejs22-debian12:nonroot AS runtime
ENV NODE_ENV=production
WORKDIR /app
COPY --from=deps  /app/node_modules ./node_modules
COPY --from=build /app/dist          ./dist
COPY --from=build /app/package.json ./package.json
USER 65532:65532                    # non-root, in the image, not the invocation
# No HEALTHCHECK: distroless has no shell. The orchestrator's readiness and
# liveness probes carry this responsibility (deployment.md §6).
CMD ["node", "dist/server.js"]
```

```bash
docker build \
  --pull \
  --secret id=npmrc,src="$HOME/.npmrc" \
  -t registry.example.com/app:${GIT_SHA} .
```

## Failure modes

- **A floating base tag** (`node:latest`, `ubuntu:latest`).
- **A secret in a build arg, an `ENV`, or a shell redirect** — recoverable from image history.
- **No `USER` in the runtime stage.**
- **No `.dockerignore`**, so `.git` and `.env` ship inside the image.
- **`ADD` with a remote URL** or an auto-extracted archive.
- **The lockfile not copied**, so `npm ci` either fails or installs a fresh tree.
- **`apt-get update` in its own layer**, and `rm -rf /var/lib/apt/lists/*` in a later one that does not shrink the image.
- **A 2 GB image** with dev dependencies, source, and shell tools.
- **`--privileged` or a mounted Docker socket** to work around a permission error.
- **A pinned digest that is never updated**, so the image is permanently unpatched.
- **A build that succeeds but a container that cannot start**, because the runtime user cannot write to a path owned by root.
- **A `HEALTHCHECK` that only checks the process**, not the dependency the process needs.
- **Alpine chosen without checking that the native modules load under musl.**
- **`--target build` used for CI and `--target runtime` for production**, so the tested image is not the shipped one.
- **A Dockerfile merged with no lint, no scan, and no size measurement.**