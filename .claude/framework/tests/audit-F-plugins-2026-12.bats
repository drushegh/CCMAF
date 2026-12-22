#!/usr/bin/env bats
# Plugin audit 2026-12-22 (TASK-220..226): one test per defect fixed. No network
# and no model: curl, eslint and codex are stubs.
load helpers

setup() {
  # The tests/ dir-mirror ships to consumers that do not carry the plugin family.
  [ -f "$FW_REPO_ROOT/plugins/advisors/.claude-plugin/plugin.json" ] || skip "no plugins/ tree"
  init_repo
  P="$FW_REPO_ROOT/plugins"; V="$FW_REPO_ROOT/.claude"
  BIN="$BATS_TEST_TMPDIR/bin"; mkdir -p "$BIN"
}

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$1"; chmod +x "$1"; }

# ---------- devhooks: lint ----------

lint() { ( cd "$REPO" && CLAUDE_POSTEDIT_FILE="$1" CLAUDE_POSTEDIT_ROOT="$REPO" bash "$2" ); }

seed_eslint() { # <stub body>
  mkdir -p "$REPO/node_modules/.bin"; echo '{}' > "$REPO/package.json"; echo 'x' > "$REPO/a.ts"
  stub "$REPO/node_modules/.bin/eslint" "$1"
  stub "$BIN/npx" 'shift; exec "./node_modules/.bin/$@"'
  export PATH="$BIN:$PATH"
}

@test "auto-lint: findings from an ESLint without the compact formatter reach the model" {
  seed_eslint 'case "$*" in *--format*) echo "formatter not found" >&2; exit 2;; esac; echo "1:1 error no-undef"; exit 1'
  for h in "$P/devhooks/hooks/auto-lint.sh" "$V/hooks/auto-lint.sh"; do
    run lint "$REPO/a.ts" "$h"
    [ "$status" -eq 0 ]
    [[ "$output" == *"no-undef"* ]]
  done
}

@test "auto-lint: an ESLint that cannot run says so; a missing config stays quiet; old ESLint is retried" {
  h="$P/devhooks/hooks/auto-lint.sh"
  seed_eslint 'echo "Cannot find plugin foo" >&2; exit 2'
  run lint "$REPO/a.ts" "$h"
  [[ "$output" == *"NOT linted"*"Cannot find plugin foo"* ]]
  seed_eslint "echo \"ESLint couldn't find an eslint.config.(js|mjs|cjs) file.\" >&2; exit 2"
  run lint "$REPO/a.ts" "$h"
  [ -z "$output" ]
  seed_eslint 'case "$*" in *no-warn-ignored*) echo "Invalid option --no-warn-ignored" >&2; exit 2;; esac; echo "2:2 error semi"; exit 1'
  run lint "$REPO/a.ts" "$h"
  [[ "$output" == *"error semi"* ]]
  seed_eslint 'echo "DeprecationWarning: punycode" >&2; exit 0'
  run lint "$REPO/a.ts" "$h"
  [ -z "$output" ]
}

@test "auto-lint: clippy is opt-in and runs in the folder that holds Cargo.toml" {
  h="$P/devhooks/hooks/auto-lint.sh"
  mkdir -p "$REPO/crate/src"; echo > "$REPO/crate/Cargo.toml"; echo > "$REPO/crate/src/m.rs"; echo > "$REPO/loose.rs"
  stub "$BIN/cargo" 'echo "ran in $(basename "$PWD")"'
  export PATH="$BIN:$PATH"
  run lint "$REPO/crate/src/m.rs" "$h"
  [ -z "$output" ]
  CLAUDE_RUST_LINT=1 run lint "$REPO/crate/src/m.rs" "$h"
  [[ "$output" == *"ran in crate"* ]]
  CLAUDE_RUST_LINT=1 run lint "$REPO/loose.rs" "$h"
  [ -z "$output" ]
}

# ---------- devhooks: dependency check ----------

deps() { ( cd "$REPO" && PATH="$BIN:$PATH" CLAUDE_POSTEDIT_FILE="$REPO/package.json" CLAUDE_POSTEDIT_ROOT="$REPO" bash "$1" ); }

