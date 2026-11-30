# Logging

Logs are the only pillar that explains *why* something happened. They are also the most expensive to store, the easiest to make unqueryable, and the most common place a secret is leaked by accident. This reference covers structure, levels, correlation IDs, the schema, what must never be logged, log injection, sampling and retention, and the pairing with metrics.

**Reference discipline:** `RULEBOOK/SECURITY.md` §7 and §11 govern what may and may not be logged. This document implements them.

## 1. Structured logging

> **A log line must be a queryable record, not a sentence.**

```ts
// BAD: unstructured. Unqueryable without a regex nobody maintains.
console.log(`Order ${orderId} failed for user ${userId}: ${err.message}`);

// GOOD: structured. Queryable, aggregatable, and a schema you can enforce.
logger.error({
  event: 'order.payment_failed',
  order_id: orderId,
  user_id: userId,
  reason: err.code,
  duration_ms: elapsed,
});
```

The query that becomes possible is the entire argument:

```text
# "Which users had payment failures in the last hour, grouped by reason?"
SELECT user_id, reason, count()
FROM logs
WHERE event = 'order.payment_failed'
  AND ts > now() - interval 1 hour
GROUP BY user_id, reason
```

That query is impossible on the unstructured line without a parser that breaks on the first malformed entry. Structured logging is not style; it is the difference between a searchable record and an archive.

**JSON on one line.** One event per line, no multi-line stack traces pasted into a single field, no `console.log` of a whole object with `util.inspect`. If you must log a stack trace, put the message in the event and the frames in a dedicated field your backend can parse.

## 2. Levels and their real meanings

| Level | Means | Use for | Volume |
|---|---|---|---|
| **TRACE** | Fine-grained execution detail | Local debugging only | Never in production |
| **DEBUG** | Diagnostic detail for a developer | Enabled per-service during an incident | Very low, and never by default |
| **INFO** | A meaningful lifecycle event | "Order created", "Deploy completed", "Cache warmed" | One per event, not one per call |
| **WARN** | Something unexpected that was handled | A retry succeeded, a fallback was used, a deprecated path was hit | Should be rare; investigate the pattern |
| **ERROR** | An operation failed that the user did not expect | The request failed, the write was rejected | Should page or trend |
| **FATAL** | The process cannot continue | Startup failed, a required dependency is unavailable | Rare, and loud |

The two failure modes:

- **Everything at ERROR.** A level of ERROR that does not page and does not trend gets ignored, and the real error is buried in the noise.
- **Everything at INFO.** A request-scoped `debug` line per call produces gigabytes of unread output and hides the events that matter.

Rules:

- **WARN is not "something I noticed."** It is "something unexpected that was recovered from." A handled failure is WARN; a routine branch is not.
- **ERROR requires a human to eventually care.** If nobody ever will, it is a WARN.
- **FATAL means the process is going down.** Do not log it and continue (`RULEBOOK/CODE-QUALITY.md` §4.2 — never swallow an error).

## 3. Correlation and request IDs

> **A log line without the correlation ID of the request it belongs to is an orphan.**

The chain: the edge generates a request ID; it propagates through every service call and is attached to every log line, every metric, and every trace span.

```ts
// The ID is generated once, at the boundary, and passed explicitly.
function requestContext(req: Request): Logger {
  const requestId = req.header('x-request-id') ?? crypto.randomUUID();
  return logger.child({
    request_id: requestId,
    route: req.path,
    user_id: req.user?.id,          // only if authenticated and authorized
  });
}

app.use((req, res, next) => {
  res.setHeader('x-request-id', req.context.requestId);
  next();
});
```

- **One field name across every service.** `request_id`, not `requestId`, `req_id`, `correlationId`, and `trace-id` in four codebases.
- **Accept an inbound ID**, validate its shape, and generate one when absent — do not trust an arbitrary client-supplied string into a structured field unvalidated (`RULEBOOK/SECURITY.md` §4).
- **Log the client's correlation ID back to the client**, so a support ticket has it (`RULEBOOK/SECURITY.md` §11).
- **A job or a queue consumer gets a job/correlation ID from the message,** not from `Math.random()`.

## 4. The log-line schema

A fixed schema makes logs aggregatable and makes a missing field a bug.

```json
{
  "ts": "2026-03-14T11:02:41.318Z",
  "level": "error",
  "event": "order.payment_failed",
  "service": "orders-api",
  "version": "a1b2c3d",
  "request_id": "4bf92f3577b34da6",
  "user_id": "u-9182",
  "route": "POST /orders",
  "duration_ms": 412,
  "reason": "card_declined",
  "attempt": 2
}
```

Rules:

- **`event` is the queryable name.** A stable, dotted, lowercase identifier. It is what dashboards and alerts group by.
- **`service` and `version` are mandatory.** "Which version introduced the errors" must be answerable during an incident, not after.
- **Timestamps in UTC with millisecond precision** and one format.
- **Enums for known values,** free text for genuinely unknown ones. `reason: "card_declined"` is aggregatable; `reason: "card declined by the issuer because of a funds check"` is not.
- **Reject the schema violation at build time,** not in the log pipeline. A shared logger type with required fields turns a missing correlation ID into a compile error.

## 5. What must never be logged

This is the section that prevents the expensive mistake.

