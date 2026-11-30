# Integration Testing

An integration test verifies that two or more components **agree across a real seam**: a module and a database, a service and a queue, your code and a third-party API, your contract and a real token program.

The label matters less than the value. What matters is that a boundary is crossed for real, and that the crossing is what the test is about. The unit-test rules (`unit-testing.md`) — behaviour over implementation, doubles ordered from fake to mock, determinism — carry over unchanged; this layer adds real dependencies, real persistence, and real cost.

## What an integration test is for

Unit tests verify that each unit is correct in isolation. They cannot verify that the units agree with each other, because agreement is not a property of either unit — it is a property of the seam between them.

An integration test exists to catch exactly these, none of which any unit test can find:

| Class of defect | Why a unit test misses it |
|---|---|
| Contract mismatch | Your unit tests faked the dependency's signature; the real one differs |
| Serialisation / schema drift | Your unit tests passed domain objects, not wire format |
| Query and transaction semantics | Your unit tests used an in-memory map, not a database |
| Migration and constraint behaviour | Your unit tests never ran the DDL |
| Configuration and wiring | Your unit tests built the object graph by hand |
| Error-mode behaviour | The dependency fails in a way your fake did not model |
| Ordering and concurrency | Your unit tests were serial and single-threaded |

Write the test when the *risk* is at the seam. That is the whole selection rule. If a bug in this boundary would be found by a unit test, write the unit test; if it could only be found here, write this.

## Real dependency where it is cheap, fake where it is not

The decision is a cost judgement, and it must be an explicit one:

**Use a real dependency when** the risk is in the interaction with *that specific system's actual behaviour* — SQL semantics, constraint violations, transaction isolation, a third-party API's response shape, version-specific quirks. A fake of Postgres tests your opinion of Postgres.

**Use a fake when** the dependency is slow, rate-limited, non-deterministic, or paid per call, and the risk is in *your* logic rather than in the dependency's behaviour. A fake of a payment provider is correct for testing your retry logic; a real call is correct for verifying the request your provider actually accepts.

**Use a local substitute where one exists.** Postgres in a container is a real Postgres. A fake of Postgres is not, and it will diverge from Postgres in exactly the ways you are testing for.

Never let "we do not have the credentials" quietly become "we test the fake forever." If a dependency is faked, record it in the handoff under what was not verified (`RULEBOOK/DELIVERY-STANDARDS.md` §2.2, §3.1).

## The database fixture problem

The database is the shared mutable state that makes integration tests non-deterministic. Three approaches, and the trade-offs are real:

| Approach | How | Cost | Fails when |
|---|---|---|---|
| **Per-test transaction rollback** | Open a transaction, run the test, roll back | Fastest, no teardown | The code under test opens its own connection/transaction — it cannot see the fixture |
| **Truncate between tests** | `TRUNCATE ... RESTART IDENTITY CASCADE` in `beforeEach` | Slower, but robust to connection boundaries | The schema has sequences or triggers that restart semantics miss |
| **Rebuild per test** | Fresh schema, or a fresh container | Slowest, fullest isolation | The suite grows to the point where the rebuild dominates |

**Prefer transaction rollback when the code under test participates in the caller's transaction.** It is dramatically faster and leaves no residue. When it does not — when the code opens its own connection — fall back to truncation, and be explicit about it rather than discovering it.

```ts
// Truncation strategy: deterministic, boundary-agnostic, and honest about cost.
beforeEach(async () => {
  await db.query("TRUNCATE TABLE orders, order_items, payments RESTART IDENTITY CASCADE");
});

afterAll(async () => {
  await db.end();
});
```

Two rules that apply to all three:

1. **Assert against the state you set up.** Insert a row with a known ID, then query by that ID. A query that returns "some row" proves nothing about your filter.
2. **Test the isolation level you actually use.** A test that passes at `READ COMMITTED` may fail at `REPEATABLE READ`, and your production setting is the one that matters (`skills/database-engineering/references/transactions.md`).

## The API contract test

An API's contract is its promise to its callers, and a contract test is the test that asserts the promise rather than the implementation.

Contract testing has two directions, and they are different tests:

- **Provider-driven.** The provider (your API) runs a suite that asserts its own responses match the published contract. This catches a change that breaks a consumer before the consumer does.
- **Consumer-driven.** The consumer records what it needs from the provider and the provider runs that recording as its own test. This is what pact-style tooling automates.

For most projects, the provider-driven version is enough, and the shape is simple: **serialise a real request, assert on the real response's status, headers, and body — including the failure cases.**

```ts
it("returns 404, not 403, for an invoice belonging to another user", async () => {
  // Arrange: the invoice exists, and belongs to someone else.
  const other = await seed({ invoice: { userId: userId("u2") } });

  const res = await api.invoke("GET", `/api/invoices/${other.id}`, {
    headers: { cookie: await sessionFor(userId("u1")) },
  });

  // Assert the contract: status AND shape. A 403 here is a different contract
  // and discloses that the resource exists (SECURITY §11).
  expect(res.status).toBe(404);
  expect(res.body).toEqual({ error: "Not found" });     // explicit fields, no extras
});
```

The contract test is where `RULEBOOK/SECURITY.md` §16's negative-path requirement is actually exercised: an unauthorised request, actually sent, actually refused.

