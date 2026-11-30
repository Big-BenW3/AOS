# Tags and Releases

A tag is a named, immutable pointer to a commit. A release is the commitment that a specific tag is the thing that is deployed.

The distinction matters because tags move (badly, when a release is re-cut) and tags are the only artifact in git that a deployment can safely reference. This reference covers tag types, versioning, signing, and building a release from a tag.

Cross-reference `skills/product-engineering/references/shipping-standards.md` — the tag is the reference point; the evidence is what proves the release is good.

## 1. Lightweight versus annotated tags

| | Lightweight | Annotated |
|---|---|---|
| **What it is** | A ref pointing directly at a commit — a branch that never moves | A ref pointing at a **tag object**, which points at a commit |
| **Stores** | Just the pointer | Tagger name, email, date, message, optional signature |
| **Created with** | `git tag v1.4.2 <commit>` | `git tag -a v1.4.2 -m "..." <commit>` |
| **Can be signed** | No | Yes — `git tag -s`, with GPG or SSH |
| **Can be verified** | No | Yes — `git tag -v` |
| **Can be annotated later** | No | — |
| **Shows in `git describe`** | Yes | Yes |
| **Use it for** | Local bookmarks, temporary markers | **Every release. Always.** |

**The rule: release tags are annotated.** An annotated tag is an object with a message — it can say *why* this commit is a release, and it can be signed so that anyone can verify the tagger. A lightweight tag is a sticky note.

```console
$ git tag -a v1.4.2 -m "Release 1.4.2

Adds email uniqueness check on signup (INC-2291), bounds the project list
query at 50 rows. No migration required; safe to deploy forward and back."

$ git tag -a v1.4.2 -s -m "Release 1.4.2"    # signed

$ git cat-file -p v1.4.2
object 3c8a9d0b4d2f1e7a6c5b4a39281706f5e4d3c2b1
type commit
tag v1.4.2
tagger Ada Lovelace <ada@example.com> 1733011200 +0000

Release 1.4.2
...
-----BEGIN PGP SIGNATURE-----
...
```

```console
$ git tag -l "v1.4.*"
$ git tag -n5                 # the tag messages
$ git show v1.4.2             # the tag object, then the commit, then the diff
$ git for-each-ref refs/tags
```

**Tags are not pushed automatically.** `git push` does not push tags. Push them explicitly:

```console
$ git push origin v1.4.2          # one tag
$ git push origin --tags          # every tag. Careful — includes locals you did not mean
$ git push --follow-tags          # only annotated tags reachable from pushed commits
```

`--follow-tags` is the right default: it pushes annotated tags you are pushing commits for, and skips lightweight ones. `--tags` pushes every local tag, including ones you created as bookmarks.

## 2. Semantic versioning, and where it breaks

`MAJOR.MINOR.PATCH`, from https://semver.org/:

| Increment | When |
|---|---|
| **MAJOR** | An incompatible API change |
| **MINOR** | Backward-compatible new functionality |
| **PATCH** | Backward-compatible bug fixes |

**Where it breaks in practice:**

| Situation | What semver says | What actually happens |
|---|---|---|
| A bug fix that fixes a behaviour someone depends on | PATCH | Consumers break anyway. Ship it as MINOR if in doubt |
| A service with no external API consumer | Versioning is theatre | Use the build number, or date-based versions |
| A monorepo with several independently deployed components | One version for all of them | Either version each package independently, or drop semver for the repo |
| `0.x.z` | Anything can change at any time | Anything *does* change at any time. Treat `0.x` as unstable |
| `MAJOR` on a mobile app | — | Store versioning governs. Semver is internal documentation, not a constraint |
| A prefix | `v1.4.2` and `1.4.2` are both conventional | Pick one. Never mix them in one repository |

**The rule:** use semver when the version is a contract consumed by something that can detect the difference — a library package, a public API with a compatibility policy. For an internal service or an application, a monotonically increasing number, or the commit SHA, carries the same information with less ceremony.

**Whatever you choose, the format must be machine-parsable and must not change.** `V1.4.2`, `v1.4.2`, `1.4.2`, and `release-1.4.2` in one repository breaks every script that reads a tag to determine "what is the latest release".

## 3. Release tags as the only thing a deployment references

A deployment references **content**, not a moving pointer.

