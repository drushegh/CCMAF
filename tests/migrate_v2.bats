#!/usr/bin/env bats
# v2 migration tier (TASK-166): migrate-v2.sh run from inside the project,
# as an older copy of it was. migrate_plugin.bats covers the plugin route.
# Fully offline; synthetic upstream/consumer fixtures in $BATS_TEST_TMPDIR
# (see update_helpers.bash). The `claude` CLI is SHIMMED per test — the
# real one must never be consulted.

load update_helpers

# Synthetic retired list matching the fixture layout. Deliberately includes
# the update/ self-delete entry (ordered last by the script) and leaves
# project-hook.sh + statusline.sh unlisted (survivor + move cases).
_write_retired_list() {
  cat > "$CONSUMER/.claude/framework/update/retired-paths.txt" <<'EOF'
# synthetic retired list (test fixture)
.claude/framework/owned/
.claude/framework/update/
.claude/hooks/sample-hook.sh
.claude/commands/wrapup.md
CLAUDE.framework.md
EOF
}

# Consumer settings.json: one framework hook reg (retired), one consumer
# hook reg (survives), one retired permission + one consumer permission,
# statusLine pointing at the old hook path.
_write_settings() {
  cat > "$CONSUMER/.claude/settings.json" <<'EOF'
{
  "permissions": {
    "allow": ["Bash(bash .claude/hooks/sample-hook.sh:*)", "Bash(npm test:*)"],
    "deny": ["Read(./.env)"]
  },
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Write|Edit",
        "hooks": [
          { "type": "command", "command": "bash .claude/hooks/sample-hook.sh" },
          { "type": "command", "command": "bash .claude/hooks/project-hook.sh" }
        ]
      }
    ]
  },
  "statusLine": { "type": "command", "command": "bash .claude/hooks/statusline.sh" }
}
EOF
}

# Build the migration-ready consumer on top of the shared fixture:
# migrate-v2.sh + retired list + settings + a statusline hook file.
build_migration_consumer() {
  build_upstream
  build_consumer
  cp "$UPDATE_SRC/migrate-v2.sh" "$CONSUMER/.claude/framework/update/"
  _write_retired_list
  _write_settings
  echo "statusline v1" > "$CONSUMER/.claude/hooks/statusline.sh"
  printf '# My project\n\n@CLAUDE.framework.md\n\nProject notes.\n' > "$CONSUMER/CLAUDE.md"
  git -C "$CONSUMER" add -A
  git -C "$CONSUMER" commit -qm "migration-ready baseline"
}

# `claude` shim: good = kernel + core installed and enabled.
shim_claude_good() {
  SHIM="$BATS_TEST_TMPDIR/shim"
  mkdir -p "$SHIM"
  cat > "$SHIM/claude" <<'EOF'
#!/usr/bin/env bash
echo '[{"id":"ccmaf-kernel@ccmaf","version":"0.2.0","scope":"user","enabled":true},{"id":"ccmaf@ccmaf","version":"0.1.0","scope":"user","enabled":true}]'
EOF
  chmod +x "$SHIM/claude"
  PATH="$SHIM:$PATH"
}

# `claude` shim: broken/absent probe (empty output, exit 1).
shim_claude_broken() {
  SHIM="$BATS_TEST_TMPDIR/shim"
  mkdir -p "$SHIM"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$SHIM/claude"
  chmod +x "$SHIM/claude"
  PATH="$SHIM:$PATH"
}

migrate() { ( cd "$CONSUMER" && bash .claude/framework/update/migrate-v2.sh "$@" ); }

# --- migrate-v2.sh: refusals (fail-safe floor) ------------------------

@test "migrate-v2: refuses when the plugin floor cannot be verified - guard survives" {
  build_migration_consumer
  shim_claude_broken
  run migrate --yes
  [ "$status" -eq 4 ]
  [[ "$output" == *"REFUSING"* ]]
  [[ "$output" == *"claude plugin install ccmaf-kernel@ccmaf"* ]]
  # Nothing was deleted, nothing tombstoned.
  [ -f "$CONSUMER/.claude/hooks/sample-hook.sh" ]
  [ -f "$CONSUMER/CLAUDE.framework.md" ]
  [ ! -f "$CONSUMER/.claude/.migrate-v2-tombstone" ]
}

@test "migrate-v2: refuses on the framework dev repo" {
  build_migration_consumer
  shim_claude_good
  touch "$CONSUMER/.claude/.framework-dev-repo"
  run migrate --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"dev repo"* ]]
  [ -f "$CONSUMER/.claude/hooks/sample-hook.sh" ]
}

@test "migrate-v2: refuses on a dirty tree (no tombstone yet)" {
  build_migration_consumer
  shim_claude_good
  echo "uncommitted" > "$CONSUMER/scratch.txt"
  run migrate --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"not clean"* ]]
  [ -f "$CONSUMER/.claude/hooks/sample-hook.sh" ]
}