@test "verify-deps: local and git sources are never looked up; an alias checks the real package" {
  cat > "$REPO/package.json" <<'J'
{ "dependencies": {
  "ours": "workspace:*",
  "lib": "file:../lib",
  "forked": "someone/repo#main",
  "react-old": "npm:react@18.0.0",
  "scoped-old": "npm:@acme/ui@2",
  "nope": "^1.0.0"
} }
J
  export URLS="$BATS_TEST_TMPDIR/urls"
  stub "$BIN/curl" 'u="${@: -1}"; echo "$u" >> "$URLS"; case "$u" in */nope) printf 404;; *) printf 200;; esac'
  for h in "$P/devhooks/hooks/verify-deps.sh" "$V/hooks/verify-deps.sh"; do
    : > "$URLS"; rm -f "$REPO/.claude/.dep-verification-issues.md"
    run deps "$h"
    [ "$status" -eq 0 ]
    [ "$(grep -c . "$URLS")" -eq 3 ]
    grep -q '/react$' "$URLS"
    grep -q '/@acme%2Fui$' "$URLS"
    grep -q 'MISSING.*nope' "$REPO/.claude/.dep-verification-issues.md"
    ! grep -qE 'ours|forked|lib@' "$REPO/.claude/.dep-verification-issues.md" || false
  done
}

@test "verify-deps: offline, only the first dependency waits for the network" {
  printf '{ "dependencies": {\n "a1": "1",\n "b2": "1",\n "c3": "1"\n} }\n' > "$REPO/package.json"
  export URLS="$BATS_TEST_TMPDIR/urls"; : > "$URLS"
  stub "$BIN/curl" 'echo x >> "$URLS"; printf 000; exit 6'
  run deps "$P/devhooks/hooks/verify-deps.sh"
  [ "$(grep -c . "$URLS")" -eq 1 ]
  [ "$(grep -c UNVERIFIED "$REPO/.claude/.dep-verification-issues.md")" -eq 3 ]
}

# ---------- advisors ----------

seed_registry() {
  cat > "$REPO/.claude/advisors.toml" <<'T'
[providers.codex]   # the CLI
version_pin = "0.144.1"
timeout_min = 1
[advisors.sol] # design
provider = "codex"
model = "gpt-test"
effort = "high"
[modes] # which one is on
active = "w"
[modes.w] # note
reviewer = "sol"
T
}

@test "advisors registry: a comment after a section header does not disable the section" {
  seed_registry
  for l in "$P/advisors/scripts/advisors-lib.sh" "$P/media/scripts/advisors-lib.sh" "$V/framework/advisors/advisors-lib.sh"; do
    run bash -c "cd '$REPO' && source '$l' && f='$REPO/.claude/advisors.toml' && registry_get modes active \"\$f\" && registry_get advisors.sol model \"\$f\" && registry_advisors \"\$f\""
    [ "$output" = "$(printf 'w\ngpt-test\nsol')" ]
  done
}

seed_watch() { # commits app.txt plus <file> holding <text> under TASK-7
  seed_registry
  echo code > "$REPO/app.txt"; printf '%s\n' "$2" > "$REPO/$1"
  git -C "$REPO" add -f app.txt "$1"; git -C "$REPO" commit -qm "feat: x (TASK-7)"
}
watch() { ( cd "$REPO" && HOME="$BATS_TEST_TMPDIR/nohome" CODEX_BIN="$BIN/none" bash "$1" reviewer TASK-7 ); }
WATCHERS() { printf '%s\n' "$P/advisors/scripts/watcher.sh" "$V/framework/advisors/watcher.sh"; }

@test "watcher: without the recorded training opt-out no brief is written" {
  seed_watch other.txt hello
  for w in $(WATCHERS); do
    run watch "$w"
    [[ "$output" == *"DEGRADED"*"opt-out not confirmed"* ]]
    [ ! -s "$REPO/_advisors/watch-task-7-reviewer/conversation.md" ]
  done
}

