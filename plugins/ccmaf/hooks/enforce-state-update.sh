#!/bin/bash
# Stop gate: if this session did work and STATUS.md (the handoff file) was not
# touched, ask for it ONCE, softly. TASKS.md and claude-progress.txt are not
# checked: the board moves when a status changes, and /ccmaf:wrapup writes the
# session entry. "This session" = commits after, and files modified since, the
# marker session-start-marker.sh wrote; without a usable marker it falls back
# to the last 5 commits.

# Capture the Stop hook payload (carries transcript_path) for the
# cost-tracker marker below. Drained FIRST, before lib-sourcing/gating,
# regardless of what follows — matches every other hook's habit of never
# leaving a harness write blocked on an unread pipe (see
# guard-interpreter-check.sh) — and so cost-tracking can still run
# independently even when enforce-state itself is disabled.
STOP_INPUT=$(cat 2>/dev/null || true)

# --- Profile / opt-out gate (TASK-011) -------------------------------
# Skip → exit 0 (no state-update enforcement). In minimal profile or if
# explicitly disabled, the session is not blocked at Stop.
#
# v2 adaptation: source the core plugin's OWN copy of the shared lib via
# CLAUDE_PLUGIN_ROOT (devhooks/console precedent). Inline fallback
# definition of core_active covers the lib failing to load — same shape as
# the sibling core-plugin hooks (core-context.sh /
# unattended-guard.sh).
_lib="${CLAUDE_PLUGIN_ROOT:-}/hooks/lib/hook-common.sh"
# shellcheck source=/dev/null
[ -f "$_lib" ] && . "$_lib" 2>/dev/null
if ! command -v core_active >/dev/null 2>&1; then
  core_active() {
    local f="${CLAUDE_PROJECT_DIR:-.}/.claude/.framework-version"
    [ -f "$f" ] && grep -Eq '^[[:space:]]*FRAMEWORK_LINE=v2' "$f" 2>/dev/null
  }
fi
# v2 adaptation: core activates on the v2 line in .framework-version
# (CORE-DESIGN §0), never bare presence — this is the FIRST effective act
# after sourcing the lib, ahead of the cost-tracker sub-feature AND the
# main state-enforcement logic below, so core's copy is a true zero-cost
# no-op in every v1 project (which already runs the bundled v1 hook
# unchanged) and in any non-CCMAF repo.
core_active || exit 0

# v2 adaptation (CORE-DESIGN §8): during an UNATTENDED HALT the
# unattended-guard denies every mutating tool, so demanding state-file
# updates here would deadlock the run (can't edit, can't stop). The
# exemption is LIVE, not latched (review swarm P1): it applies only while
# the doctor findings flag STILL reports CRITICAL — a stale halt file
# left after the human fixed the findings must not silently disable
# Stop-hook enforcement forever (core-context clears stale halts at the
# next session start).
#
# ONE root for every file this hook reads or writes: the project dir
# core_active just gated on. `git rev-parse --show-toplevel` is NOT used
# for paths — in a nested project (monorepo sub-dir) it names a different
# .claude/ than the one unattended-guard.sh writes the halt into and
# session-start-marker.sh writes the session marker into, which silently
# broke this exemption and the session scoping.
ROOT="${CLAUDE_PROJECT_DIR:-$PWD}"
if [ "${CLAUDE_UNATTENDED:-}" = "1" ] && [ -f "$ROOT/.claude/unattended-halt.md" ] \
   && [ -f "$ROOT/.claude/.framework-doctor-findings.md" ] \
   && head -n 10 "$ROOT/.claude/.framework-doctor-findings.md" | grep -Eq '\*\*Findings:\*\*[[:space:]]+[1-9][0-9]*[[:space:]]+CRITICAL'; then
  exit 0
fi

# One jq pass over the Stop payload: session_id (telemetry correlation,
# contract:telemetry-schema), stop_hook_active (re-block yield below),
# transcript_path (cost marker). Fail-open: no jq / non-JSON payload →
# all three stay empty and every consumer degrades exactly as before.
_sid="" STOP_ACTIVE="" _tpath=""
if command -v jq >/dev/null 2>&1; then
  {
    IFS= read -r _sid
    IFS= read -r STOP_ACTIVE
    IFS= read -r _tpath
  } < <(printf '%s' "$STOP_INPUT" | jq -r '(.session_id // ""), (.stop_hook_active // false | tostring), (.transcript_path // "")' 2>/dev/null) || true
  # git-bash jq emits CRLF on -r and `read` keeps the \r — without these
  # strips the "true" comparison and the -f test below silently fail.
  _sid="${_sid%$'\r'}"; STOP_ACTIVE="${STOP_ACTIVE%$'\r'}"; _tpath="${_tpath%$'\r'}"
fi
export CLAUDE_HOOK_SESSION_ID="$_sid"

# cost-tracker sub-feature (TASK-012): emit a per-session-end telemetry
# marker (tool-call count + transcript size) as a cheap cost proxy.
# Gated by the `cost-tracker` hook ID; runs before the state-enforcement
# exit so it fires even on turns the Stop guard would block.
emit_cost_marker() {
  command -v hook_enabled >/dev/null 2>&1 && ! hook_enabled cost-tracker normal && return 0
  command -v telemetry_emit >/dev/null 2>&1 || return 0
  git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1 || return 0
  local tool_uses=0 lines=0
  if [ -n "$_tpath" ] && [ -f "$_tpath" ]; then
    tool_uses=$(grep -c '"type":"tool_use"' "$_tpath" 2>/dev/null) || tool_uses=0
    lines=$(wc -l < "$_tpath" 2>/dev/null | tr -d ' ') || lines=0
  fi
  telemetry_emit "$ROOT" "cost-tracker" "session-end" "ok" \
    ",\"tool_uses\":${tool_uses:-0},\"transcript_lines\":${lines:-0}"
}
emit_cost_marker

