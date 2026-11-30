# Framework-Adjacent TypeScript

This file covers the narrow band of typing that only exists *because* React and Next.js exist: prop contracts, hook signatures, the framework's own API surfaces, and the boundary where an HTTP payload becomes a domain object. Everything else — narrowing, generics mechanics, inference, conditional types, utility types, `tsconfig` — belongs to `skills/typescript-engineering/references/` and is not restated here.

Reference: https://react.dev/learn/typescript · https://nextjs.org/docs/app/api-reference/config/typescript

## 1. The boundary with the language skills

> **This skill does not teach the type system. It applies it at the framework's seams.**

The seam is always the same shape: a value whose type is decided by a framework you did not write. Route the question before answering it.

| The question | Where it is answered |
|---|---|
| Why does this `T` not narrow after the `typeof` check? | `skills/typescript-engineering/references/type-safety.md` |
| How do I constrain this generic to a key of the object? | `skills/typescript-engineering/references/generics-and-inference.md` |
| What does a conditional type do here? | `skills/typescript-engineering/references/advanced-types.md` |
| Why is this `tsconfig` option not working? | `skills/typescript-engineering/references/core.md` |
| **What are the props of this component, and is the contract honest?** | **§2 here** |
| **How do I type this hook so callers cannot misuse it?** | **§3 here** |
| **How do I type `params` / `fetch` / `searchParams` in App Router?** | **§5 here** |
| **Is this an API DTO or a domain object, and where is the line?** | **§7 here** |

Two rules that hold everywhere in this file:

1. **`any` is a hole in the contract, not a convenience** (`RULEBOOK/CODE-QUALITY.md` §3). A component typed `props: any` accepts anything, documents nothing, and will fail at runtime in front of a user.
2. **An assertion is a claim about a runtime invariant the compiler cannot see.** Each `as` needs a comment stating the invariant, or it is a guess with syntax.

## 2. Typing React components

### 2.1 Do not use `React.FC`

```tsx
// Bad: React.FC loses the props type at the call site in some configurations,
// implicitly types children (pre-React 18), and adds a wrapper type that buys nothing.
const Button: React.FC<ButtonProps> = ({ label, onClick }) => (
  <button onClick={onClick}>{label}</button>
);
```

Type the props directly on a plain function. The reason is not style: it keeps the parameter visible in inference errors, it makes the component's own type trivially recoverable with `ComponentProps<typeof Button>`, and it does not smuggle `children` into a component that never renders children.

```tsx
// Good
type ButtonProps = {
  label: string;
  onClick: () => void;
};

function Button({ label, onClick }: ButtonProps) {
  return <button onClick={onClick}>{label}</button>;
}
```

`React.FC` is not an error for a generic higher-order component that genuinely returns a component, but it is never the right signature for a leaf.

### 2.2 `ReactNode` versus `ReactElement`

| Type | Accepts | Use for |
|---|---|---|
| `ReactNode` | string, number, element, array, fragment, `null`, `undefined`, boolean | Any renderable content — the default |
| `ReactElement` | A single element with a `$$typeof` | A slot that must receive exactly one element, e.g. to clone it |
| `ReactElement<T>` with a specific element type | A specific element type | Rare; usually a sign the component wants a named subcomponent |

Prefer `ReactNode` for content props. Prefer named children — a `<Select.Option>` composed by the caller — over typing a generic `options: ReactNode[]` and inspecting what arrived.

```tsx
// Bad: the caller may pass anything renderable and we cannot do anything with it
type ToolbarProps = { content: ReactNode };

// Good: composition the type system can reason about
function Toolbar({ children }: { children: ReactNode }) {
  return <div className="toolbar">{children}</div>;
}
```

### 2.3 Discriminated-union props

The strongest prop contract for a component with variants is a discriminated union. It makes illegal combinations a compile error rather than a runtime branch nobody tested (`RULEBOOK/CODE-QUALITY.md` §3, exhaustiveness).

```tsx
type ModalProps =
  | { variant: "alert"; title: string; body: string; confirmLabel: string; onConfirm: () => void }
  | { variant: "confirm"; title: string; onConfirm: () => void; onCancel: () => void }
  | { variant: "form"; title: string; fields: FieldSpec[]; onSubmit: (values: Record<string, string>) => void };

function Modal(props: ModalProps) {
  switch (props.variant) {
    case "alert":
      return <AlertDialog {...props} />;
    case "confirm":
      return <ConfirmDialog {...props} />;
    case "form":
      return <FormDialog {...props} />;
    default: {
      const exhaustive: never = props;   // adding a variant breaks the build
      return exhaustive;
    }
  }
}
```

