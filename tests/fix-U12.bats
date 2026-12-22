#!/usr/bin/env bats
# fix-U12 regression pins: devhooks (auto-format / auto-lint / filter-test-output /
# verify-deps), checkpoint-watermark re-arm, per-session statusline cache.
# All hook runs happen inside the throwaway $REPO (helpers.bash).

load helpers

setup() {
  init_repo
  mark_ccmaf_v2
  mkdir -p "$BATS_TEST_TMPDIR/fakebin"
}

_fake() {  # _fake <name> <body...> — a fake tool on PATH that logs its argv
  cat > "$BATS_TEST_TMPDIR/fakebin/$1" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$BATS_TEST_TMPDIR/$1.log"
$2
EOF
  chmod +x "$BATS_TEST_TMPDIR/fakebin/$1"
}

# --- auto-format: prettier only when installed locally ------------------------

@test "U12 auto-format: no local prettier -> npx is never invoked (no registry fetch)" {
  mkdir -p "$REPO/web/src"
  echo '{"name":"fixture"}' > "$REPO/web/package.json"
  printf 'const x=1\n' > "$REPO/web/src/app.ts"
  _fake npx 'exit 0'
  PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run hookrun "$DEV_HOOKS/auto-format.sh" \
    "{\"tool_input\":{\"file_path\":\"$REPO/web/src/app.ts\"}}"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -f "$BATS_TEST_TMPDIR/npx.log" ]
}

@test "U12 auto-format: local prettier -> runs via npx --no, stdout stays silent" {
  mkdir -p "$REPO/web/src" "$REPO/web/node_modules/.bin"
  echo '{"name":"fixture"}' > "$REPO/web/package.json"
  touch "$REPO/web/node_modules/.bin/prettier"
  printf 'const x=1\n' > "$REPO/web/src/app.ts"
  _fake npx 'echo chatter; exit 0'
  PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run hookrun "$DEV_HOOKS/auto-format.sh" \
    "{\"tool_input\":{\"file_path\":\"$REPO/web/src/app.ts\"}}"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -q -- '--no prettier --write' "$BATS_TEST_TMPDIR/npx.log"
}

@test "U12 auto-format: a failing formatter logs outcome=failed, not formatted" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  mark_ccmaf
  printf 'x = 1\n' > "$REPO/a.py"
  _fake ruff 'exit 3'
  PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run hookrun "$DEV_HOOKS/auto-format.sh" '{"tool_input":{"file_path":"a.py"}}'
  [ "$status" -eq 0 ]
  grep -q '"hook":"format","outcome":"failed","outcome_class":"flagged"' "$REPO/.claude/telemetry/events.jsonl"
}

# --- auto-lint: findings reach the model as additionalContext ---------------------

@test "U12 auto-lint: linter output is emitted as PostToolUse additionalContext JSON" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  printf 'echo $x\n' > "$REPO/probe.sh"
  _fake shellcheck 'echo "probe.sh:1:6: warning: \"quoted\" [SC2086]"; exit 1'
  PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run hookrun "$DEV_HOOKS/auto-lint.sh" '{"tool_input":{"file_path":"probe.sh"}}'
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.hookSpecificOutput.hookEventName == "PostToolUse"'
  echo "$output" | jq -e '.hookSpecificOutput.additionalContext | test("SC2086")'
}

@test "U12 auto-lint: a clean lint prints nothing" {
  printf 'echo hi\n' > "$REPO/probe.sh"
  _fake shellcheck 'exit 0'
  PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run hookrun "$DEV_HOOKS/auto-lint.sh" '{"tool_input":{"file_path":"probe.sh"}}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# --- filter-test-output: runner arguments are allowlisted -------------------------

_ftest() {  # _ftest <command> -> sets $output to the hook's JSON
  run hookrun "$HOOKS/filter-test-output.sh" "$(jq -cn --arg c "$1" '{tool_input:{command:$c}}')"
}

# --- verify-deps: PyPI extraction ---------------------------------------------------

@test "U12 verify-deps: pyproject -> real deps (bare, extras, single-line array, poetry), no metadata keys" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  mark_ccmaf
  cat > "$REPO/pyproject.toml" <<'EOF'
[build-system]
requires = ["hatchling>=1.20"]
build-backend = "hatchling.build"

[project]
name = "demo"
version = "0.1.0"
requires-python = ">=3.11"
dependencies = ["requests", "uvicorn[standard]>=0.30"]

[tool.poetry.dependencies]
python = "^3.11"
pydantic = "^2"
EOF
  CLAUDE_DEP_VERIFY=0 VERIFY_DEPS_RETRO=1 run hookrun "$DEV_HOOKS/verify-deps.sh" '{"tool_input":{"file_path":"pyproject.toml"}}'
  [ "$status" -eq 0 ]
  local f="$REPO/.claude/.dep-verification-issues.md"
  grep -q '`requests==' "$f"
  grep -q '`uvicorn==0.30' "$f"
  grep -q '`hatchling==1.20' "$f"
  grep -q '`pydantic==' "$f"
  ! grep -qE '`(name|version|requires-python|build-backend|python)==' "$f" || false
}

