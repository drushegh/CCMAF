#!/usr/bin/env bats
# /ccmaf:migrate: the plugin copy of migrate-v2.sh upgrades any v1 project from
# outside it, with no v1 update first (TASK-228).

load update_helpers

MIG="$FW_REPO_ROOT/plugins/ccmaf/update/migrate-v2.sh"

setup() {
  P="$BATS_TEST_TMPDIR/old project"
  mkdir -p "$P/.claude/hooks/lib" "$P/.claude/framework/doctor" "$P/.claude/commands" "$BATS_TEST_TMPDIR/bin"
  _init_fixture_repo "$P"
  echo 'FRAMEWORK_PINNED_SHA=abc' > "$P/.claude/.framework-version"
  echo guard > "$P/.claude/hooks/block-dangerous-commands.py"
  echo lib > "$P/.claude/hooks/lib/hook-common.sh"
  echo doc > "$P/.claude/framework/doctor/doctor.sh"
  echo mine > "$P/.claude/commands/mine.md"
  echo board > "$P/.claude/TASKS.md"
  printf '# Mine\n\n@CLAUDE.framework.md\n' > "$P/CLAUDE.md"
  cat > "$P/.claude/settings.json" <<'EOF'
{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[
 {"type":"command","command":"python .claude/hooks/block-dangerous-commands.py"},
 {"type":"command","command":"bash scripts/mine.sh"}]}]}}
EOF
  git -C "$P" add -A; git -C "$P" commit -qm base
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  plugins_present true
}

plugins_present() {
  printf '#!/usr/bin/env bash\necho %s\n' \
    "'[{\"id\":\"ccmaf-kernel@ccmaf\",\"enabled\":$1},{\"id\":\"ccmaf@ccmaf\",\"enabled\":true}]'" \
    > "$BATS_TEST_TMPDIR/bin/claude"
  chmod +x "$BATS_TEST_TMPDIR/bin/claude"
}

@test "plugin migrate: upgrades an old v1 project that never had migrate-v2.sh" {
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  grep -q '^FRAMEWORK_LINE=v2' "$P/.claude/.framework-version"
  [ ! -e "$P/.claude/hooks" ]
  [ ! -e "$P/.claude/framework/doctor" ]
  grep -q board "$P/.claude/TASKS.md"
  [ -f "$P/.claude/commands/mine.md" ]
  grep -q 'scripts/mine.sh' "$P/.claude/settings.json"
  run grep -c 'block-dangerous' "$P/.claude/settings.json"
  [ "$output" = 0 ]
  [ -z "$(git -C "$P" status --porcelain)" ]
  [ "$(git -C "$P" rev-list --count HEAD)" -eq 2 ]
}

@test "plugin migrate: defaults to the current folder; a second run changes nothing" {
  cd "$P"
  run bash "$MIG" --yes
  [ "$status" -eq 0 ]
  run bash "$MIG" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"already on the v2 line"* ]]
  [ "$(git rev-list --count HEAD)" -eq 2 ]
}

@test "plugin migrate: kernel plugin not enabled -> refuses and the old guard survives" {
  plugins_present false
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 4 ]
  [ -f "$P/.claude/hooks/block-dangerous-commands.py" ]
  [ -z "$(git -C "$P" status --porcelain)" ]
}

@test "plugin migrate: refuses a folder that is not a v1 project, and a missing folder" {
  mkdir -p "$BATS_TEST_TMPDIR/plain"
  run bash "$MIG" --project "$BATS_TEST_TMPDIR/plain" --yes
  [ "$status" -eq 2 ]
  [[ "$output" == *"not a CCMAF v1 project"* ]]
  run bash "$MIG" --project "$BATS_TEST_TMPDIR/nope" --yes
  [ "$status" -eq 2 ]
  run bash "$MIG" --project
  [ "$status" -eq 2 ]
}

@test "plugin migrate: a plugin disabled inside the project counts as missing" {
  # The real CLI answers per working directory; the shim does the same.
  cat > "$BATS_TEST_TMPDIR/bin/claude" <<'EOF'
#!/usr/bin/env bash
k=true; [ -f .claude/.framework-version ] && k=false
echo "[{\"id\":\"ccmaf-kernel@ccmaf\",\"enabled\":$k},{\"id\":\"ccmaf@ccmaf\",\"enabled\":true}]"
EOF
  cd "$BATS_TEST_TMPDIR"
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 4 ]
  [ -f "$P/.claude/hooks/block-dangerous-commands.py" ]
}

@test "plugin migrate: refuses to delete a file git does not track" {
  printf '.claude/commands/security.md\n' > "$P/.gitignore"
  git -C "$P" add .gitignore; git -C "$P" commit -qm ignore
  echo precious > "$P/.claude/commands/security.md"
  run bash "$MIG" --project "$P" --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"security.md"* ]]
  grep -q precious "$P/.claude/commands/security.md"
  [ -f "$P/.claude/hooks/block-dangerous-commands.py" ]
  [ ! -e "$P/.claude/.migrate-v2-tombstone" ]
}