The `never` assignment is the whole point. Without it, a new variant compiles and renders nothing.

### 2.4 The boolean-prop explosion

```tsx
// Bad: the prop list is a set of flags for one caller each
type BadgeProps = {
  rounded?: boolean;
  bordered?: boolean;
  withIcon?: boolean;
  subtle?: boolean;
  large?: boolean;
  pulse?: boolean;
};
```

This is `component-architecture.md` §3.1 in TypeScript form: the flags are the abstraction failing, expressed as types. Replace it with a variant union whose members are the combinations that actually exist:

```tsx
type BadgeProps =
  | { tone: "neutral" }
  | { tone: "success"; label: string }
  | { tone: "warning"; label: string; reason: string };   // warning must carry a reason
```

Now a warning badge cannot exist without the reason it was given — the type encodes the design rule (`skills/design/references/color-and-typography.md` §2.3).

## 3. Typing hooks

### 3.1 Custom hooks

A custom hook is a typed function. Two disciplines:

- **Name it after what it returns**, not what it does internally. `useInvoiceDraft()` not `useInvoiceStateManager()`.
- **Return the narrowest type that satisfies every caller.** A hook returning `Invoice | null | undefined` forces a null check at every call site; a hook that guarantees it throws when there is no invoice can return `Invoice`.

```tsx
// Bad: every caller re-does the null check and the guard logic is duplicated
export function useCurrentUser(): User | null | undefined { /* ... */ }

// Good: one invariant, one type, callers are simpler and the invariant is enforced once
export function useCurrentUser(): User {
  const { user } = useSession();
  if (!user) throw new Error("useCurrentUser called outside an authenticated route");
  return user;
}
```

### 3.2 Generics on hooks

A generic hook is justified when the caller's type flows through unchanged. It is unjustified when every call site names the type explicitly, which means the hook is not inferring anything.

```tsx
// Earned: T is inferred from the argument, the result stays typed, all callers benefit.
export function useLocalStorage<T>(key: string, initial: T): [T, (value: T) => void] {
  const [value, setValue] = useState<T>(() => read(key, initial));
  /* ... */
  return [value, setValue];
}

// Unearned: the generic only exists so the return can be asserted. It earns nothing.
export function useThing<T>(id: string): T {
  const data = useData(id) as T;    // assertion with no invariant stated — CODE-QUALITY §3
  return data;
}
```

A generic constrained to `extends string` for a `keyof` lookup is a different and legitimate pattern; the mechanics are in `skills/typescript-engineering/references/generics-and-inference.md`.

### 3.3 Typed event handlers

Derive handler parameter types from the element rather than re-declaring them. `React.ChangeEvent<HTMLInputElement>` and `React.FormEvent<HTMLFormElement>` are correct; a hand-written `(e: any)` is not.

```tsx
type TextFieldProps = {
  value: string;
  onChange: (value: string) => void;   // the component's contract, not the DOM's
};

export function TextField({ value, onChange }: TextFieldProps) {
  const handleChange = (event: React.ChangeEvent<HTMLInputElement>) => {
    onChange(event.target.value);
  };
  return <input value={value} onChange={handleChange} />;
}
```

Note the split: the **public** prop is `(value: string) => void` — a domain contract — and the DOM event is handled inside and translated. Exposing `React.ChangeEvent` as the public prop type couples every caller to the DOM.

## 4. Library boundary and prop contracts

A shared primitive's props are its API. Rules at that boundary (`component-architecture.md` §8):

- **Props are the documentation.** If a prop needs a comment to explain when to use it, the component is doing two jobs.
- **No escape-hatch props.** `className`, `style`, `as`, and `unstyled` are the legitimate escapes. A `dangerouslySetInnerHTML` on a shared primitive is not an escape hatch; it is a security decision (`frontend-security.md` §3), and it needs the sanitisation and the justification comment.
- **Prefer a closed set over a `string`.** `tone: "neutral" | "success" | "warning"` fails to compile when someone invents `"purple"`.
- **Keep primitive props primitive.** A `Button` that accepts `productId` is a feature component with a primitive's name.
- **Export the props type** so a wrapper can extend it: `export type ButtonProps = { ... }`. Internal-only types drift when the component does.