| Reference | Movable? | Reproducible? | Correct target? |
|---|---|---|---|
| A branch (`main`, `develop`) | **Yes** | No — the branch has moved since | Whatever the branch points at *now* |
| A commit SHA | No | Yes | Exact, but meaningless to a human |
| **An annotated tag** | **No** | Yes | Exact, and it names itself |
| "Latest" | Yes | No | Ambiguous |

**A tag that moves is a broken release.** If you re-cut `v1.4.2` to point at a different commit, every deployment, rollback, and support answer that references `v1.4.2` is now wrong, and nothing records the change.

```console
# never:
$ git tag -f v1.4.2 <new-sha>
$ git push --force origin v1.4.2

# correct — the next release is a new name:
$ git tag -a v1.4.3 -m "Release 1.4.3 — corrects the asset path"
$ git push origin v1.4.3
```

`references/branching-strategies.md` §7 is the argument applied to environments: deploy a tag, never a branch.

## 4. Signing tags and verifying

Signing binds a release to a key, so a consumer can verify the release really came from the holder of that key. This matters most for distributed software — a package, a release archive anyone downloads.

```console
$ git config --global user.signingkey <key-id>       # or commit.gpgSign / tag.gpgSign
$ git config --global gpg.format openpgp             # or: ssh

$ git tag -a v1.4.2 -s -m "Release 1.4.2"            # signed tag
$ git tag -v v1.4.2                                  # verify against the signer's public key
gpg: Good signature from "Ada Lovelace <ada@example.com>" [ultimate]

$ git verify-tag v1.4.2                              # scriptable; exit code, no output
```

**SSH signing** is supported since git ≥ 2.34 (`gpg.format ssh`) and uses an existing SSH key. GPG signing is the older, more widely verified path. **Never invent a flag or a key format** — check `https://git-scm.com/docs/git-tag` at your version.

**What signing does and does not prove:**

| Proves | Does not prove |
|---|---|
| The tag was created by the holder of the key | That the key's holder is a trustworthy human |
| The tag object has not been altered since signing | That the commit it points at is good, safe, or tested |
| That you can verify provenance without trusting the platform | That the platform has not been compromised in some other way |

**An unsigned tag is a claim. A signed tag is a verifiable claim.** For internal projects with no external consumer, unsigned annotated tags are fine and signing adds a key-management obligation. For anything downloaded outside your organisation, sign.

## 5. `git describe` and why it lies on a shallow clone

```console
$ git describe --tags
v1.4.1-12-g3c8a9d0
```

`git describe` finds the nearest tag reachable from HEAD and counts the commits since: `v1.4.1-12-g3c8a9d0` means "12 commits after the tag `v1.4.1`, at commit `3c8a9d0`". It is the standard way to produce a version string that identifies both a release point and a development state.

| Option | Effect |
|---|---|
| `--tags` | Use lightweight tags too, not only annotated |
| `--long` | Always emit the full `tag-N-gSHA` form even when HEAD *is* the tag |
| `--match "v*"` | Only consider tags matching the pattern |
| `--dirty` | Append `-dirty` if the working tree has uncommitted changes |
| `--abbrev=0` | Emit only the tag name |

**The failure mode, and it is a real one: `git describe` lies on a shallow clone.**

A shallow clone (`git clone --depth=1`, or `--depth=N`) has history cut off at a boundary. If no tag exists in the truncated portion, `git describe` returns either a bare SHA or an error:

```console
$ git clone --depth=1 https://github.com/org/app.git
$ cd app
$ git describe --tags
fatal: No names found, cannot describe anything.
```

Two consequences:

1. **A version string built by `git describe` is not reproducible in CI that shallow-clones.** The same commit produces different output with different clone depths. That is a build reproducibility defect, and it shows up as a different artifact from the same source.
2. **CI must fetch tags explicitly.** `actions/checkout` with `fetch-depth: 0` fetches full history and tags; the default shallow fetch does not. Similarly, `git fetch --tags` or `git fetch --depth=1 origin tag v1.4.2` when you want a tag from a shallow clone.

**The rule: if a release version is derived from `git describe`, the build must fetch full history or explicitly fetch the tags — and the clone depth must be part of the build definition, not an accident.**

## 6. Building a release from a tag

