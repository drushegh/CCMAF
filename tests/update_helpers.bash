# update_helpers.bash — fixture builders for the migration, doctor and
# skills-sync tests. `git clone` accepts local paths, so a synthetic upstream
# under $BATS_TEST_TMPDIR plays the GitHub remote and everything runs offline.
#
# build_upstream / build_consumer make a project on the old v1 layout: that is
# the input migrate-v2.sh has to handle, not something this repo still ships.
#
# Fixture repos deliberately have NO .gitattributes: with global
# core.autocrlf=true (the Windows default) files arrive CRLF, which exercises
# the scripts' CRLF handling for real.

FW_REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPDATE_SRC="$FW_REPO_ROOT/plugins/ccmaf/update"
DOCTOR_SRC="$FW_REPO_ROOT/plugins/ccmaf/doctor"

_init_fixture_repo() {  # <dir>
  git -C "$1" init -q -b main
  git -C "$1" config user.email test@example.com
  git -C "$1" config user.name test
  git -C "$1" config commit.gpgsign false
}

# Synthetic manifest shared by upstream and consumer:
# one dir-mirror entry, three file-overwrite entries (incl. a command
# file for the TASK-039 collision-notice cases).
write_fixture_manifest() {  # <path>
  cat > "$1" <<'EOF'
# synthetic manifest (test fixture)
.claude/framework/owned/
.claude/framework/owned/nested.sh
.claude/hooks/sample-hook.sh
.claude/commands/wrapup.md
CLAUDE.framework.md
EOF
  # NOTE: owned/nested.sh is deliberately listed as a FILE nested under the
  # owned/ dir-mirror — the exact shape of the real migrate-layout.sh-under-
  # update/ entry that caused BUG-003. Pruning must drop it; every
  # apply-update test now exercises that path.
}

# Builds the synthetic upstream with two commits on main.
# Usage: build_upstream [--no-manifest]
# Sets: UPSTREAM, UPSTREAM_V1_SHA, UPSTREAM_V2_SHA.
build_upstream() {
  local with_manifest=1
  [ "${1:-}" = "--no-manifest" ] && with_manifest=0

  UPSTREAM="$BATS_TEST_TMPDIR/upstream"
  mkdir -p "$UPSTREAM/.claude/framework/owned" "$UPSTREAM/.claude/hooks" \
           "$UPSTREAM/.claude/commands"
  _init_fixture_repo "$UPSTREAM"
  if [ "$with_manifest" = 1 ]; then
    mkdir -p "$UPSTREAM/.claude/framework/update"
    write_fixture_manifest "$UPSTREAM/.claude/framework/update/framework-manifest.txt"
  fi
  echo "owned v1" > "$UPSTREAM/.claude/framework/owned/file.txt"
  echo "nested v1" > "$UPSTREAM/.claude/framework/owned/nested.sh"
  echo "hook v1"  > "$UPSTREAM/.claude/hooks/sample-hook.sh"
  echo "wrapup command v1" > "$UPSTREAM/.claude/commands/wrapup.md"
  echo "rules v1" > "$UPSTREAM/CLAUDE.framework.md"
  git -C "$UPSTREAM" add -A
  git -C "$UPSTREAM" commit -qm "v1"
  UPSTREAM_V1_SHA=$(git -C "$UPSTREAM" rev-parse HEAD)

  echo "owned v2"  > "$UPSTREAM/.claude/framework/owned/file.txt"
  echo "nested v2" > "$UPSTREAM/.claude/framework/owned/nested.sh"
  echo "new in v2" > "$UPSTREAM/.claude/framework/owned/new-in-v2.txt"
  echo "hook v2"   > "$UPSTREAM/.claude/hooks/sample-hook.sh"
  echo "wrapup command v2" > "$UPSTREAM/.claude/commands/wrapup.md"
  echo "rules v2"  > "$UPSTREAM/CLAUDE.framework.md"
  git -C "$UPSTREAM" add -A
  git -C "$UPSTREAM" commit -qm "v2: framework changes"
  UPSTREAM_V2_SHA=$(git -C "$UPSTREAM" rev-parse HEAD)
}