```tsx
export type SurfaceTone = "base" | "raised" | "sunken";

export type SurfaceProps = {
  tone?: SurfaceTone;
  padded?: boolean;
  children: ReactNode;
  className?: string;
};

export function Surface({ tone = "base", padded = false, children, className }: SurfaceProps) {
  return (
    <div className={cx("surface", `surface--${tone}`, padded && "surface--padded", className)}>
      {children}
    </div>
  );
}
```

The optional props have defaults; the required ones cannot be forgotten; the tone is a closed set tied to a token (`skills/design/references/design-systems.md` §2).

## 5. Typing Next.js APIs

### 5.1 Route parameters and search params

In the current App Router, `params` and `searchParams` are **promises** — they must be awaited, and the type is a promise (`nextjs.md` §1). Getting this wrong is the commonest type error in a Next.js codebase.

```tsx
export default async function InvoicePage({
  params,
}: {
  params: Promise<{ invoiceId: string }>;
}) {
  const { invoiceId } = await params;
  return <InvoiceDetail id={invoiceId} />;
}
```

A route param is a **string**, always. It is untrusted input: validate it before it becomes an id (`RULEBOOK/SECURITY.md` §4). `parseInt(id)` with no `Number.isNaN` check turning `"abc"` into `NaN` is the classic defect.

### 5.2 Typing route handlers

```ts
// app/api/invoices/route.ts
import { z } from "zod";
import type { NextRequest } from "next/server";

const CreateInvoice = z.object({
  workspaceId: z.string().uuid(),
  amountCents: z.number().int().positive(),
});

export async function POST(request: NextRequest): Promise<Response> {
  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "Invalid JSON body" }, { status: 400 });
  }

  const parsed = CreateInvoice.safeParse(body);     // validate at the boundary
  if (!parsed.success) {
    return Response.json({ error: parsed.error.flatten() }, { status: 422 });
  }

  /* parsed.data is CreateInvoice — use it, never `body as CreateInvoice` */
  return Response.json(await createInvoice(parsed.data), { status: 201 });
}
```

Three typing rules here:

- The input is `unknown` until a schema says otherwise. Type the *parse result*, not the raw body.
- `Response.json` is the standard, typed response constructor. Do not build JSON by string concatenation (`RULEBOOK/SECURITY.md` §5).
- `unknown` plus a narrowing guard beats an assertion (`RULEBOOK/CODE-QUALITY.md` §3).

### 5.3 `metadata` and `generateMetadata`

```tsx
import type { Metadata } from "next";

export const metadata: Metadata = {
  title: "Invoices",
  description: "Every invoice in this workspace",
};

export async function generateMetadata(props: {
  params: Promise<{ invoiceId: string }>;
}): Promise<Metadata> {
  const { invoiceId } = await props.params;
  return { title: `Invoice ${invoiceId}` };
}
```

`Metadata` is a discriminated union itself — `openGraph` has variants for `article`, `website`, and others. Typing the return as `Metadata` is how the compiler tells you which fields that variant requires.

### 5.4 Typing server actions

A server action's parameter type is its public API. Type it `unknown` or a union of shapes, then validate inside. Typing it `MarkPaidInput` and then casting is a lie that the compiler will happily repeat for every caller.

```tsx
"use server";

export async function markPaid(input: unknown): Promise<{ ok: true } | { ok: false; error: string }> {
  const parsed = MarkPaidInput.safeParse(input);
  if (!parsed.success) return { ok: false, error: "Invalid input" };
  /* ... */
  return { ok: true };
}
```

The result union is the interesting part: a return type of `void` cannot express "it failed," so every caller must treat success as the only outcome.

## 6. `satisfies` for configuration

`satisfies` checks that a value matches a type **without widening it**, which is exactly what a config object needs: you want autocomplete and validation from the type, and inference of literal types at the call site.

```ts
import type { Metadata } from "next";

const metadata = {
  title: "Invoices",
  openGraph: { title: "Invoices", images: ["/og.png"] },
} satisfies Metadata;      // typed against Metadata, but `metadata.title` is `string`, not `string | undefined`
```

```ts
// Bad: an annotation loses the literal type — `theme.theme` is `string`, so a typo compiles
const theme: Record<string, string> = { radius: "8px" };
theme.radus;               // no error

// Good: satisfies keeps inference and still validates
const theme = { radius: "8px" } satisfies Record<string, string>;
theme.radus;               // error: property does not exist
```

Use `satisfies` for: route configuration, theme/token objects, `next.config` adjacent objects, revalidation maps, and any literal table where you want both checking and literal inference. Use a plain annotation when the value is genuinely variable-typed.

## 7. DTO versus domain at the API boundary

