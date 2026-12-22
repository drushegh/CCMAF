#!/usr/bin/env bats
# doctor.sh behaviour against a synthetic v2 project (see update_helpers.bash).
# Fully offline; everything lives in $BATS_TEST_TMPDIR.

load update_helpers

@test "doctor: clean tree is silent (exit 0, no findings flag)" {
  build_doctor_consumer
  run run_doctor
  [ "$status" -eq 0 ]
  # On GNU userland with jq present the flag must be entirely absent.
  # Tolerate environment-dependent findings (gnu-toolchain WARNING on
  # BSD/macOS, jq-missing INFO) — but never a CRITICAL.
  if [ -f "$DOCFLAG" ]; then
    ! grep -q "CRITICAL" "$DOCFLAG" || false
  fi
  if command -v jq >/dev/null 2>&1 && sed --version 2>/dev/null | grep -q GNU; then
    [ ! -f "$DOCFLAG" ]
  fi
}

@test "doctor: dispatcher-driven hook (unregistered but invoked by a registered hook) is NOT flagged (TASK-035)" {
  command -v jq >/dev/null 2>&1 || skip "jq required for the hooks check"
  build_doctor_consumer
  # child-hook.sh isn't in settings.json, but the registered sample-hook.sh
  # invokes it — indirect wiring, not dead code.
  printf '#!/usr/bin/env bash\nbash "$(dirname "$0")/child-hook.sh"\n' > "$DOC/.claude/hooks/sample-hook.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$DOC/.claude/hooks/child-hook.sh"
  run run_doctor
  [ "$status" -eq 0 ]
  if [ -f "$DOCFLAG" ]; then
    ! grep -q "child-hook.sh" "$DOCFLAG" || false
  fi
}

@test "doctor: truly unwired hook on disk IS still flagged (control for indirect-wiring pass)" {
  command -v jq >/dev/null 2>&1 || skip "jq required for the hooks check"
  build_doctor_consumer
  printf '#!/usr/bin/env bash\nexit 0\n' > "$DOC/.claude/hooks/orphan-hook.sh"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q "orphan-hook.sh" "$DOCFLAG"
}

@test "doctor: missing hook file referenced in settings.json -> CRITICAL [hooks]" {
  command -v jq >/dev/null 2>&1 || skip "jq required for the hooks check"
  build_doctor_consumer
  rm "$DOC/.claude/hooks/sample-hook.sh"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q '\*\*CRITICAL\*\* — \[hooks\]' "$DOCFLAG"
  grep -q "sample-hook.sh" "$DOCFLAG"
}

@test "doctor: leaked upstream framework-dev GOTCHAS content -> WARNING [state-files] (Check 12)" {
  build_doctor_consumer
  cat >> "$DOC/.claude/GOTCHAS.md" <<'GOTCHA'

### SCRIPT_DIR depth is move-sensitive — add one `..` per extra directory level

Leaked upstream entry from a pre-2026-06-10 clone.
GOTCHA
  run run_doctor
  [ "$status" -eq 0 ]
  [ -f "$DOCFLAG" ]
  grep -q "state-files" "$DOCFLAG"
  grep -q "framework-development entries" "$DOCFLAG"
}

@test "doctor: clean consumer GOTCHAS template does NOT trigger Check 12 (control)" {
  build_doctor_consumer
  run run_doctor
  [ "$status" -eq 0 ]
  if [ -f "$DOCFLAG" ]; then
    ! grep -q "state-files" "$DOCFLAG" || false
  fi
}

# --- doctor Check 13: state-file structural grammar -------------------

@test "doctor Check 13: valid framework-convention state files are silent (control)" {
  build_doctor_consumer
  seed_doctor_state_files
  run run_doctor
  [ "$status" -eq 0 ]
  if [ -f "$DOCFLAG" ]; then ! grep -q "state-structure" "$DOCFLAG" || false; fi
}

@test "doctor Check 13: bracketed IDs in their lane are clean (control)" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Feature Lane
### Verify
### Done
#### [TASK-1] bracketed feature
## Bug-Fix Lane
### Done
#### [BUG-1] bracketed bug
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  if [ -f "$DOCFLAG" ]; then ! grep -q "state-structure" "$DOCFLAG" || false; fi
}

