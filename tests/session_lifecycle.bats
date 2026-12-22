#!/usr/bin/env bats
# Behavioural tests for the TASK-052 session-lifecycle hooks. Each runs inside a
# throwaway git repo (helpers.bash); hooks are pure (stdin JSON + env) →
# (exit code + stdout + local files).

load helpers

setup() {
  init_repo
  mark_ccmaf_v2
}

# A transcript whose last assistant usage sums to 210,000 context tokens
# (10k input + 0 cache-creation + 200k cache-read). Against the 200k default
# window that is ~105% → over the 75% watermark.
_write_hot_transcript() {
  printf '%s\n' \
    '{"type":"user","message":{"role":"user","content":"hi"}}' \
    '{"type":"assistant","message":{"usage":{"input_tokens":10000,"cache_creation_input_tokens":0,"cache_read_input_tokens":200000,"output_tokens":50}}}' \
    > "$REPO/transcript.jsonl"
}

# A cold transcript: ~2k tokens → ~1% → under the watermark.
_write_cold_transcript() {
  printf '%s\n' \
    '{"type":"assistant","message":{"usage":{"input_tokens":1000,"cache_creation_input_tokens":0,"cache_read_input_tokens":1000,"output_tokens":50}}}' \
    > "$REPO/transcript.jsonl"
}

# --- session-reanchor.sh (SessionStart) ------------------------------------

@test "reanchor: source=compact injects the RE-ANCHOR directive on the SessionStart channel" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  run hookrun "$CORE_HOOKS/session-reanchor.sh" '{"source":"compact","session_id":"s1"}'
  [ "$status" -eq 0 ]
  [[ "$output" == *"RE-ANCHOR"* ]]
  [[ "$output" == *"git status"* ]]
  # Pin the load-bearing channel: the injection only works on SessionStart
  # (PostCompact has no additionalContext handler — verified).
  echo "$output" | jq -e '.hookSpecificOutput.hookEventName == "SessionStart"'
}

@test "reanchor: source=startup stays silent (no injection on normal start)" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  run hookrun "$CORE_HOOKS/session-reanchor.sh" '{"source":"startup","session_id":"s1"}'
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]
}

@test "reanchor: source=resume and source=clear stay silent" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  run hookrun "$CORE_HOOKS/session-reanchor.sh" '{"source":"resume"}'
  [ "$output" = "{}" ]
  run hookrun "$CORE_HOOKS/session-reanchor.sh" '{"source":"clear"}'
  [ "$output" = "{}" ]
}

@test "reanchor: disabled -> empty object, exit 0" {
  CLAUDE_DISABLED_HOOKS=reanchor run hookrun "$CORE_HOOKS/session-reanchor.sh" '{"source":"compact"}'
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]
}

@test "reanchor: minimal profile silences it" {
  CLAUDE_HOOK_PROFILE=minimal run hookrun "$CORE_HOOKS/session-reanchor.sh" '{"source":"compact"}'
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]
}

@test "reanchor: garbage stdin -> fail-open empty object" {
  run hookrun "$CORE_HOOKS/session-reanchor.sh" 'not json {{{'
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]
}

# --- precompact-snapshot.sh (PreCompact) -----------------------------------

@test "precompact: writes the .last-compaction marker with the trigger" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  run hookrun "$CORE_HOOKS/precompact-snapshot.sh" '{"trigger":"auto","session_id":"s1"}'
  [ "$status" -eq 0 ]
  [ -f "$REPO/.claude/.last-compaction" ]
  grep -q "trigger=auto" "$REPO/.claude/.last-compaction"
}

@test "precompact: makes NO git mutation (no commit, nothing staged)" {
  ( cd "$REPO" && touch code.txt && git add -A && git commit -qm seed && echo dirty >> code.txt )
  before=$( cd "$REPO" && git rev-list --count HEAD )
  run hookrun "$CORE_HOOKS/precompact-snapshot.sh" '{"trigger":"manual"}'
  [ "$status" -eq 0 ]
  after=$( cd "$REPO" && git rev-list --count HEAD )
  [ "$before" = "$after" ]                 # no new commit
  ( cd "$REPO" && git diff --cached --quiet )   # nothing staged
}

