# Observability

Observability is the ability to answer a question about a running system you did not anticipate. If you have to predict the question in advance, you have monitoring, not observability. This reference covers the three pillars, cardinality discipline, the dashboards that matter, alerting on symptoms, SLOs and error budgets, distributed tracing, and the on-call question.

It pairs with `references/logging.md`: a log with no metric is archaeology.

## 1. The three pillars and what each answers

| Pillar | Question | Shape | Answers |
|---|---|---|---|
| **Logs** | "What happened, in sequence?" | Discrete, timestamped events | Why did this specific request fail |
| **Metrics** | "How is the system behaving, in aggregate?" | Numeric samples over time | Is the system degraded right now, and since when |
| **Traces** | "Where did the time go?" | A causal tree across services | Which dependency made this request slow |

The failure of each pillar alone is predictable:

- **Logs alone** are unqueryable at volume and expensive to search. A structured log pipeline with no metric beside it means every anomaly requires a text search.
- **Metrics alone** tell you *that* something changed and nothing about *what*. A latency spike with no trace tells you where to start guessing.
- **Traces alone** are sampled by necessity, so they are always missing the request you most want to see.

```
A user-visible failure is investigated in this order:
  1. Metrics — is it happening, since when, on which version, at what rate?
  2. Traces — where in the call tree did the time go, or the error start?
  3. Logs — what exactly happened, with the correlation ID from the trace.
```

## 2. Cardinality and cost discipline

Cardinality is the number of distinct time series a metric produces. It is the single largest cost driver in any metrics system, and it is almost always accidental.

```promql
# BAD: an unbounded label set. Every user ID and every order ID
# creates a new time series, forever.
http_requests_total{user_id="u-9182", order_id="o-44190", path="/orders"}

# GOOD: bounded labels. The specific IDs belong in a log line and a trace.
http_requests_total{method="POST", route="/orders", status="500"}
```

Rules:

- **Labels are for dimensions you will aggregate by,** not for identifying a single event. A user ID is an identifier, not a dimension.
- **Never put an identifier in a metric label** — a user ID, an order ID, a session ID, a request ID, an email.
- **Bound the cardinality of every label at design time.** If a label can take 100,000 values, it is the wrong label.
- **Drop or aggregate what nobody queries.** A metric with no consumer is a permanent cost with no value (`RULEBOOK/ENGINEERING-PHILOSOPHY.md` §3).
- **Prefer a histogram over a set of counters** for latency, so percentiles are computed rather than averaged away.

## 3. The dashboards that matter

A dashboard is an argument, not a picture. Every panel must answer a question someone actually asks.

| Dashboard | For | Panels |
|---|---|---|
| **Service health (SLO)** | On-call, during an incident | Error budget remaining, request rate, error rate, p50/p99 latency — by version |
| **Throughput and saturation** | Capacity planning | Saturation of the resource that will fail first (connections, CPU, queue depth), not CPU for its own sake |
| **Deployment** | Anyone who just deployed | Error rate by version, latency by version, readiness of every instance |
| **Dependency** | On-call and owners | Error rate and latency for each downstream, with the timeout and retry counts |

**Vanity metrics to delete:** a CPU graph with no adjacent user-visible metric, a "total requests" counter nobody alerts on, an uptime sparkline that only ever says "up."

The rule: **a dashboard that does not serve an SLO or an incident is decoration.** If no one can name the question it answers, delete it.

## 4. Alert on symptoms, not causes

> **A page must describe something a user is experiencing and something the on-call can act on. If it describes neither, it is noise.**

| Symptom alerts (correct) | Cause alerts (usually noise) |
|---|---|
| Error rate > 1% for 3 minutes | CPU > 70% |
| p99 checkout latency > 2 s for 5 minutes | Memory > 80% |
| Zero successful checkouts for 2 minutes | Disk I/O wait elevated |
| The SLO error budget is exhausted at this burn rate | A pod restarted once |

- **A cause alert pages someone for something they cannot fix,** at a moment when nothing is wrong. That is how on-call learns to ignore the pager — and then the real page is ignored too.
- **Every alert needs a runbook entry.** No runbook entry, no alert.
- **Every alert needs an owner** and a review date. An alert nobody has touched in six months is a habit.
- **Prefer a burn-rate alert over a threshold alert.** "We are consuming the 30-day error budget at 10× for one hour" catches a slow bleed that a fixed error-rate threshold misses.