@test "watcher: env files stay out of the brief; a credential in code or an oversized diff stops it" {
  seed_watch prod.env "DUMMY_VALUE=leak-me-not"; touch "$REPO/.claude/.codex-training-optout-confirmed"
  for w in $(WATCHERS); do
    run watch "$w"
    c="$REPO/_advisors/watch-task-7-reviewer/conversation.md"
    grep -q 'app.txt' "$c"
    ! grep -qE 'leak-me-not|prod\.env' "$c" || false
    rm -rf "$REPO/_advisors"
    WATCHER_MAX_BYTES=10 run watch "$w"
    [[ "$output" == *"over the 10 limit"* ]]
    [ ! -s "$c" ]
  done
  # Assembled here so this file never holds a credential-shaped string.
  printf 'k = "%s%s"\n' "AKIA" "ABCDEFGHIJKLMNOP" > "$REPO/conf.py"
  git -C "$REPO" add conf.py; git -C "$REPO" commit -qm "feat: y (TASK-7)"
  for w in $(WATCHERS); do
    rm -rf "$REPO/_advisors"
    run watch "$w"
    [[ "$output" == *"appears to contain a credential"* ]]
    [[ "$output" != *"ABCDEFGHIJKLMNOP"* ]]
    [ ! -s "$REPO/_advisors/watch-task-7-reviewer/conversation.md" ]
  done
}

@test "watcher: a credential at the top of a large diff, in a folder or in the claims file is caught" {
  seed_watch other.txt hello; touch "$REPO/.claude/.codex-training-optout-confirmed"
  mkdir -p "$REPO/secrets"; echo "folder-leak" > "$REPO/secrets/prod.yaml"; echo "export envrc-leak" > "$REPO/.envrc"
  git -C "$REPO" add -f secrets .envrc; git -C "$REPO" commit -qm "feat: z (TASK-7)"
  sed -i 's,^reviewer = .*,&\nverifier = "sol",' "$REPO/.claude/advisors.toml"
  key="AKIA""ABCDEFGHIJKLMNOP"
  for w in $(WATCHERS); do
    rm -rf "$REPO/_advisors"; run watch "$w"
    c="$REPO/_advisors/watch-task-7-reviewer/conversation.md"
    grep -q '2 changed file(s) are NOT shown' "$c"
    ! grep -qE 'folder-leak|envrc-leak' "$c" || false
    echo "see $key" > "$REPO/claims.md"
    run bash -c "cd '$REPO' && HOME='$BATS_TEST_TMPDIR/nohome' CODEX_BIN='$BIN/none' bash '$w' verifier TASK-7 claims.md"
    [[ "$output" == *"appears to contain a credential"* ]]
    [ ! -e "$REPO/_advisors/watch-task-7-verifier/conversation.md" ]
  done
  { echo "$key"; for i in $(seq 1 3000); do echo "line $i of ordinary text that makes this diff long"; done; } > "$REPO/aaa.txt"
  git -C "$REPO" add aaa.txt; git -C "$REPO" commit -qm "feat: big (TASK-7)"
  for w in $(WATCHERS); do
    run watch "$w"
    [[ "$output" == *"appears to contain a credential"* ]]
  done
}

@test "codex-run: a blank version pin stops before the consult and prints the line to add" {
  seed_registry; sed -i 's/^version_pin.*/version_pin = ""/' "$REPO/.claude/advisors.toml"
  touch "$REPO/.claude/.codex-training-optout-confirmed"
  mkdir -p "$BATS_TEST_TMPDIR/ch" "$REPO/_advisors/t"; echo '{"tokens":{"access_token":"x"}}' > "$BATS_TEST_TMPDIR/ch/auth.json"; echo b > "$REPO/_advisors/t/conversation.md"
  stub "$BIN/codex" 'if [ "$1" = --version ]; then echo "codex-cli 0.144.1"; else echo ran >> "'"$BATS_TEST_TMPDIR"'/ran"; fi'
  for r in "$P/advisors/scripts/codex-run.sh" "$V/framework/advisors/codex-run.sh"; do
    run bash -c "cd '$REPO' && PATH='$BIN':\"\$PATH\" CODEX_HOME='$BATS_TEST_TMPDIR/ch' bash '$r' sol t NONCE-1"
    [ "$status" -eq 3 ]
    [[ "$output" == *'version_pin = "0.144.1"'* ]]
    [ ! -e "$BATS_TEST_TMPDIR/ran" ]
  done
}