# Builds a consumer pinned at upstream v1, carrying the real update scripts.
# Requires build_upstream to have run. Sets: CONSUMER, CVERSION, CFLAG.
build_consumer() {
  CONSUMER="$BATS_TEST_TMPDIR/consumer"
  mkdir -p "$CONSUMER/.claude/framework/update" \
           "$CONSUMER/.claude/framework/owned" \
           "$CONSUMER/.claude/hooks" \
           "$CONSUMER/.claude/commands"
  write_fixture_manifest "$CONSUMER/.claude/framework/update/framework-manifest.txt"
  echo "owned v1" > "$CONSUMER/.claude/framework/owned/file.txt"
  echo "nested v1" > "$CONSUMER/.claude/framework/owned/nested.sh"
  echo "hook v1"  > "$CONSUMER/.claude/hooks/sample-hook.sh"
  echo "wrapup command v1" > "$CONSUMER/.claude/commands/wrapup.md"
  echo "rules v1" > "$CONSUMER/CLAUDE.framework.md"
  echo "project hook — must survive updates" > "$CONSUMER/.claude/hooks/project-hook.sh"

  CVERSION="$CONSUMER/.claude/.framework-version"
  # shellcheck disable=SC2034  # consumed by the .bats files that load this helper
  CFLAG="$CONSUMER/.claude/.framework-update-available.md"
  cat > "$CVERSION" <<EOF
FRAMEWORK_UPSTREAM_URL=$UPSTREAM
FRAMEWORK_UPSTREAM_BRANCH=main
FRAMEWORK_PINNED_SHA=$UPSTREAM_V1_SHA
FRAMEWORK_LAST_CHECKED=1970-01-01T00:00:00Z
EOF
  _init_fixture_repo "$CONSUMER"
  git -C "$CONSUMER" add -A
  git -C "$CONSUMER" commit -qm "consumer baseline (pinned v1)"
}

# Replace one FIELD=VALUE line in the consumer's .framework-version.
set_version_field() {  # <field> <value>
  grep -v "^$1=" "$CVERSION" > "$CVERSION.tmp"
  echo "$1=$2" >> "$CVERSION.tmp"
  mv "$CVERSION.tmp" "$CVERSION"
}




# Doctor-clean consumer: every invariant doctor checks holds. Broken-state
# tests start from this and mutate exactly one thing.
# Sets: DOC, DOCFLAG.
build_doctor_consumer() {
  DOC="$BATS_TEST_TMPDIR/doctor-consumer"
  # shellcheck disable=SC2034  # consumed by the .bats files that load this helper
  DOCFLAG="$DOC/.claude/.framework-doctor-findings.md"
  mkdir -p "$DOC/.claude/hooks"
  cat > "$DOC/.claude/settings.json" <<'EOF'
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Write|Edit",
        "hooks": [
          {
            "type": "command",
            "command": "bash -c 'cd \"$CLAUDE_PROJECT_DIR\" && bash .claude/hooks/sample-hook.sh'"
          }
        ]
      }
    ]
  }
}
EOF
  printf '#!/usr/bin/env bash\nexit 0\n' > "$DOC/.claude/hooks/sample-hook.sh"
  printf '# Project\n' > "$DOC/CLAUDE.md"
  printf 'FRAMEWORK_LINE=v2\nSCAFFOLD_REV=3\n' > "$DOC/.claude/.framework-version"
  # A plugin root with ONLY doctor/ in it, so the cross-reference check never
  # scans the real plugin's docs and a clean project is genuinely clean.
  DOCPR="$BATS_TEST_TMPDIR/doctor-plugin"
  mkdir -p "$DOCPR/doctor"
  cp "$DOCTOR_SRC/doctor.sh" "$DOCTOR_SRC/state-budgets.conf" "$DOCPR/doctor/"
  _init_fixture_repo "$DOC"
  git -C "$DOC" add -A
  git -C "$DOC" commit -qm "doctor baseline"
}

run_doctor() { ( cd "$DOC" && CLAUDE_PROJECT_DIR="$DOC" CLAUDE_PLUGIN_ROOT="$DOCPR" bash "$DOCPR/doctor/doctor.sh" ); }