@test "doctor Check 13: bare (unbracketed) IDs -> WARNING [state-structure]" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Feature Lane
### Verify
### Done
#### TASK-2 — bare feature
## Bug-Fix Lane
### Done
#### BUG-2 — bare bug
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'BARE IDs' "$DOCFLAG"
  grep -q 'task/bug entries with BARE IDs' "$DOCFLAG"
}

@test "doctor Check 13: Feature lane without a ### Verify section -> WARNING" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Feature Lane
### Ready for Test
### Done
#### [TASK-1] a feature
## Bug-Fix Lane
### Verify
### Done
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'no .### Verify. section' "$DOCFLAG"
}

@test "doctor Check 13: a ### Verify in the BUG lane does NOT satisfy the Feature-lane check" {
  build_doctor_consumer
  # Verify exists, but only in the bug lane — the feature lane still lacks it.
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Feature Lane
### Done
#### [TASK-1] a feature
## Bug-Fix Lane
### Verify
### Done
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'Feature lane has no .### Verify' "$DOCFLAG"
}

@test "doctor Check 13: BUG-* under the Feature lane -> WARNING [state-structure]" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Feature Lane
### In Progress
### Verify
#### [BUG-009] misfiled bug under the feature lane [P1]
## Bug-Fix Lane
### Done
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q '\[state-structure\]' "$DOCFLAG"
  grep -q 'BUG-009 sits under the Feature lane' "$DOCFLAG"
}

@test "doctor Check 13: TASK-* under the Bug-Fix lane -> WARNING [state-structure]" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Feature Lane
### Verify
### Done
## Bug-Fix Lane
### Verify
#### [TASK-009] misfiled task under the bug lane [P1]
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'TASK-009 sits under the Bug-Fix lane' "$DOCFLAG"
}

@test "doctor Check 13: DECISIONS heading neither ISO-date nor DEC-N -> WARNING" {
  build_doctor_consumer
  printf '# Decision Log\n\n## Some prose title with no id or date\n\nbody\n' > "$DOC/.claude/DECISIONS.md"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'neither date-headed' "$DOCFLAG"
}

@test "doctor Check 13: DECISIONS DEC-N and ISO-date headings are both accepted (control)" {
  build_doctor_consumer
  printf '# Decision Log\n\n## DEC-007 — a dec-n decision\n\nbody\n\n## 2026-06-26 — a date-headed decision\n\nbody\n' > "$DOC/.claude/DECISIONS.md"
  run run_doctor
  [ "$status" -eq 0 ]
  if [ -f "$DOCFLAG" ]; then ! grep -q "state-structure" "$DOCFLAG" || false; fi
}

@test "doctor Check 13: task ID at heading level 3 -> WARNING (entry would vanish)" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Feature Lane
### In Progress
### [TASK-5] this should be a level-4 heading
## Bug-Fix Lane
### Done
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'heading level 3' "$DOCFLAG"
}

@test "doctor Check 13: status section before any lane heading -> WARNING" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
### Todo (Priority Order)
#### TASK-001 — orphan task above the lane
## Feature Lane
### Done
## Bug-Fix Lane
### Done
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'before the first' "$DOCFLAG"
}

@test "doctor Check 13: missing Feature Lane heading -> WARNING" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Bug-Fix Lane
### Reported
#### BUG-001 — a bug
### Done
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'no .## Feature Lane' "$DOCFLAG"
}

@test "doctor Check 13: commented-out template heading is NOT flagged (comment-aware)" {
  build_doctor_consumer
  cat > "$DOC/.claude/TASKS.md" <<'EOF'
# Task Board
## Feature Lane
### Verify
### Done
## Bug-Fix Lane
### Reported
<!--
#### [BUG-XXX] Short description
-->
### Done
EOF
  run run_doctor
  [ "$status" -eq 0 ]
  if [ -f "$DOCFLAG" ]; then ! grep -q "state-structure" "$DOCFLAG" || false; fi
}

