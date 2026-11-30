# Authoritative Documentation

**Purpose** — The authoritative reference inventory for the whole skills library. Every recommendation a skill reference makes should trace back to one of these primary sources, at the version in use.

**Standing rule:**

> **Verify the documentation version relevant to the project before relying on a recommendation. Do not blindly use the latest documentation when the repository is pinned to an older major version.**

This is the enforcement of `RULEBOOK/PROBLEM-SOLVING.md` §3 (source hierarchy) and §5.2 (labelling unverified claims). A recommendation derived from `latest` docs against a repo pinned to a prior major is an unverified assumption, and it must be labelled as one or verified.

---

## How to use this index

1. **Find the primary source first.** Before any recommendation about a library, a framework, or a runtime, locate it here and read the relevant section at the version the project uses. This is Tier 1 in `RULEBOOK/PROBLEM-SOLVING.md` §3.
2. **Check the version.** `latest` is not the project's version. If the repository pins an older major, read that major's documentation — most projects keep a version selector. A behaviour described only in `latest` is an assumption until verified.
3. **Treat third-party summaries as leads only.** A blog post, a Stack Overflow answer, or an AI-generated summary tells you where to look. It is never the conclusion. When the summary and the primary source disagree, the primary source wins; when the primary source and the running code disagree, the running code is the truth — reproduce it (`RULEBOOK/PROBLEM-SOLVING.md` §3).
4. **Read the primary source for anything consequential.** A summary that agrees with your plan is not evidence (`RULEBOOK/PROBLEM-SOLVING.md` §3, rules for sources).
5. **Cite the version in the handoff** when a recommendation depends on version-specific behaviour.

**This index is a starting point, not exhaustive.** It covers the technologies this repository's skills address. A library not listed here still has a primary source — its own documentation and its source code at the pinned version — and the tiers in `RULEBOOK/PROBLEM-SOLVING.md` §3 apply to it identically.

## Languages

| Language | Primary source | Owned by |
|---|---|---|
| TypeScript | https://www.typescriptlang.org/docs/ | `skills/typescript-engineering/`, `skills/frontend/references/typescript.md` |
| JavaScript | https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide | `skills/javascript-engineering/` |
| Python | https://docs.python.org/3/ | `skills/python-engineering/` |
| Rust | https://doc.rust-lang.org/book/ | `skills/rust-engineering/` |
| Dart | https://dart.dev/guides | `skills/dart-engineering/` |
| Solidity | https://docs.soliditylang.org/ | `skills/solidity-engineering/` |
| Go | https://go.dev/doc/ | **No skill in this repository** — see the note below |
| Kotlin | https://kotlinlang.org/docs/home.html | **No skill in this repository** — see the note below |

**Note on Go and Kotlin:** these are listed for reference completeness only. **No Go or Kotlin skill currently exists in this repository.** The AOS rule is *do not create shallow language skills just to increase the number of directories* — a skill is created when the work demands its depth, not to make the directory listing longer. When a task requires Go or Kotlin, load the primary source above directly, together with the applicable RULEBOOK documents, rather than expecting a skill.

## Frontend and mobile

| Technology | Primary source | Notes |
|---|---|---|
| React | https://react.dev/ | The current documentation; reactjs.org and older guides are superseded. Verify against the major version in `package.json`. |
| Next.js | https://nextjs.org/docs | Version-sensitive — App Router vs Pages Router is a major-version distinction. Check the lockfile before assuming a routing model. |
| React Native | https://reactnative.dev/docs/getting-started | The New Architecture and Hermes are current defaults and change available APIs. |
| Expo | https://docs.expo.dev/ | Version-sensitive: SDK version determines the React Native and Expo modules versions. `skills/mobile-development/references/expo.md` cross-references it. |
| Flutter | https://docs.flutter.dev/ | `skills/mobile-development/references/flutter.md` cross-references it; `skills/dart-engineering/` is the language underneath. |
| Tailwind CSS | https://tailwindcss.com/docs | v3 vs v4 changed configuration and candidate syntax significantly. Version matters here. |
| Radix UI | https://www.radix-ui.com/primitives/docs/overview/introduction | Unstyled primitives; `skills/frontend/references/component-architecture.md`. |

## Backend and databases