```yaml
# Symptom-based, burn-rate, with the runbook attached.
- alert: HighErrorBurnRate
  expr: |
    (
      sum(rate(http_requests_total{status=~"5.."}[5m]))
      / sum(rate(http_requests_total[5m]))
    ) > 0.01
  for: 3m
  labels:
    severity: page
    service: api
  annotations:
    summary: "Error rate above 1% for 3 minutes on {{ $labels.service }}"
    runbook: "https://runbooks.example.com/error-burn-rate"
```

The failure mode has a name: **alert fatigue.** Its cost is not annoyance; it is that the one alert that mattered is muted by the hundred that did not, and the outage runs longer than it should have.

## 5. SLOs, SLIs, and error budgets

| Term | Definition | Example |
|---|---|---|
| **SLI** | The measured indicator | The proportion of `/checkout` requests served successfully in under 500 ms |
| **SLO** | The target for that indicator | 99.5% of requests, over 28 days |
| **Error budget** | The allowed failure before the SLO is broken | 0.5% of requests, i.e. ~2 hours of full outage per 28 days |

The operational consequence, which is the entire point:

- **Budget remaining → ship.** Deploy, experiment, take the risk.
- **Budget exhausted → stop shipping features** and spend the cycle on reliability.
- **The budget is the shared language** between "ship fast" and "be stable," and it replaces the argument with a number.

Rules:

- **One SLO per user-visible journey,** not per service and not per metric.
- **The SLI must be measured at the user's perspective,** not at the server's. A request that returns 200 in 40 ms after a 3-second client-side failure is not a success.
- **An SLO with no consequence is a slide.** Tie it to a review cadence.
- **Start with one SLO.** A dozen SLOs is a dozen ways to be wrong.

## 6. Distributed tracing and sampling

A trace records the causal path of one request across services. It answers "where did the time go," which no metric can.

```json
{
  "trace_id": "4bf92f3577b34da6a3ce929d0e0e4736",
  "span_id": "00f067aa0ba902b7",
  "parent_span_id": "b7ad6b7169203331",
  "name": "POST /orders",
  "service": "api",
  "duration_ms": 412,
  "status": "error",
  "attributes": { "http.route": "/orders", "order.items": 3 }
}
```

- **Propagate the trace ID from the edge** and log it on every line (`logging.md` §4). Without it, correlated events in two services are two unrelated events.
- **Sample deliberately.** Head-based sampling (the first 5% of traces) is cheap and loses exactly the rare request you want. Tail-based sampling (keep every trace that ended in an error or exceeded a latency threshold) costs more and keeps the interesting ones.**For most systems, head sampling at 5–10% plus 100% error retention is the right starting point.**
- **Do not put high-cardinality attributes on a span** you intend to aggregate; a span attribute with a user ID is a metric label with a user ID (`observability.md` §2).
- **A trace with no logs is a timeline with no content,** and a log with no trace ID is content with no timeline.

## 7. The on-call question

The test that decides whether an observability setup is real:

> **Does the pipeline page someone for something they can act on, at a moment they would want to be paged?**

Answer it honestly, item by item:

| Question | The honest answer if it is failing |
|---|---|
| Is every alert actionable? | Half of them are CPU graphs |
| Does every alert have a runbook? | The runbook says "investigate" |
| Is the SLO defined at the user's perspective? | It is defined at the server's |
| Can the on-call find the failing dependency in under five minutes? | Only by reading logs |
| Is the error budget actually consulted? | It exists in a slide |
| Does a deploy annotate the dashboards? | You have to guess which change caused it |
| Does a rollback show up as a verifiable event? | There is no record |

**A system where the answer is "no" to more than two of these is not observable.** It is a set of graphs that get looked at after the fact.

## 8. Failure modes

- **Metric labels carrying identifiers,** producing unbounded cardinality and an unbounded bill.
- **CPU and memory alerts** that page for causes nobody can act on.
- **A dashboard with no SLO on it.**
- **An alert with no runbook entry.**
- **An SLO defined at the server** rather than at the user.
- **Error budgets never consulted** during a release decision.
- **No trace propagation,** so logs in two services cannot be joined.
- **Head sampling that discards every slow request** because slowness is rare and sampling is uniform.
- **Logs searched manually** because there is no metric to say whether the problem is happening at all.
- **A monitoring stack chosen** before the question it must answer was stated (`core.md` §14).
- **Averaged latency,** hiding the p99 the user actually experiences.