@test "precompact: records WHICH files are dirty (filenames only, never a content patch)" {
  ( cd "$REPO" && touch code.txt && git add -A && git commit -qm seed && echo dirty >> code.txt )
  run hookrun "$CORE_HOOKS/precompact-snapshot.sh" '{"trigger":"manual"}'
  [ "$status" -eq 0 ]
  grep -q "code.txt" "$REPO"/.claude/.precompact-snapshot/status-*.txt
  # Security pin: NO content patch is ever written (a diff could carry a secret
  # out of a tracked file into a model-readable path).
  ! ls "$REPO"/.claude/.precompact-snapshot/*.patch >/dev/null 2>&1 || false
}

@test "precompact: clean committed tree -> marker still written, exit 0" {
  ( cd "$REPO" && touch code.txt && git add -A && git commit -qm seed )
  run hookrun "$CORE_HOOKS/precompact-snapshot.sh" '{"trigger":"auto"}'
  [ "$status" -eq 0 ]
  [ -f "$REPO/.claude/.last-compaction" ]
}

@test "precompact: disabled -> no marker, exit 0" {
  CLAUDE_DISABLED_HOOKS=precompact-snapshot run hookrun "$CORE_HOOKS/precompact-snapshot.sh" '{"trigger":"manual"}'
  [ "$status" -eq 0 ]
  [ ! -f "$REPO/.claude/.last-compaction" ]
}

@test "precompact: garbage stdin -> fail-open exit 0 (still writes a marker)" {
  run hookrun "$CORE_HOOKS/precompact-snapshot.sh" 'garbage{{{'
  [ "$status" -eq 0 ]
  [ -f "$REPO/.claude/.last-compaction" ]
}

# --- postcompact-archive.sh (PostCompact) ----------------------------------

@test "postcompact: archives the compact_summary text" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  run hookrun "$CORE_HOOKS/postcompact-archive.sh" '{"trigger":"manual","compact_summary":"SUMMARY-MARKER-XYZ","session_id":"s1"}'
  [ "$status" -eq 0 ]
  grep -rq "SUMMARY-MARKER-XYZ" "$REPO/.claude/.compaction-archive/"
}

@test "postcompact: missing compact_summary -> still exit 0, records placeholder" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  run hookrun "$CORE_HOOKS/postcompact-archive.sh" '{"trigger":"auto"}'
  [ "$status" -eq 0 ]
  grep -rq "no compact_summary" "$REPO/.claude/.compaction-archive/"
}

@test "postcompact: disabled -> no archive, exit 0" {
  CLAUDE_DISABLED_HOOKS=postcompact-archive run hookrun "$CORE_HOOKS/postcompact-archive.sh" '{"compact_summary":"x"}'
  [ "$status" -eq 0 ]
  [ ! -d "$REPO/.claude/.compaction-archive" ]
}

@test "postcompact: garbage stdin -> fail-open exit 0" {
  run hookrun "$CORE_HOOKS/postcompact-archive.sh" 'garbage{{{'
  [ "$status" -eq 0 ]
}

# --- checkpoint-watermark.sh (UserPromptSubmit + PostToolUse) ---------------

# --- telemetry: session-lifecycle hooks emit schema-v2 lines ----------------

@test "telemetry: reanchor emits an injected event with session_id" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  run hookrun "$CORE_HOOKS/session-reanchor.sh" '{"source":"compact","session_id":"sess-ra"}'
  [ "$status" -eq 0 ]
  line=$(grep '"hook":"reanchor"' "$REPO/.claude/telemetry/events.jsonl" | tail -1)
  echo "$line" | jq -e '.schema == 2 and .session_id == "sess-ra" and .outcome_class == "flagged"'
}
