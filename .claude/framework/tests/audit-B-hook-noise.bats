#!/usr/bin/env bats
# audit-B-hook-noise.bats — fleet audit 2026-10-12, WP2 hook noise (unit B):
#   C4 enforce-state-update: untracked state files, no-work / post-compact skip
#   (C5 framework-drift-guard: hook removed from the plugin 2026-12)

load helpers

CORE="$FW_REPO_ROOT/plugins/ccmaf"

setup() {
  [ -d "$CORE" ] || skip "plugins/ccmaf not present"
  init_repo
  mark_ccmaf_v2
}

corehook() { # corehook <script-rel-path> <json>
  printf '%s' "$2" > "$BATS_TEST_TMPDIR/event.json"
  ( cd "$REPO" && CLAUDE_PLUGIN_ROOT="$CORE" CLAUDE_PROJECT_DIR="$REPO" \
      bash "$CORE/$1" < "$BATS_TEST_TMPDIR/event.json" )
}

arm() { printf 'class=%s\n' "$2" > "$REPO/.claude/telemetry/.task-dispatch.$1"; }
count() { printf '%s' "$2" > "$REPO/.claude/telemetry/.task-count.$1"; }

# ---------- C4 enforce-state-update ----------

seed() { # tracked code + (optionally) tracked state files, one commit
  ( cd "$REPO" && touch code.txt && { [ "${1:-}" = nostate ] || touch .claude/TASKS.md .claude/STATUS.md .claude/claude-progress.txt; } \
    && git add code.txt .claude && git commit -qm seed )
}

@test "C4a: brand-new UNTRACKED state files satisfy the gate" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed nostate
  corehook hooks/session-start-marker.sh '{"session_id":"u1"}' >/dev/null
  printf 'work\n' >> "$REPO/code.txt"
  run corehook hooks/enforce-state-update.sh '{"session_id":"u1"}'
  [ "$status" -eq 2 ]
  touch "$REPO/.claude/TASKS.md" "$REPO/.claude/STATUS.md" "$REPO/.claude/claude-progress.txt"
  run corehook hooks/enforce-state-update.sh '{"session_id":"u1"}'
  [ "$status" -eq 0 ]
}

@test "C4a: a wholly-untracked dir costs one freshness stat, not one per file (review P2-3)" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed
  corehook hooks/session-start-marker.sh '{"session_id":"d1"}' >/dev/null
  mkdir -p "$REPO/build-out"
  for i in $(seq 1 60); do : > "$REPO/build-out/f$i.o"; done
  FAKEBIN="$BATS_TEST_TMPDIR/statlog"; mkdir -p "$FAKEBIN"
  real_stat=$(command -v stat)
  printf '#!/usr/bin/env bash\necho x >> "%s/calls"\nexec "%s" "$@"\n' "$FAKEBIN" "$real_stat" > "$FAKEBIN/stat"
  chmod +x "$FAKEBIN/stat"
  PATH="$FAKEBIN:$PATH" run corehook hooks/enforce-state-update.sh '{"session_id":"d1"}'
  [ "$status" -eq 2 ]   # build-out/ is new work; state files untouched
  [ "$(wc -l < "$FAKEBIN/calls")" -lt 5 ]
}

@test "C4a: untracked state files inside a wholly-untracked dir still satisfy the gate" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed nostate
  corehook hooks/session-start-marker.sh '{"session_id":"d2"}' >/dev/null
  printf 'work\n' >> "$REPO/code.txt"
  mkdir -p "$REPO/newproj/.claude"
  touch "$REPO/newproj/.claude/TASKS.md" "$REPO/newproj/.claude/STATUS.md" "$REPO/newproj/.claude/claude-progress.txt"
  run corehook hooks/enforce-state-update.sh '{"session_id":"d2"}'
  [ "$status" -eq 0 ]
}

@test "C4b: read-only turn (no change this session) is not blocked; telemetry says skipped" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed
  corehook hooks/session-start-marker.sh '{"session_id":"r1"}' >/dev/null
  run corehook hooks/enforce-state-update.sh '{"session_id":"r1"}'
  [ "$status" -eq 0 ]
  [[ "$output" != *"STATE FILES NOT UPDATED"* ]]
  jq -s -e '[.[] | select(.hook=="stop")][-1] | .outcome=="skipped" and .outcome_class=="skipped" and .detail.reason=="no-work"' "$REPO/.claude/telemetry/events.jsonl"
}

@test "C4b: bookkeeping-only changes under .claude/ do not count as work, code under .claude/ does" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed
  corehook hooks/session-start-marker.sh '{"session_id":"b1"}' >/dev/null
  printf '{}' > "$REPO/.claude/.drift-state"
  printf 'x\n' > "$REPO/.claude/DECISIONS.md"
  run corehook hooks/enforce-state-update.sh '{"session_id":"b1"}'
  [ "$status" -eq 0 ]
  mkdir -p "$REPO/.claude/hooks" && printf 'echo\n' > "$REPO/.claude/hooks/x.sh"
  run corehook hooks/enforce-state-update.sh '{"session_id":"b1"}'
  [ "$status" -eq 2 ]
}