A DTO is the shape the wire uses. A domain type is the shape the code uses. They are not the same, and conflating them couples your database schema to your UI.

```ts
// The wire: what the endpoint returns
type InvoiceDTO = {
  id: string;
  issued_at: string;          // ISO 8601 string, not a Date
  amount_cents: number;
  status: "draft" | "sent" | "paid" | "void";
  workspace_id: string;
};

// The domain: what the code wants to work with
type Invoice = {
  id: InvoiceId;
  issuedAt: Date;
  amount: Money;
  status: InvoiceStatus;
  workspaceId: WorkspaceId;
};

export function toInvoice(dto: InvoiceDTO): Invoice {
  return {
    id: dto.id as InvoiceId,        // validated by the boundary schema, not asserted here
    issuedAt: new Date(dto.issued_at),
    amount: { cents: dto.amount_cents, currency: "USD" },
    status: dto.status,
    workspaceId: dto.workspace_id as WorkspaceId,
  };
}
```

The mapping function is the boundary. It is the one place where the wire format is converted, and it is where version-dependent field renames (`amount_cents` → `amountCents`) are absorbed instead of leaking into every component. Keep it in one module per endpoint or per aggregate, and unit-test it against a real captured payload.

Branded primitives (`InvoiceId`, `WorkspaceId`) enforce that an id from one entity is not passed where another's is expected. The mechanics are in `skills/typescript-engineering/references/type-safety.md`; the boundary rule is here.

## 8. Review checklist

- [ ] No `React.FC` on a component signature.
- [ ] Props are typed as a named type, exported for wrappers, with closed-set unions rather than `string`.
- [ ] No component has a prop list that exists to distinguish its callers (`component-architecture.md` §3).
- [ ] Every variant-taking prop is a discriminated union with an exhaustive `switch` and a `never` guard.
- [ ] Every `as` and `!` has a comment naming the invariant it claims (`RULEBOOK/CODE-QUALITY.md` §3).
- [ ] Hook return types are the narrowest type every caller can rely on; invariants are enforced once inside the hook.
- [ ] No hook generic exists only to justify an assertion.
- [ ] `params`/`searchParams` are awaited and typed as promises.
- [ ] Route handler and server action inputs are `unknown` until parsed, and the parsed type is what the code uses.
- [ ] Configuration uses `satisfies` where literal inference is wanted.
- [ ] DTO→domain mapping lives in one function per boundary, not in every component.
- [ ] No language-level typing question was answered here instead of in `skills/typescript-engineering/`.

## 9. Related documents

| Document | Relationship |
|---|---|
| `skills/typescript-engineering/references/core.md` | The type system, `tsconfig`, and the language standards this file assumes |
| `skills/typescript-engineering/references/type-safety.md` | Narrowing, assertions, branded types, honest types |
| `skills/typescript-engineering/references/generics-and-inference.md` | Generic constraints and inference mechanics |
| `skills/typescript-engineering/references/advanced-types.md` | Conditional and mapped types — when the framework seam needs one |
| `skills/frontend/references/react.md` | Where these types are consumed |
| `skills/frontend/references/nextjs.md` | §5 is its typed API surface |
| `skills/frontend/references/component-architecture.md` | Prop contracts as component API; §8 documentation |
| `skills/design/references/design-systems.md` | The token objects §6's `satisfies` pattern checks |
| `RULEBOOK/CODE-QUALITY.md` | §3 type safety — the enforcement layer |

## 10. Failure modes

- `React.FC<Props>` as the component type, which buys a wrapper and hides the props signature in some inference errors.
- A `boolean`-prop explosion standing in for variants that never existed, each flag serving one caller (`component-architecture.md` §3.1).
- A discriminated union without the `never` exhaustiveness guard, so a new variant compiles and renders nothing.
- Typing a route handler's body as `InvoiceInput` and casting, so every caller inherits the lie.
- `params` read synchronously against a promise — a type error that is either silenced with `any` or "fixed" with an assertion.
- A hook that returns `T | null | undefined` so that each of twelve call sites repeats the same guard, and one of them forgets.
- A generic hook that no call site can infer, which exists so the return can be asserted.
- A DTO used directly as a domain type, so renaming an API field edits every component in the app.
- `satisfies` replaced by an annotation on a config object, losing literal inference and permitting a typo to compile.
- A `dangerouslySetInnerHTML` typed on a shared primitive, turning one component's HTML requirement into every caller's security exposure.
- Answering a type-system question here and drifting from `skills/typescript-engineering/`.