# Seed VALID state files into the doctor-consumer ($DOC) using the framework's
# CANONICAL conventions (agreed cross-repo, CHANNEL r2): BRACKETED task/bug IDs
# (`#### [TASK-N]`), a Feature-lane `### Verify` section, and date-headed
# decisions (DEC-N is also accepted). Check 13 tests start from these and mutate
# exactly one thing. Must produce ZERO state-structure findings.
seed_doctor_state_files() {
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board

## Feature Lane

### In Progress

#### [TASK-001] A valid feature task [P1]

### Ready for Test

### Verify

### Done

## Bug-Fix Lane

### Reported

#### [BUG-001] A valid bug entry [P2]

### Done
EOF
  cat > "$DOC/.claude/DECISIONS.md" <<'EOF'
# Decision Log

## 2026-06-26 — A valid date-headed decision (TASK-001)

**Decision:** something deliberate.
EOF
  cat > "$DOC/.claude/GOTCHAS.md" <<'EOF'
# Gotchas & Lessons Learned

## Framework development

### A valid gotcha title

**Confidence:** Verified — traced to source.

Body text.
EOF
  cat > "$DOC/.claude/ECOSYSTEM.md" <<'EOF'
# Ecosystem Contracts

### Some contract

<!-- contract:some-thing status:stable -->

    type Foo = {}
EOF
}

# --- Skills-sync fixtures (TASK-036) ----------------------------------

# Synthetic skills upstream: two skills (python/, rust/), one commit.
# Sets: SKILLS_UPSTREAM, SKILLS_UPSTREAM_SHA.
build_skills_upstream() {
  SKILLS_UPSTREAM="$BATS_TEST_TMPDIR/skills-upstream"
  mkdir -p "$SKILLS_UPSTREAM/python" "$SKILLS_UPSTREAM/rust"
  _init_fixture_repo "$SKILLS_UPSTREAM"
  printf -- '---\nname: python\n---\npython skill v1\n' > "$SKILLS_UPSTREAM/python/SKILL.md"
  printf 'python reference notes\n' > "$SKILLS_UPSTREAM/python/reference.md"
  printf -- '---\nname: rust\n---\nrust skill v1\n' > "$SKILLS_UPSTREAM/rust/SKILL.md"
  git -C "$SKILLS_UPSTREAM" add -A
  git -C "$SKILLS_UPSTREAM" commit -qm "skills v1"
  # shellcheck disable=SC2034  # consumed by the .bats files that load this helper
  SKILLS_UPSTREAM_SHA=$(git -C "$SKILLS_UPSTREAM" rev-parse HEAD)
}

# Consumer with the real skills-sync.sh at canonical depth and a
# .skills-version pointing at the local upstream.
# Usage: build_skills_consumer [<selected-skills>]   (default "python")
# Sets: SCONSUMER, SVERSION.
build_skills_consumer() {
  local selected="${1:-python}"
  SCONSUMER="$BATS_TEST_TMPDIR/skills-consumer"
  mkdir -p "$SCONSUMER/.claude/framework/update"
  cp "$UPDATE_SRC/skills-sync.sh" "$UPDATE_SRC/skills-check.sh" \
     "$SCONSUMER/.claude/framework/update/"
  SVERSION="$SCONSUMER/.claude/.skills-version"
  cat > "$SVERSION" <<EOF
SKILLS_UPSTREAM_URL=$SKILLS_UPSTREAM
SKILLS_UPSTREAM_BRANCH=main
SKILLS_PINNED_SHA=
SKILLS_SELECTED="$selected"
EOF
  _init_fixture_repo "$SCONSUMER"
  git -C "$SCONSUMER" add -A
  git -C "$SCONSUMER" commit -qm "skills consumer baseline"
}

skills_sync() { ( cd "$SCONSUMER" && bash .claude/framework/update/skills-sync.sh "$@" ); }
# Hermetic: DEFAULT mode (no URL, no bundle) polls the public catalogue, so pin
# the default upstream to a local (dead unless a test overrides it) path — a
# test must never reach github.com.
skills_check() { ( cd "$SCONSUMER" &&
  SKILLS_DEFAULT_UPSTREAM_URL="${SKILLS_DEFAULT_UPSTREAM_URL:-$BATS_TEST_TMPDIR/no-default-upstream}" \
    bash .claude/framework/update/skills-check.sh "$@" ); }
SFLAG() { echo "$SCONSUMER/.claude/.skills-update-available.md"; }

# Replace/append one FIELD=VALUE line in the consumer's .skills-version.
set_skills_field() {  # <field> <value>
  grep -v "^$1=" "$SVERSION" > "$SVERSION.tmp" 2>/dev/null || true
  echo "$1=$2" >> "$SVERSION.tmp"
  mv "$SVERSION.tmp" "$SVERSION"
}
set_skills_pin() { set_skills_field SKILLS_PINNED_SHA "$1"; }