# ---------- kernel ----------

wave() { ( cd "$REPO" && CCMAF_WAVE_GUARD=1 CLAUDE_PROJECT_DIR="$REPO" bash "$P/ccmaf-kernel/scripts/wave-guard.sh" ) <<< "$(jq -cn --arg c "$1" '{tool_input:{command:$c}}')"; }

@test "wave-guard: a quoted message may mention a screened command; a quoted dot is still a sweep" {
  mkdir -p "$REPO/.claude/telemetry"; touch "$REPO/.claude/telemetry/.task-dispatch.TASK-1" "$REPO/.claude/telemetry/.task-dispatch.TASK-2"
  run wave 'git commit -m "docs: rules; git stash is banned" -- a.md'
  [ "$status" -eq 0 ]
  run wave 'git add "."'
  [ "$status" -eq 2 ]
  run wave 'git commit -m "x" -- a.md; git stash'
  [ "$status" -eq 2 ]
  # Apostrophes in two messages, a comment or a multi-line message must not hide the command between.
  run wave "git commit -m \"don't\" -- a.md; git stash; echo \"can't\""
  [ "$status" -eq 2 ]
  run wave "$(printf '# don%st\ngit stash\necho %sx%s' "'" "'" "'")"
  [ "$status" -eq 2 ]
  run wave "$(printf 'git commit -m "one\ntwo" -- a.md; git stash; echo "x"')"
  [ "$status" -eq 2 ]
  run wave "$(printf 'git commit -m "one\n; git stash is banned\ntwo" -- a.md')"
  [ "$status" -eq 0 ]
}