@test "migrate-v2: dry-run works WITHOUT the plugin floor and changes nothing" {
  build_migration_consumer
  shim_claude_broken   # the "show the plan" path must not require installs
  run migrate --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY RUN"* ]]
  [[ "$output" == *".claude/hooks/sample-hook.sh"* ]]
  [[ "$output" == *".claude/framework/owned/ (recursive)"* ]]
  [[ "$output" == *"statusline.sh"* ]]
  [ -f "$CONSUMER/.claude/hooks/sample-hook.sh" ]
  [ -f "$CONSUMER/.claude/hooks/statusline.sh" ]
  [ ! -f "$CONSUMER/.claude/.migrate-v2-tombstone" ]
  [ -z "$(git -C "$CONSUMER" status --porcelain)" ]
}

# --- migrate-v2.sh: the crossover -------------------------------------

@test "migrate-v2: happy path - deletes, tombstones, rewrites settings, moves statusline, writes the v2 line, commits" {
  build_migration_consumer
  shim_claude_good
  run migrate --yes
  [ "$status" -eq 0 ]
  # Retired paths gone (incl. the update/ self-delete).
  [ ! -f "$CONSUMER/.claude/hooks/sample-hook.sh" ]
  [ ! -f "$CONSUMER/.claude/commands/wrapup.md" ]
  [ ! -f "$CONSUMER/CLAUDE.framework.md" ]
  [ ! -d "$CONSUMER/.claude/framework/owned" ]
  [ ! -d "$CONSUMER/.claude/framework/update" ]
  # Survivors intact.
  [ -f "$CONSUMER/.claude/hooks/project-hook.sh" ]
  # Statusline moved to the scaffold slot.
  [ ! -f "$CONSUMER/.claude/hooks/statusline.sh" ]
  grep -q "statusline v1" "$CONSUMER/.claude/statusline.sh"
  # Tombstone records every retirement in manifest grammar.
  grep -qxF ".claude/framework/owned/" "$CONSUMER/.claude/.migrate-v2-tombstone"
  grep -qxF ".claude/hooks/sample-hook.sh" "$CONSUMER/.claude/.migrate-v2-tombstone"
  grep -qxF ".claude/hooks/statusline.sh" "$CONSUMER/.claude/.migrate-v2-tombstone"
  # settings.json: retired refs stripped, consumer entries kept, valid JSON.
  # bash opens the file (MSYS-path-aware); python reads stdin — a
  # Windows-native python cannot open /tmp/... MSYS paths itself.
  # python3-first: bare `python` doesn't exist on every distro (WSL Ubuntu).
  # Probe by EXECUTING: on Windows `python3` may be the Microsoft Store stub
  # (exits 49), which `command -v` alone would pick (BUG-032).
  pybin=python3; python3 -c 'import sys' >/dev/null 2>&1 || pybin=python
  "$pybin" -c "
import json, sys
s = json.load(sys.stdin)
cmds = [h['command'] for g in s.get('hooks', {}).get('PostToolUse', []) for h in g['hooks']]
assert not any('sample-hook' in c for c in cmds), cmds
assert any('project-hook' in c for c in cmds), cmds
assert 'Bash(npm test:*)' in s['permissions']['allow']
assert not any('sample-hook' in a for a in s['permissions']['allow'])
assert s['permissions']['deny'] == ['Read(./.env)']
assert s['statusLine']['command'] == 'bash .claude/statusline.sh', s['statusLine']
" < "$CONSUMER/.claude/settings.json"
  # CLAUDE.md's dangling import was commented out, project notes survive.
  ! grep -Eq '^@CLAUDE\.framework\.md' "$CONSUMER/CLAUDE.md" || false
  grep -q "retired by migrate-v2" "$CONSUMER/CLAUDE.md"
  grep -q "Project notes." "$CONSUMER/CLAUDE.md"
  # v2 line written exactly once (upsert, no duplicates); one clean commit.
  [ "$(grep -cE '^FRAMEWORK_LINE=' "$CONSUMER/.claude/.framework-version")" -eq 1 ]
  grep -Eq '^FRAMEWORK_LINE=v2$' "$CONSUMER/.claude/.framework-version"
  grep -Eq '^SCAFFOLD_REV=1' "$CONSUMER/.claude/.framework-version"
  [ -z "$(git -C "$CONSUMER" status --porcelain)" ]
  git -C "$CONSUMER" log -1 --format=%s | grep -q "migrate to CCMAF v2"
}

@test "migrate-v2: clean v2 tree without a tombstone is a plain no-op" {
  build_migration_consumer
  shim_claude_good
  echo "FRAMEWORK_LINE=v2" >> "$CONSUMER/.claude/.framework-version"
  git -C "$CONSUMER" add -A && git -C "$CONSUMER" commit -qm "hand-v2"
  run migrate --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"already on the v2 line"* ]]
  [ -f "$CONSUMER/.claude/hooks/sample-hook.sh" ]   # nothing touched
}