## Testcontainers and equivalents

A container gives you the real dependency with real version and real semantics, reproducibly.

```ts
import { PostgreSqlContainer } from "@testcontainers/postgresql";

// Started once per suite, not per test — the cost is the downside of this layer.
let container: StartedPostgreSqlContainer;

beforeAll(async () => {
  container = await new PostgreSqlContainer("postgres:16-alpine").start();
  process.env.DATABASE_URL = container.getConnectionUri();
  await migrate(process.env.DATABASE_URL);
}, 120_000);

afterAll(async () => {
  await container.stop();
});
```

Rules:

- **Pin the image tag** to the version production runs. `postgres:latest` in CI is a different database than production.
- **Start once per suite, reset per test.** A container per test is a restart cost multiplied by the suite size.
- **Docker must be available** in the environment that runs the tests. If CI cannot run containers, that is an integration-test coverage gap to declare in the handoff, not a reason to fake the database permanently.
- Where containers are unavailable, the equivalents are a local emulator (a dev binary, an in-memory implementation with real semantics), or a disposable schema on a shared instance. Say which one you used.

On-chain equivalents: a local validator (`solana-test-validator` or a program-test harness), an EVM in-process chain (`anvil`, or Hardhat's in-process network), and fork tests against a real archive node (`solidity-engineering/references/testing-and-fuzzing.md`, "Fork testing"). The same rules apply — real binary, pinned version, started once per suite.

## Migration testing

A migration is a change to the database that runs once, against real data, with no rollback in the general case. It belongs in the top consequence tier of `RULEBOOK/DELIVERY-STANDARDS.md` §1: **full suite, negative paths, security review, logs inspected, rollback confirmed.**

The test is not "the migration ran." It is:

1. **Forward against a realistic dataset** — with the rows that are actually in production: nulls, duplicates, the row at the boundary, the legacy encoding, the orphan.
2. **The reverse path executed**, not merely written. A down-migration that has never run is a down-migration that does not work.
3. **The application against the new schema**, so the query paths that the migration changed are exercised by the code that uses them.
4. **Timing and row counts, recorded as evidence** — `DELIVERY-STANDARDS.md` §5's table for a Migration names exactly this: forward and reverse both executed, with timing and verification of the data.

```ts
it("migrates legacy rows without losing or duplicating any", async () => {
  const before = await legacyDb.count("orders");
  const applied = await migrate.up(legacyDb);
  const after = await db.count("orders");

  expect(after).toBe(before);                                  // nothing lost, nothing gained
  expect(await db.count("orders WHERE migrated_from IS NULL")).toBe(0);   // nothing skipped
});
```

Record the forward and reverse outputs verbatim in the handoff. An estimated row count is a fabricated one (`DELIVERY-STANDARDS.md` §2.3).

## The unit/integration boundary, and why the label matters less than the value

The boundary is a judgement, and reasonable people draw it differently. The productive version of the question is not "is this unit or integration?" but two others:

1. **What seam is this test crossing?** If none, it is a unit test regardless of what it is called.
2. **What could this test catch that a cheaper test could not?** If nothing, write the cheaper test.

A test that exercises a pure function through a public entry point is a unit test even if it lives in `tests/integration/`. A test that inserts into a real database and asserts one row is an integration test even if it lives in `tests/unit/`. **File location is not a layer.**

What the label *does* govern is cost: unit tests run on every change and in parallel; integration tests run on a slower schedule and are capped in number (`test-strategy.md`, the cost discipline). Getting the label right is how you get the scheduling right.

## Cost discipline

Integration tests are slow because they start processes, open connections, and write to disk. A suite of 2000 of them will not run in a reasonable pre-commit loop and will get skipped in practice, which is worse than not having them.

- **Fewer, meatier tests.** One integration test that crosses a seam and asserts the outcome beats five that each assert a field.
- **Never assert what a unit test already asserts.** Here, assert that the *seam* holds — the serialisation matched, the constraint fired, the transaction rolled back.
- **Keep the suite green in under a few minutes**, and put anything slower behind an explicit, separate gate (`devops-infrastructure/references/ci-cd.md`).
- **Run them in parallel** where the framework and the fixtures allow it. Shared database state is the usual reason they cannot be.
- **Profile the suite occasionally.** The slowest 10% is usually one `beforeAll` that starts a container nobody needs.

## Failure modes

- **A fake of Postgres.** Tests your opinion of Postgres; the divergence is where your bugs are.
- **`postgres:latest` in CI.** A different database than production, silently.
- **A test that inserts a row and asserts nothing about the row.** It proves the insert did not throw.
- **A truncation strategy applied to a code path that uses its own connection.** Fixtures invisible to the code under test.
- **A migration whose reverse path was never executed.** "Rollback confirmed" is a claim, and §2.3 forbids it.
- **A contract test that only covers the happy status.** The failure status *is* the contract.
- **A container per test.** A restart cost multiplied by the suite size.
- **An integration suite that asserts implementation detail.** Breaks on the refactor it exists to enable, just like a unit test.
- **A faked dependency with no note in the handoff.** The gap is invisible until production.
- **A suite that takes twenty minutes.** It will be skipped, and skipped suites are indistinguishable from absent ones.