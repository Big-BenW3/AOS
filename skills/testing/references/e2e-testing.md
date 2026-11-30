# End-to-End Testing

An end-to-end test drives the running system the way a user does: through the real interface, against the real services, and asserts that a critical path completes.

This document is the **strategy** layer — which paths earn a test, how to seed state, how to handle flakiness, and what the suite owes CI. The **technique** layer — Playwright's API, responsive profiles, state coverage, and the screenshot evidence contract — lives in `playwright.md` and is not repeated here. Read both; neither substitutes for the other.

## What an e2e test is for, and what it cannot prove

| An e2e test proves | An e2e test cannot prove |
|---|---|
| The critical path is completable through the running system | The logic is correct for every input |
| The wiring is right — routing, auth, environment, build output | The failure modes of a unit (`unit-testing.md`) |
| The seam holds under a real browser and real network | The contract between two services (`integration-testing.md`) |
| A user with a real browser, real timing, real viewport can finish | The behaviour at an untested width or device |
| That the deployment actually works | That the code is maintainable, or that the design is right |

The value is concentrated in the second column of the first: **things only the whole system can produce.** A misconfigured environment variable, a build output missing an asset, a route that shadows another, an auth flow that works in isolation and not in sequence. These are found at this layer and nowhere else.

They are also found *inconsistently* at this layer, which is why the layer is capped. An e2e test is the most expensive evidence you will ever collect, and it is the least reliable to collect it.

## Critical-path selection: few, and valuable

The selection rule is a consequence judgement: **test the path whose failure costs the most.**

For each candidate path, ask: if this silently broke tonight, how long until a user noticed, and what would it cost them? The answer ranks the paths.

```ts
// Priority 1 — money moves. Never optional, always in the gating suite.
test("a signed-in user can complete a payment with a saved card", async ({ page }) => { /* ... */ });

// Priority 2 — the account's integrity depends on it.
test("a new user can register, verify their email, and reach the dashboard", async ({ page }) => { /* ... */ });

// Priority 3 — the primary read path.
test("the dashboard renders the user's actual projects from the API", async ({ page }) => { /* ... */ });
```

What does *not* earn an e2e test:

- **Every feature.** Three to fifteen tests is the healthy band for most applications. A suite of two hundred e2e tests is a suite nobody waits for.
- **Every variant of a path.** Parameterise the data through the same steps, or cover the variants at unit and integration layers.
- **Every edge case.** Edge cases live below this layer, where they run in milliseconds instead of minutes.
- **The presentation of a component.** That is a component test; a browser adds cost and no information.
- **Anything you can assert more cheaply.** If a unit test can catch it, the e2e test is paying a minute to catch a bug a millisecond could have caught.

## The setup and seeded-state problem

An e2e test must start from a known state. That requirement is where most of the layer's difficulty and most of its flakiness comes from.

- **Seed through the API, not through the UI.** A setup flow driven through the interface is a second, slower, and more fragile test inside your test. If the seeding breaks, you want to know that the seeding broke, not that the feature did.
- **Seed a distinct state per test.** A shared fixture mutated by one test is an order-dependence bug waiting to appear. Namespace the data with the test's identifier.
- **Never assert on data you did not create.** A query that returns "the first project" depends on what else the environment holds. Create the project, assert on *that* project.
- **Reset between tests** by tearing down the seed, or by running against a disposable environment. A suite that accumulates state diverges from itself.
- **Test the empty state too** — it is the most commonly broken and least commonly tested state, and at this layer it is discovered by a real user (`playwright.md` §4).

```ts
test.beforeEach(async ({ page, request }) => {
  // Seed through the API: fast, deterministic, and its failure is diagnosable.
  const fixture = await request.post("/api/test-fixtures", {
    data: { tag: test.info().title, projects: 3 },
  });
  test.info().annotations.push({ type: "fixture", description: JSON.stringify(fixture) });
});
```

## Flakiness, and fixing the cause

A flaky test is a test that lies. It fails sometimes, which means it is reporting a race, a timing assumption, or a missing wait — and it will fail in production in the way you removed from CI.

**Fix the cause. The classic wrong fix is an arbitrary wait.**

```ts
// Wrong: an arbitrary sleep. Fails in CI when the machine is loaded, passes
// locally. It is also the reason nobody trusts the suite.
await page.waitForTimeout(2000);
await expect(page.getByRole("table")).toContainText("Payment received");

// Right: assert on the condition itself, with the framework's waiting.
await expect(page.getByRole("table")).toContainText("Payment received");
```

Playwright auto-waits for elements and actions, so an explicit `waitForTimeout` is almost always a signal that the assertion was written against the wrong condition. `playwright.md` §7 states the rule; the reasoning is that a sleep is a *guess about how long something takes*, and a guess is wrong whenever the machine is slower than the guess.

The causes, in descending order of frequency:

| Cause | The fix |
|---|---|
| An arbitrary wait | Assert on the condition, not on elapsed time |
| A race with a background job or a real-time event | Wait for the observable outcome, not for the job to start |
| Shared state with another test | Namespace the fixture; reset between tests |
| A dependency's rate limit or latency | Retry the *operation*, not the assertion; use a seeded dependency |
| An order-dependent assertion on a list | Assert on the item you created, not on position |
| A responsive assumption | Set the viewport explicitly (`playwright.md` §2) |