@test "kernel context: a forked session is not given the kernel text again" {
  run bash -c "cd '$BATS_TEST_TMPDIR' && CLAUDE_PLUGIN_ROOT='$P/ccmaf-kernel' CLAUDE_PROJECT_DIR='$BATS_TEST_TMPDIR' bash '$P/ccmaf-kernel/scripts/kernel-context.sh' <<< '{\"source\":\"startup\"}'"
  [[ "$output" == *"CCMAF KERNEL"* ]]
  run bash -c "cd '$BATS_TEST_TMPDIR' && CLAUDE_PLUGIN_ROOT='$P/ccmaf-kernel' CLAUDE_PROJECT_DIR='$BATS_TEST_TMPDIR' bash '$P/ccmaf-kernel/scripts/kernel-context.sh' <<< '{\"source\":\"fork\"}'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# ---------- boot view ----------

bv() { ( cd "$REPO" && CLAUDE_PROJECT_DIR="$REPO" bash "$P/ccmaf/boot/boot-view.sh" ); }

@test "boot view: the untouched templates produce no phantom bug or decision" {
  cp "$P/ccmaf/templates/"{TASKS,STATUS,DECISIONS}.md "$P/ccmaf/templates/claude-progress.txt" "$REPO/.claude/"
  run bv
  [ "$status" -eq 0 ]
  [[ "$output" != *"XXX"* ]]
}

@test "boot view: malformed task headings are shown, not dropped or used as a section" {
  printf '## Feature Lane\n### In Progress\n#### TASK-1 no brackets\n### [TASK-2] wrong level\n#### [TASK-3] fine\n' > "$REPO/.claude/TASKS.md"
  run bv
  [ "$status" -eq 0 ]
  [[ "$output" == *"In Progress: 1"* ]]
  [[ "$output" == *"Malformed headings"*"TASK-1 no brackets"*"[TASK-2] wrong level"* ]]
}

@test "boot view: a comment that never closes in STATUS.md is reported" {
  printf '## Next Up\n1. go\n<!-- note\n## Blockers\n- PROD DOWN\n' > "$REPO/.claude/STATUS.md"
  run bv
  [[ "$output" == *"STATUS.md has an HTML comment that never closes"* ]]
}

@test "council: the transcript command joins every file without leaving the folder" {
  mkdir -p "$REPO/.claude/council/r"; cd "$REPO/.claude/council/r"
  for f in question synthesis phase1-{contrarian,first-principles,expansionist,outsider,executor} phase2-{contrarian,first-principles,expansionist,outsider,executor}; do echo "body of $f" > "$f.md"; done; echo '{"A":"x"}' > anon-map.json
  cd "$REPO"
  sed -n '/^( cd /,/^} > transcript/p' "$P/council/commands/council.md" | tr -d '\r' | sed 's/<run-id>/r/' > "$BATS_TEST_TMPDIR/join.sh"
  run bash -c ". '$BATS_TEST_TMPDIR/join.sh'; pwd"
  [[ "$output" == *"$(basename "$REPO")" ]]
  [ "$(grep -c '^body of ' .claude/council/r/transcript.md)" -eq 12 ]
}

@test "boot view: full sections plus nudges still deliver status and the blocked task" {
  mark_v2_line() { printf 'FRAMEWORK_LINE=v2\nSCAFFOLD_REV=1\n' > "$REPO/.claude/.framework-version"; }; mark_v2_line
  long='a fairly long line of text that fills the space it has been given on the board'
  { echo '## Feature Lane'; echo '### Todo'; for i in $(seq 1 9); do echo "#### [TASK-$i] $long"; done
    echo '### In Progress'; for i in $(seq 11 25); do echo "#### [TASK-$i] $long"; done
    echo '### Blocked'; echo '#### [TASK-99] the blocked one'; } > "$REPO/.claude/TASKS.md"
  { echo '## Blockers'; for i in $(seq 1 9); do echo "- blocker $i $long"; done; echo '## Next Up'; for i in $(seq 1 9); do echo "$i. step $i $long"; done; } > "$REPO/.claude/STATUS.md"
  { echo '## WIP 2026-12-22'; for i in $(seq 1 30); do echo "- note $i $long"; done; } > "$REPO/.claude/claude-progress.txt"
  printf '## 2026-12-01 - chose X\nwhy\n' > "$REPO/.claude/DECISIONS.md"
  cp -r "$P/ccmaf" "$BATS_TEST_TMPDIR/core"
  printf '#!/usr/bin/env bash\nfor i in $(seq 1 40); do echo "plugin $i has an update; run claude plugin update $i"; done\n' > "$BATS_TEST_TMPDIR/core/update/update-nudge.sh"
  run bash -c "cd '$REPO' && CLAUDE_PLUGIN_ROOT='$BATS_TEST_TMPDIR/core' CLAUDE_PROJECT_DIR='$REPO' bash '$BATS_TEST_TMPDIR/core/hooks/core-context.sh' <<< '{\"session_id\":\"s\",\"source\":\"startup\"}'"
  [ "$status" -eq 0 ]
  [ "${#output}" -lt 10000 ]
  [[ "$output" == *"blocker 1 "* ]]
  [[ "$output" == *"step 1 "* ]]
  [[ "$output" == *"note 1 "* ]]
  [[ "$output" == *"the blocked one"* ]]
}

# ---------- guard ----------

@test "guard: a self-piping function is refused whatever punctuation follows its name; a prefix is not" {
  [ -n "$PYTHON" ] || skip "no python"
  # Text only: each string is handed to the guard as JSON and never executed.
  n=boom; amp='&'
  for end in '' ' ' '$X' '`true`' '\' '""' '>/dev/null'; do
    c="$n() { $n|$n$end $amp }; $n"
    run pyrun "$HOOKS/block-dangerous-commands.py" "$(jq -cn --arg c "$c" '{tool_name:"Bash",tool_input:{command:$c}}')"
    [ "$status" -eq 2 ] || { echo "not refused: end=[$end]"; false; }
  done
  for c in 'killport() { netstat -ano | tr -s x && echo done; }; killport 3000' 'getlog() { git log | log$1 && echo; }'; do
    run pyrun "$HOOKS/block-dangerous-commands.py" "$(jq -cn --arg c "$c" '{tool_name:"Bash",tool_input:{command:$c}}')"
    [ "$status" -eq 0 ]
  done
}
