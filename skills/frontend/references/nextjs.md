# Next.js

Next.js is a platform, not a router bolted onto React. The App Router changes the default answer to "where does this code run": server first, client only for a reason. Treating an App Router application as a client application with file-based routes produces the two most expensive defects in frontend engineering — a JavaScript bundle that ships the whole tree, and a `useEffect` that fetches what the server already had.

Reference: https://nextjs.org/docs/app · https://nextjs.org/docs/app/getting-started/server-and-client-components · https://nextjs.org/docs/app/getting-started/caching-and-revalidating

**Version discipline.** Next.js renamed and re-defaulted its caching APIs across 14, 15, and 16 — `fetch` caching defaults changed in 15, and `unstable_cache` / `use cache` / `cacheLife` / `cacheTag` appeared and moved after 15. Every API named here is real in a current release, but **read the installed version's docs before relying on a name** (`RULEBOOK/CORE.md` §6, non-negotiable 2).

## 1. The App Router mental model

| Concept | What it actually is |
|---|---|
| **Segment** | A folder under `app/` mapped to a URL path |
| **Layout** | A Server Component wrapper that persists across navigations within its segment — it does not re-render |
| **Page** | The node that makes a segment routable; exports the default component |
| **`loading.tsx`** | Automatic React `Suspense` boundary around the segment's content |
| **`error.tsx`** | Client Component error boundary for the segment |
| **`not-found.tsx`** | Rendered by `notFound()` and unmatched routes |
| **Route group** | `(name)/` — organises folders without adding a URL segment |
| **Root layout** | `app/layout.tsx` — required, must render `<html>` and `<body>` |

Two properties of this model drive everything else.

**Layouts persist.** A layout does not re-render when the child segment changes. State and DOM inside a layout — scroll position, an open sidebar, a video element — survive navigation. That is a feature for chrome and a trap for anything stateful that should reset.

**Every segment is async-capable.** A page or layout can be an `async` function that awaits data. That is the primary data path; a `useEffect` fetch in a client component is the fallback, not the default (see §3).

```tsx
// app/(dashboard)/invoices/page.tsx — a Server Component
export default async function InvoicePage({
  searchParams,
}: {
  searchParams: Promise<{ cursor?: string }>;
}) {
  const { cursor } = await searchParams;   // Next 15+: params/searchParams are promises
  const invoices = await listInvoices({ cursor });
  return <InvoiceTable initial={invoices} />;
}
```

Note `searchParams` is a **`Promise`** in current versions — `await` it. Reading it synchronously is a type error, and the type change is exactly the kind of version-dependent break the rule above is about.

## 2. Server and Client Components

> **By default, use Server Components. A Client Component is a boundary you crossed for a reason.**

Every file in `app/` is a Server Component until it opts out. The opt-out is the first line of the file:

```tsx
"use client";
```

That directive is not a marker — it is a **wall**. Everything imported below a `"use client"` module is bundled into the client graph, and the wall is placed exactly where the directive sits, not at the closest interactive component.

A Server Component may `await`, read the database, use secrets, and render DOM. It may not use `useState`, `useEffect`, event handlers, refs, browser APIs, or context that requires a provider in the client tree.

A Client Component may do all of that. It may not `await` a server resource, touch the database directly, or read a secret.

### 2.1 Keep the boundary at the leaf

The correct shape is almost always: a server component that fetches, passing data down to a small client component that owns the interaction.

```tsx
// app/products/page.tsx — server: no "use client"
import { AddToCartButton } from "./add-to-cart-button";

export default async function ProductsPage() {
  const products = await getProducts();          // server-only
  return (
    <ul>
      {products.map((p) => (
        <li key={p.id}>
          <h3>{p.name}</h3>
          <AddToCartButton productId={p.id} />   {/* the only client module */}
        </li>
      ))}
    </ul>
  );
}
```

```tsx
// add-to-cart-button.tsx
"use client";
export function AddToCartButton({ productId }: { productId: string }) {
  const [pending, setPending] = useState(false);
  return <button disabled={pending} onClick={() => addToCart(productId)}>Add</button>;
}
```

The page and its list of 300 products never enter the client bundle. Only the button does.

### 2.2 The propagation cost