command -v hook_enabled >/dev/null 2>&1 && { hook_enabled enforce-state normal || exit 0; }

# Respect stop_hook_active: Claude Code sets it in the payload when the
# Stop hook already fired (and blocked) this stop cycle. Blocking again
# would loop a session that genuinely has nothing to update (e.g. pure
# Q&A far from the last state commit). One block = one nudge — the model
# either fixed the state files or had nothing to fix.
# Fail-open: no jq / field absent → empty → enforcement runs as before.
[ "$STOP_ACTIVE" = "true" ] && exit 0

# Not a git work tree, or no commits yet (still scaffolding): nothing to scope.
git -C "$ROOT" rev-parse -q --verify HEAD >/dev/null 2>&1 || exit 0

# This session's marker. Line 1 = sha, line 2 = started=<epoch>. The name is
# keyed by session id (same sanitising as the writer) so concurrent sessions
# never read each other's.
_marker_sid=$(printf '%s' "$_sid" | tr -cd 'A-Za-z0-9._-')
SESSION_MARKER="$ROOT/.claude/.session-start-commit${_marker_sid:+.$_marker_sid}"
START_SHA="" START_EPOCH="" SESSION_SCOPED=0
if [ -f "$SESSION_MARKER" ]; then
  { IFS= read -r START_SHA; IFS= read -r START_EPOCH; } < "$SESSION_MARKER" 2>/dev/null || true
  START_SHA="${START_SHA%$'\r'}"; START_EPOCH="${START_EPOCH%$'\r'}"
  START_EPOCH="${START_EPOCH#started=}"
  case "$START_EPOCH" in *[!0-9]*) START_EPOCH="" ;; esac
  # Liveness for the writer's 7-day prune.
  touch "$SESSION_MARKER" 2>/dev/null || true
fi

# Paths only (--format=), relative to ROOT and limited to its subtree: a commit
# MESSAGE naming a state file, or another project's, must not count.
RECENT_FILES=""
if [ -n "$START_SHA" ] && git -C "$ROOT" cat-file -e "${START_SHA}^{commit}" 2>/dev/null; then
  RECENT_FILES=$(git -C "$ROOT" log --name-only --relative --format= "${START_SHA}..HEAD" 2>/dev/null)
  SESSION_SCOPED=1
else
  RECENT_FILES=$(git -C "$ROOT" log --name-only --relative --format= -5 2>/dev/null)
fi

# Uncommitted + untracked. --directory collapses a wholly-untracked dir to one
# entry (an un-ignored build tree would cost one stat per file); the second
# ls-files still names an untracked STATUS.md inside such a dir.
UNCOMMITTED=$(git -C "$ROOT" diff --name-only --relative HEAD 2>/dev/null
  git -C "$ROOT" ls-files --others --exclude-standard --directory --no-empty-directory 2>/dev/null
  git -C "$ROOT" ls-files --others --exclude-standard -- '*STATUS.md' 2>/dev/null)

# A file left dirty by an EARLIER session is not this session's work: keep only
# paths modified since this session started (or deleted / unreadable).
_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }
if [ "$SESSION_SCOPED" -eq 1 ] && [ -n "$START_EPOCH" ] && [ -n "$UNCOMMITTED" ]; then
  _fresh=""
  while IFS= read -r _p; do
    [ -n "$_p" ] || continue
    _m=""
    [ -e "$ROOT/$_p" ] && _m=$(_mtime "$ROOT/$_p")
    case "$_m" in
      ''|*[!0-9]*) _fresh="$_fresh$_p"$'\n' ;;
      *) [ "$_m" -ge "$START_EPOCH" ] && _fresh="$_fresh$_p"$'\n' ;;
    esac
  done <<EOF_UNCOMMITTED
$UNCOMMITTED
EOF_UNCOMMITTED
  UNCOMMITTED="$_fresh"
fi
ALL_CHANGES="$UNCOMMITTED
$RECENT_FILES"

# Verdict. Bookkeeping under .claude/ (board files, telemetry, dot-files) is not
# work; code under .claude/ (hooks, commands, agents) is.
VERDICT=blocked
if grep -qE '(^|/)STATUS\.md$' <<< "$ALL_CHANGES"; then
  VERDICT=passed
elif [ "$SESSION_SCOPED" -eq 1 ] \
   && ! grep -v '^[[:space:]]*$' <<< "$ALL_CHANGES" | grep -qvE '(^|/)\.claude/(\.|telemetry/|[^/]+\.(md|txt)$)|(^|/)(TASKS\.md|STATUS\.md|claude-progress\.txt)$'; then
  VERDICT=no-work
fi

if command -v telemetry_emit >/dev/null 2>&1; then
  case "$VERDICT" in
    passed)  telemetry_emit "$ROOT" "stop" "passed" "ok" ;;
    no-work) telemetry_emit "$ROOT" "stop" "skipped" "skipped" ',"detail":{"reason":"no-work"}' ;;
    blocked) telemetry_emit "$ROOT" "stop" "blocked" "blocked" ',"missing":"STATUS.md"' ;;
  esac
fi

if [ "$VERDICT" = blocked ]; then
  echo "STATE FILES NOT UPDATED: .claude/STATUS.md. Files changed this session but the handoff was not touched. If there is something the next session needs, add it in a few lines (what changed, what is open, what is next); if not, just finish. This is asked once." >&2
  exit 2
fi
exit 0
