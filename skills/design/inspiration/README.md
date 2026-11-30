# Design Inspiration

Reference imagery used by the `design` skill. Drop images here; agents read them during Stage 3 of the mock-up process (see `skills/design/SKILL.md` and `AOS-EXTENSION-PLAN.md` §11).

---

## What belongs here

Visual references the agent should learn from **before** designing: brand directions, layout compositions, UI screens, component sets, colour and typography examples, 3D and motion stills, and anything else that communicates a direction you want considered.

## What does not belong here

- **Assets to be shipped.** An inspiration image is a reference, not an asset to copy or bundle. Shipping someone else's image is an asset, and it needs its own licensing decision.
- **Generated images presented as references.** If it was generated rather than sourced, it is not evidence of a direction — it is one possible outcome of a prompt.
- **Screenshots of the current product** unless they are being used as a baseline to move away from.

## Naming convention

Name files so an agent can infer what they show without opening them:

```text
<category>-<source-or-subject>-<detail>.<ext>
```

| Category | Use for |
|---|---|
| `brand-` | Logo directions, identity, brand systems |
| `layout-` | Page and screen compositions |
| `ui-` | Interface screens, full flows |
| `component-` | Component sets and states |
| `color-` | Palette and colour-usage examples |
| `type-` | Typography examples |
| `3d-` | Three-dimensional and rendering references |
| `motion-` | Motion and animation stills |

Example filenames:

```text
layout-dashboard-data-dense-dark.png
brand-monogram-spark-finance-01.svg
ui-onboarding-multi-step-mobile.png
component-pricing-table-variants.png
color-warm-neutral-saas-palette.png
```

Appending `-01`, `-02` keeps sequence obvious when several images explore the same direction.

## How the agent uses this folder

Per the brief's Stage 3 (Inspiration research):

1. **List what is here** before designing. Read the filenames and open the relevant images.
2. **Select the references that apply to this task**, and say which and why.
3. **Record what is being learned from each source** — the specific principle being taken (e.g. "the 12-column grid with a 4-column sidebar that collapses at `lg`", "single accent colour used only on primary actions", "density achieved through 4px spacing steps rather than smaller type").
4. **Do not blindly copy.** Extract the transferable principle; do not reproduce the image.
5. **Cite the references considered** in the design proposal, so the choice is reviewable rather than vibes.

## A worked example of the required output

> **References selected:** `layout-dashboard-data-dense-dark.png`, `color-warm-neutral-saas-palette.png`
>
> **What I am taking:** the first establishes a persistent 4-column sidebar with a content grid that goes single-column below 1024px, and a card system with exactly two elevation levels — I will adopt the two-level rule because it prevents the "everything is raised" failure. The second shows a neutral surface scale with a single accent reserved for primary actions; I will adopt the reservation rule, not the specific hues, which do not match this brand.
>
> **What I am explicitly not taking:** the first image's dense table typography, which assumes a desktop-only audience and would fail on mobile.

## Adding images

Drop them in this folder. No index file or manifest to maintain — the filenames and this README are the index. If the collection grows past roughly 30 images, add category subfolders (`brand/`, `layout/`, `ui/`, `color/`, `3d/`) and update the naming convention above.

## Related documents

| Document | Relationship |
|---|---|
| `skills/design/SKILL.md` | §2 (brand exploration) and §3 (inspiration research) — where this folder is used |
| `skills/design/references/design-philosophy.md` | Restraint, consistency, and the cost of novelty |
| `skills/design/references/visual-hierarchy.md` | Composition and hierarchy — the principles extracted here |
| `skills/design/references/color-and-typography.md` | Colour and type scales — the principles extracted here |
| `skills/design/references/design-systems.md` | The token layer that results from the extracted principles |
| `RULEBOOK/DECISION-MAKING.md` | §5 — recording the reasoning behind a design choice |