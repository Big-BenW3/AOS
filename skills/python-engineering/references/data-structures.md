# Data Structures

Choose the container by the operations it must support, not by the shape of the literal you happened to start with. "It looked like a list" is not a complexity argument; "I need membership tests on a growing set" is.

## The container table

| Need | Use | Why |
|---|---|---|
| Ordered, indexable, grew-any-size sequence | `list` | O(1) index, O(1) amortized append |
| Fixed-shape heterogeneous record | `tuple` | Immutable, hashable if elements are, unpacks |
| Membership testing, uniqueness, set algebra | `set` | O(1) average membership; O(n) for a list |
| Hashable, immutable membership set | `frozenset` | Usable as a dict key, safe in a constant |
| Key → value lookup, insertion-ordered | `dict` | O(1) average lookup, ordered since 3.7 |
| Queue/stack with fast ends | `collections.deque` | O(1) `append`/`popleft` at both ends |
| Counts | `collections.Counter` | `most_common(n)` without a sort |
| Missing-key default | `collections.defaultdict` | Eliminates a branch per lookup |
| Priority queue | `heapq` | O(log n) push/pop, O(1) peek |
| Compact numeric bulk | `array.array`, `numpy` | C-level storage and operations |

`list`, `tuple`, `set`, `dict`, and `deque` are all you need for the overwhelming majority of code. Reach past them only with a stated reason.

## Complexity of the common operations

| Operation | `list` | `tuple` | `set` | `dict` | `deque` |
|---|---|---|---|---|---|
| Index `x[i]` | O(1) | O(1) | — | — | O(n) |
| Append right | O(1) amortized | — | O(1) | O(1) | O(1) |
| Pop left | O(n) | — | — | — | **O(1)** |
| `x in c` | O(n) | O(n) | O(1) avg | O(1) avg | O(n) |
| Delete by value | O(n) | — | O(1) | O(1) | O(n) |
| Insert at front | O(n) | — | — | — | O(1) |

The two defects this table prevents:

- **`list.pop(0)` in a loop over large data** — O(n²) behaviour that looks like nothing until the input grows. Use `deque.popleft()` or iterate in reverse.
- **`if x in big_list` in a loop** — O(n·m). Build a `set` once: `seen = set(items)` then `x in seen`.

Both are algorithmic, not micro, fixes (ENGINEERING-PHILOSOPHY §2.11).

## list vs tuple vs set vs dict — the actual decision

```python
# A fixed record with a known field set: tuple, or better a dataclass.
point = (x, y)

# A growing collection of homogeneous values: list.
events: list[Event] = []

# A closed set of allowed values you test against: frozenset constant.
ALLOWED_ROLES = frozenset({"admin", "editor", "viewer"})
if role not in ALLOWED_ROLES:
    raise ValueError(role)

# A lookup table built once: dict.
BY_EMAIL = {user.email: user for user in users}
```

Do not use a `dict` as a struct with a fixed key set — that is a `TypedDict` or a dataclass (`type-hints.md` §6). Do not use a `list` of 2-tuples as a mapping. Do not use a `set` where order matters.

## deque

`deque` is a doubly-linked-ish block list with O(1) at both ends and a musical-chairs memory profile:

```python
from collections import deque

buf: deque[str] = deque(maxlen=1000)   # bounded: oldest evicted automatically
buf.append(record)
for line in buf:                       # iteration in insertion order
    ...
buf.popleft()                          # O(1); a list would shift 999 elements
```

`maxlen` is a bounded buffer, not a cache — it evicts the oldest, which is a policy you must mean. Use it for recent-events windows, not for LRU (`functools.lru_cache` is that tool).

## defaultdict, Counter

```python
from collections import Counter, defaultdict

by_owner: dict[str, list[str]] = defaultdict(list)
by_owner[owner].append(item)               # no "if key not in" branch

counts = Counter(word for line in text for word in line.split())
top = counts.most_common(10)               # no manual sort+slice
total = sum(counts.values())
```

