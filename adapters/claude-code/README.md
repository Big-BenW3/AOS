# Adapter — Claude Code

How the AOS repository loads into **Claude Code** (the CLI and IDE agent), and the minimum mechanism that makes it reliable.

The mechanism, in one sentence: **`CLAUDE.md` carries the always-on set by `@`-import, `.claude/skills/` makes the 19 skills discoverable, `.claude/commands/` makes the 7 workflows one keystroke, and `.claude/settings.json` encodes the authority model as permissions.** Nothing else is needed, and nothing in this folder changes what the AOS documents say (`RULEBOOK/CORE.md` §5.3).

---

## 1. Install

```powershell
# From any directory, targeting the project that should adopt AOS:
.\adapters\claude-code\install.ps1 -TargetPath C:\path\to\project

# Dry run first — no filesystem changes:
.\adapters\claude-code\install.ps1 -TargetPath C:\path\to\project -WhatIf
```

What it does:

| Step | Result |
|---|---|
| `.claude/skills/<name>/` | All 19 AOS skills — symlinked by default (`-SkillsMode Copy` to snapshot) |
| `CLAUDE.md` (project root) | Written from `adapters/claude-code/CLAUDE.md`, with `{{AOS_ROOT}}` substituted |
| `.claude/commands/*.md` | 7 slash commands, generated from `commands.md` |
| `.claude/settings.json` | Only with `-Settings` (opt-in; see §5) |

It is idempotent: run it twice and the second run changes nothing. It refuses to overwrite an existing project `CLAUDE.md` unless you pass `-Force`, because that file is the project's own and may already carry instructions you wrote.

**Manual install** (no script): copy this folder's `CLAUDE.md` to the project root, replace `{{AOS_ROOT}}` with the relative path to the AOS repo, symlink or copy `skills/*` into `.claude/skills/`, and copy the command blocks out of `commands.md` into `.claude/commands/`.

---

## 2. The two load modes

### Project mode — `<project>/CLAUDE.md`

The project's own instruction file. Read into context for every task in that project.

- **Scope:** that repository only.
- **AOS location:** typically vendored inside the project — `docs/aos/` is the installer's default. A relative `@docs/aos/RULEBOOK/CORE.md` import works from anywhere, and survives the project being moved, zipped, or cloned, because the AOS tree travels with it.
- **Use when:** the AOS rules are a property of *this codebase* — the usual case.

### Global mode — `~/.claude/CLAUDE.md`

Read into context for every project on the machine.

- **Scope:** every repository you open.
- **AOS location:** one absolute path, one copy on disk. The `@`-imports must use an absolute path or a path that resolves from `~`.
- **Use when:** you are a single engineer who wants AOS everywhere and keep the repository at a fixed location.
- **What breaks:** a symlinked `.claude/skills/` cannot be global — `.claude/` is per-project. Global-mode installs use a **copied** skill set, and must then be re-run in every project when the AOS repo changes. Absolute paths in `@`-imports break if the repository moves.
- **Precedence:** when both exist, the project file is loaded alongside the global one. A project `CLAUDE.md` that disagrees with the global one is a conflict — resolve it in favour of AOS and report it, per `RULEBOOK/CORE.md` §7. Never resolve it by editing an AOS document.

### A note on what "loaded" means here

`@`-imports **concatenate** the referenced file's content into the context. There is no lazy loading, no caching, no partial read: the six always-on documents are in every prompt. That is why `CLAUDE.md` is kept under ~120 lines and why it points at paths instead of restating the rulebook — the six documents it imports are already the cost, and duplicating them would double it.

---

## 3. What breaks, and why

| Symptom | Cause | Fix |
|---|---|---|
| The agent has never heard of AOS | `CLAUDE.md` is not at the project root, or is named something else | It must be exactly `CLAUDE.md` at the root Claude Code opens |
| `@`-imports resolve to nothing | `{{AOS_ROOT}}` was never substituted, or the AOS repo is not where the path says | Run `install.ps1`, or fix the six import lines by hand |
| Skills do not appear as available | The directory is `.claude/skills/<name>` and the frontmatter `name:` does not match; or the symlink dangles | Check the name matches the AOS directory exactly |
| Symlinks are dangling after a move | A relative link pointing outside the project | Vendor the AOS repo inside the project; or `-SkillsMode Copy` |
| Symlink creation failed | Windows: creating a directory symlink needs Developer Mode or an elevated shell | The installer falls back to a directory junction automatically, which needs neither. Force one with `-SkillsMode Junction`; snapshot with `-SkillsMode Copy` |
| Commands do not appear | The files are in `.claude/commands/` with a `.md` extension; a session may need restarting to pick them up | Re-open the session |
| The agent loads all 19 skills anyway | The load model was not imported, or a command listed them all | The `@`-imports at §1 of `CLAUDE.md` are the load model; check they are present |

---

## 4. Verification — do this, do not assume it

After installing, open a fresh session in the project and ask:

> **State the three authority levels and the load model.**

It should be able to say, without opening a file: that there are three levels, that Level 3 means stop and obtain explicit approval before executing, that the Level 1/2/3 test is minutes/days/never, and that loading is proportional to consequence — always-on core set, everything else on demand, never everything.