@test "C4b: with no earlier mark, uncommitted work from before the session does not block" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed
  printf 'pre-compact work\n' >> "$REPO/code.txt"
  touch -d '2 hours ago' "$REPO/code.txt"
  # First marker for this session id: pre-existing dirt is not its work.
  corehook hooks/session-start-marker.sh '{"session_id":"c1","source":"compact"}' >/dev/null
  run corehook hooks/enforce-state-update.sh '{"session_id":"c1"}'
  [ "$status" -eq 0 ]
  # New work after the compaction is enforced again.
  printf 'post-compact work\n' >> "$REPO/code.txt"
  run corehook hooks/enforce-state-update.sh '{"session_id":"c1"}'
  [ "$status" -eq 2 ]
}

@test "C4: one-block-per-cycle guard still holds (stop_hook_active)" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed
  corehook hooks/session-start-marker.sh '{"session_id":"g1"}' >/dev/null
  printf 'work\n' >> "$REPO/code.txt"
  run corehook hooks/enforce-state-update.sh '{"session_id":"g1","stop_hook_active":true}'
  [ "$status" -eq 0 ]
}

@test "Stop gate: STATUS.md alone is enough; TASKS and progress are not demanded" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed
  corehook hooks/session-start-marker.sh '{"session_id":"s1"}' >/dev/null
  printf 'work\n' >> "$REPO/code.txt"
  # TASKS.md + progress without STATUS.md still asks (once, and softly).
  printf 'x\n' >> "$REPO/.claude/TASKS.md"; printf 'x\n' >> "$REPO/.claude/claude-progress.txt"
  run corehook hooks/enforce-state-update.sh '{"session_id":"s1"}'
  [ "$status" -eq 2 ]
  [[ "$output" == *"if not, just finish"* ]]
  printf 'handoff\n' >> "$REPO/.claude/STATUS.md"
  run corehook hooks/enforce-state-update.sh '{"session_id":"s1"}'
  [ "$status" -eq 0 ]
}

@test "Stop gate: STATUS.md committed during the session satisfies it; a lookalike does not" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed
  corehook hooks/session-start-marker.sh '{"session_id":"s2"}' >/dev/null
  printf 'x\n' > "$REPO/DEPLOY-STATUS.md"
  ( cd "$REPO" && git add DEPLOY-STATUS.md && git commit -qm "docs: update STATUS.md" )
  run corehook hooks/enforce-state-update.sh '{"session_id":"s2"}'
  [ "$status" -eq 2 ]
  printf 'x\n' >> "$REPO/.claude/STATUS.md"
  ( cd "$REPO" && git add .claude/STATUS.md && git commit -qm "docs: status" )
  run corehook hooks/enforce-state-update.sh '{"session_id":"s2"}'
  [ "$status" -eq 0 ]
}

@test "session marker: compact and resume keep the mark while uncommitted work exists" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  seed
  for src in compact resume; do
    rm -f "$REPO"/.claude/.session-start-commit.*
    printf '%s\nstarted=1000\n' "$(git -C "$REPO" rev-parse HEAD)" > "$REPO/.claude/.session-start-commit.k1"
    printf 'pre-compact work\n' >> "$REPO/code.txt"
    corehook hooks/session-start-marker.sh "{\"session_id\":\"k1\",\"source\":\"$src\"}" >/dev/null
    grep -q '^started=1000$' "$REPO/.claude/.session-start-commit.k1"
    run corehook hooks/enforce-state-update.sh '{"session_id":"k1"}'
    [ "$status" -eq 2 ]
  done
  # Only bookkeeping dirty: nothing to protect, so the mark is refreshed.
  ( cd "$REPO" && git checkout -q -- code.txt )
  printf 'x\n' >> "$REPO/.claude/TASKS.md"
  corehook hooks/session-start-marker.sh '{"session_id":"k1","source":"compact"}' >/dev/null
  ! grep -q '^started=1000$' "$REPO/.claude/.session-start-commit.k1"
}

@test "session marker: sweeps stale dispatch markers, keeps fresh ones" {
  seed
  touch -d '4 days ago' "$REPO/.claude/telemetry/.task-dispatch.TASK-1" "$REPO/.claude/telemetry/.task-count.TASK-1"
  touch "$REPO/.claude/telemetry/.task-dispatch.TASK-2"
  corehook hooks/session-start-marker.sh '{"session_id":"m1"}' >/dev/null
  [ ! -e "$REPO/.claude/telemetry/.task-dispatch.TASK-1" ]
  [ ! -e "$REPO/.claude/telemetry/.task-count.TASK-1" ]
  [ -e "$REPO/.claude/telemetry/.task-dispatch.TASK-2" ]
}

@test "hooks.json: nothing registered per prompt or after tool calls; attended guard exits before any script" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  for p in ccmaf ccmaf-kernel; do
    jq -e '.hooks | (has("PostToolUse") or has("UserPromptSubmit")) | not' "$FW_REPO_ROOT/plugins/$p/hooks/hooks.json"
  done
  cmd=$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$CORE/hooks/hooks.json" | tr -d '\r')
  # Attended: succeeds even with a plugin root that does not exist.
  run env -u CLAUDE_UNATTENDED CLAUDE_PROJECT_DIR="$REPO" CLAUDE_PLUGIN_ROOT=/nonexistent bash -c "$cmd" </dev/null
  [ "$status" -eq 0 ]
  # Unattended: the real guard runs and denies a question.
  run env CLAUDE_UNATTENDED=1 CLAUDE_PROJECT_DIR="$REPO" CLAUDE_PLUGIN_ROOT="$CORE" bash -c "$cmd" <<< '{"tool_name":"AskUserQuestion","tool_input":{}}'
  [ "$status" -eq 2 ]
}
