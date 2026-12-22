
<img src=".github/assets/v2/hero.webp" alt="Poster with the CCMAF title and tagline over a faint schematic of a central loop surrounded by labeled subsystem regions" width="100%" />

# CCMAF — Claude Code Multi-Agent Framework

**A team that remembers, not a chat that forgets.**

> **v2.0** — the framework now ships as Claude Code **plugins** from this repo's own
> marketplace. New projects install once and run `/ccmaf:init`; existing v1 projects get a
> one-shot, one-commit [migration](MIGRATING.md). The v1 copy-in line keeps working.
>
> **Core 2.1 (December 2026)** — fewer hooks, a shorter start-up index, a quick path for small
> tasks and much shorter agent prompts. Update with `claude plugin update ccmaf@ccmaf` (and
> `ccmaf-kernel@ccmaf`), then restart Claude Code.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![npm: ccmaf-console](https://img.shields.io/npm/v/ccmaf-console?label=ccmaf-console)](https://www.npmjs.com/package/ccmaf-console)
[![Skills catalogue](https://img.shields.io/badge/skills-CCMAF----Skills-555)](https://github.com/drushegh/CCMAF---Skills)
[![Built for Claude Code](https://img.shields.io/badge/built%20for-Claude%20Code-d97706)](https://docs.anthropic.com/en/docs/claude-code)

---

## Why this exists

Long agent-driven work fails in predictable ways. Context evaporates between sessions.
Decisions get re-litigated because nobody wrote down why. "Done" gets claimed without anyone
verifying it. Contracts agreed on Tuesday are forgotten by Thursday.

CCMAF answers each failure with a mechanism, not a resolution. The source of truth lives on
disk — a task board, a decision log, machine-readable contracts, a rolling progress file — and
hooks enforce the discipline so it does not depend on goodwill. It is built for Claude Code —
since v2.0 it ships as Claude Code plugins — and the v1 copy-in line works with any agent
runtime that reads a `CLAUDE.md`.

<img src=".github/assets/v2/img1.webp" alt="Two horizontal timelines; the top one loses its state at each session boundary, the bottom one keeps a continuous disk band, with four failure-to-mechanism arrows between them" width="100%" />
*Every failure mode of long agent work has a named mechanism on disk that answers it.*

| CCMAF is | CCMAF is not |
|---|---|
| a discipline layer for long-running agent work | an agent runtime, a model, or a hosted service |
| state files on disk, enforced by hooks | memory kept inside the context window |
| built for Claude Code (v2 = plugins) | locked in — the v1 file line works with any runtime that reads `CLAUDE.md` |
| a core plus opt-ins (Console, skills, advisors) | a bundle you must adopt whole |

## The system on one page

One map, one legend. Every region on the map is a part of this README with the same name;
the picture is the table of contents.

<img src=".github/assets/v2/sysmap.webp" alt="System map with a central session loop around a disk core, four inner subsystem regions, an outer ring of optional systems, and a color legend" width="100%" />
*The core is a loop around a disk; everything grey is optional and the loop runs without it.*

Colors mean the same thing in every diagram in this README:
**amber** — human authority · **blue** — agents · **green** — durable state on disk ·
**red** — enforcement · **grey** — opt-in systems.

> The first four sections tell you whether you want this. The rest is the complete map —
> every subsystem, one section each. Skim the diagrams and the bold lines; read the sections
> you'll use.

- [Part I — The loop](#part-i--the-loop) — one working session, and the commands that drive it
- [Part II — The memory](#part-ii--the-memory) — state files, the Cold Start Sequence, the session lifecycle
- [Part III — The work](#part-iii--the-work) — the two-lane board, the human Verify gate, contracts
- [Part IV — The team](#part-iv--the-team) — nine roles, the internal council, external advisors
- [Part V — The enforcement](#part-v--the-enforcement) — hooks, and the immune system that audits the framework itself
- [Part VI — The cockpit and the library](#part-vi--the-cockpit-and-the-library) — the Project Console and the skills library (both opt-in)
- [Part VII — Living with it](#part-vii--living-with-it) — self-updates, configuration, repository layout
- [Part VIII — The fine print](#part-viii--the-fine-print) — limits and non-goals, contributing, license

## What's in the repo

This repository is two things at once: the framework's published source, and the **plugin
marketplace** that serves it. `claude plugin marketplace add drushegh/CCMAF` makes every
plugin below installable.

| Plugin | What it carries | Standing |
|---|---|---|
| **`ccmaf-kernel`** | the safety floor: destructive-command guard, shared-tree guard for parallel agents, short dispatch rules — useful in ANY repo, scaffold or not | install first, required by core |
| **`ccmaf`** (core) | the framework itself: role agents, board/lifecycle commands, `/ccmaf:init` scaffolding, doctor, the unattended profile | the main event |
| **`advisors`** | `/fable` `/sol` `/terra` `/luna` `/consult` `/crossbench` `/mode` — multi-model second opinions with fail-closed attestation | optional |
| **`council`** | the internal five-persona panel + chairman | optional |
| **`media`** | `/image` — labeled diagrams and art via codex gpt-image, zero metered spend | optional |
| **`devhooks`** | format-on-edit, lint-on-edit, dependency verification | optional |
| **`console`** | the Claude-side bridge to the Project Console | optional |

Two companions live outside the plugins: the **Project Console** (a localhost cockpit over
your `.claude/` state; npm package [`ccmaf-console`](https://www.npmjs.com/package/ccmaf-console),
fetched on demand) and the **skills library** (per-domain standards packs synced from the
public [CCMAF---Skills](https://github.com/drushegh/CCMAF---Skills) catalogue). Both are
opt-in; nothing in the core loop depends on them.

The repo also still carries the complete v1 file tree — the copy-in install below remains
real, supported, and updateable.

## Quick start — new project

Install is two layers: plugins once per **machine**, a scaffold once per **project**.

**Once per machine — one paste:**

```bash
claude plugin marketplace add drushegh/CCMAF
claude plugin install ccmaf-kernel@ccmaf --scope user   # the safety floor — required first
claude plugin install ccmaf@ccmaf --scope user          # the core framework
# optional siblings — user-scope, inert until used; take the lot or delete any line
claude plugin install devhooks@ccmaf --scope user       # format, lint and dependency-check hooks
claude plugin install advisors@ccmaf --scope user       # cross-model advisor workbench (needs the codex CLI)
claude plugin install council@ccmaf --scope user        # /council five-advisor deliberations
claude plugin install media@ccmaf --scope user          # /image generation (needs the codex CLI)
claude plugin install console@ccmaf --scope user        # bridge to the ccmaf-console web dashboard
```

Restart your IDE or terminal once afterwards — plugins load at session start.

**Once per project** — open any git repo in Claude Code and run:

```
/ccmaf:init
```

It verifies the kernel, asks **one** batched question about optional features (Console,
watcher mode, skills sync, CI), and writes the project scaffold — your state files, your
settings, bare command aliases so `/build` and friends work unprefixed — with the v2 marker
written last. That is the entire install: no clone, no copied files. Code updates arrive via
`claude plugin update`; scaffold deltas via `/ccmaf:update`.

Every sibling is useful on its own and safe to skip — trim the paste to taste, add one
later with the same command, or remove one with `claude plugin uninstall <name>`.

<img src=".github/assets/v2/img16.webp" alt="Isometric diagram of the two v2 layers: a machine pedestal holding the kernel and core plugin cubes with five optional satellites, feeding two project boards — a new project scaffolded by /ccmaf:init, and an existing v1 project crossing a three-step migration lane with a revertible-commit loop" width="100%" />
*Plugins once per machine, a scaffold once per project — and the same migration lane for every v1 board.*

## Switching an existing v1 project

> Update the framework as usual, then accept the migration offer at your next session start
> and follow the prompts.

That one sentence is the whole human instruction; the machinery does the rest. Behind it:
the v2.0 update (additive — it deletes nothing) delivers `migrate-v2.sh`; the migration
refuses to run until the kernel and core plugins are verified installed, so the
destructive-command guard is never deleted before its replacement is active; the crossover
itself lands as **one revertible commit** — retired bundled copies deleted and tombstoned,
your `settings.json` cleaned but never clobbered, your board, decisions, contracts, and
skills byte-untouched. Then close and reopen your IDE or terminal (that's the "restart"),
tell Claude you're back, and it runs `/ccmaf:init` itself — the missing-piece flow finishes
the aliases; you never run it by hand.

The full walk, the revert path, recovering customised files, and every edge case:
**[MIGRATING.md](MIGRATING.md)**. Staying on v1 is harmless — the offer just repeats, and
the update system refuses to apply anything destructive to an un-migrated project.

<details>
<summary><b>v1 classic install (copy-in — still works, still supported)</b></summary>

```bash
# 1. Get the framework into your project
git clone https://github.com/drushegh/CCMAF
cp -r CCMAF/.claude CCMAF/CLAUDE.framework.md CCMAF/tools  your-project/
#    (tools/ carries the Console driver, tools/console.mjs)

# 2. Bootstrap the version pin — without .claude/.framework-version the update
#    check skips on every cold start and updates silently stop. This also adds
#    the framework's ephemeral files to your .gitignore.
cd your-project
bash .claude/framework/update/init-framework-version.sh

# 3. Point your project's CLAUDE.md at it (create the file if you don't have one).
#    First line:
#    @CLAUDE.framework.md

# 4. Open your-project in Claude Code.
#    The Cold Start Sequence runs itself: update check, doctor, state read, task pick.
```

</details>

**Console (opt-in)** — the localhost cockpit ([Part VI](#project-console-opt-in)):

```bash
echo latest > .claude/.console-version   # presence marks the opt-in; commit it
node tools/console.mjs start             # v1 projects; on v2 the `console` plugin (console@ccmaf) carries the driver
```

**Skills (opt-in)** — standards packs for your stack ([Part VI](#skills-library-opt-in)).
On v2, `/ccmaf:init`'s feature question offers this; the cold start also suggests it when
your stack matches the catalogue. Accepting stack-detects a starting set, writes the
`.claude/.skills-version` pin, and runs the first sync; after that the cold start only tells
you when the catalogue has moved past your pin. By hand: `bash .claude/framework/update/skills-sync.sh` (v1 line; the v2
plugin carries the same script).

Recommended starting posture: the `standard` hook profile and a small skills set matched to
your stack. Widen later.

*The authoritative operating manual on v2 is the plugin itself — an always-loaded digest of
standing rules plus per-command runbooks. On the v1 line it is
[`CLAUDE.framework.md`](CLAUDE.framework.md). Either way: this README describes; those
instruct.*

---

## Part I — The loop

### One session, start to finish

You open the project in Claude Code. Before you type anything, the
[**Cold Start Sequence**](#the-cold-start-sequence) runs: on v2 the core plugin injects its
digest of standing rules and a check table — the [**doctor**](#the-immune-system) has already
validated the wiring (hooks live, contract anchors intact, board grammar clean), the plugin-update
reminder has fired if a check is due (a periodic nudge to run `claude plugin update` — it
cannot see what version is available), and the opt-in surfaces have had their say — and
a `git pull` picks up whatever a previous session pushed, possibly from another machine. The
session also gets a short index of its memory on disk: open tasks on the
[**task board**](#the-two-lane-board), work in progress, blockers, next steps and the latest
decision titles. It opens the full files, [contracts](#contracts-that-dont-drift) included, when
the work needs them. Nothing is reconstructed from chat history, because none of it lives there.

**The process scales with the request.** A question gets an answer. A small, clear change gets
done in one session, tested, and handed to one independent reviewer. Only larger work, or
anything touching auth, money, migrations, untrusted input or a contract, goes through the full
role loop below.

For planned work, you ask it to continue from the board and say
[**`/build`**](#the-verbs-slash-commands). The [**architect**](#nine-roles-separation-enforced)
confirms the contract. The **developer** implements — and never reviews its own work.
**`/review`** hands the diff to the **reviewer**, and a **verifier** with a fresh context
checks the findings before they move the board. **`/test`** validates the result against the
contract and emits a [**verify seed**](#verify-the-human-gate) — a small JSON file listing the
feature's use-cases, waiting for a human verdict.

On long work, the session flushes its working set to a `## WIP` block in the progress file at
natural breakpoints. When an auto-compaction later rewrites the window into a summary,
that summary is treated as suspect: the session
[**reconciles**](#session-lifecycle-four-named-moments) — files are canonical for committed
facts, the summary only speaks for uncheckpointed in-flight work.

End of day: **`/wrapup`**. Everything important is externalised to the
[state files](#state-files-the-projects-memory-on-disk), committed with its task ID, and pushed.

**No push, no handoff.**

Tomorrow — same machine or a different one — the next session cold-starts, pulls, and rebuilds
the whole picture from disk. If you have opted into the [**Console**](#project-console-opt-in),
this afternoon's seed is waiting in the Verify column for your verdict, and whatever you decide
is written back as a file the agents read next pass.

Every bold noun in this story has its own section below. The rest of this README is
elaboration, not new plot.

<img src=".github/assets/v2/img3.webp" alt="Timeline of a session from cold start through the work loop to wrapup, with arrows flushing state down into a continuous disk band beneath, and a next session rehydrating from that band" width="100%" />
*The disk band never ends — sessions do. Everything important flows down before the window is lost.*

### The verbs: slash commands

Five families. Every later section links back here instead of re-listing its commands. On v2
the commands are plugin-namespaced (`/ccmaf:build`), and `/ccmaf:init` scaffolds bare aliases
so the short names below work in your project either way; the right column names the plugin
that carries each.

| Command | Purpose | Ships in |
|---|---|---|
| **Scaffold & update (v2)** | | |
| `/ccmaf:init` | scaffold a project: kernel check, one feature question, state files + aliases | `ccmaf` core |
| `/ccmaf:update` | apply scaffold deltas when the plugin's scaffold revision moves ahead | `ccmaf` core |
| **Build loop** | | |
| `/analyse` | turn a raw idea or requirement into an analysed spec | `ccmaf` core |
| `/plan` | turn a spec into board tasks — one per user story — and contracts | `ccmaf` core |
| `/build` | run the role loop over a task; UI work routes to the ui-designer | `ccmaf` core |
| `/test` | validate against contracts, write tests, emit the verify seed | `ccmaf` core |
| `/review` | reviewer verdict plus independent verification of the findings | `ccmaf` core |
| **Quality & audit** | | |
| `/reconcile` | horizontal audit across modules — duplicates, seams, drift | `ccmaf` core |
| `/board-heal` | repair board grammar and board-vs-reality coherence | `ccmaf` core |
| `/bug` | log an ad-hoc bug straight onto the board from chat | `ccmaf` core |
| `/security` | security sweep: SAST, secret scan, dependency audit | `ccmaf` core |
| `/council` | internal five-persona panel with a chairman synthesis | `council` |
| `/healthcheck` | the periodic deep audit | `ccmaf` core |
| `/housekeeping` | archive and distil aging state | `ccmaf` core |
| **External advisors** | | |
| `/fable` | advisory consult — a Claude Fable sub-model, server-attested | `advisors` |
| `/sol` `/terra` `/luna` | advisory consults — GPT-5.6 via your own codex CLI, client-attested | `advisors` |
| `/consult` | several advisors, one identical brief, one divergence map | `advisors` |
| `/mode` | show or switch which model family fills the watcher seats | `advisors` |
| `/image` | labeled diagrams, infographics, or art via codex gpt-image | `media` |
| **Session** | | |
| `/pre-compact` | deliberate checkpoint before a manual `/compact` | `ccmaf` core |
| `/post-compact` | re-anchor and reconcile after a manual `/compact` | `ccmaf` core |
| `/wrapup` | externalise, commit, push — end the session | `ccmaf` core |

---

## Part II — The memory

### State files: the project's memory on disk

Seven files under `.claude/` are the project's memory. Each has one job, and the framework is
explicit about which updates are enforced and which are convention: on v2 the Stop hook asks once,
if work was done, for `STATUS.md` to be updated, because that is the handoff the next session
reads first. Everything else is convention — no hook can judge whether a decision was made —
and the framework says so instead of pretending otherwise. (The v1 line also enforces the board
and the progress log.)

<img src=".github/assets/v2/img4.webp" alt="Seven state files as labeled nodes with one-phrase jobs; three carry padlocks marking Stop-hook enforcement, the others are marked convention" width="100%" />
*The seven files and their jobs. The three padlocks show v1 enforcement; v2 enforces `STATUS.md` only.*

| File | Job | Written | Enforced by |
|---|---|---|---|
| `TASKS.md` | the board — two lanes, full lifecycle | on every status change | convention (v1: Stop hook) |
| `STATUS.md` | who is doing what right now | at a stopping point | Stop hook |
| `claude-progress.txt` | rolling summary + recent sessions in detail | `/wrapup`; `## WIP` checkpoints mid-run | convention (v1: Stop hook) |
| `DECISIONS.md` | decisions with rationale, newest first | when a decision is made | convention |
| `ECOSYSTEM.md` | contracts — prose plus anchored machine-readable blocks | before the change that needs them | convention |
| `GOTCHAS.md` | pitfalls, by area | when one is hit | convention |
| `FRAMEWORK-SUGGESTIONS.md` | improvement ideas destined for upstream | as they surface | convention |

Real state beats described state. A decision entry:

```markdown
**2026-07-12 · TASK-214 · developer** — Sliding window over fixed window for the export
rate limit. Fixed windows allow a 2× burst at the boundary; the sliding counter costs one
extra Redis key per token. Considered: token bucket — more state, no added benefit at this scale.
```

And a mid-run checkpoint from `claude-progress.txt`, flushed before the window filled:

```markdown
## WIP
Task: TASK-214 (rate-limit the export endpoint)
Done: middleware + sliding-window counter; contract tightened to 30/min/token
Next: 429 retry-after header test; hand to tester
Decision in flight: per-token, not per-IP — IPs are shared behind the corp proxy
```

### The Cold Start Sequence

It runs unprompted at every session start. On v2 the core plugin fronts it with two compact
artifacts: a **digest** of the standing rules (always loaded, deliberately small) and a
**check table** — doctor, periodic plugin-update reminder, skills check, Console check, insights, each
with its exit code — so the session starts already knowing whether the machinery is intact
and whether anything is offering itself. Then the same spine as ever: sync (`git pull` picks
up a handoff from another machine), read state (contracts, then decisions, then the board,
status, and progress), begin (pick the highest-priority unblocked task and check the gotchas
for its area).

An empty window means disk is canonical — nothing competes with it.

<img src=".github/assets/v2/img5.webp" alt="Vertical five-phase flowchart of the cold start with branch diamonds for update-available and doctor-findings" width="100%" />
*Awareness before operation, health before work, rehydration before work selection.*

<details>
<summary>Every step, and why the order matters (the v1 line runs this same list as prose)</summary>

The ordering is deliberate: update awareness precedes operation (you should know you're behind
before you act), health precedes work (broken wiring fails silently mid-session), rehydration
precedes work selection (you can't pick the right task off a stale board), and contracts
precede implementation (boundaries first, code second).

| # | Step | Why here |
|---|---|---|
| 1 | Framework update check | know you're behind before operating; summarises new commits and asks |
| 2 | Skills + Console checks | opt-in surfaces offer themselves; never forced, throttled |
| 3 | Insights check | transcript-mined suggestions surface before new work compounds them |
| 4 | Doctor | broken hooks, missing anchors, bad board grammar — caught before work starts |
| 5 | Healthcheck reminder | the deep audit has a cadence; this keeps it honest |
| 6 | `git pull` (rehydrate) | pick up a handoff pushed from another machine |
| 7 | Read contracts (`ECOSYSTEM.md`) | boundaries before implementation |
| 8 | Read decisions (top 10, newest first) | don't re-litigate what's settled |
| 9 | Read the board (`TASKS.md`) | what work exists, in which lifecycle stage |
| 10 | Read `STATUS.md` | who's doing what; claim your own work |
| 11 | Read the rolling progress log | how the last session actually ended |
| 12 | Run init | start the dev loop; verify nothing is broken |
| 13 | Pick the highest-priority unblocked task | work selection comes after rehydration, not before |
| 14 | Check `GOTCHAS.md` for the task area | known pitfalls before the first edit |

</details>

### Session lifecycle: four named moments

Disk is the source of truth; the job at every boundary is to make sure nothing important lives
only in the volatile window. The rule depends on what is in the window when you re-ground: an
empty window means disk is canonical automatically; a summary window means competing state
exists, so you reconcile — trusting neither side blindly.

| Moment | Trigger | Action | The rule |
|---|---|---|---|
| **Checkpoint** | mid-run, at a natural breakpoint | flush the working set to `## WIP` | flush before the window does it for you |
| **Handoff** | session end — `/wrapup` | externalise, commit, **push** | no push, no handoff |
| **Rehydrate** | cold start, empty window | rebuild entirely from disk | empty window: disk is canonical |
| **Re-anchor** | after a compaction, summary window | re-read files, `git diff`, reconcile | trust files over the summary for committed facts |

Two failure branches, stated plainly. Work committed but not pushed: the next machine
rehydrates a stale board — that is why the push is part of the definition of Handoff, not a
courtesy. Summary conflicts with files: files win for committed facts (decisions, contracts,
task lifecycle), but the summary is the only record of in-flight work since the last
checkpoint — so reconcile, never discard either side wholesale.

Manual compaction is the deliberate version of moments one and four: `/pre-compact` is a
checkpoint by intent, `/post-compact` is the explicit re-anchor after the window clears.

<img src=".github/assets/v2/img6.webp" alt="Two-by-two quadrant placing Checkpoint, Handoff, Rehydrate, and Re-anchor by session boundary versus mid-session and empty versus summary window" width="100%" />
*What you do depends on what is in the window — empty means trust disk, summary means reconcile.*

---

## Part III — The work

### The two-lane board

`TASKS.md` has two lanes. Feature:
`Todo → In Progress → Ready for Review → Ready for Test → Verify → Done`. Bug-fix:
`Reported → Fixing → Verify → Done`. `Verify` is human acceptance — the stage where a person,
not an agent, signs off.

**One board task per user story. Never bundle features.**

That rule is what makes each feature its own reviewable acceptance story instead of a line
item inside an umbrella. Every commit carries its ID — `type: description (TASK-XXX)` or
`(BUG-XXX)` — and no task reaches Done without a linked commit. Board entries are
machine-read: the bracketed heading grammar and `**Field:**` markers below are parsed by
tooling and enforced by the doctor, not decoration.

```markdown
#### [TASK-214] Rate-limit the export endpoint
**Status:** Verify
**Priority:** P1
**Story:** As an API consumer, my export jobs are throttled predictably instead of failing under load.
**Commits:** feat: sliding-window rate limit on /api/export (TASK-214)
**Verify seed:** .claude/console/verify/TASK-214.json
```

<img src=".github/assets/v2/img7.webp" alt="Two swimlanes showing the feature and bug-fix lifecycles, with amber human-marked Verify stages, a commit gate before Done, and a seed flag at Ready for Test" width="100%" />
*Every gate has an owner — the reviewer opens Ready for Test, the tester opens Verify, and only a human opens Done.*

<details>
<summary>Who moves what, on what evidence</summary>

| Transition | Moved by | Evidence required |
|---|---|---|
| Todo → In Progress | developer (claims it) | `STATUS.md` updated |
| In Progress → Ready for Review | developer | linked commit with the task ID |
| Ready for Review → Ready for Test | reviewer — never the author | review findings clear; verifier confirms them |
| Ready for Test → Verify | tester | tests pass against the contract; verify seed emitted |
| Verify → Done | **human** | recorded verdict on the seed's items; linked commit exists |
| Reported → Fixing | developer | bug claimed in `STATUS.md` |
| Fixing → Verify | tester | fix committed with the bug ID and independently verified |
| Verify → Done | **human** | recorded verdict |

</details>

### Verify: the human gate

When a task passes testing and moves from Ready for Test to Verify, the tester emits one
verify-handback seed — a JSON file
per task under `.claude/console/verify/`, whose `items[]` are that feature's use-cases. The
human works through the items and records verdicts; passing moves the task to Done. Seeds are
write-once: a recorded human verdict is never clobbered. Emission is gated on
`.claude/console/` existing — absent, the tester skips it, so nothing in the core loop couples
to the Console.

Seeds and verdicts are **machine-local by default**: `/ccmaf:init` adds `.claude/console/` to
`.gitignore`, so `verify/` (seeds + verdicts) and `comments/` never reach another clone. Record
verdicts on the machine that holds them — on a fresh clone `/board-heal` backfills fresh
all-`pending` seeds, not your verdicts. To carry them across machines, un-ignore the two
directories (replace the `.claude/console/` line with `.claude/console/*`,
`!.claude/console/verify/` and `!.claude/console/comments/`) and commit them.

```json
{
  "schemaVersion": 1, "task": "TASK-214", "status": "in-review",
  "items": [
    { "id": "under-limit-ok",   "kind": "use-case", "title": "Exports under 30 req/min succeed unchanged",                      "verdict": "pending", "severity": null },
    { "id": "over-limit-429",   "kind": "use-case", "title": "The 31st request in a minute returns 429 with retry_after_seconds", "verdict": "pending", "severity": null },
    { "id": "per-token-limit",  "kind": "use-case", "title": "The limit is per token — a second token is unaffected",           "verdict": "pending", "severity": null }
  ]
}
```

Item `id`s are strings and stay stable across re-seeds (they are the reconcile key); verdicts
start as `"pending"`. The full shape — `round`, `bugId`, `noteRounds` and the verdict/severity
vocabularies — is the `verify-handback` contract in the core plugin's
`agent_docs/verify-handback.md`.

The retroactive rule covers batch and overnight builds: if many features were delivered under
one umbrella task, decompose after the fact — one board task per delivered feature, placed in
Verify, one seed each. Twenty features become twenty reviewable stories, not one unreviewable
pile. The [Console](#project-console-opt-in) renders this loop as a UI; the files alone are
enough without it.

<img src=".github/assets/v2/img8.webp" alt="Circular loop from tester to seed file to human verdict and back to disk, read by the next cold start" width="100%" />
*The human verdict becomes a file, and files are what the agents read next pass — acceptance survives the session that asked for it.*

### Contracts that don't drift

Interfaces, types, and boundaries live in `ECOSYSTEM.md` twice over: as prose, and as
machine-readable fenced blocks anchored with an HTML comment. The anchor is what tooling and
the doctor find; the block is what agents diff their work against.

**Change the contract block first — then the code.**

**On a mismatch, stop and flag. Never paper over.**

Developers may tighten or clarify a contract inline; widening one escalates to the architect.
A real anchored block, as it appears in `ECOSYSTEM.md`:

````markdown
<!-- contract:export-api status:stable -->
```yaml
endpoint: POST /api/export
auth: bearer token, scope "export"
rate_limit: 30 requests / minute / token
responses:
  202: { job_id: string }              # accepted, job queued
  429: { retry_after_seconds: int }    # over the sliding-window limit
```
````

No diagram here on purpose. The excerpt proves what a picture of it could only assert: the
anchors exist, and they are grep-able.

---

## Part IV — The team

### Nine roles, separation enforced

Four roles form the build loop — architect, developer, tester, reviewer — and five support it.
Each is a separate agent with its own tools and its own prohibitions, because the failure the
role system exists to prevent is self-grading:

**The writer never grades its own work; the doer never verifies its own claim.**

| Role | Does | Never |
|---|---|---|
| **architect** | plans features, defines contracts and module structure | writes production code |
| **developer** | implements features and fixes | reviews its own code |
| **tester** | validates against contracts, writes tests, emits verify seeds | writes production code or fixes the bugs it finds |
| **reviewer** | contract, security, and quality review | edits files |
| **verifier** | adversarially confirms or refutes another agent's claims, always in a fresh context | verifies a claim it produced |
| **researcher** | gathers cited evidence — external docs, internal git archaeology | modifies files |
| **ui-designer** | builds user-facing UI from explicit design tokens | hands off unrendered work as done |
| **ux-critic** | cognitive walkthroughs and rubric-scored visual critique | modifies files |
| **reconciler** | horizontal audit across modules — duplicates, seams, contract and convention drift | runs inside the inner build loop; fixes what it finds |

Every role loads the behavioral principles and code conventions on handoff, and consults
installed [skills](#skills-library-opt-in) for its stack before working — when a skill covers
the task area, it outranks the model's priors.

<img src=".github/assets/v2/img9.webp" alt="Two concentric rings of role agents around a task, with red crossed edges marking the forbidden self-review and self-verification moves" width="100%" />
*The crossed edges are the design — separation is enforced by role boundaries, not requested by prompt.*

### /council: the internal panel

For decisions expensive to get wrong, `/council` convenes five sub-personas — contrarian,
first-principles, executor, expansionist, outsider — each of which takes the same question
from its own angle, peer-reviews the others, and hands the lot to a chairman for synthesis
into one verdict. It is deliberately internal: every seat is Claude. That is its limit as well
as its speed, and it is exactly why the next section exists.

<img src=".github/assets/v2/img10.webp" alt="Funnel from five persona nodes through peer review into a chairman synthesis producing a single verdict, tagged internal, all Claude" width="100%" />
*Five angles, one synthesis — but every seat is the same model, which is the council's speed and its ceiling.*

### External advisors and watcher mode

The council's ceiling is that Claude reviews Claude. The advisor system breaks that ceiling by
buying second opinions from outside the model — on your own accounts, under strict rules.

`/fable` consults a Claude Fable sub-model, server-attested. `/sol`, `/terra`, and `/luna`
consult GPT-5.6 through your own codex CLI and ChatGPT subscription, client-attested.
`/consult` sends one identical brief to several seats and compiles an extractive divergence
map — disagreements first, every seat verified before a word of its answer is read. Three
rules hold for every consult: it is a fresh spawn, it is transcript- or attestation-verified,
and it is strictly advisory — an advisor never touches code or state.

> A model's own "which model are you?" is never trusted.

| Seat | Model | Runs via | Attestation |
|---|---|---|---|
| `/fable` | Claude Fable (sub-model) | your Claude Code session | server-attested |
| `/sol` | GPT-5.6 | your codex CLI + ChatGPT subscription | client-attested |
| `/terra` | GPT-5.6 | your codex CLI + ChatGPT subscription | client-attested |
| `/luna` | GPT-5.6 | your codex CLI + ChatGPT subscription | client-attested |

*Model–seat mapping verified for the framework release this README ships with (see footer);
`/mode` in your clone is always the live answer.*

**Watcher mode** (`/mode watcher-low|medium|high`) goes one step further: an open model
augments the reviewer and verifier seats as a different-provider cross-check. It sends the diff to
that provider, so it runs only after you confirm the training opt-out, leaves environment, key and
lock files out, and refuses a diff that looks like it holds a credential or is over 200 KB.

**It augments, never replaces — the Claude verdict still governs the board.**

`/image` rides the same lane: raster generation via codex gpt-image (default seat terra,
overridable), producing labeled diagrams, infographics, or art as WebP. The labeled diagrams
in this README were generated with `/image`.

All of this is bring-your-own-model and opt-in. The entire core workflow runs without any of it.

<img src=".github/assets/v2/img11.webp" alt="Provider map with Anthropic and OpenAI advisor seats, a consult fan-out to a divergence map, attestation stamps on every seat, an advisory-only border, and a watcher overlay on the reviewer and verifier" width="100%" />
*Second opinions cross a provider boundary, but authority never does — advisors advise, and the Claude verdict governs.*

---

## Part V — The enforcement

### Hooks: discipline without goodwill

Everything above describes discipline; hooks are what make it not depend on anyone's mood.
On v2 the core and kernel hooks fire at session start, before a shell command, around
compaction and at stop. None of them runs when you send a message, after a tool call, or before
an attended file read or edit, because every hook on those paths makes you wait. The kernel
carries the guard, the core carries the discipline tier (plus the guard's health monitor),
`devhooks` and `console` carry their own, and none of them are files in your repo. They still run under a profile: `minimal` keeps only the safety tier,
`standard` runs everything shipped (the default), `strict` reserves room for opt-in extras.
Most hooks can be disabled by ID (`CLAUDE_DISABLED_HOOKS`); an explicit disable always wins.
A few have no ID and run whenever their plugin is installed — see the table below.

> The destructive-command guard (`block-dangerous`) is heuristic defense-in-depth, not a
> security boundary. Its scope is narrow on purpose. It blocks commands aimed at a PROTECTED
> location — a filesystem or drive root; your home directory or anything above it (`/home`,
> `/Users`, `C:\Users`); a core system directory at the root (`/etc`, `/usr`, `/bin`, `/sbin`,
> `/lib`, `/lib64`, `/var`, `/boot`, `/opt`, macOS `/System`, `/Library`, `/Applications`,
> `/private`, `C:\Windows`, `C:\Program Files*`, `C:\ProgramData`); or a whole block device
> (`/dev/sd*`, `/dev/nvme*`, `/dev/disk*`, `\\.\PhysicalDrive*`). The blocked actions are
> recursive delete (`rm -r`, `Remove-Item -Recurse`, `rd /s`, `find -delete`, `rsync --delete`),
> moving the location (`mv`, `Move-Item`), recursive permission or owner rewrites
> (`chmod`/`chown`/`chgrp -R`, `icacls … /T` with a modifying switch, `Set-Acl -Recurse`,
> `takeown /r`), and raw disk writes or formats (`dd`, `cp`, `truncate`, `tee` or a `>` redirect
> onto a device, `mkfs`, `format`, `Format-Volume`, `Clear-Disk`), plus fork bombs. Deeper paths
> (`/usr/local/src/app`, `/var/tmp/x`) and project directories are not protected. It does NOT
> judge git (`git push --force`, `git reset --hard` and `git clean -fdx` pass) or project-level
> deletes (`rm -rf ./src` passes); gate those with the `permissions.ask` recipe under
> *Permission gating* below. A determined actor or a novel phrasing will get past it. Treat it
> as a seatbelt, not a vault door.

The safety tier — the guard and its health monitor — survives even the `minimal` profile.
On v2 the guard lives in `ccmaf-kernel`, deliberately separate from the core (its health
monitor, `guard-interpreter-check`, ships in the core): one guard copy per
machine, screening every Bash call in every repo, scaffolded or not.

<img src=".github/assets/v2/img12.webp" alt="Event-column timeline showing which hooks fire at which session events, with safety-tier hooks highlighted in red" width="100%" />
*Enforcement is positional — each hook guards one moment in the session. The diagram shows the v1 set; v2 has dropped the per-message and per-tool-call columns.*

<details>
<summary>Every shipped hook</summary>

| Hook | What it does | Ships in |
|---|---|---|
| `block-dangerous` (guard) | destructive-command guard: recursive deletes, moves and recursive chmod/chown of roots, home and core system dirs; raw disk writes; filesystem formats; fork bombs (not git operations or project-level `rm -rf`) | `ccmaf-kernel` (safety) |
| `wave-guard` | while parallel agents share one tree, blocks git commands that would sweep up another agent's work | `ccmaf-kernel` |
| `guard-interpreter-check` | reports if the guard has lost its interpreter and is silently off | `ccmaf` core (safety tier) |
| `core-context` | injects the digest + check table at session start (v2 projects only) | `ccmaf` core |
| `enforce-state` | asks once, if work was done, for `STATUS.md` to be updated before the session ends | `ccmaf` core |
| `unattended-guard` | under `CLAUDE_UNATTENDED=1`: denies interactive prompts, halts mutating tools on a doctor CRITICAL | `ccmaf` core (v2) |
| `session-start-marker` | records HEAD at session start for later re-anchor and diff | `ccmaf` core |
| `precompact-snapshot` | snapshots working state before a compaction | `ccmaf` core |
| `reanchor` | injects the reconcile directive after a compaction (auto or manual) | `ccmaf` core |
| `postcompact-archive` | archives the pre-compact snapshot | `ccmaf` core |
| `format` | auto-format dispatch by detected stack | `devhooks` |
| `lint` | lint dispatch by detected stack | `devhooks` |
| `verify-deps` | checks requested packages against the registry before install | `devhooks` |
| `console-heartbeat` | keeps the Console registry entry fresh; no-op unless opted in | `console` |
| `console-autostart` | brings an opted-in project's Console up at session start | `console` |
| `cost-tracker` | local cost telemetry (a sub-feature of `enforce-state` with its own disable ID) | `ccmaf` core |

Names in backticks are the hooks' stable names, and most of them double as their
`CLAUDE_DISABLED_HOOKS` disable ID. The exceptions: `core-context`,
`unattended-guard` and `wave-guard` have no disable ID (they can't be switched off by name).
`block-dangerous` honours only an explicit disable, never a profile.

On the v1 line the hooks live as files under `.claude/hooks/`, including four that v2 has
retired: the drift guard, the context watermark, the compaction nudge and the test-output filter.
Runaway work on v2 is limited by a stop rule in the digest, a turn limit on worker agents, and
`/ccmaf:build` checking each worker's tool count when it returns.

Tuning — profiles, per-hook disables, and the legacy opt-outs — is in the
[configuration reference](#configuration-reference).

</details>

### Unattended runs (v2)

Set `CLAUDE_UNATTENDED=1` for overnight or scripted sessions and the discipline hardens
machine-side: interactive prompts are denied instead of hanging the run, and a doctor
CRITICAL halts every mutating tool — the session can still read and triage, but it cannot
build on top of broken machinery. The halt writes a supervisor-readable file and clears
itself on the next clean session start. Halting beats "never stop": an unattended run that
ploughs past a broken guard is worse than one that stops and says why.

### The immune system

The framework audits itself on three tiers. The doctor runs at every cold start and validates
the machinery: hook wiring, contract anchors, state-file grammar, manifest paths,
board-vs-reality coherence, state-size budgets. Findings come back as CRITICAL (resolve before
continuing — broken hooks fail silently), WARNING (triage), or NAG (an advisory nudge, such as
a reconcile-cadence reminder). `/healthcheck` is the periodic deep audit across framework
integrity, code quality, contracts, and state. `/housekeeping` archives and distils aging
state so the memory stays readable.

| Tier | Cadence | Scope |
|---|---|---|
| doctor | every cold start | is the machinery intact? |
| `/healthcheck` | on demand (v2: no automatic nudge; v1: cold-start reminder every `HEALTHCHECK_REMIND_DAYS`, default 14) | is the whole project healthy? |
| `/housekeeping` | on demand | is the memory still lean? |

Two quieter organs feed the loop. Framework-insights mines the session transcript for
corrections and standing directives you keep repeating, and turns them into suggestions.
Telemetry records hook events, cost, and session efficacy — local files only; nothing leaves
the machine.

<img src=".github/assets/v2/img13.webp" alt="Pyramid of three self-audit tiers with severity chips on the doctor tier and side nodes for insights and telemetry" width="100%" />
*The framework checks its own wiring before it checks your code — every cold start, not once a quarter.*

---

## Part VI — The cockpit and the library

### Project Console (opt-in)

The Console is a localhost cockpit over your `.claude/` state — it runs on `127.0.0.1`, for
one person, with no auth, and is not a multi-user or hosted tool. It renders the board as a
kanban, the dashboard, contracts, decisions, and the `docs/` tree as a live UI, and it is the
comfortable way to work the [Verify loop](#verify-the-human-gate): your verdicts are written
back as files the agents read next pass. A machine-global tray Hub gives a fleet view across
every opted-in project on the machine.

It ships as the npm package `ccmaf-console`, fetched on demand — it is not bundled with the
framework. Opt in by answering yes to `/ccmaf:init`'s feature question (or by hand:
`echo latest > .claude/.console-version`, committed); on v2 install the `console` plugin
alongside — it carries the driver and the two lifecycle hooks that keep a running Console
fresh while you work and bring it up on cold boot.

<!-- SHOT: real Console screenshot needed — never generate -->
*Screenshot pending: the Console dashboard and kanban over a live project's `.claude/` state.*

<!-- SHOT: real Console screenshot needed — never generate -->
*Screenshot pending: the Verify flow — a seed's use-case items awaiting human verdicts.*

### Skills library (opt-in)

Skills are per-domain standards packs — senior-level engineering conventions for React, Rust,
.NET, Kubernetes, Power Platform, and other stacks — maintained in the public
[CCMAF---Skills](https://github.com/drushegh/CCMAF---Skills) catalogue and synced into
`.claude/skills/`. Setup picks a set: the skills matching your detected stack plus a few
cross-cutting ones, and you can add any other catalogue entry (`skills-sync.sh --list`
prints them all) to `SKILLS_SELECTED`. Once installed,
skills auto-trigger on file types and keywords declared in each skill's frontmatter, and every
role agent consults the relevant ones before working.

**When a skill covers the task area, it outranks the model's priors.**

Absent skills are a silent no-op, never an error — the framework runs identically with none
installed.

<img src=".github/assets/v2/img14.webp" alt="Flow from the public skills catalogue through a selection step (pictured as outdated Base, Enhanced, All, None tiers) into the project's skills directory, consulted by role agents" width="100%" />
*Standards arrive as files and load themselves when the work matches — no skill installed, nothing lost.
(The Base / Enhanced / All / None selector pictured is outdated: there are no tiers — setup
writes the stack-detected `SKILLS_SELECTED` list described above, which you edit freely.)*

---

## Part VII — Living with it

### Staying current

**On v2, code updates are plugin updates.** `claude plugin update` per plugin; the cold
start's check table carries a periodic reminder (weekly by default) to run it — a cadence nudge,
not a version comparison: there is no local way to read the latest available version, so
running the update is how you find out whether anything shipped. Nothing in your repo is
framework-owned anymore, so there is nothing for an update to overwrite. The scaffold — alias
files, templates, gitignore entries — has its own revision (`SCAFFOLD_REV`), and
`/ccmaf:update` applies scaffold deltas when the plugin moves ahead: collisions reported
loudly, consumer content never overwritten, deliberate deletions remembered via tombstones
and never recreated.

| On a v2 update | What happens |
|---|---|
| plugin code (hooks, commands, agents, doctor) | updated in the plugin cache — outside your repo entirely |
| scaffold pieces (aliases, templates) | `/ccmaf:update` applies deltas; settings changes are printed as suggestions, never auto-merged |
| your state files, your `CLAUDE.md`, your settings | never touched |
| `.github/` CI scaffold | not managed — a frozen starting point; CodeQL self-gates to skip on private repos |

**The v1 line keeps its manifest updater.** The project pins upstream with
`.framework-version`; every cold start compares and asks; updates replace only
manifest-listed files, merge hook registrations into `settings.json`, and name collisions
with customised copies loudly. The v2 crossover rides this exact mechanism — v2.0 is an
ordinary, additive v1 update that happens to carry the migration tooling, and the updater
refuses to apply any destructive later release to a project that has not migrated
([MIGRATING.md](MIGRATING.md) has the ladder in full).

<img src=".github/assets/v2/img15.webp" alt="Linear update flow from version pin through human confirmation to apply, with an additive-guarantees badge" width="100%" />
*The update system asks first and replaces only what it owns — your memory and your settings are not its to touch.*

### Configuration reference

Everything in this section is consumer-owned and survives updates. The defaults are the
recommendation; open a fold when you want a knob.

<details>
<summary>Hook profiles and environment variables</summary>

- `CLAUDE_HOOK_PROFILE=minimal|standard|strict` — `minimal` keeps only the safety tier;
  `standard` (default) runs everything shipped; `strict` adds any hooks declared at the
  strict tier.
- `CLAUDE_DISABLED_HOOKS="format,lint"` — disable hooks by stable ID regardless of profile.
  An explicit disable always wins, even for safety-tier hooks.
- Legacy per-hook opt-outs compose with the above: `CLAUDE_DEP_VERIFY=0` (skip registry
  checks), `CLAUDE_DOTNET_FORMAT=1` / `CLAUDE_DOTNET_LINT=1` (opt into slow .NET tooling),
  `CLAUDE_RUST_LINT=1` (opt into clippy on edit).
- v1 line only: `CLAUDE_SUGGEST_COMPACT_TURNS=N` (compaction-nudge cadence),
  `CLAUDE_CONTEXT_WINDOW_TOKENS=N` (window size for the watermark
  estimate; set `1000000` on a 1M-context session or the checkpoint nudge fires immediately)
  and `CLAUDE_CHECKPOINT_WATERMARK_PCT=N` (nudge threshold, default 75).

</details>

<details>
<summary>Permission gating</summary>

`settings.json` already denies reads and writes of secret paths, and the destructive-command
guard covers wipes, moves and recursive permission changes of roots, home, core system
directories and block devices — but not git operations or deletes inside the project. To require an interactive confirm before a specific
risky-but-allowed operation, add an `ask` array to `permissions` alongside `allow`/`deny`:

```json
"permissions": {
  "ask": [
    "Bash(git push --force:*)",
    "Bash(rm -rf:*)",
    "Edit(**/migrations/**)"
  ]
}
```

The exact matcher forms are Claude Code-version-specific — confirm against the permissions
documentation for your version before relying on them. Prefer this harness-native matrix over
a bespoke gate hook, which would duplicate the permission engine for marginal gain.

</details>

<details>
<summary>MCP guidance</summary>

Only enable servers you are actively using — each carries a token cost per session. Prefer CLI
tools over MCP when both exist; the CLI is almost always cheaper.

</details>

<details>
<summary>Behavioral principles and code conventions</summary>

Two documents every role agent loads on handoff: the behavioral principles (per-turn
discipline — think before coding, simplicity first, surgical changes) and the code conventions
(check for existing helpers before creating, reuse over duplication, domain language from
`ECOSYSTEM.md`). Both are framework-owned. On v2 the behavioral principles ship in the core
plugin (`agent_docs/behavioral-principles.md`, read from the plugin cache) and the code
conventions are scaffolded once into your repo as `docs/code-conventions.md` — yours to edit
from then on. On the v1 line both live under `.claude/framework/agent_docs/`.

</details>

### Repository layout

A migrated or freshly-initialised **v2 project** keeps only what is genuinely its own —
every framework mechanism lives in the plugin cache, outside the repo:

```text
your-project/
├── CLAUDE.md                     # yours — project notes; one line names the framework
├── .claude/
│   ├── TASKS.md                  # the board                    ┐
│   ├── STATUS.md                 # who's doing what             ├─ your memory —
│   ├── DECISIONS.md              # why, with rationale          │  yours, and only
│   ├── ECOSYSTEM.md              # contracts, anchored          │  yours
│   ├── GOTCHAS.md                # pitfalls                     │
│   ├── claude-progress.txt       # rolling summary + WIP        ┘
│   ├── FRAMEWORK-SUGGESTIONS.md  # feedback destined for upstream
│   ├── settings.json             # consumer-owned: permissions + statusLine (no hook registrations)
│   ├── statusline.sh             # the status line — part of YOUR scaffold now
│   ├── .framework-version        # the v2 marker (FRAMEWORK_LINE=v2 + SCAFFOLD_REV)
│   ├── commands/                 # bare aliases: /build → ccmaf:build, etc.
│   ├── specs/                    # acceptance specs written by /plan
│   └── skills/                   # opt-in, synced from the catalogue
└── docs/                         # README, code-conventions.md, architecture.md (created if absent)
```

`/ccmaf:init` does not create a `.github/` CI scaffold; if your repo already has
`.github/workflows/codeql.yml`, init only offers to disable it on a private free-tier repo.

<details>
<summary>The v1 layout (copy-in line)</summary>

```text
your-project/
├── CLAUDE.md                     # yours — first line points at CLAUDE.framework.md
├── CLAUDE.framework.md           # framework-owned operating manual (overwritten on update)
├── .claude/
│   ├── (the same seven state files — yours, never overwritten by updates)
│   ├── settings.json             # consumer-owned; hook registrations merged in
│   ├── hooks/                    # enforcement hooks (framework-owned)
│   ├── commands/                 # the slash commands
│   ├── agents/                   # the nine role definitions
│   ├── skills/                   # opt-in, synced from the catalogue
│   └── framework/                # update system, doctor, insights, tests, agent docs
├── tools/
│   └── console.mjs               # Console driver — resolves the npm package
└── .github/                      # frozen CI scaffold: CodeQL, Dependabot (self-gating)
```

</details>

---

## Part VIII — The fine print

### Limits and non-goals

Stated in the same voice as the features, because they are part of the same design.

- The destructive-command guard is heuristic defense-in-depth, not a security boundary. It
  stops accidents; it will not stop a determined actor or a sufficiently novel phrasing.
- Only three state files are hook-enforced. The decision log and contract discipline are
  convention — no hook can judge whether a decision was made. The framework narrows the gap
  between instruction and behavior; it does not close it.
- Anything a hook cannot check still relies on the model actually following its instructions.
  That reliance is smaller here than in an unstructured setup, and it is not zero.
- The Console is localhost, single-user, no auth. It is a personal cockpit, not a team
  deployment target.
- External advisors and watcher mode need your own subscriptions (codex CLI, ChatGPT). The
  core workflow runs without them, and without the Console and skills too.
- CCMAF is not an agent runtime, a model, or a hosted service. The v2 plugin line assumes
  Claude Code's plugin, hook, and command surface fully; the v1 copy-in line is the portable
  one — other runtimes get its state files and conventions, not the enforcement.

### Using, contributing, license

This public repository is a published mirror: the framework is developed privately and
republished here as clean releases. Pull requests are not merged on the mirror — an automated
workflow closes them — but Issues are read and welcome, for bugs and proposals alike. If you
adopt the framework, ideas you log in your own `FRAMEWORK-SUGGESTIONS.md` only help others if
they travel: file them as Issues here.

Licensed [MIT](LICENSE).

---

*README audited against `ccmaf` 2.1.0 (2026-12). The labeled diagrams were generated with
`/image`; the Console screenshots are still pending (placeholders in Part VI) — they will be
real captures, never generated.*

**The framework maintains itself. Disk is the source of truth.**