@test "doctor Check 13: DECISIONS meta line with a hyphen instead of the middot -> WARNING" {
  build_doctor_consumer
  printf '# Decision Log\n\n## DEC-001 — A decision\n\n**Date:** 2026-06-26 - **Status:** active\n' > "$DOC/.claude/DECISIONS.md"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'middot' "$DOCFLAG"
}

@test "doctor Check 13: DECISIONS meta line WITH the middot is accepted (control)" {
  build_doctor_consumer
  printf '# Decision Log\n\n## DEC-001 — A decision\n\n**Date:** 2026-06-26 · **Status:** active\n' > "$DOC/.claude/DECISIONS.md"
  run run_doctor
  [ "$status" -eq 0 ]
  if [ -f "$DOCFLAG" ]; then ! grep -q "state-structure" "$DOCFLAG" || false; fi
}

@test "doctor Check 13: GOTCHAS single-asterisk Confidence marker -> WARNING" {
  build_doctor_consumer
  printf '# Gotchas\n\n## Cat\n\n### Entry\n\n*Confidence:* Verified\n' > "$DOC/.claude/GOTCHAS.md"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'Confidence marker' "$DOCFLAG"
}

@test "doctor Check 13: GOTCHAS Count line missing the middot -> WARNING" {
  build_doctor_consumer
  printf '# Gotchas\n\n## Cat\n\n### Entry\n\n**Confidence:** Verified\n\nCount: 3 - First seen: 2026-06-26\n' > "$DOC/.claude/GOTCHAS.md"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'Count line' "$DOCFLAG"
}

@test "doctor Check 13: ECOSYSTEM contract anchor with out-of-enum status -> WARNING" {
  build_doctor_consumer
  printf '# Eco\n\n### C\n\n<!-- contract:foo status:active -->\n' > "$DOC/.claude/ECOSYSTEM.md"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q 'out-of-enum status' "$DOCFLAG"
}

@test "doctor Check 13: ECOSYSTEM prose comment mentioning 'contract:' is NOT flagged" {
  build_doctor_consumer
  printf '# Eco\n\n<!-- tasks reference contract:user-registration by ID -->\n\n### C\n\n<!-- contract:foo status:stable -->\n' > "$DOC/.claude/ECOSYSTEM.md"
  run run_doctor
  [ "$status" -eq 0 ]
  if [ -f "$DOCFLAG" ]; then ! grep -q "state-structure" "$DOCFLAG" || false; fi
}

@test "doctors carry no bare '|| return' - under set -e it kills the run silently (BUG-031)" {
  # A bare `return` after a failed command propagates that command's status;
  # under `set -euo pipefail` the _run caller then trips errexit and the
  # doctor exits 1 with no output — indistinguishable from "clean". Shipped
  # once (jq-less machines never ran the doctor past check_statusline).
  # Skip-guards must be `|| return 0`, never `|| return`.
  for d in "$DOCTOR_SRC/doctor.sh"; do
    [ -f "$d" ] || continue   # plugin tree absent in consumer checkouts
    if grep -nE '\|\| return[[:space:]]*$' "$d"; then
      echo "bare '|| return' in $d (shown above) — use '|| return 0'"
      return 1
    fi
  done
}

@test "doctor: v2 file without a numeric SCAFFOLD_REV -> CRITICAL [framework-version]" {
  build_doctor_consumer
  printf 'FRAMEWORK_LINE=v2\n' > "$DOC/.claude/.framework-version"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q '\*\*CRITICAL\*\* — \[framework-version\]' "$DOCFLAG"
}

@test "doctor: a project still on v1 is a WARNING that names /ccmaf:migrate" {
  build_doctor_consumer
  printf 'FRAMEWORK_UPSTREAM_URL=x\nFRAMEWORK_PINNED_SHA=y\n' > "$DOC/.claude/.framework-version"
  run run_doctor
  [ "$status" -eq 0 ]
  grep -q '\*\*WARNING\*\* — \[framework-version\].*' "$DOCFLAG"
  grep -q '/ccmaf:migrate' "$DOCFLAG"
  ! grep -q 'CRITICAL\*\* —' "$DOCFLAG" || false
}