@test "plugin migrate: refuses to delete through a link that leaves the project" {
  mkdir -p "$BATS_TEST_TMPDIR/shared"; echo shared > "$BATS_TEST_TMPDIR/shared/review.md"
  git -C "$P" rm -rq .claude/commands; rm -rf "$P/.claude/commands"
  if command -v cygpath >/dev/null 2>&1; then
    MSYS_NO_PATHCONV=1 cmd.exe /c mklink /J "$(cygpath -w "$P/.claude/commands")" "$(cygpath -w "$BATS_TEST_TMPDIR/shared")" >/dev/null
  else
    ln -s "$BATS_TEST_TMPDIR/shared" "$P/.claude/commands"
  fi
  [ -f "$P/.claude/commands/review.md" ]
  printf '.claude/commands\n.claude/commands/\n' > "$P/.gitignore"
  git -C "$P" add .gitignore; git -C "$P" commit -qm linked
  run bash "$MIG" --project "$P" --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"leaves the project"* ]]
  grep -q shared "$BATS_TEST_TMPDIR/shared/review.md"
}

@test "plugin migrate: a later run never commits the user's edits as the migration" {
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  echo edit >> "$P/CLAUDE.md"; echo app > "$P/app.txt"; git -C "$P" add app.txt
  before="$(git -C "$P" status --porcelain)"
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"already on the v2 line"* ]]
  [ "$(git -C "$P" status --porcelain)" = "$before" ]
  [ "$(git -C "$P" rev-list --count HEAD)" -eq 2 ]
}

@test "plugin migrate: an interrupted run is finished by the next one" {
  run bash "$MIG" --project "$P" --yes --no-commit
  [ "$status" -eq 0 ]
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"FINALIZE"* ]]
  [ -z "$(git -C "$P" status --porcelain)" ]
}

@test "plugin migrate: project in a subfolder never commits files staged elsewhere in the repo" {
  T2="$BATS_TEST_TMPDIR/mono"; mkdir -p "$T2"; _init_fixture_repo "$T2"
  cp -R "$P" "$T2/sub"; rm -rf "$T2/sub/.git"
  git -C "$T2" add -A; git -C "$T2" commit -qm base
  run bash "$MIG" --project "$T2/sub" --yes --no-commit
  [ "$status" -eq 0 ]
  echo other > "$T2/other.txt"; git -C "$T2" add other.txt
  run bash "$MIG" --project "$T2/sub" --yes
  [ "$status" -eq 0 ]
  [ "$(git -C "$T2" rev-list --count HEAD)" -eq 2 ]
  run git -C "$T2" show --name-only --format= HEAD
  [[ "$output" != *other.txt* ]]
  [[ "$output" == *sub/.claude/.framework-version* ]]
}

@test "plugin migrate: keeps a same-named file the project's v1 version did not ship" {
  mkdir -p "$P/.claude/framework/update"
  printf '.claude/hooks/block-dangerous-commands.py\n.claude/hooks/lib/hook-common.sh\n.claude/framework/doctor/\n' \
    > "$P/.claude/framework/update/framework-manifest.txt"
  echo "my own image command" > "$P/.claude/commands/image.md"
  git -C "$P" add -A; git -C "$P" commit -qm own
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  grep -q 'my own' "$P/.claude/commands/image.md"
  [ ! -e "$P/.claude/hooks/block-dangerous-commands.py" ]
}

@test "plugin migrate: an untracked settings file is backed up before it is rewritten" {
  printf '.claude/settings.local.json\n' > "$P/.gitignore"
  git -C "$P" add .gitignore; git -C "$P" commit -qm ignore
  echo '{"env":{"A":"1"}}' > "$P/.claude/settings.local.json"
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  grep -q '"A":"1"' "$P/.git/ccmaf-migrate-backup/settings.local.json"
}

@test "plugin migrate: a resumed run refuses to delete an uncommitted edit, staged or not" {
  echo "# begun" > "$P/.claude/.migrate-v2-tombstone"
  echo "my edit" >> "$P/.claude/hooks/block-dangerous-commands.py"
  run bash "$MIG" --project "$P" --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"block-dangerous-commands.py"* ]]
  grep -q 'my edit' "$P/.claude/hooks/block-dangerous-commands.py"
  git -C "$P" add .claude/hooks
  run bash "$MIG" --project "$P" --yes
  [ "$status" -ne 0 ]
  grep -q 'my edit' "$P/.claude/hooks/block-dangerous-commands.py"
  # Same for the old status line when the project has its own.
  git -C "$P" commit -qm edit -- .claude/hooks
  echo old > "$P/.claude/hooks/statusline.sh"; echo own > "$P/.claude/statusline.sh"
  git -C "$P" add -A; git -C "$P" commit -qm lines
  echo "my edit" >> "$P/.claude/hooks/statusline.sh"
  run bash "$MIG" --project "$P" --yes
  [ "$status" -ne 0 ]
  grep -q 'my edit' "$P/.claude/hooks/statusline.sh"
  # Files an earlier run already deleted do not block the resume.
  git -C "$P" commit -qm edit2 -- .claude/hooks
  rm "$P/.claude/hooks/block-dangerous-commands.py"
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  [ -z "$(git -C "$P" status --porcelain)" ]
}

