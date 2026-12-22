# CCMAF v2 — standing session rules

The `/ccmaf:*` commands carry the workflow detail; follow the matching one when
the user asks for that work in plain words. Read
`${CLAUDE_PLUGIN_ROOT}/agent_docs/OPERATIONS.md` only for hook, permission or
unattended questions.

## Size the process to the request

- **Question, review or explanation:** answer it. No task, agents or state files.
- **Small change** (one module, clear outcome, about 40 tool calls or fewer): do
  it yourself, run the affected tests, then get one fresh `ccmaf:reviewer` pass.
  Skip that review only for docs, comments or config that cannot change
  behaviour. Never small, whatever the line count: auth, money, migrations,
  shell or untrusted input, a contract, more than one module, or an unattended
  run with no passing test gate.
- **Everything else:** use the board and `/ccmaf:plan` → `/ccmaf:build`.
- When a sensible default exists, take it and say so. Ask only when the answer
  changes the outcome and the repo cannot settle it.
- Before you build, write, review or diagnose something, check the skill list for one
  whose name fits the technology or topic and load it first. Many are listed by name
  only, so go by the name. This means subject skills, not the `/ccmaf:*` commands.
  Skip it for quick questions and trivial edits.

## State files (tracked work)

- `.claude/STATUS.md` is the handoff. Update it once at a stopping point: what
  changed, what is open, what is next. The Stop hook asks once if work was done
  and it was not touched.
- Move a task in `.claude/TASKS.md` when its status really changes. Keep
  `#### [TASK-N] Title` headings, `**Field:**` markers and `·` separators.
- `/ccmaf:wrapup` adds the `.claude/claude-progress.txt` session entry, commits
  and pushes: run it before switching machine. On long work, flush a `## WIP`
  note there at natural breakpoints.
- Lasting decisions go in `.claude/DECISIONS.md`. Change a contract in
  `.claude/ECOSYSTEM.md` before the code.
- Commits for tracked work carry the ID: `type: description (TASK-N)`.

## Delegated work

- Spawn roles as `ccmaf:<role>`. Whoever wrote the code does not review it;
  whoever made a claim does not verify it. Subagents do not move the board, and
  commit only when the brief says so.
- Contract mismatch: stop and flag it. Widening a contract goes to the architect.
- One board task per separately acceptable feature. A verify seed is written only
  when testing passes. Only the user moves Verify → Done.

## Limits

- About 40 tool calls without a passing check: stop, record where you are and
  what you would try next. Attended, tell the user. Unattended, mark the task
  Blocked with the question and move on to the next one.
- A dispatched task's budget is S≈30, M≈60, L≈120 tool calls; at the limit it
  returns `blocked: <question>`.

## Session start and compaction

- Doctor CRITICAL: resolve it first. Mention other flags in one line; do not ask.
- `git pull --ff-only`; if that fails, stop and say so. Never merge blind.
- Then do what the user asked. Pick from the board only when asked to continue.
- Before work in an area, check `.claude/GOTCHAS.md` for it.
- After a compaction, check the summary against `git status`, the newest WIP note
  and STATUS. Disk wins.
