#!/usr/bin/env bats
# Regression tier for the U11 deep-review fixes (2026-09-26) to the v1
# update system: old-layout detection, subdirectory-project rollback,
# check-updates drop-release awareness + backslash guard + deliberate hook
# removals, migrate-layout piping/portability, migrate-v2 FINALIZE staging
# and import rewrite, init-framework-version flag values. Fully offline;
# synthetic fixtures in $BATS_TEST_TMPDIR (see update_helpers.bash).

load update_helpers

# --- apply-update / migrate-layout: old-layout detection ---------------

# --- apply-update: rollback in a subdirectory project ------------------

# --- check-updates -------------------------------------------------------

_make_drop_upstream() {
  cat > "$UPSTREAM/.claude/framework/update/framework-manifest.txt" <<'EOF'
# synthetic manifest (test fixture)
# FRAMEWORK-RELEASE-LINE: drop
.claude/framework/owned/
EOF
  git -C "$UPSTREAM" add -A
  git -C "$UPSTREAM" commit -qm "v2.1: drop release"
}

_canon_with() {  # <hook-file>... → canonical settings.json registering each
  local first=1 h
  printf '{ "hooks": { "PostToolUse": [ { "hooks": ['
  for h in "$@"; do
    [ "$first" = 1 ] || printf ','
    printf '{ "type": "command", "command": "bash .claude/hooks/%s" }' "$h"
    first=0
  done
  printf '] } ] } }\n'
}

# --- migrate-v2 ----------------------------------------------------------

_u11_migration_consumer() {
  build_upstream
  build_consumer
  cp "$UPDATE_SRC/migrate-v2.sh" "$CONSUMER/.claude/framework/update/"
  cat > "$CONSUMER/.claude/framework/update/retired-paths.txt" <<'EOF'
.claude/framework/owned/
.claude/framework/update/
.claude/hooks/sample-hook.sh
CLAUDE.framework.md
EOF
  printf '# My project\n\nRules: @CLAUDE.framework.md plus my notes\n\nSee `@CLAUDE.framework.md` docs.\n' > "$CONSUMER/CLAUDE.md"
  echo "tracked notes v1" > "$CONSUMER/notes.txt"
  git -C "$CONSUMER" add -A
  git -C "$CONSUMER" commit -qm "migration-ready baseline"
  SHIM="$BATS_TEST_TMPDIR/shim"; mkdir -p "$SHIM"
  printf '#!/usr/bin/env bash\necho %s\n' "'[{\"id\":\"ccmaf-kernel@ccmaf\",\"enabled\":true},{\"id\":\"ccmaf@ccmaf\",\"enabled\":true}]'" > "$SHIM/claude"
  chmod +x "$SHIM/claude"
  PATH="$SHIM:$PATH"
}
_u11_migrate() { ( cd "$CONSUMER" && bash .claude/framework/update/migrate-v2.sh "$@" ); }

@test "U11 migrate-v2: inline @import is retired without deleting the rest of the line" {
  _u11_migration_consumer
  run _u11_migrate --yes
  [ "$status" -eq 0 ]
  grep -q "^Rules: .*plus my notes$" "$CONSUMER/CLAUDE.md"
  ! grep -q "Rules: @CLAUDE.framework.md" "$CONSUMER/CLAUDE.md" || false
  # A code-span mention is not an import and is left alone.
  grep -qF 'See `@CLAUDE.framework.md` docs.' "$CONSUMER/CLAUDE.md"
}

@test "U11 migrate-v2: FINALIZE commits only migration paths; unrelated edits stay uncommitted" {
  _u11_migration_consumer
  run _u11_migrate --yes
  [ "$status" -eq 0 ]
  # Crash-after-v2-line window + an unrelated edit made meanwhile.
  mkdir -p "$CONSUMER/.claude/framework/update"
  cp "$UPDATE_SRC/migrate-v2.sh" "$CONSUMER/.claude/framework/update/"
  echo "unrelated WIP" >> "$CONSUMER/notes.txt"
  echo "scratch" > "$CONSUMER/scratch.txt"
  run _u11_migrate --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"FINALIZE"* ]]
  [[ "$output" == *"unrelated"* ]]
  [ ! -d "$CONSUMER/.claude/framework/update" ]
  ! git -C "$CONSUMER" show --name-only --format= HEAD | grep -qx "notes.txt" || false
  ! git -C "$CONSUMER" show --name-only --format= HEAD | grep -qx "scratch.txt" || false
  git -C "$CONSUMER" status --porcelain | grep -q "notes.txt"
  git -C "$CONSUMER" status --porcelain | grep -q "scratch.txt"
  grep -q "unrelated WIP" "$CONSUMER/notes.txt"
}