Putting `"use client"` at the top of `app/products/page.tsx` drags every import below it into the client graph — the table, the formatters, the sidebar. The bundle grows by everything the page transitively touches, and the "fix" is a one-line move of the directive to the file that actually needs it.

Never add `"use client"` to a layout or to the root layout to make a hook work in a child. Move the child's interactive part into its own module instead.

### 2.3 Passing server data into a client boundary

Serialise only plain data across the boundary: strings, numbers, booleans, plain objects, arrays, `Date`, `Map`, `Set`, and typed arrays. Functions, class instances with methods, and `Prisma` model objects with getters are not serialisable and will fail at the boundary.

```tsx
// Bad: a Date-derived object reachable from a Prisma model is not a plain value
<Chart data={invoice} />   // invoice.pricing is a getter

// Good: map to a plain shape at the boundary
<Chart data={{ total: invoice.total, issuedAt: invoice.issuedAt.toISOString() }} />
```

See `typescript.md` §7 for the DTO/domain split that makes this explicit rather than accidental.

## 3. Data fetching, caching, revalidation, streaming

### 3.1 Fetch on the server, in parallel

Server Components render on a per-request basis and each `await` is a network round trip. Sequential awaits serialise them; `Promise.all` collapses them.

```tsx
// Bad: three round trips that each wait for the previous one
const user = await getUser();
const orders = await getOrders(user.id);
const stats = await getStats(user.id);

// Good: one round trip of wall-clock time
const [user, orders, stats] = await Promise.all([
  getUser(),
  getOrders(userId),
  getStats(userId),
]);
```

Hoist the independent calls out of the dependent one, then fan out. Where two components both need the same data, React dedupes identical `fetch` calls in a single render pass — let the cache do the work rather than lifting everything into one parent for no other reason.

### 3.2 Caching and revalidation

Next.js layers caching over `fetch` and over its own render cache. The knobs, by intent:

| Intent | Mechanism |
|---|---|
| Cache this response for N seconds | `fetch(url, { next: { revalidate: 60 } })` |
| Revalidate a path after a mutation | `revalidatePath("/invoices")` (server-side only) |
| Revalidate a tagged dataset | `fetch(url, { next: { tags: ["invoices"] } })` + `revalidateTag("invoices")` |
| Opt a function/module into caching | `"use cache"` / `cacheLife` / `cacheTag` — **version-dependent; verify against the installed release** |
| Force dynamic rendering | `export const dynamic = "force-dynamic"` or an uncached `fetch` |

Three rules govern their use:

1. **Decide freshness per route, not per project.** A pricing page may be static for an hour; an account balance may not cache at all. Write the intent next to the fetch so the next reader sees the decision.
2. **Invalidate at the write, not on a timer.** A mutation that does not `revalidatePath`/`revalidateTag` what it changed produces the "stale after mutation" bug, and the fix is a tag, not a shorter interval.
3. **Never cache a response that varies by user in a shared cache key.** User-specific data cached without the user in the key is a data-leak defect, not a performance bug.

### 3.3 Streaming and Suspense

A slow query does not have to block the whole page. Wrap the slow subtree in `<Suspense>` and let the rest shell ship immediately.

```tsx
import { Suspense } from "react";

export default function Page() {
  return (
    <>
      <Header />                          {/* ships immediately */}
      <Suspense fallback={<ChartSkeleton />}>
        <SlowChart />                     {/* streams when ready */}
      </Suspense>
    </>
  );
}
```

`loading.tsx` is the file-based form of the same boundary. Use it when the whole segment waits on one thing; use an explicit `<Suspense>` when only one region does — the more precise boundary produces the better perceived load.

**A `Suspense` fallback is a designed state, not a spinner invented at 2am** — see `skills/design/references/motion-design.md` §6 and `interaction-design.md` §6. Reserve its dimensions so the streamed content does not shift the layout (`performance.md` §3).

### 3.4 Why the fetching lives here and not in `useEffect`

This is `state-management.md` §5, restated at the platform level. A `useEffect` fetch on the client:

- ships the data-fetching code, the loading state machine, and the error state machine to the browser;
- starts only after hydration, so the user sees a spinner instead of content;
- requires a request waterfall (component mounts → effect runs → fetch → render);
- cannot use a server secret, so the endpoint must exist and be authorised separately;
- produces client state that mirrors server data, which `state-management.md` §3.1 already prohibits.