| Technology | Primary source | Notes |
|---|---|---|
| Node.js | https://nodejs.org/docs/latest/api/ | Match the documented version to the runtime the deployment actually runs. |
| NestJS | https://docs.nestjs.com/ | Its decorator/DI model is substantial; verify against the major version. |
| Fastify | https://fastify.dev/docs/latest/ | Plugin encapsulation and schema validation are the load-bearing parts. |
| FastAPI | https://fastapi.tiangolo.com/ | Pydantic version pairing matters for schema validation behaviour. |
| Django | https://docs.djangoproject.com/ | Version-specific: check the LTS line in use, not `latest`. |
| PostgreSQL | https://www.postgresql.org/docs/current/ | Use the version's own docs; `current` describes current. `skills/database-engineering/references/postgresql.md` cross-references it. |
| Supabase | https://supabase.com/docs/ | |
| Prisma | https://www.prisma.io/docs | `skills/database-engineering/references/orm-patterns.md` cross-references it. |
| Drizzle | https://orm.drizzle.team/docs/overview | Same cross-reference. |

## Blockchain

| Technology | Primary source | Owned by |
|---|---|---|
| Solana | https://solana.com/docs | `skills/blockchain/references/solana.md` |
| Anchor | https://www.anchor-lang.com/docs | `skills/blockchain/references/anchor.md` |
| Ethereum | https://ethereum.org/developers/docs/ | `skills/solidity-engineering/` |
| OpenZeppelin | https://docs.openzeppelin.com/contracts/ | Version-pinned against the installed package. `skills/solidity-engineering/references/core.md`. |

The Solidity-specific sources — the language documentation and the security considerations page — are listed in `skills/solidity-engineering/references/core.md` and are the first stop for any EVM work. Gas schedules and EVM semantics are hard-fork dependent; verify against the fork the target network runs.

## 3D and animation

| Technology | Primary source |
|---|---|
| Three.js | https://threejs.org/docs/ |
| React Three Fiber | https://r3f.docs.pmnd.rs/ |
| GSAP | https://gsap.com/docs/ |
| Anime.js | https://animejs.com/documentation/ |
| Motion | https://motion.dev/ |
| Lottie | https://airbnb.io/lottie/ |

Animation-library selection — which of these a project should even load — is not a documentation question. See `skills/product-engineering/references/technology-selection.md` §4 and `skills/animations/`.

## Testing and quality

| Resource | Primary source |
|---|---|
| Playwright | https://playwright.dev/docs/intro |
| Vitest | https://vitest.dev/guide/ |
| Jest | https://jestjs.io/docs/getting-started |
| Testing Library | https://testing-library.com/docs/ |
| OWASP | https://owasp.org/ |
| Web Accessibility Initiative | https://www.w3.org/WAI/ |
| Web Performance | https://web.dev/ |

## Architecture and standards

| Standard | Primary source |
|---|---|
| OpenAPI | https://spec.openapis.org/oas/latest.html |
| HTTP Semantics (RFC 9110) | https://www.rfc-editor.org/rfc/rfc9110 |
| OWASP API Security | https://owasp.org/www-project-api-security/ |

`skills/backend/references/api-design.md` applies HTTP semantics to API design; a standards citation is not a substitute for reading it.

## How this index relates to the rest of the repository

| Document | Relationship |
|---|---|
| `RULEBOOK/PROBLEM-SOLVING.md` | §3 the source hierarchy this index implements; §5 facts vs assumptions. |
| `RULEBOOK/CODE-QUALITY.md` | §6 dependency discipline, §7 where language standards live. |
| `RULEBOOK/SECURITY.md` | §13 dependency and supply-chain expectations. |
| `skills/product-engineering/references/technology-selection.md` | The selection matrix; this index is where its "technologies to evaluate" rows are verified. |
| `skills/*/references/core.md` | Each skill's core document lists the sources specific to its domain. |

## Failure modes

- **Using `latest` documentation for a pinned older major.** The commonest source of a confidently wrong recommendation.
- **A Stack Overflow answer cited as the authority.** Tier 4. It is a lead.
- **An AI-generated summary used as a source.** Tier 4, and frequently wrong.
- **An API, a flag, or a version behaviour asserted from memory.** CORE §6.2 prohibits inventing an API. Verify or label it as unverified.
- **A blog post treated as a spec.** Tier 3.
- **A changelog skimmed for a breaking change** on a major upgrade without running the suite (`RULEBOOK/CODE-QUALITY.md` §6).
- **A Go or Kotlin skill expected to exist.** None does. Load the primary source directly plus the applicable RULEBOOK documents.
- **A version-sensitive behaviour stated as universal** — routing models, configuration formats, and API surfaces that changed across majors (`RULEBOOK/PROBLEM-SOLVING.md` §5).