@test "plugin migrate: a BOM in settings and non-UTF-8 bytes in CLAUDE.md are handled" {
  { printf '\xef\xbb\xbf'; cat "$P/.claude/settings.json"; } > "$P/s" && mv "$P/s" "$P/.claude/settings.json"
  printf 'caf\xe9\r\n@CLAUDE.framework.md\r\nend\r\n' > "$P/CLAUDE.md"
  git -C "$P" add -A; git -C "$P" commit -qm enc
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  ! grep -q block-dangerous "$P/.claude/settings.json" || false
  grep -q 'scripts/mine.sh' "$P/.claude/settings.json"
  LC_ALL=C grep -q $'caf\xe9' "$P/CLAUDE.md"
  ! grep -q '^@CLAUDE.framework.md' "$P/CLAUDE.md" || false
  [ "$(grep -c $'\r$' "$P/CLAUDE.md")" -eq 3 ]
}

@test "plugin migrate: settings entries that point outside the project are kept" {
  local PYTHON=""
  for c in python3 python; do "$c" -c 'import sys' >/dev/null 2>&1 && { PYTHON="$c"; break; }; done
  [ -n "$PYTHON" ] || skip "python not available"
  "$PYTHON" - "$P" <<'EOF'
import json, os, sys
p = os.path.abspath(sys.argv[1]).replace("\\", "/")
g = ".claude/hooks/block-dangerous-commands.py"
keep = [f"python ~/{g}", f'python "$HOME"/{g}', f"python ${{HOME}}/{g}", f"python /opt/other/{g}",
        f"python C:/Users/Jo Smith/{g}", "bash my-tools/console.sh check"]
strip = [f"python {g}", f"python ./{g}", f'python "$CLAUDE_PROJECT_DIR"/{g}', f"python ${{CLAUDE_PROJECT_DIR}}/{g}",
         f'cd "$CLAUDE_PROJECT_DIR" && python {g}', f'python "{p}/{g}"', f'python "$(git rev-parse --show-toplevel)/{g}"',
         "python " + p.replace("/", "\\") + "\\.claude\\hooks\\block-dangerous-commands.py", "bash tools/console.sh",
         f'bash -c "cd \\"$CLAUDE_PROJECT_DIR\\" && python \\"$CLAUDE_PROJECT_DIR/{g}\\""',
         f'bash -c "python \\"$CLAUDE_PROJECT_DIR\\"/{g}"', f'bash -c "python \\$CLAUDE_PROJECT_DIR/{g}"',
         "python " + p.replace(" ", "\\ ") + "/" + g]
d = {"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": c} for c in keep + strip]}]},
     "permissions": {"allow": ["Bash(bash ~/tools/console.sh:*)", "Bash(bash tools/console.sh:*)"]},
     "statusLine": {"type": "command", "command": "bash ~/.claude/hooks/statusline.sh"}}
json.dump(d, open(p + "/.claude/settings.json", "w"))
json.dump(keep, open(p + "/../keep.json", "w"))
EOF
  git -C "$P" add -A; git -C "$P" commit -qm settings
  run bash "$MIG" --project "$P" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"point outside this project"* ]]
  run "$PYTHON" - "$P" <<'EOF'
import json, sys
p = sys.argv[1]
d = json.load(open(p + "/.claude/settings.json")); keep = json.load(open(p + "/../keep.json"))
got = [h["command"] for h in d["hooks"]["PreToolUse"][0]["hooks"]]
assert got == keep, got
assert d["permissions"]["allow"] == ["Bash(bash ~/tools/console.sh:*)"], d["permissions"]
assert d["statusLine"]["command"] == "bash ~/.claude/hooks/statusline.sh", d["statusLine"]
EOF
  [ "$status" -eq 0 ] || { echo "$output" >&2; false; }
}

@test "codex-preflight: an old codex fails with the update hint" {
  printf '#!/usr/bin/env bash\necho codex-cli 0.99.1\n' > "$BATS_TEST_TMPDIR/bin/codex"
  chmod +x "$BATS_TEST_TMPDIR/bin/codex"
  mkdir -p "$P/.claude"
  cp "$FW_REPO_ROOT/plugins/media/scripts/advisors.template.toml" "$P/.claude/advisors.toml"
  cd "$P"
  for p in advisors media; do
    run env -u CODEX_BIN bash "$FW_REPO_ROOT/plugins/$p/scripts/codex-preflight.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"older than 0.166.0"* ]]
    printf '#!/usr/bin/env bash\necho codex-cli 0.179.0\n' > "$BATS_TEST_TMPDIR/bin/codex"
    sed -i 's/gpt-6.2-sol/gpt-5.6-sol/' "$P/.claude/advisors.toml"
    run env -u CODEX_BIN bash "$FW_REPO_ROOT/plugins/$p/scripts/codex-preflight.sh"
    [[ "$output" != *"older than"* ]]
    [[ "$output" == *"sol is still set to gpt-5.6-sol"* ]]
    printf '#!/usr/bin/env bash\necho codex-cli 0.99.1\n' > "$BATS_TEST_TMPDIR/bin/codex"
  done
}