Retries in CI are a **detection mechanism, not a fix**. If a test needs a retry to pass, the retry budget is spent measuring the flake, and the cause is still there. When a retry succeeds, the run should raise the flake so it gets fixed — a green-with-retry run is a run that passed by luck.

## The CI contract

The suite CI runs is the suite that gates delivery. That makes the contract specific:

- **Run the same command locally and in CI.** A suite that only runs one way is not gating anything.
- **Gate the fast layers; run the slow layers on schedule or on a gate.** Unit tests on every push, integration tests on every merge, e2e on merge and on demand (`devops-infrastructure/references/ci-cd.md`).
- **Publish the artifacts.** Traces, videos, and screenshots for the failures — an e2e failure without a trace is an investigation with no evidence.
- **Report actual results.** `RULEBOOK/DELIVERY-STANDARDS.md` §2.2: what you ran and what it printed. "CI is green" is a claim; "42 passed, 0 failed, 1 flaked" is a result.
- **A red e2e suite blocks the merge.** An e2e test that fails for a reason nobody understands is either a real defect or a defect in the test. Both are merge-blocking until one is established.

## Test data management

Data is the layer's hardest operational problem, because it is real, it persists, and it has a lifecycle.

- **Generate identities per run.** A fixed user with a fixed password breaks the moment two CI jobs run concurrently.
- **Create, assert, destroy.** Every test owns its data and disposes of it at the end. A suite that leaks data diverges from itself after the first run.
- **Use seeded, deterministic values** where the assertion depends on them; use generated values where uniqueness does.
- **Never use production data.** If a fixture contains real user data, it is now real user data in a repository and a log (`RULEBOOK/SECURITY.md` §8).
- **Never put secrets in fixtures.** `SECURITY.md` §7 — a committed secret is a compromised secret, and the fixture is the commonest place it leaks.

## Cross-browser and cross-device scope

Cross-browser testing is a *scope* decision, and it must be an explicit one, not an accident of what happens to be configured.

- **Run the critical paths on every engine the product supports** — a signing flow that works in Chromium and not in WebKit is a defect that ships if the second browser was never run.
- **Use responsive profiles, not a single viewport** (`playwright.md` §2). One viewport is not verification.
- **Emulate mobile where a real device is unavailable**, and state in the handoff that it was emulated. Emulation verifies layout and interaction; it does not verify real device performance, real touch behaviour, or real wallet handoff. Those need hardware (`mobile-development/`, and for blockchain, `wallet-integration.md` §"Popup, extension, and deep-link contexts").
- **Do not run the whole suite on every browser.** Run the critical paths on all of them and the rest on the primary engine.

## Authentication in tests

Auth is the commonest source of e2e slowness and flakiness, because the login flow is a real flow with real timing.

- **Use a fast path that bypasses the login UI** — a generated session injected as a cookie, or a test-only endpoint that issues a real, valid session. This is not "bypassing authentication"; it is *avoiding testing the authentication flow in every test that is not about authentication*.
- **Test the authentication flow itself, separately and thoroughly.** Login, error, session expiry, logout, and the wallet-based path (`wallet-integration.md`) each earn their own test. They are critical paths.
- **Each role gets its own path.** An anonymous user, an authenticated user, and an admin see different applications, and a critical path for one is not a critical path for the other.
- **Never bypass authorization.** The session is real, the permissions are real, and the negative path must actually be refused (`RULEBOOK/SECURITY.md` §16).

```ts
// A real session, issued through a test-only path, injected as a real cookie.
async function signInAs(page: Page, role: "member" | "admin") {
  const { session } = await api.post("/api/test-fixtures/session", { data: { role } });
  await page.context().addCookies([{
    name: "session", value: session.token, httpOnly: true, secure: true, sameSite: "Lax",
  }]);
}
```

## What an e2e suite is not

> **An e2e suite is not a substitute for unit or integration coverage.**

It cannot be: it is too slow to run enough cases, too flaky to trust the negatives, and too coarse to isolate a defect. A project whose only tests are e2e tests has a suite that runs for an hour and reports "the dashboard is broken" — which is a symptom, not a diagnosis.

The distribution belongs to the layers below this one. `test-strategy.md` sets the target; the short version is: **most tests are unit tests, a meaningful minority are integration tests, and a handful are e2e tests.** If your suite is not that shape, the e2e layer is being asked to do work it cannot do.

## Failure modes

- **A suite of hundreds of e2e tests.** Nobody waits for it; it gets skipped, and skipped suites are indistinguishable from absent ones.
- **An arbitrary wait.** Fails in CI and passes locally, in rotation.
- **A seeding flow driven through the UI.** A second, slower, more fragile test inside your test.
- **An assertion on "the first row".** Depends on what else the environment holds.
- **A retry used as a fix.** The cause is still there and it will fail in production.
- **A suite that runs only one way.** It gates nothing.
- **Emulated mobile reported as device-tested.** Layout verified; performance, touch, and wallet handoff not.
- **The login flow driven in every test.** The layer's slowest, flakiest steps repeated for no information.
- **Authorization bypassed in the name of test speed.** The session must be real.
- **Production data in a fixture.** Real data in a repository and a log.
- **An e2e failure with no trace.** An investigation with no evidence.
- **This layer standing in for the layers below.** A long suite that reports symptoms instead of diagnoses.