```tsx
// Bad: the client re-fetches what the server already rendered
"use client";
function Orders() {
  const [orders, setOrders] = useState<Order[] | null>(null);
  useEffect(() => { fetch("/api/orders").then(r => r.json()).then(setOrders); }, []);
  if (!orders) return <Spinner />;
  return <OrderList orders={orders} />;
}
```

```tsx
// Good: server fetch, passed as props, no client state
async function Orders() {
  const orders = await getOrders();
  return <OrderList orders={orders} />;
}
```

Client-side fetching remains correct for genuinely client-originated data: pagination triggered by scroll, search-as-you-type keyed off URL state, polling a job. Use a server-state mechanism rather than a hand-rolled one (`state-management.md` §3.1), and keep it behind a `Suspense` or a deliberate loading state.

## 4. Route handlers vs server actions

Both are server code invoked from the client. The difference is who may call them.

| | Route handler (`route.ts`) | Server Action (`"use server"`) |
|---|---|---|
| Shape | Exports `GET`/`POST`/`PATCH`/`DELETE` | Async function, called like a normal function |
| Called by | Anything with a URL — `fetch`, webhooks, third parties, cron, `<form action>` | Your own UI (and anyone who can POST to the endpoint) |
| Public surface | An explicit API endpoint | An implicit POST endpoint, addressable by id |
| Best for | Webhooks, OAuth callbacks, third-party integrations, REST consumers, file downloads | Form submissions and UI mutations |
| Return value | A `Response` — you own the shape | Plain serialisable values (or `useActionState`'s state) |

Choose by caller, not by convenience:

- **A third party must call it (Stripe webhook, OAuth callback)** → route handler. A server action is not a documented contract.
- **Your own form submits it** → server action. The ergonomics are the reason it exists.
- **It returns a file, a redirect, or a non-JSON content type** → route handler.
- **It is on a public route and unauthenticated** → in both cases it is public; authorise it. Next.js applies an origin check to server actions by default, which is CSRF defence, **not authentication** (`RULEBOOK/SECURITY.md` §3.1).

```ts
// app/api/webhooks/stripe/route.ts
import { revalidateTag } from "next/cache";

export async function POST(request: Request) {
  const signature = request.headers.get("stripe-signature");
  if (!isValidStripeSignature(signature, await request.text())) {
    return new Response("invalid signature", { status: 400 });
  }
  revalidateTag("invoices");
  return new Response(null, { status: 204 });
}
```

```tsx
// app/invoices/actions.ts
"use server";

import { z } from "zod";
import { revalidatePath } from "next/cache";
import { requireSession } from "@/lib/session";

const Input = z.object({ invoiceId: z.string().uuid(), amount: z.number().positive() });

export async function markPaid(raw: unknown) {
  const session = await requireSession();                    // auth first, on the server
  const { invoiceId, amount } = Input.parse(raw);            // validate at the boundary
  const invoice = await db.invoice.findFirst({               // authorise the object, not the route
    where: { id: invoiceId, workspaceId: session.workspaceId },
  });
  if (!invoice) throw new Error("Not found");
  await db.invoice.update({ where: { id: invoice.id }, data: { status: "paid", amount } });
  revalidatePath("/invoices");                               // invalidate at the write
}
```

Server actions are page-reachable POST endpoints. Treat every one as a public API: authenticate, authorise the specific object, validate the payload with a schema, and strip unknown fields (`RULEBOOK/SECURITY.md` §3.2, §4, §10). See `frontend-security.md` §10.

## 5. Routing and navigation

- **`next/link`** — client-side navigation with prefetching. Use it for anything a user clicks to navigate; a raw `<a>` forces a full document request.
- **`useRouter().push/replace`** — imperative navigation after an action. Use `replace` for flows where Back would corrupt state (after a delete, after a login).
- **`usePathname`, `useSearchParams`, `useParams`** — read the current route. In current versions `useSearchParams` requires a `<Suspense>` boundary during prerendering; a missing boundary is a build error, not a warning.
- **`redirect()`** in a server component or action — returns a 307 for actions, a server redirect for pages.
- **`notFound()`** — renders the nearest `not-found.tsx` with a 404 status.
- **URL state** — filters, sort, pagination, and selection belong in the URL (`state-management.md` §3.2). Read them with `useSearchParams` as the single source of truth; never mirror them into component state.
- **Prefetching** — default-viewport prefetch is automatic; pass `prefetch={false}` when a link tree is large and the journey is unlikely.

Route groups, parallel routes (`@slot`), and intercepting routes (`(.)photo`) exist for modals-over-routes and split-shell dashboards. Reach for them when the requirement is genuinely "the URL changes but the layout persists" — a modal that must be linkable. Do not adopt them as the default route shape.

## 6. Metadata

```tsx
// app/blog/[slug]/page.tsx
import type { Metadata } from "next";

export async function generateMetadata(
  { params }: { params: Promise<{ slug: string }> }
): Promise<Metadata> {
  const { slug } = await params;
  const post = await getPost(slug);
  if (!post) return { title: "Not found" };
  return { title: post.title, description: post.summary, openGraph: { images: [post.coverUrl] } };
}
```

`metadata` is a static export; `generateMetadata` is the dynamic, awaited form. Metadata is rendered into `<head>` by the framework, which means it is HTML-escaped — never build it by string concatenation, and never interpolate untrusted values into `openGraph` URLs without validating them (`frontend-security.md` §11).

## 7. Images and fonts

### 7.1 `next/image`

`next/image` sizes, formats, and lazy-loads. Three settings decide whether it earns its place:

```tsx
import Image from "next/image";

<Image
  src="/hero.png"
  alt="Warehouse worker scanning a pallet"
  width={1600}
  height={900}
  priority              /* the LCP element: disables lazy loading, adds the preload */
  sizes="(max-width: 768px) 100vw, 50vw"
/>
```

- **`alt` is required** — a missing `alt` on a meaningful image is an accessibility defect, and a decorative image takes `alt=""` (`accessibility.md` §10).
- **`priority`** on the LCP image only. Applied to everything, it preloads the page and destroys the benefit.
- **`sizes`** whenever the image is wider than its container or fills the viewport. Without it the browser fetches the largest source and downscales.
- **`fill`** replaces `width`/`height` for a container-sized image — the parent must then have `position: relative` and a reserved aspect box.
- Do not use `next/image` inside a canvas, a Three.js texture source, or anything that needs the raw file URL.

### 7.2 `next/font`

`next/font` self-hosts at build time: no runtime request to a font CDN, no extra origin, no layout shift from external stylesheet ordering.

```tsx
import { Inter } from "next/font/google";

const inter = Inter({
  subsets: ["latin"],
  display: "swap",        /* text renders immediately, swaps when the font arrives */
  variable: "--font-sans",
});
```

Apply it as a variable on `<body className={inter.variable}>` and reference the variable in your type tokens (`skills/design/references/design-systems.md` §2.1). Two fonts is the system limit; a third is a decision to justify (`color-and-typography.md` §6, non-negotiable 5).

## 8. Middleware

`middleware.ts` runs before a request is matched to a route. Its real uses are narrow: redirects by geography or locale, header rewrites, bot blocking, feature-flag gating, and cheap authentication *short-circuits*.

Never treat middleware as authorization:

- It does not run for every cached response, and it does not run for server-action POSTs in the same way page requests are matched.
- It matches on path patterns, not on the object being read — so IDOR survives an intact middleware.
- A middleware that "checks the session" gives every route handler a false sense of coverage. Authorise per operation, in the handler, on the server (`RULEBOOK/SECURITY.md` §3.1, §3.2).

```ts
// middleware.ts — a redirect and a header, not an authorization decision
import { NextResponse } from "next/server";

export function middleware(request: NextRequest) {
  if (!request.nextUrl.pathname.startsWith("/app")) return NextResponse.next();
  const session = request.cookies.get("session")?.value;
  if (!session) {
    const url = new URL("/login", request.url);
    url.searchParams.set("next", request.nextUrl.pathname);
    return NextResponse.redirect(url);
  }
  return NextResponse.next();
}

export const config = { matcher: ["/app/:path*"] };
```

The `matcher` matters: an unbounded middleware runs on every request including static assets and adds latency to all of them.

## 9. Build and output configuration

| Setting | Effect |
|---|---|
| `export const dynamic = "force-static" / "force-dynamic" / "error"` | Per-route rendering mode |
| `export const revalidate = 3600` | Time-based revalidation for the route |
| `output: "standalone"` | Emits a self-contained server bundle — the Docker deployment path |
| `basePath` / `assetPrefix` | Hosting under a sub-path or on a CDN origin |
| `experimental.ppr` | Partial Prerendering — static shell, dynamic holes (**version-dependent**) |

### ISR vs SSR vs SSG

| Mode | Rendered | Use when | Cost |
|---|---|---|---|
| **SSG** (static) | At build | Marketing pages, docs, changelogs | Stale until rebuilt |
| **ISR** | At build, revalidated in background | Catalogues, listings, anything user-independent | First request after expiry waits |
| **SSR** | Per request | Personalised dashboards, session-dependent views | Server cost per request, no CDN cache |
| **Streaming SSR** | Per request, chunked | Any page with one slow dependency | The pattern in §3.3 |

Choose the mode by **who the data is for**, not by which one is fastest. Data that varies per user cannot be cached in a shared key at all; data that is identical for everyone should not be rendered per request.

Client bundle configuration lives in `performance.md` §4 (splitting, dynamic `import()`, tree-shaking). Do not "optimise" a route by moving it to the client to make a build error go away.

## 10. Review checklist

- [ ] The `"use client"` boundary is at the lowest module that genuinely needs interactivity.
- [ ] No `"use client"` on a layout or root layout.
- [ ] Data fetching is on the server by default; every client fetch has a stated client-origin reason.
- [ ] Independent awaits are parallel; dependent ones are not fanned out by accident.
- [ ] Freshness is decided per route and the intent is written next to the fetch.
- [ ] Mutations revalidate the paths or tags they change.
- [ ] User-specific data is never cached under a shared key.
- [ ] Slow subtrees are behind a `Suspense` boundary with a designed, dimension-reserved fallback.
- [ ] Every route handler and server action authenticates, authorises the object, and validates with a schema.
- [ ] Serializable plain data crosses the Server/Client boundary; getters and class instances do not.
- [ ] The LCP image has `priority` and `sizes`; fonts use `next/font` with `display: "swap"`.
- [ ] `middleware` contains no authorization decision and has a narrow `matcher`.
- [ ] Version-dependent APIs were verified against the installed release.

## 11. Related documents

| Document | Relationship |
|---|---|
| `skills/frontend/references/core.md` | The entry document and routing table for this skill |
| `skills/frontend/references/react.md` | Component, hook, and reconciliation mechanics this platform runs on |
| `skills/frontend/references/state-management.md` | §3.1 server state, §3.2 URL state, §5 server/client responsibilities — the source of the rules this file implements |
| `skills/frontend/references/component-architecture.md` | Where server and client modules sit in the folder structure |
| `skills/frontend/references/frontend-security.md` | §4 route handlers, §10 server actions as public endpoints |
| `skills/frontend/references/performance.md` | Bundle, image, and font cost; §4 owns the client-side budget |
| `skills/design/references/responsive-design.md` | Responsive images and `sizes` for layout intent |
| `RULEBOOK/SECURITY.md` | §3.1 client is never authorization, §4 validation, §13 supply chain |

## 12. Failure modes

- `"use client"` at the top of a page or layout, dragging the entire subtree into the client bundle so that a dashboard ships its table, formatters, and sidebar to the browser.
- Fetching in `useEffect` because `fetch` is familiar — a spinner, a waterfall, and a second copy of server data the client now owns (`state-management.md` §3.1).
- A `"use client"` boundary that receives a Prisma model or a class instance, failing at serialisation with an error that names none of the cause.
- Caching a user-specific response under a route key, so one user's data is served to another from a warm cache.
- A mutation that does not revalidate, reported as "stale after saving" and "fixed" by shortening an interval.
- A server action with no session check, reachable as a public POST endpoint because the form that calls it is only rendered for admins.
- Middleware acting as the authorization layer, so a directly-addressed request skips the only check that existed.
- Sequential `await`s that could be `Promise.all`, turning three independent queries into three round trips of wall-clock time.
- A `Suspense` fallback with no dimensions, so the streamed content shifts the whole page when it lands.
- `next/font` imported without `display: "swap"`, or a third font family added because the second one "nearly worked."
- `priority` on every image, preloading the entire page and losing the LCP benefit entirely.
- Naming a caching API from a previous project's version. Next 14, 15, and 16 do not share a default caching behaviour.