A release is reproducible when the artifact is built from the tag's exact content, in a defined environment, and the build records the tag.

```console
$ git tag -a v1.4.2 -m "Release 1.4.2"
$ git push origin v1.4.2

$ git archive --format=tar.gz --prefix=app-1.4.2/ v1.4.2 -o app-1.4.2.tar.gz
```

`git archive` produces a source tree from a tag, with `.git` excluded. It is the reproducible way to produce a source artifact: what it contains is exactly what the tag's tree contains, with nothing local to your working tree.

**The release sequence:**

1. **Verify the tag points at the commit that was verified.** Not "the latest commit" — the commit that passed. `git rev-parse v1.4.2` and compare against the SHA in the verification evidence.
2. **Build from the tag**, in the defined environment, with the dependency lockfile the tag pins.
3. **Run the release checklist.** `skills/product-engineering/references/shipping-standards.md` §6 — including the rollback exercised and the migration reversed.
4. **Record the artifact's hash** next to the tag, in the release note and the changelog.
5. **Deploy the artifact**, tagged with the same version.
6. **Post-release verification.** `shipping-standards.md` §7 — exercise the real path, read the logs, confirm the rollback is reachable.

**Never rebuild the release from a later commit and call it the same version.** If you must re-cut, the new artifact gets a new tag.

## 7. The release artifact and changelog discipline

**The release note** is the durable record of what shipped. It is a communication artifact (`RULEBOOK/COMMUNICATION.md` §7 — direct and concrete) and it is what a support conversation and a rollback decision are made from.

```markdown
## v1.4.2 — 2026-11-30

Commit: 3c8a9d0 (tag: v1.4.2, annotated, signed)
Artifact sha256: 4f2a...b91c
Build: promotion of the same artifact that passed staging, not a rebuild

### Added
- Signup now returns 409 with a field-level error on an existing email (INC-2291)

### Changed
- The project list query is bounded at 50 rows with an explicit "Load more" action

### Fixed
- No fixes in this release.

### Migration
- None. No schema change. Deploy forward; rollback by redeploying v1.4.1.

### Not included
- Folders, saved views, and project search — deferred, tracked as OQ-1..OQ-3.
```

Three disciplines make this work:

- **The "Not included" section.** It is where the scope exclusions from `references/mvp-scoping.md` §6 land permanently. Without it, every deferred feature is discovered as a bug report.
- **The migration and rollback statement, stated per release.** "None" is an answer; silence is not.
- **The artifact hash and the commit.** These are what make the release identifiable. A release note without them is a press release.

**The changelog is generated or maintained, never both.** If Conventional Commits drives it (`references/commit-hygiene.md` §4), generate it — a hand-maintained file and a generator disagree within a release. If it is hand-maintained, it is part of the release PR and is reviewed like any other change.

## 8. Related documents

| Document | Relationship |
|---|---|
| `skills/product-engineering/references/shipping-standards.md` | Definition of done, the release checklist, post-release verification |
| `references/branching-strategies.md` §6–7 | Release branches; tag → environment as the deployment reference |
| `references/commit-hygiene.md` §4 | Conventional Commits driving the changelog |
| `RULEBOOK/DECISION-MAKING.md` §5 | Record the versioning scheme and the merge policy |
| `RULEBOOK/COMMUNICATION.md` §7 | The release note's tone: direct, concrete, no padding |
| `RULEBOOK/SECURITY.md` §8 | Signing and key handling: vetted primitives, no custom key schedule |

## Failure modes

- **Lightweight tags used for releases**, with no message and no possibility of a signature.
- **A tag that moves**, silently invalidating every rollback that referenced it.
- **A tag pointing at the wrong commit** — the latest rather than the verified one.
- **`v1.4.2` and `1.4.2` and `V1.4.2`** mixed in one repository.
- **A version string derived from `git describe`** in a CI job that shallow-clones.
- **A release rebuilt from a later commit** under the same tag.
- **A release note with no migration/rollback statement**, so the operator has to guess.
- **A release note with no "Not included" section**, so deferred scope is rediscovered as defects.
- **Signing assumed rather than verified** — `git tag -v` on the actual tag, not on the documentation.
- **A tag never pushed**, because `git push` does not push tags.
- **A version that changes format** between releases, breaking the release tooling.