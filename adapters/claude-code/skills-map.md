# Skills map — AOS `skills/` → `.claude/skills/`

How the 19 AOS skills become Claude Code project skills. Nothing here changes skill content; it changes only where the file lives and how the harness finds it.

---

## 1. What Claude Code needs from a skill

A Claude Code project skill is a directory `.claude/skills/<name>/` containing a `SKILL.md` with YAML frontmatter:

```yaml
---
name: <skill-name>
description: <the trigger the model matches against>
---
```

The `description` is the load trigger: the harness shows the model the available skills with their descriptions, and the model decides whether to open one. The body is only read once the skill is selected.

**The AOS skill files already satisfy this.** Every `skills/<name>/SKILL.md` opens with:

```yaml
---
name: <name>
description: Use when ...
---
```

Verified across all 19 (`skills/*/SKILL.md`, lines 1–4). The `name:` matches the directory name, and the `description:` is a written trigger sentence, not a title. **No frontmatter needs to be authored, edited, or generated.** That is the whole reason this adapter is thin: the AOS skill layer was written to a shape a harness can consume directly.

---

## 2. The mapping

One AOS skill → one `.claude/skills/<name>/`. Names are used verbatim.

| AOS path | Claude Code path | Frontmatter already present |
|---|---|---|
| `skills/3d-development/` | `.claude/skills/3d-development/` | yes |
| `skills/animations/` | `.claude/skills/animations/` | yes |
| `skills/backend/` | `.claude/skills/backend/` | yes |
| `skills/blockchain/` | `.claude/skills/blockchain/` | yes |
| `skills/dart-engineering/` | `.claude/skills/dart-engineering/` | yes |
| `skills/database-engineering/` | `.claude/skills/database-engineering/` | yes |
| `skills/design/` | `.claude/skills/design/` | yes |
| `skills/devops-infrastructure/` | `.claude/skills/devops-infrastructure/` | yes |
| `skills/frontend/` | `.claude/skills/frontend/` | yes |
| `skills/git/` | `.claude/skills/git/` | yes |
| `skills/javascript-engineering/` | `.claude/skills/javascript-engineering/` | yes |
| `skills/mobile-development/` | `.claude/skills/mobile-development/` | yes |
| `skills/product-engineering/` | `.claude/skills/product-engineering/` | yes |
| `skills/python-engineering/` | `.claude/skills/python-engineering/` | yes |
| `skills/rust-engineering/` | `.claude/skills/rust-engineering/` | yes |
| `skills/solidity-engineering/` | `.claude/skills/solidity-engineering/` | yes |
| `skills/system-design/` | `.claude/skills/system-design/` | yes |
| `skills/testing/` | `.claude/skills/testing/` | yes |
| `skills/typescript-engineering/` | `.claude/skills/typescript-engineering/` | yes |

The `references/` subdirectory inside each skill comes along with it. It is not auto-loaded — only `SKILL.md` is presented to the model as the trigger. References are opened by explicit read, which is exactly the depth-on-demand behaviour `RULEBOOK/CORE.md` §2.2 requires.

---

## 3. Copy or symlink

Both work. They fail differently.

| | Symlink (`.claude/skills/<n>` → `skills/<n>`) | Copy |
|---|---|---|
| Single source of truth | Yes. Edit the AOS repo, every project sees it immediately. | No. Each project holds a snapshot. |
| Survives the repo moving | **No.** A relative symlink breaks the moment the AOS repo is moved, renamed, or cloned elsewhere. The skill silently disappears from the harness's list, and the model does not know it ever existed. | Yes. The copy has no dependency on the AOS location. |
| Survives the project being copied | No. Copy the project to another machine, a colleague's clone, or a CI checkout and the link dangles. | Yes. |
| Update cost | `git pull` in the AOS repo. One action, all projects. | Re-run `install.ps1` in every project. A skill can drift silently for months. |
| Platform | Windows requires Developer Mode or an elevated shell for `New-Item -ItemType SymbolicLink`. Without it, symlink creation fails. | Works everywhere, no privileges. |
| Auditable in git | The symlink is a link; `git log` in the project shows no skill history. | Real files; the project's history records which skill version it shipped with. |

**Recommendation:** symlink for a single developer who works in one place and keeps the AOS repo on disk permanently — the update cost of copying across several projects is the dominant risk. **Copy** for anything shared, anything in CI, anything on a machine you do not control, or any project whose history must be self-contained. Drift is the cost of copying; dangling links are the cost of symlinking, and a dangling link is worse because it is invisible.

A compromise: symlink `.claude/skills/` for daily work and commit a copy at release time, so the released project does not depend on the AOS repo. `install.ps1 -SkillsMode Copy -Force` produces that snapshot.

---

## 4. What must never be done

- **Do not edit a `SKILL.md` inside `.claude/skills/` to suit a project.** Under the symlink model you would be editing the AOS repo itself. `RULEBOOK/CORE.md` §5.3: adapters change how documents are loaded, never what they say. Project-specific guidance belongs in the project's `CLAUDE.md`, which is the project's own file, not the AOS's.
- **Do not delete `references/` to save space.** `SKILL.md` §14 names the references the skill requires; a skill with its references removed is a trigger with no content behind it.
- **Do not rename a skill directory** to fit a project convention. The harness matches on `name:` in the frontmatter and the directory name; renaming one without the other breaks discovery.
- **Do not build a combined "all skills" file** to avoid loading. That is the failure mode `RULEBOOK/CORE.md` §2.2 exists to prevent.

---

## 5. The description is the whole mechanism

If the harness truncates or rejects a `description:` that is too long, do not shorten the AOS file. Options, in order of preference:

1. Load the skill by reading its `SKILL.md` path directly from the task — the file is the artifact; the harness trigger is a convenience.
2. Keep the AOS file untouched and reduce the *set* of installed skills to the ones the project's domain actually uses. Fewer, sharper triggers beat nineteen blunt ones.

Both are transport decisions. Editing the description to say something the file does not say is not.