@test "U12 verify-deps: requirements.txt -> bare names + extras; options/paths skipped" {
  mark_ccmaf
  printf 'requests\nuvicorn[standard]>=0.30\n-r other.txt\n--hash=sha256:abc\n./local/pkg\n' > "$REPO/requirements.txt"
  CLAUDE_DEP_VERIFY=0 VERIFY_DEPS_RETRO=1 run hookrun "$DEV_HOOKS/verify-deps.sh" '{"tool_input":{"file_path":"requirements.txt"}}'
  [ "$status" -eq 0 ]
  local f="$REPO/.claude/.dep-verification-issues.md"
  grep -q '`requests==' "$f"
  grep -q '`uvicorn==0.30' "$f"
  ! grep -q 'other.txt\|hash\|local' "$f" || false
}

# --- checkpoint-watermark: re-arm + per-session cache --------------------------------

@test "U12 statusline: dev-repo .claude/statusline.sh matches the shipped template" {
  # .claude/statusline.sh is this dev repo's live copy of the template that
  # /ccmaf:init installs. A fix made in only one of them must fail here.
  [ -f "$FW_REPO_ROOT/.claude/statusline.sh" ] || skip ".claude/statusline.sh is dev-repo only"
  cmp -s "$FW_REPO_ROOT/.claude/statusline.sh" "$FW_REPO_ROOT/plugins/ccmaf/templates/statusline.sh"
}

# --- round 2: hoisted node bins, direct references, reporter paths -------------------

@test "U12 auto-format: prettier hoisted to the repo-root node_modules is used (workspace)" {
  mkdir -p "$REPO/packages/a/src" "$REPO/node_modules/.bin"
  echo '{"name":"a"}' > "$REPO/packages/a/package.json"
  printf 'const x=1\n' > "$REPO/packages/a/src/app.ts"
  printf '#!/bin/sh\nprintf "cwd=%%s args=%%s\\n" "$PWD" "$*" >> "%s"\necho chatter\n' \
    "$BATS_TEST_TMPDIR/prettier.log" > "$REPO/node_modules/.bin/prettier"
  chmod +x "$REPO/node_modules/.bin/prettier"
  _fake npx 'exit 0'
  PATH="$BATS_TEST_TMPDIR/fakebin:$PATH" run hookrun "$DEV_HOOKS/auto-format.sh" \
    "{\"tool_input\":{\"file_path\":\"$REPO/packages/a/src/app.ts\"}}"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -q "cwd=$REPO/packages/a" "$BATS_TEST_TMPDIR/prettier.log"
  grep -q -- "--write $REPO/packages/a/src/app.ts" "$BATS_TEST_TMPDIR/prettier.log"
  [ ! -f "$BATS_TEST_TMPDIR/npx.log" ]
}

@test "U12 auto-lint: eslint hoisted to the repo-root node_modules is used (workspace)" {
  command -v jq >/dev/null 2>&1 || skip "jq not available"
  mkdir -p "$REPO/packages/a/src" "$REPO/node_modules/.bin"
  echo '{"name":"a"}' > "$REPO/packages/a/package.json"
  printf 'const x=1\n' > "$REPO/packages/a/src/app.ts"
  printf '#!/bin/sh\necho "app.ts: line 1, col 7, Error - no-unused-vars"\nexit 1\n' \
    > "$REPO/node_modules/.bin/eslint"
  chmod +x "$REPO/node_modules/.bin/eslint"
  run hookrun "$DEV_HOOKS/auto-lint.sh" "{\"tool_input\":{\"file_path\":\"$REPO/packages/a/src/app.ts\"}}"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.hookSpecificOutput.additionalContext | test("no-unused-vars")'
}

@test "U12 verify-deps: direct references and git/path inline tables are not registry-checked" {
  mark_ccmaf
  printf 'requests\nmypkg @ git+https://example.com/x/mypkg.git\nother[extra] @ file:///tmp/o\n' \
    > "$REPO/requirements.txt"
  CLAUDE_DEP_VERIFY=0 VERIFY_DEPS_RETRO=1 run hookrun "$DEV_HOOKS/verify-deps.sh" '{"tool_input":{"file_path":"requirements.txt"}}'
  [ "$status" -eq 0 ]
  local f="$REPO/.claude/.dep-verification-issues.md"
  grep -q '`requests==' "$f"
  ! grep -q 'mypkg\|other' "$f" || false
  rm -f "$f"
  printf '%s\n' '[tool.poetry.dependencies]' 'python = "^3.11"' 'pydantic = "^2"' \
    'mylib = {git = "https://example.com/mylib.git"}' \
    'locallib = { path = "../locallib", develop = true }' \
    'pinned = {version = "^1.2", optional = true}' > "$REPO/pyproject.toml"
  CLAUDE_DEP_VERIFY=0 VERIFY_DEPS_RETRO=1 run hookrun "$DEV_HOOKS/verify-deps.sh" '{"tool_input":{"file_path":"pyproject.toml"}}'
  [ "$status" -eq 0 ]
  grep -q '`pydantic==' "$f"
  grep -q '`pinned==' "$f"
  ! grep -q 'mylib\|locallib' "$f" || false
}