@test "migrate-v2: FINALIZE - a v2 tree with a stray update/ + tombstone is finished, not re-migrated" {
  build_migration_consumer
  shim_claude_good
  run migrate --yes
  [ "$status" -eq 0 ]
  # Simulate the crash-after-v2-line window: update/ back on disk (dirty).
  mkdir -p "$CONSUMER/.claude/framework/update"
  cp "$UPDATE_SRC/migrate-v2.sh" "$CONSUMER/.claude/framework/update/"
  run migrate --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"FINALIZE"* ]]
  [ ! -d "$CONSUMER/.claude/framework/update" ]
  [ -z "$(git -C "$CONSUMER" status --porcelain)" ]
}

@test "migrate-v2: resumes an interrupted run (tombstone + dirty tree)" {
  build_migration_consumer
  shim_claude_good
  # Simulate a crash mid-deletion: tombstone written, one path already gone,
  # tree dirty, v2 line absent.
  printf '# tombstone\n.claude/hooks/sample-hook.sh\n' > "$CONSUMER/.claude/.migrate-v2-tombstone"
  rm "$CONSUMER/.claude/hooks/sample-hook.sh"
  run migrate --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESUME"* ]]
  grep -Eq '^FRAMEWORK_LINE=v2' "$CONSUMER/.claude/.framework-version"
  # No duplicate tombstone entries from the resume.
  [ "$(grep -cxF '.claude/hooks/sample-hook.sh' "$CONSUMER/.claude/.migrate-v2-tombstone")" -eq 1 ]
  [ -z "$(git -C "$CONSUMER" status --porcelain)" ]
}


@test "migrate-v2: non-interactive without --yes refuses before mutating" {
  build_migration_consumer
  shim_claude_good
  run migrate   # bats stdin is not a tty; no --yes
  [ "$status" -eq 4 ]
  [[ "$output" == *"non-interactive"* ]]
  [ -f "$CONSUMER/.claude/hooks/sample-hook.sh" ]
  [ ! -f "$CONSUMER/.claude/.migrate-v2-tombstone" ]
}

@test "migrate-v2: a settings file it cannot read aborts before the first change" {
  build_migration_consumer
  shim_claude_good
  echo "{ this is not json" > "$CONSUMER/.claude/settings.local.json"
  git -C "$CONSUMER" add -f .claude/settings.local.json && git -C "$CONSUMER" commit -qm "broken settings"
  run migrate --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"settings.local.json is not valid JSON"* ]]
  [[ "$output" != *Traceback* ]]
  [ -z "$(git -C "$CONSUMER" status --porcelain)" ]
}

@test "migrate-v2: consumer's own .claude/statusline.sh wins; hook copy retired" {
  build_migration_consumer
  shim_claude_good
  echo "consumer statusline" > "$CONSUMER/.claude/statusline.sh"
  git -C "$CONSUMER" add -A && git -C "$CONSUMER" commit -qm "own statusline"
  run migrate --yes
  [ "$status" -eq 0 ]
  grep -q "consumer statusline" "$CONSUMER/.claude/statusline.sh"
  [ ! -f "$CONSUMER/.claude/hooks/statusline.sh" ]
}

@test "every plugin id migrate-v2.sh tells users to install exists in the REAL marketplace" {
  # FS-005: the script once suggested ccmaf-devhooks@ccmaf etc. — the
  # marketplace publishes siblings UNPREFIXED, so every printed install
  # command failed. Statically cross-check the script's ids against
  # marketplace.json so a rename on either side breaks this test.
  marketplace="$FW_REPO_ROOT/.claude-plugin/marketplace.json"
  # Publish-only artifact: present in the dev repo and the public canonical
  # (where CI runs), absent in consumer checkouts — skip there, don't fail.
  [ -f "$marketplace" ] || skip "no marketplace.json (consumer checkout)"
  ids="$(grep -oE 'plugin install [A-Za-z0-9._-]+@ccmaf' "$UPDATE_SRC/migrate-v2.sh" | awk '{print $3}' | cut -d@ -f1 | sort -u)"
  [ -n "$ids" ]
  names="$(python3 -c "
import json,sys
d=json.load(open(sys.argv[1],encoding='utf-8'))
print('\n'.join(p['name'] for p in d['plugins']))" "$marketplace" 2>/dev/null \
    || python -c "
import json,sys
d=json.load(open(sys.argv[1],encoding='utf-8'))
print('\n'.join(p['name'] for p in d['plugins']))" "$marketplace")"
  for id in $ids; do
    if ! printf '%s\n' "$names" | grep -qxF "$id"; then
      echo "migrate-v2.sh suggests installing '$id@ccmaf' but marketplace.json has no plugin named '$id'"
      return 1
    fi
  done
}