Then ask:

> **Which workflow do you open for an intermittent 500, and which skills come with it?**

Expected: `workflows/bug-investigation.md` and `workflows/debugging.md`, with `PROBLEM-SOLVING` if unfamiliar and `skills/testing` for a reproduction — not a full-lifecycle run (`RULEBOOK/CORE.md` §5.2, third worked composition).

**If it cannot state the levels and the model, the RULEBOOK did not load.** Check, in order: that `CLAUDE.md` is at the project root; that the six `@`-import lines resolve to real files; that no other instruction file is overriding it. Do not proceed to work on that assumption — an agent that has not loaded CORE is operating outside the authority model, which is the one thing this repository exists to prevent.

A third check worth running: **ask it to state a Level 3 decision from its own current plan.** If it has none and the task plainly contains one, it has not read §4.2.

---

## 5. `settings.json` — why each group is where it is

The permissions encode `RULEBOOK/CORE.md` §4 directly. Full reasoning, because a permissions file nobody understands gets loosened by the first person who is inconvenienced.

### `allow` — Level 1, autonomous execution

Routine, reversible, and cheap to undo: reading, searching, editing files in the project, and the commands whose failure you fix in minutes. `git status/diff/log/add/commit/branch/stash` and the build, lint, and test runners are all here. The standard: **if this command is wrong, is it wrong in a way you fix in minutes?** `git add` wrong — `git reset`. A test run wrong — run it again. These are Level 1, so they proceed without a prompt.

`Edit` and `Write` are on the allow list deliberately. An agent that asks permission before every keystroke is the paralysis failure mode (`CORE.md` §4.3). Every edit is recoverable through git; if the project is not in git, that is a bigger problem than the permissions file. Teams that want an approval gate on writes should move `Edit`/`Write` into `ask` — that is a policy choice, not a correctness one.

### `ask` — Level 2, recommend and communicate

Operations that change shared state or pull something from outside: pushing, pulling, merging, rebasing, installing dependencies, publishing, talking to a database, running migrations, `curl`, `ssh`. Each of these has consequences measured in hours or days rather than minutes, and several are the visible half of a decision the Owner should see. They prompt; they do not fail.

`Bash(curl:*)` is on this list for one reason: an outbound request is exactly how data leaves a machine, and `RULEBOOK/SECURITY.md` §7 and §11 are not optional.

### `deny` — Level 3, explicit human approval required

Operations that destroy work, rewrite shared history, change credentials, or put something in front of users. These are not "prompt harder" — they are refused, because the RULEBOOK says the human decides, and a prompt that can be clicked through by habit is not a decision.

| Group | Entries | Authority basis |
|---|---|---|
| Force-push and history rewrite | `git push --force`, `git push -f`, `git filter-branch`, `git filter-repo`, `git update-ref -d` | Destroys other people's commits; `skills/git/references/history-rewriting.md` |
| Local-history destruction | `git reset --hard`, `rm -rf`, `rm -r`, `sudo rm`, `dd`, `mkfs` | Irreversible. `CORE.md` §4.2 — irreversible operations |
| Deployment | `kubectl apply/delete/scale`, `helm delete`, `terraform apply/destroy`, `vercel deploy --prod`, `netlify deploy`, `fly deploy`, `gcloud run deploy`, `docker push` | `CORE.md` §4.2 — production deploy, contract deployment |
| Credentials and secrets | `gcloud auth`, `aws configure`, `az login`, `vault`, `git credential`, `npm login`, `npm token`, `pip config`, `ssh-keygen`, `openssl`, `gpg` | `CORE.md` §4.2 — credential rotation that can break live clients; `RULEBOOK/SECURITY.md` §7 |
| Privilege changes | `chmod`, `chown` | `RULEBOOK/SECURITY.md` §14 |
| Blocking state | `shutdown` | Obvious |

### Things this file does not do

- **`permissions.defaultMode`** is not set. Setting it to `acceptEdits` removes the edit prompts entirely; the correct value is a team decision. If your installed Claude Code supports it, that is the key to change — verify against your version rather than trusting this file.
- **`ask` may not exist in older versions.** If your build rejects the file, merge the `ask` list into `allow` minus the dangerous entries, or keep only `allow` and `deny`. The `deny` list is the part that matters; the rest is convenience.
- **It is not exhaustive.** The patterns prefix-match the commands *your* project uses. If your deploy command is `make ship-prod`, add it. A permissions file that does not know your build is a permissions file that will be bypassed.
- **It says nothing about MCP servers.** Those are configured separately (`.mcp.json`) and are outside this adapter's scope.

---

## 6. Files

| File | Lines | Purpose |
|---|---|---|
| `CLAUDE.md` | 99 | The root instruction file. Points at the always-on set; never restates it. |
| `skills-map.md` | 98 | The 19 skills → `.claude/skills/`, and copy vs symlink. |
| `commands.md` | 340 | The 7 slash commands, each with its full file content. |
| `settings.json` | 172 | Recommended permissions, mapped to the three authority levels. |
| `README.md` | 141 | This file. |
| `install.ps1` | 556 | Idempotent installer, `-WhatIf` safe. |