`defaultdict` and `Counter` remove a branch per lookup, which is a real readability win. Two rules: a `defaultdict` that escapes a function makes surprises for callers (`d[k]` now mutates their dict) — convert to a plain `dict` at the boundary; a `Counter` returns `0` for missing keys, which will hide typos if you never notice.

## heapq

`heapq` gives you a priority queue without a class:

```python
import heapq

jobs = []
heapq.heappush(jobs, (priority, seq, job))   # seq breaks ties without comparing jobs
priority, _, job = heapq.heappop(jobs)
smallest = heapq.nsmallest(3, values)
merged = heapq.merge(sorted_a, sorted_b)     # lazy sorted merge
```

Include a monotonically increasing tiebreaker element — comparing tuples whose later fields are not orderable raises `TypeError`. `heapq` operations are O(log n) on a list; it does not maintain an invariant you can introspect. For a scheduler with cancellation and priorities, a real structure is warranted — that is two real call sites of comparison logic, not a speculative abstraction.

## namedtuple vs dataclass

| | `typing.NamedTuple` | `@dataclass` |
|---|---|---|
| Mutability | Immutable | Mutable by default; `frozen=True` for immutable |
| Unpacking | Yes (`a, b = p`) | No |
| Equality | Tuple equality | `__eq__` by fields |
| Behaviour | Methods possible but discouraged | Methods, validation in `__post_init__`, properties |
| Overhead | Classical | `slots=True` makes it equal |

Use `NamedTuple` for a tuple-shaped value with a few named fields that unpacks (`for x, y in points:`). Use a dataclass for a record with behaviour, defaults, validation, or optional fields. Never use a `namedtuple` as a mutable record with mutation helpers — that is a dataclass.

`collections.namedtuple` is the runtime constructor form; `typing.NamedTuple` is the type-annotated class form. Prefer the class form (and its `defaults=` argument).

## Immutable alternatives

Python has no comprehensive immutable collection library in the stdlib. The honest pattern is: `tuple`/`frozenset` for values, `frozen=True` dataclasses for records, and **no dependency for deep immutability** unless the codebase already has one and two real call sites need it. Adding `pyrsistent` or `immutables` for a "nice to have" fails CODE-QUALITY §6.

## When to reach for `array` or `numpy`

- `array.array("d", values)` when you need compact storage of one numeric type and C-speed arithmetic is not required. Half the memory of a list, standard library.
- `numpy` when you do elementwise math on tens of thousands of values, matrix operations, or any real numeric workload. That is a heavyweight dependency — justify it per CODE-QUALITY §6 and prefer the array it replaces.
- The trigger is measurement, not preference: a Python loop over 10M floats is the wrong tool, and a `numpy` dependency for a 200-element mean is also wrong (use `statistics.mean`).

## dict and set internals you must respect

Lookup requires the key to be hashable and its hash to be stable. Mutating an object used as a key corrupts the dict silently. Hashable means: immutable (or treated as immutable) plus consistent `__eq__`/`__hash__`.

```python
@dataclass(frozen=True, eq=True)      # frozen gives a stable __hash__
class CacheKey:
    tenant: str
    kind: str
```

Dict iteration order is insertion order (3.7+); deleting and re-adding moves a key to the end. Do not "optimize" by relying on set ordering — it is not defined.

## Rules

- Choose by the operations: membership → `set`, keyed lookup → `dict`, front-removal → `deque`, fixed record → `tuple`/dataclass.
- A list scanned inside a loop is a `set` waiting to be built; `pop(0)` in a loop is a `deque`.
- `dict`/`set` with fixed, known shapes are structures to replace with a `TypedDict` or dataclass.
- `numpy` is a justified dependency only against measured numeric bulk work.

## Failure modes

- `if item in list_of_ten_thousand` inside a loop — quadratic behaviour discovered in production.
- `del items[0]` or `items.pop(0)` on a large list.
- Using a `dict` as an immutable struct and mutating "the same" dict in three places.
- A `set` keyed on tuples containing mutable values — unhashable at runtime, wrong even when hashable.
- `Counter` returning `0` for a mistyped key and quietly producing a plausible total.
- Adding a numpy dependency to sum 200 numbers.