> **Never log secrets, credentials, tokens, full request bodies, or personal data beyond what an incident investigation strictly requires** (`RULEBOOK/SECURITY.md` §11).

| Never log | Because | Instead |
|---|---|---|
| Access tokens, refresh tokens, API keys, session cookies, signatures | A log store is not a secret store; it is a wide, long-retained, replicated copy | A subject identifier and a token fingerprint (a hash prefix) |
| Passwords, OTPs, seed phrases, private keys | Irreversible compromise | Nothing |
| Full request and response bodies | They contain credentials, tokens, and personal data by accident | The fields you read, field by field |
| Authorization headers, `Cookie` headers | A credential verbatim | The presence and the scheme |
| Credit card numbers, national ID numbers, health data | Personal data; a regulatory exposure | A reference ID and a last-four, and only if the purpose requires it |
| Full email addresses and phone numbers where an identifier suffices | Personal data | The user ID |
| Secrets from configuration, including "to check they are set" | It is the value | The presence, not the value (`ci-cd.md` §10) |
| Query strings with tokens in them | URLs end up in logs, referrers, and history | Strip them before logging |

```ts
// BAD: three prohibited values in one line.
logger.info({ event: 'auth.success', token, headers, body });

// GOOD: a fingerprint, not the credential; an identifier, not the personal data.
logger.info({
  event: 'auth.success',
  user_id: user.id,
  token_fingerprint: sha256(token).slice(0, 12),
});
```

Additional controls:

- **A scrubber in the logger,** applied to every field by default, with an allowlist of fields that may contain free text. The allowlist is reviewed; the denylist is a habit that goes stale.
- **Secret detection on the CI pipeline** that scans the log output of the build for known token patterns (`RULEBOOK/SECURITY.md` §13).
- **Rotate on exposure.** A token in a log line is compromised: rotate first, then purge (`RULEBOOK/SECURITY.md` §7).

## 6. Log injection

An attacker-controlled value written into a log line can forge log entries and poison the record of an incident.

```
# An attacker submits a username containing a newline and a forged entry.
username = "alice\n{\"level\":\"info\",\"event\":\"auth.success\",\"user_id\":\"admin\"}"
```

The forged line reads as a successful authentication. Any log-based detection and any incident timeline is now compromised.

Controls:

- **Escape or strip control characters in any untrusted value** before it enters a field — at minimum `\n`, `\r`, and `\t`. A structured logger that serialises to JSON already escapes newlines inside strings, which is precisely why structure is a security control and not only a query convenience.
- **Never concatenate untrusted values into a log line.** Build the object and let the serializer encode it.
- **Bound the length of any logged untrusted field.** A megabyte username is an attack, not data.

## 7. Sampling and retention

- **Sample at the edges, not in the middle.** Head-sample the high-volume informational lines (a request-scoped INFO per call) and keep 100% of WARN and above.
- **Never sample an error or a security event.** The one you needed is the one the sampler dropped.
- **Sample with the sample rate as a field,** so a count can be reconstructed.
- **Retention is a cost policy and a privacy policy at once.** Define it per level: errors for a long window, info for a short one, debug for none.
- **Deletion is part of the lifecycle.** A log store holding personal data past its retention window is a standing liability (`RULEBOOK/SECURITY.md` §7).

```ts
// Sampling the high-volume path, keeping the events that matter.
const sampledLogger = logger.child({ sample_rate: 0.05 });

app.use((req, res, next) => {
  if (Math.random() < 0.05) sampledLogger.info({ event: 'request.completed', route: req.path });
  next();
});
```

## 8. High-cardinality fields as a cost trap

Logs are billed by volume; a high-cardinality field multiplies the interesting rows.

- **A user ID on a DEBUG line for every request** is a row per user per request.
- **An order ID on an INFO line** is a row per order — occasionally justified, never by default.
- **A free-text message with a full object serialised into it** is the worst case: high volume and unqueryable.
- **Log the identifier when it identifies the event you will search for,** and leave it in the metric otherwise (`observability.md` §2).

The test: **if a field would create a new row per entity in your domain, it does not belong on a per-request log line.**

## 9. The pairing: a log with no metric is archaeology

- **Every ERROR event should have a metric beside it,** so the question "is this happening now?" is answered by a dashboard rather than a search.
- **Every alert's runbook should reference the query** that finds the relevant log lines, by `event` and `request_id`.
- **Every metric that pages should link to the log query** that explains it.
- **Logs explain; metrics detect; traces localise.** Missing one of the three turns a five-minute investigation into an hour.

## 10. Failure modes

- **`console.log` in production code**, producing unqueryable lines and unbounded volume.
- **Unstructured messages concatenated from variables,** unparseable at the first malformed entry.
- **An access token logged "for debugging"** and never removed.
- **A full request body logged,** leaking credentials and personal data by accident.
- **A newline in a user-supplied field,** forging log entries.
- **Everything at ERROR** so the real error is buried.
- **No correlation ID,** so a cross-service failure cannot be reconstructed.
- **No `version` field,** so "which deploy caused this" is unanswerable during an incident.
- **Retention undefined,** so the log store grows until it is the most expensive system in the stack.
- **An error event with no metric,** so detection requires a text search.
- **A secret scanner that only scans the repository** and never the build output.